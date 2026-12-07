import ReplLeanEditorTest.Check
import ReplLeanEditorTest.ReplLeanEditor.Session

/-!
# The test driver of the package `repl-lean-editor`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `sessionChecks`: a session's pure rules (`ReplLeanEditor/Session.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplLeanEditorTest.checks : List ReplLeanEditorTest.Check :=
  ReplLeanEditorTest.sessionChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← ReplLeanEditorTest.failures ReplLeanEditorTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"repl-lean-editor-test: {ReplLeanEditorTest.checks.length} checks passed"
    return 0
  else
    return 1
