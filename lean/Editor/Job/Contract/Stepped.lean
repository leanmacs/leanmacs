import Editor.Job.Contract
import Editor.Job.Fake
import Editor.Job.Runner
import Editor.PackageService
import Editor.Test.Jobs

/-!
# The package contract's stepped rigs

The runner over fakes stepped on the check's thread, as a rig of the
package-service contract (`JobContract.packageProperties`,
`Editor/Job/Contract.lean`): the fake scheduler, the fake pump and the fake
clock over one table of waits, with the fake recorder (`SteppedRunner`), and
over it either the fake package service of a spec (`PackageStepped`, its rig
`PackageStepped.rig`) or a service a package brings written in Lean, made
over the fake pump (`PackageStepped.madeRig`), so a package's Lean service
(`Package.leanServices`) runs the port's contract as any implementation of
it does.

A test double, published for `model-test`, which runs both rigs over a
service that counts (`ModelTest.packageServiceChecks`), and for a package's
tests, which run `madeRig` over their own Lean service (acp's `acp-repl`,
`AcpTest.replServiceChecks`). Nothing here starts a thread.
-/

namespace Editor.JobContract

open Editor.Test

/-- The guard of a stepped package run's next completion or its job's end;
only a hang reaches it. -/
def packageGuard : HangGuard :=
  .on "a due completion or the job's end" 10000

/-- A runner over fakes stepped on the check's thread: the fake scheduler,
the fake pump and the fake clock, over one table of waits, with the fake
recorder. -/
structure SteppedRunner where
  /-- The table of waits. -/
  completions : Job.Completions
  /-- The fake clock, which no package check moves. -/
  clock : Job.FakeClock
  /-- The fake pump the package services answer through. -/
  pump : Job.FakePump
  /-- The fake scheduler the jobs' code runs on. -/
  jobs : Job.FakeScheduler
  /-- The recorder the runner's transitions are recorded to. -/
  recorder : Job.FakeRecorder
  /-- The services. -/
  services : Job.Services

/-- A stepped runner over the table `completions` and the pump `pump`, whose
package services are `packages`. -/
def SteppedRunner.over (completions : Job.Completions) (pump : Job.FakePump)
    (packages : Array PackageService) : BaseIO SteppedRunner := do
  let clock ← Job.FakeClock.new completions
  let jobs ← Job.FakeScheduler.new
  let recorder ← Job.FakeRecorder.new
  return {
      completions, clock, pump, jobs, recorder
      services :=
        { completions, timers := clock.timers, scheduler := jobs.scheduler
          recorder := recorder.recorder, processes := Job.Processes.absent completions
          packages := Job.PackageServices.of packages } }

/-- Spawns `job` on the stepped runner, its value reported as a text. -/
def SteppedRunner.spawn (stepped : SteppedRunner) (job : JobM Bool) : BaseIO Job.Handle :=
  Job.spawn stepped.services (reporting fun _ => job) (pure ())

