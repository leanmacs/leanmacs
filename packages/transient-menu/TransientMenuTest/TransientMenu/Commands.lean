import Editor.Floating
import Editor.Restore.Value
import Editor.Restore.Workspaces
import Editor.State
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Minibuffer
import Editor.Test.Workspace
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
`failingAfter`): `C-t` opens its transient, whose suffixes, closing or
stay-open, name a command no package registers, one that gives up and one
that throws. The layout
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
`gatedAfter`), `C-t` opening its transient. The remembered values' checks
per project run on a probe written here (`scopeProbe`, `scopedAfter`),
whose `C-a` and `C-b` give the origin's buffer the workspace of the project
`/p` or `/q` (the kit's `attachAt`); the restart is simulated through the
codecs alone (`restarted`): the table recorded, written as JSON and
restored, then taken in by a fresh driver's `C-r`, with no file and no
thread. The dropped choice value opens the contract probe's
`contract-choice`, bound to `C-o`, whose `- p` offers candidates computed
from the origin's text. The check that a last run the filter empties does
not fall through runs on a probe written here (`fallProbe`, `fallAfter`):
that transient of choices under its own name, `C-t` opening it, with a
provider that opens with `--switch` set, so a last run, a saved default and
initial values are all there for one name. The stay-open suffixes' and
the help key's checks run on a probe written here (`stayProbe`,
`stayAfter`), `C-t` opening its transient, whose provider titles its group
with the origin's text, adds a row once the origin has text, so the menu
grows by a line, and counts its refreshes, and whose stay-open
suffixes append `a` to the origin, focus it, and append `b` to it and ask a
prompt, which `C-y` answers and `C-g` cancels; the help key's check where
no drawn row has a long description runs on the gated probe, and the one
where none has any on the contract probe. The test driver's root,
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
command no package registers, `g`, whose command gives up, `t`, whose
command throws, and `k`, `j` and `u`, stay-open, whose commands give up,
throw and are registered by no package. -/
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
              { key := "t", description := "Throws", command := throwsName },
              { key := "k", description := "Gives up, staying", command := givesUpName
                stayOpen := true },
              { key := "j", description := "Throws, staying", command := throwsName
                stayOpen := true },
              { key := "u", description := "Unregistered, staying", command := unregisteredName
                stayOpen := true }] }] }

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

/-- The name of the stay probe's transient. -/
def stayTestName : String :=
  "stay-transient"

/-- The name of the stay probe's command that appends `a` to the buffer of
its call's target. -/
def appendName : String :=
  "transient-test-append"

/-- The name of the stay probe's command that focuses its call's target
window. -/
def focusName : String :=
  "transient-test-focus"

/-- The name of the stay probe's command that appends `b` to the buffer of
its call's target and then asks a prompt, answered by `askedName`. -/
def askName : String :=
  "transient-test-ask"

/-- The name of the command that answers the stay probe's prompt: it does
nothing. -/
def askedName : String :=
  "transient-test-asked"

/-- How many times the stay probe's provider's refresh has run: unscoped,
kept for the session. -/
def stayRefreshStore : Store Nat :=
  { name := "transient-test-stay-refreshed", version := 1, initial := 0, encode := .nat
    decode := fun
      | .nat count => some count
      | _ => none }

/-- The stay probe's transient, as declared: the switch `- s` (`--switch`),
with a long description, and the suffixes `i`, stay-open, with a long
description, which appends `a` to the origin, `f`, stay-open, which focuses
the origin, `p`, stay-open, which appends `b` to the origin and asks a
prompt, and `x`, which runs the contract probe's recorder and closes. -/
def stayTransient : Transient :=
  { name := stayTestName, title := "Stay"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch
                help := some "Hands --switch to the suffix" }]
          suffixes :=
            #[{ key := "i", description := "Append", command := appendName, stayOpen := true
                help := some "Appends a to the origin and stays" },
              { key := "f", description := "Focus", command := focusName, stayOpen := true },
              { key := "p", description := "Ask", command := askName, stayOpen := true },
              { key := "x", description := "Record",
                command := TransientApiTest.recorderName }] }] }

