import Editor.Test.Models
import Editor.Text
import Lsp.Positions
import LspTest.Check

/-!
# Model tests: `Lsp/Positions.lean`

`positionsChecks`: a server's positions as offsets of a snapshot, on the
text model: in a two-line text whose second line holds `→`, `×` and `·`, the
UTF-16 position of `·` is its byte offset, and the offset goes back to the
position; a character past its line's end is the line's end; a line past
the last is the text's end; and a UTF-8 position counts bytes, snapped to a
character's start. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open LspApi

/-- The text the checks convert in: `·` is at byte 13 of its second line,
and 10 code units into it. -/
def arrowsText : String :=
  "first\na → b × c · d\n"

/-- What `program` answers over a snapshot of `arrowsText`, on the text
model. -/
def onArrows {α : Type} (program : SnapshotId → TextM α) : Option α :=
  onTextModel do
    let text ← createText arrowsText
    program (← text.snapshot)

/-- The checks of a server's positions as offsets. -/
def positionsChecks : List Check :=
  [{  name :=
        "the UTF-16 position of · in a line holding →, × and · is the byte offset of ·, and the offset goes back to the position"
      run :=
        pure <|
          onArrows
              (fun snapshot => do
                let offset ← Lsp.Positions.offsetOf snapshot .utf16 { line := 1, character := 10 }
                let back ← Lsp.Positions.positionOf snapshot .utf16 offset
                let middle := (← snapshot.slice offset (offset + 2))
                return (offset, back, middle)) ==
            some (19, { line := 1, character := 10 }, "·") },
    { name :=
        "a character past its line's end is the line's end, and a line past the last the text's end"
      run :=
        pure <|
          onArrows
              (fun snapshot => do
                return (← Lsp.Positions.offsetOf snapshot .utf16 { line := 1, character := 99 },
                    ← Lsp.Positions.offsetOf snapshot .utf16 { line := 9, character := 0 },
                    ← snapshot.byteLength)) ==
            some (23, 24, 24) },
    { name := "a UTF-8 position counts bytes, snapped to the start of the character it is inside"
      run :=
        pure <|
          onArrows
              (fun snapshot => do
                return (← Lsp.Positions.offsetOf snapshot .utf8 { line := 1, character := 13 },
                    ← Lsp.Positions.offsetOf snapshot .utf8 { line := 1, character := 14 },
                    ← Lsp.Positions.positionOf snapshot .utf8 19)) ==
            some (19, 19, { line := 1, character := 13 }) }]

end LspTest
