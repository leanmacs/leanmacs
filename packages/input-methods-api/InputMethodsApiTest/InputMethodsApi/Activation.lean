import Editor.InputMethod.Composing
import Editor.Value
import InputMethodsApi
import InputMethodsApi.Activation

/-!
# Model tests: `InputMethodsApi/Activation.lean`

The tests of which method a buffer starts with: the table's latest
matching entry (`Activation.chosen`) and the decision over it and the
buffer's toggle (`Activation.decide`). The test driver's root,
`InputMethodsApiTest/Model.lean`, runs them.
-/

namespace InputMethodsApiTest

open Editor
open InputMethodsApi

/-- A method named `name`, shown as `short`, with one entry. -/
def activationMethod (name short : String) : Method :=
  { name, short, entries := #[{ keys := "\\to", translations := #["→"] }] }

/-- The facts of a buffer of major mode `major` and language `language`. -/
def factsOf (major : Option String) (language : Option String) : Activation.Facts :=
  { major, language }

/-- The checks of `InputMethodsApi/Activation.lean`, each with what must
hold as a sentence. -/
def activationChecks : List (String × Bool) :=
  let table : Array Activation := #[{ scope := .language "lean", method := some "lean" }]
  let methods := #[activationMethod "lean" "λ", activationMethod "other" "O"]
  let decided (table : Array Activation) (facts : Activation.Facts)
    (toggle : Option Value := none) : Option InputMethod.Active :=
    Activation.decide table methods facts toggle
  let lean := factsOf (some "code") (some "lean")
  [("a buffer of language lean with no toggle gets lean shown as λ",
      decided table lean == some { name := "lean", short := "λ" }),
    ("a buffer of another language, of no language, and of no mode get none",
      decided table (factsOf (some "code") (some "rust")) == none &&
        decided table (factsOf (some "code") none) == none &&
        decided table (factsOf none none) == none),
    ("a mode entry matches a buffer whose major mode is that mode and no other",
      let byMode : Array Activation := #[{ scope := .mode "fixture", method := some "other" }]
      decided byMode (factsOf (some "fixture") none) == some { name := "other", short := "O" } &&
        decided byMode (factsOf (some "fixture") (some "lean")) ==
          some { name := "other", short := "O" } &&
        decided byMode (factsOf (some "code") (some "fixture")) == none &&
        decided byMode (factsOf none none) == none),
    ("the latest matching entry decides: a later lean entry of other gives other, and a later lean entry of none gives none",
      decided (table.push { scope := .language "lean", method := some "other" }) lean ==
          some { name := "other", short := "O" } &&
        decided (table.push { scope := .language "lean", method := none }) lean == none &&
        Activation.chosen (table.push { scope := .language "lean", method := none }) lean == none),
    ("a later markdown entry of lean gives lean to a markdown buffer and leaves a Lean buffer's lean",
      let more := table.push { scope := .language "markdown", method := some "lean" }
      decided more (factsOf (some "code") (some "markdown")) ==
          some { name := "lean", short := "λ" } &&
        decided more lean == some { name := "lean", short := "λ" }),
    ("between a mode entry and a language entry that both match, the later one wins",
      let modeLast := table.push { scope := .mode "code", method := some "other" }
      let languageLast : Array Activation :=
        #[{ scope := .mode "code", method := some "other" }] ++ table
      Activation.chosen modeLast lean == some "other" &&
        Activation.chosen languageLast lean == some "lean"),
    ("with a toggle the table is not read: other's encoding gives other where the table says lean, and Value.null gives none",
      decided table lean (some ({ name := "other", short := "O" } : InputMethod.Active).encode) ==
          some { name := "other", short := "O" } &&
        decided table lean (some .null) == none),
    ("a chosen name that resolves to no method gives none",
      decided #[{ scope := .language "lean", method := some "gone" }] lean == none &&
        Activation.chosen #[{ scope := .language "lean", method := some "gone" }] lean ==
          some "gone"),
    ("the short name is the resolved one, the latest non-empty: with an entries-only value of lean after it, it stays λ",
      Activation.decide table (methods.push { name := "lean", short := "", entries := #[] }) lean
          none ==
        some { name := "lean", short := "λ" }),
    ("a scope is described as its kind and its quoted name",
      (Scope.language "lean").describe == "language \"lean\"" &&
        (Scope.mode "x").describe == "mode \"x\"")]

end InputMethodsApiTest
