import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.Invocation
import Editor.ModeLine
import Editor.Package
import Editor.Setup
import Editor.State
import Editor.Test.Driver
import Editor.Test.Editing
import Editor.Test.Hosted
import InputMethods
import InputMethods.Compiled
import InputMethodsApi
import InputMethodsTest.Check

/-!
# Model tests: `InputMethods.lean`

The model tests of the commands and the segment: `inputMethodsChecks`, on
the kit's hosted driver (`Editor.Test.hostedDriver`) over the package and a
fixture written here, with the test scheme, whose views all take text.
They hold the phase's criteria 1 to 5 and 7. The test driver's root,
`InputMethodsTest/Model.lean`, runs them.
-/

namespace InputMethodsTest

open Editor
open Editor.Test

/-- The method the fixture registers: `test`, shown as `T`, with `\to`,
`\a`, `\and`, `\v`, which has three translations, and `\<>`, which leaves
the cursor between its brackets. -/
def fixtureMethod : InputMethodsApi.Method :=
  { name := "test", short := "T"
    entries :=
      #[{ keys := "\\to", translations := #["→"] }, { keys := "\\a", translations := #["α"] },
        { keys := "\\and", translations := #["∧"] },
        { keys := "\\v", translations := #["a", "b", "c"] },
        { keys := "\\<>", translations := #["⟨$CURSOR⟩"] }] }

/-- The fixture: it registers `fixtureMethod` and the test scheme's
`self-insert`, which replaces what the selection covers with its
argument. -/
def fixture : Package :=
  { name := "fixture"
    setup := do
      Extension.add fixtureMethod
      commandWith "self-insert" fun call => do
          if let .str text :: _ := call.arguments then
            call.target.replaceSelections text }

/-- A fixture that registers a second method, `other`, shown as `O`, with
`\o` giving `ø` and nothing else. Installed before `fixture`, it leaves
`test` the latest method, the one `toggle-input-method` turns on. -/
def otherFixture : Package :=
  { name := "other-fixture"
    setup :=
      Extension.add
        ({  name := "other", short := "O"
            entries := #[{ keys := "\\o", translations := #["ø"] }] } : InputMethodsApi.Method) }

/-- A driver over the package and `fixture`, once `toggle-input-method` has
turned the method on in buffer 0. -/
def methodOnDriver : Option TestDriver :=
  (hostedDriver #[InputMethods.package, fixture]).map fun driver =>
    hostedRan driver { command := InputMethodsApi.toggleName }

/-- `methodOnDriver` fed the presses of the keys `text` names. -/
def typedOn (text : String) : Option TestDriver :=
  methodOnDriver.map (keysFed · text)

/-- The preedit of the last scene `driver` published. -/
def preeditOf (driver : TestDriver) : Option String :=
  (driver.model.display.scenes.back?).bind (·.preedit)

/-- The checks of the commands and the segment (`InputMethods.lean`). -/
def inputMethodsChecks : List Check :=
  [{  name :=
        "toggle-input-method turns the latest method registered on in the buffer and says input method test on"
      run :=
        pure <|
          methodOnDriver.any fun driver =>
            echoOf driver == some "input method test on" &&
              (driver.loop.state.buffer? ⟨0⟩).bind InputMethod.active? ==
                some { name := "test", short := "T" } },
    { name :=
        "with \\to → →, typing \\, t, o and then the character key \" \" (Space as a window reports it) in a view that takes text commits →: the buffer holds → with the cursor after it and no space, and the preedit is cleared"
      run :=
        pure <|
          (typedOn "\\ t o SPC").any fun driver =>
            driverText driver == some "→" &&
              ((showing driver).bind (·.cursors)) == some #[⟨3, 3⟩] &&
              preeditOf driver == none &&
              driver.loop.state.composing.isNone },
    { name :=
        "with \\<> → ⟨$CURSOR⟩, typing \\, <, > and then the character key \" \" leaves ⟨⟩ with the cursor at byte 3, between the brackets"
      run :=
        pure <|
          (typedOn "\\ < > SPC").any fun driver =>
            driverText driver == some "⟨⟩" &&
              ((showing driver).bind (·.cursors)) == some #[⟨3, 3⟩] },
    { name :=
        "while \\t is pending, the published scene's preedit is \\t and the buffer's text is as it was"
      run :=
        pure <|
          (typedOn "\\ t").any fun driver =>
            preeditOf driver == some "\\t" && driverText driver == some "" },
    { name := "with \\a → α and \\and → ∧, typing \\, a, x leaves αx in the buffer"
      run := pure <| (typedOn "\\ a x").any fun driver => driverText driver == some "αx" },
    { name :=
        "an entry with three translations shows \\v [1/1] 1.a 2.b 3.c in the echo area, and typing 2 commits b"
      run :=
        pure <|
          match typedOn "\\ v" with
          | none => false
          | some driver =>
            echoOf driver == some "\\v [1/1] 1.a 2.b 3.c" &&
              driverText (keysFed driver "2") == some "b" },
    { name :=
        "a digit after \\to, which shows no candidates, is typed: \\, t, o, 1 leave →1 in the buffer"
      run := pure <| (typedOn "\\ t o 1").any fun driver => driverText driver == some "→1" },
    { name := "<Backspace> while \\to is pending leaves the preedit \\t and the buffer unchanged"
      run :=
        pure <|
          (typedOn "\\ t o <Backspace>").any fun driver =>
            preeditOf driver == some "\\t" && driverText driver == some "" },
    { name :=
        "toggle-input-method in a buffer with the method on says input method test off, and \\, t, o then leave \\to in the buffer with no preedit"
      run :=
        pure <|
          methodOnDriver.any fun driver =>
            let off := hostedRan driver { command := InputMethodsApi.toggleName }
            let typed := keysFed off "\\ t o"
            echoOf off == some "input method test off" && driverText typed == some "\\to" &&
              preeditOf typed == none },
    { name :=
        "turning the method off while it composes drops the composition and its preedit, committing nothing"
      run :=
        pure <|
          (typedOn "\\ t").any fun driver =>
            let off := hostedRan driver { command := InputMethodsApi.toggleName }
            off.loop.state.composing.isNone && preeditOf off == none && driverText off == some "" },
    { name :=
        "with no method registered, toggle-input-method gives up saying no input method is registered"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package]).any fun driver =>
            let toggled := hostedRan driver { command := InputMethodsApi.toggleName }
            echoOf toggled == some "toggle-input-method: no input method is registered" &&
              ((toggled.loop.state.buffer? ⟨0⟩).bind InputMethod.active?).isNone },
    { name :=
        "a key routed to a method that resolves to nothing is handed on: with the buffer's method named gone, \\ and a are typed"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let gone : InputMethod.Active := { name := "gone", short := "G" }
            let state := (driver.loop.state.setValue ⟨0⟩ InputMethod.bufferLocal gone.encode).2
            let typed := keysFed { driver with loop := { driver.loop with state } } "\\ a"
            driverText typed == some "\\a" && typed.loop.state.composing.isNone },
    { name :=
        "input-method-key composes with the method its call's argument names, the one the loop routed the key for, and does not read the buffer's method again: with test on in the buffer and the argument naming other, \\, o and Space commit ø"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, otherFixture, fixture]).any fun driver =>
            let on := hostedRan driver { command := InputMethodsApi.toggleName }
            let keys := on.keys
            let naming : Loop.Keys TestScheme.scheme :=
              { keys with
                command? := fun name =>
                  (keys.command? name).map fun run =>
                    if name == InputMethod.keyCommand then fun call =>
                      run { call with arguments := [.str "other"] }
                    else run }
            ((on.loop.state.buffer? ⟨0⟩).bind InputMethod.active?).map (·.name) == some "test" &&
              driverText (keysFed { on with keys := naming } "\\ o SPC") == some "ø" },
    { name :=
        "the segment input-method shows the buffer's method's short name in mode-line.secondary while it is on, and nothing once it is off"
      run :=
        pure <|
          methodOnDriver.any fun driver =>
            let off := hostedRan driver { command := InputMethodsApi.toggleName }
            let fieldsOf (driver : TestDriver) : Option (Array StatusField) :=
              (driver.loop.state.buffer? ⟨0⟩).map fun buffer =>
                InputMethods.segment.fields { buffer }
            InputMethods.segment.name == "input-method" &&
              fieldsOf driver == some #[ModeLine.field "T" ModeLine.secondaryFace] &&
              fieldsOf off == some #[] }]

end InputMethodsTest
