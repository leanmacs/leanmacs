import Editor.Api
import Editor.Jumps
import Editor.Scroll
import Repl.Generated.Follow
import Repl.Redraw

/-!
# A REPL buffer's views around a write

A REPL buffer is read-only, and the REPL writes its generated part from its
record after each change (`Repl.lean`, `redraw`), as a redraw's writes
(`Repl/Redraw.lean`), each one `BufferId.spliceRichText`, applied in order
(`keepingCursors`). Around the writes, each view of the buffer keeps both
ends of its selection and its top row on the text they were on, or, inside
a rewritten range, at their row and column within it, clamped
(`Follow.through`), unless its cursor is in the input area, on the
marker's row or in the region: such a view follows, its cursor left where
the core keeps it against the region and its scroll placed so that the
transcript's newest row is shown. `keepingCursors` answers each kept
view's head before and after the writes, which a send's landing is moved
by (`Landing.moved`).
Lifted from acp's (`packages/acp/Acp/Generated.lean`), with only the input
area following: a cursor on the transcript's last line is kept, so a reply
being read is not scrolled away (`Repl/Generated/Follow.lean`). The sort of
the views and the arithmetic are that module's pure rules; this module
reads the views and places them.

## What a view shows

- The **transcript's last row** is the visual row that holds its last
  byte, `transcriptEnd - 1`, the transcript's final line feed.
- **A view shows the newest output** when that row's start
  (`Scroll.Area.rowStart`) is the start of one of the rows it shows from
  its anchor (`Scroll.Area.rows`; `lastShown`).
- **A following view** has its scroll anchor kept when it shows the newest
  output, and otherwise placed so that the row of the later of its cursor
  and the transcript's last byte is its last row (`Scroll.lineTo .bottom`;
  `showNewest`). A view with no text rows is not asked about.
- **A kept view** has its anchor's offset and point read before the writes
  and placed after them through every write (`Follow.through`,
  `keepAnchor`): kept on its text outside the rewritten ranges, and inside
  one at its row, clamped to the last line, and its column, clamped to the
  row's length, so a rewrite of the range that holds it moves neither its
  top row nor its cursor, and a rewrite above it moves both with the text.

A refusal of a scroll read or placement is dropped for that view, as the
loop's follow drops it.
-/

namespace Repl.Generated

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

/-- How many lines of the buffer `id`, whose text is `text`, are the
transcript's, with the byte the transcript ends at: on a buffer with an
editable tail, the lines before the row the generated part's last `trailer`
bytes start on; on any other, the text's lines, and none. -/
def followedLines (id : BufferId) (text : TextId) (trailer : Nat) : EditorM (Nat × Option Nat) := do
  if (((← editorState).buffer? id).bind (·.editableFrom)).isSome then
    let transcriptEnd := (← id.generatedEnd text) - trailer
    return ((← text.pointOf transcriptEnd).row, some transcriptEnd)
  else
    return (← text.lineCount, none)

/-- The offset and point of the scroll anchor of the view `view`, if it has one
that was not given up. -/
def anchorAt (view : ViewId) (text : TextId) : EditorM (Option (Nat × Point)) := do
  let some target := (← editorState).target? view | return none
  match ← observing target.anchor with
  | .ok anchor =>
    return some (anchor.offset, ← text.pointOf anchor.offset)
  | .error _ =>
    return none

/-- The offset `point`, a point read before a write, is kept at after it:
its row clamped to the `count` lines and its column to that row's length
(`Follow.keptPoint`). -/
def keptOffset (text : TextId) (count : Nat) (point : Point) : EditorM Nat := do
  let row := min point.row (count - 1)
  let start ← text.offsetOf ⟨row, 0⟩
  let (row, column) :=
    Follow.keptPoint row point.column count ((← text.motion .lineEnd start) - start)
  (observing (text.offsetOf ⟨row, column⟩)).map fun placed => placed.toOption.getD start

/-- The offset a kept point at `offset`, on `point` before the writes
`spliced`, is placed at after them (`Follow.through`): at the offset it
gives, or at the row and column it gives, kept by `keptOffset` over the
`count` lines. -/
def placedThrough (text : TextId) (count : Nat) (spliced : Array Follow.Spliced) (offset : Nat)
    (point : Point) : EditorM Nat :=
  match Follow.through spliced offset point.row point.column with
  | .at placed => pure placed
  | .point row column => keptOffset text count ⟨row, column⟩

/-- The ends of a kept view's selection, read before the writes, each as its
offset and point. -/
structure KeptEnds where
  /-- The head of the selection's primary range. -/
  head : Nat × Point
  /-- Its anchor; `none` when the anchor is in the input area, where the core
  keeps it. -/
  anchor : Option (Nat × Point)

