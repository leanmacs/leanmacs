import ReplLeanProjectTest.Check
import ReplLeanProjectTest.ReplLeanProject.Protocol

/-!
# The test driver of the package `repl-lean-project`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `protocolChecks`: the repl's wire format (`ReplLeanProject/Protocol.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplLeanProjectTest.checks : List ReplLeanProjectTest.Check :=
  ReplLeanProjectTest.protocolChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← ReplLeanProjectTest.failures ReplLeanProjectTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"repl-lean-project-test: {ReplLeanProjectTest.checks.length} checks passed"
    return 0
  else
    return 1
