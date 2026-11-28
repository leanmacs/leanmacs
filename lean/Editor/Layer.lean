import Editor.Gutter
import Editor.State
import Editor.Text

/-!
# Layers: spans and gutter marks that several owners set, carried through edits

A buffer's layers (`Buffer.layers`, `Editor/State.lean`, "Buffers") are
each one owner's spans and gutter marks, as byte ranges of the buffer's
text at the layer's revision, with the owner's priority. The owner sets its
layer whole (`EditorState.setLayer`); a view draws it at the revision it
shows, carried there through the text's log, so what a layer marks stays on
its text while its owner computes it again. Version control's gutter is one
owner (`Gutter.versionControlOwner`, `Editor/Gutter/Track.lean`), and the
package `lsp`'s diagnostics another.

## Carrying

A span and a mark are carried by the gutter's rule (`carryRange`, over
`Gutter.carry`, `Editor/Gutter.lean`, "The rules"):

- a start maps after an insertion at it, and a stop before;
- a range with bytes whose bytes were all deleted is dropped;
- an empty range maps after, and stays empty;
- a forgotten log, or a snapshot of a revision the log does not reach,
  draws nothing of the layer (`carried`).

After carrying, the loop clips spans as it clips a buffer's own
(`Loop.spansIn`, `Editor/Loop.lean`) and marks as the gutter does
(`Gutter.clipped`).

## The spans

`spansOf` lists every layer's carried spans, layer by layer in ascending
priority and in list order within a layer, so a higher priority's span is
drawn over a lower one's. The loop draws them after the buffer's own spans
and before what is not examined and the last search's matches
(`Editor/Loop.lean`, "Decorations").

## One mark a row

Layout draws a mark beside every row its range has a byte in, or the row
holding the offset of an empty one, so two marks on a row would overlap.
`resolve` keeps one a row, a pure function of the rows of the view's
range, which `marksOf` reads from the snapshot:

- the marks are taken in order of priority, highest first, then in list
  order within a layer;
- a mark keeps only its rows that no mark before it took, and a mark of
  several rows is cut into one mark for each run of rows it keeps;
- an empty mark on a taken row is dropped.

So a diagnostic's mark wins its row, and a version-control mark over rows
1 to 4 with a diagnostic's on row 2 is drawn on rows 1 and 3 to 4.

Pinned by `ModelTest.layerChecks`.
-/

namespace Editor.Layer

/-- The range `start` up to `stop` carried through `patch` by the gutter's
rule (`Gutter.carry`, the module docs): `none` when it had bytes and all
of them were deleted. -/
def carryRange (patch : Patch) (start stop : Nat) : Option (Nat × Nat) :=
  (Gutter.carry patch { start, stop, text := "", face := ⟨""⟩ }).map fun mark =>
    (mark.start, mark.stop)

/-- `span` carried through `patch` (`carryRange`). -/
def carrySpan (patch : Patch) (span : Decoration) : Option Decoration :=
  (carryRange patch span.start span.stop).map fun (start, stop) =>
    { span with
      start, stop }

/-- `layer`, a layer of `text`, carried to the revision `snapshot` shows
through the text's log (the module docs): `none` for a log that cannot say
what changed since its revision, or that does not reach the snapshot's. -/
def carried (text : TextId) (layer : Buffer.Layer) (snapshot : SnapshotId) :
    TextM (Option Buffer.Layer) := do
  let revision ← snapshot.revision
  if layer.revision == revision then
    return some layer
  try
    let patch ← text.changesSince layer.revision
    if patch.revision != revision then
      return none
    return some
        { layer with
          revision
          spans := layer.spans.filterMap (carrySpan patch)
          marks := layer.marks.filterMap (Gutter.carry patch) }
  catch _ =>
    return none

/-- The spans of `layers`, layers of `text`, as `snapshot` shows them
(the module docs, "The spans"): carried, layer by layer in ascending
priority and in list order within a layer; not yet clipped. -/
def spansOf (text : TextId) (layers : Array Buffer.Layer) (snapshot : SnapshotId) :
    TextM (Array Decoration) := do
  let mut spans := #[]
  for layer in layers.insertionSort (fun a b => a.priority < b.priority) do
    if layer.spans.isEmpty then
      continue
    let some layer ← carried text layer snapshot | continue
    spans := spans ++ layer.spans
  return spans

/-- The row of `offset`, among rows starting at `rows`, in order: the last
that starts at or before it, the first for an offset before them all. -/
def rowOf (rows : Array Nat) (offset : Nat) : Nat :=
  ((rows.toList.takeWhile (· ≤ offset)).length).pred

/-- The rows `mark` is drawn beside, among rows starting at `rows`: those its
range has a byte in, or the one holding its offset when it is empty, as the
first and the last. -/
def rowsOf (rows : Array Nat) (mark : GutterMark) : Nat × Nat :=
  if mark.start < mark.stop then (rowOf rows mark.start, rowOf rows (mark.stop - 1))
  else (rowOf rows mark.start, rowOf rows mark.start)

/-- One mark a row (the module docs, "One mark a row"), of `marks` in the
order they are taken in, highest priority first, over rows starting at
`rows`, in order: each keeps the rows no mark before it took, cut into one
mark for each run of them; an empty one on a taken row is dropped. -/
def resolve (rows : Array Nat) (marks : Array GutterMark) : Array GutterMark :=
  Id.run do
    let mut taken : Array Nat := #[]
    let mut kept : Array GutterMark := #[]
    for mark in marks do
      let (first, last) := rowsOf rows mark
      if mark.start == mark.stop then
        unless taken.contains first do
          kept := kept.push mark
          taken := taken.push first
        continue
      -- Each run of rows the mark keeps, as its first and last row.
      let mut runs : Array (Nat × Nat) := #[]
      for row in [first:last + 1] do
        if taken.contains row then
          continue
        match runs.back? with
        | some (start, stop) =>
          if stop + 1 == row then
            runs := runs.pop.push (start, row)
          else
            runs := runs.push (row, row)
        | none =>
          runs := runs.push (row, row)
      for (start, stop) in runs do
        kept :=
          kept.push
            { mark with
              start := if start == first then mark.start else rows[start]!
              stop := if stop == last then mark.stop else rows[stop + 1]! }
        for row in [start:stop + 1] do
          taken := taken.push row
    return kept

/-- The marks of `layers`, layers of `text`, as `snapshot` shows them from
`start` through `stop` of it (the module docs): each layer's carried and
clipped (`Gutter.clipped`), taken highest priority first, then one kept a
row over the rows of that range (`resolve`). -/
def marksOf (text : TextId) (layers : Array Buffer.Layer) (snapshot : SnapshotId)
    (start stop : Nat) : TextM (Array GutterMark) := do
  let mut marks := #[]
  for layer in layers.insertionSort (fun a b => a.priority > b.priority) do
    if layer.marks.isEmpty then
      continue
    let some layer ← carried text layer snapshot | continue
    marks := marks ++ Gutter.clipped layer.marks start stop
  if marks.isEmpty then
    return #[]
  let first := (← snapshot.pointOf start).row
  let last := (← snapshot.pointOf stop).row
  let rows ←
    (List.range (last + 1 - first)).toArray.mapM fun index => snapshot.offsetOf ⟨first + index, 0⟩
  return resolve rows marks

end Editor.Layer
