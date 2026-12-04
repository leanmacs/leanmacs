import Editor.Api
import Editor.Command.Call
import Editor.Config.Packages
import Editor.Invocation
import Editor.Package
import Editor.Store
import Editor.Test.Driver
import Editor.Test.Editing
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Minibuffer
import TransientApi

/-!
# The contract check of `transient-api`

What every implementation of the interface runs over its package
(`TransientApi.lean`, "The contract"). It registers a command under each
name the interface declares, and its transients behave as consumers rely
on, checked on the core's test kit's driver (`Editor.Test.hostedDriver`,
`lean/Editor/Test/Hosted.lean`) over the package, a probe written here and
the kit's minibuffer (`Editor.Test.Minibuffer.package`), with `C-t` bound
to the probe's transient, `C-u` to its provided transient, `C-r` to its
malformed one, `C-l` to its labelled one, `C-o` to its transient of
choices, `C-w` to its transient of conditional rows, `C-k` to its
stay-open transient, `C-n` to its nesting transient, `C-y` to the
minibuffer's accept and `C-g` to its cancel:

1. it registers a command under each declared name, `transient-recompute`
   among them;
2. once `C-t` opens the transient, the focused window's keys are captured,
   and `z`, which the transient does not define, runs nothing, the capture
   holding;
3. `C-t x` runs the probe's recorder with no arguments, in the window the
   transient was opened from, and leaves no capture, the focus back on
   that window;
4. `C-t - s x` hands the recorder `--switch`;
5. `C-t - o`, the answer `v` typed and accepted, then `x`, hands it
   `--option=v`;
6. `C-t - s <Escape>` runs no recorder, leaves no capture, and gives the
   focus back to the origin; `C-t - s <Escape> C-t x` hands the recorder
   nothing, and `C-t - s x C-t - o v C-y <Escape> C-t x` hands it what
   `C-t - s x C-t x` does: the transient opened again after a quit starts
   with the values it started with before that opening;
7. `transient-open` of a name no transient is registered under captures
   nothing and says the name;
8. after `a` is typed into the origin, `C-u` opens the probe's provided
   transient with the rows and initial values its provider computed from
   the origin's text: `x` and the computed `y` each hand the recorder
   `--option=a`;
9. `C-t y` runs nothing, the capture holding: a transient that names no
   provider opens as declared, even with a provider registered under its
   name;
10. `a C-u - s w` runs nothing while the provider's read is pending; once
    the read lands, the recomputed transient has the suffix `w`, which
    hands the recorder `--switch --option=a`, the values chosen kept;
11. `a C-u q`, the provider's read still pending, then the read landing,
    opens nothing, captures nothing, leaves the focus on the origin and the
    echo area as `q` left it; and `a C-u q C-t`, the read landing while
    `contract-transient` is open, leaves that transient as it was: `y`
    runs nothing, the capture holding, and `x` runs the recorder;
12. `a C-u - s - o`, the provider's read landing while the option's prompt
    is open, then the prompt cancelled with `C-g`: the recomputed
    transient has the suffix `w`, which hands the recorder
    `--switch --option=a`, the values chosen kept;
13. `C-r - s`, the provider's read landing and its recompute computing a
    malformed transient, says `transient-recompute: <problem>` and keeps
    the transient open as it was: its capture holds and `x` hands the
    recorder `--switch`;
14. `transient-open` of a transient naming a provider nobody registered
    says `transient-open: <name>: no provider named <provider>` and
    captures nothing;
15. after `a` is typed into the origin, `C-l` opens the probe's labelled
    transient, whose option is set to `a` with words to show: `x` hands
    the recorder `--option=a`, not the words; `- o` opens a prompt whose
    input (`showing driver prompt.view`) is `a`; and `- o b C-y x` hands
    it `--option=ab`;
16. `C-o - c x` hands the recorder `--choice=red`, `- c` pressed three
    times `--choice=blue`, four times nothing and five times
    `--choice=red`, and `C-o - c` opens no prompt, the capture holding;
17. `C-o - c - c - s x` hands it `--switch --choice=green`;
18. after `a` is typed into the origin, `C-o - p` opens a prompt offering
    exactly `a-one` and `a-two`, and `a C-o - p a - t w o C-y x` hands the
    recorder `--picked=a-two`;