/-- Places the selection of the kept view `view` back at `ends`, read before
the writes `spliced`, each end as `placedThrough` places it, as one range
with its shape kept; an anchor in the input area is left where the core
kept it. The head's offset after, if the selection was placed. -/
def keepSelection (view : ViewId) (text : TextId) (count : Nat) (spliced : Array Follow.Spliced)
    (ends : KeptEnds) : EditorM (Option Nat) := do
  let .ok selection ← view.selection | return none
  let some range := selection.ranges[selection.primary]? | return none
  let anchor ←
    match ends.anchor with
    | some (offset, point) =>
      placedThrough text count spliced offset point
    | none =>
      pure range.anchor
  let head ← placedThrough text count spliced ends.head.1 ends.head.2
  discard <|
      view.select
        { selection with
          ranges := #[⟨anchor, head⟩], primary := 0 }
  return some head

/-- Places the scroll anchor of the kept view `view` back at `anchor`, its
offset and point before the writes `spliced`, as `placedThrough` places it.
A refusal is dropped. -/
def keepAnchor (view : ViewId) (text : TextId) (count : Nat) (spliced : Array Follow.Spliced)
    (anchor : Nat × Point) : EditorM Unit := do
  let some target := (← editorState).target? view | return
  let offset ← placedThrough text count spliced anchor.1 anchor.2
  discard <| observing (target.scrollTo offset)

/-- Whether the view `view` shows the row that holds `last`, the
transcript's last byte (the module docs); none for a view with no text
rows, or one whose scroll cannot be read. -/
def lastShown (view : ViewId) (last : Nat) : EditorM (Option Bool) := do
  let state ← editorState
  let some rect := state.rect? view | return none
  if rect.height ≤ state.bottomRow view then
    return none
  let some target := state.target? view | return none
  match
    ←
      observing <|
          target.onArea fun area => do
            let anchor ← target.anchor
            let rows ← area.rows anchor.offset
            return Follow.shown (rows.map (·.start)) (← area.rowStart last) with
  | .ok shown =>
    return shown
  | .error _ =>
    return none

/-- Has the following view `view` show the newest output (the module docs):
with its anchor kept when the row that holds `last`, the transcript's last
byte, is among the rows it shows, and otherwise placed so that the row of
the later of its cursor and `last` is its last row (`Scroll.lineTo
.bottom`). A view with no text rows is not asked about, and a refusal is
dropped. -/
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

/-- Puts the top row of the view `view` at the row that holds `offset`
(`Scroll.lineTo .top`, Vim's `z t`). A view with no text rows is not asked
about, and a refusal is dropped. -/
def scrollToTop (view : ViewId) (offset : Nat) : EditorM Unit := do
  let state ← editorState
  let some rect := state.rect? view | return
  if rect.height ≤ state.bottomRow view then
    return
  let some target := state.target? view | return
  discard <|
      observing <|
      target.onArea fun area => do
        if let some top← Scroll.lineTo .top area offset then
          target.scrollTo top

/-- The last byte of the transcript of the buffer `id`, whose text is
`text` and whose generated part ends with `trailer` bytes after the
transcript, if the transcript holds any. -/
def lastByte (id : BufferId) (text : TextId) (trailer : Nat) : EditorM (Option Nat) := do
  match (← followedLines id text trailer).2 with
  | some transcriptEnd =>
    return if transcriptEnd == 0 then none else some (transcriptEnd - 1)
  | none =>
    let length ← text.byteLength
    return if length == 0 then none else some (length - 1)

/-- Applies `writes`, a redraw's, in descending start, each one
`BufferId.spliceRichText`, to the buffer `id`, with each of its views
keeping both ends of its selection and its top row as `Follow.through`
places them (the module docs). The lines are those before the generated
part's last `trailer` bytes, and a view whose head is at or after them is
in the input area: one in the tail is left where the core keeps it, and one
in the trailer keeps its distance from the generated part's end; each then
has its scroll placed so that the transcript's newest row is shown. Answers
each kept view's number with its head before and after the writes; nothing
for a buffer there is none of. -/
def keepingCursors (id : BufferId) (writes : Array Redraw.Write) (trailer : Nat := 0) :
    EditorM (Array (Nat × Nat × Nat)) := do
  let .ok text ← id.text | return #[]
  let state ← editorState
  let (_, transcriptEnd) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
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
    match Follow.kind head headPoint.row transcriptEnd generatedEnd with
    | .region =>
      region := region.push window.id
    | .trailer back =>
      trailing := trailing.push (window.id, back)
    | .kept _ =>
      let anchor ←
        if Follow.inInput range.anchor transcriptEnd then
          pure none
        else
          pure (some (range.anchor, ← text.pointOf range.anchor))
      kept :=
        kept.push
          (window.id, { head := (head, headPoint), anchor : KeptEnds }, ← anchorAt window.id text)
  let mut spliced : Array Follow.Spliced := #[]
  for write in writes do
    spliced :=
      spliced.push
        { start := write.start, stop := write.stop, startRow := (← text.pointOf write.start).row
          stopRow := (← text.pointOf write.stop).row, length := write.piece.text.utf8ByteSize
          rows := Follow.rowsOf write.piece.text }
  for write in writes do
    discard <| id.spliceRichText write.start write.stop write.piece
  let (count, _) ← followedLines id text trailer
  let generatedEnd ← id.generatedEnd text
  let mut moves := #[]
  for (view, ends, _) in kept do
    if let some head← keepSelection view text (max count 1) spliced ends then
      moves := moves.push (view.index, ends.head.1, head)
  for (view, back) in trailing do
    Jumps.placeCursor view (generatedEnd - back)
  for (view, _, anchor?) in kept do
    if let some anchor := anchor? then
      keepAnchor view text (max count 1) spliced anchor
  let following := trailing.map (·.1) ++ region
  if following.isEmpty then
    return moves
  let some last ← lastByte id text trailer | return moves
  for view in following do
    showNewest view last
  return moves

end Repl.Generated
