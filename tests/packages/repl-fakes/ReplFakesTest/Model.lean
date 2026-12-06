import ReplFakesTest.ReplFakes
import ReplFakesTest.ReplFakesTest.FixtureSupport

/-!
# The test driver of the package `repl-fakes`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks:

- `replFakesChecks`: the package and what it registers (`ReplFakes.lean`);
- `fixtureSupportChecks`: its fixture support
  (`ReplFakesTest/FixtureSupport.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def ReplFakesTest.checks : List (String × Bool) :=
  ReplFakesTest.replFakesChecks ++ ReplFakesTest.fixtureSupportChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed := ReplFakesTest.checks.filter fun check => !check.2
  for check in failed do
    IO.eprintln s!"FAILED: {check.1}"
  if failed.isEmpty then
    IO.println s!"repl-fakes-test: {ReplFakesTest.checks.length} checks passed"
    return 0
  else
    return 1
