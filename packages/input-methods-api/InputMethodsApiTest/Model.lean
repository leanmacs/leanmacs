import InputMethodsApiTest.InputMethodsApi
import InputMethodsApiTest.InputMethodsApi.Activation
import InputMethodsApiTest.InputMethodsApi.Table

/-!
# The test driver of the package `input-methods-api`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive. It only
imports the test modules and runs their checks: `inputMethodsApiChecks`
(`InputMethodsApiTest/InputMethodsApi.lean`), then
`inputMethodsApiTableChecks` (`InputMethodsApiTest/InputMethodsApi/Table.lean`),
then `activationChecks` (`InputMethodsApiTest/InputMethodsApi/Activation.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def InputMethodsApiTest.checks : List (String × Bool) :=
  InputMethodsApiTest.inputMethodsApiChecks ++ InputMethodsApiTest.inputMethodsApiTableChecks ++
    InputMethodsApiTest.activationChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed := InputMethodsApiTest.checks.filter fun check => !check.2
  for check in failed do
    IO.eprintln s!"FAILED: {check.1}"
  if failed.isEmpty then
    IO.println s!"input-methods-api-test: {InputMethodsApiTest.checks.length} checks passed"
    return 0
  else
    return 1
