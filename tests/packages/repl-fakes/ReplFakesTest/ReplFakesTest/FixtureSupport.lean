import ReplApiTest.Fake
import ReplFakesTest.FixtureSupport

/-!
# Model tests: `ReplFakesTest/FixtureSupport.lean`

`fixtureSupportChecks`: the fixture support is `repl-fakes`' and brings one
fake, of repl-api's service `repl-fake`, and declares no setup; and the
script its `fake-lean` plays, `lines`, holds to the backend contract on the
fake's pure model (`ReplApiTest.Fake.failures`). The test driver's root,
`ReplFakesTest/Model.lean`, runs them.
-/

namespace ReplFakesTest

open ReplApiTest
open ReplFakesTest.FixtureSupport

/-- The checks of the fixture support, each with what must hold as a
sentence. -/
def fixtureSupportChecks : List (String × Bool) :=
  [("the fixture support is `repl-fakes`', with one fake, of the service `repl-fake`, and no setup",
      support.name == "repl-fakes" && support.fakes.map (·.name) == #[Fake.serviceName] &&
        support.setups.isEmpty),
    ("`lines`, the script `fake-lean` plays, holds to the backend contract",
      Fake.failures lines == [] && scripts.map (·.1) == #[fakeLean.name, fakeAgent.name])]

end ReplFakesTest
