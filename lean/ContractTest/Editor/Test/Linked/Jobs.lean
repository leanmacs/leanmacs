import ContractTest.Check
import Editor.Job
import Editor.Job.Fake
import Editor.Job.Runner
import Editor.Test.Linked.Jobs

/-!
# Contract tests: `Editor/Test/Linked/Jobs.lean`

How a run of a job that says whether what it checks held and what it saw
comes back (`Linked.runSeenOnTimers`): both halves whole, whatever the
verdict and whatever the text holds, `linkedJobsChecks`. The jobs make no
request, so the runner's services are a fresh table of waits over the job
clock's fake (`Job.FakeClock`): no real service runs. The root module
`ContractTest` runs them, beside the linked kit's other checks
(`linkedServicesChecks`, `userSetChecks`).
-/

namespace ContractTest

open Editor

/-- The runner's services for a job that makes no request: a fresh table of
waits over the job clock's fake. -/
def linkedJobsServices : BaseIO Job.Services := do
  let completions ← Job.Completions.new
  let clock ← Job.FakeClock.new completions
  return { completions, timers := clock.timers }

/-- A check that a job ending with `value` comes back from
`Linked.runSeenOnTimers` as `.finished value`, named `name`. -/
def runSeenCheck (name : String) (value : Bool × String) : Check :=
  { name
    run := do
      let outcome ← Test.Linked.runSeenOnTimers (← linkedJobsServices) (pure value)
      unless outcome == .finished value do
        throw (IO.userError s!"saw {repr outcome}")
      return true }

/-- The checks of `Linked.runSeenOnTimers`. -/
def linkedJobsChecks : List Check :=
  [runSeenCheck "a job that did not hold and saw two lines comes back not held, with both lines"
      (false, "line one\nline two"),
    runSeenCheck "a job that held and saw nothing comes back held, having seen nothing" (true, "")]

end ContractTest
