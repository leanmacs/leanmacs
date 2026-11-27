import Editor.Floating
import Editor.State
import Editor.Test.Driver
import Editor.Test.Hosted
import TransientApi
import TransientApiTest.Contract
import TransientMenu.Commands
import TransientMenu.Compiled
import TransientMenu.Menu
import TransientMenuTest.Check

/-!
# Model tests: `TransientMenu/Commands.lean`

The model tests of the transient's commands: `commandChecks`, on the loop's
driver over the editor's models and the test scheme, hosting the package
beside the interface's probe and the kit's minibuffer as the contract does
(`TransientApiTest.contractDriver`): `C-t` opens the probe's transient
`contract-transient`, whose switch is `- s`, whose option is `- o` and whose
suffix `x` runs the probe's recorder, and `C-y` accepts a prompt. The
failing suffixes run on a probe written here instead (`failingProbe`,
`failingAfter`): `C-t` opens its transient, whose suffixes name a command
no package registers, one that gives up and one that throws. The test
driver's root, `TransientMenuTest/Model.lean`, runs them.
-/

namespace TransientMenuTest

open Editor
open Editor.Test
open TransientApi
open TransientMenu

/-- The name of the failing probe's transient. -/
def failingName : String :=
  "failing-transient"

/-- The name of a command no package registers, a suffix of the failing
probe's transient. -/
def unregisteredName : String :=
  "transient-test-unregistered"

/-- The name of the failing probe's command that gives up. -/
def givesUpName : String :=
  "transient-test-gives-up"

/-- The name of the failing probe's command that throws. -/
def throwsName : String :=
  "transient-test-throws"

/-- The failing probe's transient: the switch `- s` (`--switch`), and the
suffixes `x`, which runs the contract probe's recorder, `n`, which names a
command no package registers, `g`, whose command gives up, and `t`, whose
command throws. -/
def failingTransient : Transient :=
  { name := failingName, title := "Failing"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch }]
          suffixes :=
            #[{ key := "x", description := "Record", command := TransientApiTest.recorderName },
              { key := "n", description := "Unregistered", command := unregisteredName },
              { key := "g", description := "Gives up", command := givesUpName },
              { key := "t", description := "Throws", command := throwsName }] }] }

/-- The failing probe: a package that defines `failingTransient` and
registers the recorder and the commands that give up and throw. -/
def failingProbe : Package :=
  { name := "transient-failing-probe"
    setup := do
      define failingTransient
      commandWith TransientApiTest.recorderName fun call => message (TransientApiTest.recorded call)
      commandWith givesUpName fun _ => giveUp "gave up"
      commandWith throwsName fun _ => throw .badSelection }

/-- The driver of the failing probe's transient, bound to `C-t`, once the
keys `text` are pressed, every job settled. -/
def failingAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, failingProbe] [("C-t", invoke failingName)]).map
    fun driver => hostedSettled (fedTo driver (presses text)).1

/-- The driver of the command checks once the keys `text` are pressed. -/
def menuAfter (text : String) : Option TestDriver :=
  TransientApiTest.pressedOn TransientMenu.package text

/-- The record the commands keep in `driver`. -/
def recordOf (driver : TestDriver) : Record :=
  driver.loop.state.workspaces.getUnscoped recordStore

/-- What the focused window of `driver` shows. -/
def focusedText (driver : TestDriver) : Option String :=
  (showing driver driver.loop.state.frame.focused).bind (·.text)

/-- The probe's transient's menu with `chosen`. -/
def contractMenu (chosen : Chosen) : String :=
  render TransientApiTest.contractTransient chosen

