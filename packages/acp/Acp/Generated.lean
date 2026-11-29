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

A buffer with an editable tail (`BufferId.setEditableFrom`; a
conversation's input region, `Acp/Conversation/Input.lean`) is read over
its generated part less its last `trailer` bytes (a conversation's marker):
its lines are those before the row the trailer starts on, so the follow
rule follows the transcript's last line and a kept row is clamped to the
transcript. A view whose head is at or after the trailer's start is in the
input area and is not moved by that rule: in the tail, the core keeps its
offset within the tail across the write, and in the trailer it keeps its
distance from the generated part's end, which the trailer, rewritten only
whole, keeps too.
-/

namespace Acp.Generated

open Editor

/-- The byte the head of the cursor of `view` is at, if it has one. -/
def cursorHead (view : ViewId) : EditorM (Option Nat) := do
  match ← view.selection with
  | .ok selection =>
    return some ((selection.ranges[selection.primary]?.map (·.head)).getD 0)
  | .error _ =>
    return none

/-- The row of the cursor of `view` in `text`, if it has one. -/
def cursorRow (view : ViewId) (text : TextId) : EditorM (Option Nat) := do
  match ← cursorHead view with
  | some head =>
    return some (← text.pointOf head).row
  | none =>
    return none

/-- How many lines of the buffer `id`, whose text is `text`, the follow rule
reads (the module docs): the lines of the text, or, on a buffer with an
editable tail, those before the row the generated part's last `trailer`
bytes start on, with the byte the trailer starts at. -/
def followedLines (id : BufferId) (text : TextId) (trailer : Nat) : EditorM (Nat × Option Nat) := do
  if (((← editorState).buffer? id).bind (·.editableFrom)).isSome then
    let transcriptEnd := (← id.generatedEnd text) - trailer
    return ((← text.pointOf transcriptEnd).row, some transcriptEnd)
  else
    return (← text.lineCount, none)

/-- Runs `write` on the buffer `id` with each of its views keeping its
cursor's row, clamped to the text `write` leaves (the module docs): with
`follow`, a view whose cursor is on the last line, or the empty row after
it, moves to the new last line. On a buffer with an editable tail the
lines are those before the generated part's last `trailer` bytes, and a
view whose head is at or after them is in the input area: one in the tail
is left where the core keeps it, and one in the trailer keeps its distance
from the generated part's end. Nothing for a buffer there is none of. -/
def keepingCursors (id : BufferId) (follow : Bool) (write : EditorM Unit) (trailer : Nat := 0) :
    EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let (count, transcriptEnd) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
  let mut followers := #[]
  let mut kept := #[]
  let mut trailing := #[]
  for window in state.windows.filter (·.buffer == id) do
    if let some head← cursorHead window.id then
      if transcriptEnd.any (· ≤ head) then
        if head < generatedEnd then
          trailing := trailing.push (window.id, generatedEnd - head)
      else
        let row := (← text.pointOf head).row
        if follow && row + 1 ≥ count then
          followers := followers.push window.id
        else
          kept := kept.push (window.id, row)
  write
  let (count, _) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
  let last ← text.offsetOf { row := count - 1, column := 0 }
  for view in followers do
    Jumps.placeCursor view last
  for (view, row) in kept do
    Jumps.placeCursor view (← text.offsetOf ⟨min row (count - 1), 0⟩)
  for (view, back) in trailing do
    Jumps.placeCursor view (generatedEnd - back)

/-- Writes the buffer `id` whole from `rich` (`BufferId.setRichText`), each
view keeping its row (`keepingCursors`, the module docs). -/
def rewrite (id : BufferId) (rich : RichText) (follow : Bool) : EditorM Unit :=
  keepingCursors id follow (discard <| id.setRichText rich)

/-- Writes each of `writes`, the held bytes from its first to its second
written from its description, in the order given
(`BufferId.spliceRichText`), each view keeping its row (`keepingCursors`,
the module docs, its lines read before the generated part's last `trailer`
bytes on a buffer with an editable tail). The caller orders them so that
each one's offsets are those of the text before it. -/
def splice (id : BufferId) (writes : Array (Nat × Nat × RichText)) (follow : Bool)
    (trailer : Nat := 0) : EditorM Unit :=
  keepingCursors (trailer := trailer) id follow do
    for (start, stop, piece) in writes do
      discard <| id.spliceRichText start stop piece

end Acp.Generated
