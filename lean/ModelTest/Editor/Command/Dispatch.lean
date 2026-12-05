import Editor.Api
import Editor.Clipboard
import Editor.Clipboard.Model
import Editor.Command
import Editor.Command.Call
import Editor.Command.Control
import Editor.Command.Dispatch
import Editor.Command.Model
import Editor.Command.Registry
import Editor.Config.Owner
import Editor.Config.Registry
import Editor.Config.Stores
import Editor.Display.Model
import Editor.DisplayRules
import Editor.Event
import Editor.Ex.Line
import Editor.File
import Editor.Fuzzy
import Editor.Fuzzy.Model
import Editor.InputScheme
import Editor.InputScheme.Test
import Editor.Invocation
import Editor.Keymap
import Editor.Language
import Editor.Language.Grammar
import Editor.Language.Grammar.Answer
import Editor.Layout
import Editor.Loop
import Editor.Markdown.View
import Editor.Menu
import Editor.Mode
import Editor.ModeLine
import Editor.Program
import Editor.Role
import Editor.Scene
import Editor.State
import Editor.State.Request
import Editor.Store
import Editor.SyntaxTree.Model
import Editor.TabBar
import Editor.Test.Config
import Editor.Test.Files
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Test.Modes
import Editor.Test.States
import Editor.Text
import Editor.Text.Model
import Editor.UndoTree
import Editor.Value
import Editor.Watch.Model
import Editor.Workspace
import ModelTest.Check
import ModelTest.Support.Modes

/-!
# Model tests: `Editor/Command/Dispatch.lean`

The model tests of `Editor/Command/Dispatch.lean`: `guardChecks`,
`modeEnterChecks`, `dispatchRegistryChecks` and `editReachChecks`.
`guardChecks` are of the loop's guard, `modeEnterChecks` of entering a mode,
`dispatchRegistryChecks` of the loop's answers to the questions to the
registry and config (`Loop.Registered.answer`) and `editReachChecks` of
what the read-only rule looks at of an edit request (`TextRequest.reach?`), all in
`Editor/Command/Dispatch.lean`. The root module `ModelTest` runs them; its
module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- A command that makes a text of each of `labels`, in order, and returns
how many it made. -/
def makesEach (labels : List String) : EditorM Nat := do
  for label in labels do
    makes label
  return labels.length

/-- `command` as the loop runs one (`EditorM.dispatched`), told nothing of
the registry, from an editor state with nothing in it: how it ended. The
commands of the guard checks make no state request, so the state it left is
not looked at. -/
def guarded {α : Type} (command : EditorM α) : EditorM (Guarded α) :=
  return (← command.dispatched {} EditorState.none).1

