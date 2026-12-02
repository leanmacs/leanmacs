import Evil

/-!
# Evil: `r` and `~`

Vim's `r` and `~`: edits of the characters under the cursor, each one
command that changes text and enters no state, so each is one step of the
buffer's history, which `u` takes back whole with the cursor from before,
and the last change, which `.` replays (`Evil/Vim.lean`, "The last
change"). Both are written on the text the call's window shows, as the put
command is (`Evil/Registers.lean`), and walk the cells of the cursor's line
from its head, never past the line's end, so a line break is never
replaced or toggled, whatever line ending the buffer has.

- **Replacing** (`replaceChar`, `replace-char`, Vim's `r`): bound with
  `Bound.charCommand`, so its arguments are the character the key after `r`
  names, then the count and the register (`[.str char, .nat count, .str
  register]`). It replaces `count` cells, 1 with no count, with the
  character each, in one edit, and the cursor rests on the last character
  replaced, as Vim leaves it. With fewer cells than that before the line's
  end, an empty line included, it gives up (`tooFewToReplace`), as Vim and
  evil fail ("If [count] is greater than the number of characters in the
  line, the command fails"), and nothing changes. A first argument that is
  no character gives up with `noReplacement`. The register is read and
  ignored: Vim's `r` takes none.
- **Toggling case** (`invertChar`, `invert-char`, Vim's `~` with
  `notildeop`): its arguments are the count and the register. It toggles
  the case of `count` cells, 1 with no count, stopped at the line's end, so
  a count past the line toggles what there is, and the cursor rests on the
  cell after the last one toggled, or on the line's last cell. On an empty
  line it gives up (`noCharacterHere`), as Vim beeps. A run with no letter
  in it makes no edit and only moves the cursor. The register is ignored.
- **Case is mapped for ASCII letters only** (`invertCase`, `upcase`,
  `downcase`, which `~` and the case operators `g~`, `gU` and `gu` of
  `Evil/Operators.lean` use): Lean's `Char.toUpper` and `Char.toLower`
  know no other, so a letter outside ASCII is left as it is where Vim and
  evil would map it, and no special casing (`ß` to `SS`) is done. This is
  a departure the design doc names (`docs/design/keymaps-and-modes.md`).

Deferred: `r` then `RET`, which splits the line in Vim, resets here as
`r <Escape>` does (`Vim.Key.character?` names no character for it), and
`~` as an operator under `tildeop`; `g~`, the case-toggling operator, is
its own key.

Pinned by `EvilTest.evilCharacterChecks`, by key.
-/

namespace Editor.Evil

/-- What `r` gives up with when it is called with no character. -/
def noReplacement : String :=
  "replace-char: no character to replace with"

/-- What `r` gives up with when fewer than `count` cells are left before
the line's end. -/
def tooFewToReplace (count : Nat) : String :=
  s!"replace-char: fewer than {count} characters to replace"

/-- What `~` gives up with on an empty line. -/
def noCharacterHere : String :=
  "invert-char: no character under the cursor"

/-- `text` with the case of each ASCII letter toggled, and every other
character as it is ("Case is mapped for ASCII letters only", in the
module docs). -/
def invertCase (text : String) : String :=
  text.map fun char =>
    if char.isUpper then char.toLower else if char.isLower then char.toUpper else char

/-- `text` with each ASCII lowercase letter made uppercase, and every other
character as it is ("Case is mapped for ASCII letters only", in the module
docs). -/
def upcase (text : String) : String :=
  text.map Char.toUpper

/-- `text` with each ASCII uppercase letter made lowercase, and every other
character as it is ("Case is mapped for ASCII letters only", in the module
docs). -/
def downcase (text : String) : String :=
  text.map Char.toLower

/-- Up to `count` cells of `text` from `head`, stopped at the end of
`head`'s line: where the last one stops, and how many there were. -/
private def cellsFrom (text : TextId) (head count : Nat) : EditorM (Nat × Nat) := do
  let lineEnd ← text.motion .lineEnd head
  let mut stop := head
  let mut walked := 0
  for _ in [0:count] do
    if stop >= lineEnd then
      break
    stop ← text.motion .nextCell stop
    walked := walked + 1
  return (stop, walked)

/-- The selection of the call's window, and the head of its primary
range. -/
private def headOf (call : Call) : EditorM (Selection × Nat) := do
  let before ← call.target.selection
  let some range := before.ranges[before.primary]? | throw .badSelection
  return (before, range.head)

/-- Vim's `r` ("Replacing", in the module docs). -/
def replaceChar (call : Call) : EditorM Unit := do
  let (char, count) :=
    match call.arguments with
    | .str char :: .nat count :: _ => (char, count)
    | .str char :: _ => (char, 0)
    | _ => ("", 0)
  if char.isEmpty then
    giveUp noReplacement
  let count := max 1 count
  let text := call.target.buffer.text
  let (before, head) ← headOf call
  let (stop, walked) ← cellsFrom text head count
  if walked < count then
    giveUp (tooFewToReplace count)
  discard <| call.target.window.id.setWanted none
  -- On the last character replaced.
  let last := head + (count - 1) * char.utf8ByteSize
  call.target.replaceCarrying ⟨head, stop⟩ (String.join (List.replicate count char)) before
      (cursorAt call last)
  settle call last

/-- Vim's `~` ("Toggling case", in the module docs). -/
def invertChar (call : Call) : EditorM Unit := do
  let text := call.target.buffer.text
  let (before, head) ← headOf call
  if head >= (← text.motion .lineEnd head) then
    giveUp noCharacterHere
  let (stop, _) ← cellsFrom text head (max 1 (countOf call))
  discard <| call.target.window.id.setWanted none
  let cells ← text.slice head stop
  let toggled := invertCase cells
  -- Past what was toggled, or on the line's last cell.
  let rest ← Vocabulary.rested (restOf call.report) text stop
  if toggled != cells then
    call.target.replaceCarrying ⟨head, stop⟩ toggled before (cursorAt call rest)
  settle call rest

end Editor.Evil
