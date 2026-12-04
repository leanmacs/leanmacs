import Editor.Floating
import Editor.State
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Minibuffer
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
no package registers, one that gives up and one that throws. The layout
checks run on a probe of two groups written here too (`columnsProbe`,
`columnsAfter`), its frame resized to a width that holds its columns or
does not. The provider checks open the probe's provided transient,
bound to `C-u`, from an origin whose text is `a`, stepped with `fedTo` so
the provider's read is still pending, then with the read settled
(`providedFed`, `providedComputed`); `C-g` cancels a prompt. The malformed
recompute's check opens the probe's malformed transient, bound to `C-r`. The check of
an option answered after a recompute that moved its row runs on a probe
written here (`shiftingProbe`, `shiftingAfter`), whose provider's read puts
a switch before its option. The check of words for a value opens the
probe's labelled transient, bound to `C-l`, from an origin whose text is
`a` or empty (`labelledComputed`). The choice checks run on a probe
written here (`choiceProbe`, `choiceAfter`), whose transient has a long,
a short, a forced, an empty choice and an option with candidates, `C-t`
opening it, `C-y` accepting a prompt and `C-n` choosing its next
candidate. The conditional rows' checks open the contract probe's
`contract-conditional`, bound to `C-w`, and draw it with
`TransientApiTest.conditionalTransient`; those of a switch or an option
that shows or hides a row run on a probe written here (`gatedProbe`,
`gatedAfter`), `C-t` opening its transient. The test driver's root,
`TransientMenuTest/Model.lean`, runs them.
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

/-- The name of the columns probe's transient. -/
def columnsName : String :=
  "columns-transient"

/-- The columns probe's transient: two groups, the first with a switch and a
suffix, the second with a suffix, whose lines side by side are at most 37
characters wide. -/
def columnsTransient : Transient :=
  { name := columnsName, title := "Columns"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch }]
          suffixes :=
            #[{ key := "x", description := "Record", command := TransientApiTest.recorderName }] },
        { title := "More"
          suffixes :=
            #[{ key := "y", description := "Again", command := TransientApiTest.recorderName }] }] }

/-- The columns probe: a package that defines `columnsTransient`. -/
def columnsProbe : Package :=
  { name := "transient-columns-probe"
    setup := define columnsTransient }

/-- The driver of the columns probe's transient, bound to `C-t`, its frame
resized to `width` by 480 pixels (the display model lays a character in a
pixel), once the keys `text` are pressed, every job settled. -/
def columnsAfter (width : Nat) (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, columnsProbe] [("C-t", invoke columnsName)]).map
    fun driver =>
      let resize : Event := .resize { width, height := 480, scale := 1.0 }
      hostedSettled (fedTo driver (resize :: presses text)).1

/-- The name of the shifting probe's transient. -/
def shiftingName : String :=
  "shifting-transient"

/-- The name of the shifting probe's read, the job its provider's refresh
starts. -/
def shiftingReadName : String :=
  "transient-shifting-read"

/-- Whether the shifting probe's read has landed: unscoped, kept for the
session. -/
def shiftingReadStore : Store Bool :=
  { name := shiftingReadName, version := 1, initial := false, encode := .bool
    decode := fun
      | .bool landed => some landed
      | _ => none }

/-- The shifting probe's transient, as declared: the option `- o`
(`--option=`) and the suffix `x`, which runs the contract probe's
recorder. -/
def shiftingTransient : Transient :=
  { name := shiftingName, title := "Shifting"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- o", description := "An option", argument := "--option=",
                kind := .option }]
          suffixes :=
            #[{ key := "x", description := "Record",
                command := TransientApiTest.recorderName }] }] }

/-- What the shifting probe's provider computes of `t`, its read `landed` or
not: `t`, and once the read has landed the switch `- a` (`--added`) before
its infixes. -/
def shiftingComputed (t : Transient) (landed : Bool) : Transient :=
  if landed then
    { t with
      groups :=
        t.groups.modify 0 fun group =>
          { group with
            infixes :=
              #[{ key := "- a", description := "Added", argument := "--added", kind := .switch }] ++
                group.infixes } }
  else t

