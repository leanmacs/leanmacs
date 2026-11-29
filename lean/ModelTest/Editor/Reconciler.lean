import Editor.Api
import Editor.Extension
import Editor.Package
import Editor.Reconciler
import Editor.Test.Hosted
import Editor.Test.Keys
import ModelTest.Check

/-!
# Model tests: `Editor/Reconciler.lean`

The model tests of `Editor/Reconciler.lean` and of the loop's run of it
(`Editor/Loop.lean`, "Reconcilers from packages"): `reconcilerChecks`, on
the loop's driver over packages installed as a host installs them
(`hostedDriver`). The root module `ModelTest` runs them; its module doc
says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The job the counting reconciler starts. -/
def reconciledJob : String :=
  "reconciled-job"

/-- The job the command `own-start` starts, the step's own. -/
def ownJob : String :=
  "own-job"

/-- The checks' base package: the two jobs, which do nothing, and the
command `own-start`, which starts `own-job`. -/
def reconcilerBase : Package :=
  { name := "reconciler-base"
    setup := do
      workJob reconciledJob fun _ => Work.of (fun _ => pure ()) fun _ => pure ()
      workJob ownJob fun _ => Work.of (fun _ => pure ()) fun _ => pure ()
      command "own-start" (discard <| startJob ownJob) }

/-- The number buffer 0 keeps under `name`, 0 when it keeps none. -/
def localNat (name : String) : EditorM Nat := do
  match (← editorState).value? ⟨0⟩ name with
  | some (.nat count) =>
    return count
  | _ =>
    return 0

/-- A package whose reconciler `counter` counts its runs in buffer 0's
value `runs`, keeps the text buffer 0 holds then in its value `seen`, starts
`reconciled-job` under the key `reconciled <runs>` and cancels the key
`old <runs>`. -/
def counting : Package :=
  { name := "counting"
    setup :=
      Extension.add
        ({  name := "counter"
            reconcile := do
              let runs := (← localNat "runs") + 1
              discard <| BufferId.setValue ⟨0⟩ "runs" (.nat runs)
              let some buffer := (← editorState).buffer? ⟨0⟩ | return
              discard <| BufferId.setValue ⟨0⟩ "seen" (.str (← buffer.text.read))
              discard <| startJob reconciledJob (key := some s!"reconciled {runs}")
              cancelJob s!"old {runs}" } :
          Reconciler) }

/-- A package whose reconciler `refusing` keeps a value, starts a job, and
is then refused by the text store. -/
def refusing : Package :=
  { name := "refusing"
    setup :=
      Extension.add
        ({  name := "refusing"
            reconcile := do
              discard <| BufferId.setValue ⟨0⟩ "refused-ran" (.bool true)
              discard <| startJob reconciledJob (key := some "refused")
              discard <| (⟨999⟩ : TextId).read } :
          Reconciler) }

/-- A package whose reconciler `after` keeps a value. -/
def afterRefusing : Package :=
  { name := "after"
    setup :=
      Extension.add
        ({  name := "after"
            reconcile := discard <| BufferId.setValue ⟨0⟩ "after-ran" (.bool true) } : Reconciler) }

/-- A package whose reconciler `saying` says `reconciled <runs>`, the
counting reconciler's count, in the echo area. -/
def saying : Package :=
  { name := "saying"
    setup :=
      Extension.add
        ({  name := "saying"
            reconcile := do
              message s!"reconciled {← localNat "runs"}" } :
          Reconciler) }

/-- A driver over `packages`, after the base package, with `C-c a` bound
to `own-start`. -/
def reconcilerDriver (packages : Array Package) : Option TestDriver :=
  hostedDriver (#[reconcilerBase] ++ packages) [("C-c a", invoke "own-start")]

/-- The value buffer 0 of `driver`'s state keeps under `name`. -/
def driverLocal (driver : TestDriver) (name : String) : Option Value :=
  driver.loop.state.value? ⟨0⟩ name

/-- The checks of the reconcilers from packages (`Editor/Reconciler.lean`,
and `Editor/Loop.lean`, "Reconcilers from packages"). -/
def reconcilerChecks : List Check :=
  [{  name :=
        "a package's reconciler runs once after each publish, and sees the state the step left"
      run :=
        pure <|
          match reconcilerDriver #[counting] with
          | none => false
          | some driver =>
            let (driver, steps) := fedTo driver [.commit "ab", .commit "c"]
            steps.all (·.isSome) && driverLocal driver "runs" == some (.nat 2) &&
              driverLocal driver "seen" == some (.str "abc") &&
              driverText driver == some "abc" },
    { name :=
        "a job a reconciler starts is in the step's starts after the step's own, and a key it cancels in the step's cancels"
      run :=
        pure <|
          match reconcilerDriver #[counting] with
          | none => false
          | some driver =>
            let (_, steps) := fedTo driver (presses "C-c a")
            match steps.back? with
            | some (some step) =>
              step.starts.map (fun start => (start.name, start.key)) ==
                  #[(ownJob, none), (reconciledJob, some "reconciled 2")] &&
                step.cancels == #["old 2"]
            | _ => false },
    { name :=
        "a refused reconciler is rolled back alone, its job not started, the next still runs, and the echo area says so after its name"
      run :=
        pure <|
          match reconcilerDriver #[refusing, afterRefusing] with
          | none => false
          | some driver =>
            let (driver, steps) := fedTo driver [.commit "a"]
            let starts := (steps.back?.join.map (·.starts.map (·.name))).getD #[reconciledJob]
            driverLocal driver "refused-ran" == none &&
              driverLocal driver "after-ran" == some (.bool true) &&
              driver.loop.state.echo.startsWith "reconcile refusing: refused: " &&
              starts.isEmpty },
    { name :=
        "what a reconciler changed is in the loop's state after the step, and in the next scene, not the step's own"
      run :=
        pure <|
          match reconcilerDriver #[counting, saying] with
          | none => false
          | some driver =>
            let (first, _) := fedTo driver [.commit "a"]
            let (second, _) := fedTo first [.focus true]
            first.loop.state.echo == "reconciled 1" && echoOf first == some "" &&
              echoOf second == some "reconciled 1" &&
              second.loop.state.echo == "reconciled 2" },
    { name :=
        "with no reconciler registered, a step's starts and cancels are its own and the echo area is as the step left it"
      run :=
        pure <|
          match reconcilerDriver #[] with
          | none => false
          | some driver =>
            let (driver, steps) := fedTo driver (presses "C-c a" ++ [.commit "a"])
            let starts := steps.flatMap fun step => ((step.map (·.starts)).getD #[]).map (·.name)
            let cancels := steps.flatMap fun step => (step.map (·.cancels)).getD #[]
            starts == #[ownJob] && cancels.isEmpty && driver.loop.state.echo == "" &&
              echoOf driver == some "" &&
              driverLocal driver "runs" == none }]

end ModelTest
