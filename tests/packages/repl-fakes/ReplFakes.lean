import Editor.Package
import Editor.Setup
import ReplApiTest.Fake.Service
import ReplApiTest.ReplApi.Backend

/-!
# The fixture package `repl-fakes`

A package outside the core, used by tests alone (`docs/design/packages.md`,
"The package set and its build"), that a headless fixture of the fixture
set opens a REPL with:

- **The backends**: repl-api's two fake backends at `ReplApi.Backend`,
  `fake-lean` and `fake-agent`, registered as the REPL's own tests register
  them (`ReplApiTest.twoBackends`). Their operations ask repl-api's fake
  service, `repl-fake`, which the fixture harness alone has, from this
  package's fixture support (`ReplFakesTest/FixtureSupport.lean`). An editor
  run through the CLI has no such service, so a session of either is
  refused there: the fixtures are stepped only.
- **The step job**, `repl-fake-step` (`stepJob`): handed a backend's name
  and a session's number, it releases that session's next held beat
  (`ReplApiTest.Fake.stepJob`), so a fixture streams a turn one step at a
  time. A fixture's config starts it from a command of its own.

It reaches the REPL by nothing: a fixture types the REPL's commands by name.
-/

namespace ReplFakes

open Editor

/-- The job that releases the next held beat of a fake session (the module
docs). -/
def stepJob : String :=
  "repl-fake-step"

/-- The step job's work: its arguments are the backend's name and the
session's number. -/
def step (arguments : List Argument) : JobM Unit := do
  let [.str backend, .nat session] := arguments
    | throw s!"{stepJob}: its arguments are not a backend and a session"
  ReplApiTest.Fake.stepJob backend session

/-- The package `repl-fakes` (the module docs): the two fake backends, and
the step job. -/
def package : Package :=
  { ReplApiTest.twoBackends with
    setup := do
      ReplApiTest.twoBackends.setup
      jobWith stepJob step fun () => pure () }

end ReplFakes
