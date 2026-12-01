import LeanInput
import LeanInputTest.Check

/-!
# Model tests: `LeanInput.lean`

The tests of how the package reads Lean's abbreviations file:
`leanInputChecks`, over small documents written in the checks. The test
driver's root, `LeanInputTest/Model.lean`, runs them.
-/

namespace LeanInputTest

/-- The entries `source` makes (`LeanInput.entriesOf`), if it makes any. -/
def entriesFrom (source : String) : Option (Array InputMethodsApi.Entry) :=
  (LeanInput.entriesOf source).toOption

/-- Why `source` makes no entries (`LeanInput.entriesOf`); empty when it
makes some. -/
def refusalFrom (source : String) : String :=
  match LeanInput.entriesOf source with
  | .error message => message
  | .ok _ => ""

/-- The checks of `LeanInput.lean`. -/
def leanInputChecks : List Check :=
  [{  name := "the method is lean, shown as λ, and its leader is a backslash"
      run :=
        pure (LeanInput.name == "lean" && LeanInput.short == "λ" && LeanInput.leader == "\\") },
    { name :=
        "each member of the document is an entry, in order, its keys the leader and the member's name and its one translation the member's value, the cursor marker kept in the text"
      run :=
        pure
          (entriesFrom "{\"to\": \"→\", \"<>\": \"⟨$CURSOR⟩\", \"a\": \"α\"}" ==
            some
              #[{ keys := "\\to", translations := #["→"] },
                { keys := "\\<>", translations := #["⟨$CURSOR⟩"] },
                { keys := "\\a", translations := #["α"] }]) },
    { name := "the member named by a backslash becomes the keys of two backslashes"
      run :=
        pure
          (entriesFrom "{\"\\\\\": \"\\\\\"}" ==
            some #[{ keys := "\\\\", translations := #["\\"] }]) },
    { name := "a member that is not a string is refused by its name"
      run :=
        pure
          (refusalFrom "{\"to\": \"→\", \"bad\": 1}" == LeanInput.notAString "bad" &&
            LeanInput.notAString "bad" == "the abbreviation \"bad\" is not a string") },
    { name := "a document that does not parse, and one that is not an object, are refused"
      run :=
        pure
          ((refusalFrom "{\"to\": ").startsWith "the abbreviations file does not parse: " &&
            refusalFrom "[]" == LeanInput.notAnObject &&
            LeanInput.notAnObject == "the abbreviations file is not a JSON object") }]

end LeanInputTest
