import ReplLeanProjectTest.Check
import ReplLeanProjectTest.ReplLeanProject.Backend
import ReplLeanProjectTest.ReplLeanProject.Lakefile
import ReplLeanProjectTest.ReplLeanProject.Protocol
import ReplLeanProjectTest.ReplLeanProject.Service
import ReplLeanProjectTest.ReplLeanProject.Session

/-!
# The test driver of the package `repl-lean-project`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `protocolChecks`: the repl's wire format (`ReplLeanProject/Protocol.lean`);
- `lakefileChecks`: finding the nearest lakefile
  (`ReplLeanProject/Lakefile.lean`);
- `sessionChecks`: a session's pure rules (`ReplLeanProject/Session.lean`);
- `serviceChecks`: the service `repl-lean-project` that holds the sessions
  (`ReplLeanProject/Service.lean`): its codec, its long polls, and the job
  port's package contract over the stepped runner's pump;
- `packageChecks`: the package's registrations and the starts the backend
  refuses before it asks the service (`ReplLeanProject/Backend.lean`,
  `ReplLeanProject/Compiled.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplLeanProjectTest.checks : List ReplLeanProjectTest.Check :=
  ReplLeanProjectTest.protocolChecks ++ ReplLeanProjectTest.lakefileChecks ++
    ReplLeanProjectTest.sessionChecks ++
    ReplLeanProjectTest.serviceChecks ++
    ReplLeanProjectTest.packageChecks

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