19. `C-w - b` opens no prompt, the capture holding and nothing recorded,
    and `C-w - b x` hands the recorder nothing: the branch's row does not
    apply while `- w` is unset; `C-w - f - w x` hands it `--where=here`
    alone, the inactive switch pressed while it did not apply left off;
    `C-w y` runs nothing, the capture holding; once their conditions hold,
    `C-w - w - f y` hands it `--where=here --fresh` and
    `C-w - w - w - b m C-y x` `--where=worktree --branch=m`;
20. `C-w - w - w - b m C-y`, then `- w` cycling `where` to unset, hands
    `x` nothing; one more `- w` (`here`) hands it `--where=here`, and one
    more (`worktree`) `--where=worktree --branch=m`, the branch handed
    again; and `C-w - w - f - w - w x`, the switch on but its row inactive
    once `where` is unset, hands it nothing;
21. `C-k - s s` runs the recorder with `--switch` in the origin, the
    transient still open, its keys captured and no prompt open;
    `C-k - s s - s s` then hands it nothing, the capture still held;
    `C-k - s s x` hands the closing suffix `--switch`, the values kept;
    and `C-k - s s <Escape>` leaves no capture and the focus on the
    origin;
22. for each key `k` of `n` (closing) and `m` (stay-open), `C-n k` leaves
    `contract-transient` open, its capture the only one and at most one
    float; `C-n k x` hands the recorder nothing in the origin; and
    `C-n k <Escape>` leaves no capture, no float and the focus on the
    origin.

The probe (`probe`) defines the transient `contract-transient` with the
interface's own `define`, and registers the recorder, which says the
strings it was handed and the window it ran in, and the test scheme's
`self-insert` (`Editor.Test.Editing`), so an answer is typed into the
minibuffer. It also defines `contract-provided` with its provider
(`probeProvider`), which computes a group `Computed` holding the suffix `y`,
and `w` once its read (the job `transient-contract-read`, which records in
`probeReadStore` that it landed and runs `TransientApi.recompute`) has
landed, and opens with the option set to the origin's text. It registers
the same provider under `contract-transient`'s name, which names none. It
defines `contract-malformed` with a provider (`malformedProvider`) that
computes the declaration until the read has landed and then a second
suffix `x`, a malformed transient, and registers `contract-unprovided`,
which names a provider nobody registers. It defines `contract-labelled`
with a pure provider with no refresh (`labelledProvider`), which gives the
option the words `the origin's text` for the origin's text
(`labelledComputed`) and the placeholder `nothing typed`, and opens with
the option set to that text. It defines `contract-choice`,
`contractTransient` plus a group `Choices` holding the choice `- c`
(`--choice=`), forced to cycle through `red`, `green` and `blue`, and the
choice `- p` (`--picked=`), forced to be read with completion, with a pure
provider with no refresh (`choiceProvider`), which gives `- p` the
candidates `<text>-one` and `<text>-two` for the origin's text, none for an
empty text, and opens with nothing set. It defines `contract-conditional`
with no provider, `contractTransient` plus a group `Conditional` holding
the choice `- w` (`--where=`), forced to cycle through `here` and
`worktree`, the option `- b` (`--branch=`), which applies while `- w` is
`worktree` and is hidden otherwise, the switch `- f` (`--fresh`), which
applies while `- w` is set and is inactive otherwise, and the suffix `y`,
which runs the recorder while `- f` is on and is inactive otherwise. It
defines `contract-stay` with no provider, `contractTransient` plus the
suffix `s`, which runs the recorder and stays open (`Suffix.stayOpen`), and
`contract-nest` with no provider, whose suffixes `n`, closing, and `m`,
stay-open, both run `contract-transient`'s command, opening it. The
read is started with the name of the transient it recomputes.

It is a list of sentences, each with whether it holds, as the fixture
interface package `greeting-api`'s (`tests/packages/greeting-api`).
-/

namespace TransientApiTest

open Editor
open Editor.Test
open TransientApi

/-- The name of the probe's transient. -/
def contractName : String :=
  "contract-transient"

