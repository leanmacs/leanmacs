import Editor.Appearance
import Editor.Command
import Editor.Command.Call
import Editor.Command.Dispatch
import Editor.Command.Model
import Editor.Completion.AtPoint
import Editor.Completion.Display
import Editor.Completion.Style
import Editor.Config.Diagnostic
import Editor.Config.Display
import Editor.Config.Owner
import Editor.Config.Packages
import Editor.Config.Registry
import Editor.Config.Reload
import Editor.Config.Session
import Editor.Config.Stores
import Editor.DisplayRules
import Editor.Event
import Editor.Ex.Line
import Editor.Extension
import Editor.Face
import Editor.Floating
import Editor.InputScheme
import Editor.Invocation
import Editor.Job
import Editor.Key.Notation
import Editor.Language
import Editor.Language.Grammar
import Editor.Layout
import Editor.Loop
import Editor.Menu
import Editor.Mode
import Editor.ModeLine
import Editor.Program
import Editor.Role
import Editor.Scene
import Editor.Setup
import Editor.State
import Editor.Store
import Editor.TabBar
import Editor.Test.Config
import Editor.Test.Keys
import Editor.Test.Models
import Editor.Test.PackageSet
import Editor.Text
import Editor.Text.Model
import Editor.Value
import Editor.Window
import Editor.Workspace
import EnvironmentApi
import EnvironmentApiTest.Fake
import ModelTest.Check
import ModelTest.Support.Elaborator
import ModelTest.Support.Grammars

/-!
# Model tests: `Editor/Config/Reload.lean`