/-- The checks of the transient's commands (the module docs). -/
def commandChecks : List Check :=
  [{  name :=
        "the prefix opens a transient float anchored to the window it was pressed in, focused, showing the menu with nothing chosen, read-only, and its keys captured under the transient's name"
      run :=
        pure <|
          match menuAfter "C-t" with
          | some driver =>
            let state := driver.loop.state
            let float := state.frame.focused
            state.frame.floats.map
                  (fun floating => (floating.view, floating.anchor, floating.pinned)) ==
                #[(float, .window ⟨0⟩, false)] &&
              focusedText driver == some (contractMenu {}) &&
              ((state.target? float).map (·.buffer.readOnly)) == some true &&
              (state.captureFor? float).map (·.label) == some TransientApiTest.contractName &&
              (recordOf driver).open?.map (·.origin) == some ⟨0⟩
          | none => false },
    { name := "a switch's key redraws its row to on, and again to off"
      run :=
        pure <|
          let on := ({} : Chosen).toggle TransientApiTest.contractTransient 0
          match menuAfter "C-t - s", menuAfter "C-t - s - s" with
          | some once, some twice =>
            focusedText once == some (contractMenu on) &&
              focusedText twice == some (contractMenu {})
          | _, _ => false },
    { name :=
        "an option's key asks for its value from the float, labelled with its description, the float kept; the answer redraws its row, and the focus is back on the float"
      run :=
        pure <|
          let set := ({} : Chosen).set TransientApiTest.contractTransient 1 "v"
          match menuAfter "C-t", menuAfter "C-t - o", menuAfter "C-t - o v C-y" with
          | some opened, some asking, some answered =>
            let float := opened.loop.state.frame.focused
            asking.loop.state.prompt.map (fun asked => (asked.label, asked.asker)) ==
                some ("An option: ", float) &&
              asking.loop.state.frame.floats.size == 1 &&
              answered.loop.state.frame.focused == float &&
              focusedText answered == some (contractMenu set) &&
              (answered.loop.state.captureFor? float).isSome
          | _, _, _ => false },
    { name :=
        "a suffix's key runs its command with the arguments chosen, closes the float, focuses the origin and remembers the arguments for the transient's name"
      run :=
        pure <|
          match menuAfter "C-t - s - o v C-y x" with
          | some driver =>
            let state := driver.loop.state
            state.echo == "recorded [--switch, --option=v] in 0" && state.frame.floats.isEmpty &&
              state.frame.focused == ⟨0⟩ &&
              (recordOf driver).remembered ==
                #[(TransientApiTest.contractName, #["--switch", "--option=v"])] &&
              (recordOf driver).open? == none
          | none => false },
    { name := "Escape runs nothing, closes the float, focuses the origin and remembers nothing"
      run :=
        pure <|
          match menuAfter "C-t - s <Escape>", menuAfter "C-t q" with
          | some escaped, some quit =>
            [escaped, quit].all fun driver =>
              let state := driver.loop.state
              !state.echo.startsWith "recorded" && state.frame.floats.isEmpty &&
                state.frame.focused == ⟨0⟩ &&
                (recordOf driver).remembered.isEmpty &&
                (recordOf driver).open? == none
          | _, _ => false },
    { name :=
        "a key the transient does not define keeps the float open and focused, and the echo area says it is not bound in the transient"
      run :=
        pure <|
          match menuAfter "C-t", menuAfter "C-t z" with
          | some opened, some refused =>
            refused.loop.state.echo == "z: not bound in contract-transient" &&
              refused.loop.state.frame.focused == opened.loop.state.frame.focused &&
              refused.loop.state.frame.floats.size == 1 &&
              focusedText refused == some (contractMenu {})
          | _, _ => false },
    { name :=
        "reopening a transient shows the arguments its last suffix ran with, in the same buffer"
      run :=
        pure <|
          match menuAfter "C-t", menuAfter "C-t - s - o v C-y x C-t" with
          | some first, some reopened =>
            focusedText reopened ==
                some (contractMenu { arguments := #["--switch", "--option=v"] }) &&
              ((showing reopened reopened.loop.state.frame.focused).map (·.id)) ==
                (showing first first.loop.state.frame.focused).map (·.id)
          | _, _ => false },
    { name :=
        "a switch toggled and then left with Escape shows, on reopening, its value from before that opening"
      run :=
        pure <|
          match menuAfter "C-t - s x C-t - s <Escape> C-t" with
          | some driver => focusedText driver == some (contractMenu { arguments := #["--switch"] })
          | none => false },
    { name := "opening a name no transient is registered under says so and opens nothing"
      run :=
        pure <|
          match TransientApiTest.contractDriver TransientMenu.package with
          | some driver =>
            let ran := hostedRan driver { command := openName, arguments := [.str "nobody"] }
            ran.loop.state.echo == "transient-open: no transient named nobody" &&
              ran.loop.state.frame.floats.isEmpty
          | none => false },
    { name := "a suffix naming a command no package registers says the command is no such command"
      run :=
        pure <|
          match failingAfter "C-t n" with
          | some driver => driver.loop.state.echo == s!"{unregisteredName}: no such command"
          | none => false },
    { name :=
        "a suffix whose command gives up or throws is rolled back to the open menu: the float open and focused, its keys captured, the values chosen shown, and what is remembered unchanged"
      run :=
        pure <|
          let remembered := #[(failingName, #["--switch"])]
          match failingAfter "C-t - s x C-t - s", failingAfter "C-t - s x C-t - s g",
            failingAfter "C-t - s x C-t - s t" with
          | some opened, some gaveUp, some threw =>
            let float := opened.loop.state.frame.focused
            float != ⟨0⟩ && (recordOf opened).remembered == remembered &&
              [gaveUp, threw].all fun driver =>
                let state := driver.loop.state
                state.frame.focused == float && state.frame.floats.map (·.view) == #[float] &&
                  (state.captureFor? float).map (·.label) == some failingName &&
                  focusedText driver == focusedText opened &&
                  recordOf driver == recordOf opened
          | _, _, _ => false },
    { name :=
        "a menu's command called where no menu is open says so: transient-infix from the origin runs nothing"
      run :=
        pure <|
          match TransientApiTest.contractDriver TransientMenu.package with
          | some driver =>
            let ran := hostedRan driver { command := infixName, arguments := [.nat 0] }
            ran.loop.state.echo == "transient-infix: no transient is open"
          | none => false }]

end TransientMenuTest