/-- The shifting probe's provider: what `shiftingComputed` makes of the
declaration, its read landed or not. Its refresh starts the read. -/
def shiftingProvider : Provider :=
  { name := "shifting"
    compute := fun _ t => do
      return {
          transient :=
            shiftingComputed t ((← editorState).workspaces.getUnscoped shiftingReadStore) }
    refresh := fun _ => discard <| startJob shiftingReadName }

/-- The shifting probe: a package that defines `shiftingTransient` with its
provider and registers its read. -/
def shiftingProbe : Package :=
  { name := "transient-shifting-probe"
    setup := do
      define shiftingTransient (provider := some shiftingProvider)
      workJob shiftingReadName fun _ _ =>
          pure do
            Workspace.setUnscoped shiftingReadStore true
            recompute shiftingName }

/-- The driver of the shifting probe's transient, bound to `C-t`, beside the
contract probe (its recorder and self-insert) and the kit's minibuffer, `C-y`
accepting a prompt, once the keys `text` are pressed, no job finished. -/
def shiftingAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, shiftingProbe]
        [("C-t", invoke shiftingName), ("C-y", invoke Minibuffer.acceptName)]).map
    fun driver => (fedTo driver (presses text)).1

/-- The name of the choice probe's transient. -/
def choiceTestName : String :=
  "choice-transient"

/-- The choice probe's transient: the choice `- l` (`--colour=`), left to
the menu, of four candidates, more than `cycleLimit`, with the words `Cyan`
for `cyan`; the choice `- k` (`--short=`), left to the menu, of three; the
choice `- f` (`--forced=`) of two, forced to be read with completion; the
choice `- e` (`--empty=`) of none; the option `- b` (`--branch=`) with the
candidates `main` and `topic`; and the suffix `x`, which runs the contract
probe's recorder. -/
def choiceTestTransient : Transient :=
  { name := choiceTestName, title := "Choices"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- l", description := "A long choice", argument := "--colour=",
                kind := .choice, candidates := #["red", "green", "blue", "cyan"]
                labels := #[{ value := "cyan", text := "Cyan" }] },
              { key := "- k", description := "A short choice", argument := "--short=",
                kind := .choice, candidates := #["a", "b", "c"] },
              { key := "- f", description := "A forced choice", argument := "--forced=",
                kind := .choice, candidates := #["one", "two"], pick := .complete },
              { key := "- e", description := "An empty choice", argument := "--empty=",
                kind := .choice },
              { key := "- b", description := "A branch", argument := "--branch=", kind := .option
                candidates := #["main", "topic"] }]
          suffixes :=
            #[{ key := "x", description := "Record",
                command := TransientApiTest.recorderName }] }] }

/-- The choice probe: a package that defines `choiceTestTransient`. -/
def choiceProbe : Package :=
  { name := "transient-choice-probe"
    setup := define choiceTestTransient }

/-- The driver of the choice probe's transient, bound to `C-t`, beside the
contract probe (its recorder and self-insert) and the kit's minibuffer,
`C-y` accepting a prompt and `C-n` choosing its next candidate, once the
keys `text` are pressed, every job settled. -/
def choiceAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, choiceProbe]
        [("C-t", invoke choiceTestName), ("C-y", invoke Minibuffer.acceptName),
          ("C-n", invoke Minibuffer.nextName)]).map
    fun driver => hostedSettled (fedTo driver (presses text)).1

/-- The name of the gated probe's transient. -/
def gatedName : String :=
  "gated-transient"

/-- The gated probe's transient: the switch `- s` (`--switch`), the option
`- o` (`--option=`), the switch `- g` (`--gated`), which applies while `- s`
is on and is hidden otherwise, and the suffixes `x`, which runs the contract
probe's recorder, and `z`, which runs it too while `- o` is `v` and is
hidden otherwise. -/
def gatedTransient : Transient :=
  { name := gatedName, title := "Gated"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch },
              { key := "- o", description := "An option", argument := "--option=",
                kind := .option },
              { key := "- g", description := "Gated", argument := "--gated", kind := .switch
                condition := some { key := "- s" } }]
          suffixes :=
            #[{ key := "x", description := "Record", command := TransientApiTest.recorderName },
              { key := "z", description := "Answered", command := TransientApiTest.recorderName
                condition := some { key := "- o", test := .equals "v" } }] }] }

