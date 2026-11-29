import Editor.InputMethod.Composing
import Editor.Package
import Editor.Setup
import InputMethodsApi
import InputMethodsApiTest.Contract
import InputMethodsApiTest.Fake

/-!
# Model tests: `InputMethodsApi.lean`

The tests of the interface package's extension point readers, its names,
its fake and its contract check. The test driver's root,
`InputMethodsApiTest/Model.lean`, runs them.
-/

namespace InputMethodsApiTest

open Editor

/-- Whether every check of the contract over `package` holds. -/
def keeps (package : Package) : Bool :=
  (contract package).all (·.2)

/-- A package named `name` that registers a command, saying nothing, under
each of `names`. -/
def registering (name : String) (names : Array String) : Package :=
  { name
    setup :=
      for command in names do
        Editor.command command (pure ()) }

/-- A method named `name`, shown as `short`, of the entries `entries`, each
keys with one translation. -/
def methodOf (name short : String) (entries : List (String × String)) : InputMethodsApi.Method :=
  { name, short
    entries :=
      entries.toArray.map fun (keys, translation) => { keys, translations := #[translation] } }

/-- The checks of `input-methods-api`, each with what must hold as a
sentence. -/
def inputMethodsApiChecks : List (String × Bool) :=
  let first := methodOf "tex" "1" [("\\a", "α"), ("\\b", "β")]
  let other := methodOf "other" "O" [("\\a", "a")]
  let second := methodOf "tex" "2" [("\\a", "A"), ("\\c", "γ")]
  [("a method resolves over every value of its name in registration order: a later entry of the same keys replaces an earlier one where it stood, new keys come after, the short name is the latest value's, and values of other names are left out",
      InputMethodsApi.Method.resolve #[first, other, second] "tex" ==
        some (methodOf "tex" "2" [("\\a", "A"), ("\\b", "β"), ("\\c", "γ")])),
    ("a name no value has resolves to none, and one value resolves to itself",
      (InputMethodsApi.Method.resolve #[first, other] "gone").isNone &&
        InputMethodsApi.Method.resolve #[first, other] "other" == some other),
    ("the latest method is the one of the name registered last, resolved over every value of that name; none with none registered",
      InputMethodsApi.Method.latest? #[first, other, second] ==
          InputMethodsApi.Method.resolve #[first, other, second] "tex" &&
        InputMethodsApi.Method.latest? #[first, other] == some other &&
        (InputMethodsApi.Method.latest? #[]).isNone),
    ("the names the interface declares are the core's input-method-key and toggle-input-method, in that order",
      InputMethodsApi.names == #["input-method-key", "toggle-input-method"] &&
        InputMethodsApi.keyName == InputMethod.keyCommand),
    ("the fake keeps the contract: every check of it holds", keeps fake),
    ("a package that registers nothing fails the contract, with every check false",
      (contract (registering "missing" #[])).all fun (_, held) => !held),
    ("a package whose toggle does nothing fails the contract on the toggle and keeps it on the names",
      let idle := registering "idle" InputMethodsApi.names
      let checks := contract idle
      !keeps idle && (checks.take InputMethodsApi.names.size).all (·.2) &&
        (checks.drop InputMethodsApi.names.size).all fun (_, held) => !held)]

end InputMethodsApiTest
