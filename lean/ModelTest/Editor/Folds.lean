import Editor.Config.Registry
import Editor.Fold
import Editor.Folds
import Editor.InputScheme.Test
import Editor.Jumps
import Editor.Loop
import Editor.Loop.Driver
import Editor.Mode
import Editor.Package
import Editor.Role
import Editor.Test.Driver
import Editor.Test.Editing
import Editor.Test.Hosted
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Test.Prompts
import ModelTest.Check
import ModelTest.Support.Inside

/-!
# Model tests: `Editor/Folds.lean`

The model tests of `Editor/Folds.lean`: `foldToggleChecks`,
`foldOpenCloseChecks` and `foldRegenerateChecks`, on a hosted driver over a test package whose
`setup` is the core's `Folds.setup`, so the fold commands and the folds mode are
registered as the package `fold-commands` registers them, with the commands
of the checks: `fill` makes the buffer `sections` of `foldText` with
`foldRanges` declared and its major mode `sections`, which fills `toggle`
with `section-toggle` (it says `toggled`), and shows it; `fill-bare` makes
the buffer `bare` of the same text and ranges and no mode; `fill-self`
makes the buffer `self` of the same text and ranges and its major mode
`self-toggle`, which fills `toggle` with `fold-toggle` itself; `fill-none`
makes the buffer `none` of the same text with no foldable range and no
mode; `fill-two` and
`regenerate` declare and redeclare the ranges of the regeneration check;
and `at` puts the cursor at the byte its argument names. The active keymaps
are the registry's (`Config.Registry.activeMaps`), so the `toggle` role's
key reaches the folds mode first in a buffer with foldable ranges. The
root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The text of the fold checks: eight rows of three bytes, `a0` to `e6`,
and an empty one; row `r` starts at `3 * r`. -/
def foldText : String :=
  "a0\nb1\nb2\nb3\nc4\nd5\ne6\n"

/-- A foldable range keyed `key` over the rows `first` to `last` of
`foldText`, folded or not. -/
def foldRows (key : String) (first last : Nat) (folded : Bool) : Foldable :=
  { start := 3 * first, stop := 3 * last + 2, key, text := s!"[{key}]", folded }

/-- The ranges of the buffer `sections`: `outer` over rows 1 to 3 and
`inner` over row 2, both folded, `open` over row 4, unfolded, and `shut`
over row 5, folded. -/
def foldRanges : Array Foldable :=
  #[foldRows "outer" 1 3 true, foldRows "inner" 2 2 true, foldRows "open" 4 4 false,
    foldRows "shut" 5 5 true]

/-- The mode `sections`, which fills `toggle` with `section-toggle`. -/
def foldSections : Mode :=
  { name := "sections", roles := [(Role.toggle, "section-toggle")] }

/-- The mode `self-toggle`, which fills `toggle` with `fold-toggle`
itself. -/
def foldSelfToggle : Mode :=
  { name := "self-toggle", roles := [(Role.toggle, Folds.toggleName)] }

/-- The text of the regeneration check before it regenerates: `a` at row 1,
`b` at row 3. -/
def foldTwoText : String :=
  "x\na1\ny\nb1\nz\n"

/-- The text of the regeneration check once regenerated: `b` at row 1, `a`
at row 3 and `c` at row 4. -/
def foldAgainText : String :=
  "new\nb1\nmid\na1\nc1\n"

/-- Makes the buffer `name` of `text` with `ranges` declared, shows it in the
call's window and sets its major mode `major`, when given. -/
def fillFolded (name text : String) (ranges : Array Foldable) (major : Option String)
    (call : Call) : EditorM Unit := do
  let .ok id ← createBuffer name text | return
  discard <| id.setFolds ranges
  let view := call.target.window.id
  discard <| view.show id
  if let some major := major then
    discard <| view.setMajorMode major

