import Editor.Test.Fixture.Setup
import ExecuteCommandTest.Check
import ExecuteCommandTest.FixtureSupport

/-!
# Model tests: `ExecuteCommandTest/FixtureSupport.lean`

The model tests of the command prompt's fixture support:
`fixtureSupportChecks`. The test driver's root,
`ExecuteCommandTest/Model.lean`, runs them; its module doc says what each
shows.
-/

namespace ExecuteCommandTest

open Editor.Test.Fixture

/-- The checks of the command prompt's fixture support, each pure. -/
def fixtureSupportChecks : List Check :=
  [{  name :=
        "the command prompt's fixture drops its job lines and is otherwise run as a fixture with no setup: whether its prompt is matched inline or by a match job depends on how many commands the set registers, and its script waits for the match either way"
      run := do
        let setup := Setup.of FixtureSupport.commandPromptScript FixtureSupport.support.setups
        return setup == { Setup.default with dropJobLines := true } }]

end ExecuteCommandTest