/-- The name of the probe's recorder, the transient's one suffix. -/
def recorderName : String :=
  "transient-contract-recorded"

/-- The probe's transient: the switch `- s` (`--switch`), the option `- o`
(`--option=`) and the suffix `x`, which runs the recorder. -/
def contractTransient : Transient :=
  { name := contractName, title := "Contract"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch },
              { key := "- o", description := "An option", argument := "--option=",
                kind := .option }]
          suffixes := #[{ key := "x", description := "Record", command := recorderName }] }] }

/-- The name of the probe's provided transient. -/
def providedName : String :=
  "contract-provided"

/-- The name of the probe's read, the job its provider's refresh starts. -/
def probeReadName : String :=
  "transient-contract-read"

/-- The probe's provided transient, as declared: the switch `- s`
(`--switch`), the option `- o` (`--option=`) and the suffix `x`, which runs
the recorder. -/
def providedTransient : Transient :=
  { contractTransient with
    name := providedName, title := "Provided" }

/-- Whether the probe's read has landed: unscoped, kept for the session. -/
def probeReadStore : Store Bool :=
  { name := probeReadName, version := 1, initial := false, encode := .bool
    decode := fun
      | .bool landed => some landed
      | _ => none }

/-- What the probe's provider computes of `t`, its read `landed` or not: `t`
plus a group `Computed` holding the suffix `y`, and `w` once the read has
landed, both running the recorder. -/
def probeComputed (t : Transient) (landed : Bool) : Transient :=
  let computed : Array Suffix :=
    #[{ key := "y", description := "Computed", command := recorderName }] ++
      if landed then #[{ key := "w", description := "Landed", command := recorderName }] else #[]
  { t with groups := t.groups.push { title := "Computed", suffixes := computed } }

