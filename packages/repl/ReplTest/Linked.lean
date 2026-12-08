import Editor
import Editor.Test.Linked.Host
import Editor.Test.Linked.Services
import Repl.Compiled
import Repl.EditorPackage
import ReplApiTest.Linked.OpenContract
import ReplTest.Check
import ReplTest.Linked.Repl
import ReplTest.Linked.Repl.Complete.Listed
import ReplTest.Linked.Repl.Redraw
import ReplTest.Linked.Repl.Rendered
import ReplTest.Linked.Repl.Send

/-!
# The linked test of the package `repl`

The package-set step `run` (`tools/package-set.sh`, in `mise run ffi-test`)
builds this root's executable with the Rust library linked, and runs it in
the package's directory with the Lean toolchain's directory, the core's
`.olean` directory and the test grammars' directory. It prints `repl
linked test: N checks passed`, and exits 0 when all hold, 1 after naming on
stderr the ones that do not, and 2 for a command line that is not the
three directories, with `--wiring` after them or not. Its check set
(`ReplTest.Linked.checkSet`) holds no module of the wiring set, so with
`--wiring` it selects no check and exits 0, building no host
(`Editor.CheckGroup.running`), and `wiring-modules` prints none: its
checks run on stepped stages over repl-api's fake, and no real service.
The exit is explicit, after the library's services are shut down and its
queues quit.

Its checks are the REPL buffer's, in `ReplTest/Linked/Repl.lean`, which
mirrors the module it tests (`replChecks`), its send queue among them; and
completion at point in the input region, in
`ReplTest/Linked/Repl/Complete/Listed.lean` (`completionChecks`); rich output,
Markdown items rendered in the buffer, in `ReplTest/Linked/Repl/Rendered.lean`
(`renderedChecks`), and the buffer written item by item with rich items'
folds and command spans, in `ReplTest/Linked/Repl/Redraw.lean`
(`redrawChecks`), both plain checks on stepped stages, with no real thread
(docs/dev-practices/real-thread-checks.md); repl-api's open contract on
`repl-open` (`openContractChecks`); and the send commands, in
`ReplTest/Linked/Repl/Send.lean` (`sendChecks`), plain checks on stepped
stages too. They are handed the context of
a harness of hosts over the real elaborator
(`Editor.Test.Linked.HostContext.run`), on the base a set that holds this
Lake package elaborates config on, the config base `Editor` and this
package's entry module, `Repl.EditorPackage`, found in the core's `.olean`
directory, this package's and those of the packages it requires
(`oleanDirectories`), with the packages this Lake package hands a set's
editor (`setPackages`). It imports the config base, `Editor`, for the link
alone, as every root that links the elaborator does.
-/

/-- The packages this Lake package hands a set's editor: its own. -/
def setPackages : Array Editor.Package :=
  Repl.EditorPackage.packages

/-- The directories of the `.olean` files the base's second module,
`Repl.EditorPackage`, and what it imports are found in, from the package's
directory, where the gate runs this executable: this package's own, and
those of the packages it requires, `repl-api`, `buffers-api` and
`evil-api`, at the paths its lakefile requires them by. -/
def oleanDirectories : List String :=
  [".lake/build/lib/lean", "../repl-api/.lake/build/lib/lean",
    "../buffers-api/.lake/build/lib/lean", "../evil-api/.lake/build/lib/lean"]

/-- repl-api's open contract (`ReplApiTest/Linked/OpenContract.lean`) on
the REPL's `repl-open` (`Repl.package`), each property one check. -/
def ReplTest.Linked.openContractChecks (context : Editor.Test.Linked.HostContext) :
    List ReplTest.Check :=
  (ReplApiTest.Linked.openContractChecks context #[Repl.package]).map fun check =>
    { name := check.name, run := check.run }

/-- Every check of the linked test, in the order they run, over `context`. -/
def ReplTest.Linked.checks (context : Editor.Test.Linked.HostContext) : List ReplTest.Check :=
  ReplTest.Linked.replChecks context ++ ReplTest.Linked.completionChecks context ++
    ReplTest.Linked.renderedChecks context ++
    ReplTest.Linked.redrawChecks context ++
    ReplTest.Linked.openContractChecks context ++
    ReplTest.Linked.sendChecks context

/-- The root's check set (`Editor.CheckGroup`): its checks (`checks`), over
the harness's context, in a plain group, since it holds no module of the
wiring set. -/
def ReplTest.Linked.checkSet :
    List (Editor.CheckGroup Editor.Test.Linked.HostContext ReplTest.Check) :=
  [.plain ReplTest.Linked.checks]

/-- The usage, on stderr, and status 2. -/
private def ReplTest.Linked.usage : IO UInt32 := do
  IO.eprintln
      "usage: ReplTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or ReplTest-Linked wiring-modules"
  return 2

/-- Runs the checks (the module docs). -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules ReplTest.Linked.checkSet do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      Editor.CheckGroup.running mode ReplTest.Linked.checkSet do
          let failed ←
            Editor.Test.Linked.HostContext.run sysroot
                (":".intercalate (oleans :: oleanDirectories)) setPackages
                (fun context => do
                  let checks := Editor.CheckGroup.select mode ReplTest.Linked.checkSet context
                  let failed ← ReplTest.failures checks
                  for name in failed do
                    IO.eprintln s!"FAILED: {name}"
                  if failed.isEmpty then
                    IO.println s!"repl linked test: {checks.length} {mode.what} passed"
                  return failed)
                (imports := #[`Editor, `Repl.EditorPackage])
          (← IO.getStdout).flush
          Editor.Test.Linked.shutdown
          IO.Process.exit (if failed.isEmpty then 0 else 1)
    | none =>
      ReplTest.Linked.usage
  | _ =>
    ReplTest.Linked.usage
