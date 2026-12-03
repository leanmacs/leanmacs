import Editor.Completion.Candidate
import ModelTest.Check

/-!
# Model tests: `Editor/Completion/Candidate.lean`

The model tests of `Editor/Completion/Candidate.lean`: `reaskChecks`. The
root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The checks of when a source that answers later is asked again
(`Completion.Reask`), for the reask that follows its answer's flag,
`whileIncomplete`, against the others: its four functions. -/
def reaskChecks : List Check :=
  [{  name :=
        "a source asked again while incomplete is asked again for another text only when its last answer said it was incomplete, and never for the text it was asked with; every other reask ignores the flag"
      run :=
        pure <|
          let incomplete : Completion.Reask := .whileIncomplete 0
          incomplete.asksAgain true "fo" "fol" && !incomplete.asksAgain false "fo" "fol" &&
            !incomplete.asksAgain true "fo" "fo" &&
            !incomplete.asksAgain false "fo" "fo" &&
            [Completion.Reask.never, .afterPause 30, .beforeLast '/'].all fun reask =>
              reask.asksAgain true "a/b" "c/d" == reask.asksAgain false "a/b" "c/d" &&
                reask.asksAgain true "a/b" "a/c" == reask.asksAgain false "a/b" "a/c" },
    { name :=
        "a source asked again while incomplete waits its own pause, lists what it answered for any typed text, and matches its hidden candidates against the whole typed text"
      run :=
        pure <|
          let incomplete : Completion.Reask := .whileIncomplete 40
          incomplete.pause == 40 && (Completion.Reask.whileIncomplete 0).pause == 0 &&
            incomplete.answers "fo" "fol" &&
            incomplete.answers "a/b" "c/d" &&
            incomplete.after "Array.fo" == "Array.fo" }]

end ModelTest
