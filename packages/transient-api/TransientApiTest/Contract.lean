import Editor.Api
import Editor.Command.Call
import Editor.Config.Packages
import Editor.Invocation
import Editor.Package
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
to the probe's transient and `C-y` to the minibuffer's accept:

1. it registers a command under each declared name;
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
   focus back to the origin;
7. `transient-open` of a name no transient is registered under captures
   nothing and says the name.

The probe (`probe`) defines the transient `contract-transient` with the
interface's own `define`, and registers the recorder, which says the
strings it was handed and the window it ran in, and the test scheme's
`self-insert` (`Editor.Test.Editing`), so an answer is typed into the
minibuffer.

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

/-- What the recorder says of `call`: the strings it was handed and the
window it ran in. -/
def recorded (call : Call) : String :=
  s!"recorded {(Chosen.ofCall call).arguments.toList} in {call.target.window.id.index}"

/-- The probe: a package that defines `contractTransient` and registers its
recorder and the test scheme's self-insert. -/
def probe : Package :=
  { name := "transient-contract-probe"
    setup := do
      define contractTransient
      commandWith recorderName fun call => message (recorded call)
      commandWith (TestScheme.selfInsert "").command Editing.selfInsert }

/-- The driver of the contract: `package`, the probe and the kit's
minibuffer, with `C-t` bound to the probe's transient and `C-y` to the
minibuffer's accept. -/
def contractDriver (package : Package) : Option TestDriver :=
  hostedDriver #[package, probe, Minibuffer.package]
    [("C-t", invoke contractName), ("C-y", invoke Minibuffer.acceptName)]

/-- The contract's driver once the keys `text` are pressed, every job
settled. -/
def pressedOn (package : Package) (text : String) : Option TestDriver :=
  (contractDriver package).map fun driver => hostedSettled (fedTo driver (presses text)).1

/-- Whether a key capture holds for the focused window of `driver`. -/
def captured (driver : TestDriver) : Bool :=
  (driver.loop.state.captureFor? driver.loop.state.frame.focused).isSome

/-- Whether, after the keys `text`, the recorder said `said`, the focus is
on the origin, view 0, and no capture holds. -/
def recordedAfter (package : Package) (text said : String) : Bool :=
  match pressedOn package text with
  | some driver =>
    driver.loop.state.echo == said && driver.loop.state.frame.focused == ⟨0⟩ && !captured driver
  | none => false

/-- The checks of the contract over `package`: one for each name the
interface declares, then the six of what its transients do (the module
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
      (s!"`{package.name}`: a quit key runs nothing, leaves no capture and gives the focus back to the window the transient was opened from",
        match pressedOn package "C-t - s <Escape>" with
        | some driver =>
          !driver.loop.state.echo.startsWith "recorded" && !captured driver &&
            driver.loop.state.frame.focused == ⟨0⟩
        | none => false),
      (s!"`{package.name}`: `{openName}` of a name no transient is registered under captures nothing and says the name",
        match contractDriver package with
        | some driver =>
          let ran := hostedRan driver { command := openName, arguments := [.str "nobody"] }
          !captured ran && (ran.loop.state.echo.splitOn "nobody").length > 1
        | none => false)]

end TransientApiTest