/-- How the job behind `handle` ended, its value read back; `cancelled`
while it runs. -/
def SteppedRunner.outcome (handle : Job.Handle) : BaseIO (Job.Outcome Bool) := do
  match (← handle.outcome?).map texts with
  | some (.finished values) =>
    return .finished (values == #["true"])
  | some (.failed message) =>
    return .failed message
  | _ =>
    return .cancelled

/-- Steps the runner on the check's thread until the job behind `handle`
has ended (`FakePump.runToEnd`): how it ended. -/
def SteppedRunner.toEnd (stepped : SteppedRunner) (handle : Job.Handle) : IO (Job.Outcome Bool) :=
  do
  stepped.pump.runToEnd handle.outcome.result? packageGuard (some stepped.clock) (some stepped.jobs)
  SteppedRunner.outcome handle

/-- Spawns `job` and steps it to its end: how it ended. -/
def SteppedRunner.run (stepped : SteppedRunner) (job : JobM Bool) : IO (Job.Outcome Bool) := do
  stepped.toEnd (← stepped.spawn job)

/-- Runs the scheduler's pieces of code that can run, on the check's
thread, and none of the pump's completions: the jobs go as far as their
waits. -/
def SteppedRunner.toWaits (stepped : SteppedRunner) : BaseIO Unit :=
  stepped.jobs.stepAll

/-- A stepped runner over the fake package service of a spec, answering
through the pump. -/
structure PackageStepped extends SteppedRunner where
  /-- The package service's fake. -/
  fake : Job.FakePackageService

/-- A stepped runner over a fake of `spec`, its hand-offs taken from the
process fake `processes` a check makes over the same table, when given. -/
def PackageStepped.new (spec : Job.FakePackageService.Spec)
    (processes : Option (Job.Completions → BaseIO Job.FakeProcesses) := none) :
    BaseIO PackageStepped := do
  let completions ← Job.Completions.new
  let clock ← Job.FakeClock.new completions
  let pump ← Job.FakePump.new completions
  let jobs ← Job.FakeScheduler.new
  let recorder ← Job.FakeRecorder.new
  let processes ←
    match processes with
    | some make =>
      some <$> make completions
    | none =>
      pure none
  let fake ← Job.FakePackageService.new completions spec processes (.onStep pump)
  return {
      completions, clock, pump, jobs, recorder, fake
      services :=
        { completions, timers := clock.timers, scheduler := jobs.scheduler
          recorder := recorder.recorder
          processes := ((processes.map (·.processes)).getD (Job.Processes.absent completions))
          packages := Job.PackageServices.of #[fake.service] } }

/-- The stepped runner over a fresh fake of `spec` as a package property's
rig (`JobContract.PackageRig`): each property's runs on a runner of their
own; two jobs both spawned and run to their waits before the pump answers
either; a job held in its wait by the fake's held completions and cancelled
there; and a flush asked behind a request whose completion the fake holds,
let go and stepped. -/
def PackageStepped.rig (spec : Job.FakePackageService.Spec) (subject : PackageSubject) : PackageRig
    where
  name := s!"the runner over the fake of {spec.name}, stepped"
  subject
  run job := do
    (← PackageStepped.new spec).run job
  both :=
    some fun first second => do
      let stepped ← PackageStepped.new spec
      let one ← stepped.spawn first
      let two ← stepped.spawn second
      stepped.toWaits
      unless (← stepped.fake.waiting) == 2 do
        throw (IO.userError s!"{← stepped.fake.waiting} requests in flight, and not 2")
      let one ← stepped.toEnd one
      return (one, ← stepped.toEnd two)
  cancelled :=
    some do
      let stepped ← PackageStepped.new spec
      stepped.fake.holdCompletions
      let handle ← stepped.spawn (askedAnswers subject.request subject.answers)
      stepped.toWaits
      handle.cancel
      let ended ← stepped.toEnd handle
      stepped.fake.letGo
      unless ← stepped.fake.quiescent do
        throw (IO.userError "the fake holds a request once its job was cancelled")
      return ended
  flushed :=
    some do
      let stepped ← PackageStepped.new spec
      stepped.fake.holdCompletions
      let (id, wait) ← stepped.completions.register
      unless ← stepped.fake.service.start id subject.request do
        throw (IO.userError "the fake refused the subject's request")
      let flushed ← stepped.services.flushed (.package spec.name)
      let early ← IO.hasFinished flushed
      stepped.fake.letGo
      stepped.pump.stepAll
      -- The request's reply is taken, so the fake keeps nothing.
      discard <| stepped.fake.service.take id subject.request
      let completed := (← IO.hasFinished flushed) && flushed.get == .completed
      return (!early && completed, ← wait.isResolved)

/-- What the cancel property of a made service's rig parks: the requests that
set the service up, each run to its end first, and a request the service
parks, which only a cancel ends. -/
structure PackageParked where
  /-- The requests run first, in order, each to its end. -/
  setup : List PackageRequest := []
  /-- A request the service parks after them. -/
  held : PackageRequest

/-- A stepped runner whose one package service is the one `maker` makes over
its fake pump, each completion handed to it: the runner and what was made. -/
def PackageStepped.made (maker : PackageService.Maker) :
    BaseIO (SteppedRunner × PackageService.Made) := do
  let completions ← Job.Completions.new
  let pump ← Job.FakePump.new completions
  let made ← maker.make pump.hand
  return (← SteppedRunner.over completions pump #[made.service], made)

/-- The stepped runner over a service `maker` makes, fresh for each
property, as a package property's rig (`JobContract.PackageRig`): a
service a package brings written in Lean (`Package.leanServices`), held to
the port's contract as a fake's spec is (`rig`). Each property's runs are on
a runner of their own; two jobs are both spawned and run to their waits
before the pump answers either; the cancel runs `parked.setup`'s requests to
their ends, spawns a job asking `parked.held`, runs it to its wait, requires
that the pump owes it no completion (the service parked it), cancels it,
steps it to its end and requires the service quiescent after, holding
nothing of the cancelled wait; and a flush is asked behind the subject's
request, started as a wait of its own. -/
def PackageStepped.madeRig (maker : PackageService.Maker) (subject : PackageSubject)
    (parked : PackageParked) : PackageRig
    where
  name := s!"the runner over the Lean service {maker.name}, stepped"
  subject
  run job := do
    (← PackageStepped.made maker).1.run job
  both :=
    some fun first second => do
      let (stepped, _) ← PackageStepped.made maker
      let one ← stepped.spawn first
      let two ← stepped.spawn second
      stepped.toWaits
      let one ← stepped.toEnd one
      return (one, ← stepped.toEnd two)
  cancelled :=
    some do
      let (stepped, made) ← PackageStepped.made maker
      for request in parked.setup do
        let ended ←
          stepped.run do
              return (← PackageService.ask request) matches .ok _
        unless ended == .finished true do
          throw (IO.userError s!"the set-up request {request.operation} ended {repr ended}")
      let handle ←
        stepped.spawn do
            discard <| PackageService.ask parked.held
            return true
      stepped.toWaits
      unless ← stepped.pump.quiescent do
        throw (IO.userError "the service did not park the held request: a completion is due")
      handle.cancel
      let ended ← stepped.toEnd handle
      unless ← made.quiescent do
        throw (IO.userError "the service holds a wait once its job was cancelled")
      return ended
  flushed :=
    some do
      let (stepped, made) ← PackageStepped.made maker
      let (id, wait) ← stepped.completions.register
      unless ← made.service.start id subject.request do
        throw (IO.userError "the service refused the subject's request")
      let flushed ← stepped.services.flushed (.package maker.name)
      let early ← IO.hasFinished flushed
      stepped.pump.stepAll
      -- The request's reply is taken, so the service keeps nothing.
      discard <| made.service.take id subject.request
      let completed := (← IO.hasFinished flushed) && flushed.get == .completed
      return (!early && completed, ← wait.isResolved)

end Editor.JobContract
