import Editor.Store
import Lsp.Diagnostics
import Lsp.Reported

/-!
# The diagnostic under the cursor, in the echo area

Which diagnostic the echo area shows, what it says and when
(`docs/design/language-servers.md`, "Diagnostics shown, as built"), as
pure functions of the store's items carried to the buffer's revision and
the focused window's cursor, which the package's value before the scene
(`Lsp.Diagnostics.Shown.settle`) carries out.

- **Which** (`atCursor`): of the items whose range holds the cursor
  (`start ≤ c < stop`, or `c = start` for an empty one), else of those
  whose start is on the cursor's row (`onRow`: the row the gutter puts it
  on, the last row taking an item that starts at the end of the text), the
  most severe, then the first reported.
- **What** (`text`): `<severity>: <first line>`, the severity's word
  (`Reported.severityWord`), with ` (+N lines)` for a message of `N` more
  lines, ` (+1 line)` for one, trailing empty lines not counted. So a
  four-line message says `(+3 lines)`.
- **When** (`decide`), from the echo area's text now and what was kept
  (`State`: the text lsp put there, the cursor last seen and the text last
  wanted). A step **moved** when the cursor is not the one seen, or the
  text wanted is not the one last wanted, so a new publish under a still
  cursor counts.
  - A message of the step's own (the echo area holds text that is not
    lsp's) is kept, and the cursor is seen: the diagnostic is shown after
    the next move.
  - Otherwise, when it moved, the wanted text is shown; with none wanted,
    lsp's own text is cleared, and no one else's, and nothing is kept.
  - When nothing moved, nothing changes, so a step that cleared the echo
    area without moving does not get it back.
  - While a prompt is open, nothing changes.
- **Where it is kept**: the unscoped store `lsp-echo`, version 1 (`store`),
  written only when it changes.

Pinned by `LspTest.echoChecks`.
-/

namespace Lsp.Diagnostics.Echo

open Editor (Value)

/-- The focused window's cursor, as the echo compares it. -/
structure Cursor where
  /-- The window's view. -/
  view : Nat
  /-- Its buffer. -/
  buffer : Nat
  /-- The cursor's offset. -/
  offset : Nat
  /-- The revision of the buffer's text. -/
  revision : Nat
  deriving DecidableEq, Repr, Inhabited

/-- What the echo keeps between steps. -/
structure State where
  /-- The text lsp last put in the echo area, while it may still be there. -/
  own : Option String := none
  /-- The cursor last seen. -/
  seen : Option Cursor := none
  /-- The text last wanted. -/
  wanted : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- Whether `item`'s range holds `cursor`: `start ≤ cursor < stop`, or the
cursor at the start of an empty one. -/
def holds (item : Reported.Item) (cursor : Nat) : Bool :=
  if item.start < item.stop then item.start ≤ cursor && cursor < item.stop else cursor == item.start

/-- The most severe of `items`, the first of them on a tie. -/
def mostSevere (items : Array Reported.Item) : Option Reported.Item :=
  items.foldl
    (fun best item =>
      match best with
      | some was => if rank item.severity > rank was.severity then some item else best
      | none => some item)
    none

/-- Whether `offset` is on the row that starts at `rowStart` and stops at
`rowStop`, the next row's start, or runs to the end of the text when it is
the last row (`rowStop` none): the row the gutter puts it on
(`Editor.Layer.rowOf`), so an item starting at the end of the text is on
the last row. -/
def onRow (rowStart : Nat) (rowStop : Option Nat) (offset : Nat) : Bool :=
  rowStart ≤ offset && rowStop.all (offset < ·)

/-- The items the cursor at `cursor`, on the row from `rowStart` up to
`rowStop` (none on the last row), is on (the module docs): those whose
range holds it, else those whose start is on its row (`onRow`). -/
def under (items : Array Reported.Item) (cursor rowStart : Nat) (rowStop : Option Nat) :
    Array Reported.Item :=
  let holding := items.filter (holds · cursor)
  if !holding.isEmpty then holding else items.filter fun item => onRow rowStart rowStop item.start

/-- The diagnostic the echo area shows for the cursor at `cursor` on the row
from `rowStart` up to `rowStop`, none on the last row (the module docs,
"Which"). -/
def atCursor (items : Array Reported.Item) (cursor rowStart : Nat) (rowStop : Option Nat) :
    Option Reported.Item :=
  mostSevere (under items cursor rowStart rowStop)

/-- The lines of `message`, its trailing empty lines left out. -/
def linesOf (message : String) : List String :=
  ((message.splitOn "\n").reverse.dropWhile (·.trimAscii.isEmpty)).reverse

/-- What the echo area says of `item` (the module docs, "What"). -/
def text (item : Reported.Item) : String :=
  let lines := linesOf item.message
  let more := lines.length - 1
  let suffix := if more == 0 then "" else if more == 1 then " (+1 line)" else s!" (+{more} lines)"
  s!"{Reported.severityWord item.severity}: {lines.headD ""}{suffix}"

/-- What a step does to the echo area (the module docs, "When"), from its
text now `echo`, what was kept `state`, the focused window's cursor, the
text wanted for it, and whether a prompt is open: the text to put there,
none to leave it, and what to keep. -/
def decide (echo : String) (state : State) (cursor : Option Cursor) (wanted : Option String)
    (prompting : Bool) : Option String × State :=
  if prompting then (none, state)
  else
    let ownMessage := !echo.isEmpty && state.own != some echo
    let moved := cursor != state.seen || wanted != state.wanted
    -- With nothing of lsp's in the echo area and nothing wanted, nothing
    -- need be kept: the next cursor seen is a move either way.
    let kept (own : Option String) : State :=
      if own.isNone && wanted.isNone then {} else { own, seen := cursor, wanted }
    if ownMessage then (none, kept none)
    else
      if !moved then (none, state)
      else
        match wanted with
        | some text => (some text, kept (some text))
        | none =>
          if state.own.isSome && state.own == some echo then (some "", kept none)
          else (none, kept none)

/-- A cursor as a tree. -/
def Cursor.encode (cursor : Cursor) : Value :=
  .list [.nat cursor.view, .nat cursor.buffer, .nat cursor.offset, .nat cursor.revision]

/-- The cursor a tree is (`Cursor.encode`), if it is one. -/
def Cursor.decode : Value → Option Cursor
  | .list [.nat view, .nat buffer, .nat offset, .nat revision] =>
    some { view, buffer, offset, revision }
  | _ => none

/-- An optional cursor as a tree: null, or the cursor. -/
def optionalCursor : Option Cursor → Value
  | none => .null
  | some cursor => cursor.encode

/-- An optional cursor read from a tree: null is none. -/
def optionalCursor? : Value → Option (Option Cursor)
  | .null => some none
  | tree => (Cursor.decode tree).map some

/-- What is kept as a tree. -/
def State.encode (state : State) : Value :=
  .record
    [("own", Reported.optional state.own), ("seen", optionalCursor state.seen),
      ("wanted", Reported.optional state.wanted)]

/-- What is kept, as a tree is (`State.encode`), if it is. -/
def State.decode : Value → Option State
  | .record fields => do
    let own ← Reported.optional? (Reported.field fields "own")
    let seen ← optionalCursor? (Reported.field fields "seen")
    let wanted ← Reported.optional? (Reported.field fields "wanted")
    return { own, seen, wanted }
  | _ => none

/-- What the echo keeps, in the unscoped store. -/
def store : Editor.Store State :=
  { name := "lsp-echo", version := 1, initial := {}, encode := State.encode
    decode := State.decode }

end Lsp.Diagnostics.Echo
