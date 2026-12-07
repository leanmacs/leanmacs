import ConfigTest.Check
import Editor.Config.Evaluate
import Editor.Evaluation.Contract

/-!
# Config tests: `Editor/Evaluation/Contract.lean`

The evaluation port's contract held of the real adapter over Lean's
elaborator (`Editor/Config/Evaluate.lean`): `evaluationContractChecks`,
with `evaluationSubject`. `model-test` holds the same properties of the
port's model. The root module `ConfigTest` runs them; its module doc says
what each shows.
-/

namespace ConfigTest

open Editor

/-- The text of a config root that declares `names`, each a `Nat`. -/
def declaring (names : Array String) : String :=
  "\n".intercalate (names.map fun name => s!"def {name} : Nat := 0").toList

/-- The real adapter as the subject of the port's contract. An input is
Lean: a definition is a `def` of a number, a use a `#check` of the name,
whose unknown name is an error at column 7, and a warning line a `sorry`;
a term of type `EditorM String` is `pure` of a string literal, ascribed.
An install elaborates a root declaring the names on the base the checks
share, with the real elaborator, and hands the adapter the root's
environment, as the host does at an install. -/
def evaluationSubject (context : Context) : Evaluation.Contract.Subject :=
  {
    make := do
      let real ← Config.Evaluate.Real.new
      return { handler := real.handler,
               install := fun generation names => do
                 let base ← context.elaborator.base none #[]
                 let elaborated ←
                   context.elaborator.root base #[]
                       { module := Config.rootModule, path := "init.lean", text := declaring names }
                 match elaborated.handle with
                 | some (.root environment) =>
                   real.install generation environment
                 | _ =>
                   throw (IO.userError s!"the root declaring {names} did not elaborate") },
    write := fun lines =>
      "\n".intercalate
        (lines.map fun line =>
            match line with
            | .define name => s!"def {name} : Nat := 0"
            | .use name => s!"#check {name}"
            | .warn => "example : Nat := sorry").toList,
    term := fun text => s!"(pure \"{text}\" : Editor.EditorM String)", useColumn := 7 }

/-- The evaluation port's contract (`Editor/Evaluation/Contract.lean`) held
of the real adapter (`evaluationSubject`): each property as a check. -/
def evaluationContractChecks (context : Context) : List Check :=
  (Evaluation.Contract.properties (evaluationSubject context)).map fun property =>
    { name := s!"the real evaluation adapter: {property.name}", run := property.holds }

end ConfigTest
