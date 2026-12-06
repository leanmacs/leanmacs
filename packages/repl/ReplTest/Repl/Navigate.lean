import Repl.Navigate
import ReplTest.Check

/-!
# Model tests: `Repl/Navigate.lean`

`navigateChecks`: moving between turns goes to the first turn start
strictly after the cursor's head, or the last strictly before it, so from
inside a turn back to its own start and from its start to the one before,
and to none past either end, never wrapping. The test driver's root,
`ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl.Navigate

/-- The checks of moving between turns. -/
def navigateChecks : List Check :=
  [{  name := "after goes to the first start strictly after the head, and to none past the last"
      run := do
        let starts := #[0, 6, 10]
        saw
            (after starts 0 == some 6 && after starts 3 == some 6 && after starts 6 == some 10 &&
              after starts 10 == none &&
              after starts 30 == none &&
              after #[] 0 == none)
            s!"{after starts 0}" },
    { name :=
        "before goes to the last start strictly before the head, from inside a turn to its own start, and to none before the first"
      run := do
        let starts := #[0, 6, 10]
        saw
            (before starts 30 == some 10 && before starts 10 == some 6 &&
              before starts 8 == some 6 &&
              before starts 6 == some 0 &&
              before starts 0 == none &&
              before #[] 5 == none)
            s!"{before starts 30}" }]

end ReplTest
