import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.Invocation
import Editor.Language
import Editor.ModeLine
import Editor.Package
import Editor.Setup
import Editor.State
import Editor.Test.Driver
import Editor.Test.Editing
import Editor.Test.Hosted
import Editor.Test.Shell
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

/-- The fixture: it registers `fixtureMethod`, the test scheme's
`self-insert`, which replaces what the selection covers with its argument,
and, for the checks of which buffers start with the method on:

- the core's `code` mode, which a host registers and this driver does not,
  and a mode `fixture-mode`;
- the entries of the table `.language "test-lang"` and `.mode
  "fixture-mode"`, each of `test`;
- `enter`, which records its first argument as the language of the view's
  buffer (none for an empty one) and then sets its second as the major
  mode, as a file is opened (`packages/files/Files.lean`, `adopt`);
- `ask`, which opens the prompt `Q: ` answered by `answered`, which does
  nothing, and `cancel`, which cancels the open prompt. -/
def fixture : Package :=
  { name := "fixture"
    setup := do
      Extension.add fixtureMethod
      defineMode Language.codeMode
      defineMode { name := "fixture-mode" }
      Extension.add
          ({ scope := .language "test-lang", method := some "test" } : InputMethodsApi.Activation)
      Extension.add
          ({ scope := .mode "fixture-mode", method := some "test" } : InputMethodsApi.Activation)
      commandWith "self-insert" fun call => do
          if let .str text :: _ := call.arguments then
            call.target.replaceSelections text
      commandWith "enter" fun call => do
          if let [.str language, .str mode] := call.arguments then
            discard <|
                call.target.window.buffer.setLanguage
                  (if language.isEmpty then none else some language)
            discard <| call.target.window.id.setMajorMode mode
      commandWith "ask" fun _ => discard <| Editor.prompt "Q: " { command := "answered" }
      command "answered" (pure ())
      command "cancel" (discard cancelPrompt) }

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

/-- `driver` once `enter` has recorded `language` as buffer 0's language
(none for an empty one) and set `mode` as its major mode. -/
def enteredIn (driver : TestDriver) (language mode : String) : TestDriver :=
  hostedRan driver { command := "enter", arguments := [.str language, .str mode] }

/-- The method buffer `id` of `driver` has on. -/
def activeIn (driver : TestDriver) (id : BufferId := ⟨0⟩) : Option InputMethod.Active :=
  (driver.loop.state.buffer? id).bind InputMethod.active?

/-- The text of the open prompt's minibuffer, if one is open. -/
def promptText (driver : TestDriver) : Option String :=
  driver.loop.state.prompt.bind fun asked => (showing driver asked.view).bind (·.text)

/-- The `input-method` segment's fields of buffer `id` of `driver`. -/
def segmentOf (driver : TestDriver) (id : BufferId := ⟨0⟩) : Option (Array StatusField) :=
  (driver.loop.state.buffer? id).map fun buffer => InputMethods.segment.fields { buffer }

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
              fieldsOf off == some #[] },
    { name :=
        "entering code in a buffer of language test-lang turns test on: the buffer's method is test, and the mode line's input-method field is T"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let entered := enteredIn driver "test-lang" "code"
            activeIn entered == some { name := "test", short := "T" } &&
              segmentOf entered == some #[ModeLine.field "T" ModeLine.secondaryFace] &&
              echoOf entered != some "input method test on" },
    { name :=
        "entering code in a buffer of another language leaves no method on, and no input-method field"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let entered := enteredIn driver "rust" "code"
            activeIn entered == none && segmentOf entered == some #[] &&
              ((entered.loop.state.buffer? ⟨0⟩).bind (·.major)) == some "code" },
    { name := "entering fixture-mode in a buffer of no language turns test on"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            activeIn (enteredIn driver "" "fixture-mode") ==
              some { name := "test", short := "T" } },
    { name := "a buffer toggled off before its mode is entered stays off"
      run :=
        pure <|
          methodOnDriver.any fun driver =>
            let off := hostedRan driver { command := InputMethodsApi.toggleName }
            let entered := enteredIn off "test-lang" "code"
            activeIn entered == none &&
              ((entered.loop.state.buffer? ⟨0⟩).bind (·.major)) == some "code" },
    { name :=
        "a buffer already on keeps its method when its mode changes to one the table maps to none"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let changed := enteredIn (enteredIn driver "" "fixture-mode") "" "code"
            activeIn changed == some { name := "test", short := "T" } &&
              ((changed.loop.state.buffer? ⟨0⟩).bind (·.major)) == some "code" },
    { name := "in a buffer the table turned on, \\, t, o and Space commit → with no toggle run"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            driverText (keysFed (enteredIn driver "test-lang" "code") "\\ t o SPC") == some "→" },
    { name :=
        "a prompt asked from a buffer the table turned on composes \\, t, o and Space into → in the minibuffer's text"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let asked := hostedRan (enteredIn driver "test-lang" "code") { command := "ask" }
            asked.loop.state.prompt.isSome && promptText (keysFed asked "\\ t o SPC") == some "→" },
    { name := "a prompt asked from a buffer toggled off types \\, t and o as typed"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let off :=
              hostedRan (enteredIn driver "test-lang" "code")
                { command := InputMethodsApi.toggleName }
            let asked := hostedRan off { command := "ask" }
            activeIn off == none && asked.loop.state.prompt.isSome &&
              promptText (keysFed asked "\\ t o") == some "\\to" },
    { name :=
        "toggling in the prompt turns the prompt's method off and leaves the asking buffer's on, before and after the prompt is cancelled"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture]).any fun driver =>
            let asked := hostedRan (enteredIn driver "test-lang" "code") { command := "ask" }
            let toggled := hostedRan asked { command := InputMethodsApi.toggleName }
            let cancelled := hostedRan toggled { command := "cancel" }
            match toggled.loop.state.prompt with
            | none => false
            | some prompt =>
              let minibuffer := (toggled.loop.state.window? prompt.view).map (·.buffer)
              (minibuffer.bind (activeIn asked ·)) == some { name := "test", short := "T" } &&
                (minibuffer.bind (activeIn toggled ·)) == none &&
                echoOf toggled == some "input method test off" &&
                activeIn toggled == some { name := "test", short := "T" } &&
                cancelled.loop.state.prompt.isNone &&
                activeIn cancelled == some { name := "test", short := "T" } },
    { name :=
        "with other the latest method, toggling a test-lang buffer off and on again turns test on, the table's, and toggling the scratch buffer on turns other on"
      run :=
        pure <|
          (hostedDriver #[InputMethods.package, fixture, otherFixture]).any fun driver =>
            let scratch := hostedRan driver { command := InputMethodsApi.toggleName }
            let entered := enteredIn driver "test-lang" "code"
            let off := hostedRan entered { command := InputMethodsApi.toggleName }
            let on := hostedRan off { command := InputMethodsApi.toggleName }
            activeIn scratch == some { name := "other", short := "O" } &&
              activeIn entered == some { name := "test", short := "T" } &&
              activeIn off == none &&
              activeIn on == some { name := "test", short := "T" } &&
              echoOf on == some "input method test on" }]

end InputMethodsTest