The model tests of `Editor/Config/Reload.lean`: `reloadChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The state the reducer reaches from `state` through `events`, and every
effect on the way, the evaluation port's hand-over only when `handed`
(`seenOf`). -/
def reduceFrom (state : ModelState) (events : List (ModelEvent)) (handed : Bool := false) :
    ModelState × Array Seen :=
  events.foldl
    (fun (state, effects) event =>
      let (state, more) := Config.step state event
      (state, effects ++ seenOf more handed))
    (state, #[])

/-- The state the reducer reaches through `events` from nothing loaded, and
every effect on the way. -/
def reduce (events : List (ModelEvent)) : ModelState × Array Seen :=
  reduceFrom {} events

/-- A `setup` that registers `greet`, which makes the text `text`. -/
def greets (text : String) : SetupM Unit :=
  command "greet" (makes text)

/-- A `setup` that registers the command `greet` and the job `count`, each of
which makes the text `text`. -/
def counts (text : String) : SetupM Unit := do
  command "greet" (makes text)
  job "count" (fun _ => pure text) makes

/-- The job the editor would start for `name`: its owner's name, and how the
job ends when it runs against the job model; `none` if there is no such job. -/
def startable (state : ModelState) (name : String) : Option (String × Job.Outcome (Array String)) :=
  (state.work? name).map fun (owner, work) => (owner.name, worked work)

/-- A `setup` that declares `counter` and registers `bump` over it, which
adds `step`. -/
def bumps (step : Nat) : SetupM Unit := do
  counter.declare
  counter.command "bump" fun n => pure (n + step)

/-- Runs the command called `name` the way the editor does, against the
editor's models `model`: the state once what the command wrote is written
back, and the models after it. `none` if there is no such command or it was
refused. -/
def runs (state : ModelState) (name : String) (model : EditorModel := editorModel) :
    Option (ModelState × EditorModel) :=
  (state.program? name).bind fun program =>
    match program.runModel model with
    | (.ok write, model) => some (state.written write, model)
    | (.error _, _) => none

/-- The texts the command called `name` leaves when the editor runs it. -/
def runTexts (state : ModelState) (name : String) : Option (Array String) :=
  (runs state name).map (·.2.texts.contents)

/-- The value of the config's store called `name`. -/
def stored (state : ModelState) (name : String) : Option Value :=
  (state.cells.find? .config name).map (·.value)

/-- What a command that is given its call was called with, as one line: its
label, its arguments, and its keys as a key string. -/
def callText (label : String) (call : Call) : String :=
  " ".intercalate (label :: call.arguments.map argumentText ++ [Key.notations call.keys])

/-- A registration of the command `name` that is given its call, and makes a
text of `label` and what it was called with (`callText`). -/
def callRegistration (name label : String) : Config.Registration :=
  { name, action := .call fun call => makes (callText label call) }

/-- Runs the command called `name` the way an invocation does
(`Config.State.command?`), against the editor's models, with a call for the
focused window of a new editor state, `arguments` and the keys `typed`: what
the command asks to write, and the texts after it, the scratch buffer's
first. `none` if there is no such command or it was refused. -/
def calls (state : ModelState) (name : String) (arguments : List Argument := [])
    (typed : List Key := []) : Option (Option Config.Write × Array String) :=
  (state.command? name).bind fun run =>
    let program : EditorM (Option Config.Write) := do
      let editor ← EditorState.initial ⟨640, 480⟩
      let some target := editor.focusedTarget? | throw .noSuchText
      run { target, arguments, keys := typed }
    match program.runModel editorModel with
    | (.ok write, model) => some (write, model.texts.contents)
    | (.error _, _) => none

/-- A config state in which compiled code has registered `registrations`,
before any config. -/
def compiledWith (registrations : Array Config.Registration) : ModelState :=
  { registry := ({} : Config.Registry).replace .compiled registrations }

/-- The theme `second` of the reducer's checks: one definition of its own. -/
def secondTheme : Theme :=
  oneFace 7

/-- A config state in which compiled code has registered two themes, before
any config: `default`, the built-in one, and `second` (`secondTheme`). -/
def themed : ModelState :=
  {
    registry :=
      ({} : Config.Registry).replaceThemes .compiled
        #[{ name := Theme.defaultName, theme := Theme.builtin },
          { name := "second", theme := secondTheme }] }

/-- The report of the reload that finishes with `outcome` from `state`. -/
def reportFrom (state : ModelState) (outcome : ModelOutcome) : Config.Report :=
  (state.install outcome).2

/-- A value of an extension point of the reload's checks: a name. -/
structure ReloadValue where
  /-- The name. -/
  name : String
  deriving TypeName

/-- The checks of the reload reducer (`Editor/Config/Reload.lean`), with
outcomes built by hand. -/
def reloadChecks : List Check :=
  let kept (owner name : String) (version : Nat) (value : Value) : KeptCell :=
    { owner, name, version, value }
  -- A store at version 2 whose migration doubles a version-1 count.
  let doubled : Store Nat :=
    { counter with
      version := 2
      migrate := fun version tree =>
        match version, tree with
        | 1, .nat n => some (.nat (2 * n))
        | _, _ => none }
  [{  name :=
        "the cells a restore kept for config are parked, then met at config's first install that declares them with a codec: kept at their version, migrated from another, reset with a warning; and dropped with a warning when undeclared or declared with no codec"
      run :=
        pure <|
          let parked :=
            ({} : ModelState).restoreCells
              #[kept "config" "counter" 2 (.nat 7), kept "config" "migrated" 1 (.nat 4),
                kept "config" "refused" 2 (.str "x"), kept "config" "undeclared" 1 (.nat 1),
                kept "config" "uncoded" 2 (.nat 1)]
          let setup : SetupM Unit := do
            for name in ["counter", "migrated", "refused"] do
              ({ doubled with name } : Store Nat).declare
              ({ doubled with name } : Store Nat).keptAcrossRestart
            ({ doubled with name := "uncoded" } : Store Nat).declare
          let (installed, effects) :=
            reduceFrom parked [.requested, .finished (accepted ["a"] setup)]
          let warned :=
            effects.filterMap fun
              | .report _ _ sources _ _ => some sources
              | _ => none
          parked.parked.size == 5 && installed.parked.isEmpty &&
            stored installed "counter" == some (.nat 7) &&
            stored installed "migrated" == some (.nat 8) &&
            stored installed "refused" == some (.nat 0) &&
            stored installed "uncoded" == some (.nat 0) &&
            warned == #[#["store refused", "store undeclared", "store uncoded"]] },
    { name :=
        "the cells' revision moves with each writer: a command's write, an install, a package's registration and the cells a restore hands"
      run :=
        pure <|
          let (installed, _) := reduce [.requested, .finished (accepted ["a"] (bumps 1))]
          let bumped := ((runs installed "bump").map (·.1)).getD installed
          let restored := bumped.restoreCells #[kept "config" "x" 1 (.nat 1)]
          let (packaged, _) :=
            Config.State.ofPackages (β := ModelBase) (σ := ModelHandle)
              #[{ name := "pkg", setup := counter.declare }]
          ({} : ModelState).cellsRevision == 0 && installed.cellsRevision == 1 &&
            bumped.cellsRevision == 2 &&
            restored.cellsRevision == 3 &&
            packaged.cellsRevision == 1 },
    { name :=
        "a package's declared store through the host's half: the restore's cell set as the package's, config's parked, an unknown owner's dropped; the cells kept list the package's through its keep, beside the parked one"
      run :=
        pure <|
          let package : Package :=
            { name := "counter-pkg"
              setup := do
                doubled.declare
                doubled.keptAcrossRestart (keep := fun n => n + 100) }
          let (state, _) := Config.State.ofPackages (β := ModelBase) (σ := ModelHandle) #[package]
          let restored :=
            state.restoreCells
              #[kept "counter-pkg" "counter" 2 (.nat 5), kept "config" "mine" 1 (.nat 1),
                kept "gone" "lost" 1 (.nat 1)]
          (restored.cells.find? { name := "counter-pkg" } "counter").map (·.value) ==
              some (.nat 5) &&
            restored.parked == #[kept "config" "mine" 1 (.nat 1)] &&
            restored.cellsRevision == state.cellsRevision + 1 &&
            restored.keptCells ==
              #[kept "counter-pkg" "counter" 2 (.nat 105), kept "config" "mine" 1 (.nat 1)] },
    { name :=
        "an install replaces config's at-point sources and uses; its report names each at-point source a use names that nobody registered, which the echo area says after the displays' sentences; a later install that makes none clears them"
      run :=
        let shown : ModelState :=
          { themed with
            registry :=
              themed.registry.replaceAtPoints .compiled #[Completion.AtPoint.silent "words"] }
        let uses : SetupM Unit := do
          defineAtPoint (Completion.AtPoint.silent "mine")
          useAtPoint "mine"
          useAtPointIn "lean" "nope"
          useDisplay "gone"
        let (state, _) := reduceFrom shown [.requested, .finished (accepted ["a"] uses)]
        let report := reportFrom shown (accepted ["a"] uses)
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        pure
          (state.registry.atPointUses.map (fun use => (use.mode, use.source)) ==
              #[(none, "mine"), (some "lean", "nope")] &&
            (state.registry.atPoint? "mine").isSome &&
            report.unknownAtPoints == #["nope"] &&
            report.echo ==
              some
                "reload: no completion display is registered under `gone`; no at-point completion source is registered under `nope`" &&
            dropped.registry.atPointUses.isEmpty &&
            (dropped.registry.atPoint? "mine").isNone &&
            (dropped.registry.atPoint? "words").isSome &&
            (reportFrom state (accepted ["a"] (pure ()))).unknownAtPoints == #[]) },
    { name :=
        "an install sets the title bar config chooses, a later install that chooses none goes back to none, the themed one, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (titleBar .standard))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.titleBar == none && state.titleBar == some .standard &&
            dropped.titleBar == none &&
            kept.titleBar == some .standard) },
    { name :=
        "the window opens with the title bar the start-up config chose once its reload has finished, themed when it chose none, and themed when the wait ran out before the reload finished, whatever was installed by then"
      run :=
        pure
          (Window.titleBarAtOpen true (some .standard) == .standard &&
            Window.titleBarAtOpen true (some .themed) == .themed &&
            Window.titleBarAtOpen true none == .themed &&
            Window.titleBarAtOpen false (some .standard) == .themed &&
            Window.titleBarAtOpen false none == .themed) },
    { name :=
        "an install sets the frame padding config sets, a later install that sets none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (framePadding 12))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.framePadding == none && state.framePadding == some 12 &&
            dropped.framePadding == none &&
            kept.framePadding == some 12) },
    { name :=
        "an install sets the key hint delay config sets, a later install that sets none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (keyHintDelay .never))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.keyHintDelay == none && state.keyHintDelay == some .never &&
            dropped.keyHintDelay == none &&
            kept.keyHintDelay == some .never) },
    { name :=
        "an install sets the wheel's rows per notch config sets, a later install that sets none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) := reduceFrom themed [.requested, .finished (accepted ["a"] (wheelRows 1))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.wheelRows == none && state.wheelRows == some 1 && dropped.wheelRows == none &&
            kept.wheelRows == some 1) },
    { name :=
        "an install sets when the tab bar is shown as config chooses, a later install that chooses none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) := reduceFrom themed [.requested, .finished (accepted ["a"] (tabBar .never))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.tabBar == none && state.tabBar == some .never && dropped.tabBar == none &&
            kept.tabBar == some .never) },
    { name :=
        "an install sets where completion at point lists as config chooses, a later install that chooses none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (atPointPlacement .minibuffer))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.atPointPlacement == none && state.atPointPlacement == some .minibuffer &&
            dropped.atPointPlacement == none &&
            kept.atPointPlacement == some .minibuffer) },
    { name :=
        "an install sets whether completion at point shows documentation as config chooses, a later install that chooses none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (atPointDocumentation false))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.atPointDocumentation == none && state.atPointDocumentation == some false &&
            dropped.atPointDocumentation == none &&
            kept.atPointDocumentation == some false) },
    { name :=
        "an install sets the layout config chooses, a later install that chooses none goes back to none, the editor's own, and a rejected one changes nothing"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (layout .monocle))]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (themed.layout == none && state.layout == some .monocle && dropped.layout == none &&
            kept.layout == some .monocle) },
    { name :=
        "criterion 4, in the model: an install whose display rules name a float, a left edge the default layout lacks, a new tab and a right edge it lacks too is installed and keeps the float's and the new tab's, its report says each rule left out, by its place in the setup, and the echo area says them; under a layout with a left edge the float's, the left edge's and the new tab's rules are kept; a later install with no rule clears them, and a rejected one changes nothing"
      run :=
        let rules : Array DisplayRule :=
          #[{ opener := some "a", target := .float }, { name := some "b", target := .edge .left },
            { target := .newTab }, { target := .edge .right }]
        let ruled : SetupM Unit := rules.forM displayRule
        let edged : SetupM Unit := do
          layout (.edge .left 25 Layout.default)
          ruled
        let report := reportFrom themed (accepted ["a"] ruled)
        let (state, _) := reduceFrom themed [.requested, .finished (accepted ["a"] ruled)]
        let (left, _) := reduceFrom themed [.requested, .finished (accepted ["a"] edged)]
        let (dropped, _) := reduceFrom left [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom left [.requested, .finished (rejected "a")]
        let both : SetupM Unit := do
          useTheme "gone"
          displayRule { target := .edge .right }
        pure
          (report.installed &&
            state.registry.displayRules ==
              #[{ opener := some "a", target := .float }, { target := .newTab }] &&
            report.unusableRules ==
              #[Config.Report.leftOut 2 (Layout.noEdge .left),
                Config.Report.leftOut 4 (Layout.noEdge .right)] &&
            report.echo ==
              some
                "reload: display rule 2 is left out: the layout has no left edge; display rule 4 is left out: the layout has no right edge" &&
            left.registry.displayRules ==
              #[{ opener := some "a", target := .float },
                { name := some "b", target := .edge .left }, { target := .newTab }] &&
            (reportFrom themed (accepted ["a"] edged)).unusableRules ==
              #[Config.Report.leftOut 4 (Layout.noEdge .right)] &&
            left.registry.registered.displayRules == left.registry.displayRules &&
            dropped.registry.displayRules == #[] &&
            kept.registry.displayRules == left.registry.displayRules &&
            (reportFrom themed (accepted ["a"] both)).echo ==
              some
                "reload: no theme is registered as `gone`; display rule 1 is left out: the layout has no right edge" &&
            (reportFrom themed (accepted ["a"] (displayRule { target := .stack }))).echo == none) },
    { name :=
        "an install sets the mode line config lists, and its report names each segment nobody registered, which the echo area says after the unknown theme's sentence; a later install that lists none goes back to the default, and a rejected one changes nothing"
      run :=
        let listed : SetupM Unit := modeLine ["state", "nope"] ["position"]
        let both : SetupM Unit := do
          useTheme "gone"
          modeLine ["state", "nope", "nope"] ["lost"]
        let segmented : ModelState :=
          { themed with registry := themed.registry.replaceSegments .compiled ModeLine.shipped }
        let (state, _) := reduceFrom segmented [.requested, .finished (accepted ["a"] listed)]
        let report := reportFrom segmented (accepted ["a"] listed)
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        pure
          (state.modeLine == some { left := #["state", "nope"], right := #["position"] } &&
            report.unknownSegments == #["nope"] &&
            report.echo == some "reload: no segment is registered as `nope`" &&
            (reportFrom segmented (accepted ["a"] both)).echo ==
              some
                "reload: no theme is registered as `gone`; no segment is registered as `nope`; no segment is registered as `lost`" &&
            (reportFrom segmented (accepted ["a"] (modeLine ["state"] []))).echo == none &&
            dropped.modeLine == none &&
            kept.modeLine == state.modeLine &&
            (reportFrom segmented (accepted ["a"] (pure ()))).unknownSegments == #[]) },
    { name :=
        "an install sets config's style choices and replaces its styles; its report names each chosen style nobody registered, which the echo area says after the segments' sentences; a later install that chooses none clears them, and a rejected one changes nothing"
      run :=
        let styled : ModelState :=
          { themed with
            registry :=
              themed.registry.replaceStyles .compiled
                #[.keeping "fuzzy" fun _ _ => true, .keeping "orderless" fun _ _ => true] }
        let choosing : SetupM Unit := do
          useStyleFor "pick" "orderless"
          useStyle "nope"
        let both : SetupM Unit := do
          modeLine ["lost"] []
          useStyle "nope"
        let own : SetupM Unit := do
          defineStyle (.keeping "mine" fun _ _ => true)
          useStyle "mine"
        let (state, _) := reduceFrom styled [.requested, .finished (accepted ["a"] choosing)]
        let report := reportFrom styled (accepted ["a"] choosing)
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        let (owned, _) := reduceFrom styled [.requested, .finished (accepted ["a"] own)]
        pure
          (state.registry.styleChoices == #[(some "pick", "orderless"), (none, "nope")] &&
            report.unknownStyles == #["nope"] &&
            report.echo == some "reload: no completion style is registered under `nope`" &&
            (reportFrom styled (accepted ["a"] both)).echo ==
              some
                "reload: no segment is registered as `lost`; no completion style is registered under `nope`" &&
            dropped.registry.styleChoices == #[] &&
            (reportFrom state (accepted ["a"] (pure ()))).unknownStyles == #[] &&
            kept.registry.styleChoices == state.registry.styleChoices &&
            (owned.registry.matching.styleFor none).name == "mine" &&
            (owned.registry.style? "mine").isSome) },
    { name :=
        "an install sets config's display choices and replaces its displays; its report names each chosen display nobody registered, which the echo area says after the styles' sentences; a later install that chooses none clears them, and a rejected one changes nothing"
      run :=
        let shown : ModelState :=
          { themed with
            registry :=
              themed.registry.replaceDisplays .compiled #[Completion.Display.plain "minibuffer"] }
        let choosing : SetupM Unit := do
          useDisplayFor "pick" "minibuffer"
          useDisplay "nope"
        let both : SetupM Unit := do
          useStyle "gone"
          useDisplay "nope"
        let own : SetupM Unit := do
          defineDisplay (Completion.Display.plain "plain")
          useDisplay "plain"
        let (state, _) := reduceFrom shown [.requested, .finished (accepted ["a"] choosing)]
        let report := reportFrom shown (accepted ["a"] choosing)
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        let (owned, _) := reduceFrom shown [.requested, .finished (accepted ["a"] own)]
        pure
          (state.registry.displayChoices == #[(some "pick", "minibuffer"), (none, "nope")] &&
            report.unknownDisplays == #["nope"] &&
            report.echo == some "reload: no completion display is registered under `nope`" &&
            (reportFrom shown (accepted ["a"] both)).echo ==
              some
                "reload: no completion style is registered under `gone`; no completion display is registered under `nope`" &&
            dropped.registry.displayChoices == #[] &&
            (reportFrom state (accepted ["a"] (pure ()))).unknownDisplays == #[] &&
            kept.registry.displayChoices == state.registry.displayChoices &&
            (owned.registry.displaying.displayFor none).name == "plain" &&
            (owned.registry.display? "plain").isSome) },
    { name :=
        "an install sets config's choice of the display of a session at point over the package's default, and a later install that chooses none drops back to the package's default; a rejected one changes nothing"
      run :=
        let shown : ModelState :=
          { themed with
            registry :=
              {
                themed.registry.replaceDisplays .compiled
                  #[Completion.Display.plain "minibuffer", Completion.Display.plain "corfu"] with
                atPointDisplayDefaults := #["corfu"] } }
        let choosing : SetupM Unit := useDisplayAtPoint "minibuffer"
        let (state, _) := reduceFrom shown [.requested, .finished (accepted ["a"] choosing)]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a")]
        let atPointName (state : ModelState) : String :=
          (state.registry.displaying.atPointFor none).name
        pure
          (atPointName shown == "corfu" && state.registry.atPointDisplay == some "minibuffer" &&
            atPointName state == "minibuffer" &&
            dropped.registry.atPointDisplay == none &&
            atPointName dropped == "corfu" &&
            kept.registry.atPointDisplay == some "minibuffer" &&
            (reportFrom shown (accepted ["a"] (useDisplayAtPoint "nope"))).unknownDisplays ==
              #["nope"]) },
    { name :=
        "a config's segments are replaced at every install: one it defines can be listed, and is gone once a reload no longer defines it"
      run :=
        let own : SetupM Unit := do
          defineSegment "greeting" fun _ => #[{ text := "hi", face := ⟨"mode-line.secondary"⟩ }]
          modeLine ["greeting"] []
        let (state, _) := reduceFrom themed [.requested, .finished (accepted ["a"] own)]
        let (dropped, _) :=
          reduceFrom state [.requested, .finished (accepted ["a"] (modeLine ["greeting"] []))]
        pure
          ((state.registry.segment? "greeting").isSome &&
            (reportFrom themed (accepted ["a"] own)).unknownSegments.isEmpty &&
            (dropped.registry.segment? "greeting").isNone &&
            (reportFrom state (accepted ["a"] (modeLine ["greeting"] []))).unknownSegments ==
              #["greeting"]) },
    { name :=
        "criterion 1: a config that names a registered theme starts in it, with config's faces over it; so does one that names a theme it defines itself, and the report says nothing in the echo area"
      run :=
        let named : SetupM Unit := do
          useTheme "second"
          face "keyword" (coloured 1)
        let own : SetupM Unit := do
          defineTheme "mine" (oneFace 9)
          useTheme "mine"
        let (state, effects) := reduceFrom themed [.requested, .finished (accepted ["a"] named)]
        let (mine, _) := reduceFrom themed [.requested, .finished (accepted ["a"] own)]
        pure
          (state.themeName == "second" &&
            state.theme == secondTheme ++ #[defined "keyword" (coloured 1)] &&
            effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 0] &&
            (reportFrom themed (accepted ["a"] named)).echo == none &&
            mine.themeName == "mine" &&
            mine.theme == oneFace 9) },
    { name :=
        "a theme config defines replaces the built-in theme wholesale: one of `default` alone, in force, defines no `cursor.normal`; one built as `Theme.builtin ++ #[…]` keeps it"
      run :=
        let definesCursor (theme : Theme) : Bool := theme.any (·.name == ⟨"cursor.normal"⟩)
        let bare : SetupM Unit := do
          defineTheme "bare" (oneFace 9)
          useTheme "bare"
        let over : SetupM Unit := do
          defineTheme "over" (Theme.builtin ++ oneFace 9)
          useTheme "over"
        let (bareState, _) := reduceFrom themed [.requested, .finished (accepted ["a"] bare)]
        let (overState, _) := reduceFrom themed [.requested, .finished (accepted ["a"] over)]
        pure
          (definesCursor Theme.builtin && bareState.themeName == "bare" &&
            !definesCursor bareState.theme &&
            overState.themeName == "over" &&
            definesCursor overState.theme) },
    { name :=
        "criterion 2: a config that names no theme starts in default, the built-in theme, with config's faces over it; a state before any config is in default"
      run :=
        let (state, _) :=
          reduceFrom themed [.requested, .finished (accepted ["a"] (face "keyword" (coloured 1)))]
        pure
          (({} : ModelState).themeName == Theme.defaultName &&
            themed.themeName == Theme.defaultName &&
            state.themeName == Theme.defaultName &&
            state.theme == Theme.builtin ++ #[defined "keyword" (coloured 1)]) },
    { name :=
        "criterion 2: choosing a registered theme switches to it with the effect that says so, and a reload whose config names no theme keeps the theme in force"
      run :=
        let (chosen, effects) := Config.step themed (.choose "second")
        let (reloaded, _) :=
          reduceFrom chosen [.requested, .finished (accepted ["a"] (face "keyword" (coloured 1)))]
        pure
          (chosen.themeName == "second" && effects.map seen == #[.themed] &&
            reloaded.themeName == "second" &&
            reloaded.theme == secondTheme ++ #[defined "keyword" (coloured 1)]) },
    { name :=
        "criterion 4: after a switch, config's own faces still apply over the new theme, in their order"
      run :=
        let setup : SetupM Unit := do
          face "keyword" (coloured 1)
          face "default" (coloured 2)
        let (loaded, _) := reduceFrom themed [.requested, .finished (accepted ["a"] setup)]
        let (switched, _) := Config.step loaded (.choose "second")
        pure
          (loaded.theme ==
              Theme.builtin ++ #[defined "keyword" (coloured 1), defined "default" (coloured 2)] &&
            switched.theme ==
              secondTheme ++ #[defined "keyword" (coloured 1), defined "default" (coloured 2)]) },
    { name :=
        "criteria 5 and 6: a config that names a theme nobody registered is installed, leaves the theme in force as it was, and its report names the unknown theme in the echo area"
      run :=
        let (chosen, _) := Config.step themed (.choose "second")
        let unknown : SetupM Unit := do
          useTheme "nope"
          face "keyword" (coloured 1)
        let (state, effects) := reduceFrom chosen [.requested, .finished (accepted ["a"] unknown)]
        let report := reportFrom chosen (accepted ["a"] unknown)
        pure
          (state.themeName == "second" &&
            state.theme == secondTheme ++ #[defined "keyword" (coloured 1)] &&
            effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 0] &&
            report.unknownTheme == some "nope" &&
            report.echo == some s!"reload: {Theme.unknown "nope"}" &&
            report.echo == some "reload: no theme is registered as `nope`" &&
            (reportFrom chosen (accepted ["a"] (useTheme "second"))).unknownTheme == none) },
    { name :=
        "a rejected reload leaves the theme in force; choosing a theme nobody registered leaves the state and has no effect; a theme of config's in force that the next reload drops falls back to default"
      run :=
        let (chosen, _) := Config.step themed (.choose "second")
        let (kept, _) := reduceFrom chosen [.requested, .finished (rejected "a")]
        let (unknown, nothing) := Config.step chosen (.choose "nope")
        let own : SetupM Unit := do
          defineTheme "mine" (oneFace 9)
          useTheme "mine"
        let (mine, _) := reduceFrom themed [.requested, .finished (accepted ["a"] own)]
        let (dropped, _) := reduceFrom mine [.requested, .finished (accepted ["a"] (pure ()))]
        pure
          (kept.themeName == "second" && unknown.themeName == "second" &&
            unknown.theme == chosen.theme &&
            nothing.isEmpty &&
            mine.themeName == "mine" &&
            dropped.themeName == Theme.defaultName &&
            dropped.theme == Theme.builtin) },
    { name :=
        "the display is handed the theme in force, with its name, after a reload that installs and after a choice that switched the theme, and not after a rejected reload or a choice of a theme nobody registered"
      run := do
        let handed ← IO.mkRef (#[] : Array (String × Theme))
        let setTheme (name : String) (theme : Theme) : BaseIO Unit :=
          handed.modify (·.push (name, theme))
        let steps : List (ModelEvent) :=
          [.requested, .finished (accepted ["a"] (face "keyword" (coloured 1))), .choose "second",
            .requested, .finished (rejected "a"), .choose "nope"]
        let mut state := themed
        for event in steps do
          let (next, effects) := Config.step state event
          Config.retheme setTheme next effects
          state := next
        return (← handed.get) ==
            #[(Theme.defaultName, Theme.builtin ++ #[defined "keyword" (coloured 1)]),
              ("second", secondTheme ++ #[defined "keyword" (coloured 1)])] },
    { name :=
        "a state whose registry holds no theme of the name in force is drawn in the built-in theme"
      run :=
        pure
          (({ themeName := "second" } : ModelState).theme == Theme.builtin &&
            ({} : ModelState).theme == Theme.builtin) },
    { name := "a request with no job running starts one, carrying the base and the loaded files"
      run :=
        let first := reduce [.requested]
        let later := reduce [.requested, .finished (accepted ["a", "b"] (greets "1")), .requested]
        pure
          (first.2 == #[.start none #[]] &&
            later.2 ==
              #[.start none #[], .cancelJobs "config", .report 1 true #[] 2 1,
                .start (some #[]) #["a", "b"]]) },
    { name :=
        "requests while a job runs start nothing, and the finish then starts exactly one more job"
      run :=
        let (running, effects) := reduce [.requested, .requested, .requested, .requested]
        let (after, more) := reduceFrom running [.finished (accepted ["a"] (greets "1"))]
        let (_, last) := reduceFrom after [.finished (accepted ["a"] (greets "1"))]
        pure
          (effects == #[.start none #[]] &&
            more == #[.cancelJobs "config", .report 1 true #[] 1 1, .start (some #[]) #["a"]] &&
            last == #[.cancelJobs "config", .report 2 true #[] 1 1]) },
    { name :=
        "an accepted outcome installs its files and exactly its commands, and the report says installed"
      run :=
        let (state, effects) := reduce [.requested, .finished (accepted ["a", "b"] (greets "1"))]
        pure
          (state.files.map (·.file.module) == #["a", "b"] && state.registry.names == #["greet"] &&
            state.registry.entries.all (·.owner == .config) &&
            effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 2 1]) },
    { name :=
        "a rejected outcome leaves the registry, the files and the cells as they were, and the report carries its diagnostics"
      run :=
        let setup : SetupM Unit := do
          greets "1"
          bumps 1
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] setup)]
        let bumped := ((runs loaded "bump").map (·.1)).getD loaded
        let (state, effects) :=
          reduceFrom bumped
            [.requested, .finished (rejected "a"), .requested, .finished (rejected "setup")]
        pure
          (state.files.map (·.file.module) == #["a"] &&
            state.registry.names == #["greet", "bump"] &&
            runTexts state "greet" == some #["1"] &&
            stored state "counter" == some (.nat 1) &&
            effects ==
              #[.start (some #[]) #["a"], .report 2 false #["a"] 1 2, .start (some #[]) #["a"],
                .report 3 false #["setup"] 1 2]) },
    { name := "a rejected first load keeps the base it imported for the next job"
      run :=
        pure
          ((reduce [.requested, .finished (rejected "a"), .requested]).2 ==
            #[.start none #[], .report 1 false #["a"] 0 0, .start (some #[]) #[]]) },
    { name :=
        "the theme is the built-in one then the installed config's definitions, in the order its setup made them, and the built-in one alone before any config"
      run :=
        let setup : SetupM Unit := do
          face "keyword" (coloured 1)
          greets "1"
          face "default" (coloured 2)
        let (state, effects) := reduce [.requested, .finished (accepted ["a"] setup)]
        pure
          ((reduce []).1.theme == Theme.builtin &&
            state.theme ==
              Theme.builtin ++ #[defined "keyword" (coloured 1), defined "default" (coloured 2)] &&
            -- The report's line is what it was: faces are no commands.
            effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 1]) },
    { name :=
        "an install replaces config's faces as a set: a face the new config does not set is the theme's again, one it sets again is there once, and a config that sets none leaves the built-in theme"
      run :=
        let first : SetupM Unit := do
          face "keyword" (coloured 1)
          face "comment" (coloured 2)
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] first)]
        let (again, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (face "keyword" (coloured 3)))]
        let (bare, _) := reduceFrom again [.requested, .finished (accepted ["a"] (greets "1"))]
        pure
          (again.theme == Theme.builtin ++ #[defined "keyword" (coloured 3)] &&
            bare.theme == Theme.builtin) },
    { name := "a rejected reload keeps config's faces, and the theme with them"
      run :=
        let (loaded, _) :=
          reduce [.requested, .finished (accepted ["a"] (face "keyword" (coloured 1)))]
        let (state, _) :=
          reduceFrom loaded
            [.requested, .finished (rejected "a"), .requested, .finished (rejected "setup")]
        pure
          (state.theme == Theme.builtin ++ #[defined "keyword" (coloured 1)] &&
            state.theme == loaded.theme) },
    { name :=
        "criterion 7, in the model: a reload whose config chooses a base no source answers to is rejected, with an error that lists the bases there are, which the echo area says, and the config, its registry and its base name stay; a known name, or none, installs"
      run :=
        let bases : Package :=
          { name := "bases", setup := Extension.add (EnvironmentApiTest.fakeBase "x") }
        let (state, _) : ModelState × Array String := Config.State.ofPackages #[bases]
        let (loaded, _) :=
          reduceFrom state [.requested, .finished (accepted ["a"] (environmentBase "x"))]
        let unknown := reportFrom loaded (accepted ["a", "b"] (environmentBase "nope"))
        let (kept, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a", "b"] (environmentBase "nope"))]
        let said := EnvironmentApi.unknownBase "nope" #["inherited", "x"]
        pure
          (!unknown.installed &&
            unknown.diagnostics == #[{ source := "setup", severity := .error, message := said }] &&
            unknown.echo == some s!"reload: setup:0:0: error: {said}" &&
            unknown.files == 1 &&
            kept.files.size == 1 &&
            kept.registry.environmentBase == some "x" &&
            kept.registry.generation == loaded.registry.generation &&
            (reportFrom state (accepted ["a"] (environmentBase "x"))).installed &&
            (reportFrom state (accepted ["a"] (environmentBase "inherited"))).installed &&
            (reportFrom state (accepted ["a"] (pure ()))).installed &&
            (reportFrom state (accepted ["a"] (pure ()))).echo == none) },
    { name :=
        "a package's default base that no source answers to rejects a reload whose config chooses none, as config's own would; one that chooses a known base installs"
      run :=
        let defaulted : Package := { name := "defaulted", setup := environmentBase "gone" }
        let (state, _) : ModelState × Array String := Config.State.ofPackages #[defaulted]
        let bare := reportFrom state (accepted ["a"] (pure ()))
        pure
          (!bare.installed &&
            bare.diagnostics.map (·.message) ==
              #[EnvironmentApi.unknownBase "gone" #["inherited"]] &&
            (reportFrom state (accepted ["a"] (environmentBase "inherited"))).installed) },
    { name :=
        "an installed reload puts config's base name in the registry, a rejected one keeps it, and one that names none leaves the packages' default; config's choice overrides a package's default"
      run :=
        let bases : Package :=
          { name := "bases"
            setup := do
              Extension.add (EnvironmentApiTest.fakeBase "b")
              Extension.add (EnvironmentApiTest.fakeBase "pkg")
              environmentBase "pkg" }
        let (start, _) : ModelState × Array String := Config.State.ofPackages #[bases]
        let (loaded, _) :=
          reduceFrom start [.requested, .finished (accepted ["a"] (environmentBase "b"))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        pure
          ((reduce []).1.registry.environmentBase == none &&
            loaded.registry.environmentBase == some "b" &&
            loaded.registry.baseName == "b" &&
            kept.registry.environmentBase == some "b" &&
            bare.registry.environmentBase == none &&
            bare.registry.baseName == "pkg") },
    { name :=
        "an installed reload puts config's workspace roots in the registry, which tells the loop of them with the config generation; every install bumps the generation, a rejected reload changes neither, and with nothing installed the generation is 0"
      run :=
        let roots : Array Workspace.ConfigRoot := #[{ root := "/r/tools", project := some "tools" }]
        let (loaded, _) :=
          reduce [.requested, .finished (accepted ["a"] (workspace "/r/tools" (some "tools")))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Array Workspace.ConfigRoot × Nat :=
          let registered := state.registry.registered
          (registered.workspaceRoots, registered.generation)
        pure
          (told (reduce []).1 == (#[], 0) && told loaded == (roots, 1) && told kept == (roots, 1) &&
            told bare == (#[], 2)) },
    { name :=
        "an installed reload puts config's workspace listers in the registry, which tells the loop of them in its workspace settings; a rejected reload keeps them, and a config that declares none clears them"
      run :=
        let listers : Array Workspace.DeclaredLister :=
          #[{ scope := .root "/r", program := "fd", arguments := #["-0"], nul := true },
            { scope := .project (.remote "github.com/o/r"), program := "rg" }]
        let declares : SetupM Unit := do
          workspaceLister "/r" "fd" #["-0"] (nul := true)
          projectLister (.remote "github.com/o/r") "rg"
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] declares)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Array Workspace.DeclaredLister :=
          state.registry.registered.workspaceSettings.listers
        pure
          (told (reduce []).1 == #[] && told loaded == listers && told kept == listers &&
            told bare == #[]) },
    { name :=
        "an installed reload puts config's shell time limit in the registry, which tells the loop of it; a rejected reload leaves it, and a config that sets none goes back to none"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (shellTimeLimit 5000))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Option Nat := state.registry.registered.shellTimeLimit
        pure
          (told (reduce []).1 == none && told loaded == some 5000 && told kept == some 5000 &&
            told bare == none) },
    { name :=
        "an installed reload puts config's search highlight setting in the registry, which tells the loop of it; a rejected reload leaves it, and a config that says nothing turns it off"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] searchHighlight)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Bool := state.registry.registered.searchHighlight
        pure (!told (reduce []).1 && told loaded && told kept && !told bare) },
    { name :=
        "an installed reload puts config's ignorecase and smartcase settings in the registry, which tells the loop of them; a rejected reload leaves them, and a config that says nothing turns them off"
      run :=
        let both : SetupM Unit := do
          ignoreCase
          smartCase
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] both)]
        let (ignoring, _) := reduce [.requested, .finished (accepted ["a"] ignoreCase)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : SearchCase := state.registry.registered.searchCase
        pure
          (told (reduce []).1 == {} && told loaded == { ignoreCase := true, smartCase := true } &&
            told ignoring == { ignoreCase := true } &&
            told kept == { ignoreCase := true, smartCase := true } &&
            told bare == {}) },
    { name :=
        "setting the kill ring's cap in config changes how many entries the ring keeps: a command dispatched under a reload that sets 2 keeps the newest two of three pushes, newest first; a rejected reload keeps the cap, and under a config that sets none it keeps all three"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (killRingMax 2))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let pushes : EditorM Unit := do
          pushKill { text := "a" }
          pushKill { text := "b" }
          pushKill { text := "c" }
        let kills (state : ModelState) : Option (Array KillRing.Entry) :=
          let program : EditorM (Guarded Unit × EditorState) := do
            pushes.dispatched state.registry.registered (← EditorState.initial ⟨640, 480⟩)
          match (program.runModel editorModel).1 with
          | .ok (.finished (), after) => some after.kills.entries
          | _ => none
        pure
          (kills loaded == some #[{ text := "c" }, { text := "b" }] &&
            kills kept == some #[{ text := "c" }, { text := "b" }] &&
            kills bare == some #[{ text := "c" }, { text := "b" }, { text := "a" }]) },
    { name :=
        "an installed reload puts config's languages in the registry over the compiled ones, so the loop is told config's rust in place of the shipped one; a rejected reload keeps them, and a config that defines none brings the shipped one back"
      run :=
        let mine :=
          { Language.rust with
            syntaxTree := { grammar := "rust", highlights := some "(identifier) @variable" } }
        let start : ModelState :=
          { registry := ({} : Config.Registry).replaceLanguages .compiled Language.shipped }
        let (loaded, _) :=
          reduceFrom start [.requested, .finished (accepted ["a"] (defineLanguage mine))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let rustOf (state : ModelState) : Option Language :=
          state.registry.registered.languages.find? (·.name == "rust")
        pure
          (rustOf start == some Language.rust && rustOf loaded == some mine &&
            loaded.registry.registered.languages.map (·.name) ==
              ["rust", "json", "markdown", "toml", "lean"] &&
            rustOf kept == some mine &&
            rustOf bare == some Language.rust) },
    { name :=
        "an installed reload puts config's grammar declarations in the registry beside its languages: the loop is told the ini language with the declared grammar ini as its Mode.SyntaxTree.grammar, and the ini declaration; a rejected reload keeps them, and a config that declares none clears them"
      run :=
        let ini : Language :=
          { name := "ini", patterns := [.extension "ini"], syntaxTree := { grammar := "ini" } }
        let setup : SetupM Unit := do
          defineGrammar "ini" "/opt/grammars/libtree-sitter-ini.so"
          defineLanguage ini
        let start : ModelState :=
          { registry := ({} : Config.Registry).replaceLanguages .compiled Language.shipped }
        let (loaded, _) := reduceFrom start [.requested, .finished (accepted ["a"] setup)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let declared := [Language.Grammar.declare "ini" "/opt/grammars/libtree-sitter-ini.so"]
        let grammarOf (state : ModelState) : Option String :=
          (state.registry.registered.languages.find? (·.name == "ini")).map (·.syntaxTree.grammar)
        let told (state : ModelState) : List Language.Grammar := state.registry.registered.grammars
        pure
          (told start == [] && grammarOf loaded == some "ini" && told loaded == declared &&
            grammarOf kept == some "ini" &&
            told kept == declared &&
            grammarOf bare == none &&
            told bare == []) },
    { name :=
        "an installed reload whose config declares grammars starts their registration for the new generation, after cancelling config's jobs and before its report; an installed reload that declares none, and a rejected one, start none"
      run :=
        let setup : SetupM Unit := do
          defineGrammar "ini" "/opt/grammars/libtree-sitter-ini.so"
          defineGrammar "conf" "/opt/grammars/libconf.so"
        let (loaded, declaring) := reduce [.requested, .finished (accepted ["a"] setup)]
        let (_, rejecting) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (_, plain) := reduce [.requested, .finished (accepted ["a"] (greets "1"))]
        pure
          (loaded.registry.generation == 1 &&
            declaring ==
              #[.start none #[], .cancelJobs "config", .registerGrammars 1 #["ini", "conf"],
                .report 1 true #[] 1 0] &&
            !rejecting.any (· matches .registerGrammars ..) &&
            !plain.any (· matches .registerGrammars ..)) },
    { name :=
        "a host that starts with no config to load registers the packages' grammars alone, once, for the packages' generation; with no package grammar it asks nothing"
      run :=
        let packaged := withPackages {} #[iniPackage] iniStagedAt
        let (started, starting) := reduceFrom packaged [.withoutConfig]
        let (_, again) := reduceFrom started [.withoutConfig]
        let (_, bare) := reduce [.withoutConfig]
        pure
          (starting == #[.registerGrammars packaged.registry.generation #["ini"]] &&
            again.isEmpty &&
            bare.isEmpty) },
    { name :=
        "a first reload that is rejected registers the packages' grammars alone, after its report; a rejected one after it asks nothing more, and an install after that registers its own table for its generation"
      run :=
        let packaged := withPackages {} #[iniPackage] iniStagedAt
        let (rejectedOnce, first) := reduceFrom packaged [.requested, .finished (rejected "a")]
        let (rejectedTwice, second) :=
          reduceFrom rejectedOnce [.requested, .finished (rejected "a")]
        let (_, installing) :=
          reduceFrom rejectedTwice [.requested, .finished (accepted ["a"] (greets "1"))]
        pure
          (first ==
              #[.start none #[], .report 1 false #["a"] 0 0,
                .registerGrammars packaged.registry.generation #["ini"]] &&
            !second.any (· matches .registerGrammars ..) &&
            installing.filter (· matches .registerGrammars ..) ==
              #[.registerGrammars (packaged.registry.generation + 1) #["ini"]]) },
    { name :=
        "a first reload that installs registers the grammar table once, its own, and a start with no config after it asks nothing"
      run :=
        let packaged := withPackages {} #[iniPackage] iniStagedAt
        let (loaded, installing) :=
          reduceFrom packaged [.requested, .finished (accepted ["a"] (greets "1"))]
        let (_, after) := reduceFrom loaded [.withoutConfig]
        pure
          (installing.filter (· matches .registerGrammars ..) ==
              #[.registerGrammars (packaged.registry.generation + 1) #["ini"]] &&
            after.isEmpty) },
    { name :=
        "an installed reload puts config's syntax refresh delay in the registry, which tells the loop of it; a rejected reload leaves it, and a config that sets none goes back to none"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (syntaxRefreshDelay 250))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Option Nat := state.registry.registered.syntaxRefreshDelay
        pure
          (told (reduce []).1 == none && told loaded == some 250 && told kept == some 250 &&
            told bare == none) },
    { name :=
        "an installed reload puts config's default indentation in the registry, which tells the loop of it; a rejected reload leaves it, and a config that sets none goes back to none"
      run :=
        let setup : SetupM Unit := do
          defaultIndentUnit .tab
          defaultTabWidth 8
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] setup)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let told (state : ModelState) : Language.Indentation.Override :=
          state.registry.registered.indentation
        let set : Language.Indentation.Override := { unit := some .tab, tabWidth := some 8 }
        pure
          (told (reduce []).1 == {} && told loaded == set && told kept == set && told bare == {}) },
    { name :=
        "an installed reload puts config's values at an extension point in the registry after a package's, and the registry tells the loop of them and of config's apart; a rejected reload leaves them, and a config that registers none leaves the package's alone"
      run :=
        let key := TypeName.typeName ReloadValue
        let start : ModelState :=
          {
            registry :=
              ({} : Config.Registry).replaceExtensions { name := "shipping" }
                #[(key, .mk ({ name := "a" } : ReloadValue))] }
        let setup : SetupM Unit := do
          Extension.add ({ name := "b" } : ReloadValue)
          Extension.add ({ name := "c" } : ReloadValue)
        let (loaded, _) := reduceFrom start [.requested, .finished (accepted ["a"] setup)]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let (bare, _) := reduceFrom kept [.requested, .finished (accepted ["a"] (greets "1"))]
        let names (values : Array Dynamic) : Array String :=
          values.filterMap fun value => (value.get? ReloadValue).map (·.name)
        let told (state : ModelState) : Array String × Array String :=
          (names (state.registry.registered.extensions key),
            names (state.registry.registered.configExtensions key))
        pure
          (told start == (#["a"], #[]) && told loaded == (#["a", "b", "c"], #["b", "c"]) &&
            told kept == told loaded &&
            told bare == (#["a"], #[])) },
    { name :=
        "an outcome with no base leaves the base as it was: with none known the next job imports again, and a known one is not forgotten"
      run :=
        let baseless : ModelOutcome :=
          { base := none, diagnostics := #[told "base" .error], built := none }
        pure
          ((reduce [.requested, .finished baseless, .requested]).2 ==
              #[.start none #[], .report 1 false #["base"] 0 0, .start none #[]] &&
            (reduce
                  [.requested, .finished (rejected "a"), .requested, .finished baseless,
                    .requested]).2 ==
              #[.start none #[], .report 1 false #["a"] 0 0, .start (some #[]) #[],
                .report 2 false #["base"] 0 0, .start (some #[]) #[]]) },
    { name := "reload replaces a command"
      run :=
        let first : SetupM Unit := do
          greets "v1"
          command "old" (makes "old")
        let (state, _) :=
          reduce
            [.requested, .finished (accepted ["a"] first), .requested,
              .finished (accepted ["a"] (greets "v2"))]
        pure
          (runTexts state "greet" == some #["v2"] && state.registry.names == #["greet"] &&
            (state.program? "old").isNone) },
    { name := "a reload does not double-register"
      run :=
        let (state, _) :=
          reduce
            [.requested, .finished (accepted ["a"] (greets "v1")), .requested,
              .finished (accepted ["a"] (greets "v1")), .requested,
              .finished (accepted ["a"] (greets "v1"))]
        pure (state.registry.entries.size == 1 && runTexts state "greet" == some #["v1"]) },
    { name :=
        "a config that registers a command name twice is not installed, so the commands a report counts are the names that can be run"
      run := do
        let setup : SetupM Unit := do
          greets "v1"
          bumps 1
        let twice : SetupM Unit := do
          greets "v2"
          greets "v3"
        let (loaded, first) := reduce [.requested, .finished (accepted ["a"] setup)]
        let outcome ←
          Config.build TestScheme.scheme (Config.Elaborator.Model.elaborator { setup := twice })
              (configOf [("init", ["define setup"])]) Config.PackageFiles.none none loaded.base
              loaded.files
        let (state, effects) := reduceFrom loaded [.requested, .finished outcome]
        return first == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 2] &&
            effects == #[.start (some #[]) #["a"], .report 2 false #["setup"] 1 2] &&
            state.registry.names == #["greet", "bump"] &&
            state.registry.entries.size == 2 &&
            runTexts state "greet" == some #["v1"] },
    { name := "a store value survives a reload"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (bumps 1))]
        let once := ((runs loaded "bump").map (·.1)).getD loaded
        let twice := ((runs once "bump").map (·.1)).getD once
        let (reloaded, _) := reduceFrom twice [.requested, .finished (accepted ["a"] (bumps 10))]
        let again := ((runs reloaded "bump").map (·.1)).getD reloaded
        pure
          (stored loaded "counter" == some (.nat 0) && stored twice "counter" == some (.nat 2) &&
            stored reloaded "counter" == some (.nat 2) &&
            stored again "counter" == some (.nat 12)) },
    { name :=
        "an installed reload's report carries the config's warnings, then a diagnostic for each store value that was lost"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (bumps 1))]
        let bumped := ((runs loaded "bump").map (·.1)).getD loaded
        -- An accepted outcome whose one file elaborated with a warning.
        let warned (setup : SetupM Unit) : ModelOutcome :=
          { accepted ["a"] setup with diagnostics := #[told "a" .warning] }
        -- The counter at a version its store does not migrate to: the value
        -- is reset. And a config that no longer declares it: the cell goes.
        let unmigrated : SetupM Unit := ({ counter with version := 2 } : Store Nat).declare
        let (reset, resetEffects) := reduceFrom bumped [.requested, .finished (warned unmigrated)]
        let (removed, removedEffects) :=
          reduceFrom bumped [.requested, .finished (warned (greets "v1"))]
        pure
          (stored bumped "counter" == some (.nat 1) &&
            resetEffects ==
              #[.start (some #[]) #["a"], .cancelJobs "config",
                .report 2 true #["a", "store counter"] 1 0] &&
            ((reset.cells.find? .config "counter").map fun cell => (cell.version, cell.value)) ==
              some (2, .nat 0) &&
            removedEffects ==
              #[.start (some #[]) #["a"], .cancelJobs "config",
                .report 2 true #["a", "store counter"] 1 1] &&
            stored removed "counter" == none) },
    { name :=
        "a command over a store that is refused writes nothing, and a name nobody registered runs nothing"
      run :=
        let setup : SetupM Unit := do
          counter.declare
          counter.command "broken" fun n => do
              (⟨7⟩ : TextId).insert 0 "x"
              return n + 1
        let (state, _) := reduce [.requested, .finished (accepted ["a"] setup)]
        pure
          ((state.program? "broken").isSome && (runs state "broken").isNone &&
            (state.program? "missing").isNone) },
    { name :=
        "a job is not counted as a command: the report of a config that registers one command and one job says one command"
      run :=
        let (state, effects) := reduce [.requested, .finished (accepted ["a"] (counts "v1"))]
        pure
          (effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 1] &&
            state.commands == 1 &&
            state.registry.names == #["greet"]) },
    { name :=
        "an accepted outcome cancels the config's jobs before it is reported, and before the follow-up job starts; a rejected outcome cancels nothing"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (counts "v1"))]
        -- A reload asked for while one runs: the follow-up starts last.
        let (_, acceptedEffects) :=
          reduceFrom loaded [.requested, .requested, .finished (accepted ["a"] (counts "v2"))]
        -- The same source again: every accepted reload cancels.
        let (_, unchanged) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (counts "v1"))]
        let (_, rejectedEffects) :=
          reduceFrom loaded [.requested, .requested, .finished (rejected "a")]
        pure
          (acceptedEffects ==
              #[.start (some #[]) #["a"], .cancelJobs "config", .report 2 true #[] 1 1,
                .start (some #[]) #["a"]] &&
            unchanged ==
              #[.start (some #[]) #["a"], .cancelJobs "config", .report 2 true #[] 1 1] &&
            rejectedEffects ==
              #[.start (some #[]) #["a"], .report 2 false #["a"] 1 1, .start (some #[]) #["a"]]) },
    { name :=
        "a reload replaces the config's jobs: the registry finds the new config's job and not the old one's, and a rejected reload keeps the old one's"
      run :=
        let first : SetupM Unit := do
          counts "v1"
          job "old" (fun _ => pure "old") makes
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] first)]
        let (reloaded, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (counts "v2"))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        pure
          (startable loaded "count" == some ("config", .finished #["v1"]) &&
            startable loaded "old" == some ("config", .finished #["old"]) &&
            startable reloaded "count" == some ("config", .finished #["v2"]) &&
            startable reloaded "old" == none &&
            reloaded.registry.jobs.size == 1 &&
            startable kept "count" == some ("config", .finished #["v1"]) &&
            startable kept "old" == some ("config", .finished #["old"]) &&
            startable loaded "missing" == none) },
    { name :=
        "config registers a command under a compiled command's name: an invocation of the name runs config's, the report counts config's commands alone, and after a reload without the registration the invocation runs the compiled one"
      run :=
        let compiled := compiledWith #[registration "stamp" "compiled"]
        let (overridden, effects) :=
          reduceFrom compiled
            [.requested, .finished (accepted ["a"] (command "stamp" (makes "config")))]
        let (dropped, later) :=
          reduceFrom overridden [.requested, .finished (accepted ["a"] (greets "hello"))]
        pure
          ((calls compiled "stamp").map (·.2) == some #["", "compiled"] &&
            (calls overridden "stamp").map (·.2) == some #["", "config"] &&
            effects == #[.start none #[], .cancelJobs "config", .report 1 true #[] 1 1] &&
            (calls dropped "stamp").map (·.2) == some #["", "compiled"] &&
            later == #[.start (some #[]) #["a"], .cancelJobs "config", .report 2 true #[] 1 1] &&
            (calls dropped "missing").isNone) },
    { name :=
        "a command that is given its call is handed the call an invocation runs it with: its arguments and its keys"
      run :=
        let state := compiledWith #[callRegistration "stamp" "stamp"]
        pure
          ((calls state "stamp" [.nat 3, .str "w"] (keys "C-x i")).map (·.2) ==
              some #["", "stamp 3 w C-x i"] &&
            ((calls state "stamp").bind (·.1)).isNone) },
    { name :=
        "a command config registers as one given its call is handed the call an invocation runs it with: it acts on the call's target and reads its arguments and its keys; an install replaces it with config's other commands, and a config that no longer registers it drops it"
      run :=
        let greets (label : String) : SetupM Unit :=
          commandWith "greet" fun call => Loop.insert call.target (callText label call)
        let called (state : ModelState) : Option (Array String) :=
          (calls state "greet" [.nat 3, .str "w"] (keys "C-x i")).map (·.2)
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (greets "one"))]
        let (reloaded, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (greets "two"))]
        let (dropped, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (command "other" (makes "o")))]
        pure
          (called loaded == some #["one 3 w C-x i"] && called reloaded == some #["two 3 w C-x i"] &&
            (called dropped).isNone &&
            loaded.registry.names == #["greet"]) },
    { name :=
        "a command over a store, run as an invocation runs it, hands back what to write: the owner, the store and the new tree, which the state then holds"
      run :=
        let (loaded, _) := reduce [.requested, .finished (accepted ["a"] (bumps 4))]
        pure <|
          match calls loaded "bump" with
          | some (some write, _) =>
            write.owner == .config && write.store == "counter" && write.value == .nat 4 &&
              stored (loaded.written (some write)) "counter" == some (.nat 4)
          | _ => false },
    { name :=
        "the driver's run of a command that is given its call runs it with the target it is handed and nothing else, and runs nothing when it is handed none"
      run :=
        let state := compiledWith #[callRegistration "stamp" "stamp", registration "plain" "p"]
        let program : EditorM (Option Bool) := do
          let editor ← EditorState.initial ⟨640, 480⟩
          let some target := editor.focusedTarget? | throw .noSuchText
          let some run := state.program? "stamp" (some target) | return none
          return some (← run).isNone
        pure
          ((state.program? "stamp").isNone &&
            (match program.runModel editorModel with
            | (.ok (some true), model) => model.texts.contents == #["", "stamp "]
            | _ => false) &&
            runTexts state "plain" == some #["p"]) },
    { name :=
        "an accepted outcome replaces the config's key bindings and leaves compiled ones: a key the new config binds to another command is bound to that one alone, and one it no longer binds is unbound; a rejected outcome keeps them"
      run :=
        let compiled : ModelState :=
          { registry := ({} : Config.Registry).replaceBindings .compiled #[binding "C-c k" "kept"] }
        let first : SetupM Unit := do
          bindKey "C-c t" "one"
          bindKey "C-c o" "old"
        let (loaded, _) := reduceFrom compiled [.requested, .finished (accepted ["a"] first)]
        let (reloaded, effects) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (bindKey "C-c t" "two"))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        pure
          (boundTo loaded.registry "C-c t" == some (invoke "one") &&
            boundTo loaded.registry "C-c o" == some (invoke "old") &&
            boundTo reloaded.registry "C-c t" == some (invoke "two") &&
            boundTo reloaded.registry "C-c o" == none &&
            boundTo reloaded.registry "C-c k" == some (invoke "kept") &&
            reloaded.registry.bindings.size == 2 &&
            effects == #[.start (some #[]) #["a"], .cancelJobs "config", .report 2 true #[] 1 0] &&
            boundTo kept.registry "C-c t" == some (invoke "one") &&
            boundTo kept.registry "C-c o" == some (invoke "old")) },
    { name :=
        "an accepted outcome that sets the leader expands config's <leader> bindings to it, and a later one that sets none expands them to the scheme's leader again"
      run :=
        let leading : SetupM Unit := do
          leaderKey "C-x"
          bindKey "<leader> f" "find"
        let (loaded, _) := reduceFrom {} [.requested, .finished (accepted ["a"] leading)]
        let (reloaded, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (bindKey "<leader> f" "find"))]
        pure
          (loaded.registry.leader == some (keys "C-x") &&
            boundTo loaded.registry "C-x f" == some (invoke "find") &&
            boundTo loaded.registry "C-c f" == none &&
            reloaded.registry.leader == none &&
            boundTo reloaded.registry "C-c f" == some (invoke "find") &&
            boundTo reloaded.registry "C-x f" == none) },
    { name :=
        "an accepted outcome that sets the localleader puts it in the registry, and one that sets none clears it"
      run :=
        let (loaded, _) :=
          reduceFrom {} [.requested, .finished (accepted ["a"] (localLeaderKey "<leader> m"))]
        let (reloaded, _) := reduceFrom loaded [.requested, .finished (accepted ["a"] (pure ()))]
        pure
          (loaded.registry.localLeader == some [.leader, .key (charKey "m")] &&
            reloaded.registry.localLeader == none) },
    { name :=
        "an accepted outcome replaces the config's modes and leaves compiled ones; a rejected outcome keeps config's"
      run :=
        let compiled : ModelState :=
          { registry := ({} : Config.Registry).replaceModes .compiled #[{ name := "kept" }] }
        let first : SetupM Unit := do
          defineMode { name := "listing", parent := some "first" }
          defineMode { name := "gone" }
        let (loaded, _) := reduceFrom compiled [.requested, .finished (accepted ["a"] first)]
        let (reloaded, _) :=
          reduceFrom loaded
            [.requested,
              .finished
                (accepted ["a"] (defineMode { name := "listing", parent := some "second" }))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let names (state : ModelState) : Array String := state.registry.modes.map (·.mode.name)
        let parentOf (state : ModelState) : Option String :=
          (state.registry.mode? "listing").bind (·.parent)
        pure
          (names loaded == #["kept", "listing", "gone"] && parentOf loaded == some "first" &&
            names reloaded == #["kept", "listing"] &&
            parentOf reloaded == some "second" &&
            names kept == names loaded &&
            parentOf kept == some "first") },
    { name :=
        "an accepted outcome replaces the config's ex bindings and leaves compiled ones: a name the new config binds to another command runs that one, one it no longer binds is found no more, and a compiled name it bound is the compiled one again; a rejected outcome keeps them; an ex binding is not counted as a command"
      run :=
        let compiled : ModelState :=
          {
            registry :=
              ({} : Config.Registry).replaceEx .compiled
                #[{ name := "w", command := "compiled" }, { name := "q", command := "kept" }] }
        let first : SetupM Unit := do
          exCommand "greet" "one" (takes := .text)
          exCommand "old" "gone"
          exCommand "w" "config"
        let (loaded, _) := reduceFrom compiled [.requested, .finished (accepted ["a"] first)]
        let (reloaded, effects) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (exCommand "greet" "two"))]
        let (kept, _) := reduceFrom loaded [.requested, .finished (rejected "a")]
        let runs (state : ModelState) (name : String) : Option String :=
          (state.registry.ex? name).map (·.command)
        pure
          (runs loaded "greet" == some "one" && runs loaded "old" == some "gone" &&
            runs loaded "w" == some "config" &&
            runs loaded "q" == some "kept" &&
            reloaded.registry.ex? "greet" == some { name := "greet", command := "two" } &&
            runs reloaded "old" == none &&
            runs reloaded "w" == some "compiled" &&
            runs reloaded "q" == some "kept" &&
            reloaded.registry.ex.size == 3 &&
            effects == #[.start (some #[]) #["a"], .cancelJobs "config", .report 2 true #[] 1 0] &&
            kept.registry.ex == loaded.registry.ex) },
    { name :=
        "a rejected reload's echo is its first error with its place and the first line of its message, and says how many more errors there are"
      run :=
        let error (source : String) (line column : Nat) (message : String) : Config.Diagnostic :=
          { source, line, column, severity := .error, message }
        let warning : Config.Diagnostic :=
          { source := "a.lean", line := 1, severity := .warning, message := "unused" }
        let report (installed : Bool) (diagnostics : Array Config.Diagnostic) : Config.Report :=
          { number := 2, installed, diagnostics, files := 1, commands := 1 }
        let one := report false #[warning, error "Config/Broken.lean" 1 20 "type mismatch\n  \"x\""]
        let three :=
          report false
            #[error "b.lean" 3 4 "unknown identifier 'x'", warning, error "b.lean" 5 0 "second",
              error "setup" 0 0 "third"]
        pure
          (one.echo == some "reload: Config/Broken.lean:1:20: error: type mismatch" &&
            three.echo == some "reload: b.lean:3:4: error: unknown identifier 'x' (and 2 more)" &&
            (report true #[warning]).echo == none &&
            (report true #[]).echo == none) },
    { name :=
        "an install replaces config's menus and leaves another owner's: config's menu of a title is shown at the other's place and its new one after, a later install that defines none brings the other's back, and a rejected one changes nothing"
      run :=
        let titled (title item : String) : Submenu :=
          { title, items := #[.item item none (.system .about)] }
        let theirs : ModelState :=
          {
            registry :=
              ({} : Config.Registry).replaceMenus other
                #[titled "File" "theirs", titled "Edit" "edit"] }
        let defines : SetupM Unit := do
          defineMenu (titled "Help" "help")
          defineMenu (titled "File" "config's")
        let (state, _) := reduceFrom theirs [.requested, .finished (accepted ["a"] defines)]
        let (kept, _) := reduceFrom state [.requested, .finished (rejected "a.lean")]
        let (dropped, _) := reduceFrom state [.requested, .finished (accepted ["a"] (pure ()))]
        pure
          (state.registry.menuBar? ==
              some
                {
                  menus :=
                    #[titled "File" "config's", titled "Edit" "edit", titled "Help" "help"] } &&
            kept.registry.menuBar? == state.registry.menuBar? &&
            dropped.registry.menuBar? == theirs.registry.menuBar? &&
            dropped.registry.menus.map (·.owner) == #[other, other]) },
    { name :=
        "a reload whose package set differs from the running editor's starts one build after its report, keeping what it read; none while that build is in flight, one again once it ended, and none for a reload that matches"
      run :=
        let facts := Test.PackageSet.lakefileWith #[Test.PackageSet.hello]
        let generated := Test.PackageSet.lakefileWith
        let start : ModelState := { packageSet := Test.PackageSet.runningWith {} }
        let differing : ModelOutcome := { accepted ["a"] (pure ()) with facts }
        let matching : ModelOutcome := { accepted ["a"] (pure ()) with facts := generated }
        let builds (effects : Array Seen) : Array PackageSet.Order :=
          effects.filterMap fun
            | .buildPackages order => some order
            | _ => none
        let order :=
          match PackageSet.decide (Test.PackageSet.runningWith facts) facts false with
          | .build order => some order
          | _ => none
        let (first, firstEffects) := reduceFrom start [.requested, .finished differing]
        let (second, secondEffects) := reduceFrom first [.requested, .finished differing]
        let (ended, endedEffects) := reduceFrom second [.packageBuild false]
        let (third, thirdEffects) := reduceFrom ended [.requested, .finished differing]
        let (_, matchingEffects) := reduceFrom start [.requested, .finished matching]
        let (_, elsewhereEffects) :=
          reduceFrom start [.packageBuild true, .requested, .finished differing]
        pure
          (order.isSome && builds firstEffects == order.toArray &&
            (firstEffects.back?.map fun
                | .buildPackages _ => true
                | _ => false) ==
              some true &&
            first.packageSet.facts == facts &&
            first.packageBuilding &&
            builds secondEffects == #[] &&
            endedEffects == #[] &&
            !ended.packageBuilding &&
            builds thirdEffects == order.toArray &&
            third.packageBuilding &&
            builds matchingEffects == #[] &&
            builds elsewhereEffects == #[]) },
    { name :=
        "each finished reload counts one more read of the package set, whether it read the same facts or not, so the package commands can tell a text read again from one never left"
      run :=
        let facts := Test.PackageSet.lakefileWith
        let start : ModelState := { packageSet := Test.PackageSet.runningWith facts }
        let same : ModelOutcome := { accepted ["a"] (pure ()) with facts }
        let (first, _) := reduceFrom start [.requested, .finished same]
        let (second, _) := reduceFrom first [.requested, .finished same]
        pure
          (start.packageSet.reads == 0 && first.packageSet.reads == 1 &&
            second.packageSet.reads == 2 &&
            second.packageSet.facts == facts) },
    { name :=
        "what a reload has to say of the package set instead of building it is said once, and starts no build"
      run :=
        let facts := Test.PackageSet.lakefileWith #[Test.PackageSet.hello]
        let start : ModelState := { packageSet := Test.PackageSet.runningWith {} (lake := none) }
        let differing : ModelOutcome := { accepted ["a"] (pure ()) with facts }
        let said (effects : Array Seen) : Array String :=
          effects.filterMap fun
            | .say text => some text
            | _ => none
        let (_, effects) :=
          reduceFrom start [.requested, .finished differing, .requested, .finished differing]
        pure
          (said effects == #[PackageSet.noLake start.packageSet] &&
            !effects.any fun
                | .buildPackages _ => true
                | _ => false) },
    { name :=
        "repl-mode phase 8: an accepted reload hands the evaluation port the environment in force right after cancelJobs config and before its report: the generation the install set, the base and the installed files"
      run :=
        let (state, effects) :=
          reduceFrom {} [.requested, .finished (accepted ["a", "b"] (greets "1"))] (handed := true)
        pure
          (effects.extract 0 3 ==
              #[.start none #[], .cancelJobs "config",
                .evaluationEnvironment state.registry.generation (some #[]) #["a", "b"]] &&
            state.registry.generation != ({} : ModelState).registry.generation &&
            effects.back? matches some (.report ..)) },
    { name :=
        "repl-mode phase 8: a rejected reload hands the evaluation port what is still in force before its report: the generation unchanged and the files still installed"
      run :=
        let (installed, _) := reduceFrom {} [.requested, .finished (accepted ["a"] (greets "1"))]
        let (after, effects) :=
          reduceFrom installed [.requested, .finished (rejected "a")] (handed := true)
        let handed := effects.filter (·.handsEvaluation)
        let at? (holds : Seen → Bool) : Option Nat := effects.findIdx? holds
        pure
          (handed == #[.evaluationEnvironment installed.registry.generation (some #[]) #["a"]] &&
            after.registry.generation == installed.registry.generation &&
            match at? (·.handsEvaluation), at? (· matches .report ..) with
            | some hand, some report => hand < report
            | _, _ => false) },
    { name :=
        "repl-mode phase 8: a start with no config to load hands the evaluation port the base the state has, none before a reload, and no files"
      run :=
        let (state, effects) := reduceFrom {} [.withoutConfig] (handed := true)
        pure
          ((effects.filter (·.handsEvaluation)) ==
            #[.evaluationEnvironment state.registry.generation none #[]]) },
    { name :=
        "repl-mode phase 8: the checks that compare a reload's effects leave the evaluation port's hand-over out unless they ask for it"
      run :=
        let events : List ModelEvent := [.requested, .finished (accepted ["a"] (greets "1"))]
        pure
          (!(reduce events).2.any (·.handsEvaluation) &&
            ((reduceFrom {} events (handed := true)).2.filter (·.handsEvaluation)).size == 1) }]

/-- The checks that an install replaces config's descriptions and prefix
names along with its bindings. -/
def reloadHintChecks : List Check :=
  [{  name :=
        "an install of a config that names a prefix and describes a binding puts both in the registry, and a later install of one that does neither clears them"
      run :=
        let labelled : SetupM Unit := do
          prefixName "<leader> f" "file"
          bindKey "<leader> f f" "find" (desc := "Find file")
        let (loaded, _) := reduceFrom {} [.requested, .finished (accepted ["a"] labelled)]
        let (reloaded, _) :=
          reduceFrom loaded [.requested, .finished (accepted ["a"] (bindKey "<leader> f f" "find"))]
        pure
          (loaded.registry.prefixName? TestScheme.scheme (keys "C-c f") == some "file" &&
            (loaded.registry.keymap TestScheme.scheme).describe? (keys "C-c f f") ==
              some "Find file" &&
            reloaded.registry.prefixName? TestScheme.scheme (keys "C-c f") == none &&
            (reloaded.registry.keymap TestScheme.scheme).describe? (keys "C-c f f") == none &&
            boundTo reloaded.registry "C-c f f" == some (invoke "find")) }]

end ModelTest