/-- The row the stay probe's provider adds once the origin has text: a
suffix `r` that runs the contract probe's recorder and closes. -/
def stayAddedRow : Suffix :=
  { key := "r", description := "Record, once the origin has text",
    command := TransientApiTest.recorderName }

/-- The stay probe's provider's rows for the origin's text `text`: `t` with
its group titled `Origin: <text>`, and `stayAddedRow` added to that group
once `text` is not empty, so the menu grows by a line. -/
def stayRows (t : Transient) (text : String) : Transient :=
  { t with
    groups :=
      t.groups.modify 0 fun group =>
        { group with
          title := s!"Origin: {text}"
          suffixes := if text.isEmpty then group.suffixes else group.suffixes.push stayAddedRow } }

/-- What the stay probe's provider computes for the origin's text `text`
(`stayRows`), naming its provider as `define` registers it. -/
def stayComputed (text : String) : Transient :=
  { stayRows stayTransient text with provider := some stayTestName }

/-- The stay probe's provider: titles its group with the origin's text and
adds a row once it has any (`stayRows`); its refresh counts its runs in
`stayRefreshStore`. -/
def stayProvider : Provider :=
  { name := "stay-provider"
    compute := fun call t => do
      let text ← call.target.buffer.text.read
      return { transient := stayRows t text }
    refresh := fun _ => do
      Workspace.setUnscoped stayRefreshStore
          ((← editorState).workspaces.getUnscoped stayRefreshStore + 1) }

/-- The stay probe: a package that defines `stayTransient` with
`stayProvider` and registers its append, focus, ask and answer
commands. -/
def stayProbe : Package :=
  { name := "transient-stay-probe"
    setup := do
      define stayTransient (provider := some stayProvider)
      commandWith appendName fun call => call.target.insertAtSelections "a"
      commandWith focusName fun call => discard <| call.target.window.id.focus
      commandWith askName fun call => do
          call.target.insertAtSelections "b"
          discard <| prompt "Ask: " (invoke askedName)
      commandWith askedName fun _ => pure () }

/-- The driver of the stay probe's transient, bound to `C-t`, beside the
contract probe (its recorder and self-insert) and the kit's minibuffer,
`C-y` accepting a prompt and `C-g` cancelling it, once the keys `text` are
pressed, every job settled. -/
def stayAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, stayProbe]
        [("C-t", invoke stayTestName), ("C-y", invoke Minibuffer.acceptName),
          ("C-g", invoke Minibuffer.cancelName)]).map
    fun driver => hostedSettled (fedTo driver (presses text)).1

/-- How many times the stay probe's provider's refresh has run in
`driver`. -/
def stayRefreshes (driver : TestDriver) : Nat :=
  driver.loop.state.workspaces.getUnscoped stayRefreshStore

/-- What the origin, view 0, of `driver` shows. -/
def originText (driver : TestDriver) : Option String :=
  (showing driver ⟨0⟩).bind (·.text)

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

/-- The name of the fall-through probe's transient. -/
def fallName : String :=
  "fall-transient"

/-- The fall-through probe's provider, pure, with no refresh: the choice
provider's rows for the origin's text (`TransientApiTest.choiceComputed`),
`- p` offering `<text>-one` and `<text>-two`, opening with the switch
`--switch` set. -/
def fallProvider : Provider :=
  { name := "fall-provider"
    compute := fun call t => do
      let text := (← call.target.buffer.text.read).trimAscii.toString
      return {
          transient := TransientApiTest.choiceComputed t text
          initial := { arguments := #["--switch"] } } }

/-- The fall-through probe: a package that defines the contract probe's
transient of choices (`TransientApiTest.choiceTransient`) under `fallName`
with `fallProvider`, so a remembered entry, a saved default and initial
values can all be there for one name. -/
def fallProbe : Package :=
  { name := "transient-fall-probe"
    setup :=
      define { TransientApiTest.choiceTransient with name := fallName } (provider :=
        some fallProvider) }

/-- The driver of the fall-through probe's transient, bound to `C-t`, beside
the contract probe (its recorder and self-insert) and the kit's minibuffer,
`C-y` accepting a prompt, once the keys `text` are pressed, every job
settled. -/
def fallAfter (text : String) : Option TestDriver :=
  (hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, fallProbe]
        [("C-t", invoke fallName), ("C-y", invoke Minibuffer.acceptName)]).map
    fun driver => hostedSettled (fedTo driver (presses text)).1

/-- The name of the gated probe's transient. -/
def gatedName : String :=
  "gated-transient"

/-- The gated probe's transient: the switch `- s` (`--switch`), the option
`- o` (`--option=`), the switch `- g` (`--gated`), which applies while `- s`
is on and is hidden otherwise, its one row with a long description, and the
suffixes `x`, which runs the contract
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
                condition := some { key := "- s" }, help := some "Shown once --switch is on" }]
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

