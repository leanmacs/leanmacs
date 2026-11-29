import Editor.Api
import Editor.Jumps
import Editor.RichText

/-!
# A buffer whose text acp generates

A conversation buffer, a permission queue buffer and an agents list are
read-only, and acp writes them from its stores after each change, inside
`BufferId.writing`, so a read-only buffer takes it: written whole from a
rich-text description (`Acp.Generated.rewrite`, `BufferId.setRichText`), or
spliced item by item, each write rewriting one byte range
(`Acp.Generated.splice`, `BufferId.spliceRichText`). Around either, each
view of the buffer keeps its cursor's row, clamped to the new text
(`keepingCursors`). A buffer that follows its end (a conversation's) moves
a view whose cursor was on the last line, or the empty row after it, to the
new last line instead.
-/

namespace Acp.Generated

open Editor

/-- The row of the cursor of `view` in `text`, if it has one. -/
def cursorRow (view : ViewId) (text : TextId) : EditorM (Option Nat) := do
  match ← view.selection with
  | .ok selection =>
    let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
    return some (← text.pointOf head).row
  | .error _ =>
    return none

/-- Runs `write` on the buffer `id` with each of its views keeping its
cursor's row, clamped to the text `write` leaves (the module docs): with
`follow`, a view whose cursor is on the last line, or the empty row after
it, moves to the new last line. Nothing for a buffer there is none of. -/
def keepingCursors (id : BufferId) (follow : Bool) (write : EditorM Unit) : EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let count ← text.lineCount
  let mut followers := #[]
  let mut kept := #[]
  for window in state.windows.filter (·.buffer == id) do
    if let some row← cursorRow window.id text then
      if follow && row + 1 ≥ count then
        followers := followers.push window.id
      else
        kept := kept.push (window.id, row)
  write
  let count ← text.lineCount
  let last ← text.offsetOf { row := count - 1, column := 0 }
  for view in followers do
    Jumps.placeCursor view last
  for (view, row) in kept do
    Jumps.placeCursor view (← text.offsetOf ⟨min row (count - 1), 0⟩)

/-- Writes the buffer `id` whole from `rich` (`BufferId.setRichText`), each
view keeping its row (`keepingCursors`, the module docs). -/
def rewrite (id : BufferId) (rich : RichText) (follow : Bool) : EditorM Unit :=
  keepingCursors id follow (discard <| id.setRichText rich)

/-- Writes each of `writes`, the held bytes from its first to its second
written from its description, in the order given
(`BufferId.spliceRichText`), each view keeping its row (`keepingCursors`,
the module docs). The caller orders them so that each one's offsets are
those of the text before it. -/
def splice (id : BufferId) (writes : Array (Nat × Nat × RichText)) (follow : Bool) : EditorM Unit :=
  keepingCursors id follow do
    for (start, stop, piece) in writes do
      discard <| id.spliceRichText start stop piece

end Acp.Generated
