import EvilApi
import EvilApiTest.Contract
import EvilApiTest.Fake

/-!
# Model tests: `EvilApi.lean`

The tests of the interface package's names, its fake and its contract
check. The test driver's root, `EvilApiTest/Model.lean`, runs them.
-/

namespace EvilApiTest

open Editor

/-- Whether every check of the contract over `package` holds. -/
def keeps (package : Package) : Bool :=
  (contractChecks package).all (·.2)

/-- The checks of `evil-api`, each with what must hold as a sentence. -/
def evilApiChecks : List (String × Bool) :=
  [("the names `insert-newline`, `insert-tab`, `undo` and `redo` are the ones the interface declares, the names completion at point and the Edit menu run",
      EvilApi.insertNewlineName == "insert-newline" && EvilApi.insertTabName == "insert-tab" &&
        EvilApi.undoName == "undo" &&
        EvilApi.redoName == "redo" &&
        EvilApi.names == #["insert-newline", "insert-tab", "undo", "redo"]),
    ("the Vim scheme's name, which a mode's hand-tuned keys for it name, is `vim`, and is no command's name the contract holds an implementation to",
      EvilApi.schemeName == "vim" && !EvilApi.names.contains EvilApi.schemeName),
    ("the text width with no value registered is 79", EvilApi.defaultTextWidth == 79),
    ("EvilApi.textWidth 20 registers one value at the point TextWidth, of 20 columns, under the setting EvilApi.textWidth",
      match Config.Registrations.ofSetup (EvilApi.textWidth 20) with
      | .ok collected =>
        collected.settings == #["EvilApi.textWidth"] &&
          match collected.extensions.toList with
          | [(key, value)] =>
            key == TypeName.typeName EvilApi.TextWidth &&
              (value.get? EvilApi.TextWidth).map (·.columns) == some 20
          | _ => false
      | .error _ => false),
    ("a setup that calls EvilApi.textWidth twice is refused with a message naming the setting, whatever the widths",
      let refused (first second : Nat) : Option String :=
        match
          Config.Registrations.ofSetup do
            EvilApi.textWidth first
            EvilApi.textWidth second with
        | .error said => some said
        | .ok _ => none
      refused 20 40 == some (Config.Registrations.settingTwice "EvilApi.textWidth") &&
        refused 20 20 == some (Config.Registrations.settingTwice "EvilApi.textWidth")),
    ("the fake keeps the contract: every check of it holds", keeps fake),
    ("a package that registers nothing fails the contract, with the check for each of the four names false",
      let missing : Package := { name := "missing", setup := pure () }
      !keeps missing &&
        ["`insert-newline`", "`insert-tab`", "`undo`", "`redo`"].all fun quoted =>
          (contractChecks missing).any fun (sentence, held) =>
            !held && (sentence.splitOn quoted).length > 1),
    ("a package that registers three of the four names fails the contract",
      !keeps
          { name := "three"
            setup := do
              Editor.command EvilApi.insertNewlineName (Editor.message "three")
              Editor.command EvilApi.insertTabName (Editor.message "three")
              Editor.command EvilApi.undoName (Editor.message "three") })]

end EvilApiTest
