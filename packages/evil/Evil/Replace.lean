import Editor.Value
import Evil

/-!
# Evil: `R` and replace state

Vim's `R`: a session in which typed text overwrites the characters under
the bar instead of going before them, and `<Backspace>` gives back what it
overwrote (`docs/design/keymaps-and-modes.md`, "Replace state"). Replace
state is a Vim state like insert state (`Evil/Vim/Default.lean`): its
record inserts text, so the session is one step of the buffer's history,
which `u` takes back whole, and the last change, which `.` replays; and it
overwrites (`StateRecord.overwrites`), so the scheme yields typed text
there as `replace-self-insert` (`Vim.overwrite`) and not as
`self-insert`. Every key but typed text and `<Backspace>` is insert
state's, from the table the two states share.

## What a session overwrote

A command cannot read the scheme and the scheme cannot read text, so what
a session overwrote is kept by its commands, as editor state: a value of
the buffer's (`BufferId.setValue`, `Editor/Api.lean`) under the name
`replacedLocal`, `evil-replaced`, which is rolled back with a command that
does not run to its end, as any request of the command's is.

- **The store** (`Replaced`) names the view whose session it is and the
  revision of the text its offsets are of, and holds one cell for each
  position typed text overwrote or appended at in the session: the byte
  offset where the typed character now starts, and the text of the cell it
  overwrote there, or none when it was appended at the line's end. This is
  evil's `evil-replace-alist`, a position and its original character, nil
  for one appended, and not Vim's replace stack.
- **The store follows every other edit** (`Replaced.followed`): before a
  command of the session reads it, it is carried through what changed in
  the text since its revision (`TextId.changesSince`). A cell whose typed
  character an edit replaced or deleted is dropped, and every other moves
  by the edits before it, text inserted where a cell starts going before
  it. So insert state's `RET`, `TAB` and `C-w`, and an edit from another
  view, move the cells after them, and no cell names a line break or a tab
  they put in. When the log no longer reaches the store's revision, its
  cells are dropped.
- **One store a buffer**: a second view's `R` on the same buffer takes it
  over, and the first view's `<Backspace>` then only moves.
- **`R`** (`replaceState`, `replace-state`) starts an empty store for the
  call's window, then enters the state its key enters (`Evil.enter`), with
  the head where it is, as `i` does. It ignores its count and its
  register.
- **Typed text** (`overwrite`, `replace-self-insert`) is written a
  character at a time at the head of the primary range. Before where the
  line's content ends, the cell there, a character of several bytes or a
  tab whole, is replaced by the character, and the cell's old text is
  recorded at that offset unless one is recorded there already: the first
  original wins, as evil's `evil-replace-pre-command` adds only an absent
  key. Where the line's content ends, before its line break or at the
  text's end, the character is inserted and none is recorded: a line
  break is never overwritten, whatever line ending the buffer has. Cells
  recorded after the edit are moved by the change in length
  (`Replaced.shifted`), so a later restore stays on its cell. With no store
  of the call's window, run by its name or after another view took the
  store over, it starts one first. Only the primary range is edited, as
  `<Backspace>` in insert state is (`deleteBackward`).
- **`<Backspace>`** (`replaceBackward`, `replace-delete-backward`) moves
  the bar back one cell, and the window keeps no wanted column. When the
  store is the call's window's and records the cell it moved onto, that
  cell is given back: the text recorded replaces it, or, for one appended,
  it is deleted; the entry is dropped and later cells move by the change
  in length. With no entry there, before where the session began or
  across a line break, it only moves, as evil's `evil-replace-backspace`
  does; so a line break is never deleted. At the text's start it does
  nothing.
- **A store from an earlier session is inert**: only `R` and the repeat
  command (`Evil/Repeat.lean`) start one, and only replace state's
  commands read it.

## Departures

Each is recorded in the design doc (`docs/design/keymaps-and-modes.md`,
"Replace state"):

