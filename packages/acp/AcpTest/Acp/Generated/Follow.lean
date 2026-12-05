import Acp.Generated.Follow
import AcpTest.Check

/-!
# Model tests: `Acp/Generated/Follow.lean`

`generatedFollowChecks`: the pure rules of a generated buffer's views
around a write. Each view is sorted by where its cursor is (`kind`): in
the region, on the trailer, on the last line with the follow rule, or kept
on its row; a view follows in the first three (`follows`), and the sort
reads the cursor alone, so a cursor moved back into the region follows at
the next write whatever it was before (agent-chat-interface phase 9's
**criterion 4**, stateless). A following view's scroll aims for the later
of its cursor and the transcript's last byte (`target`), and is kept when
the last row's start is among the rows it shows (`shown`); a view whose
selection is not collapsed is kept even on the last line; a kept view's
top row is put back at its row and column, clamped (`keptPoint`). The test
driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Acp.Generated.Follow

/-- The checks of the pure rules of a generated buffer's views. -/
def generatedFollowChecks : List Check :=
  [{  name := "a head at or after the generated part's end is in the region"
      run := do
        saw
            (kind true 20 3 4 (some 15) 20 == .region && kind true 25 3 4 (some 15) 20 == .region &&
              kind false 25 3 4 (some 15) 20 == .region)
            s!"{repr (kind true 20 3 4 (some 15) 20)}" },
    { name := "a head on the trailer's bytes keeps its distance back from the generated part's end"
      run := do
        saw
            (kind true 15 3 4 (some 15) 20 == .trailer 5 &&
              kind true 19 3 4 (some 15) 20 == .trailer 1)
            s!"{repr (kind true 15 3 4 (some 15) 20)}" },
    { name := "with the follow rule a head on the last line, or the row after it, follows"
      run := do
        saw (kind true 12 3 4 (some 15) 20 == .follows && kind true 14 4 4 none 20 == .follows)
            s!"{repr (kind true 12 3 4 (some 15) 20)}" },
    { name := "any other head is kept on its row, and without the follow rule every one is"
      run := do
        saw
            (kind true 4 1 4 (some 15) 20 == .kept 1 && kind false 12 3 4 (some 15) 20 == .kept 3 &&
              kind false 14 4 4 none 20 == .kept 4)
            s!"{repr (kind true 4 1 4 (some 15) 20)}" },
    { name :=
        "a view whose selection is not collapsed is kept on its row even on the last line, a collapsed one there still follows, and the input area's kinds do not read it"
      run := do
        saw
            (kind true 12 3 4 (some 15) 20 (collapsed := false) == .kept 3 &&
              kind true 14 4 4 none 20 (collapsed := false) == .kept 4 &&
              kind true 12 3 4 (some 15) 20 (collapsed := true) == .follows &&
              kind true 20 3 4 (some 15) 20 (collapsed := false) == .region &&
              kind true 15 3 4 (some 15) 20 (collapsed := false) == .trailer 5)
            s!"{repr (kind true 12 3 4 (some 15) 20 (collapsed := false))}" },
    { name := "with no transcript end nothing is in the region or on the trailer"
      run := do
        saw (kind true 20 2 4 none 20 == .kept 2 && kind true 25 3 4 none 20 == .follows)
            s!"{repr (kind true 20 2 4 none 20)}" },
    { name :=
        "the sort reads the cursor alone: a head kept before and now in the region is in the region, and follows"
      run := do
        let before := kind true 4 1 4 (some 15) 20
        let after := kind true 21 3 4 (some 15) 20
        saw
            (before == .kept 1 && !follows before && after == .region && follows after &&
              after == kind true 21 3 4 (some 15) 20)
            s!"{repr before} {repr after}" },
    { name := "the region, the trailer and the last line follow, and a kept row does not"
      run := do
        saw (follows .region && follows (.trailer 3) && follows .follows && !follows (.kept 2))
            "follows" },
    { name := "a following view aims for the later of its cursor and the transcript's last byte"
      run := do
        saw (target 30 14 == 30 && target 10 14 == 14 && target 14 14 == 14) s!"{target 10 14}" },
    { name :=
        "the last row is shown when its start is one of the rows' starts, and not for no rows or a start between two"
      run := do
        saw
            (shown #[0, 8, 16] 8 && shown #[0, 8, 16] 16 && !shown #[] 0 && !shown #[0, 8, 16] 12 &&
              !shown #[0, 8, 16] 24)
            "shown" },
    { name :=
        "a kept top row keeps its row and column, the row clamped to the last line and the column to the row's length"
      run := do
        saw
            (keptPoint 2 3 5 10 == (2, 3) && keptPoint 7 3 5 10 == (4, 3) &&
              keptPoint 2 12 5 10 == (2, 10) &&
              keptPoint 0 0 0 0 == (0, 0))
            s!"{keptPoint 7 3 5 10}" }]

end AcpTest
