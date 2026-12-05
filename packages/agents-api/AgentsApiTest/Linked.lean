import AgentsApiTest.Check
import AgentsApiTest.Linked.AgentsApi.Real.PublishedSet
import AgentsApiTest.Linked.AgentsApi.Session
import AgentsApiTest.Linked.AgentsApi.Start
import Editor
import Editor.RealHost
import Editor.Test.Linked.Host
import Editor.Test.Linked.Services

/-!
# The linked test of the package `agents-api`

The root of an executable linked as the editor is linked (the core's
`editorLinked` facet, `lake build +AgentsApiTest.Linked:editorLinked`). The
gate builds it in `mise run lean` and runs it in `mise run ffi-test`
(`tools/package-set.sh`), in the package's directory, with the toolchain's
directory and the core's `.olean` directory as its arguments.

It makes the context of a harness of hosts over the real elaborator
(`Editor.Test.Linked.HostContext.run`, on the config base `Editor`, which it
imports for the link alone), starts the linked test kit's services and
pump, which only the wired group uses, and runs:

- a session through the headless host stepped on the check's thread, over
  the fake of the service `agents` (`AgentsApiTest.Linked.sessionChecks`,
  `AgentsApiTest/Linked/AgentsApi/Session.lean`): AC3;
- the start request through the same stepped host
  (`AgentsApiTest.Linked.startChecks`,
  `AgentsApiTest/Linked/AgentsApi/Start.lean`): the start contract on the
  start fake, the fake's record of its requests, and `AgentsApi.start` with
  no implementation registered;
- a user's set whose package requires `agents-api` by git from a
  repository published at a nightly tag, resolved and built with the
  toolchain's `lake` under the sysroot it is handed, through the real
  process port: the package's require alone, the user's own `agents-api`
  after it, which wins and builds, before it, which loses and the
  package-set build's require check refuses, and installed first and then
  the package, which `:package-install` places ahead of it, so it wins and
  builds (`AgentsApiTest.Linked.publishedSetChecks`,
  `AgentsApiTest/Linked/AgentsApi/Real/PublishedSet.lean`);

and says so. Its checks are a check set (`AgentsApiTest.Linked.checks`,
`Editor.CheckGroup`, `docs/dev-practices/real-thread-checks.md`, "How the
set runs"): the session's and the start request's in a plain group, then the published set's in
the group of its module of the wiring set, which the build's
`linter.wiringSet` holds true and complete. With `--wiring` after the three
arguments it runs that group alone, the stress loop's `linked-wiring`
suite (`tools/package-set.sh run --wiring`), and `wiring-modules` prints
its module, building nothing.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.AgentsApiTest.Linked : Editor.WiringSet :=
  .edge
    "its main starts the library's services and pump and hands them to the check of a user's set whose package requires agents-api by git"

/-- What every check is handed: the harness's context and the services
started for the run (`Services.start`). -/
abbrev AgentsApiTest.Linked.Context :=
  Editor.Test.Linked.HostContext × Editor.Test.Linked.Services

/-- Every check of the linked test: its check set, the session's and the
start request's checks through the stepped host in a plain group, and the published set's in the
group of `AgentsApiTest/Linked/AgentsApi/Real/PublishedSet.lean`, over the
sysroot the context was made with. -/
def AgentsApiTest.Linked.checks :
    List (Editor.CheckGroup AgentsApiTest.Linked.Context AgentsApiTest.Check) :=
  [.plain fun (context, _) =>
      AgentsApiTest.Linked.sessionChecks context ++ AgentsApiTest.Linked.startChecks context,
    .wired "AgentsApiTest.Linked.AgentsApi.Real.PublishedSet"
      wiringSet.AgentsApiTest.Linked.AgentsApi.Real.PublishedSet fun (context, services) =>
      AgentsApiTest.Linked.publishedSetChecks context.sysroot services]

/-- Runs the checks `mode` selects from the check set
(`Editor.CheckGroup.select`) with the hosts' context, made with
`HostContext.run` over `sysroot` and `oleans`, and the services and pump,
started here, and says which failed, or that they held, and that the pump
ended once the queues were quit. The exit is explicit, after the queues are
quit, as the core's linked tests' is: a task may still be blocked in the
library. -/
private def AgentsApiTest.Linked.runSelected (sysroot oleans : String)
    (mode : Editor.CheckGroup.Mode) : IO UInt32 := do
  let (failed, services) ←
    Editor.Test.Linked.HostContext.run sysroot oleans #[] fun context => do
        let services ← Editor.Test.Linked.Services.start
        let failed ←
          AgentsApiTest.failures
              (Editor.CheckGroup.select mode AgentsApiTest.Linked.checks (context, services))
        return (failed, services)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        "agents-api linked test: a session's permission request is answered while its prompt is pending, on the stepped host over the fake, the start fake holds the start contract, and a user's set whose package requires agents-api by git resolves and builds, the user's own agents-api winning when required after the package, as :package-install places it when installed first, and the set refused when it is required before"
  (← IO.getStdout).flush
  let stopped ← services.stop
  unless stopped do
    IO.eprintln "FAILED: the completion pump did not end once the queues were quit"
  IO.Process.exit (if failed.isEmpty && stopped then 0 else 1)

/-- Says the command lines it takes, and exits 2. -/
private def AgentsApiTest.Linked.usage : IO UInt32 := do
  IO.eprintln
      "usage: AgentsApiTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or AgentsApiTest-Linked wiring-modules"
  return 2

/-- Runs the checks, all or with `--wiring` the wiring set's alone, and
exits 0 when all hold, 1 when one does not; `wiring-modules` prints the
wiring set's modules; and 2 for a command line it does not take. -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules AgentsApiTest.Linked.checks do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      AgentsApiTest.Linked.runSelected sysroot oleans mode
    | none =>
      AgentsApiTest.Linked.usage
  | _ =>
    AgentsApiTest.Linked.usage
