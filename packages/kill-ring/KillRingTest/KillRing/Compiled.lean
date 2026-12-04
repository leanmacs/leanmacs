import Editor.Config.Packages
import KillRing.Compiled
import KillRingApi
import KillRingApiTest.Contract
import KillRingTest.Check

/-!
# Model tests: `KillRing/Compiled.lean`

The model tests of `KillRing/Compiled.lean`: `killRingPackageChecks`, the
contract check of the interface package this package implements,
`kill-ring-api` (`KillRingApiTest.contractChecks`), over the `Package`
value, and what else it registers. The test driver's root,
`KillRingTest/Model.lean`, runs them.
-/

namespace KillRingTest

open Editor

/-- The checks of the package `kill-ring`: the contract of `kill-ring-api`,
each of its checks one check here, and that it registers exactly the
interface's names, in their order, and binds no key. -/
def killRingPackageChecks : List Check :=
  ((KillRingApiTest.contractChecks KillCommands.package).map fun (name, held) =>
      { name, run := pure held }) ++
    [{  name :=
          "the package kill-ring registers exactly kill-ring-api's names, in their order, and binds no key"
        run :=
          let registered := Package.registered KillCommands.package
          pure
            (registered.commands.map (·.name) == KillRingApi.names &&
              registered.bindings.isEmpty) }]

end KillRingTest
