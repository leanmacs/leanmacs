import Editor.Command

/-!
# The evaluation port

What a job may ask of Lean's elaborator on the environment of the config in
force: the base, the modules config imported and the root's declarations.
A REPL session (`packages/repl-lean-editor`) holds an environment of its
own here and elaborates each input on it (`docs/design/repl.md`).

- **Environments are held by slot.** A slot (`Evaluation.Slot`) is a
  number the adapter keeps one environment under, so every request is
  plain data and an environment never crosses the port. `start` makes a
  slot holding the environment of the config in force, with the config's
  generation (`Evaluation.Started`); `run` elaborates an input on a slot and
  answers a fresh slot holding the environment after it, never changing the
  slot it was handed; `release` lets a slot go. A request that names a
  released or unknown slot is refused `no slot <n>` (`Evaluation.noSlot`).
- **Being told of reloads is a generation.** `generation` reads the
  generation of the config in force (`Registry.generation`), 0 before any
  install, and each start says the generation its environment is of, so a
  caller that compares the two at each input sees a reload.
- **An input's outcome** (`Evaluation.Outcome`): Lean's messages at the
  input's own line (from 1) and column (from 0, in characters), the slot
  after it, and, for an input that is a term of type `EditorM α`, the
  program that prints its value, to run on the editor thread
  (`Evaluation.Outcome.program`). A job hands such a program to the editor
  thread as its result, which a post cannot carry.
- **It is reached from a job, never a command.** Elaborating may take as
  long as Lean takes, so the port is a job service (`JobRequest.evaluation`,
  `Editor/Job.lean`), answered on the job's own thread, as the URL opener
  is.
- **A refusal is a value.** Every reply is an `Except String`; what the
  service that answers it throws is a refusal too
  (`EvaluationRequest.thrown`).
- **Only a host over the real elaborator has it** (`Editor/Config/Evaluate.lean`,
  which the config elaborator's environment is handed to at each install).
  Every other runner has `Evaluation.absent`, which refuses every request
  (`Evaluation.absentReason`).

This module is plain Lean: it is reached from the config base through
`Editor.Job`, which may not reach Lean's frontend
(`.agents/rules/structure.md`, "Core imports"). Its pure model is
`Editor/Evaluation/Model.lean`, and the port's contract, held of the model
and of the real adapter, is `Editor/Evaluation/Contract.lean`.

## Where an addition goes

| Addition | Where |
|---|---|
| Something more an outcome says | A field of `Evaluation.Outcome`, the model's answer, and a property of the contract |
| A new request | A constructor of `EvaluationRequest`, its `Reply`, its `thrown`, `absent`'s clause, the model's clause, the real adapter's, and a property of the contract |
-/

namespace Editor

namespace Evaluation

/-- A slot the adapter holds one environment under: a number, so requests
stay data. -/
structure Slot where
  /-- The adapter's number for it. -/
  number : Nat
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- What a start answers: a fresh slot holding the environment of the
config in force, and that config's generation. -/
structure Started where
  /-- The slot. -/
  slot : Slot
  /-- The generation of the config its environment is of. -/
  generation : Nat
  deriving DecidableEq, Repr, Inhabited

/-- How grave a message is. -/
inductive Severity where
  /-- Output: what `#eval`, `#check` and `#print` say. -/
  | information
  /-- A warning. -/
  | warning
  /-- An error: the input did not elaborate. -/
  | error
  deriving DecidableEq, Repr, Inhabited

/-- One message of an input's elaboration, at a place of the input. -/
structure Message where
  /-- How grave it is. -/
  severity : Severity
  /-- Its line in the input, from 1. -/
  line : Nat
  /-- Its column in that line, from 0, in characters. -/
  column : Nat
  /-- What it says. -/
  text : String
  deriving DecidableEq, Repr, Inhabited

/-- What a run of one input answers. -/
structure Outcome where
  /-- Lean's messages, in the order it gave them. -/
  messages : Array Message
  /-- A fresh slot holding the environment after the input: the slot's
  environment unchanged for a term. -/
  after : Slot
  /-- For a term of type `EditorM α`, the program that runs it and prints
  its value (`α`'s `ToString`, else its `Repr`; none for `Unit`), to run on
  the editor thread; none for any other input. -/
  program : Option (EditorM (Option String)) := none

/-- Whether an outcome holds an error: the input did not elaborate. -/
def Outcome.failed (outcome : Outcome) : Bool :=
  outcome.messages.any (·.severity == .error)

/-- What a start is refused with before the host has handed the adapter an
environment. -/
def noEnvironment : String :=
  "no config environment yet"

/-- What a request naming the slot `slot`, released or never made, is
refused with. -/
def noSlot (slot : Slot) : String :=
  s!"no slot {slot.number}"

/-- What every request is refused with by a runner given no evaluation
service (`absent`). -/
def absentReason : String :=
  "no Lean evaluation in this host"

end Evaluation

/-- What a job may ask of Lean's elaborator. -/
inductive EvaluationRequest where
  /-- The generation of the config in force: 0 before any install. -/
  | generation
  /-- A fresh slot holding the environment of the config in force. -/
  | start
  /-- Elaborate `input` on the environment of `slot`. -/
  | run (slot : Evaluation.Slot) (input : String)
  /-- Let `slot` go. -/
  | release (slot : Evaluation.Slot)
  deriving DecidableEq, Repr

/-- The type of the reply to each request: each a value or a refusal. -/
abbrev EvaluationRequest.Reply : EvaluationRequest → Type
  | .generation => Except String Nat
  | .start => Except String Evaluation.Started
  | .run .. => Except String Evaluation.Outcome
  | .release _ => Except String Unit

/-- The reply to `request` when the service that answers it threw `reason`:
a refusal, as a value. -/
def EvaluationRequest.thrown : (request : EvaluationRequest) → String → request.Reply
  | .generation, reason => .error reason
  | .start, reason => .error reason
  | .run .., reason => .error reason
  | .release _, reason => .error reason

/-- An answerer of the evaluation port's requests in `IO`. -/
abbrev EvaluationHandler :=
  (request : EvaluationRequest) → IO request.Reply

namespace Evaluation

/-- How the value of an `EditorM α` term an input gives is printed: with
`α`'s `ToString`, else its `Repr`, and nothing for `Unit`, as Lean's
`#eval` prints. A type with neither has no instance, so a term of it is an
error at the term. -/
class Shown (α : Type) where
  /-- The printed value, or none. -/
  shown : α → Option String

/-- `Unit` prints nothing. -/
instance : Shown Unit :=
  ⟨fun _ => none⟩

/-- A value with `ToString` prints with it. -/
instance (priority := mid) {α : Type} [ToString α] : Shown α :=
  ⟨fun value => some (toString value)⟩

/-- A value with `Repr` and no `ToString` prints with its `Repr`. -/
instance (priority := low) {α : Type} [Repr α] : Shown α :=
  ⟨fun value => some (reprStr value)⟩

/-- The program an input's `EditorM α` term is run as: `program`, its value
printed (`Shown`). -/
def printing {α : Type} [Shown α] (program : EditorM α) : EditorM (Option String) :=
  Shown.shown <$> program

/-- No evaluation: every request is refused `absentReason`. It is what a job
runner has when it was given none (`Job.Services.evaluation`). -/
def absent : EvaluationHandler := fun request => pure (request.thrown absentReason)

end Evaluation

end Editor
