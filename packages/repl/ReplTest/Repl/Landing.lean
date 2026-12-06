import Repl.Landing
import ReplTest.Check

/-!
# Model tests: `Repl/Landing.lean`

`landingChecks`: where a send lands the sending view's cursor. While the
turn has no output the landing keeps; its first output places the cursor
on the output's first byte and holds it there, landed; at the turn's end a
landing still live returns to the input region when its view shows the
transcript's last row, and is dropped when it does not, a turn with no
output alike, and a turn whose first output and end come in one write
first places the cursor and then ends as the end says; and a landing whose
head moved, or whose view's selection is not collapsed, is dropped, so that
view is never moved; and a landing whose placed byte a write moved, with its
view's head, moves with it (`moved`), so it keeps. The test driver's root, `ReplTest/Model.lean`, runs
them.
-/

namespace ReplTest

open Repl

/-- A landing in view 0 for turn 1, awaiting at its input row's start, 40. -/
private def awaiting : Landing :=
  { view := 0, turn := 1, placed := 40 }

/-- The same landing once landed on the output's first byte, 46. -/
private def landed : Landing :=
  { awaiting with
    placed := 46, stage := .landed }

/-- The checks of a send's landing. -/
def landingChecks : List Check :=
  [{  name := "while the turn has no output and has not ended, the landing keeps"
      run := do
        saw (awaiting.step 40 true none false false == .keep) "keep" },
    { name := "the turn's first output places the cursor on its first byte, landed"
      run := do
        saw (awaiting.step 40 true (some 46) false false == .place 46 (.hold landed)) "place" },
    { name :=
        "a turn whose first output and end come in one write places the cursor on the output, then returns to the input when the view shows the transcript's last row, and is dropped there when it does not"
      run := do
        saw
            (awaiting.step 40 true (some 46) true true == .place 46 .toInput &&
              awaiting.step 40 true (some 46) true false == .place 46 .drop)
            "same write" },
    { name := "landed, the landing keeps while the output streams, and places nothing again"
      run := do
        saw (landed.step 46 true (some 46) false false == .keep) "keep" },
    { name :=
        "at the turn's end a live landing returns to the input when the view shows the transcript's last row, and is dropped when it does not"
      run := do
        saw
            (landed.step 46 true (some 46) true true == .toInput &&
              landed.step 46 true (some 46) true false == .drop)
            "end" },
    { name :=
        "a turn with no output that ends with the last row shown returns to input, and one not shown drops"
      run := do
        saw
            (awaiting.step 40 true none true true == .toInput &&
              awaiting.step 40 true none true false == .drop)
            "no output" },
    { name := "a moved head drops the landing, before and after it landed"
      run := do
        saw
            (awaiting.step 41 true (some 46) false false == .drop &&
              landed.step 50 true (some 46) false false == .drop &&
              landed.step 50 true (some 46) true true == .drop)
            "moved" },
    { name := "a view whose selection is not collapsed is never moved: its landing is dropped"
      run := do
        saw
            (awaiting.step 40 false (some 46) false false == .drop &&
              landed.step 46 false (some 46) true true == .drop &&
              awaiting.step 40 false none true true == .drop)
            "selection" },
    { name :=
        "a landing placed where a write moved its view's head moves with it, one placed elsewhere is left, and a moved landing then keeps on an unchanged output start"
      run := do
        let moved := awaiting.moved 40 52
        let movedLanded := landed.moved 46 58
        saw
            (moved == { awaiting with placed := 52 } && awaiting.moved 41 52 == awaiting &&
              movedLanded == { landed with placed := 58 } &&
              moved.step 52 true none false false == .keep &&
              movedLanded.step 58 true (some 58) false false == .keep)
            s!"{repr moved} {repr movedLanded}" }]

end ReplTest
