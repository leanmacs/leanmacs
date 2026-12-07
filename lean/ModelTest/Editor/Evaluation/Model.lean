import Editor.Command.Model
import Editor.Evaluation
import Editor.Evaluation.Model
import Editor.Test.Models
import ModelTest.Check

/-!
# Model tests: `Editor/Evaluation/Model.lean`

The model tests of `Editor/Evaluation/Model.lean`: `evaluationModelChecks`,
the model's own language and its slots. The root module `ModelTest` runs
them; its module doc says what each shows. The properties the model shares
with the real adapter are the port's contract
(`ModelTest.evaluationContractChecks`).
-/

namespace ModelTest

open Editor

/-- The model with the config of generation 2 that declares `fromConfig`
installed. -/
def evaluationInstalled : EvaluationModel :=
  EvaluationModel.installed 2 #["fromConfig"] {}

/-- A start on `model`'s slot and the model after it, or none if refused. -/
def evaluationStart (model : EvaluationModel) : Option (Evaluation.Started × EvaluationModel) :=
  match model.handle .start with
  | (.ok started, after) => some (started, after)
  | (.error _, _) => none

/-- The run of `input` on `slot` of `model`: its outcome and the model after
it, or the refusal. -/
def evaluationRun (model : EvaluationModel) (slot : Evaluation.Slot) (input : String) :
    Except String (Evaluation.Outcome × EvaluationModel) :=
  match model.handle (.run slot input) with
  | (.ok outcome, after) => .ok (outcome, after)
  | (.error reason, _) => .error reason

/-- The messages of `outcome` as plain data: severity, line, column, text. -/
def messagesOf (outcome : Evaluation.Outcome) : Array (Evaluation.Severity × Nat × Nat × String) :=
  outcome.messages.map fun message => (message.severity, message.line, message.column, message.text)

/-- What `program` prints when run on the editor's models, or the refusal. -/
def printedOnModels (program : EditorM (Option String)) : TextError ⊕ Option String :=
  Test.replied (program.runModel Test.editorModel).1

/-- The model tests of the evaluation port's model. -/
def evaluationModelChecks : List Check :=
  [{  name :=
        "before an install the generation is 0 and a start is refused for want of an environment; an install sets the generation"
      run :=
        pure <|
          let empty : EvaluationModel := {}
          Test.replied (empty.handle .generation).1 == .inr 0 &&
            (match (empty.handle .start).1 with
            | .error reason => reason == Evaluation.noEnvironment
            | .ok _ => false) &&
            Test.replied (evaluationInstalled.handle .generation).1 == .inr 2 },
    { name :=
        "a start after an install holds the config's names and its generation, each start on a slot of its own"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (first, model) =>
            match evaluationStart model, evaluationRun model first.slot "use fromConfig" with
            | some (second, _), .ok (outcome, _) =>
              first.generation == 2 && second.slot != first.slot && outcome.messages.isEmpty
            | _, _ => false },
    { name :=
        "a run never changes the slot it is handed: a definition is visible on its after slot and not on the slot it ran on"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (started, model) =>
            match evaluationRun model started.slot "define made" with
            | .error _ => false
            | .ok (defined, model) =>
              match evaluationRun model defined.after "use made",
                evaluationRun model started.slot "use made" with
              | .ok (onAfter, _), .ok (onSlot, _) =>
                defined.after != started.slot && onAfter.messages.isEmpty && onSlot.failed
              | _, _ => false },
    { name :=
        "the model's lines say their messages at the input's own line and column: print is information at column 0, warn a warning, and a use of an unknown name an error at the name's column"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (started, model) =>
            match evaluationRun model started.slot "print hello\nwarn careful\nuse nothing" with
            | .ok (outcome, _) =>
              messagesOf outcome ==
                #[(.information, 1, 0, "hello"), (.warning, 2, 0, "careful"),
                  (.error, 3, 4, "unknown identifier 'nothing'")]
            | .error _ => false },
    { name :=
        "an editor term gives a program and leaves the environment as it was, and a command gives none: editor text prints its text, editor unit nothing, editor refused is refused"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (started, model) =>
            match evaluationRun model started.slot "editor notes.txt",
              evaluationRun model started.slot "editor unit",
              evaluationRun model started.slot "editor refused",
              evaluationRun model started.slot "define plain" with
            | .ok (text, _), .ok (unit, _), .ok (refused, _), .ok (plain, _) =>
              (text.program.map printedOnModels) == some (.inr (some "notes.txt")) &&
                (unit.program.map printedOnModels) == some (.inr none) &&
                (refused.program.map fun program => (printedOnModels program).isRight) ==
                  some false &&
                plain.program.isNone &&
                text.messages.isEmpty
            | _, _, _, _ => false },
    { name :=
        "a released slot is refused by a run and by a release, naming its number, and the model holds it no more"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (started, model) =>
            let (released, model) := model.handle (.release started.slot)
            let (again, model) := model.handle (.release started.slot)
            Test.replied released == .inr () &&
              Test.replied again == .inl (Evaluation.noSlot started.slot) &&
              (match evaluationRun model started.slot "define x" with
              | .error reason => reason == Evaluation.noSlot started.slot
              | .ok _ => false) &&
              model.held.isEmpty },
    { name :=
        "an install leaves the slots started before it alone: a slot of the old config still sees its names, a new start sees the new config's"
      run :=
        pure <|
          match evaluationStart evaluationInstalled with
          | none => false
          | some (old, model) =>
            let model := model.installed 3 #["fromNew"]
            match evaluationStart model with
            | none => false
            | some (new, model) =>
              match evaluationRun model old.slot "use fromConfig",
                evaluationRun model new.slot "use fromConfig",
                evaluationRun model new.slot "use fromNew" with
              | .ok (oldSees, _), .ok (newMisses, _), .ok (newSees, _) =>
                new.generation == 3 && old.generation == 2 && oldSees.messages.isEmpty &&
                  newMisses.failed &&
                  newSees.messages.isEmpty
              | _, _, _ => false }]

end ModelTest
