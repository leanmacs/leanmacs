import Editor.Api
import Editor.BeforeScene
import Editor.Extension
import Editor.Package
import Editor.Test.Hosted
import Editor.Test.Keys
import ModelTest.Check

/-!
# Model tests: `Editor/BeforeScene.lean`

The model tests of `Editor/BeforeScene.lean` and of the loop's run of it
(`Editor/Loop.lean`, "Before the scene"): `beforeSceneChecks`, on the
loop's driver over packages installed as a host installs them
(`hostedDriver`). The root module `ModelTest` runs them; its module doc
says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The job the settling value starts. -/
def settledJob : String :=
  "settled-job"

/-- The job the command `step-start` starts, the step's own. -/
def stepJob : String :=
  "step-job"

/-- The checks' base package: the two jobs, which do nothing; the command
`step-start`, which starts `step-job`; and the command `step-say`, which
says `the step's own`. -/
def beforeSceneBase : Package :=
  { name := "before-scene-base"
    setup := do
      workJob settledJob fun _ => Work.of (fun _ => pure ()) fun _ => pure ()
      workJob stepJob fun _ => Work.of (fun _ => pure ()) fun _ => pure ()
      command "step-start" (discard <| startJob stepJob)
      command "step-say" (message "the step's own") }

/-- The number buffer 0 keeps under `name`, 0 when it keeps none. -/
def settledCount (name : String) : EditorM Nat := do
  match (← editorState).value? ⟨0⟩ name with
  | some (.nat count) =>
    return count
  | _ =>
    return 0

/-- A package whose value `settler` counts its runs in buffer 0's value
`settles`, keeps the echo area's text and buffer 0's text as it found them
in its values `echo-seen` and `text-seen`, says `settled <runs>`, starts
`settled-job` under the key `settled <runs>` and cancels the key
`old <runs>`. -/
def settling : Package :=
  { name := "settling"
    setup :=
      Extension.add
        ({  name := "settler"
            settle := do
              let runs := (← settledCount "settles") + 1
              let state ← editorState
              discard <| BufferId.setValue ⟨0⟩ "settles" (.nat runs)
              discard <| BufferId.setValue ⟨0⟩ "echo-seen" (.str state.echo)
              let some buffer := state.buffer? ⟨0⟩ | return
              discard <| BufferId.setValue ⟨0⟩ "text-seen" (.str (← buffer.text.read))
              message s!"settled {runs}"
              discard <| startJob settledJob (key := some s!"settled {runs}")
              cancelJob s!"old {runs}" } :
          BeforeScene) }

/-- A package whose value `refusing` keeps a value, starts a job, and is
then refused by the text store. -/
def refusingSettle : Package :=
  { name := "refusing"
    setup :=
      Extension.add
        ({  name := "refusing"
            settle := do
              discard <| BufferId.setValue ⟨0⟩ "refused-ran" (.bool true)
              discard <| startJob settledJob (key := some "refused")
              discard <| (⟨999⟩ : TextId).read } :
          BeforeScene) }

/-- A package whose value `after` keeps a value. -/
def afterSettle : Package :=
  { name := "after"
    setup :=
      Extension.add
        ({  name := "after"
            settle := discard <| BufferId.setValue ⟨0⟩ "after-ran" (.bool true) } : BeforeScene) }

/-- A driver over `packages`, after the base package, with `C-c a` bound
to `step-start` and `C-c s` to `step-say`. -/
def beforeSceneDriver (packages : Array Package) : Option TestDriver :=
  hostedDriver (#[beforeSceneBase] ++ packages)
    [("C-c a", invoke "step-start"), ("C-c s", invoke "step-say")]

/-- The value buffer 0 of `driver`'s state keeps under `name`. -/
def settledLocal (driver : TestDriver) (name : String) : Option Value :=
  driver.loop.state.value? ⟨0⟩ name

/-- The checks of the values the loop runs before each scene
(`Editor/BeforeScene.lean`, and `Editor/Loop.lean`, "Before the scene"). -/
def beforeSceneChecks : List Check :=
  [{  name :=
        "what a value before the scene says and changes is in the scene of the same step, and it sees the text and the echo area the step's command left"
      run :=
        pure <|
          match beforeSceneDriver #[settling] with
          | none => false
          | some driver =>
            let (typed, _) := fedTo driver [.commit "ab"]
            let (said, _) := fedTo typed (presses "C-c s")
            echoOf typed == some "settled 1" &&
              settledLocal typed "text-seen" == some (.str "ab") &&
              settledLocal said "echo-seen" == some (.str "the step's own") &&
              echoOf said == some "settled 3" },
    { name := "a value before the scene runs once at each publish, a key release's step included"
      run :=
        pure <|
          match beforeSceneDriver #[settling] with
          | none => false
          | some driver =>
            let key : Key := { logical := .character "x", physical := .code "KeyX" }
            let (driver, steps) := fedTo driver [.commit "a", .key key true "", .key key false ""]
            steps.all (·.isSome) && settledLocal driver "settles" == some (.nat 3) },
    { name :=
        "a refused value before the scene is rolled back alone, its job not started, the next still runs, and the step's scene says so after its name"
      run :=
        pure <|
          match beforeSceneDriver #[refusingSettle, afterSettle] with
          | none => false
          | some driver =>
            let (driver, steps) := fedTo driver [.commit "a"]
            let starts := (steps.back?.join.map (·.starts.map (·.name))).getD #[settledJob]
            settledLocal driver "refused-ran" == none &&
              settledLocal driver "after-ran" == some (.bool true) &&
              (echoOf driver).any (·.startsWith "before-scene refusing: refused: ") &&
              starts.isEmpty },
    { name :=
        "a job a value before the scene starts is in the step's starts after the step's own, and a key it cancels in the step's cancels"
      run :=
        pure <|
          match beforeSceneDriver #[settling] with
          | none => false
          | some driver =>
            let (_, steps) := fedTo driver (presses "C-c a")
            match steps.back? with
            | some (some step) =>
              step.starts.map (fun start => (start.name, start.key)) ==
                  #[(stepJob, none), (settledJob, some "settled 2")] &&
                step.cancels == #["old 2"]
            | _ => false },
    { name :=
        "with no value before the scene registered, a step's starts, cancels and scene are its own"
      run :=
        pure <|
          match beforeSceneDriver #[] with
          | none => false
          | some driver =>
            let (driver, steps) := fedTo driver (presses "C-c a" ++ [.commit "a"])
            let starts := steps.flatMap fun step => ((step.map (·.starts)).getD #[]).map (·.name)
            let cancels := steps.flatMap fun step => (step.map (·.cancels)).getD #[]
            starts == #[stepJob] && cancels.isEmpty && driver.loop.state.echo == "" &&
              echoOf driver == some "" &&
              settledLocal driver "settles" == none }]

end ModelTest
