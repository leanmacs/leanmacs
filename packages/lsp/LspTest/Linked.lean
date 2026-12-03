import Editor
import Editor.Headless
import Editor.RealHost
import Editor.Test.Linked.Host
import Editor.Test.Linked.Services
import Lsp.Packages
import LspApiTest.Contract
import LspTest.Check
import LspTest.Linked.Lsp.Completion
import LspTest.Linked.Lsp.Diagnostics
import LspTest.Linked.Lsp.Hover
import LspTest.Linked.Lsp.Navigation
import LspTest.Linked.Lsp.Real.Contract
import LspTest.Linked.Lsp.Real.InstalledSet
import LspTest.Linked.Lsp.Real.LakeServe
import LspTest.Linked.Lsp.Real.Load
import LspTest.Linked.Lsp.Session

/-!
# The linked test of the package `lsp`

The root of an executable linked as the editor is linked (the core's
`editorLinked` facet, `lake build +LspTest.Linked:editorLinked`), with the
core's glue, the package's glue and the core's Rust archive; the package's
crate is a library of its own, staged under the package's
`.lake/build/libraries/lsp/`, which `Lsp.Real`'s initialiser loads before
`main`. The gate builds it in `mise run lean` and runs it in
`mise run ffi-test` (`tools/package-set.sh`), in the package's directory,
with the toolchain's directory, the core's `.olean` directory and the test
grammars directory as its arguments (`usage`).

It makes the context of a harness of hosts over the real elaborator
(`Editor.Test.Linked.HostContext.run`, on the config base `Editor`, which it
imports for the link alone), starts the linked test kit's services and
pump, one pump a process, which only the wired groups use, and runs:

- the language sessions through a host stepped on the check's thread over
  `lsp-api`'s fake (`LspTest.Linked.sessionChecks`,
  `LspTest/Linked/Lsp/Session.lean`): AC1 to AC10 of the
  lsp-diagnostics-runner roadmap's phase 5, a save, a refused child and a
  refused patch, handed `Lsp.packages`, which
  only this root may import since they bring the library's binding, a
  plain group;
- the diagnostics shown, on the same stepped host
  (`LspTest.Linked.diagnosticsShownChecks`,
  `LspTest/Linked/Lsp/Diagnostics.lean`): AC1 to AC7 and AC9 to AC12 of the
  roadmap's phase 6, the underlines, the gutter marks, the echo, the float
  and the mode line, handed `Lsp.packages` too, a plain group;
- getting to diagnostics, on the same stepped host
  (`LspTest.Linked.diagnosticsNavigationChecks`,
  `LspTest/Linked/Lsp/Navigation.lean`): AC1 to AC7 of the roadmap's
  phase 7, the motions to a diagnostic run by the stage's `test-move` and
  the `*diagnostics*` list, handed
  `Lsp.packages` too, a plain group;
- the type under the cursor, on the same stepped host
  (`LspTest.Linked.hoverShownChecks`, `LspTest/Linked/Lsp/Hover.lean`):
  AC1 to AC4 of the roadmap's phase 8, `K`'s hover floated, the empty
  answer, the float closed and the late answer dropped, handed
  `Lsp.packages` too, a plain group;
- completion at point, on the same stepped host
  (`LspTest.Linked.completionShownChecks`,
  `LspTest/Linked/Lsp/Completion.lean`): AC1 to AC3 and AC9 of the
  completion-at-cursor roadmap's phase 4, the server's items listed, the
  late answer dropped, `.` asking by itself and an incomplete answer asked
  again, over the session's own region, the resolve of a chosen
  candidate, and a completion answered with nothing when its send is
  refused, its session ends or it is handed after the end, handed
  `Lsp.packages` too, a plain group;