/-- The gated probe: a package that defines `gatedTransient`. -/
def gatedProbe : Package :=
  { name := "transient-gated-probe"
    setup := define gatedTransient }

/-- The driver of the gated probe's transient, bound to `C-t`, beside the
contract probe (its recorder and self-insert) and the kit's minibuffer,
`C-y` accepting a prompt, once the keys `text` are pressed, every job
settled. -/
def gatedAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, gatedProbe]
        [("C-t", invoke gatedName), ("C-y", invoke Minibuffer.acceptName)]).map
    fun driver => hostedSettled (fedTo driver (presses text)).1

/-- The texts of the candidates the prompt open in `driver` offers, and
their annotations. -/
def offered (driver : TestDriver) : Option (Array String × Array (Option String)) :=
  driver.loop.state.prompt.map fun asked =>
    (asked.candidates.all.map (·.text), asked.candidates.all.map (·.annotation))

/-- The anchors of the floats of `driver`, in stacking order. -/
def anchorsOf (driver : TestDriver) : Array Floating.Anchor :=
  driver.loop.state.frame.floats.map (·.anchor)

/-- The driver of the command checks once the keys `text` are pressed. -/
def menuAfter (text : String) : Option TestDriver :=
  TransientApiTest.pressedOn TransientMenu.package text

/-- The record the commands keep in `driver`. -/
def recordOf (driver : TestDriver) : Record :=
  driver.loop.state.workspaces.getUnscoped recordStore

/-- What the focused window of `driver` shows. -/
def focusedText (driver : TestDriver) : Option String :=
  (showing driver driver.loop.state.frame.focused).bind (·.text)

/-- The spans of the buffer the focused window of `driver` shows. -/
def focusedSpans (driver : TestDriver) : Option (Array Decoration) :=
  (showing driver driver.loop.state.frame.focused).map (·.buffer.spans)

/-- The probe's transient's menu with `chosen`. -/
def contractMenu (chosen : Chosen) : String :=
  render TransientApiTest.contractTransient chosen

/-- The spans of the probe's transient's menu with `chosen`, stacked. -/
def contractSpans (chosen : Chosen) : Array Decoration :=
  spans TransientApiTest.contractTransient chosen

/-- The contract's driver over the package, its frame resized to `width` by
480 pixels, once the keys `text` are pressed, no job finished: a provider's
read is still pending. -/
def providedFed (width : Nat) (text : String) : Option TestDriver :=
  (TransientApiTest.contractDriver TransientMenu.package).map fun driver =>
    let resize : Event := .resize { width, height := 480, scale := 1.0 }
    (fedTo driver (resize :: presses text)).1

/-- `driver` once the keys `text` are pressed, every job settled. -/
def pressedThen (driver : TestDriver) (text : String) : TestDriver :=
  hostedSettled (fedTo driver (presses text)).1

/-- The probe's provided transient as its provider computes it, its read
landed or not, naming its provider as `define` registers it. -/
def providedComputed (landed : Bool) : Transient :=
  { TransientApiTest.probeComputed TransientApiTest.providedTransient landed with
    provider := some TransientApiTest.providedName }

/-- The probe's labelled transient as its provider computes it for the
origin's text `text`, naming its provider as `define` registers it. -/
def labelledComputed (text : String) : Transient :=
  { TransientApiTest.labelledComputed TransientApiTest.labelledTransient text with
    provider := some TransientApiTest.labelledName }

/-- What the float of the menu open in `driver` shows. -/
def floatText (driver : TestDriver) : Option String :=
  (recordOf driver).open?.bind fun opened => (showing driver opened.float).bind (·.text)

/-- Whether the menu open in `driver` is drawn as columns. -/
def columnsOf (driver : TestDriver) : Bool :=
  ((recordOf driver).open?.map (·.columns)).getD false

