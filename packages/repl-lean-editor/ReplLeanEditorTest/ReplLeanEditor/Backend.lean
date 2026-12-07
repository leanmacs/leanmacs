import Editor.Config.Packages
import Editor.Evaluation.Model
import Editor.Test.Models
import ReplApiTest.Contract
import ReplLeanEditor.Backend
import ReplLeanEditor.Compiled
import ReplLeanEditor.Evaluate
import ReplLeanEditorTest.Check

/-!
# Tests: `ReplLeanEditor/Backend.lean` and `ReplLeanEditor/Evaluate.lean`

`contractChecks`: repl-api's contract (`ReplApiTest.Contract.properties`)
held of the backend `lean-editor` through a pure driver (`World`, `driver`):
the backend's own job programs, and the evaluation job's and the result
job's, run over the service's pure state, the evaluation port's model and
the editor's models, where a request that would wait is an error, never a
hang. Each post of `repl-lean-evaluate` is queued, and the driver's
`advance` runs every queued evaluation, its program on the editor's models
and its result, until none is queued: the job the command starts, run
where a test holds it. The inputs are the model's lines (`print 2`,
`define x`), the interruptible `use x`, and the query `.complete "us" 2`.
The real elaborator's run of the same properties is the linked test's
(`ReplLeanEditorTest.Linked.contractChecks`).
-/

namespace ReplLeanEditorTest

open Editor
open ReplLeanEditor

/-- What the pure driver holds: the service's state, the evaluation
model, the waits made so far, and the evaluations posted and not yet run. -/
structure World where
  /-- The service `repl-lean-editor`'s state. -/
  service : ReplLeanEditor.State := {}
  /-- The evaluation port's model, a config installed. -/
  evaluation : EvaluationModel := EvaluationModel.installed 1 #["fromConfig"] {}
  /-- The next wait's id. -/
  waits : UInt64 := 1
  /-- The posts of `repl-lean-evaluate`, oldest first. -/
  posted : Array Invocation := #[]

/-- The pure driver's monad. -/
abbrev Pure :=
  StateT World (Except String)

/-- The job port's answer in the pure world: the evaluation model's, the
service's when it completes at once, a post queued; any other request, and
a service request that would wait, an error. -/
def answer : (request : JobRequest) → Pure (jobPort.Reply request)
  | .evaluation request => do
    let world ← get
    let (reply, evaluation) := EvaluationModel.handle request world.evaluation
    set { world with evaluation }
    return reply
  | .package request => do
    let world ← get
    let some typed := Request.ofPackage? request
      | return .error (.noSuchService request.service)
    let id := world.waits
    let (completed, service) := ReplLeanEditor.State.start id typed world.service
    unless completed.contains id do
      throw s!"the request {request.operation} would wait"
    let (reply, service) := ReplLeanEditor.State.take id service
    set
        { world with
          service, waits := id + 1 }
    match reply with
    | .ok reply =>
      return .ok (.mk reply)
    | .error words =>
      return .error (.refused words)
  | .post invocation => modify fun world => { world with posted := world.posted.push invocation }
  | _ => throw "a request the pure driver does not answer"

/-- `program` run in the pure world: its value, or its failure as an
error. -/
def inWorld {α : Type} (program : JobM α) : Pure α := do
  match ← (program.run).runM answer with
  | .ok value =>
    return value
  | .error words =>
    throw words

/-- What the program handed over prints on the editor's models, as the
editor thread would answer. -/
def onEditor (program : EditorM (Option String)) : Except String (Option String) :=
  match (program.runModel Test.editorModel).1 with
  | .ok printed => .ok printed
  | .error refusal => .error refusal.describe

/-- Runs one posted evaluation: the job, the program it hands over on the
editor's models, and the result job. -/
def runPosted (invocation : Invocation) : Pure Unit := do
  let handed ← inWorld (evaluateWork invocation.arguments)
  if let some (session, turn, program) := handed then
    inWorld (resultWork ([.nat session, .nat turn] ++ Arguments.printed (onEditor program)))

/-- Runs every posted evaluation, and those they post, until none is
posted, within `bound` runs. -/
def drain : Nat → Pure Unit
  | 0 => throw "the evaluations never stopped posting"
  | bound + 1 => do
    let world ← get
    match world.posted.toList with
    | [] =>
      pure ()
    | invocation :: rest =>
      set { world with posted := rest.toArray }
      runPosted invocation
      drain bound

/-- The backend `lean-editor` driven in the pure world. -/
def driver : ReplApiTest.Contract.Driver Pure :=
  { start := fun start => inWorld (backend.start start)
    next := fun session => inWorld (backend.next session)
    order := fun session order => inWorld (backend.order session order)
    ask := fun session query => inWorld (backend.ask session query)
    advance := fun _ => drain 64 }

/-- The contract's scenario in the model's language. -/
def scenario : ReplApiTest.Contract.Scenario :=
  { context := .editor, inputs := ("print 2", "define x"), interruptible := "use x"
    query := .complete "us" 2 }

/-- The checks of the backend over the pure driver. -/
def contractChecks : List Check :=
  ReplApiTest.Contract.properties.map fun property =>
    { name := s!"repl-mode phase 8: lean-editor over the pure driver: {property.name}"
      run := do
        match (property.holds driver scenario).run' {} with
        | .ok (held, observed) =>
          saw held observed
        | .error words =>
          saw false words }

/-- The backends `package` registers at repl-api's point. -/
def backendsOf (package : Package) : Array ReplApi.Backend :=
  package.registered.extensions.filterMap fun (key, value) =>
    if key == TypeName.typeName ReplApi.Backend then value.get? ReplApi.Backend else none

/-- The checks of the package's registration. -/
def packageChecks : List Check :=
  [{  name :=
        "repl-mode phase 8: the package registers the backend lean-editor: language lean, started in the editor, no minor mode, no completion triggers, no URL command"
      run := do
        let backends := backendsOf ReplLeanEditor.package
        saw
            (backends.map (·.name) == #[backendName] &&
              backends.all fun backend =>
                backend.language == "lean" && backend.startsIn == .editor &&
                  backend.minorMode.isNone &&
                  backend.completionTriggers.isEmpty &&
                  backend.urlCommand.isNone)
            s!"{backends.map (·.name)}" },
    { name :=
        "repl-mode phase 8: the package registers the command repl-lean-evaluate and the jobs repl-lean-evaluate and repl-lean-result, brings the service repl-lean-editor, and binds no key and names no ex command"
      run := do
        let registered := ReplLeanEditor.package.registered
        let commands := registered.commands.map (·.name)
        let jobs := registered.jobs.map (·.name)
        saw
            (commands == #[evaluateName] && jobs == #[evaluateJob, resultJob] &&
              ReplLeanEditor.package.leanServices.map (·.name) == #[serviceName] &&
              registered.bindings.isEmpty &&
              registered.ex.isEmpty)
            s!"{commands}, {jobs}" },
    { name :=
        "repl-mode phase 8: a start naming an id to resume is refused, as the backend resumes none"
      run := do
        match
          (inWorld (backend.start { context := .editor, resume := some "earlier" })).run' {} with
        | .ok (.error (.cannotResume "earlier")) =>
          saw true ""
        | _ =>
          saw false "not refused cannotResume" },
    { name :=
        "repl-mode phase 8: a start before the host has handed an environment is refused with the port's words"
      run := do
        match (inWorld (backend.start { context := .editor })).run' { evaluation := {} } with
        | .ok (.error (.refused words)) =>
          saw (words == Evaluation.noEnvironment) words
        | _ =>
          saw false "not refused" }]

end ReplLeanEditorTest
