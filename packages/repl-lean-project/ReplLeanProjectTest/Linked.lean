import Editor
import Editor.Test.Linked.Host
import ReplLeanProject.EditorPackage
import ReplLeanProjectTest.Check
import ReplLeanProjectTest.Linked.ReplLeanProject.Backend
import ReplLeanProjectTest.Linked.ReplLeanProject.Child

/-!
# The linked test of the package `repl-lean-project`

The package-set step `run` (`tools/package-set.sh`, in `mise run ffi-test`)
builds this root's executable with the Rust library linked, and runs it in
the package's directory with the Lean toolchain's directory, the core's
`.olean` directory and the test grammars' directory. It prints
`repl-lean-project linked test: N checks passed`, and exits 0 when all
hold, 1 after naming on stderr the ones that do not, and 2 for a command
line that is not the three directories, with `--wiring` after them or not.
Its check set (`ReplLeanProjectTest.Linked.checkSet`) holds no module of
the wiring set, so with `--wiring` it selects no check and exits 0,
building no host (`Editor.CheckGroup.running`), and `wiring-modules` prints
none: its checks run on stepped stages over the file and process fakes,
whose children are a scripted repl. No check runs a real repl, which would
have to be fetched and built (docs/design/repl.md, "The real repl").

Its checks are the backend's, in
`ReplLeanProjectTest/Linked/ReplLeanProject/Backend.lean`, which mirrors the
module it tests: repl-api's contract (`contractChecks`, AC1), and where a
session's child starts, the env carried from input to input, an error as a
diagnostic, and a project with no repl (`backendChecks`, AC2 to AC5); and
the child's, in `ReplLeanProjectTest/Linked/ReplLeanProject/Child.lean`:
an interrupt's reset onto a new child and a stop's kill (`childChecks`,
AC6 to AC9), and a ready child that ends, or whose read or write fails,
partway through a turn (`lostChecks`). They are handed the context of a harness of
hosts over the real elaborator (`Editor.Test.Linked.HostContext.run`), on
the config base `Editor` alone, since no stage elaborates a config, with
the packages this Lake package hands a set's editor (`setPackages`). It
imports the config base, `Editor`, for the link alone, as every root that
links the elaborator does.
-/

/-- The packages this Lake package hands a set's editor: its own. -/
def setPackages : Array Editor.Package :=
  ReplLeanProject.EditorPackage.packages

/-- Every check of the linked test, in the order they run, over `context`. -/
def ReplLeanProjectTest.Linked.checks (context : Editor.Test.Linked.HostContext) :
    List ReplLeanProjectTest.Check :=
  ReplLeanProjectTest.Linked.contractChecks context ++
    ReplLeanProjectTest.Linked.backendChecks context ++
    ReplLeanProjectTest.Linked.childChecks context ++
    ReplLeanProjectTest.Linked.lostChecks context

/-- The root's check set (`Editor.CheckGroup`): its checks (`checks`), over
the harness's context, in a plain group, since it holds no module of the
wiring set. -/
def ReplLeanProjectTest.Linked.checkSet :
    List (Editor.CheckGroup Editor.Test.Linked.HostContext ReplLeanProjectTest.Check) :=
  [.plain ReplLeanProjectTest.Linked.checks]

/-- The usage, on stderr, and status 2. -/
private def ReplLeanProjectTest.Linked.usage : IO UInt32 := do
  IO.eprintln
      "usage: ReplLeanProjectTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or ReplLeanProjectTest-Linked wiring-modules"
  return 2

/-- Runs the checks (the module docs). -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules ReplLeanProjectTest.Linked.checkSet do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      Editor.CheckGroup.running mode ReplLeanProjectTest.Linked.checkSet do
          let failed ←
            Editor.Test.Linked.HostContext.run sysroot oleans setPackages fun context => do
                let checks :=
                  Editor.CheckGroup.select mode ReplLeanProjectTest.Linked.checkSet context
                let failed ← ReplLeanProjectTest.failures checks
                for name in failed do
                  IO.eprintln s!"FAILED: {name}"
                if failed.isEmpty then
                  IO.println s!"repl-lean-project linked test: {checks.length} {mode.what} passed"
                return failed
          (← IO.getStdout).flush
          Editor.Test.Linked.shutdown
          IO.Process.exit (if failed.isEmpty then 0 else 1)
    | none =>
      ReplLeanProjectTest.Linked.usage
  | _ =>
    ReplLeanProjectTest.Linked.usage
