import Editor.Extension
import Editor.Package
import Editor.Test.Hosted
import InputMethodsApi
import LeanInput.Compiled
import LeanInputTest.Check

/-!
# Model tests: `LeanInput/Compiled.lean`

The tests of the `Package` value: `leanInputPackageChecks`, what it
registers, collected with the pure collector (`Package.registered`) and
read through the kit's hosted registry. The test driver's root,
`LeanInputTest/Model.lean`, runs them.
-/

namespace LeanInputTest

open Editor
open Editor.Test

/-- The values the package registers at `InputMethodsApi.Method`, as a host
makes them. -/
def registeredMethods : Option (Array InputMethodsApi.Method) :=
  hostedAsked (hostedRegistry #[LeanInput.package]) (Extension.values InputMethodsApi.Method)

/-- The checks of the package `lean-input`. -/
def leanInputPackageChecks : List Check :=
  [{  name := "the package is named lean-input and registers no command"
      run :=
        pure
          (LeanInput.package.name == "lean-input" &&
            (Package.registered LeanInput.package).commands.isEmpty) },
    { name :=
        "the package registers exactly one value at InputMethodsApi.Method, the method lean shown as λ"
      run :=
        pure
          (registeredMethods.map (·.map fun method => (method.name, method.short)) ==
            some #[("lean", "λ")]) },
    { name := "with lean the only method registered, it is the one the toggle turns on"
      run :=
        pure
          ((registeredMethods.bind InputMethodsApi.Method.latest?).map (·.name) == some "lean") },
    { name :=
        "the package registers exactly one value at InputMethodsApi.Activation, the language lean turning lean on"
      run :=
        pure
          (hostedAsked (hostedRegistry #[LeanInput.package])
              (Extension.values InputMethodsApi.Activation) ==
            some #[{ scope := .language "lean", method := some "lean" }]) }]

end LeanInputTest
