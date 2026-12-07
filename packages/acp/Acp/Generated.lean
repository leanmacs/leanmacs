import Acp.Generated.Follow
import Editor.Api
import Editor.Jumps
import Editor.RichText
import Editor.Scroll

/-!
# A buffer whose text acp generates

A conversation buffer, a permission queue buffer and an agents list are
read-only, and acp writes them from its stores after each change, inside
`BufferId.writing`, so a read-only buffer takes it: written whole from a
rich-text description (`Acp.Generated.rewrite`, `BufferId.setRichText`), or
spliced item by item, each write rewriting one byte range
(`Acp.Generated.splice`, `BufferId.spliceRichText`). Around either, each
view of the buffer keeps both ends of its selection, each at its row and
column, clamped to the new text (`keepingCursors`): a cursor keeps its
column, and a selection being made (`v` and a motion) keeps the text
between its ends when the write rewrote none of it. A buffer that follows
its end (a conversation's) moves a view whose cursor, collapsed, was on the
last line, or the empty row after it, to the new last line instead; a
view whose selection is not collapsed is kept there too, so streamed
output does not take a selection away. The core reports no view's Vim
state here, so a selection just begun with `v` and not yet extended is
collapsed and still follows: a known limit.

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

The sort of the views, and the arithmetic below, are the pure rules of
`Acp/Generated/Follow.lean`; this module reads the views and places them.

## What a view shows

After a write, and after the loop's follow before the next scene
(`Loop.followed`, `Scroll.follow`, which this leaves as it is and runs
before):

- The **transcript's last row** is the visual row that holds its last byte,
  `transcriptEnd - 1`, the transcript's final line feed; on a buffer with
  no tail, the text's last byte.
- **A view shows the newest output** when that row's start
  (`Scroll.Area.rowStart`) is the start of one of the rows it shows from its
  anchor (`Scroll.Area.rows`).
- **A view keeps its scroll position** when its anchor is at the same row
  and column of the text as before the write.

A view that follows, one whose cursor is on the transcript's last line or
in the input area (the region or the trailer), has its scroll anchor kept
when it shows the newest output, the least movement, and otherwise placed
so that the row of the later of its cursor and the transcript's last byte
is its last row (`Scroll.lineTo .bottom`): for a view in the input area
that is its cursor's row, the transcript's last row above it, and for one
on the last line that line's last row, the cursor at its start above it.
The loop's follow then holds the cursor and the margin as it always does.
When the rows from the transcript's last row to the cursor's do not fit
the view (a draft taller than the view, or one line taller than it), the
cursor's row wins, as it does for every view. A view with no text rows (no
rectangle, or no height above its bottom row) is not asked about, so no
snapshot is taken and no request made for it, as the loop's follow skips
it.

Every other view keeps its top row as it keeps its cursor's: its anchor's
point is read before the write and the anchor put back after it at that
row, clamped to the last line, and that column, clamped to the row's
length. A rewrite of the range that holds the anchor, which sends it to the
range's start, a chunk's splice or a whole write, so moves neither the top
row nor the cursor. It is the row rule the cursor keeps: when the header
gains a row above the view, both keep their row numbers. It holds for every
buffer written here, the permission queue and the agents list too.

Its cost: per following view with rows, one snapshot and two to four
display requests; per kept view, two text requests to read its anchor and
up to three to put it back. A refusal of a scroll read or placement (a
given-up marker) is dropped for that view, as the loop's follow drops it.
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

/-- Where a kept view's scroll anchor, or an end of its selection, goes
back to after a write: at `row`, clamped to the last of `count` lines, and
at `column`, clamped to `rowLength`, the length of that clamped row (the
module docs, "What a view shows"). -/
def keptPoint (row column count rowLength : Nat) : Nat × Nat :=
  (min row (count - 1), min column rowLength)

/-- The point of the scroll anchor of the view `view`, if it has one that
was not given up. -/
def anchorPoint (view : ViewId) (text : TextId) : EditorM (Option Point) := do
  let some target := (← editorState).target? view | return none
  match ← observing target.anchor with
  | .ok anchor =>
    return some (← text.pointOf anchor.offset)
  | .error _ =>
    return none

/-- The offset `point`, a point read before a write, is kept at after it:
its row clamped to the `count` lines and its column to that row's length
(`keptPoint`, the module docs). -/
def keptOffset (text : TextId) (count : Nat) (point : Point) : EditorM Nat := do
  let row := min point.row (count - 1)
  let start ← text.offsetOf ⟨row, 0⟩
  let (row, column) := keptPoint row point.column count ((← text.motion .lineEnd start) - start)
  (observing (text.offsetOf ⟨row, column⟩)).map fun placed => placed.toOption.getD start

