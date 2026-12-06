import ReplApi.Session
import ReplApiTest.Check

/-!
# Model tests: `ReplApi/Session.lean`

`sessionChecks`: what each context a session is started in is, and the
words of each refusal. The test driver's root, `ReplApiTest/Model.lean`,
runs them.
-/

namespace ReplApiTest

open ReplApi

/-- The checks of a session's vocabulary. -/
def sessionChecks : List Check :=
  [{  name := "a context is started in the editor, a directory or a workspace, as its kind says"
      run := do
        let kinds :=
          [Context.editor, .directory "/work/example", .workspace "/work/project"].map
            Context.startsIn
        saw (kinds == [.editor, .directory, .workspace]) (repr kinds).pretty },
    { name := "each refusal says what was refused in words"
      run := do
        let words :=
          [Refusal.cannotResume "session-7", .noSession 3, .ended, .refused "no evaluator"].map
            Refusal.describe
        saw
            (words ==
              ["cannot resume the session session-7", "no session 3", "the session has ended",
                "refused: no evaluator"])
            s!"{words}" }]

end ReplApiTest
