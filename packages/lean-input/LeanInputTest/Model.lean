import LeanInputTest.Check
import LeanInputTest.LeanInput
import LeanInputTest.LeanInput.Abbreviations
import LeanInputTest.LeanInput.Compiled

/-!
# The test driver of the package `lean-input`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks.

Each test module mirrors the module it tests:

- `leanInputChecks` (`LeanInputTest/LeanInput.lean`): how the package reads
  an abbreviations file, over small documents written in the checks;
- `abbreviationsChecks` (`LeanInputTest/LeanInput/Abbreviations.lean`): the
  vendored file, every entry of it in the registered table, the criteria's
  abbreviations, and config's additions and overrides;
- `leanInputPackageChecks` (`LeanInputTest/LeanInput/Compiled.lean`): what
  the `Package` value registers.
-/

/-- Every check of the test driver, in the order they run. -/
def LeanInputTest.checks : List LeanInputTest.Check :=
  LeanInputTest.leanInputChecks ++ LeanInputTest.abbreviationsChecks ++
    LeanInputTest.leanInputPackageChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← LeanInputTest.failures LeanInputTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"lean-input-test: {LeanInputTest.checks.length} checks passed"
    return 0
  else
    return 1
