import Editor
import Editor.RealHost
import Editor.Test.Jobs
import Editor.Test.Linked.Host
import Editor.Test.Linked.Services
import ReplApiTest.Check
import ReplApiTest.Fake.Service
import ReplApiTest.Linked.Contract
import ReplApiTest.Linked.OpenContract
import ReplApiTest.OpenFake

/-!
# The linked test of the package `repl-api`

The package-set step `run` (`tools/package-set.sh`, in `mise run ffi-test`)
builds this root's executable with the Rust library linked, and runs it in
the package's directory with the Lean toolchain's directory, the core's
`.olean` directory and the test grammars' directory, which it does not
need. It prints `repl-api linked test: N checks passed`, and exits 0 when
all hold, 1 after naming on stderr the ones that do not, and 2 for a
command line that is not the three directories, with `--wiring` after them
or not. Its check set (`ReplApiTest.Linked.checks`) holds no module of the
wiring set, so with `--wiring` it selects no check and exits 0
(`Editor.CheckGroup.running`), and `wiring-modules` prints none. The exit
is explicit, after the library's services are shut down and its queues
quit.

It runs the contract (`ReplApiTest/Contract.lean`) in jobs on the runner
(`Contract.inJob`, `ReplApiTest/Linked/Contract.lean`), each property one
job, through the fake's backend value (`Fake.backend`) over its service,
with a rig's table of waits and fake clock (`Editor.Test.Rig.new`): so the
job path a real backend's linked test runs is held to the fake's pure
model, which the package's `lake test` runs the same properties on. And it
runs the open contract (`ReplApiTest/Linked/OpenContract.lean`) on the open
fake (`ReplApiTest/OpenFake.lean`), the model of the open request, each
property on a stepped stage, handed the context of a harness of hosts over
the real elaborator (`Editor.Test.Linked.HostContext.run`, on the config
base `Editor`, which it imports for the link alone). It uses no real
service of the library, so it is no module of the wiring set.

- `contractInJobChecks`: the contract holds in jobs of the fake's `rich`,
  `resumable` and `completing` backends.
- `backendInJobChecks`: the fake's `completing` backend, asked in a job
  through its backend value (`Fake.backend`), answers its script's
  candidates.
- `openFakeContractChecks`: the open contract holds of the open fake.
-/

namespace ReplApiTest.Linked

open ReplApi

/-- A check that the contract holds in jobs of the fake's backend `name`,
playing `script`. -/
def holdsInJob (name : String) (script : Fake.Script) : Check :=
  { name := s!"the contract holds in jobs of the fake's {name} backend, over its service"
    run := do
      let rig ← Editor.Test.Rig.new
      let fake ← Fake.new #[(name, script)]
      let services :=
        { rig.services with
          packages := Editor.Job.PackageServices.of #[fake.service rig.services.completions] }
      let failed ←
        Contract.inJob services (Fake.backend { name, language := "lean", startsIn := .editor })
            (Fake.stepJob name) (Fake.scenario script)
      saw failed.isEmpty s!"{failed}" }

/-- The checks of the contract in jobs. -/
def contractInJobChecks : List Check :=
  [holdsInJob "rich" Fake.rich, holdsInJob "resumable" Fake.resumable,
    holdsInJob "completing" Fake.completing]

/-- The checks of the fake's backend value in a job. -/
def backendInJobChecks : List Check :=
  [{  name :=
        "the fake's completing backend, asked in a job through its backend value, answers the script's candidates with their annotations"
      run := do
        let rig ← Editor.Test.Rig.new
        let fake ← Fake.new #[("completing", Fake.completing)]
        let services :=
          { rig.services with
            packages := Editor.Job.PackageServices.of #[fake.service rig.services.completions] }
        let backend :=
          Fake.backend { name := "completing", language := "lean", startsIn := .editor }
        let outcome ←
          Editor.Test.Linked.runSeenOnTimers services do
              match ← backend.start { context := .editor } with
              | .error refusal =>
                return (false, s!"the start was refused: {refusal.describe}")
              | .ok started =>
                let answer ← backend.ask started.session (.complete "#ev" 3)
                discard <| backend.order started.session .stop
                discard <| backend.next started.session
                let held :=
                  match answer with
                  | .ok (some completion) => completion == Fake.evCandidates
                  | _ => false
                return (held, Contract.answerText (.complete "#ev" 3) answer)
        let failed :=
          Editor.Test.Linked.seenFailure "the completing backend's answer"
            (fun saw => s!"it answered {saw}") outcome
        saw failed.isNone s!"{failed}" }]

/-- The open contract's checks on the open fake. -/
def openFakeContractChecks (context : Editor.Test.Linked.HostContext) : List Check :=
  openContractChecks context #[OpenFake.package]

/-- The root's check set (`Editor.CheckGroup`): its checks, over the
harness's context, in a plain group, since it holds no module of the wiring
set. -/
def checks : List (Editor.CheckGroup Editor.Test.Linked.HostContext Check) :=
  [.plain fun context =>
      contractInJobChecks ++ backendInJobChecks ++ openFakeContractChecks context]

/-- The usage, on stderr, and status 2. -/
private def usage : IO UInt32 := do
  IO.eprintln
      "usage: ReplApiTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or ReplApiTest-Linked wiring-modules"
  return 2

end ReplApiTest.Linked

/-- Runs the checks (the module docs). -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules ReplApiTest.Linked.checks do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      Editor.CheckGroup.running mode ReplApiTest.Linked.checks do
          let failed ←
            Editor.Test.Linked.HostContext.run sysroot oleans #[] fun context => do
                let checks := Editor.CheckGroup.select mode ReplApiTest.Linked.checks context
                let failed ← ReplApiTest.failures checks
                for name in failed do
                  IO.eprintln s!"FAILED: {name}"
                if failed.isEmpty then
                  IO.println s!"repl-api linked test: {checks.length} {mode.what} passed"
                return failed
          (← IO.getStdout).flush
          Editor.Test.Linked.shutdown
          IO.Process.exit (if failed.isEmpty then 0 else 1)
    | none =>
      ReplApiTest.Linked.usage
  | _ =>
    ReplApiTest.Linked.usage
