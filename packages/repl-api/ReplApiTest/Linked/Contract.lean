import Editor.Job
import Editor.Test.Linked.Jobs
import ReplApi.Backend
import ReplApiTest.Contract

/-!
# repl-api's linked test support: the contract in jobs

The contract of a REPL backend (`ReplApiTest/Contract.lean`) driven through
a `Backend` value in jobs on the runner: the driver over the backend's
operations (`Contract.Driver.ofBackend`), and each property run as one job
through the linked test kit (`Contract.inJob`, over
`Editor.Test.Linked.runSeenOnTimers`). Published for every backend
package's linked test, which runs it over its real backend, and run by
this package's own linked test over the fake's service
(`ReplApiTest/Linked.lean`), so the job path is held to the pure model. It
holds no checks of its own. Only a package's linked test may import it,
since it imports the linked test kit.
-/

namespace ReplApiTest.Contract

open ReplApi

/-- The contract's driver over `backend`'s operations, in jobs, with
`advance` the step a test holds the session's evaluation by: the fake's
`Fake.stepJob`, or nothing for a backend that runs by itself. -/
def Driver.ofBackend (backend : Backend) (advance : Nat → Editor.JobM Unit) : Driver Editor.JobM
    where
  start := backend.start
  next := backend.next
  order := backend.order
  ask := backend.ask
  advance := advance

/-- The names of the properties that do not hold of `backend` from
`scenario`, each with what it saw, each property run as one job on the
runner over `services` (`Editor.Test.Linked.runSeenOnTimers`), with
`advance` as the driver's step. A job that does not end within the linked
kit's patience, a hang guard, has hung, and its property fails. -/
def inJob (services : Editor.Job.Services) (backend : Backend) (advance : Nat → Editor.JobM Unit)
    (scenario : Scenario) : IO (List String) := do
  let driver := Driver.ofBackend backend advance
  properties.filterMapM fun property => do
      let outcome ← Editor.Test.Linked.runSeenOnTimers services (property.holds driver scenario)
      return Editor.Test.Linked.seenFailure property.name
          (fun saw => s!"{property.name} (saw {saw})") outcome

end ReplApiTest.Contract
