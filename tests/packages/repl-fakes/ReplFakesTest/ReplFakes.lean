import Editor.Config.Packages
import Editor.Test.Hosted
import ReplApiTest.ReplApi.Backend
import ReplFakes.EditorPackage

/-!
# Model tests: `ReplFakes.lean`

`replFakesChecks`: the fixture package on the state a host handed packages
starts from (`Config.State.ofPackages`): it is accepted alone, registers the
step job, and lists repl-api's two fake backends at the point, in order, as
a command reading the registered backends finds them
(`ReplApiTest.listedIn`). The test driver's root, `ReplFakesTest/Model.lean`,
runs them.
-/

namespace ReplFakesTest

open Editor
open Editor.Test
open ReplApiTest

/-- The checks of the package `repl-fakes`, each with what must hold as a
sentence. -/
def replFakesChecks : List (String × Bool) :=
  let (state, refused) : Config.State Unit Unit × Array String :=
    Config.State.ofPackages ReplFakes.EditorPackage.packages
  [("the package `repl-fakes` is accepted, alone, and registers the step job `repl-fake-step`",
      refused == #[] && state.packages == #["repl-fakes"] &&
        (state.registry.findJob? ReplFakes.stepJob).isSome &&
        ReplFakes.stepJob == "repl-fake-step"),
    ("the package lists the two fake backends at the point, `fake-lean` then `fake-agent`",
      listedIn (hostedRegistry ReplFakes.EditorPackage.packages) == some #[fakeLean, fakeAgent])]

end ReplFakesTest
