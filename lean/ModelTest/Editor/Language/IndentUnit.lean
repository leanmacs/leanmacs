import Editor.Language.IndentUnit
import ModelTest.Check

/-!
# Model tests: `Editor/Language/IndentUnit.lean`

The model tests of `Editor/Language/IndentUnit.lean`: `indentationChecks`.
The root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The checks of a buffer's indentation (`Editor/Language/IndentUnit.lean`),
pure: the shipped default, the precedence `resolve` takes per setting, and
a buffer's own setting over a resolved fallback (`Override.over`). -/
def indentationChecks : List Check :=
  [{  name :=
        "with no setting anywhere, a buffer is indented by two spaces and draws a tab two columns wide"
      run :=
        pure
          (Language.Indentation.resolve {} {} {} == Language.Indentation.shipped &&
            Language.Indentation.shipped == { unit := .spaces 2, tabWidth := 2 }) },
    { name := "config's default beats the shipped one"
      run :=
        pure
          (Language.Indentation.resolve {} {} { unit := some .tab, tabWidth := some 8 } ==
            { unit := .tab, tabWidth := 8 }) },
    { name := "a language's entry beats config's default"
      run :=
        pure
          (Language.Indentation.resolve {} { unit := some (.spaces 4), tabWidth := some 4 }
              { unit := some .tab, tabWidth := some 8 } ==
            { unit := .spaces 4, tabWidth := 4 }) },
    { name := "a buffer's own setting beats its language's entry"
      run :=
        pure
          (Language.Indentation.resolve { unit := some .tab, tabWidth := some 3 }
              { unit := some (.spaces 4), tabWidth := some 4 } { unit := some (.spaces 8) } ==
            { unit := .tab, tabWidth := 3 }) },
    { name :=
        "each setting resolves on its own: a language that sets only its unit takes config's tab width, and a buffer that sets only its tab width keeps its language's unit"
      run :=
        pure
          (Language.Indentation.resolve {} { unit := some (.spaces 4) } { tabWidth := some 8 } ==
              { unit := .spaces 4, tabWidth := 8 } &&
            Language.Indentation.resolve { tabWidth := some 3 } { unit := some .tab } {} ==
              { unit := .tab, tabWidth := 3 }) },
    { name :=
        "a buffer's own setting over its language's resolved indentation takes each setting it sets and leaves the other to the fallback"
      run :=
        let fallback : Language.Indentation := { unit := .spaces 4, tabWidth := 8 }
        pure
          (({} : Language.Indentation.Override).over fallback == fallback &&
            ({ tabWidth := some 3 } : Language.Indentation.Override).over fallback ==
              { unit := .spaces 4, tabWidth := 3 } &&
            ({ unit := some .tab } : Language.Indentation.Override).over fallback ==
              { unit := .tab, tabWidth := 8 } &&
            ({ unit := some .tab, tabWidth := some 2 } : Language.Indentation.Override).over
                fallback ==
              { unit := .tab, tabWidth := 2 }) }]

end ModelTest
