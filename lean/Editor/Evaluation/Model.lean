import Editor.Evaluation

/-!
# The model of the evaluation port

The evaluation port (`Editor/Evaluation.lean`) as pure data: the generation
and the names of the config in force, and the slots, each the names its
environment declares. The job model answers the port with it
(`JobModel.evaluation`), and `handlerOver` answers it from a reference for
a job runner's tests and a package's pure driver.

It reads a language of its own, one line a declaration or a message, so a
test writes an input with no Lean in it:

- `define x` declares `x`.
- `use x` is an error, `unknown identifier 'x'`, at the name's column (4),
  unless `x` is declared.
- `print s` is information `s` at column 0, as `#eval` output is.
- `warn s` is a warning `s` at column 0.
- A line it does not read is an error at column 0.
- An input that is one line `editor <rest>` is a term of type `EditorM α`:
  it says nothing, its after slot holds the slot's names unchanged, and its
  program prints `<rest>`, nothing for `editor unit`, and is refused
  (`TextError.noSuchText`) for `editor refused`.

Every other input is commands: its after slot holds the slot's names and
each `define`, whatever its messages say, as Lean's environment after a
command that failed holds what came before it. Whether to keep it is the
caller's decision.

An install (`installed`) sets the generation and the names of the config in
force; the slots started before it keep theirs.
-/

namespace Editor

/-- The model of the evaluation port. -/
structure EvaluationModel where
  /-- The generation of the config in force: 0 before any install. -/
  generation : Nat := 0
  /-- The names the environment of the config in force declares; none
  before the host has handed one. -/
  environment : Option (Array String) := none
  /-- The slots held, each with the names its environment declares, in the
  order they were made. -/
  slots : Array (Evaluation.Slot × Array String) := #[]
  /-- The number the next slot is made with. -/
  next : Nat := 0
  deriving DecidableEq, Repr, Inhabited

namespace EvaluationModel

/-- `model` with the config of `generation` that declares `names` in
force. The slots it held keep their names. -/
def installed (generation : Nat) (names : Array String) (model : EvaluationModel) :
    EvaluationModel :=
  { model with
    generation, environment := some names }

/-- The slots `model` holds. -/
def held (model : EvaluationModel) : Array Evaluation.Slot :=
  model.slots.map (·.1)

/-- The names the slot `slot` declares, if `model` holds it. -/
def namesOf? (model : EvaluationModel) (slot : Evaluation.Slot) : Option (Array String) :=
  (model.slots.find? (·.1 == slot)).map (·.2)

/-- `model` holding a fresh slot over `names`, and that slot. -/
def make (model : EvaluationModel) (names : Array String) : Evaluation.Slot × EvaluationModel :=
  let slot : Evaluation.Slot := { number := model.next }
  (slot,
    { model with
      slots := model.slots.push (slot, names), next := model.next + 1 })

/-- The program of the term `editor <rest>`. -/
def termProgram (rest : String) : EditorM (Option String) :=
  match rest with
  | "unit" => pure none
  | "refused" => throw .noSuchText
  | text => pure (some text)

/-- The messages of the commands `input` over `names`, and the names after
it. -/
def commands (names : Array String) (input : String) : Array Evaluation.Message × Array String :=
  ((input.splitOn "\n").zipIdx).foldl
    (fun (messages, names) (text, index) =>
      let line := index + 1
      match text.splitOn " " with
      | ["define", name] => (messages, names.push name)
      | ["use", name] =>
        if names.contains name then (messages, names)
        else
          (messages.push
              { severity := .error, line, column := 4, text := s!"unknown identifier '{name}'" },
            names)
      | "print" :: words =>
        (messages.push
            { severity := .information, line, column := 0, text := " ".intercalate words },
          names)
      | "warn" :: words =>
        (messages.push { severity := .warning, line, column := 0, text := " ".intercalate words },
          names)
      | [""] => (messages, names)
      | _ =>
        (messages.push
            { severity := .error, line, column := 0, text := s!"unexpected line: {text}" },
          names))
    (#[], names)

/-- The model's answer to `request`, and the model after it. -/
def handle : (request : EvaluationRequest) → EvaluationModel → request.Reply × EvaluationModel
  | .generation, model => (.ok model.generation, model)
  | .start, model =>
    match model.environment with
    | none => (.error Evaluation.noEnvironment, model)
    | some names =>
      let (slot, model) := model.make names
      (.ok { slot, generation := model.generation }, model)
  | .run slot input, model =>
    match model.namesOf? slot with
    | none => (.error (Evaluation.noSlot slot), model)
    | some names =>
      match (input.splitOn "\n"), input.dropPrefix? "editor " with
      | [_], some rest =>
        let (after, model) := model.make names
        (.ok { messages := #[], after, program := some (termProgram rest.toString) }, model)
      | _, _ =>
        let (messages, names) := commands names input
        let (after, model) := model.make names
        (.ok { messages, after }, model)
  | .release slot, model =>
    if model.held.contains slot then
      (.ok (), { model with slots := model.slots.filter (·.1 != slot) })
    else (.error (Evaluation.noSlot slot), model)

/-- A handler that answers from the model `cell` holds, changing it as the
model does: the fake a job runner's tests and a package's pure driver give
their `evaluation` service. -/
def handlerOver (cell : IO.Ref EvaluationModel) : EvaluationHandler := fun request =>
  cell.modifyGet (handle request)

end EvaluationModel

end Editor
