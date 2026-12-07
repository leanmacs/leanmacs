import Acp.Generated
import AcpTest.Check

/-!
# Model tests: `Acp/Generated.lean`

`generatedChecks`: where an end of a view's selection, or its scroll
anchor, goes back to after acp rewrites a buffer it generates, the queue
or an agents list (`Acp.Generated.keptPoint`, the one rule
`keepingCursors` applies to every view). It keeps its row, clamped to the
last line, and its column, clamped to the row's length; and it reads no
other fact of the view, so a head on the last line keeps its row as the
text grows below it, as one on any other row does: no view follows a
write. The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Acp.Generated

/-- The checks of `Acp/Generated.lean`. -/
def generatedChecks : List Check :=
  [{  name :=
        "a kept point keeps its row and column, the row clamped to the last line and the column to the row's length"
      run := do
        saw
            (keptPoint 2 3 5 10 == (2, 3) && keptPoint 7 3 5 10 == (4, 3) &&
              keptPoint 2 12 5 10 == (2, 10) &&
              keptPoint 0 0 0 0 == (0, 0))
            s!"{keptPoint 7 3 5 10}" },
    { name :=
        "every point is kept on its row as the text grows below it, the last line's as the first's and a middle one's: no view follows the write"
      run := do
        -- Before the write the text had 4 lines; after it, 9.
        saw
            (keptPoint 0 1 9 6 == (0, 1) && keptPoint 2 1 9 6 == (2, 1) &&
              keptPoint 3 1 9 6 == (3, 1))
            s!"{keptPoint 3 1 9 6}" }]

end AcpTest
