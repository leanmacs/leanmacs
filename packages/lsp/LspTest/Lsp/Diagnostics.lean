import Lsp.Diagnostics
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics.lean`

`diagnosticsChecks`: each severity's letter and faces; the layer of a
report's items, one mark a row in its most severe item's letter and mark
face, none for a row of hints alone, an empty item's mark empty, the spans
ordered hint to error; the carry of items through a patch; and the counts,
hints left out. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Lsp
open Lsp.Diagnostics

/-- An item over `start` up to `stop` of `severity`. -/
def itemOf (start stop : Nat) (severity : LspApi.Severity) (message : String := "m") :
    Reported.Item :=
  { start, stop, severity, message }

/-- `item` placed on `row`, which stops at `rowStop`. -/
def placedAt (item : Reported.Item) (row rowStop : Nat) : Placed :=
  { item, row, rowStop }

/-- A patch of one edit: the bytes `start` up to `stop` replaced by `count`
bytes, from revision 0 to 1. -/
def onePatch (start stop count : Nat) : Patch :=
  { since := 0, revision := 1
    edits :=
      #[{ old := { start, stop, startPoint := ⟨0, 0⟩, stopPoint := ⟨0, 0⟩ }
          new := { start, stop := start + count, startPoint := ⟨0, 0⟩, stopPoint := ⟨0, 0⟩ } }] }

/-- The checks of how diagnostics are drawn, carried and counted. -/
def diagnosticsChecks : List Check :=
  [{  name :=
        "an error is marked E, a warning W and information i, each in its mark face; a hint has no letter and its mark face is information's; and the span faces are the four diagnostic faces"
      run :=
        pure <|
          [LspApi.Severity.error, .warning, .information, .hint].map Severity.letter ==
              [some "E", some "W", some "i", none] &&
            [LspApi.Severity.error, .warning, .information, .hint].map
                (fun s => (Severity.markFace s).name) ==
              ["diagnostic-mark.error", "diagnostic-mark.warning", "diagnostic-mark.info",
                "diagnostic-mark.info"] &&
            [LspApi.Severity.error, .warning, .information, .hint].map
                (fun s => (Severity.face s).name) ==
              ["diagnostic-error", "diagnostic-warning", "diagnostic-info", "diagnostic-hint"] },
    { name :=
        "a row holding an error, a warning and a hint carries one mark, E in diagnostic-mark.error, from its first start to its furthest stop, and its spans run hint, warning, error"
      run :=
          let layer :=
          layerOf 3
            #[placedAt (itemOf 4 6 .warning) 1 10, placedAt (itemOf 2 5 .error) 1 10,
              placedAt (itemOf 7 9 .hint) 1 10]
          saw
          (layer.owner == owner && layer.priority == priority && layer.revision == 3 &&
            layer.marks ==
              #[{ start := 2, stop := 6, text := "E", face := ⟨"diagnostic-mark.error"⟩ }] &&
            layer.spans ==
              #[{ start := 7, stop := 9, face := ⟨"diagnostic-hint"⟩ },
                { start := 4, stop := 6, face := ⟨"diagnostic-warning"⟩ },
                { start := 2, stop := 5, face := ⟨"diagnostic-error"⟩ }])
          s!"{repr layer}" },
    { name :=
        "a row of hints alone has no mark, an information item is marked i, and a mark running past its row's end is cut there"
      run :=
        pure <|
          let hints := layerOf 0 #[placedAt (itemOf 0 2 .hint) 0 4]
          let info := layerOf 0 #[placedAt (itemOf 5 20 .information) 1 9]
          hints.marks.isEmpty && hints.spans.size == 1 &&
            info.marks ==
              #[{ start := 5, stop := 9, text := "i", face := ⟨"diagnostic-mark.info"⟩ }] &&
            info.spans == #[{ start := 5, stop := 20, face := ⟨"diagnostic-info"⟩ }] },
    { name :=
        "an item whose range is empty draws no underline and gives an empty mark, and the marks are listed errors first"
      run :=
        pure <|
          let layer :=
            layerOf 0 #[placedAt (itemOf 2 3 .warning) 0 4, placedAt (itemOf 6 6 .error) 1 7]
          layer.spans == #[{ start := 2, stop := 3, face := ⟨"diagnostic-warning"⟩ }] &&
            layer.marks ==
              #[{ start := 6, stop := 6, text := "E", face := ⟨"diagnostic-mark.error"⟩ },
                { start := 2, stop := 3, text := "W", face := ⟨"diagnostic-mark.warning"⟩ }] },
    { name :=
        "carried moves items across an insertion above them, to the patch's revision, and drops one whose bytes were all deleted"
      run :=
        pure <|
          let reported : Reported :=
            { revision := 0, items := #[itemOf 4 6 .error, itemOf 1 2 .warning] }
          let moved := carried (onePatch 0 0 3) reported
          let deleted := carried (onePatch 1 2 0) reported
          moved == { revision := 1, items := #[itemOf 7 9 .error, itemOf 4 5 .warning] } &&
            deleted == { revision := 1, items := #[itemOf 3 5 .error] } },
    { name := "the counts are of errors, warnings and information, hints left out"
      run :=
        pure <|
          counts
              { revision := 0
                items :=
                  #[itemOf 0 1 .error, itemOf 0 1 .warning, itemOf 0 1 .warning,
                    itemOf 0 1 .information, itemOf 0 1 .hint] } ==
            (1, 2, 1) }]

end LspTest
