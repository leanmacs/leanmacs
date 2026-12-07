import Editor.Evaluation
import Editor.Evaluation.Contract
import Editor.Evaluation.Model
import ModelTest.Check

/-!
# Model tests: `Editor/Evaluation/Contract.lean`

The evaluation port's contract held of its model
(`Editor/Evaluation/Model.lean`): `evaluationContractChecks`, with
`evaluationModelSubject`. `config-test` holds the same properties of the
real adapter over Lean's elaborator. The root module `ModelTest` runs them;
its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The evaluation model as the subject of the port's contract: each
property's adapter a model of its own behind a reference, an install the
model's, an input its own lines, and a term `editor <text>`. -/
def evaluationModelSubject : Evaluation.Contract.Subject :=
  {
    make := do
      let cell ← IO.mkRef ({} : EvaluationModel)
      return { handler := EvaluationModel.handlerOver cell,
               install := fun generation names => cell.modify (·.installed generation names) },
    write := fun lines =>
      "\n".intercalate
        (lines.map fun line =>
            match line with
            | .define name => s!"define {name}"
            | .use name => s!"use {name}"
            | .warn => "warn careful").toList,
    term := fun text => s!"editor {text}", useColumn := 4 }

/-- The evaluation port's contract (`Editor/Evaluation/Contract.lean`) held
of its model (`evaluationModelSubject`): each property as a check. -/
def evaluationContractChecks : List Check :=
  (Evaluation.Contract.properties evaluationModelSubject).map fun property =>
    { name := s!"the evaluation model: {property.name}", run := property.holds }

end ModelTest
