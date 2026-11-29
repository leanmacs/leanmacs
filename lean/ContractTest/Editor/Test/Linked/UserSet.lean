import ContractTest.Check
import Editor.Job.Fake
import Editor.Job.Real
import Editor.Job.Runner
import Editor.Process
import Editor.Process.Model
import Editor.Test.Linked.Services
import Editor.Test.Linked.UserSet

/-!
# Contract tests: `Editor/Test/Linked/UserSet.lean`

What a run of `Linked.runToEnd` fails with, over the process service's fake
(`Job.FakeProcesses`), which answers from the process model at once, in a
`Linked.Services` of a fresh table of waits: `userSetChecks`. No real
service runs, and no process is started: the real request beneath it is
pinned by `JobContract.processProperties`, on the model and on the real
service, and by the library's `RUN_ENDS`. The root module `ContractTest`
runs them, beside the bracket's checks (`linkedServicesChecks`), since
`runToEnd` is of the linked test kit.
-/

namespace ContractTest

open Editor

/-- The command the checks run: lake's build of the editor, as acp's
installed set runs it. -/
def userSetCommand : Process.Command :=
  { program := "/usr/bin/lake", arguments := #["build", ":editor"], directory := "/set" }

/-- What the command is scripted to answer: the status 1, ten bytes on
standard output and one on standard error. -/
def userSetRan : Process.Ran :=
  { exit := .code 1, stdout := "0123456789".toUTF8, stderr := "e".toUTF8 }

/-- `Linked.Services` over a fresh table of waits whose process service is
the fake over `model`, and the fake: no other service is asked for. -/
def userSetServices (model : ProcessModel) : IO (Test.Linked.Services × Job.FakeProcesses) := do
  let completions ← Job.Completions.new
  let fake ← Job.FakeProcesses.new completions model
  let clock ← Job.FakeClock.new completions
  let services : Test.Linked.Services :=
    { completions, published := ← Snapshots.new, held := ← Job.HeldSnapshots.new
      jobs := { completions, timers := clock.timers, processes := fake.processes }, pump := none }
  return (services, fake)

/-- Whether `part` occurs in `text`. -/
def says (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- The checks of `Linked.runToEnd`. -/
def userSetChecks : List Check :=
  [{  name :=
        "a run past its output limit fails naming its command, the limit, how it ended and the first and last bytes of each stream"
      run := do
        let (services, _) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 4) (ends := 2) with
        | .ok _ =>
          return false
        | .error said =>
          let afterHead := "01".intercalate ((said.splitOn "01").drop 1)
          unless
            says said "`/usr/bin/lake build :editor` in /set" && says said "limit of 4 bytes" &&
              says said "exited with the status 1" &&
              says said "10 bytes" &&
              says afterHead "89" &&
              says said "its standard error, whole:\ne" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name := "a run within its limit is its output whole"
      run := do
        let (services, _) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 10) (ends := 2) with
        | .ok ran =>
          return ran == userSetRan
        | .error _ =>
          return false },
    { name :=
        "a run whose completion never comes is cancelled at its guard, its wait withdrawn, and named"
      run := do
        let (services, fake) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        fake.holdCompletions
        let said ←
          Test.Linked.runToEnd services userSetCommand (guard :=
              .held "the fake's completion, held for good" 50)
        let started := (← fake.started).map (·.1)
        let withdrawn ← fake.withdrawn
        match said with
        | .error said =>
          unless
            says said "`/usr/bin/lake build :editor` in /set" && started.size == 1 &&
              withdrawn == started do
            throw (IO.userError s!"saw {said}, started {started}, withdrawn {withdrawn}")
          return true
        | .ok _ =>
          return false }]

end ContractTest
