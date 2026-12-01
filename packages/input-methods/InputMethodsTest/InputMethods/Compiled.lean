import InputMethods.Compiled
import InputMethodsApiTest.Contract
import InputMethodsTest.Check

/-!
# Model tests: `InputMethods/Compiled.lean`

The model tests of `InputMethods/Compiled.lean`: `inputMethodsPackageChecks`,
the contract check of the interface package this package implements,
`input-methods-api` (`InputMethodsApiTest.contract`), over the `Package`
value. The test driver's root, `InputMethodsTest/Model.lean`, runs them.
-/

namespace InputMethodsTest

/-- The checks of the package `input-methods` against the contract of
`input-methods-api`: a command under each name the interface declares, and
a toggle that turns the latest method on and off, saying so. The contract's
checks are sentences with whether each holds, and each is one check
here. -/
def inputMethodsPackageChecks : List Check :=
  (InputMethodsApiTest.contract InputMethods.package).map fun (name, held) =>
    { name, run := pure held }

end InputMethodsTest
