import Editor.Layer
import Editor.Scene
import Editor.State
import Lsp.Reported

/-!
# Diagnostics drawn: the layer, the carry and the counts

The pure rules of how the package `lsp` draws a document's diagnostics
(`docs/design/language-servers.md`, "Diagnostics shown, as built"): the
store is the buffer's `lsp-diagnostics` (`Lsp/Reported.lean`), and each
report is drawn as the buffer's layer of `owner` (`Buffer.layers`,
`Editor/Layer.lean`), at the report's revision, which the core carries to
the revision each view shows.

- **The faces.** A diagnostic's range is drawn in its severity's face
  (`Severity.face`): `diagnostic-error`, `diagnostic-warning`,
  `diagnostic-info`, `diagnostic-hint`, each an underline alone, so the
  syntax colours under it stay. Its gutter mark, the mode line's count of
  it and its header in the float are drawn in its mark face
  (`Severity.markFace`): `diagnostic-mark.error`, `.warning` and `.info`,
  a hint's being information's.
- **A diagnostic's line** is the row of its start. A multi-line error marks
  only its first row, while its underline covers all of it.
- **The layer** (`layerOf`), of the items placed against the report's
  snapshot (`Placed`): every item's span, ordered hint, information,
  warning, error, so a more severe span is over a less severe one; and one
  mark a row that holds the start of an item that is not a hint, saying
  the row's most severe item's letter (`E`, `W`, `i`) in its mark face,
  from the row's first start to the furthest stop of those items, cut at
  the row's end. So the mark follows its text, and is dropped when that is
  deleted. The marks are listed errors first, so `Layer.resolve` keeps the
  `E` of two rows joined. A row of hints alone has no mark; an item whose
  range is empty draws no underline, and a mark of its own empty.
- **Its priority** is `priority`, above version control's
  (`Gutter.versionControlPriority`), so a diagnostic's mark wins its row.
- **The carry** (`carried`): the report's items carried through a patch by
  the core's rule (`Layer.carryRange`), an item whose bytes were all
  deleted dropped, so the echo, `diagnostic-show` and the layer agree.
- **The counts** (`counts`) are of the errors, warnings and information as
  reported; hints are not counted.

Pinned by `LspTest.diagnosticsChecks`.
-/

namespace Lsp.Diagnostics

open Editor
open LspApi (Severity)

/-- The owner of the package's layer of a buffer. -/
def owner : String :=
  "lsp"

/-- The priority of the package's layer: above version control's, so a
diagnostic's mark wins its row. -/
def priority : Nat :=
  10

/-- The name of the mode-line segment of a buffer's counts. -/
def segmentName : String :=
  "diagnostics"

/-- The name of the mode-line segment of a buffer's session's state. -/
def serverSegmentName : String :=
  "language-server"

/-- How severe a severity is: an error the most, a hint the least. -/
def rank : Severity → Nat
  | .error => 3
  | .warning => 2
  | .information => 1
  | .hint => 0

/-- The letter of a severity's gutter mark; none for a hint, which is drawn
by its underline alone. -/
def Severity.letter : Severity → Option String
  | .error => some "E"
  | .warning => some "W"
  | .information => some "i"
  | .hint => none

/-- The face a severity's range is drawn in. -/
def Severity.face : Severity → FaceName
  | .error => ⟨"diagnostic-error"⟩
  | .warning => ⟨"diagnostic-warning"⟩
  | .information => ⟨"diagnostic-info"⟩
  | .hint => ⟨"diagnostic-hint"⟩

/-- The face a severity's gutter mark, its count and its header are drawn
in: a hint's is information's. -/
def Severity.markFace : Severity → FaceName
  | .error => ⟨"diagnostic-mark.error"⟩
  | .warning => ⟨"diagnostic-mark.warning"⟩
  | .information | .hint => ⟨"diagnostic-mark.info"⟩

/-- An item placed against its report's snapshot: the row its start is on,
and the offset that row stops at, its line break included. -/
structure Placed where
  /-- The item. -/
  item : Reported.Item
  /-- The row of its start. -/
  row : Nat
  /-- Where that row stops: the next row's start, or the text's end. -/
  rowStop : Nat
  deriving DecidableEq, Repr

/-- `items` ordered by `rank`, least first, those of a rank in their order. -/
def bySeverity (items : Array Reported.Item) : Array Reported.Item :=
  items.insertionSort fun a b => rank a.severity < rank b.severity

/-- The mark of the row of `first`, whose items, not hints, are `row`
(the module docs): the most severe one's letter in its mark face, from the
row's first start to the furthest stop, cut at the row's end. -/
def rowMark (row : Array Placed) : Option GutterMark := do
  let first ← row[0]?
  let worst :=
    row.foldl
      (fun worst placed =>
        if rank placed.item.severity > rank worst.severity then placed.item else worst)
      first.item
  let text ← Severity.letter worst.severity
  let start := row.foldl (fun start placed => min start placed.item.start) first.item.start
  let stop := row.foldl (fun stop placed => max stop placed.item.stop) first.item.stop
  return { start, stop := max start (min stop first.rowStop), text,
           face := Severity.markFace worst.severity }

/-- The layer of a report at `revision` whose items are `placed` (the module
docs): its spans, hint to error, and one mark a row of an item that is not
a hint, errors first; of `owner`, at `priority`. -/
def layerOf (revision : Nat) (placed : Array Placed) : Buffer.Layer :=
  let spans :=
    ((bySeverity (placed.map (·.item))).filter fun item => item.start < item.stop).map fun item =>
      { start := item.start, stop := item.stop, face := Severity.face item.severity }
  let marked := placed.filter fun placed => placed.item.severity != .hint
  let rows :=
    marked.foldl
      (fun rows placed => if rows.contains placed.row then rows else rows.push placed.row) #[]
  let marks := rows.filterMap fun row => rowMark (marked.filter (·.row == row))
  let ranked (mark : GutterMark) : Nat :=
    if mark.text == "E" then 2 else if mark.text == "W" then 1 else 0
  { owner, revision, spans, priority
    marks := marks.insertionSort fun a b => ranked a > ranked b }

/-- `reported`'s items carried through `patch`, at the patch's revision (the
module docs): each by the core's rule, one whose bytes were all deleted
dropped. -/
def carried (patch : Patch) (reported : Reported) : Reported :=
  { revision := patch.revision
    items :=
      reported.items.filterMap fun item =>
        (Layer.carryRange patch item.start item.stop).map fun (start, stop) =>
          { item with
            start, stop } }

/-- How many errors, warnings and information `reported` holds, as
reported; hints are not counted. -/
def counts (reported : Reported) : Nat × Nat × Nat :=
  let count (severity : Severity) := (reported.items.filter (·.severity == severity)).size
  (count .error, count .warning, count .information)

end Lsp.Diagnostics