/-- The probe's provider: what `probeComputed` makes of the declaration,
with the probe's read landed or not, opening with `--option=<text>` for the
origin's text, trimmed, when it is not empty. Its refresh starts the
read. -/
def probeProvider : Provider :=
  { name := "contract-probe-provider"
    compute := fun call t => do
      let text := (← call.target.buffer.text.read).trimAscii.toString
      let landed := (← editorState).workspaces.getUnscoped probeReadStore
      return {
          transient := probeComputed t landed
          initial := if text.isEmpty then {} else { arguments := #["--option=" ++ text] } }
    refresh := fun _ => discard <| startJob probeReadName [.str providedName] }

/-- The name of the probe's malformed transient. -/
def malformedName : String :=
  "contract-malformed"

/-- The probe's malformed transient, as declared: `contractTransient` under
`malformedName`. -/
def malformedTransient : Transient :=
  { contractTransient with
    name := malformedName, title := "Malformed" }

/-- The probe's provider that goes wrong: the declaration until the probe's
read has landed, then the declaration with a second suffix `x`, a malformed
transient. Its refresh starts the read. -/
def malformedProvider : Provider :=
  { name := "contract-malformed-provider"
    compute := fun _ t => do
      if !(← editorState).workspaces.getUnscoped probeReadStore then
        return { transient := t }
      return {
          transient :=
            { t with
              groups :=
                t.groups.push
                  { title := "Again"
                    suffixes :=
                      #[{ key := "x", description := "Again", command := recorderName }] } } }
    refresh := fun _ => discard <| startJob probeReadName [.str malformedName] }

/-- The name of the probe's transient that names a provider nobody
registers. -/
def unprovidedName : String :=
  "contract-unprovided"

/-- The name of the provider `contract-unprovided` names, which nobody
registers. -/
def absentProviderName : String :=
  "contract-absent"

/-- The name of the probe's labelled transient. -/
def labelledName : String :=
  "contract-labelled"

/-- The probe's labelled transient, as declared: `contractTransient` under
`labelledName`. -/
def labelledTransient : Transient :=
  { contractTransient with
    name := labelledName, title := "Labelled" }

/-- What the labelled provider computes of `t` for the origin's text `text`:
`t` with its option `- o` given the words `the origin's text` for the value
`text` and the placeholder `nothing typed`. -/
def labelledComputed (t : Transient) (text : String) : Transient :=
  { t with
    groups :=
      t.groups.map fun group =>
        { group with
          infixes :=
            group.infixes.map fun declared =>
              if declared.key == "- o" then
                { declared with
                  labels := #[{ value := text, text := "the origin's text" }]
                  placeholder := some "nothing typed" }
              else declared } }

/-- The probe's labelled provider, pure, with no refresh: what
`labelledComputed` makes of the declaration for the origin's text, trimmed,
opening with `--option=<text>` when that text is not empty. -/
def labelledProvider : Provider :=
  { name := "contract-labelled-provider"
    compute := fun call t => do
      let text := (← call.target.buffer.text.read).trimAscii.toString
      return {
          transient := labelledComputed t text
          initial := if text.isEmpty then {} else { arguments := #["--option=" ++ text] } } }

/-- The name of the probe's transient of choices. -/
def choiceName : String :=
  "contract-choice"

/-- The probe's transient of choices, as declared: `contractTransient` under
`choiceName`, plus a group `Choices` holding the choice `- c`
(`--choice=`), forced to cycle through `red`, `green` and `blue`, and the
choice `- p` (`--picked=`), forced to be read with completion, with no
candidates declared. -/
def choiceTransient : Transient :=
  { contractTransient with
    name := choiceName, title := "Choices"
    groups :=
      contractTransient.groups.push
        { title := "Choices"
          infixes :=
            #[{ key := "- c", description := "A choice", argument := "--choice=", kind := .choice
                candidates := #["red", "green", "blue"], pick := .cycle },
              { key := "- p", description := "A picked choice", argument := "--picked=",
                kind := .choice, pick := .complete }] } }

/-- What the choice provider computes of `t` for the origin's text `text`:
`t` with its choice `- p` offering `<text>-one` and `<text>-two`, or
nothing for an empty text. -/
def choiceComputed (t : Transient) (text : String) : Transient :=
  { t with
    groups :=
      t.groups.map fun group =>
        { group with
          infixes :=
            group.infixes.map fun declared =>
              if declared.key == "- p" then
                { declared with
                  candidates := if text.isEmpty then #[] else #[text ++ "-one", text ++ "-two"] }
              else declared } }

/-- The probe's choice provider, pure, with no refresh: what
`choiceComputed` makes of the declaration for the origin's text, trimmed,
opening with nothing set. -/
def choiceProvider : Provider :=
  { name := "contract-choice-provider"
    compute := fun call t => do
      let text := (← call.target.buffer.text.read).trimAscii.toString
      return { transient := choiceComputed t text } }

/-- The name of the probe's transient of conditional rows. -/
def conditionalName : String :=
  "contract-conditional"

/-- The probe's transient of conditional rows: `contractTransient` under
`conditionalName`, plus a group `Conditional` holding the choice `- w`
(`--where=`), cycling through `here` and `worktree`; the option `- b`
(`--branch=`), which applies while `- w` is `worktree` and is hidden
otherwise; the switch `- f` (`--fresh`), which applies while `- w` is set
and is drawn inactive otherwise; and the suffix `y`, which runs the
recorder while `- f` is on and is drawn inactive otherwise, a chain. -/
def conditionalTransient : Transient :=
  { contractTransient with
    name := conditionalName, title := "Conditional"
    groups :=
      contractTransient.groups.push
        { title := "Conditional"
          infixes :=
            #[{ key := "- w", description := "Where", argument := "--where=", kind := .choice
                candidates := #["here", "worktree"], pick := .cycle },
              { key := "- b", description := "A branch", argument := "--branch=", kind := .option
                condition := some { key := "- w", test := .equals "worktree" } },
              { key := "- f", description := "Fresh", argument := "--fresh", kind := .switch
                condition := some { key := "- w", unmet := .inactive } }]
          suffixes :=
            #[{ key := "y", description := "Fresh run", command := recorderName
                condition := some { key := "- f", unmet := .inactive } }] } }

/-- The name of the probe's transient whose suffix stays open. -/
def stayName : String :=
  "contract-stay"

/-- The probe's transient whose suffix stays open: `contractTransient`
under `stayName`, plus the suffix `s`, which runs the recorder and keeps the
transient open (`Suffix.stayOpen`). -/
def stayTransient : Transient :=
  { contractTransient with
    name := stayName, title := "Stay"
    groups :=
      contractTransient.groups.modify 0 fun group =>
        { group with
          suffixes :=
            group.suffixes.push
              { key := "s", description := "Record and stay", command := recorderName
                stayOpen := true } } }

/-- The name of the probe's transient whose suffixes open another. -/
def nestName : String :=
  "contract-nest"

/-- The probe's transient whose suffixes open `contract-transient`: the
suffix `n`, which closes, and the suffix `m`, which stays open. -/
def nestTransient : Transient :=
  { name := nestName, title := "Nest"
    groups :=
      #[{ title := "Open"
          suffixes :=
            #[{ key := "n", description := "Open another", command := contractName },
              { key := "m", description := "Open another, staying", command := contractName
                stayOpen := true }] }] }

/-- What the recorder says of `call`: the strings it was handed and the
window it ran in. -/
def recorded (call : Call) : String :=
  s!"recorded {(Chosen.ofCall call).arguments.toList} in {call.target.window.id.index}"

/-- The probe: a package that defines `contractTransient`, `providedTransient`
and `malformedTransient` with their providers, the labelled, choice,
conditional, stay-open and nesting transients, registers the provider under
`contractTransient`'s name too, registers `contract-unprovided`, and
registers its read, which recomputes the transient it is handed the name
of, its recorder and the test scheme's self-insert. -/
def probe : Package :=
  { name := "transient-contract-probe"
    setup := do
      define contractTransient
      define providedTransient (provider := some probeProvider)
      define malformedTransient (provider := some malformedProvider)
      define labelledTransient (provider := some labelledProvider)
      define choiceTransient (provider := some choiceProvider)
      define conditionalTransient
      define stayTransient
      define nestTransient
      Extension.add { probeProvider with name := contractName }
      Extension.add
          { contractTransient with
            name := unprovidedName, provider := some absentProviderName }
      workJob probeReadName fun arguments _ =>
          pure do
            Workspace.setUnscoped probeReadStore true
            match arguments with
            | .str name :: _ =>
              recompute name
            | _ =>
              pure ()
      commandWith recorderName fun call => message (recorded call)
      commandWith (TestScheme.selfInsert "").command Editing.selfInsert }

/-- The keys of the contract: `C-t` bound to the probe's transient, `C-u`
to its provided transient, `C-r` to its malformed transient, `C-l` to its
labelled transient, `C-o` to its transient of choices, `C-w` to its
transient of conditional rows, `C-k` to its stay-open transient, `C-n` to
its nesting transient, `C-y` to the minibuffer's accept and `C-g` to its
cancel. -/
def contractKeys : List (String × Invocation) :=
  [("C-t", invoke contractName), ("C-u", invoke providedName), ("C-r", invoke malformedName),
    ("C-l", invoke labelledName), ("C-o", invoke choiceName), ("C-w", invoke conditionalName),
    ("C-k", invoke stayName), ("C-n", invoke nestName), ("C-y", invoke Minibuffer.acceptName),
    ("C-g", invoke Minibuffer.cancelName)]

/-- The driver of the contract: `package`, the probe and the kit's
minibuffer, with `contractKeys` bound. -/
def contractDriver (package : Package) : Option TestDriver :=
  hostedDriver #[package, probe, Minibuffer.package] contractKeys

/-- The contract's driver once the keys `text` are pressed, every job
settled. -/
def pressedOn (package : Package) (text : String) : Option TestDriver :=
  (contractDriver package).map fun driver => hostedSettled (fedTo driver (presses text)).1

/-- Whether a key capture holds for the focused window of `driver`. -/
def captured (driver : TestDriver) : Bool :=
  (driver.loop.state.captureFor? driver.loop.state.frame.focused).isSome

/-- The label of the key capture that holds for the focused window of
`driver`, if one does. -/
def captureLabel (driver : TestDriver) : Option String :=
  (driver.loop.state.captureFor? driver.loop.state.frame.focused).map (·.label)

/-- Whether, after the keys `text`, the recorder said `said`, the focus is
on the origin, view 0, and no capture holds. -/
def recordedAfter (package : Package) (text said : String) : Bool :=
  match pressedOn package text with
  | some driver =>
    driver.loop.state.echo == said && driver.loop.state.frame.focused == ⟨0⟩ && !captured driver
  | none => false

/-- The checks of the contract over `package`: one for each name the
interface declares, then those of what its transients do (the module
docs), each with what must hold as a sentence. -/
def contractChecks (package : Package) : List (String × Bool) :=
  let registered := (Package.registered package).commands.map (·.name)
  names.toList.map
      (fun name =>
        (s!"`{package.name}` registers a command under `{name}`, a name `transient-api` declares",
          registered.contains name)) ++
    [(s!"`{package.name}`: once a transient is open the focused window's keys are captured, and a key it does not define runs nothing and keeps it open",
        match pressedOn package "C-t", pressedOn package "C-t z" with
        | some opened, some refused =>
          captured opened && captured refused && !refused.loop.state.echo.startsWith "recorded" &&
            ((showing refused ⟨0⟩).bind (·.text)) == some ""
        | _, _ => false),
      (s!"`{package.name}`: a suffix runs its command with no arguments when none is chosen, in the window the transient was opened from, and leaves no capture, the focus back on that window",
        recordedAfter package "C-t x" "recorded [] in 0"),
      (s!"`{package.name}`: a switch toggled on is handed to the suffix as its argument",
        recordedAfter package "C-t - s x" "recorded [--switch] in 0"),
      (s!"`{package.name}`: an option answered through the prompt is handed to the suffix as its argument followed by the answer",
        recordedAfter package "C-t - o v C-y x" "recorded [--option=v] in 0"),
      (s!"`{package.name}`: a quit key runs nothing, leaves no capture and gives the focus back to the window the transient was opened from, and the transient opened again starts with the values it started with before that opening",
        recordedAfter package "C-t - s <Escape> C-t x" "recorded [] in 0" &&
          match pressedOn package "C-t - s <Escape>",
            pressedOn package "C-t - s x C-t - o v C-y <Escape> C-t x",
            pressedOn package "C-t - s x C-t x" with
          | some driver, some quit, some ran =>
            !driver.loop.state.echo.startsWith "recorded" && !captured driver &&
              driver.loop.state.frame.focused == ⟨0⟩ &&
              quit.loop.state.echo.startsWith "recorded" &&
              quit.loop.state.echo == ran.loop.state.echo
          | _, _, _ => false),
      (s!"`{package.name}`: `{openName}` of a name no transient is registered under captures nothing and says the name",
        match contractDriver package with
        | some driver =>
          let ran := hostedRan driver { command := openName, arguments := [.str "nobody"] }
          !captured ran && (ran.loop.state.echo.splitOn "nobody").length > 1
        | none => false),
      (s!"`{package.name}`: a transient with a provider opens with the rows and initial values its provider computed from the origin window's state, the initial values handed to a suffix as its arguments",
        recordedAfter package "a C-u x" "recorded [--option=a] in 0" &&
          recordedAfter package "a C-u y" "recorded [--option=a] in 0"),
      (s!"`{package.name}`: a transient without a provider opens as declared, even with a provider registered under its name",
        match pressedOn package "C-t y" with
        | some driver => captured driver && !driver.loop.state.echo.startsWith "recorded"
        | none => false),
      (s!"`{package.name}`: a provider's read that lands while its transient is open recomputes its rows and keeps the values chosen, handed to a suffix as its arguments",
        match contractDriver package with
        | some driver =>
          let pending := (fedTo driver (presses "a C-u - s w")).1
          let landed := hostedSettled pending
          let ran := hostedSettled (fedTo landed (presses "w")).1
          !pending.loop.state.echo.startsWith "recorded" && captured pending &&
            pending.pending.any (·.name == probeReadName) &&
            ran.loop.state.echo == "recorded [--switch, --option=a] in 0" &&
            ran.loop.state.frame.focused == ⟨0⟩ &&
            !captured ran
        | none => false),
      (s!"`{package.name}`: a provider's read that lands after its transient closed does nothing and says nothing, and leaves a transient opened since as it was",
        match contractDriver package with
        | some driver =>
          let closed := (fedTo driver (presses "a C-u q")).1
          let landed := hostedSettled closed
          let other := (fedTo driver (presses "a C-u q C-t")).1
          let otherLanded := hostedSettled other
          let refused := hostedSettled (fedTo otherLanded (presses "y")).1
          let ran := hostedSettled (fedTo otherLanded (presses "x")).1
          let state := landed.loop.state
          closed.pending.any (·.name == probeReadName) && !captured landed &&
            state.frame.focused == ⟨0⟩ &&
            state.frame.floats.isEmpty &&
            state.echo == closed.loop.state.echo &&
            !state.echo.startsWith recomputeName &&
            other.pending.any (·.name == probeReadName) &&
            captureLabel otherLanded == some contractName &&
            captureLabel refused == some contractName &&
            !refused.loop.state.echo.startsWith "recorded" &&
            ran.loop.state.echo == "recorded [] in 0" &&
            !captured ran
        | none => false),
      (s!"`{package.name}`: a provider's read that lands while a prompt asked from its transient is open recomputes its rows once the prompt is cancelled, the values chosen kept and handed to a suffix as its arguments",
        match contractDriver package with
        | some driver =>
          let asking := (fedTo driver (presses "a C-u - s - o")).1
          let cancelled := hostedSettled (fedTo (hostedSettled asking) (presses "C-g")).1
          let ran := hostedSettled (fedTo cancelled (presses "w")).1
          asking.loop.state.prompt.isSome && asking.pending.any (·.name == probeReadName) &&
            cancelled.loop.state.prompt.isNone &&
            captured cancelled &&
            ran.loop.state.echo == "recorded [--switch, --option=a] in 0" &&
            ran.loop.state.frame.focused == ⟨0⟩ &&
            !captured ran
        | none => false),
      (s!"`{package.name}`: a provider's recompute that computes a malformed transient is said, as `{recomputeName}`, and keeps the transient open as it was, the values chosen handed to a suffix as its arguments",
        match contractDriver package with
        | some driver =>
          let pending := (fedTo driver (presses "C-r - s")).1
          let landed := hostedSettled pending
          let ran := hostedSettled (fedTo landed (presses "x")).1
          pending.pending.any (·.name == probeReadName) &&
            landed.loop.state.echo ==
              s!"{recomputeName}: {malformedName}: the key `x` is used twice" &&
            captureLabel landed == some malformedName &&
            ran.loop.state.echo == "recorded [--switch] in 0" &&
            ran.loop.state.frame.focused == ⟨0⟩ &&
            !captured ran
        | none => false),
      (s!"`{package.name}`: `{openName}` of a transient that names a provider nobody registered says so and captures nothing",
        match contractDriver package with
        | some driver =>
          let ran := hostedRan driver { command := openName, arguments := [.str unprovidedName] }
          ran.loop.state.echo ==
              s!"{openName}: {unprovidedName}: no provider named {absentProviderName}" &&
            !captured ran &&
            ran.loop.state.frame.floats.isEmpty &&
            ran.loop.state.frame.focused == ⟨0⟩
        | none => false),
      (s!"`{package.name}`: an option whose value its provider computed with words to show is handed to a suffix as `--option=<value>`, not its words, its prompt starts at the value, and a value typed over it is handed to a suffix as typed",
        recordedAfter package "a C-l x" "recorded [--option=a] in 0" &&
          (match pressedOn package "a C-l - o" with
          | some asking =>
            (asking.loop.state.prompt.bind fun asked =>
                (showing asking asked.view).bind (·.text)) ==
              some "a"
          | none => false) &&
          recordedAfter package "a C-l - o b C-y x" "recorded [--option=ab] in 0"),
      (s!"`{package.name}`: a choice's key that cycles sets its first candidate from unset and each next candidate after, and after the last unsets it, opening no prompt; the value set is handed to a suffix as its argument",
        recordedAfter package "C-o - c x" "recorded [--choice=red] in 0" &&
          recordedAfter package "C-o - c - c - c x" "recorded [--choice=blue] in 0" &&
          recordedAfter package "C-o - c - c - c - c x" "recorded [] in 0" &&
          recordedAfter package "C-o - c - c - c - c - c x" "recorded [--choice=red] in 0" &&
          (match pressedOn package "C-o - c" with
          | some cycled => cycled.loop.state.prompt.isNone && captureLabel cycled == some choiceName
          | none => false)),
      (s!"`{package.name}`: a choice set is handed to a suffix as `--choice=<value>`, exactly as an option, in the order the infixes are declared",
        recordedAfter package "C-o - c - c - s x" "recorded [--switch, --choice=green] in 0"),
      (s!"`{package.name}`: a choice whose candidates its provider computed from the origin offers exactly them when the transient opens, and one of them answered is handed to a suffix as its argument",
        (match pressedOn package "a C-o - p" with
          | some asking =>
            asking.loop.state.prompt.map (·.candidates.all.map (·.text)) == some #["a-one", "a-two"]
          | none => false) &&
          recordedAfter package "a C-o - p a - t w o C-y x" "recorded [--picked=a-two] in 0"),
      (s!"`{package.name}`: the key of a row that does not apply runs nothing and keeps the transient open: an infix's opens no prompt and sets nothing handed to a suffix, and a suffix's runs nothing; once its condition holds, the row's key works again",
        (match pressedOn package "C-w - b", pressedOn package "C-w y" with
          | some refused, some unrun =>
            refused.loop.state.prompt.isNone && captureLabel refused == some conditionalName &&
              !refused.loop.state.echo.startsWith "recorded" &&
              captureLabel unrun == some conditionalName &&
              !unrun.loop.state.echo.startsWith "recorded"
          | _, _ => false) &&
          recordedAfter package "C-w - b x" "recorded [] in 0" &&
          recordedAfter package "C-w - f - w x" "recorded [--where=here] in 0" &&
          recordedAfter package "C-w - w - f y" "recorded [--where=here, --fresh] in 0" &&
          recordedAfter package "C-w - w - w - b m C-y x"
            "recorded [--where=worktree, --branch=m] in 0"),
      (s!"`{package.name}`: a suffix run while a row that is set does not apply is handed to its command without that row's argument, and the value is handed again once the row applies",
        recordedAfter package "C-w - w - w - b m C-y - w x" "recorded [] in 0" &&
          recordedAfter package "C-w - w - w - b m C-y - w - w x" "recorded [--where=here] in 0" &&
          recordedAfter package "C-w - w - w - b m C-y - w - w - w x"
            "recorded [--where=worktree, --branch=m] in 0" &&
          recordedAfter package "C-w - w - f - w - w x" "recorded [] in 0"),
      (s!"`{package.name}`: a stay-open suffix runs its command with the arguments chosen in the window the transient was opened from and leaves the transient open, its keys captured and its values kept, handed to the next suffix",
        (match pressedOn package "C-k - s s", pressedOn package "C-k - s s - s s",
            pressedOn package "C-k - s s <Escape>" with
          | some stayed, some again, some quit =>
            stayed.loop.state.echo == "recorded [--switch] in 0" &&
              captureLabel stayed == some stayName &&
              stayed.loop.state.prompt.isNone &&
              again.loop.state.echo == "recorded [] in 0" &&
              captureLabel again == some stayName &&
              !captured quit &&
              quit.loop.state.frame.focused == ⟨0⟩
          | _, _, _ => false) &&
          recordedAfter package "C-k - s s x" "recorded [--switch] in 0"),
      (s!"`{package.name}`: a suffix whose command opens another transient, closing or stay-open, leaves only that transient open with its own capture, its suffix running in the first transient's origin, and quitting it gives the focus back to the first transient's origin",
        ["n", "m"].all fun key =>
          (match pressedOn package s!"C-n {key}", pressedOn package s!"C-n {key} <Escape>" with
            | some nested, some quit =>
              captureLabel nested == some contractName && nested.loop.state.frame.floats.size ≤ 1 &&
                !captured quit &&
                quit.loop.state.frame.focused == ⟨0⟩ &&
                quit.loop.state.frame.floats.isEmpty
            | _, _ => false) &&
            recordedAfter package s!"C-n {key} x" "recorded [] in 0")]

end TransientApiTest
