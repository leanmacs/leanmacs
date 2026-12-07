import Editor
import Editor.Test.Linked.Host
import ReplLeanEditor.EditorPackage
import ReplLeanEditorTest.Check
import ReplLeanEditorTest.Linked.ReplLeanEditor.Backend
import ReplLeanEditorTest.Linked.ReplLeanEditor.Evaluate
import ReplLeanEditorTest.Linked.ReplLeanEditor.Reload

/-!
# The linked test of the package `repl-lean-editor`

The package-set step `run` (`tools/package-set.sh`, in `mise run ffi-test`)
builds this root's executable with the Rust library linked, and runs it in
the package's directory with the Lean toolchain's directory, the core's
`.olean` directory and the test grammars' directory. It prints
`repl-lean-editor linked test: N checks passed`, and exits 0 when all
hold, 1 after naming on stderr the ones that do not, and 2 for a command
line that is not the three directories, with `--wiring` after them or not.
Its check set (`ReplLeanEditorTest.Linked.checkSet`) holds no module of the
wiring set, so with `--wiring` it selects no check and exits 0, building no
host (`Editor.CheckGroup.running`), and `wiring-modules` prints none: its
checks run on stepped stages, the evaluation adapter answering on the
job's own thread. The exit is explicit, after the library's services are
shut down and its queues quit.

Its checks are the backend's on the real elaborator, in
`ReplLeanEditorTest/Linked/ReplLeanEditor/Backend.lean`, which mirrors the
module it tests: repl-api's contract (`contractChecks`, AC1) and the
evaluations (`backendChecks`, AC2 to AC7); an `EditorM` input whose
program does not run to its end, in
`ReplLeanEditorTest/Linked/ReplLeanEditor/Evaluate.lean` (`endingChecks`);
and a reload under a session, in
`ReplLeanEditorTest/Linked/ReplLeanEditor/Reload.lean` (`reloadChecks`, AC8
to AC10). They are handed the context of a harness of hosts over the real
elaborator (`Editor.Test.Linked.HostContext.run`), on the base a set that
holds this Lake package elaborates config on, the config base `Editor` and
this package's entry module, `ReplLeanEditor.EditorPackage`, found in the
core's `.olean` directory, this package's and those of the packages it
requires (`oleanDirectories`), with the packages this Lake package hands a
set's editor (`setPackages`). It imports the config base, `Editor`, for
the link alone, as every root that links the elaborator does.
-/

/-- The packages this Lake package hands a set's editor: its own. -/
def setPackages : Array Editor.Package :=
  ReplLeanEditor.EditorPackage.packages

/-- The directories of the `.olean` files the base's second module,
`ReplLeanEditor.EditorPackage`, and what it imports are found in, from the
package's directory, where the gate runs this executable: this package's
own, and those of the packages it requires, `repl-api` and `buffers-api`,
at the paths its lakefile requires them by. -/
def oleanDirectories : List String :=
  [".lake/build/lib/lean", "../repl-api/.lake/build/lib/lean",
    "../buffers-api/.lake/build/lib/lean"]

/-- Every check of the linked test, in the order they run, over `context`. -/
def ReplLeanEditorTest.Linked.checks (context : Editor.Test.Linked.HostContext) :
    List ReplLeanEditorTest.Check :=
  ReplLeanEditorTest.Linked.contractChecks context ++
    ReplLeanEditorTest.Linked.backendChecks context ++
    ReplLeanEditorTest.Linked.endingChecks context ++
    ReplLeanEditorTest.Linked.reloadChecks context

/-- The root's check set (`Editor.CheckGroup`): its checks (`checks`), over
the harness's context, in a plain group, since it holds no module of the
wiring set. -/
def ReplLeanEditorTest.Linked.checkSet :
    List (Editor.CheckGroup Editor.Test.Linked.HostContext ReplLeanEditorTest.Check) :=
  [.plain ReplLeanEditorTest.Linked.checks]

/-- The usage, on stderr, and status 2. -/
private def ReplLeanEditorTest.Linked.usage : IO UInt32 := do
  IO.eprintln
      "usage: ReplLeanEditorTest-Linked <sysroot> <core olean dir> <test grammars dir> [--wiring], or ReplLeanEditorTest-Linked wiring-modules"
  return 2

/-- Runs the checks (the module docs). -/
def main (arguments : List String) : IO UInt32 := do
  match arguments with
  | ["wiring-modules"] =>
    for module in Editor.CheckGroup.modules ReplLeanEditorTest.Linked.checkSet do
      IO.println module
    return 0
  | sysroot :: oleans :: _ :: rest =>
    match Editor.CheckGroup.Mode.ofArguments? rest with
    | some mode =>
      Editor.CheckGroup.running mode ReplLeanEditorTest.Linked.checkSet do
          let failed ←
            Editor.Test.Linked.HostContext.run sysroot
                (":".intercalate (oleans :: oleanDirectories)) setPackages
                (fun context => do
                  let checks :=
                    Editor.CheckGroup.select mode ReplLeanEditorTest.Linked.checkSet context
                  let failed ← ReplLeanEditorTest.failures checks
                  for name in failed do
                    IO.eprintln s!"FAILED: {name}"
                  if failed.isEmpty then
                    IO.println s!"repl-lean-editor linked test: {checks.length} {mode.what} passed"
                  return failed)
                (imports := #[`Editor, `ReplLeanEditor.EditorPackage])
          (← IO.getStdout).flush
          Editor.Test.Linked.shutdown
          IO.Process.exit (if failed.isEmpty then 0 else 1)
    | none =>
      ReplLeanEditorTest.Linked.usage
  | _ =>
    ReplLeanEditorTest.Linked.usage
