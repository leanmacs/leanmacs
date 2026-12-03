import Buffers.Indentation
import BuffersTest.Check
import BuffersTest.Support.Buffers

/-!
# Model tests: `Buffers/Indentation.lean`

The model tests of `Buffers/Indentation.lean`: `indentationChecks`. The
test driver's root, `BuffersTest/Model.lean`, runs them; its module doc says
what each shows.
-/

namespace BuffersTest

open Editor
open Editor.Test

/-- `driver` after the command `command` ran with `arguments` on view 0. -/
def invoked (driver : TestDriver) (command : String) (arguments : List Argument) : TestDriver :=
  (driver.stepped (driver.loop.invoke driver.handed { command, arguments })).1

/-- The own indentation of every open buffer of `driver`, by name. -/
def ownIndentations (driver : TestDriver) : List (String × Language.Indentation.Override) :=
  let state := driver.loop.state
  state.openBuffers.toList.filterMap fun id =>
    (state.buffer? id).map fun buffer => (buffer.name, buffer.indentation)

/-- The own indentation of the buffer view 0 of `driver` shows. -/
def shownIndentation (driver : TestDriver) : Option Language.Indentation.Override := do
  let target ← driver.loop.state.target? ⟨0⟩
  return target.buffer.indentation

/-- The checks of `set-tab-width` and `set-indent-unit`
(`Buffers/Indentation.lean`), on the buffer commands' driver. -/
def indentationChecks : List Check :=
  [{  name :=
        "set-tab-width with a natural, or a string of one, sets the shown buffer's own tab width, keeps its indent unit, and says what it set"
      run :=
        pure <|
          match buffersOpen with
          | some driver =>
            let unit := invoked driver Buffers.setIndentUnitName [.str "tab"]
            let byNat := invoked unit Buffers.setTabWidthName [.nat 4]
            let byText := invoked unit Buffers.setTabWidthName [.str "3"]
            shownIndentation byNat == some { unit := some .tab, tabWidth := some 4 } &&
              echoOf byNat == some (Buffers.tabWidthSet "lf.txt" 4) &&
              shownIndentation byText == some { unit := some .tab, tabWidth := some 3 } &&
              echoOf byText == some (Buffers.tabWidthSet "lf.txt" 3)
          | none => false },
    { name :=
        "set-indent-unit with tab sets a tab, and with a natural, or a string of one, that many spaces, keeping the tab width, and says what it set"
      run :=
        pure <|
          match buffersOpen with
          | some driver =>
            let width := invoked driver Buffers.setTabWidthName [.nat 8]
            let tab := invoked width Buffers.setIndentUnitName [.str "tab"]
            let byNat := invoked width Buffers.setIndentUnitName [.nat 4]
            let byText := invoked width Buffers.setIndentUnitName [.str "3"]
            shownIndentation tab == some { unit := some .tab, tabWidth := some 8 } &&
              echoOf tab == some (Buffers.indentUnitSet "lf.txt" .tab) &&
              shownIndentation byNat == some { unit := some (.spaces 4), tabWidth := some 8 } &&
              echoOf byNat == some (Buffers.indentUnitSet "lf.txt" (.spaces 4)) &&
              shownIndentation byText == some { unit := some (.spaces 3), tabWidth := some 8 }
          | none => false },
    { name :=
        "a tab width of 0 or of no number, and an indent unit of 0 spaces or of another word, are said and set nothing"
      run :=
        pure <|
          match buffersOpen with
          | some driver =>
            let refused (command : String) (argument : Argument) (said : String) : Bool :=
              let after := invoked driver command [argument]
              ownIndentations after == ownIndentations driver && echoOf after == some said
            refused Buffers.setTabWidthName (.nat 0) (Buffers.notTabWidth "0") &&
              refused Buffers.setTabWidthName (.str "wide") (Buffers.notTabWidth "wide") &&
              refused Buffers.setIndentUnitName (.nat 0) (Buffers.notIndentUnit "0") &&
              refused Buffers.setIndentUnitName (.str "spaces") (Buffers.notIndentUnit "spaces")
          | none => false },
    { name :=
        "with four buffers open, set-indent-unit 4 changes the shown buffer's own indentation alone, and the loop then resolves its unit to four spaces"
      run :=
        pure <|
          match buffersOpen with
          | some driver =>
            let after := invoked driver Buffers.setIndentUnitName [.nat 4]
            let others := (ownIndentations after).filter (·.1 != "lf.txt")
            let resolved : Option Language.IndentUnit :=
              (after.loop.state.target? ⟨0⟩).map fun target =>
                (after.handed.registered.indentationOfBuffer target.buffer).unit
            ((ownIndentations driver).all fun (_, own) => own == {}) &&
              (ownIndentations after).lookup "lf.txt" == some { unit := some (.spaces 4) } &&
              (others.all fun (_, own) => own == {}) &&
              others.length + 1 == (ownIndentations after).length &&
              resolved == some (Language.IndentUnit.spaces 4)
          | none => false },
    { name := "with no argument each asks with a prompt that runs it again with the answer"
      run :=
        pure <|
          match buffersOpen with
          | some driver =>
            let asked (command label : String) : Bool :=
              let after := invoked driver command []
              (after.loop.state.prompt.map fun prompt =>
                  (prompt.label, prompt.continuation.command)) ==
                some (label, command)
            asked Buffers.setTabWidthName Buffers.tabWidthPrompt &&
              asked Buffers.setIndentUnitName Buffers.indentUnitPrompt
          | none => false }]

end BuffersTest
