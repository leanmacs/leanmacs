import ContractTest.Check
import Editor.Job
import Editor.Job.Fake
import Editor.Job.Runner
import Editor.Test.Linked.Jobs

/-!
# Contract tests: `Editor/Test/Linked/Jobs.lean`

How a run of a job that says whether what it checks held and what it saw
comes back (`Linked.runSeenOnTimers`): both halves whole, whatever the
verdict and whatever the text holds; and what a runner of such checks says of
how one ended (`Linked.seenFailure`): nothing when it held, the check's own
failure of what it saw when it did not, and its name and how it ended when it
did not finish, `linkedJobsChecks`. The jobs make no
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

/-- How the checks' runner says a check named `p` that did not hold, having
seen `saw`: as `p: saw`, so a check can tell it from the name alone. -/
def seenSaid (saw : String) : String :=
  s!"p: {saw}"

/-- A check that a job ending with `value`, run by `Linked.runSeenOnTimers`,
is said by `Linked.seenFailure` of a check named `p` as `expected`, named
`name`. -/
def seenFailureCheck (name : String) (value : Bool × String) (expected : Option String) : Check :=
  { name
    run := do
      let outcome ← Test.Linked.runSeenOnTimers (← linkedJobsServices) (pure value)
      let said := Test.Linked.seenFailure "p" seenSaid outcome
      unless said == expected do
        throw (IO.userError s!"saw {repr said}")
      return true }

/-- The checks of `Linked.runSeenOnTimers`, then those of
`Linked.seenFailure` over what it brings back, and over a run that did not
finish. -/
def linkedJobsChecks : List Check :=
  [runSeenCheck "a job that did not hold and saw two lines comes back not held, with both lines"
      (false, "line one\nline two"),
    runSeenCheck "a job that held and saw nothing comes back held, having seen nothing" (true, ""),
    seenFailureCheck "a job that did not hold is said by its runner's failure of what it saw"
      (false, "line one\nline two") (some "p: line one\nline two"),
    seenFailureCheck "a job that held is no failure, whatever it saw" (true, "a line") none,
    { name := "a run that failed is said by the check's name and how it ended"
      run := do
        let said := Test.Linked.seenFailure "p" seenSaid (.failed "a hang")
        unless said == some s!"p ({repr (Job.Outcome.failed (α := Bool × String) "a hang")})" do
          throw (IO.userError s!"saw {repr said}")
        return true }]

end ContractTest