/-- The test package of the fold checks: the core's `Folds.setup`, and the
commands and the mode of the module docs. -/
def foldsTestPackage : Package :=
  { name := "folds-test"
    setup := do
      Folds.setup
      commandWith "fill" (fillFolded "sections" foldText foldRanges (some foldSections.name))
      commandWith "fill-bare" (fillFolded "bare" foldText foldRanges none)
      commandWith "fill-self" (fillFolded "self" foldText foldRanges (some foldSelfToggle.name))
      commandWith "fill-none" (fillFolded "none" foldText #[] none)
      commandWith "fill-two"
          (fillFolded "two" foldTwoText
            #[{ start := 2, stop := 4, key := "a", text := "[a]", folded := true },
              { start := 7, stop := 9, key := "b", text := "[b]", folded := false },
              { start := 10, stop := 11, key := "gone", text := "[gone]", folded := false }]
            none)
      commandWith "regenerate" fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          text.delete 0 (← text.byteLength)
          text.insert 0 foldAgainText
          discard <|
              id.setFolds
                #[{ start := 4, stop := 6, key := "b", text := "[b]", folded := false },
                  { start := 11, stop := 13, key := "a", text := "[a]", folded := true },
                  { start := 14, stop := 16, key := "c", text := "[c]", folded := true }]
      commandWith "section-toggle" fun _ => message "toggled"
      commandWith "at" fun call =>
          match call.arguments with
          | [.nat offset] => Jumps.placeCursor call.target.window.id offset
          | _ => pure ()
      defineMode foldSections
      defineMode foldSelfToggle }