/-- Places the scroll anchor of the kept view `view` back at `point`, its
point before the write, as `keptOffset` keeps it. A refusal is dropped. -/
def keepAnchor (view : ViewId) (text : TextId) (count : Nat) (point : Point) : EditorM Unit := do
  let some target := (← editorState).target? view | return
  let offset ← keptOffset text count point
  discard <| observing (target.scrollTo offset)

/-- The ends of a kept view's selection, read before a write: the point of
its head, and of its anchor when the anchor is outside the input area. -/
structure KeptEnds where
  /-- The point of the head of the selection's primary range. -/
  head : Point
  /-- The point of its anchor; `none` when the anchor is in the input area,
  where the core keeps it. -/
  anchor : Option Point

/-- Places the selection of the kept view `view` back at `ends`, read
before the write, each end as `keptOffset` keeps it, as one range with its
shape kept; an anchor in the input area is left where the core kept it
(the module docs, "A kept view's selection"). -/
def keepSelection (view : ViewId) (text : TextId) (count : Nat) (ends : KeptEnds) : EditorM Unit :=
  do
  let .ok selection ← view.selection | return
  let some range := selection.ranges[selection.primary]? | return
  let anchor ←
    match ends.anchor with
    | some point =>
      keptOffset text count point
    | none =>
      pure range.anchor
  let head ← keptOffset text count ends.head
  discard <|
      view.select
        { selection with
          ranges := #[⟨anchor, head⟩], primary := 0 }

/-- Has the following view `view` show the newest output (the module docs,
"What a view shows"): with its anchor kept when the row that holds `last`,
the transcript's last byte, is among the rows it shows, and otherwise
placed so that the row of the later of its cursor and `last` is its last
row (`Scroll.lineTo .bottom`). A view with no text rows is not asked
about, and a refusal is dropped. -/
def showNewest (view : ViewId) (last : Nat) : EditorM Unit := do
  let state ← editorState
  let some rect := state.rect? view | return
  if rect.height ≤ state.bottomRow view then
    return
  let some target := state.target? view | return
  let some head ← cursorHead view | return
  discard <|
      observing <|
      target.onArea fun area => do
        let anchor ← target.anchor
        let rows ← area.rows anchor.offset
        if Follow.shown (rows.map (·.start)) (← area.rowStart last) then
          return
        if let some offset← Scroll.lineTo .bottom area (Follow.target head last) then
          target.scrollTo offset

/-- Runs `write` on the buffer `id` with each of its views keeping both
ends of its selection, each at its row and column, and its top row,
clamped to the text `write` leaves (the module docs): with `follow`, a
view whose selection is collapsed and whose cursor is on the last line, or
the empty row after it, moves to the new last line. On a buffer with an
editable tail the lines are those before the generated part's last
`trailer` bytes, and a view whose head is at or after them is in the input
area: one in the tail is left where the core keeps it, and one in the
trailer keeps its distance from the generated part's end. A view that
follows, on the last line or in the input area, then has its scroll placed
so that the transcript's newest row is shown. Nothing for a buffer there is
none of. -/
def keepingCursors (id : BufferId) (follow : Bool) (write : EditorM Unit) (trailer : Nat := 0) :
    EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let (count, transcriptEnd) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
  let mut followers := #[]
  let mut kept := #[]
  let mut trailing := #[]
  let mut region := #[]
  for window in state.windows.filter (·.buffer == id) do
    let .ok selection ← window.id.selection | continue
    let some range := selection.ranges[selection.primary]? | continue
    let head := range.head
    let headPoint ←
      if Follow.inInput head transcriptEnd then
        pure ⟨0, 0⟩
      else
        text.pointOf head
    match
      Follow.kind follow head headPoint.row count transcriptEnd generatedEnd (collapsed :=
        range.anchor == head) with
    | .region =>
      region := region.push window.id
    | .trailer back =>
      trailing := trailing.push (window.id, back)
    | .follows =>
      followers := followers.push window.id
    | .kept _ =>
      let anchor ←
        if Follow.inInput range.anchor transcriptEnd then
          pure none
        else
          pure (some (← text.pointOf range.anchor))
      kept :=
        kept.push
          (window.id, { head := headPoint, anchor : KeptEnds }, ← anchorPoint window.id text)
  write
  let (count, transcriptEnd) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
  let last ← text.offsetOf { row := count - 1, column := 0 }
  for view in followers do
    Jumps.placeCursor view last
  for (view, ends, _) in kept do
    keepSelection view text count ends
  for (view, back) in trailing do
    Jumps.placeCursor view (generatedEnd - back)
  for (view, _, point?) in kept do
    if let some point := point? then
      keepAnchor view text count point
  let following := followers ++ trailing.map (·.1) ++ region
  if following.isEmpty then
    return
  let lastByte ←
    match transcriptEnd with
    | some transcriptEnd =>
      pure (transcriptEnd - 1)
    | none =>
      pure ((← text.byteLength) - 1)
  for view in following do
    showNewest view lastByte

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
