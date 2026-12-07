import Editor.Api
import Editor.RichText

/-!
# A buffer whose text acp generates

A permission queue buffer and an agents list are read-only, and acp writes
them from its stores after each change, inside `BufferId.writing`, so a
read-only buffer takes it: written whole from a rich-text description
(`Acp.Generated.rewrite`, `BufferId.setRichText`). The chat is a REPL
buffer, which the REPL writes (`docs/design/repl.md`), so nothing here
follows an end or knows an input region.

**Every view is kept** (`keepingCursors`). Around a write, each view of the
buffer keeps both ends of its selection and its top row, each at its row
and column, clamped to the new text: an end's or the scroll anchor's
point is read before the write and put back after it at the same row,
clamped to the last line, and the same column, clamped to that row's
length (`keptPoint`). The rule reads nothing else of the view, so a
cursor on the last line keeps its row as the text grows below it, as a
cursor on any other row does: no view follows a write. A rewrite of the
range that holds the scroll anchor, which a whole write sends to the
range's start, so moves neither the top row nor the cursor; when a row is
added above a view, both keep their row numbers. A selection being made
(`v` and a motion) keeps the text between its ends when the write
rewrote none of it.

Its cost: per view, two text requests to read its anchor and up to three
to put it back. A refusal of a scroll read or placement (a given-up
marker) is dropped for that view.

Pinned by `AcpTest.generatedChecks` (`keptPoint`).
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

/-- Where a kept view's scroll anchor, or an end of its selection, goes
back to after a write: at `row`, clamped to the last of `count` lines, and
at `column`, clamped to `rowLength`, the length of that clamped row (the
module docs). -/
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

/-- The ends of a kept view's selection, read before a write. -/
structure KeptEnds where
  /-- The point of the head of the selection's primary range. -/
  head : Point
  /-- The point of its anchor. -/
  anchor : Point

/-- Places the selection of the kept view `view` back at `ends`, read
before the write, each end as `keptOffset` keeps it, as one range with its
shape kept (the module docs). -/
def keepSelection (view : ViewId) (text : TextId) (count : Nat) (ends : KeptEnds) : EditorM Unit :=
  do
  let .ok selection ← view.selection | return
  let anchor ← keptOffset text count ends.anchor
  let head ← keptOffset text count ends.head
  discard <|
      view.select
        { selection with
          ranges := #[⟨anchor, head⟩], primary := 0 }

/-- Runs `write` on the buffer `id` with each of its views keeping both
ends of its selection and its top row, each at its row and column,
clamped to the text `write` leaves (the module docs). Nothing for a buffer
there is none of. -/
def keepingCursors (id : BufferId) (write : EditorM Unit) : EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let mut kept := #[]
  for window in state.windows.filter (·.buffer == id) do
    let .ok selection ← window.id.selection | continue
    let some range := selection.ranges[selection.primary]? | continue
    let ends : KeptEnds :=
      { head := ← text.pointOf range.head, anchor := ← text.pointOf range.anchor }
    kept := kept.push (window.id, ends, ← anchorPoint window.id text)
  write
  let count ← text.lineCount
  for (view, ends, _) in kept do
    keepSelection view text count ends
  for (view, _, point?) in kept do
    if let some point := point? then
      keepAnchor view text count point

/-- Writes the buffer `id` whole from `rich` (`BufferId.setRichText`), each
view keeping its row (`keepingCursors`, the module docs). -/
def rewrite (id : BufferId) (rich : RichText) : EditorM Unit :=
  keepingCursors id (discard <| id.setRichText rich)

end Acp.Generated