/-- The driver of the fold checks over the test package's registry, on a
buffer that holds `foldText`; `none` if making the state was refused. -/
def foldDriver : Option TestDriver :=
  let registry := hostedRegistry #[foldsTestPackage]
  let keys := hostedKeys registry
  (Loop.Driver.over { keys with maps := registry.activeMaps TestScheme.scheme } (fun _ => none)
      (holding foldText #[⟨0, 0⟩]) editorModel).toOption

/-- `driver` once `name` has run with `arguments` (`hostedRan`). -/
def foldRan (driver : TestDriver) (name : String) (arguments : List Argument := []) : TestDriver :=
  hostedRan driver { command := name, arguments }

/-- `driver` once the `toggle` role's key has been pressed. -/
def foldToggled (driver : TestDriver) : TestDriver :=
  hostedSettled (fedTo driver (rolePresses Role.toggle)).1

/-- The fold checks' driver once `fill` (or `fill`'s `name`) has shown its
buffer and the cursor is at the byte `offset`. -/
def foldAt (offset : Nat) (fill : String := "fill") : Option TestDriver :=
  foldDriver.map fun driver => foldRan (foldRan driver fill) "at" [.nat offset]

/-- Whether each range of the buffer of view 0 of `driver` is folded, by
key, in its order. -/
def foldStates (driver : TestDriver) : Option (List (String × Bool)) := do
  let target ← driver.loop.state.target? ⟨0⟩
  return target.buffer.folds.toList.map fun range => (range.key, range.folded)

/-- The placeholder texts of the folds of view 0 in the last scene `driver`
published. -/
def sceneFoldTexts (driver : TestDriver) : Option (List String) :=
  driver.model.display.scenes.back?.bind fun scene =>
    (scene.views.find? (·.id == ⟨0⟩)).map (·.folds.toList.map (·.text))

/-- The content and the revision of the text of view 0's buffer in
`driver`. -/
def foldTextNow (driver : TestDriver) : Option (String × Nat) := do
  let target ← driver.loop.state.target? ⟨0⟩
  let read : TextM (String × Nat) := do
    return (← target.buffer.text.read, ← target.buffer.text.revision)
  (read.runModel driver.model.texts).1.toOption

/-- The head of the cursor of view 0 of `driver`. -/
def foldHead (driver : TestDriver) : Option Nat :=
  (selectionOf driver).bind fun selection => selection.ranges[0]?.map (·.head)

/-- The checks of `fold-toggle` (`Editor/Folds.lean`, "Toggling" and "Off
every foldable range"), on the fold checks' driver in the buffer
`sections`. -/
def foldToggleChecks : List Check :=
  [{  name :=
        "toggle on a folded range unfolds it, its placeholder gone from the next scene, and the buffer's text and revision stay as they were"
      run :=
        pure <|
          match foldAt 16 with
          | none => false
          | some driver =>
            let toggled := foldToggled driver
            (foldStates toggled).bind (·.lookup "shut") == some false &&
              sceneFoldTexts driver == some ["[outer]", "[shut]"] &&
              sceneFoldTexts toggled == some ["[outer]"] &&
              foldTextNow toggled == foldTextNow driver &&
              (foldTextNow driver).map (·.1) == some foldText },
    { name :=
        "toggle on an unfolded foldable range folds it and puts the cursor at its start, and toggle again unfolds it, the text and revision unchanged throughout"
      run :=
        pure <|
          match foldAt 13 with
          | none => false
          | some driver =>
            let folded := foldToggled driver
            let unfolded := foldToggled folded
            (foldStates folded).bind (·.lookup "open") == some true && foldHead folded == some 12 &&
              sceneFoldTexts folded == some ["[outer]", "[open]", "[shut]"] &&
              (foldStates unfolded).bind (·.lookup "open") == some false &&
              sceneFoldTexts unfolded == some ["[outer]", "[shut]"] &&
              foldTextNow folded == foldTextNow driver &&
              foldTextNow unfolded == foldTextNow driver },
    { name :=
        "on nested folded ranges toggle unfolds the outer first, showing the inner as a placeholder, and then the inner"
      run :=
        pure <|
          match foldAt 7 with
          | none => false
          | some driver =>
            let once := foldToggled driver
            let twice := foldToggled once
            (foldStates once).map (·.take 2) == some [("outer", false), ("inner", true)] &&
              sceneFoldTexts once == some ["[inner]", "[shut]"] &&
              (foldStates twice).map (·.take 2) == some [("outer", false), ("inner", false)] &&
              sceneFoldTexts twice == some ["[shut]"] },
    { name :=
        "off every foldable range toggle runs the command the buffer's own mode fills toggle with, and with none says there is no fold at the cursor"
      run :=
        pure <|
          (foldAt 0).map (fun driver => (foldToggled driver).loop.state.echo) == some "toggled" &&
            (foldAt 0 "fill-bare").map (fun driver => (foldToggled driver).loop.state.echo) ==
              some "fold-toggle: no fold at the cursor" &&
            (foldAt 0).bind (fun driver => foldStates (foldToggled driver)) ==
              some (foldRanges.toList.map fun range => (range.key, range.folded)) },
    { name :=
        "off every foldable range in a buffer whose own mode fills toggle with fold-toggle, toggle says there is no fold at the cursor, and does not run fold-toggle again"
      run :=
        pure <|
          let said := "fold-toggle: no fold at the cursor"
          match foldAt 0 "fill-self" with
          | none => false
          | some off =>
            match off.loop.state.target? ⟨0⟩ with
            | none => false
            | some target =>
              -- `fold-toggle` run by hand first, a command it runs inside
              -- itself recorded and not run: were it to run itself again,
              -- that fails here, where pressing the key would never come
              -- back. Only once it does not is the key pressed.
              match ranInside 100 off #[] (Folds.toggle { target }).run with
              | none => false
              | some (ran, toggled) =>
                if ran.isEmpty && toggled.loop.state.echo == said then
                  (foldToggled off).loop.state.echo == said &&
                    foldStates (foldToggled off) ==
                      some (foldRanges.toList.map fun range => (range.key, range.folded))
                else false }]

/-- The fold checks' driver once `fill` (or `fill`'s `name`) has shown its
buffer, the cursor is at the byte `offset` and each command of `names` has
run in turn. -/
def foldRanAt (offset : Nat) (names : List String) (fill : String := "fill") : Option TestDriver :=
  (foldAt offset fill).map fun driver => names.foldl foldRan driver

/-- Whether the range `key` of view 0's buffer in `driver` is folded. -/
def foldStateOf (driver : TestDriver) (key : String) : Option Bool :=
  (foldStates driver).bind (·.lookup key)

/-- The checks of `fold-open`, `fold-close`, `fold-open-all` and
`fold-close-all` (`Editor/Folds.lean`, "Opening and closing" and "Off every
foldable range"), on the fold checks' driver in the buffer `sections`,
`none` for the buffer with no foldable range. -/
def foldOpenCloseChecks : List Check :=
  [{  name :=
        "close on an unfolded range folds it and puts the cursor at its start, and open unfolds it with the cursor staying, the text and revision unchanged"
      run :=
        pure <|
          match foldAt 13, foldRanAt 13 [Folds.closeName],
            foldRanAt 13 [Folds.closeName, Folds.openName] with
          | some driver, some closed, some opened =>
            foldStateOf closed "open" == some true && foldHead closed == some 12 &&
              sceneFoldTexts closed == some ["[outer]", "[open]", "[shut]"] &&
              foldStateOf opened "open" == some false &&
              foldHead opened == some 12 &&
              sceneFoldTexts opened == some ["[outer]", "[shut]"] &&
              foldTextNow closed == foldTextNow driver &&
              foldTextNow opened == foldTextNow driver
          | _, _, _ => false },
    { name :=
        "on nested folded ranges open unfolds the outer, then the inner; close then folds the inner, then the outer, each putting the cursor at its start, and once the outer is folded close does nothing and says nothing"
      run :=
        pure <|
          let o := Folds.openName
          let c := Folds.closeName
          match foldRanAt 7 [o], foldRanAt 7 [o, o], foldRanAt 7 [o, o, c],
            foldRanAt 7 [o, o, c, c], foldRanAt 7 [o, o, c, c, c] with
          | some once, some twice, some inner, some outer, some again =>
            (foldStates once).map (·.take 2) == some [("outer", false), ("inner", true)] &&
              sceneFoldTexts once == some ["[inner]", "[shut]"] &&
              (foldStates twice).map (·.take 2) == some [("outer", false), ("inner", false)] &&
              sceneFoldTexts twice == some ["[shut]"] &&
              (foldStates inner).map (·.take 2) == some [("outer", false), ("inner", true)] &&
              foldHead inner == some 6 &&
              (foldStates outer).map (·.take 2) == some [("outer", true), ("inner", true)] &&
              foldHead outer == some 3 &&
              foldStates again == foldStates outer &&
              foldHead again == some 3 &&
              again.loop.state.echo == outer.loop.state.echo
          | _, _, _, _, _ => false },
    { name :=
        "a count is ignored: on nested folded ranges open and close given a count act once, as with none"
      run :=
        pure <|
          let counted (names : List String) :=
            (foldAt 7).map fun driver =>
              names.foldl (fun driver name => foldRan driver name [.nat 3]) driver
          let o := Folds.openName
          let c := Folds.closeName
          [[o], [o, o, c]].all fun names =>
            match counted names, foldRanAt 7 names with
            | some withCount, some without =>
              foldStates withCount == foldStates without && foldHead withCount == foldHead without
            | _, _ => false },
    { name := "open with the cursor on a byte inside a folded range unfolds it"
      run := pure <| ((foldRanAt 10 [Folds.openName]).bind (foldStateOf · "outer")) == some false },
    { name :=
        "open with every range at the cursor unfolded, and close with the outermost folded, change nothing and say nothing"
      run :=
        pure <|
          match foldAt 13, foldRanAt 13 [Folds.openName], foldAt 7,
            foldRanAt 7 [Folds.closeName] with
          | some at13, some opened, some at7, some closed =>
            foldStates opened == foldStates at13 && foldHead opened == some 13 &&
              opened.loop.state.echo == at13.loop.state.echo &&
              foldStates closed == foldStates at7 &&
              foldHead closed == some 7 &&
              closed.loop.state.echo == at7.loop.state.echo
          | _, _, _, _ => false },
    { name :=
        "off every foldable range open and close say there is no fold at the cursor and do not run the command the buffer's own mode fills toggle with"
      run :=
        pure <|
          let unchanged := some (foldRanges.toList.map fun range => (range.key, range.folded))
          match foldRanAt 0 [Folds.openName], foldRanAt 0 [Folds.closeName] with
          | some opened, some closed =>
            opened.loop.state.echo == "fold-open: no fold at the cursor" &&
              closed.loop.state.echo == "fold-close: no fold at the cursor" &&
              foldStates opened == unchanged &&
              foldStates closed == unchanged
          | _, _ => false },
    { name :=
        "close-all folds every range and puts the cursor at the start of the shown fold that holds it, the outermost, and leaves a cursor no fold holds where it is"
      run :=
        pure <|
          let allFolded := some (foldRanges.toList.map fun range => (range.key, true))
          match foldRanAt 13 [Folds.closeAllName], foldRanAt 19 [Folds.closeAllName],
            foldRanAt 7 [Folds.openAllName, Folds.closeAllName] with
          | some at13, some at19, some at7 =>
            foldStates at13 == allFolded && foldHead at13 == some 12 &&
              sceneFoldTexts at13 == some ["[outer]", "[open]", "[shut]"] &&
              foldStates at19 == allFolded &&
              foldHead at19 == some 19 &&
              foldStates at7 == allFolded &&
              foldHead at7 == some 3
          | _, _, _ => false },
    { name :=
        "open-all unfolds every range, no fold left in the scene, the cursor, text and revision unchanged"
      run :=
        pure <|
          match foldAt 7, foldRanAt 7 [Folds.openAllName] with
          | some driver, some opened =>
            foldStates opened == some (foldRanges.toList.map fun range => (range.key, false)) &&
              sceneFoldTexts opened == some [] &&
              foldHead opened == some 7 &&
              foldTextNow opened == foldTextNow driver
          | _, _ => false },
    { name :=
        "in a buffer with no foldable range open-all and close-all say there is no fold in the buffer, and open and close that there is no fold at the cursor"
      run :=
        pure <|
          let said (name : String) := (foldRanAt 4 [name] "fill-none").map (·.loop.state.echo)
          said Folds.openAllName == some "fold-open-all: no fold in the buffer" &&
            said Folds.closeAllName == some "fold-close-all: no fold in the buffer" &&
            said Folds.openName == some "fold-open: no fold at the cursor" &&
            said Folds.closeName == some "fold-close: no fold at the cursor" }]

/-- The checks of declaring a buffer's foldable ranges again
(`Editor/Fold.lean`, "Declaring again keeps the toggles"), on the fold
checks' driver: `a` declared folded and `b` unfolded, both toggled, then the
buffer regenerated with `a` and `b` at each other's rows, each declared as
at first, a new `c` declared folded, and `gone` no longer declared. -/
def foldRegenerateChecks : List Check :=
  [{  name :=
        "regenerating a buffer keeps the toggled state of each range whose key survives, a new key takes its declared state, a dropped key is gone, and the scene follows"
      run :=
        pure <|
          match foldAt 2 "fill-two" with
          | none => false
          | some driver =>
            let toggled := foldToggled (foldRan (foldToggled driver) "at" [.nat 7])
            let regenerated := foldRan toggled "regenerate"
            foldStates toggled == some [("a", false), ("b", true), ("gone", false)] &&
              foldStates regenerated == some [("b", true), ("a", false), ("c", true)] &&
              sceneFoldTexts regenerated == some ["[b]", "[c]"] &&
              (foldTextNow regenerated).map (·.1) == some foldAgainText }]

end ModelTest
