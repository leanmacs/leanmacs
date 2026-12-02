import Editor.Command.Call
import Editor.Invocation
import Editor.Test.Driver
import Workspace.OpenIn
import WorkspaceTest.Check
import WorkspaceTest.Support.FindFile

/-!
# Model tests: `Workspace/OpenIn.lean`

The model tests of `Workspace/OpenIn.lean`: `openInChecks`. The test
driver's root, `WorkspaceTest/Model.lean`, runs them; its module doc says
what each shows.
-/

namespace WorkspaceTest

open Editor
open Editor.Test
open Editor.Workspace

namespace OpenInTest

/-- The name of the checks' command that makes a place: its arguments are
a placement's word and the label. -/
def placeName : String :=
  "place"

/-- The commands of the checks: the finder checks', and `place`, which runs
`OpenIn.place` from the window it is called in. -/
def commands : List (String × Dispatched) :=
  FindFileTest.commands ++
    [(placeName, fun call => do
        let .str word :: .str label :: _ := call.arguments | throw .badRange
        let some openIn := OpenIn.ofWord? word | throw .badRange
        discard <| openIn.place call.target.window.id label
        return none)]

/-- The finder checks' driver with `commands`, `/m/src/a.txt` open in view 0
and the frame's layout `layout`. -/
def placeDriver (layout : Layout := Layout.default) : Option TestDriver :=
  (FindFileTest.driver (commands := commands)).map fun driver =>
    let driver :=
      { driver with
        loop :=
          { driver.loop with
            state :=
              { driver.loop.state with
                frame :=
                  { driver.loop.state.frame with
                    toTab := { driver.loop.state.frame.toTab with layout } } } } }
    FindFileTest.drainedAfter driver "C-o m"

/-- `driver` once `place` has run with `openIn` and `label`, and drained. -/
def placed (driver : TestDriver) (openIn : OpenIn) (label : String := "m") : TestDriver :=
  FindFileTest.drained
    (driver.stepped
        (driver.loop.invoke driver.handed
          { command := placeName, arguments := [.str openIn.word, .str label] })).1

/-- The name of the buffer the window of `view` shows in `driver`. -/
def shownIn (driver : TestDriver) (view : ViewId) : Option String :=
  (showing driver view).map (·.buffer.name)

end OpenInTest

open OpenInTest in
/-- The checks of where a switched-to project's file opens
(`Workspace/OpenIn.lean`): pure, the words and arguments; then `place` on
the finder checks' driver, from a window showing `a.txt`. -/
def openInChecks : List Check :=
  [{  name :=
        "every placement's word names it, the arguments of none are here, a word that names none and an argument that is no text are no placement, and the words read here, tab, split or split-vertically"
      run :=
        pure <|
          OpenIn.all.all (fun openIn => OpenIn.ofWord? openIn.word == some openIn) &&
            OpenIn.all.all (fun openIn => OpenIn.ofArguments? openIn.arguments == some openIn) &&
            OpenIn.ofArguments? [] == some .here &&
            OpenIn.ofArguments? [.str "sideways"] == none &&
            OpenIn.ofArguments? [.nat 1] == none &&
            OpenIn.words == "here, tab, split or split-vertically" &&
            OpenIn.badPlacement "c" [.str "sideways"] ==
              "c: sideways is no placement: here, tab, split or split-vertically" },
    { name := "here makes nothing: the tabs, the windows and the focus are as they were"
      run :=
        pure <|
          match placeDriver with
          | none => false
          | some driver =>
            let made := placed driver .here
            made.loop.state.frame.tabs == driver.loop.state.frame.tabs &&
              made.loop.state.frame.focused == driver.loop.state.frame.focused },
    { name :=
        "tab opens one tab after the asking window's, in view and focused, named the label, its window on the asking buffer, the first tab's window, buffer and name unchanged"
      run := do
        let some driver := placeDriver | return false
        let made := placed driver .tab "beta@beta"
        let before := driver.loop.state.frame
        let after := made.loop.state.frame
        let focused := after.focused
        saw
            (after.tabs.size == 2 && after.tabIndex == 1 &&
              (after.tabs[1]?.map (·.name)) == some (some "beta@beta") &&
              (after.tabs[1]?.map (·.windows)) == some #[focused] &&
              after.tabOf? focused == some 1 &&
              shownIn made focused == some "a.txt" &&
              (after.tabs[0]?.map (·.windows)) == some before.windows &&
              (after.tabs[0]?.map (·.name)) == some before.name &&
              shownIn made ⟨0⟩ == some "a.txt")
            s!"tabs={repr after.tabs} index={after.tabIndex} focused={repr focused}" },
    { name :=
        "split, under manual splits, adds one window above the asking one, on the rows, focused and on the asking buffer; the asking window still shows it"
      run := do
        let some driver := placeDriver Layout.manual | return false
        let made := placed driver .split
        let after := made.loop.state.frame
        saw
            (after.tabs.size == 1 && after.windows.size == 2 && after.windows[1]? == some ⟨0⟩ &&
              after.windows[0]? == some after.focused &&
              after.focused != ⟨0⟩ &&
              after.layout == .splits (.split .rows 1 1 .tile .tile) &&
              shownIn made after.focused == some "a.txt" &&
              shownIn made ⟨0⟩ == some "a.txt")
            s!"windows={repr after.windows} focused={repr after.focused} layout={repr after.layout}" },
    { name :=
        "split-vertically, under manual splits, adds one window left of the asking one, on the columns, focused; the asking window still shows its buffer"
      run := do
        let some driver := placeDriver Layout.manual | return false
        let made := placed driver .splitVertically
        let after := made.loop.state.frame
        saw
            (after.tabs.size == 1 && after.windows.size == 2 && after.windows[1]? == some ⟨0⟩ &&
              after.windows[0]? == some after.focused &&
              after.focused != ⟨0⟩ &&
              after.layout == .splits (.split .columns 1 1 .tile .tile) &&
              shownIn made ⟨0⟩ == some "a.txt")
            s!"windows={repr after.windows} focused={repr after.focused} layout={repr after.layout}" }]

end WorkspaceTest