- A count before `R`, which Vim repeats the typed text by, is ignored.
- `RET` and `TAB` are insert state's: they insert a line break and a tab,
  overwriting nothing, and `<Backspace>` after either only moves back over
  it. `C-w` is insert state's too: it deletes the word before the bar, and
  what the session overwrote there is not given back.
- A committed text, an input method's or completion at point's, is
  inserted and not overwritten: the loop inserts it itself.
- After an arrow key the restarted change still overwrites, where Vim
  restarts it as `1i`.

Pinned by `EvilTest.evilReplaceChecks`, by key, and the store by its own
checks there.
-/

namespace Editor.Evil

/-- The name of the buffer's value that holds what a replace session
overwrote ("What a session overwrote", in the module docs). -/
def replacedLocal : String :=
  "evil-replaced"

/-- What a replace session overwrote: the view whose session it is, the
revision of the text its cells are offsets of, and, for each position typed
text overwrote or appended at, the offset where the typed character starts
and the text of the cell it overwrote, or none for one appended at the
line's end. -/
structure Replaced where
  /-- The view whose session it is. -/
  view : ViewId
  /-- The text's revision when the session's commands last wrote it: the
  cells are offsets of the text then. -/
  revision : Nat := 0
  /-- Each position typed at, and what was there. -/
  cells : List (Nat × Option String) := []
  deriving DecidableEq, Repr

namespace Replaced

/-- The store as a buffer's value. -/
def encode (replaced : Replaced) : Value :=
  .record
    [("view", .nat replaced.view.index), ("revision", .nat replaced.revision),
      ("cells",
        .list
          (replaced.cells.map fun (offset, was) =>
            .list [.nat offset, (was.map Value.str).getD .null]))]

/-- The store a buffer's value holds, if it is one. -/
def decode? : Value → Option Replaced
  | .record [("view", .nat view), ("revision", .nat revision), ("cells", .list cells)] => do
    let cells ←
      cells.mapM fun
          | .list [.nat offset, .str was] => some (offset, some was)
          | .list [.nat offset, .null] => some (offset, none)
          | _ => none
    return { view := ⟨view⟩, revision, cells }
  | _ => none

/-- The store once the text at `offset` was replaced, `removed` bytes by
`added`: each cell recorded after `offset` moved by the change in
length. -/
def shifted (replaced : Replaced) (offset removed added : Nat) : Replaced :=
  { replaced with
    cells :=
      replaced.cells.map fun (at_, was) =>
        if at_ > offset then (at_ + added - removed, was) else (at_, was) }

/-- The store carried through `patch`, what changed in the text since its
revision, to the revision the patch reaches ("What a session overwrote", in
the module docs): a cell whose typed character an edit replaced or deleted
is dropped, and every other moves by the edits before it, text inserted
where a cell starts going before the cell. -/
def followed (replaced : Replaced) (patch : Patch) : Replaced :=
  { replaced with
    revision := patch.revision
    cells :=
      replaced.cells.filterMap fun (at_, was) =>
        if patch.edits.any fun edit => edit.old.start ≤ at_ && at_ < edit.old.stop then none
        else
          match patch.edits.toList.reverse.find? (·.old.stop ≤ at_) with
          | some edit => some (at_ + edit.new.stop - edit.old.stop, was)
          | none => some (at_, was) }

end Replaced

/-- Starts an empty store for the call's window, of the text as it is
("What a session overwrote", in the module docs). -/
def beginReplace (call : Call) : EditorM Unit := do
  let revision ← call.target.buffer.text.revision
  discard <|
      call.target.window.buffer.setValue replacedLocal
        (Replaced.encode { view := call.target.window.id, revision })