/-- The checks of the guard of a dispatched command
(`Editor/Command/Dispatch.lean`, "The guard") on the editor's models: it
stops at its next request once the interrupt flag is up. They run the
transformation the loop runs, on commands that make no state request. -/
def guardChecks : List Check :=
  [{  name :=
        "with the interrupt flag down a guarded command finishes with its value, and leaves the models as the command alone does"
      run := do
        let command := makesEach ["1", "2", "3"]
        let (bare, alone) := command.runModel countingModel
        let (ended, model) := (guarded command).runModel countingModel
        return resulted bare == .inr 3 && resulted ended == .inr (.finished 3) &&
            model.texts.contents == alone.texts.contents &&
            model.display.scenes == alone.display.scenes &&
            model.watch == alone.watch },
    { name :=
        "a guarded command that is refused is not itself refused: the refusal comes back as its outcome, with what the command did before it"
      run := do
        let command : EditorM Nat := do
          makes "1"
          (⟨7⟩ : TextId).insert 0 "x"
          makesEach ["2"]
        let (ended, model) := (guarded command).runModel countingModel
        return resulted ended == .inr (.refused .noSuchText) && model.texts.contents == #["1"] },
    { name :=
        "with the interrupt flag up before it starts, a guarded command makes no request and is interrupted, and the flag stays up"
      run := do
        let (ended, model) :=
          (guarded (makesEach ["1", "2"])).runModel (countingModel { arrived := 1 })
        return resulted ended == .inr .interrupted && model.texts.contents == #[] &&
            model.watch.clock == 0 &&
            model.watch.arrived == 1 },
    { name :=
        "when the interrupt key arrives as a guarded command is about to make its fourth request, the command has made exactly three and makes no more"
      run := do
        let (ended, model) :=
          (guarded (makesEach ["1", "2", "3", "4", "5"])).runModel
            (countingModel { arrivesAfter := some 3 })
        return resulted ended == .inr .interrupted && model.texts.contents == #["1", "2", "3"] &&
            model.watch.clock == 3 },
    { name :=
        "a command that catches every refusal of every request cannot go on past an interrupt: nothing is thrown for it to catch"
      run := do
        let stubborn : EditorM Nat := do
          let mut made := 0
          for label in ["1", "2", "3", "4"] do
            try
              makes label
              made := made + 1
            catch _ =>
              made := made + 100
          return made
        let (ended, model) := (guarded stubborn).runModel (countingModel { arrivesAfter := some 2 })
        return resulted ended == .inr .interrupted && model.texts.contents == #["1", "2"] &&
            model.watch.clock == 2 },
    { name :=
        "a guarded command that makes no request finishes with its value though the interrupt flag is up: there is no request to stop it at"
      run := do
        let (ended, model) :=
          (guarded (pure 7 : EditorM Nat)).runModel (countingModel { arrived := 1 })
        return resulted ended == .inr (.finished 7) && model.watch.arrived == 1 },
    { name :=
        "a clipboard request is guarded like a text request: with the interrupt flag up before a clipboard write the write is not made and the clipboard holds what it held, and with the flag down the same command writes"
      run := do
        let command : EditorM Unit := discard <| Clipboard.write "copied"
        let (ended, model) := (guarded command).runModel (countingModel { arrived := 1 })
        let (finished, wrote) := (guarded command).runModel countingModel
        return resulted ended == .inr .interrupted && model.clipboard.held == none &&
            model.watch.clock == 0 &&
            resulted finished == .inr (.finished ()) &&
            wrote.clipboard.held == some "copied" &&
            wrote.watch.clock == 1 },
    { name :=
        "a fuzzy request is guarded like a text request: with the interrupt flag up before a ranking the request is not made, and with the flag down the same command is answered"
      run := do
        let candidates := #["wq", "edit", "w"]
        let command : EditorM (Array Nat) := Fuzzy.rank "w" candidates
        let (ended, model) := (guarded command).runModel (countingModel { arrived := 1 })
        let (finished, asked) := (guarded command).runModel countingModel
        return resulted ended == .inr .interrupted && model.watch.clock == 0 &&
            resulted finished == .inr (.finished (FuzzyModel.rank "w" candidates)) &&
            asked.watch.clock == 1 }]

/-- Sets the major mode of each buffer in `steps`, by its number, in turn,
each by an invocation of `enter-buffer` the loop runs, from `twoBuffers`
with a third buffer, `loose`, that no window shows: the texts made after
the three, what each invocation left in the echo area, and each buffer's
major mode at the end. `none` when the run was refused. -/
def enteredBuffer (steps : List (Nat × String)) :
    Option (Array String × List String × Array (Option String)) :=
  let program : EditorM (List String × EditorState) := do
    let two ← twoBuffers
    let text ← createText "loose"
    let history ← UndoTree.over text
    let mut state :=
      { two with buffers := two.buffers.push (some { name := "loose", text, history }) }
    let mut echoes := []
    for (buffer, name) in steps do
      let invocation : Invocation :=
        { command := "enter-buffer", arguments := [.nat buffer, .str name] }
      state := (← Loop.run (enterKeys enterRegistry) state invocation []).state
      echoes := echoes ++ [state.echo]
    return (echoes, state)
  match program.runModel editorModel with
  | (.ok (echoes, state), model) =>
    let texts := model.texts.contents
    some (texts.extract 3 texts.size, echoes, state.buffers.map (·.bind (·.major)))
  | (.error _, _) => none

/-- Sets the major mode of the buffer of each view in `steps` in turn, each
by an invocation of `enter` the loop runs (`Loop.run`) over `registry`,
from `twoBuffers`, on the editor's models with the watch model `watch`: the
texts made, in order, after the two the state was made with, what each
invocation left in the echo area, and each buffer's major mode at the end.
`none` when the run was refused. -/
def entered (steps : List (ViewId × String)) (registry : Config.Registry := enterRegistry)
    (watch : WatchModel := {}) : Option (Array String × List String × Array (Option String)) :=
  let program : EditorM (List String × EditorState) := do
    let mut state ← twoBuffers
    let mut echoes := []
    for (view, name) in steps do
      state := (← Loop.run (enterKeys registry) state (entersMode view name) []).state
      echoes := echoes ++ [state.echo]
    return (echoes, state)
  match program.runModel { editorModel with watch } with
  | (.ok (echoes, state), model) =>
    let texts := model.texts.contents
    some (texts.extract 2 texts.size, echoes, state.buffers.map (·.bind (·.major)))
  | (.error _, _) => none

/-- The grammar `ini`, declared by config for the checks of a declared
grammar's tree. -/
def declaredIni : Language.Grammar :=
  Language.Grammar.declare "ini" "/g/libtree-sitter-ini.so"

/-- The language `ini` of `*.ini`, which names the declared grammar. -/
def iniLanguage : Language :=
  { name := "ini", patterns := [.extension "ini"], syntaxTree := { grammar := "ini" } }

/-- The registry of the checks of a declared grammar's tree: the on-enter
checks' modes with `modes` for config, the languages `json` and `ini`, the
declaration of `ini`, and the config generation 1. -/
def declaredRegistry (modes : Array Mode) : Config.Registry :=
  {
    ((enterRegistry.replaceModes .config modes).replaceLanguages .compiled
          #[Test.modelJson, iniLanguage]).replaceGrammars
      .config #[declaredIni] with
    generation := 1 }

/-- The editor's models with `ini` registered in the syntax tree model beside
the test grammars, as the library lists it once the registration's job has
answered. -/
def iniModel : EditorModel :=
  { editorModel with
    syntaxTree :=
      {
        registry :=
          { GrammarRegistry.testGrammars with
            registered :=
              GrammarRegistry.testGrammars.registered.push
                ("ini", (declaredIni.sourceOn "darwin-aarch64").getD default, .whole) } } }

/-- The answers of generation 1 that record `ini` registered with
`queries`. -/
def iniAnswered (queries : Language.Grammar.Queries) : Language.Grammar.Answers :=
  { generation := 1, answers := #[("ini", .registered queries)], registered := #[("ini", queries)] }

/-- A value at `Mode.Entered` called `name` that makes a text naming
itself, the buffer it was run with and what that buffer keeps under
`entered-by`, `-` for nothing. -/
def recordingEntered (name : String) : Mode.Entered :=
  { name
    run := fun buffer => do
      let seen :=
        match ← buffer.value? "entered-by" with
        | some (.str who) => who
        | _ => "-"
      makes s!"{name} {buffer.index} {seen}" }

/-- The on-enter checks' registry with a mode `valued`, whose on-enter
action has the buffer keep its name under `entered-by`, and `values`
registered at `Mode.Entered` by config, in order. -/
def enteredRegistry (values : Array Mode.Entered) : Config.Registry :=
  let valued : Mode :=
    { name := "valued"
      onEnter := fun view => do
        let some target := (← editorState).target? view | throw .noSuchText
        discard <| target.window.buffer.setValue "entered-by" (.str "valued") }
  (enterRegistry.replaceModes .config #[valued]).replaceExtensions .config
    (values.map fun value => (TypeName.typeName Mode.Entered, .mk value))

/-- The checks of a mode's on-enter action, on the editor's models: a
command asks for a major mode by the request, and the loop that runs the
command runs the mode's on-enter actions inside it
(`Editor/Command/Dispatch.lean`). -/
def modeEnterChecks : List Check :=
  [{  name :=
        "a buffer's syntax tree (Loop.Registered.treeOfBuffer) is what its major mode's lineage says over its language's tree as the loop resolves it: none with no major mode or one not registered; for a mode that takes its language's, the declared grammar's tree once this generation's answer is recorded, none before it and none with no language; and a mode's own tree whatever the language"
      run :=
        pure <|
          let coded : Mode := { name := "coded", syntaxTreeOfLanguage := true }
          let own : Mode := { name := "own", syntaxTree := some { grammar := "json" } }
          let registered := (declaredRegistry #[coded, own]).registered
          let answered := iniAnswered { highlights := some "(number) @number" }
          let program : EditorM (List (Option Mode.SyntaxTree)) := do
            let state := ((← twoBuffers).setLanguage ⟨1⟩ (some "ini")).2
            let treeAs (state : EditorState) (major : Option String) : Option Mode.SyntaxTree :=
              let state :=
                match major with
                | some name => (state.setMajorMode ⟨1⟩ name).2
                | none => state
              (state.buffer? ⟨1⟩).bind (registered.treeOfBuffer state)
            let recorded := { state with grammars := answered }
            let languageless := ((recorded.setLanguage ⟨1⟩ none).2)
            return [treeAs recorded none, treeAs recorded (some "nowhere"),
                treeAs state (some "coded"), treeAs recorded (some "coded"),
                treeAs languageless (some "coded"), treeAs state (some "own"),
                treeAs recorded (some "own")]
          match program.runModel iniModel with
          | (.ok trees, _) =>
            trees.map (·.map fun tree => (tree.grammar, tree.highlights)) ==
              [none, none, none, some ("ini", some "(number) @number"), none, some ("json", none),
                some ("json", none)]
          | (.error _, _) => false },
    { name :=
        "the code mode over a buffer whose language names a declared grammar is plain while no answer of this generation is recorded, and is attached with the grammar and highlighted with the recorded highlights query once one is"
      run :=
        pure <|
          let run (answers : Language.Grammar.Answers) : Option SyntaxTreeModel :=
            let program : EditorM EditorState := do
              let state :=
                { ((← twoBuffers).setLanguage ⟨1⟩ (some "ini")).2 with grammars := answers }
              let keys := enterKeys (declaredRegistry Language.modes)
              return (← Loop.run keys state (entersMode ⟨1⟩ "code") []).state
            match program.runModel iniModel with
            | (.ok _, model) => some model.syntaxTree
            | (.error _, _) => none
          let answered := iniAnswered { highlights := some "(number) @number" }
          let plain (model : Option SyntaxTreeModel) : Bool :=
            model.any fun model => model.attached.isEmpty && model.highlighted.isEmpty
          plain (run {}) && plain (run { answered with generation := 0 }) &&
            (run answered).any fun model =>
              model.attached.map (·.2) == #["ini"] &&
                highlightedFaces model == some #["syntax.number"] },
    { name :=
        "rehighlighting grammars detaches and enters again the text of each buffer whose language's tree names one of them, as its major mode's lineage and its resolved tree now say, runs no on-enter action, and asks the syntax tree port nothing of other buffers"
      run :=
        pure <|
          let coded : Mode :=
            { name := "coded", syntaxTreeOfLanguage := true
              onEnter := fun view => makes s!"coded in {view.index}" }
          let registry := declaredRegistry #[coded]
          let rehighlight : Dispatched := fun _ => do
            rehighlightGrammars #["ini"]
            return none
          let keys : Loop.Keys TestScheme.scheme :=
            { enterKeys registry with
              command? := fun name =>
                if name == "rehighlight" then some rehighlight
                else (enterKeys registry).command? name }
          let first :=
            iniAnswered { highlights := some "(number) @number", indents := some jsonIndents }
          let second := iniAnswered { highlights := some "(string) @string" }
          let entered : EditorM EditorState := do
            let state := ((← twoBuffers).setLanguage ⟨0⟩ (some "json")).2
            let state := { (state.setLanguage ⟨1⟩ (some "ini")).2 with grammars := first }
            let state := (← Loop.run keys state (entersMode ⟨0⟩ "coded") []).state
            return (← Loop.run keys state (entersMode ⟨1⟩ "coded") []).state
          match entered.runModel iniModel with
          | (.ok state, before) =>
            let again : EditorM EditorState := do
              return (←
                    Loop.run keys { state with grammars := second } { command := "rehighlight" }
                        []).state
            match again.runModel before with
            | (.ok _, after) =>
              before.texts.contents.size == after.texts.contents.size &&
                before.syntaxTree.kept.size == 1 &&
                after.syntaxTree.kept.isEmpty &&
                before.syntaxTree.highlighted.size == 2 &&
                before.syntaxTree.highlighted[0]? == after.syntaxTree.highlighted[0]? &&
                after.syntaxTree.highlighted.size == 2 &&
                (after.syntaxTree.highlighted.back?.map fun (_, _, faces) => faceNames faces) ==
                  some #["syntax.string"] &&
                after.syntaxTree.attached.map (·.2) == #["json", "ini"]
            | (.error _, _) => false
          | (.error _, _) => false },
    { name :=
        "the on-enter action runs once, with the view, when the mode becomes a buffer's major mode"
      run :=
        pure
          (entered [(⟨0⟩, "listing")] == some (#["listing in 0"], [""], #[some "listing", none]) &&
            entered [(⟨1⟩, "listing")] ==
              some (#["listing in 1"], [""], #[none, some "listing"])) },
    { name :=
        "setting the major mode a buffer already has runs nothing; setting another and then it again runs each"
      run :=
        pure
          (entered [(⟨0⟩, "listing"), (⟨0⟩, "listing")] ==
              some (#["listing in 0"], ["", ""], #[some "listing", none]) &&
            entered [(⟨0⟩, "listing"), (⟨0⟩, "other"), (⟨0⟩, "listing")] ==
              some
                (#["listing in 0", "other in 0", "listing in 0"], ["", "", ""],
                  #[some "listing", none])) },
    { name := "a derived mode's lineage runs its on-enter actions root first, each once"
      run :=
        pure
          (entered [(⟨1⟩, "child")] ==
            some (#["root in 1", "base in 1", "child in 1"], [""], #[none, some "child"])) },
    { name :=
        "setting a mode no mode is registered under is refused with noSuchMode, and one for a view with no window with noSuchWindow; each changes nothing and runs nothing"
      run :=
        pure
          (entered [(⟨0⟩, "ghost")] == some (#[], ["no mode ghost"], #[none, none]) &&
            entered [(⟨9⟩, "listing")] == some (#[], ["no window 9"], #[none, none]) &&
            entered [(⟨9⟩, "ghost")] == some (#[], ["no window 9"], #[none, none])) },
    { name :=
        "a mode set on a buffer by its number needs no window: it becomes the major mode, the lineage's on-enter actions run once with each view that shows the buffer and with none for a buffer no window shows, setting it again runs nothing, and a buffer there is none of is refused with noSuchBuffer and a mode no mode is registered under with noSuchMode"
      run :=
        pure
          (enteredBuffer [(1, "child")] ==
              some (#["root in 1", "base in 1", "child in 1"], [""], #[none, some "child", none]) &&
            enteredBuffer [(2, "listing"), (2, "listing")] ==
              some (#[], ["", ""], #[none, none, some "listing"]) &&
            enteredBuffer [(9, "listing")] == some (#[], ["no buffer 9"], #[none, none, none]) &&
            enteredBuffer [(2, "ghost")] == some (#[], ["no mode ghost"], #[none, none, none])) },
    { name :=
        "an on-enter action's own state requests are answered from the state the command had reached and kept with it: its message is in the echo area, and the minor mode it adds is the buffer's"
      run :=
        pure <|
          let loud : Mode :=
            { name := "loud"
              onEnter := fun view => do
                let state ← editorState
                let some target := state.target? view | throw .noSuchText
                -- The mode is the buffer's major mode by the time its
                -- action runs.
                EditorState.ask
                    (.message s!"{target.buffer.major.getD "none"} entered in {view.index}")
                discard <| EditorState.ask (.addMinorMode target.window.buffer "ringing") }
          let registry := enterRegistry.replaceModes .config #[loud]
          let program : EditorM EditorState := do
            return (← Loop.run (enterKeys registry) (← twoBuffers) (entersMode ⟨1⟩ "loud") []).state
          match (program.runModel editorModel).1 with
          | .ok state =>
            state.echo == "loud entered in 1" &&
              ((state.buffer? ⟨1⟩).map fun buffer => (buffer.major, buffer.minors)) ==
                some (some "loud", #["ringing"]) &&
              ((state.buffer? ⟨0⟩).map (·.minors)) == some #[]
          | .error _ => false },
    { name :=
        "a command that is refused after it set a major mode is rolled back, the mode and what its on-enter action did alike: the buffer has no major mode, the action's edit and its minor mode are gone, and the echo area says the refusal"
      run :=
        pure <|
          let stamping : Mode :=
            { name := "stamping"
              onEnter := fun view => do
                discard <| view.insertAtSelections "!"
                let some target := (← editorState).target? view | throw .noSuchText
                discard <| EditorState.ask (.addMinorMode target.window.buffer "stamped") }
          let keys := enterKeys (enterRegistry.replaceModes .config #[stamping])
          let program (command : String) : EditorM (EditorState × String) := do
            let ran ← Loop.run keys (← twoBuffers) (entersMode ⟨1⟩ "stamping" command) []
            return (ran.state, ← (⟨1⟩ : TextId).read)
          let modes (state : EditorState) :=
            (state.buffer? ⟨1⟩).map fun buffer => (buffer.major, buffer.minors)
          (match ((program "enter").runModel editorModel).1 with
            | .ok (state, text) =>
              text == "!other" && modes state == some (some "stamping", #["stamped"]) &&
                state.echo == ""
            | .error _ => false) &&
            match ((program "enter-fail").runModel editorModel).1 with
            | .ok (state, text) =>
              text == "other" && modes state == some (none, #[]) &&
                state.echo == "enter-fail: refused: bad range"
            | .error _ => false },
    { name :=
        "an on-enter action that is refused refuses the command at the request that set the mode, and the command cannot catch it: neither its handler nor what follows the request runs, the echo area says the refusal under the command's name, and the mode and the action's edit are rolled back"
      run :=
        pure <|
          let broken : Mode :=
            { name := "broken"
              onEnter := fun view => do
                discard <| view.insertAtSelections "!"
                let some target := (← editorState).target? view | throw .noSuchText
                target.buffer.text.delete 9 99 }
          -- What the command went on to do is seen in the texts it made,
          -- which no rollback takes back.
          let catching : Dispatched := fun call => do
            let [.nat view, .str name] := call.arguments | throw .badPosition
            try
              discard <| (⟨view⟩ : ViewId).setMajorMode name
            catch _ =>
              makes "caught"
            makes "went on"
            return none
          let keys : Loop.Keys TestScheme.scheme :=
            { command? := fun _ => some catching
              registered := (enterRegistry.replaceModes .config #[broken]).registered }
          let program : EditorM (EditorState × String) := do
            let ran ← Loop.run keys (← twoBuffers) (entersMode ⟨1⟩ "broken") []
            return (ran.state, ← (⟨1⟩ : TextId).read)
          match program.runModel editorModel with
          | (.ok (state, text), model) =>
            state.echo == "enter: refused: bad range" &&
              ((state.buffer? ⟨1⟩).map (·.major)) == some none &&
              text == "other" &&
              model.texts.contents == #["", "other"]
          | (.error _, _) => false },
    { name :=
        "an on-enter action is guarded with the command that set the mode: with the interrupt flag up its request of the store is not made, and the command is rolled back, so the mode is not the buffer's"
      run :=
        pure
          (entered [(⟨0⟩, "listing")] (watch := { arrived := 1 }) ==
            some (#[], ["enter: interrupted"], #[none, none])) },
    { name :=
        "setting a major mode by view runs each `Mode.Entered` value once with the buffer, after the lineage's on-enter actions"
      run :=
        pure
          (entered [(⟨1⟩, "valued")] (enteredRegistry #[recordingEntered "hook"]) ==
              some (#["hook 1 valued"], [""], #[none, some "valued"]) &&
            entered [(⟨0⟩, "child")] (enteredRegistry #[recordingEntered "hook"]) ==
              some
                (#["root in 0", "base in 0", "child in 0", "hook 0 -"], [""],
                  #[some "child", none])) },
    { name :=
        "setting a major mode by buffer runs each `Mode.Entered` value once with the buffer: once for a buffer two windows show, and once for one no window shows"
      run :=
        pure <|
          let registry := enteredRegistry #[recordingEntered "hook"]
          let program : EditorM (Array (Option String)) := do
            let two ← twoBuffers
            let scroll ← (⟨1⟩ : TextId).mark (.anchor { offset := 0, bias := .before })
            let selection ← (⟨1⟩ : TextId).mark (.selection { ranges := #[⟨0, 0⟩] })
            let text ← createText "loose"
            let history ← UndoTree.over text
            let state :=
              { two with
                buffers := two.buffers.push (some { name := "loose", text, history })
                windows := two.windows.push { id := ⟨2⟩, buffer := ⟨1⟩, scroll, selection }
                frame := { two.frame with windows := #[⟨0⟩, ⟨1⟩, ⟨2⟩] }
                nextView := 3 }
            let enter (state : EditorState) (buffer : Nat) : EditorM EditorState := do
              let invocation : Invocation :=
                { command := "enter-buffer", arguments := [.nat buffer, .str "listing"] }
              return (← Loop.run (enterKeys registry) state invocation []).state
            let state ← enter state 1
            let state ← enter state 2
            return state.buffers.map (·.bind (·.major))
          match program.runModel editorModel with
          | (.ok majors, model) =>
            let texts := model.texts.contents
            majors == #[none, some "listing", some "listing"] &&
              texts.extract 3 texts.size ==
                #["listing in 1", "listing in 2", "hook 1 -", "hook 2 -"]
          | (.error _, _) => false },
    { name := "setting the major mode a buffer already has runs no `Mode.Entered` value"
      run :=
        pure
          (entered [(⟨0⟩, "listing"), (⟨0⟩, "listing")]
              (enteredRegistry #[recordingEntered "hook"]) ==
            some (#["listing in 0", "hook 0 -"], ["", ""], #[some "listing", none])) },
    { name :=
        "a refused setting of a major mode, of a mode no mode is registered under or of a view with no window, runs no `Mode.Entered` value"
      run :=
        pure
          (entered [(⟨0⟩, "ghost"), (⟨9⟩, "listing")]
              (enteredRegistry #[recordingEntered "hook"]) ==
            some (#[], ["no mode ghost", "no window 9"], #[none, none])) },
    { name := "two `Mode.Entered` values run in registration order"
      run :=
        pure
          (entered [(⟨1⟩, "listing")]
              (enteredRegistry #[recordingEntered "first", recordingEntered "second"]) ==
            some (#["listing in 1", "first 1 -", "second 1 -"], [""], #[none, some "listing"])) },
    { name :=
        "a command whose `Mode.Entered` value gives up is rolled back whole: the buffer's major mode and the value its on-enter action kept are as before"
      run :=
        pure <|
          let refusing : Mode.Entered := { name := "refusing", run := fun _ => giveUp "no hook" }
          let program : EditorM EditorState := do
            return (←
                  Loop.run (enterKeys (enteredRegistry #[refusing])) (← twoBuffers)
                      (entersMode ⟨1⟩ "valued") []).state
          match (program.runModel editorModel).1 with
          | .ok state =>
            state.echo == "enter: no hook" &&
              ((state.buffer? ⟨1⟩).map fun buffer => (buffer.major, buffer.locals.size)) ==
                some (none, 0)
          | .error _ => false }]

/-- The checks of the loop's answers to the questions to the registry and
config (`Loop.Registered.answer`, `Editor/Command/Dispatch.lean`), and of
where its arms for them stand towards the guard. -/
def dispatchRegistryChecks : List Check :=
  [{  name :=
        "a dispatched command that asks which command a buffer's modes fill a role with is answered from what the loop was told, handed the modes it asked with"
      run :=
        let registered : Loop.Registered :=
          {
            roleCommand := fun major minors role =>
              if major == some "listing" && minors == #["one"] && role == Role.activate then
                some "listing-visit"
              else none }
        let program : EditorM (Guarded (Option String × Option String) × EditorState) := do
          (do
                  return (←
                        RegistryRequest.ask (.roleCommand (some "listing") #["one"] Role.activate),
                      ←
                        RegistryRequest.ask
                            (.roleCommand (some "listing") #[] Role.activate))).dispatched
              registered (← twoBuffers)
        pure <|
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => answer == (some "listing-visit", none)
          | _ => false },
    { name :=
        "a dispatched command that asks for a store's codec is answered the loop's codec of that name with its owner's name, or none"
      run :=
        let codec : StoreCodec := Store.codec Test.counter
        let registered : Loop.Registered :=
          { codec? := fun name => if name == "counter" then some ("tally", codec) else none }
        let asking : EditorM (Option (String × Nat) × Bool) := do
          let found ← storeCodec? "counter"
          let other ← storeCodec? "other"
          return (found.map fun (owner, codec) => (owner, codec.declaration.version), other.isNone)
        let program : EditorM (Guarded (Option (String × Nat) × Bool) × EditorState) := do
          asking.dispatched registered (← twoBuffers)
        pure <|
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => answer == (some ("tally", 1), true)
          | _ => false },
    { name :=
        "a dispatched command that asks for the kill ring's cap is answered config's cap the loop was told, or the core's default when it was told none"
      run :=
        let asking : EditorM Nat := RegistryRequest.ask .killRingMax
        let (told, _) :=
          (asking.dispatched { killRingMax := some 5 } EditorState.none).runModel editorModel
        let (none', _) := (asking.dispatched {} EditorState.none).runModel editorModel
        pure <|
          resulted told == .inr (.finished 5, EditorState.none) &&
            resulted none' == .inr (.finished KillRing.defaultMax, EditorState.none) },
    { name :=
        "a question to the registry is not guarded: with the interrupt flag up from the first request, a dispatched command that asks which ex names are bound finishes with the names the loop was told"
      run := do
        let asking : EditorM (Array String) := RegistryRequest.ask .exNames
        let (ended, model) :=
          (asking.dispatched { exNames := #["w"] } EditorState.none).runModel
            (countingModel { arrived := 1 })
        return resulted ended == .inr (.finished #["w"], EditorState.none) &&
            model.watch.clock == 0 },
    { name :=
        "a control request is not guarded either: with the interrupt flag up, a dispatched command that asks to run a command nobody registered finishes with false"
      run := do
        let program : EditorM (Guarded Bool) := do
          let state ← twoBuffers
          let some target := state.target? ⟨0⟩ | throw .noSuchText
          let asking : EditorM Bool := ControlRequest.ask (.runCommand "nobody" { target })
          return (← asking.dispatched {} state).1
        let (ended, _) := program.runModel (countingModel { arrived := 1 })
        return resulted ended == .inr (.finished false) },
    { name :=
        "a dispatched command that asks for a path's language is answered the name of the language the loop's table chooses for the path, or none"
      run :=
        let program : EditorM (Guarded (Option String × Option String) × EditorState) := do
          (do
                  return (← RegistryRequest.ask (.languageOf "/p/main.rs"),
                      ← RegistryRequest.ask (.languageOf "/p/notes.txt"))).dispatched
              { languages := Language.shipped.toList } (← twoBuffers)
        pure <|
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => answer == (some "rust", none)
          | _ => false },
    { name :=
        "a dispatched command that asks for the language trees is answered each language entry's grammar's tree, config's entries over the shipped ones, then each declared grammar's, once each, resolved as an injected language's: a declared, registered markdown_inline with its read rendered query, and nothing for a declared grammar whose answer is pending; a view reads the shipped trees where no loop runs it"
      run :=
        let table :=
          [{ Language.toml with syntaxTree := { grammar := "toml", captures := [("x", none)] } },
            Language.rust, { Language.rust with name := "rusty" }]
        let read : Language.Grammar.Queries :=
          { highlights := some "(emphasis) @e", rendered := some "(emphasis) @emphasis" }
        let registered : Loop.Registered :=
          { languages := table, generation := 1
            grammars :=
              [Language.Grammar.declare "markdown_inline" "/g/libmarkdown_inline.so",
                Language.Grammar.declare "ini" "/g/libini.so",
                Language.Grammar.declare "rust" "/g/librust.so"] }
        let answers : Language.Grammar.Answers :=
          { generation := 1
            answers :=
              #[("markdown_inline", .registered read),
                ("rust", .registered { highlights := some "(r) @r" })] }
        let program : EditorM (Guarded (Option (List Mode.SyntaxTree)) × EditorState) := do
          (RegistryRequest.ask .languageTrees).dispatched registered
              { (← twoBuffers) with grammars := answers }
        let bare : EditorM (List Mode.SyntaxTree) := Markdown.languageTable
        pure <|
          (match (program.runModel editorModel).1 with
            | .ok (.finished answer, _) =>
              answer ==
                some
                  [{ grammar := "toml", captures := [("x", none)] },
                    { Language.rust.syntaxTree with highlights := some "(r) @r" },
                    { grammar := "markdown_inline", highlights := some "(emphasis) @e"
                      rendered := some "(emphasis) @emphasis" }]
            | _ => false) &&
            (bare.runModel editorModel).1.toOption ==
              some (Language.shipped.toList.map (·.syntaxTree)) },
    { name :=
        "a dispatched command that asks for a language's indentation is answered each setting of the loop's first entry of that name (config's entry of a shipped name over the shipped one), else config's default, else the shipped default; a buffer of no language, or of one the table has no entry of, takes config's default, or the shipped one"
      run :=
        let table :=
          [{ Language.json with
              indentUnit := some .tab, tabWidth := some 4 },
            Language.rust, Language.json]
        let answer (config : Language.Indentation.Override) : Option (List Language.Indentation) :=
          let program : EditorM (Guarded (List Language.Indentation) × EditorState) := do
            (do
                    return [← indentationOf (some "json"), ← indentationOf (some "rust"),
                        ← indentationOf (some "toml"), ← indentationOf none]).dispatched
                { languages := table, indentation := config } (← twoBuffers)
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => some answer
          | _ => none
        pure
          (answer {} ==
              some
                [{ unit := .tab, tabWidth := 4 }, { unit := .spaces 4, tabWidth := 2 },
                  { unit := .spaces 2, tabWidth := 2 }, { unit := .spaces 2, tabWidth := 2 }] &&
            answer { unit := some (.spaces 8), tabWidth := some 8 } ==
              some
                [{ unit := .tab, tabWidth := 4 }, { unit := .spaces 4, tabWidth := 8 },
                  { unit := .spaces 8, tabWidth := 8 }, { unit := .spaces 8, tabWidth := 8 }]) },
    { name :=
        "a target's indentation is its buffer's own setting over its language's entry over config's default, each setting on its own; another buffer of the same language keeps its language's"
      run :=
        let table :=
          [{ Language.json with
              indentUnit := some .tab, tabWidth := some 4 }]
        let program : EditorM (Guarded (List Language.Indentation) × EditorState) := do
          (do
                  discard <| (⟨0⟩ : BufferId).setLanguage (some "json")
                  discard <| (⟨1⟩ : BufferId).setLanguage (some "json")
                  discard <| (⟨1⟩ : BufferId).setIndentation { unit := some (.spaces 4) }
                  let of (view : Nat) : EditorM Language.Indentation := do
                    let some target := (← editorState).target? ⟨view⟩ | throw TextError.noSuchText
                    target.indentation
                  return [← of 0, ← of 1]).dispatched
              { languages := table, indentation := { tabWidth := some 8 } } (← twoBuffers)
        pure <|
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) =>
            answer == [{ unit := .tab, tabWidth := 4 }, { unit := .spaces 4, tabWidth := 4 }]
          | _ => false },
    { name :=
        "whether auto-reload is in effect, asked of a dispatched command, is config's setting while no command has chosen, and the command's choice once one has, either way; the registry is asked config's setting alone"
      run :=
        let asks (choice : Option Bool) (config : Bool) : Option (Bool × Bool) :=
          let asking : EditorM (Bool × Bool) := do
            return ((← editorState).autoReload.getD (← RegistryRequest.ask .autoReload),
                ← RegistryRequest.ask .autoReload)
          let program : EditorM (Guarded (Bool × Bool) × EditorState) :=
            asking.dispatched { autoReload := config }
              { EditorState.none with autoReload := choice }
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => some answer
          | _ => none
        pure
          (asks none true == some (true, true) && asks none false == some (false, false) &&
            asks (some false) true == some (false, true) &&
            asks (some true) false == some (true, false)) },
    { name :=
        "config's search highlight setting, asked of a dispatched command, is the registered setting"
      run :=
        let asks (config : Bool) : Option Bool :=
          let program : EditorM (Guarded Bool × EditorState) :=
            (RegistryRequest.ask .searchHighlight).dispatched { searchHighlight := config }
              EditorState.none
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => some answer
          | _ => none
        pure (asks true == some true && asks false == some false) },
    { name :=
        "config's ignorecase and smartcase settings, asked of a dispatched command, are the registered settings"
      run :=
        let asks (config : SearchCase) : Option SearchCase :=
          let program : EditorM (Guarded SearchCase × EditorState) :=
            (RegistryRequest.ask .searchCase).dispatched { searchCase := config } EditorState.none
          match (program.runModel editorModel).1 with
          | .ok (.finished answer, _) => some answer
          | _ => none
        pure
          ([{}, { ignoreCase := true }, { smartCase := true },
                { ignoreCase := true, smartCase := true }].all
            fun (config : SearchCase) => asks config == some config) }]

/-- The checks of what an edit request reaches (`TextRequest.reach?`,
`Editor/Command/Dispatch.lean`, "Read-only buffers and excerpt sources"),
pure: the starts of the ranges an insert, a delete and a transaction
change, the revision an applied inverse goes back from, and nothing for an
edit script, the reads and the marker requests. -/
def editReachChecks : List Check :=
  [{  name :=
        "an insert reaches its offset, a delete its start, a transaction the start of each range it changes, and an applied inverse goes back from its first revision"
      run :=
        let text : TextId := ⟨2⟩
        let transaction : Transaction :=
          { changes := #[.retain 1, .insert "x", .retain 3, .delete 2, .insert "y", .retain 4] }
        pure
          ((TextRequest.insert text 4 "x").reach? == some (text, .starts #[4]) &&
            (TextRequest.delete text 3 7).reach? == some (text, .starts #[3]) &&
            (TextRequest.apply text transaction .user).reach? == some (text, .starts #[1, 4]) &&
            (TextRequest.applyInverse text 5 8 .user).reach? == some (text, .inverseOf 5)) },
    { name := "an edit script, a read, a log question and the marker requests reach nothing"
      run :=
        let text : TextId := ⟨2⟩
        let marker : MarkerId := ⟨text, 0⟩
        let anchor : Marker := .anchor { offset := 0, bias := .before }
        pure
          ((TextRequest.applyScript text 0 (.text text) #[] .user).reach? == none &&
            (TextRequest.read text).reach? == none &&
            (TextRequest.log text (.since 0)).reach? == none &&
            (TextRequest.mark text anchor).reach? == none &&
            (TextRequest.marker text marker).reach? == none &&
            (TextRequest.place text marker anchor).reach? == none &&
            (TextRequest.unmark text marker).reach? == none &&
            (TextRequest.dropInverses text 1 2).reach? == none) }]

end ModelTest
