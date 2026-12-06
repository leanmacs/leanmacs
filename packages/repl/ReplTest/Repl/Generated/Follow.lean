import Repl.Generated.Follow
import ReplTest.Check

/-!
# Model tests: `Repl/Generated/Follow.lean`

`followChecks`: the pure rules of a REPL buffer's views around a write, the
agent conversation's (`AcpTest.generatedFollowChecks`) with only the input
area following. Each view is sorted by where its cursor is (`kind`): in the
region, on the trailer, or kept on its row, a head on the transcript's last
line among them; only the first two follow (`follows`), and the sort reads
the cursor alone, so a cursor moved back into the region follows at the
next write whatever it was before. A following view's scroll aims for the
later of its cursor and the transcript's last byte (`target`), and is kept
when the last row's start is among the rows it shows (`shown`); a kept
view's top row is put back at its row and column, clamped (`keptPoint`).
The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl.Generated.Follow

/-- The checks of the pure rules of a REPL buffer's views. -/
def followChecks : List Check :=
  [{  name := "a head at or after the generated part's end is in the region"
      run := do
        saw (kind 20 3 (some 15) 20 == .region && kind 25 3 (some 15) 20 == .region)
            s!"{repr (kind 20 3 (some 15) 20)}" },
    { name := "a head on the trailer's bytes keeps its distance back from the generated part's end"
      run := do
        saw (kind 15 3 (some 15) 20 == .trailer 5 && kind 19 3 (some 15) 20 == .trailer 1)
            s!"{repr (kind 15 3 (some 15) 20)}" },
    { name :=
        "a head on the transcript's last line, or the row after it, is kept on its row: only the input area follows"
      run := do
        saw
            (kind 12 3 (some 15) 20 == .kept 3 && kind 14 4 none 20 == .kept 4 &&
              kind 4 1 (some 15) 20 == .kept 1)
            s!"{repr (kind 12 3 (some 15) 20)}" },
    { name := "with no transcript end nothing is in the region or on the trailer"
      run := do
        saw (kind 20 2 none 20 == .kept 2 && kind 25 3 none 20 == .kept 3)
            s!"{repr (kind 20 2 none 20)}" },
    { name :=
        "the sort reads the cursor alone: a head kept before and now in the region is in the region, and follows"
      run := do
        let before := kind 4 1 (some 15) 20
        let after := kind 21 3 (some 15) 20
        saw (before == .kept 1 && !follows before && after == .region && follows after)
            s!"{repr before} {repr after}" },
    { name := "the region and the trailer follow, and a kept row does not"
      run := do
        saw (follows .region && follows (.trailer 3) && !follows (.kept 2)) "follows" },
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

end ReplTest