/-- The store of the call's window, carried through what changed in the text
since the session's commands last wrote it (`Replaced.followed`): the
buffer's, when it is that window's, with no cells when the text's log no
longer says what changed, and an empty one otherwise. -/
private def storeOf (call : Call) : EditorM Replaced := do
  let view := call.target.window.id
  let text := call.target.buffer.text
  let revision ← text.revision
  match (← call.target.window.buffer.value? replacedLocal).bind Replaced.decode? with
  | some replaced =>
    if replaced.view != view then
      return { view, revision }
    try
      return replaced.followed (← text.changesSince replaced.revision)
    catch _ =>
      return { view, revision }
  | none =>
    return { view, revision }

/-- Keeps `replaced`, whose cells are offsets of the text as it is, as the
buffer's store. -/
private def keep (call : Call) (replaced : Replaced) : EditorM Unit := do
  let revision ← call.target.buffer.text.revision
  discard <| call.target.window.buffer.setValue replacedLocal { replaced with revision }.encode

/-- The selection of the call's window and the head of its primary
range. -/
private def headOf (call : Call) : EditorM (Selection × Nat) := do
  let selection ← call.target.selection
  let some range := selection.ranges[selection.primary]? | throw .badSelection
  return (selection, range.head)

/-- One range at `offset`, of the shape `selection` has. -/
private def barAt (selection : Selection) (offset : Nat) : Selection :=
  { ranges := #[⟨offset, offset⟩], shape := selection.shape }

/-- The command `R` runs, as it is called ("What a session overwrote", in
the module docs): an empty store for the call's window, then the state its
key enters, with the head where it is. It ignores its count and its
register. -/
def replaceState (call : Call) : EditorM Unit := do
  beginReplace call
  enter call

/-- Writes `char` over the cell at the head, or after it at the line's end,
and records what was there in `replaced`. -/
private def overwriteChar (call : Call) (replaced : Replaced) (char : String) : EditorM Replaced :=
  do
  let text := call.target.buffer.text
  let (selection, head) ← headOf call
  let bar := barAt selection (head + char.utf8ByteSize)
  if head < (← text.motion .lineEnd head) then
    let next ← text.motion .nextCell head
    let was ← text.slice head next
    call.target.replaceCarrying ⟨head, next⟩ char selection bar
    let replaced := replaced.shifted head (next - head) char.utf8ByteSize
    return if replaced.cells.any (·.1 == head) then replaced
      else { replaced with cells := replaced.cells ++ [(head, some was)] }
  else
    call.target.replaceCarrying ⟨head, head⟩ char selection bar
    let replaced := replaced.shifted head 0 char.utf8ByteSize
    return { replaced with cells := replaced.cells ++ [(head, none)] }

/-- The command typed text runs in replace state, as it is called ("What a
session overwrote", in the module docs): each character of its first
argument, a string, overwrites the cell at the head of the primary range,
or is inserted where the line's content ends, and what was there is
recorded. Called with no string it writes nothing and says so in the echo
area (`noText`). -/
def overwrite (call : Call) : EditorM Unit := do
  let .str typed :: _ := call.arguments | message noText
  let mut replaced ← storeOf call
  for char in typed.toList do
    replaced ← overwriteChar call replaced char.toString
  keep call replaced

/-- The command `<Backspace>` runs in replace state, as it is called ("What
a session overwrote", in the module docs): the bar moves back one cell,
and the cell it moves onto is given back when the session recorded it. At
the text's start nothing happens. -/
def replaceBackward (call : Call) : EditorM Unit := do
  let text := call.target.buffer.text
  let (selection, head) ← headOf call
  let back ← text.motion .previousCell head
  if back == head then
    return
  discard <| call.target.window.id.setWanted none
  let replaced ← storeOf call
  match replaced.cells.lookup back with
  | none =>
    call.target.select (barAt selection back)
  | some was =>
    let next ← text.motion .nextCell back
    let original := was.getD ""
    call.target.replaceCarrying ⟨back, next⟩ original selection (barAt selection back)
    let dropped := { replaced with cells := replaced.cells.filter (·.1 != back) }
    keep call (dropped.shifted back (next - back) original.utf8ByteSize)

end Editor.Evil