/-- The workspace of the project `/p`, a main checkout on `main`: one of
the scope checks' two projects. -/
def foundP : Workspace.Found :=
  Workspace.Found.ofGit { toplevel := "/p", commonDir := "/p/.git", branch := .named "main" } none

/-- The workspace of the project `/q`, a main checkout on `main`: the other
of the scope checks' two projects. -/
def foundQ : Workspace.Found :=
  Workspace.Found.ofGit { toplevel := "/q", commonDir := "/q/.git", branch := .named "main" } none

/-- The name of the scope probe's command that gives the buffer it is called
in the workspace `foundP`. -/
def inPName : String :=
  "transient-test-in-p"

/-- The name of the scope probe's command that gives the buffer it is called
in the workspace `foundQ`. -/
def inQName : String :=
  "transient-test-in-q"

/-- The scope probe: a package whose commands give the buffer they are
called in the workspace of `/p` or of `/q` (the kit's `attachAt`, a stand-in
for the workspace feature's attach). -/
def scopeProbe : Package :=
  { name := "transient-scope-probe"
    setup := do
      commandWith inPName fun call => attachAt foundP call.target.window.buffer "/p/file"
      commandWith inQName fun call => attachAt foundQ call.target.window.buffer "/q/file" }

/-- The keys of the scope checks: `C-t` bound to the contract probe's
transient, `C-y` to the minibuffer's accept, `C-a` to the scope probe's
`/p` and `C-b` to its `/q`. -/
def scopedKeys : List (String × Invocation) :=
  [("C-t", invoke TransientApiTest.contractName), ("C-y", invoke Minibuffer.acceptName),
    ("C-a", invoke inPName), ("C-b", invoke inQName)]

/-- The driver of the scope checks: the package beside the contract probe,
the kit's minibuffer and the scope probe, with `scopedKeys` bound. -/
def scopedDriver : Option TestDriver :=
  hostedDriver #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, scopeProbe]
    scopedKeys

/-- The driver of the scope checks once the keys `text` are pressed, every
job settled. -/
def scopedAfter (text : String) : Option TestDriver :=
  scopedDriver.map fun driver => hostedSettled (fedTo driver (presses text)).1

/-- The values remembered in `driver` in the scope `scope`: the project's,
or the unscoped store's for `none`. -/
def rememberedIn (driver : TestDriver) : Option Project.Identity → Remembered
  | some identity => driver.loop.state.workspaces.getOfProject rememberedStore identity
  | none => driver.loop.state.workspaces.getUnscoped rememberedStore

/-- The name of the restore probe's command, which takes in a restored
table. -/
def restoreName : String :=
  "transient-test-restore"

/-- The codec the package registers for the store `name`, with its owner's
name, as the session index looks it up. -/
def packageCodec? (name : String) : Option (String × StoreCodec) :=
  (TransientMenu.package.registered.codecs.find? (·.name == name)).map fun codec =>
    (TransientMenu.package.name, codec)

/-- A restart of `driver`, simulated through the codecs alone: its
workspace table recorded as the session index records it
(`Restore.Workspaces.record`), written as JSON, rendered, parsed and read
back, and restored (`Restore.Workspaces.restore`); then a fresh scope
checks' driver beside a probe whose command, bound to `C-r`, takes in the
restored table as a real restore does (`Workspace.restoreTable`). The
restored table, and the fresh driver. -/
def restarted (driver : TestDriver) : Option (Workspace.Table × TestDriver) := do
  let recorded := Restore.Workspaces.record driver.loop.state.workspaces packageCodec?
  let json ← (Json.parse (Json.render recorded.toJson).toUTF8).toOption
  let document ← Restore.Document.Workspaces.ofJson? json
  let (table, _, _) := Restore.Workspaces.restore document packageCodec?
  let restoring : Package :=
    { name := "transient-restore-probe"
      setup := commandWith restoreName fun _ => Workspace.restoreTable table }
  let fresh ←
    hostedDriver
        #[TransientMenu.package, TransientApiTest.probe, Minibuffer.package, scopeProbe, restoring]
        (scopedKeys ++ [("C-r", invoke restoreName)])
  return (table, fresh)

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

/-- Whether the menu open in `driver` is drawn as `t` with `chosen`, its
help lines shown when `help` says: its float showing that menu, as tall as
it, docked at the bottom, focused, the window it was opened from view 0, the
record's help as `help`, and its keys captured under the transient's
name. -/
def drawnAs (driver : TestDriver) (t : Transient) (chosen : Chosen) (help : Bool := false) : Bool :=
  let cols := columnsOf driver
  floatText driver == some (render t chosen cols help) &&
    anchorsOf driver == #[.bottom (rowCount t chosen cols help)] &&
    (recordOf driver).open?.map
        (fun opened => (opened.origin, opened.float, opened.chosen, opened.help)) ==
      some (⟨0⟩, driver.loop.state.frame.focused, chosen, help) &&
    TransientApiTest.captureLabel driver == some t.name

/-- Whether `value` written as JSON, rendered, parsed and read back is
`value`: how the session index keeps a store's value
(`Editor/Restore/Value.lean`), as the restore's own checks ask it
(`RestoreValueTest.roundTrips`). -/
def roundTrips (value : Value) : Bool :=
  match Json.parse (Json.render value.toJson).toUTF8 with
  | .ok json => Value.ofJson? json == some value && Value.ofJson? value.toJson == some value
  | .error _ => false

/-- Remembered values of two transients, a last run and a saved default
each, a non-ASCII value among them: what the codec checks keep. -/
def populatedRemembered : Remembered :=
  { lastRun :=
      #[(TransientApiTest.contractName, #["--switch", "--option=v"]),
        (TransientApiTest.choiceName, #["--choice=é"])]
    saved := #[(TransientApiTest.contractName, #["--option=w"]), ("empty", #[])] }

/-- The checks of the transient's commands (the module docs). -/
def commandChecks : List Check :=
  [{  name :=
        "the remembered values are kept across a restart: the package's codec keeps a populated value whole, and its tree round-trips through the session index's JSON; a tree of another shape decodes to none"
      run :=
        pure <|
          let codec? :=
            (TransientMenu.package.registered.codecs.find? (·.name == rememberedStore.name))
          [rememberedStore.initial, populatedRemembered].all
                (fun remembered =>
                  let tree := rememberedStore.encode remembered
                  codec?.map (·.keep tree) == some (some tree) && roundTrips tree &&
                    rememberedStore.decode tree == some remembered) &&
              rememberedStore.decode (.str "x") == none &&
            rememberedStore.decode (.record [("lastRun", .list [])]) == none },
    { name :=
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
              (rememberedIn driver none).lastRun ==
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
                rememberedIn driver none == {} &&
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
        "a transient reopened in the same project starts with the values its last suffix ran with, and in another project with its own"
      run :=
        pure <|
          let p := some foundP.project.identity
          let q := some foundQ.project.identity
          match scopedAfter "C-a C-t - s x C-b C-t - o v C-y x C-a C-t",
            scopedAfter "C-a C-t - s x C-b C-t - o v C-y x C-b C-t" with
          | some inP, some inQ =>
            p != q && focusedText inP == some (contractMenu { arguments := #["--switch"] }) &&
              focusedText inQ == some (contractMenu { arguments := #["--option=v"] }) &&
              [inP, inQ].all fun driver =>
                (rememberedIn driver p).lastRun ==
                    #[(TransientApiTest.contractName, #["--switch"])] &&
                  (rememberedIn driver q).lastRun ==
                    #[(TransientApiTest.contractName, #["--option=v"])] &&
                  rememberedIn driver none == {}
          | _, _ => false },
    { name :=
        "values a suffix ran with in a project are set when the transient is reopened in that project after a restart, and the session record is not kept"
      run :=
        pure <|
          match (scopedAfter "C-a C-t - s - o v C-y x").bind restarted with
          | some (table, fresh) =>
            let reopened := hostedSettled (fedTo fresh (presses "C-r C-a C-t")).1
            focusedText reopened ==
                some (contractMenu { arguments := #["--switch", "--option=v"] }) &&
              !table.unscoped.any (·.1 == recordStore.name) &&
              !table.projects.any (·.2.any (·.1 == recordStore.name))
          | none => false },
    { name :=
        "a remembered choice value its provider no longer offers opens unset, the other values kept"
      run :=
        pure <|
          let computed (text : String) : Transient :=
            { TransientApiTest.choiceComputed TransientApiTest.choiceTransient text with
              provider := some TransientApiTest.choiceName }
          let both : Chosen := { arguments := #["--choice=red", "--picked=a-two"] }
          let kept : Chosen := { arguments := #["--choice=red"] }
          match menuAfter "a C-o - c - p a - t w o C-y x C-o",
            menuAfter "a C-o - c - p a - t w o C-y x b C-o" with
          | some offered, some gone =>
            (recordOf offered).open?.map (·.chosen) == some both &&
              floatText offered == some (render (computed "a") both (columnsOf offered)) &&
              (recordOf gone).open?.map (·.chosen) == some kept &&
              floatText gone == some (render (computed "ab") kept (columnsOf gone))
          | _, _ => false },
    { name :=
        "a last run the filter empties opens with nothing set: neither the saved default nor the provider's initial values"
      run :=
        pure <|
          let computed (text : String) : Transient :=
            {
              TransientApiTest.choiceComputed
                { TransientApiTest.choiceTransient with name := fallName } text with
              provider := some fallName }
          let saving := "a C-t - s - c C-x C-s <Escape>"
          let running := saving ++ " C-t - c - c - c - p a - t w o C-y x"
          match fallAfter running, fallAfter (running ++ " b C-t") with
          | some ran, some reopened =>
            rememberedIn ran none ==
                { lastRun := #[(fallName, #["--picked=a-two"])]
                  saved := #[(fallName, #["--choice=red"])] } &&
              (recordOf reopened).open?.map (·.chosen) == some {} &&
              floatText reopened == some (render (computed "ab") {} (columnsOf reopened))
          | _, _ => false },
    { name :=
        "restoredFor drops an argument of no declared infix and a choice's value its candidates do not offer, a choice with none included, and keeps a switch and an option's value of any text"
      run :=
        pure <|
          let computed := TransientApiTest.choiceComputed TransientApiTest.choiceTransient "a"
          restoredFor
                {
                  arguments :=
                    #["--gone", "--switch", "--option=anything", "--choice=pink",
                      "--picked=a-two"] }
                computed ==
              { arguments := #["--switch", "--option=anything", "--picked=a-two"] } &&
            restoredFor { arguments := #["--choice=red", "--picked=a-two"] }
                TransientApiTest.choiceTransient ==
              { arguments := #["--choice=red"] } },
    { name :=
        "the save key stores the current values as the transient's default and keeps the menu open; they open next time when nothing ran since, and a suffix run after saving wins"
      run :=
        pure <|
          match menuAfter "C-t - s", menuAfter "C-t - s C-x C-s",
            menuAfter "C-t - s - o v C-y x C-t - s C-x C-s <Escape> C-t",
            menuAfter "C-t - s C-x C-s <Escape> C-t - o v C-y x C-t" with
          | some opened, some saved, some savedOpens, some ranWins =>
            let state := saved.loop.state
            state.echo ==
                s!"{saveName}: saved the values of {TransientApiTest.contractName} as its default" &&
              state.frame.floats.size == 1 &&
              state.frame.focused == opened.loop.state.frame.focused &&
              TransientApiTest.captureLabel saved == some TransientApiTest.contractName &&
              focusedText saved == focusedText opened &&
              recordOf saved == recordOf opened &&
              rememberedIn saved none ==
                { saved := #[(TransientApiTest.contractName, #["--switch"])] } &&
              focusedText savedOpens == some (contractMenu { arguments := #["--option=v"] }) &&
              focusedText ranWins ==
                some (contractMenu { arguments := #["--switch", "--option=v"] })
          | _, _, _, _ => false },
    { name := "transient-save called where no menu is open says so and saves nothing"
      run :=
        pure <|
          match TransientApiTest.contractDriver TransientMenu.package with
          | some driver =>
            let ran := hostedRan driver { command := saveName }
            ran.loop.state.echo == s!"{saveName}: no transient is open" &&
              rememberedIn ran none == {}
          | none => false },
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
            float != ⟨0⟩ && (rememberedIn opened none).lastRun == remembered &&
              [gaveUp, threw].all fun driver =>
                let state := driver.loop.state
                state.frame.focused == float && state.frame.floats.map (·.view) == #[float] &&
                  (state.captureFor? float).map (·.label) == some failingName &&
                  focusedText driver == focusedText opened &&
                  recordOf driver == recordOf opened &&
                  rememberedIn driver none == rememberedIn opened none
          | _, _, _ => false },
    { name :=
        "a stay-open suffix naming a command no package registers says the command is no such command, and the menu stays open and focused from the same origin with its keys captured, the values chosen remembered as the name's last run"
      run :=
        pure <|
          let on : Chosen := { arguments := #["--switch"] }
          match failingAfter "C-t - s u" with
          | some driver =>
            driver.loop.state.echo == s!"{unregisteredName}: no such command" &&
              drawnAs driver failingTransient on &&
              (rememberedIn driver none).lastRun == #[(failingName, #["--switch"])]
          | none => false },
    { name :=
        "a stay-open suffix whose command gives up or throws is rolled back to the open menu as it was, nothing remembered"
      run :=
        pure <|
          let remembered := #[(failingName, #["--switch"])]
          match failingAfter "C-t - s x C-t", failingAfter "C-t - s x C-t k",
            failingAfter "C-t - s x C-t j" with
          | some opened, some gaveUp, some threw =>
            let float := opened.loop.state.frame.focused
            float != ⟨0⟩ && (rememberedIn opened none).lastRun == remembered &&
              [gaveUp, threw].all fun driver =>
                let state := driver.loop.state
                state.frame.focused == float && state.frame.floats.map (·.view) == #[float] &&
                  (state.captureFor? float).map (·.label) == some failingName &&
                  focusedText driver == focusedText opened &&
                  recordOf driver == recordOf opened &&
                  rememberedIn driver none == rememberedIn opened none
          | _, _, _ => false },
    { name :=
        "criterion 2: a stay-open suffix runs its command in the origin, and the menu, still open and focused from the same origin with its keys captured, shows the rows its provider computes from the state the command left; the values chosen are kept and remembered as the name's last run, and the provider's refresh runs again"
      run :=
        pure <|
          let on : Chosen := { arguments := #["--switch"] }
          match stayAfter "C-t", stayAfter "C-t - s i", stayAfter "C-t i i" with
          | some opened, some once, some twice =>
            stayRefreshes opened == 1 && drawnAs opened (stayComputed "") {} &&
              originText once == some "a" &&
              drawnAs once (stayComputed "a") on &&
              (rememberedIn once none).lastRun == #[(stayTestName, #["--switch"])] &&
              stayRefreshes once == 2 &&
              originText twice == some "aa" &&
              drawnAs twice (stayComputed "aa") {} &&
              (rememberedIn twice none).lastRun == #[(stayTestName, #[])] &&
              stayRefreshes twice == 3
          | _, _, _ => false },
    { name :=
        "a stay-open suffix whose command changes the rows' number re-places the float at the new height from the same origin, focused, its keys captured"
      run :=
        pure <|
          match stayAfter "C-t", stayAfter "C-t i" with
          | some opened, some once =>
            let cols := columnsOf once
            rowCount (stayComputed "a") {} cols >
                rowCount (stayComputed "") {} (columnsOf opened) &&
              anchorsOf once == #[.bottom (rowCount (stayComputed "a") {} cols)] &&
              anchorsOf once != anchorsOf opened &&
              drawnAs once (stayComputed "a") {}
          | _, _ => false },
    { name :=
        "a stay-open suffix whose command moves the focus leaves no menu: no float, no capture, the record holding none, the focus on the origin"
      run :=
        pure <|
          match stayAfter "C-t f" with
          | some driver =>
            let state := driver.loop.state
            state.frame.floats.isEmpty && !TransientApiTest.captured driver &&
              (recordOf driver).open? == none &&
              state.frame.focused == ⟨0⟩
          | none => false },
    { name :=
        "a stay-open suffix whose command leaves a prompt open marks the menu stale and does not recompute it under the prompt, and runs the provider's refresh; once the prompt is answered or cancelled the menu is recomputed from the state the command left, still open and focused from the same origin with its keys captured"
      run :=
        pure <|
          match stayAfter "C-t", stayAfter "C-t p", stayAfter "C-t p C-y",
            stayAfter "C-t p C-g" with
          | some opened, some asking, some answered, some cancelled =>
            asking.loop.state.prompt.isSome && originText asking == some "b" &&
              (recordOf asking).open?.map (fun opened => (opened.transient, opened.stale)) ==
                some (stayComputed "", true) &&
              floatText asking == floatText opened &&
              stayRefreshes asking == 2 &&
              [answered, cancelled].all fun driver =>
                driver.loop.state.prompt.isNone && originText driver == some "b" &&
                  drawnAs driver (stayComputed "b") {} &&
                  (recordOf driver).open?.map (·.stale) == some false &&
                  stayRefreshes driver == 2
          | _, _, _, _ => false },
    { name :=
        "the help key draws each row's long description and the float grows to the new line count from the same origin, focused, captured; pressed again it hides them and the float is as tall as before; help stays on through a value change and a stay-open suffix's recompute; a menu opened again starts without it"
      run :=
        pure <|
          let on : Chosen := { arguments := #["--switch"] }
          match stayAfter "C-t", stayAfter "C-t ?", stayAfter "C-t ? ?", stayAfter "C-t ? - s",
            stayAfter "C-t ? i", stayAfter "C-t ? <Escape> C-t" with
          | some opened, some shown, some hidden, some toggled, some stayed, some reopened =>
            rowCount (stayComputed "") {} (columnsOf shown) true >
                rowCount (stayComputed "") {} (columnsOf opened) &&
              (((floatText shown).getD "").splitOn "Appends a to the origin and stays").length >
                1 &&
              drawnAs opened (stayComputed "") {} &&
              drawnAs shown (stayComputed "") {} (help := true) &&
              drawnAs hidden (stayComputed "") {} &&
              anchorsOf hidden == anchorsOf opened &&
              drawnAs toggled (stayComputed "") on (help := true) &&
              drawnAs stayed (stayComputed "a") {} (help := true) &&
              drawnAs reopened (stayComputed "") {}
          | _, _, _, _, _, _ => false },
    { name :=
        "the help key when no row drawn has a long description redraws the menu in place, as tall as before, with help on, so a row its switch then shows is drawn with its long description"
      run :=
        pure <|
          let t := gatedTransient
          let on : Chosen := { arguments := #["--switch"] }
          match gatedAfter "C-t", gatedAfter "C-t ?", gatedAfter "C-t ? - s" with
          | some opened, some shown, some toggled =>
            anchorsOf shown == anchorsOf opened && floatText shown == floatText opened &&
              drawnAs shown t {} (help := true) &&
              drawnAs toggled t on (help := true) &&
              (((floatText toggled).getD "").splitOn "Shown once --switch is on").length > 1
          | _, _, _ => false },
    { name :=
        "the help key over a transient whose rows describe nothing further says so and changes nothing"
      run :=
        pure <|
          match menuAfter "C-t ?" with
          | some driver =>
            driver.loop.state.echo ==
                s!"{helpName}: {TransientApiTest.contractName} describes no row further" &&
              drawnAs driver TransientApiTest.contractTransient {}
          | none => false },
    { name := "a quit after a stay-open suffix opens next with the values that suffix ran with"
      run :=
        pure <|
          match stayAfter "C-t - s i <Escape> C-t" with
          | some driver => drawnAs driver (stayComputed "a") { arguments := #["--switch"] }
          | none => false },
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
            let remembered := (rememberedIn driver none).lastRun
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
              (rememberedIn ran none).lastRun ==
                #[(TransientApiTest.conditionalName, #["--branch=m"])] &&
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