and, the library's checks on real children being in the mirror of its
binding (`Lsp/Real.lean`'s module docs):

- the load of lsp's library through its glue and the core's loader
  (`LspTest.Linked.lspLoadChecks`, `LspTest/Linked/Lsp/Real/Load.lean`, a
  plain group);
- `lsp-api`'s contract against the library's binding, each property on a
  scripted server of its own (`LspTest.Linked.contractChecks`,
  `LspTest/Linked/Lsp/Real/Contract.lean`);
- the library on the real `lake serve` under the sysroot it is handed,
  through the process service, reached by a session job through
  `lsp-api`'s wrappers alone, given the package services the program's
  edge builds from lsp's packages (`Editor.Headless.packageServices
  Lsp.packages`, named here as only this root may import the headless
  host; `LspTest.Linked.lakeServeChecks`,
  `LspTest/Linked/Lsp/Real/LakeServe.lean`), and, handed `Lsp.packages`
  too, `K`'s hover floated and `foldl` completed, with its kind and, once
  chosen, its documentation, by a host stepped on the check's thread whose
  session is that library on the real `lake serve`;
- a config laid out as `install` leaves it, with lsp's library already
  built in its `lib/`, built with the toolchain's `lake` under the sysroot
  it is handed, through the real process port, with no `cargo` on the
  child's `PATH`, and its editor's probe, which passes only once lsp's
  library loaded from the config's build
  (`LspTest.Linked.lspInstalledSetChecks`,
  `LspTest/Linked/Lsp/Real/InstalledSet.lean`);

and says so. Its checks are a check set (`LspTest.Linked.checks`,
`Editor.CheckGroup`, `docs/dev-practices/real-thread-checks.md`, "How the
set runs"): the sessions' checks, the diagnostics' checks, the
navigation's checks, the hover's checks, the completion's checks and the
load's checks in a plain group each, then three
groups, of its three
modules of the wiring set, which the build's `linter.wiringSet` holds true
and complete. With `--wiring` after the three arguments it runs those
groups alone, the stress loop's `linked-wiring` suite
(`tools/package-set.sh run --wiring`), and `wiring-modules` prints their
modules, one a line, building nothing.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.LspTest.Linked : Editor.WiringSet :=
  .edge
    "its main starts the library's services and pump and hands them to the checks of lsp's library"

/-- What every check is handed: the harness's context and the services
started for the run (`Services.start`). -/
abbrev LspTest.Linked.Context :=
  Editor.Test.Linked.HostContext × Editor.Test.Linked.Services

/-- Every check of the linked test: its check set, the sessions' checks, the
diagnostics' checks, the navigation's checks, the hover's checks and the
completion's checks over `Lsp.packages` and the load's checks in a plain group each, the contract's one check in the group of
`LspTest/Linked/Lsp/Real/Contract.lean`, and the check on `lake serve` in
the group of `LspTest/Linked/Lsp/Real/LakeServe.lean`, over the context,
its sysroot among it, the package services the edge builds from lsp's
packages, and `Lsp.packages`, and the installed config's build in the
group of `LspTest/Linked/Lsp/Real/InstalledSet.lean`, over the sysroot the
context was made with. -/
def LspTest.Linked.checks : List (Editor.CheckGroup LspTest.Linked.Context LspTest.Check) :=
  [.plain fun (context, _) => LspTest.Linked.sessionChecks context Lsp.packages,
    .plain fun (context, _) => LspTest.Linked.diagnosticsShownChecks context Lsp.packages,
    .plain fun (context, _) => LspTest.Linked.diagnosticsNavigationChecks context Lsp.packages,
    .plain fun (context, _) => LspTest.Linked.hoverShownChecks context Lsp.packages,
    .plain fun (context, _) => LspTest.Linked.completionShownChecks context Lsp.packages,
    .plain fun _ => LspTest.Linked.lspLoadChecks,
    .wired "LspTest.Linked.Lsp.Real.Contract" wiringSet.LspTest.Linked.Lsp.Real.Contract
      fun (_, services) => LspTest.Linked.contractChecks services,
    .wired "LspTest.Linked.Lsp.Real.LakeServe" wiringSet.LspTest.Linked.Lsp.Real.LakeServe
      fun (context, services) =>
      LspTest.Linked.lakeServeChecks context services (Editor.Headless.packageServices Lsp.packages)
        Lsp.packages,
    .wired "LspTest.Linked.Lsp.Real.InstalledSet" wiringSet.LspTest.Linked.Lsp.Real.InstalledSet
      fun (context, services) => LspTest.Linked.lspInstalledSetChecks context.sysroot services]

/-- Runs the checks `mode` selects from the check set
(`Editor.CheckGroup.select`) with the hosts' context, made with
`HostContext.run` over `sysroot` and `oleans`, and the services and pump,
started here, and says which failed, or that they held, and that the pump
ended once the queues were quit. The exit is explicit, after the queues are
quit, as the core's linked tests' is: a task may still be blocked in the
library. -/
private def LspTest.Linked.runSelected (sysroot oleans : String) (mode : Editor.CheckGroup.Mode) :
    IO UInt32 := do
  let (failed, services) ←
    Editor.Test.Linked.HostContext.run sysroot oleans #[] fun context => do
        let services ← Editor.Test.Linked.Services.start
        let failed ←
          LspTest.failures (Editor.CheckGroup.select mode LspTest.Linked.checks (context, services))
        return (failed, services)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        s!"lsp linked test: the language sessions hold on the stepped host over lsp-api's fake, lsp's library loads, lsp-api's {LspApiTest.Contract.properties.length} properties hold on it over scripted servers, and it reads the real lake serve's diagnostics, an #eval's value among them, each request completed through the completion queue, and the diagnostics are shown, moved to and listed, the hover floated and completions listed on the stepped host and on a host whose session is the real lake serve"
  (← IO.getStdout).flush
  let stopped ← services.stop
  unless stopped do
    IO.eprintln "FAILED: the completion pump did not end once the queues were quit"
  IO.Process.exit (if failed.isEmpty && stopped then 0 else 1)

/-- Says the command lines it takes, and exits 2. -/
private def LspTest.Linked.usage : IO UInt32 := do
  IO.eprintln
      "usage: LspTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or LspTest-Linked wiring-modules"
  return 2

/-- Runs the checks, all or with `--wiring` the wiring set's alone, and
exits 0 when all hold, 1 when one does not; `wiring-modules` prints the
wiring set's modules; and 2 for a command line it does not take. -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules LspTest.Linked.checks do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      LspTest.Linked.runSelected sysroot oleans mode
    | none =>
      LspTest.Linked.usage
  | _ =>
    LspTest.Linked.usage
