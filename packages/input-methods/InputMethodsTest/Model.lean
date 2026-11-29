import InputMethodsTest.Check
import InputMethodsTest.InputMethods
import InputMethodsTest.InputMethods.Compiled
import InputMethodsTest.InputMethods.Quail

/-!
# The test driver of the package `input-methods`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks.

Each test module mirrors the module it tests: the checks of
`InputMethods/Quail.lean` are in `InputMethodsTest/InputMethods/Quail.lean`,
those of `InputMethods.lean` in `InputMethodsTest/InputMethods.lean`, and
those of `InputMethods/Compiled.lean` in
`InputMethodsTest/InputMethods/Compiled.lean`.

- `quailChecks`: the pure engine, one rule a check, over tables built in
  the checks;
- `inputMethodsChecks`: the commands and the segment on the kit's hosted
  driver over the package and a fixture with a method `test`;
- `inputMethodsPackageChecks`: the `Package` value against the contract
  check of `input-methods-api`, each of the contract's checks one check
  here.
-/

/-- Every check of the test driver, in the order they run. -/
def InputMethodsTest.checks : List InputMethodsTest.Check :=
  InputMethodsTest.quailChecks ++ InputMethodsTest.inputMethodsChecks ++
    InputMethodsTest.inputMethodsPackageChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← InputMethodsTest.failures InputMethodsTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"input-methods-test: {InputMethodsTest.checks.length} checks passed"
    return 0
  else
    return 1