/-- Whether the menu open in `driver` is drawn as `t` with `chosen`: its
float showing that menu, as tall as it, docked at the bottom, focused, the
window it was opened from view 0, and its keys captured under the
transient's name. -/
def drawnAs (driver : TestDriver) (t : Transient) (chosen : Chosen) : Bool :=
  let cols := columnsOf driver
  floatText driver == some (render t chosen cols) &&
    anchorsOf driver == #[.bottom (rowCount t chosen cols)] &&
    (recordOf driver).open?.map (fun opened => (opened.origin, opened.float, opened.chosen)) ==
      some (⟨0⟩, driver.loop.state.frame.focused, chosen) &&
    TransientApiTest.captureLabel driver == some t.name

/-- The checks of the transient's commands (the module docs). -/
def commandChecks : List Check :=
  [{  name :=
        "criterion 3: the prefix opens the menu in a transient float docked at the bottom edge, as many rows tall as the menu has lines, focused, showing the menu with nothing chosen, read-only, and its keys captured under the transient's name, the window it was pressed in its origin"
      run :=
        pure <|
          match menuAfter "C-t" with
          | some driver =>
            let state := driver.loop.state
            let float := state.frame.focused
            state.frame.floats.map
                  (fun floating => (floating.view, floating.anchor, floating.pinned)) ==
                #[(float, .bottom (rowCount TransientApiTest.contractTransient {} false), false)] &&
              rowCount TransientApiTest.contractTransient {} false == 5 &&
              focusedText driver == some (contractMenu {}) &&
              focusedSpans driver == some (contractSpans {}) &&
              ((state.target? float).map (·.buffer.readOnly)) == some true &&
              (state.captureFor? float).map (·.label) == some TransientApiTest.contractName &&
              (recordOf driver).open?.map (·.origin) == some ⟨0⟩
          | none => false },
    { name :=
        "a transient whose groups fit side by side in the frame's width opens as columns, its float as tall as their rows, and the record says so; one whose frame is narrower than its columns opens stacked, as tall as the stacked lines"
      run :=
        pure <|
          match columnsAfter 640 "C-t", columnsAfter 30 "C-t", columnsAfter 0 "C-t" with
          | some wide, some narrow, some empty =>
            focusedText wide == some (render columnsTransient {} true) &&
              anchorsOf wide == #[.bottom (rowCount columnsTransient {} true)] &&
              rowCount columnsTransient {} true == 4 &&
              (recordOf wide).open?.map (·.columns) == some true &&
              [narrow, empty].all fun driver =>
                focusedText driver == some (render columnsTransient {} false) &&
                  anchorsOf driver == #[.bottom (rowCount columnsTransient {} false)] &&
                  (recordOf driver).open?.map (·.columns) == some false
          | _, _, _ => false },
    { name :=
        "a switch toggled in a menu drawn as columns redraws it as columns, the float's rows unchanged"
      run :=
        pure <|
          let on := ({} : Chosen).toggle columnsTransient 0
          match columnsAfter 640 "C-t - s" with
          | some driver =>
            focusedText driver == some (render columnsTransient on true) &&
              focusedSpans driver == some (spans columnsTransient on true) &&
              anchorsOf driver == #[.bottom (rowCount columnsTransient on true)] &&
              (recordOf driver).open?.map (·.columns) == some true
          | none => false },
    { name :=
        "a switch's key redraws its row to on, its argument's span in the argument's face, and again to off, its span in the inactive face"
      run :=
        pure <|
          let on := ({} : Chosen).toggle TransientApiTest.contractTransient 0
          match menuAfter "C-t - s", menuAfter "C-t - s - s" with
          | some once, some twice =>
            focusedText once == some (contractMenu on) &&
              focusedText twice == some (contractMenu {}) &&
              focusedSpans once == some (contractSpans on) &&
              focusedSpans twice == some (contractSpans {}) &&
              contractSpans on != contractSpans {}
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
              anchorsOf answered == #[.bottom 5] &&
              focusedText answered == some (contractMenu set) &&
              focusedSpans answered == some (contractSpans set) &&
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
              focusedSpans reopened ==
                some (contractSpans { arguments := #["--switch", "--option=v"] }) &&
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
        "a transient with a provider opens its float on the computed rows, the initial value drawn set, as tall as the computed menu"
      run :=
        pure <|
          let initial : Chosen := { arguments := #["--option=a"] }
          match providedFed 640 "a C-u", providedFed 30 "a C-u" with
          | some wide, some narrow =>
            [wide, narrow].all fun driver =>
              let columns := columnsOf driver
              focusedText driver == some (render (providedComputed false) initial columns) &&
                focusedSpans driver == some (spans (providedComputed false) initial columns) &&
                anchorsOf driver ==
                  #[.bottom (rowCount (providedComputed false) initial columns)] &&
                (recordOf driver).open?.map (·.transient) == some (providedComputed false)
          | _, _ => false },
    { name :=
        "a read that lands while it is open redraws the menu with the new row and grows the float to the new count, from the same origin, focused, with its keys captured"
      run :=
        pure <|
          let initial : Chosen := { arguments := #["--option=a"] }
          match providedFed 30 "a C-u" with
          | some opened =>
            let landed := hostedSettled opened
            let float := landed.loop.state.frame.focused
            let ran := pressedThen landed "w"
            rowCount (providedComputed true) initial false >
                rowCount (providedComputed false) initial false &&
              anchorsOf opened == #[.bottom (rowCount (providedComputed false) initial false)] &&
              anchorsOf landed == #[.bottom (rowCount (providedComputed true) initial false)] &&
              focusedText landed == some (render (providedComputed true) initial false) &&
              (recordOf landed).open?.map (fun opened => (opened.origin, opened.float)) ==
                some (⟨0⟩, float) &&
              (landed.loop.state.captureFor? float).map (·.label) ==
                some TransientApiTest.providedName &&
              ran.loop.state.echo == "recorded [--option=a] in 0"
          | none => false },
    { name :=
        "a recompute that lands while a prompt asked from the menu is open leaves the menu as it was until the option is answered, then redraws it"
      run :=
        pure <|
          match providedFed 640 "a C-u - o" with
          | some asking =>
            let landed := hostedSettled asking
            let answered := pressedThen landed "b C-y"
            let columns := columnsOf answered
            landed.loop.state.prompt.isSome && floatText landed == floatText asking &&
              anchorsOf landed == anchorsOf asking &&
              (recordOf landed).open?.map (·.transient) == some (providedComputed false) &&
              focusedText answered ==
                some (render (providedComputed true) { arguments := #["--option=ab"] } columns) &&
              anchorsOf answered ==
                #[.bottom
                    (rowCount (providedComputed true) { arguments := #["--option=ab"] } columns)] &&
              (recordOf answered).open?.map (·.transient) == some (providedComputed true)
          | none => false },
    { name :=
        "a recompute held under a prompt asked from the menu redraws the menu as soon as the prompt is cancelled, before any key: the computed rows, the float grown, from the same origin, focused, its keys captured, and nothing left waiting"
      run :=
        pure <|
          let initial : Chosen := { arguments := #["--option=a"] }
          match providedFed 30 "a C-u - o" with
          | some asking =>
            let landed := hostedSettled asking
            let cancelled := pressedThen landed "C-g"
            let float := cancelled.loop.state.frame.focused
            landed.loop.state.prompt.isSome && (recordOf landed).open?.map (·.stale) == some true &&
              cancelled.loop.state.prompt.isNone &&
              focusedText cancelled == some (render (providedComputed true) initial false) &&
              anchorsOf cancelled == #[.bottom (rowCount (providedComputed true) initial false)] &&
              (recordOf cancelled).open?.map
                  (fun opened => (opened.origin, opened.float, opened.transient, opened.stale)) ==
                some (⟨0⟩, float, providedComputed true, false) &&
              (cancelled.loop.state.captureFor? float).map (·.label) ==
                some TransientApiTest.providedName
          | none => false },
    { name :=
        "an option answered after a recompute that put a row before it is set on that option, and the menu shows it"
      run :=
        pure <|
          let shifted :=
            { shiftingComputed shiftingTransient true with provider := some shiftingName }
          let set : Chosen := { arguments := #["--option=b"] }
          match shiftingAfter "C-t - o" with
          | some asking =>
            let answered := pressedThen (hostedSettled asking) "b C-y"
            let ran := pressedThen answered "x"
            asking.loop.state.prompt.isSome && asking.pending.any (·.name == shiftingReadName) &&
              (recordOf answered).open?.map (fun opened => (opened.transient, opened.chosen)) ==
                some (shifted, set) &&
              focusedText answered == some (render shifted set (columnsOf answered)) &&
              ran.loop.state.echo == "recorded [--option=b] in 0"
          | none => false },
    { name :=
        "a recompute whose provider computes a malformed transient is said and leaves the menu as it was: its text, its float, its keys and the record, the transient as computed before kept; one held under a prompt is said once the prompt is cancelled, and nothing is left waiting"
      run :=
        pure <|
          let said :=
            s!"{recomputeName}: {TransientApiTest.malformedName}: the key `x` is used twice"
          match providedFed 640 "C-r - s", providedFed 640 "C-r - o" with
          | some opened, some asking =>
            let landed := hostedSettled opened
            let held := hostedSettled asking
            let cancelled := pressedThen held "C-g"
            let float := landed.loop.state.frame.focused
            opened.pending.any (·.name == TransientApiTest.probeReadName) &&
              landed.loop.state.echo == said &&
              floatText landed == floatText opened &&
              anchorsOf landed == anchorsOf opened &&
              (landed.loop.state.captureFor? float).map (·.label) ==
                some TransientApiTest.malformedName &&
              recordOf landed == recordOf opened &&
              (recordOf held).open?.map (·.stale) == some true &&
              cancelled.loop.state.prompt.isNone &&
              cancelled.loop.state.echo == said &&
              floatText cancelled == floatText asking &&
              anchorsOf cancelled == anchorsOf asking &&
              (recordOf cancelled).open?.map (fun opened => (opened.transient, opened.stale)) ==
                (recordOf asking).open?.map (fun opened => (opened.transient, false))
          | _, _ => false },
    { name := "remembered values beat the provider's initial values"
      run :=
        pure <|
          match menuAfter "a C-u - o z C-y x C-u" with
          | some driver =>
            let remembered := (recordOf driver).remembered
            remembered == #[(TransientApiTest.providedName, #["--option=az"])] &&
              focusedText driver ==
                some
                  (render (providedComputed true) { arguments := #["--option=az"] }
                    (columnsOf driver))
          | none => false },
    { name :=
        "a menu's command called where no menu is open says so: transient-infix from the origin runs nothing"
      run :=
        pure <|
          match TransientApiTest.contractDriver TransientMenu.package with
          | some driver =>
            let ran := hostedRan driver { command := infixName, arguments := [.nat 0] }
            ran.loop.state.echo == "transient-infix: no transient is open"
          | none => false },
    { name :=
        "a provider's value with words shows its words in the float and is asked for with its value; answered with another value, the float reads --option=<answer>; and the labelled transient opened over an empty origin shows its placeholder"
      run :=
        pure <|
          match menuAfter "a C-l", menuAfter "a C-l - o", menuAfter "a C-l - o b C-y",
            menuAfter "C-l" with
          | some opened, some asking, some answered, some empty =>
            let initial : Chosen := { arguments := #["--option=a"] }
            let lines (driver : TestDriver) : List String :=
              ((focusedText driver).getD "").splitOn "\n"
            focusedText opened == some (render (labelledComputed "a") initial (columnsOf opened)) &&
              focusedSpans opened ==
                some (spans (labelledComputed "a") initial (columnsOf opened)) &&
              (lines opened).contains "  - o  An option  the origin's text" &&
              (asking.loop.state.prompt.bind fun asked =>
                  (showing asking asked.view).bind (·.text)) ==
                some "a" &&
              focusedText answered ==
                some
                  (render (labelledComputed "a") { arguments := #["--option=ab"] }
                    (columnsOf answered)) &&
              (lines answered).contains "  - o  An option  --option=ab" &&
              focusedText empty == some (render (labelledComputed "") {} (columnsOf empty)) &&
              focusedSpans empty == some (spans (labelledComputed "") {} (columnsOf empty)) &&
              (lines empty).contains "  - o  An option  nothing typed"
          | _, _, _, _ => false },
    { name :=
        "criterion 2: a choice read with completion offers exactly its candidates, their words beside them, and sets the one picked; an answer that is not one of them is said and changes nothing"
      run :=
        pure <|
          let cyan : Chosen := { arguments := #["--colour=cyan"] }
          match choiceAfter "C-t - l", choiceAfter "C-t - l c y C-n C-y",
            choiceAfter "C-t - l c y C-n C-y x", choiceAfter "C-t - l z z",
            choiceAfter "C-t - l z z C-y" with
          | some asking, some picked, some ran, some typed, some refused =>
            offered asking ==
                some (#["red", "green", "blue", "cyan"], #[none, none, none, some "Cyan"]) &&
              (recordOf picked).open?.map (·.chosen) == some cyan &&
              floatText picked == some (render choiceTestTransient cyan (columnsOf picked)) &&
              (((floatText picked).getD "").splitOn "\n").any (·.endsWith "  Cyan") &&
              ran.loop.state.echo == "recorded [--colour=cyan] in 0" &&
              (typed.loop.state.prompt.bind fun asked =>
                  (showing typed asked.view).bind (·.text)) ==
                some "zz" &&
              refused.loop.state.prompt.isNone &&
              refused.loop.state.echo ==
                s!"{optionName}: zz is not one of A long choice's values" &&
              (recordOf refused).open?.map (·.chosen) == some {} &&
              floatText refused == some (render choiceTestTransient {} (columnsOf refused))
          | _, _, _, _, _ => false },
    { name :=
        "criterion 4: an option with candidates completes from them and accepts text that is not one of them"
      run :=
        pure <|
          match choiceAfter "C-t - b", choiceAfter "C-t - b m a C-n C-y x",
            choiceAfter "C-t - b o t h e r C-y x" with
          | some asking, some picked, some typed =>
            (offered asking).map (·.1) == some #["main", "topic"] &&
              picked.loop.state.echo == "recorded [--branch=main] in 0" &&
              typed.loop.state.echo == "recorded [--branch=other] in 0"
          | _, _, _ => false },
    { name :=
        "a choice with no more candidates than the menu's cycle limit cycles on its key and one with more is read with completion; a choice forced to complete is read with completion whatever its size"
      run :=
        pure <|
          match choiceAfter "C-t - k", choiceAfter "C-t - l", choiceAfter "C-t - f" with
          | some cycled, some long, some forced =>
            cycleLimit == 3 && cycled.loop.state.prompt.isNone &&
              floatText cycled ==
                some
                  (render choiceTestTransient { arguments := #["--short=a"] } (columnsOf cycled)) &&
              long.loop.state.prompt.isSome &&
              (offered forced).map (·.1) == some #["one", "two"]
          | _, _, _ => false },
    { name := "a choice with no candidates says so and changes nothing"
      run :=
        pure <|
          match choiceAfter "C-t - e" with
          | some driver =>
            driver.loop.state.echo ==
                s!"{infixName}: An empty choice has no values to choose from" &&
              driver.loop.state.prompt.isNone &&
              (recordOf driver).open?.map (·.chosen) == some {} &&
              floatText driver == some (render choiceTestTransient {} (columnsOf driver))
          | none => false },
    { name := "a choice's value is remembered like an option's"
      run :=
        pure <|
          match choiceAfter "C-t - k - k x C-t" with
          | some driver =>
            floatText driver ==
              some (render choiceTestTransient { arguments := #["--short=b"] } (columnsOf driver))
          | none => false },
    { name :=
        "criterion 1: a row conditioned on another infix's value is drawn only while that infix has that value: the menu is redrawn when the value changes, the float re-placed as tall as the new menu from the same origin, focused, its keys captured; a value that makes an inactive row apply redraws it in place"
      run :=
        pure <|
          let t := TransientApiTest.conditionalTransient
          let here : Chosen := { arguments := #["--where=here"] }
          let worktree : Chosen := { arguments := #["--where=worktree"] }
          let branchDrawn (driver : TestDriver) : Bool :=
            (((floatText driver).getD "").splitOn "A branch").length > 1
          match menuAfter "C-w", menuAfter "C-w - w", menuAfter "C-w - w - w",
            menuAfter "C-w - w - w - w" with
          | some opened, some cycled, some shownAgain, some hidden =>
            let cols := columnsOf opened
            let float := shownAgain.loop.state.frame.focused
            floatText opened == some (render t {} cols) && !branchDrawn opened &&
              anchorsOf opened == #[.bottom (rowCount t {} cols)] &&
              focusedSpans opened == some (spans t {} cols) &&
              floatText cycled == some (render t here (columnsOf cycled)) &&
              !branchDrawn cycled &&
              anchorsOf cycled == anchorsOf opened &&
              cycled.loop.state.frame.focused == opened.loop.state.frame.focused &&
              focusedSpans cycled == some (spans t here (columnsOf cycled)) &&
              spans t here cols != spans t {} cols &&
              floatText shownAgain == some (render t worktree (columnsOf shownAgain)) &&
              branchDrawn shownAgain &&
              anchorsOf shownAgain == #[.bottom (rowCount t worktree (columnsOf shownAgain))] &&
              rowCount t worktree cols > rowCount t {} cols &&
              (recordOf shownAgain).open?.map (fun opened => (opened.origin, opened.float)) ==
                some (⟨0⟩, float) &&
              TransientApiTest.captureLabel shownAgain == some TransientApiTest.conditionalName &&
              floatText hidden == some (render t {} (columnsOf hidden)) &&
              !branchDrawn hidden &&
              anchorsOf hidden == #[.bottom (rowCount t {} (columnsOf hidden))]
          | _, _, _, _ => false },
    { name :=
        "criterion 2: the key of a row that does not apply says so and changes nothing: the float, its text and the record as they were"
      run :=
        pure <|
          match menuAfter "C-w", menuAfter "C-w - b", menuAfter "C-w - f", menuAfter "C-w y" with
          | some opened, some branch, some fresh, some run =>
            branch.loop.state.echo == s!"{infixName}: A branch does not apply" &&
              fresh.loop.state.echo == s!"{infixName}: Fresh does not apply" &&
              run.loop.state.echo == s!"{suffixName}: Fresh run does not apply" &&
              [branch, fresh, run].all fun driver =>
                recordOf driver == recordOf opened && floatText driver == floatText opened &&
                  driver.loop.state.frame.floats.size == 1 &&
                  driver.loop.state.prompt.isNone
          | _, _, _, _ => false },
    { name :=
        "criterion 3: a value set on a row that stops applying is not handed on but is remembered with the others, and shown again once the row applies"
      run :=
        pure <|
          let t := TransientApiTest.conditionalTransient
          match menuAfter "C-w - w - w - b m C-y - w x",
            menuAfter "C-w - w - w - b m C-y - w x C-w - w - w" with
          | some ran, some reopened =>
            ran.loop.state.echo == "recorded [] in 0" &&
              (recordOf ran).remembered == #[(TransientApiTest.conditionalName, #["--branch=m"])] &&
              floatText reopened ==
                some
                  (render t { arguments := #["--where=worktree", "--branch=m"] }
                    (columnsOf reopened))
          | _, _ => false },
    { name :=
        "a switch toggled on shows a row conditioned on it and toggled off hides it again: the float re-placed each time as tall as the new menu from the same origin, focused, its keys captured"
      run :=
        pure <|
          let t := gatedTransient
          let on : Chosen := { arguments := #["--switch"] }
          match gatedAfter "C-t", gatedAfter "C-t - s", gatedAfter "C-t - s - s" with
          | some opened, some shown, some hidden =>
            rowCount t on (columnsOf shown) > rowCount t {} (columnsOf opened) &&
              drawnAs opened t {} &&
              drawnAs shown t on &&
              drawnAs hidden t {}
          | _, _, _ => false },
    { name :=
        "an option answered with the value a row is conditioned on shows that row, and answered with another value hides it again: the float re-placed each time, after the prompt closes, as tall as the new menu from the same origin, focused, its keys captured"
      run :=
        pure <|
          let t := gatedTransient
          let answered : Chosen := { arguments := #["--option=v"] }
          let other : Chosen := { arguments := #["--option=vw"] }
          match gatedAfter "C-t - o v C-y", gatedAfter "C-t - o v C-y - o w C-y" with
          | some shown, some hidden =>
            rowCount t answered (columnsOf shown) > rowCount t other (columnsOf hidden) &&
              shown.loop.state.prompt.isNone &&
              hidden.loop.state.prompt.isNone &&
              drawnAs shown t answered &&
              drawnAs hidden t other
          | _, _ => false }]

end TransientMenuTest
