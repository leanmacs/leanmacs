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

`slotChecks`: the jobs release every slot of the evaluation port exactly,
over the same driver. A session's turns are run through settling, a failed
input, an interrupt while the input runs, a reload, an interrupt while the
restart starts a fresh slot, and a stop before the evaluation job runs,
while its restart starts a slot and while its input runs; each ends with
the model holding no slot and no release of a slot it did not hold. An
order in the middle of a job is handed just before one of the job's
evaluation requests (`Interjection`).
-/

namespace ReplLeanEditorTest

open Editor
open ReplLeanEditor

/-- An order a test hands a session in the middle of an evaluation job:
just before the job's first evaluation request that `before` accepts, so
the job goes on with the session as the order left it. It forces an
interleaving a job on a real host may meet: an interrupt or a stop
between the job's `begin` and its `settle`. -/
structure Interjection where
  /-- Whether the order comes before this evaluation request. -/
  before : EvaluationRequest → Bool
  /-- The session it is handed to. -/
  session : Nat
  /-- The order. -/
  order : ReplApi.Order

/-- What the pure driver holds: the service's state, the evaluation
model, the waits made so far, the evaluations posted and not yet run, an
order to hand a session in the middle of an evaluation, and the releases
of slots the model did not hold. -/
structure World where
  /-- The service `repl-lean-editor`'s state. -/
  service : ReplLeanEditor.State := {}
  /-- The evaluation port's model, a config installed. -/
  evaluation : EvaluationModel := EvaluationModel.installed 1 #["fromConfig"] {}
  /-- The next wait's id. -/
  waits : UInt64 := 1
  /-- The posts of `repl-lean-evaluate`, oldest first. -/
  posted : Array Invocation := #[]
  /-- The order to hand a session in the middle of the next evaluation job
  that makes a request it comes before. -/
  interjection : Option Interjection := none
  /-- The slots released that the model did not hold, oldest first: a
  release twice over, or of a slot never made. -/
  unheld : Array Evaluation.Slot := #[]

/-- The pure driver's monad. -/
abbrev Pure :=
  StateT World (Except String)

/-- The job port's answer in the pure world, `interject` run before each
evaluation request: the evaluation model's, a release of a slot it does not
hold recorded; the service's when it completes at once, a post queued; any
other request, and a service request that would wait, an error. -/
def answerWith (interject : EvaluationRequest → Pure Unit) :
    (request : JobRequest) → Pure (jobPort.Reply request)
  | .evaluation request => do
    interject request
    let world ← get
    let unheld :=
      match request with
      | .release slot => if world.evaluation.held.contains slot then #[] else #[slot]
      | _ => #[]
    let (reply, evaluation) := EvaluationModel.handle request world.evaluation
    set
        { world with
          evaluation, unheld := world.unheld ++ unheld }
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

/-- `program` run in the pure world, `interject` run before each of its
evaluation requests: its value, or its failure as an error. -/
def inWorldWith {α : Type} (interject : EvaluationRequest → Pure Unit) (program : JobM α) :
    Pure α := do
  match ← (program.run).runM (answerWith interject) with
  | .ok value =>
    return value
  | .error words =>
    throw words

/-- `program` run in the pure world: its value, or its failure as an
error. -/
def inWorld {α : Type} (program : JobM α) : Pure α :=
  inWorldWith (fun _ => pure ()) program

/-- Hands its session the order of the world's interjection, through the
backend, when it comes before `request`, and drops it. -/
def interjected (request : EvaluationRequest) : Pure Unit := do
  let world ← get
  let some interjection := world.interjection | return
  unless interjection.before request do
    return
  set { world with interjection := none }
  discard <| inWorld (backend.order interjection.session interjection.order)

/-- What the program handed over prints on the editor's models, as the
editor thread would answer. -/
def onEditor (program : EditorM (Option String)) : Except String (Option String) :=
  match (program.runModel Test.editorModel).1 with
  | .ok printed => .ok printed
  | .error refusal => .error refusal.describe

/-- Runs one posted evaluation: the job, with the world's interjection, the
program it hands over on the editor's models, and the result job. -/
def runPosted (invocation : Invocation) : Pure Unit := do
  let handed ← inWorldWith interjected (evaluateWork invocation.arguments)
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

/-- A session of the backend started in the pure world, or a failure. -/
def startedIn : Pure Nat := do
  match ← inWorld (backend.start { context := .editor }) with
  | .ok started =>
    return started.session
  | .error refusal =>
    throw s!"the start was refused: {refusal.describe}"

/-- Hands `session` the input `text`, or a failure. -/
def inputIn (session : Nat) (text : String) : Pure Unit := do
  match ← inWorld (backend.order session (.input text)) with
  | .ok () =>
    pure ()
  | .error refusal =>
    throw s!"the input was refused: {refusal.describe}"

/-- Stops `session`. -/
def stopIn (session : Nat) : Pure Unit :=
  discard <| inWorld (backend.order session .stop)

/-- Has `order` handed to `session` just before the next evaluation job's
first evaluation request that `before` accepts. -/
def interject (session : Nat) (order : ReplApi.Order) (before : EvaluationRequest → Bool) :
    Pure Unit :=
  modify fun world => { world with interjection := some { before, session, order } }

/-- The slots the evaluation model holds, each with the names its
environment declares. -/
def slotsHeld : Pure (Array (Evaluation.Slot × Array String)) :=
  return (← get).evaluation.slots

/-- The check `name`: `scenario`, run from a fresh world, holds, and then
every slot the model made is released, none twice and none it did not
hold. -/
def slotCheck (name : String) (scenario : Pure Bool) : Check :=
  { name := s!"repl-mode phase 8: {name}"
    run := do
      let run : Pure (Bool × Array Evaluation.Slot × Array Evaluation.Slot) := do
        let held ← scenario
        let world ← get
        return (held, world.evaluation.held, world.unheld)
      match run.run' {} with
      | .ok (held, slots, unheld) =>
        saw (held && slots.isEmpty && unheld.isEmpty)
            s!"held {held}, slots left {repr slots}, released unheld {repr unheld}"
      | .error words =>
        saw false words }

/-- The checks that the jobs release every slot exactly
(`ReplLeanEditor/Backend.lean`'s `perform` and stop,
`ReplLeanEditor/Evaluate.lean`'s restart and settle): each run over the
pure driver ends with the evaluation model holding no slot, and no slot
released that it did not hold. A session holds one slot between turns. -/
def slotChecks : List Check :=
  [slotCheck "a session whose turn settles holds one slot between turns, and none once stopped" do
      let session ← startedIn
      inputIn session "print 2"
      drain 64
      let between ← slotsHeld
      stopIn session
      return between.size == 1,
    slotCheck
      "a turn whose input fails keeps the session's slot and releases the after slot: one slot between turns, and none once stopped"
      do
      let session ← startedIn
      inputIn session "use y"
      drain 64
      let between ← slotsHeld
      stopIn session
      return between.size == 1,
    slotCheck
      "a turn interrupted while its input runs releases the late outcome's after slot as it settles: one slot between turns, and none once stopped"
      do
      let session ← startedIn
      inputIn session "print 1"
      interject session .interrupt (· matches .run ..)
      drain 64
      let between ← slotsHeld
      stopIn session
      return between.size == 1,
    slotCheck
      "an input after a reload starts a fresh slot and releases the old one: one slot between turns, of the reloaded config, and none once stopped"
      do
      let session ← startedIn
      inputIn session "define x"
      drain 64
      modify fun world => { world with evaluation := world.evaluation.installed 2 #["reloaded"] }
      inputIn session "print 3"
      drain 64
      let between ← slotsHeld
      stopIn session
      return between.map (·.2) == #[#["reloaded"]],
    slotCheck
      "a turn interrupted while its restart starts a fresh slot releases that slot: the session keeps its old one between turns, and none once stopped"
      do
      let session ← startedIn
      modify fun world => { world with evaluation := world.evaluation.installed 2 #["reloaded"] }
      inputIn session "print 3"
      interject session .interrupt (· matches .start)
      drain 64
      let between ← slotsHeld
      stopIn session
      return between.map (·.2) == #[#["fromConfig"]],
    slotCheck "a session stopped before its input's evaluation job runs holds no slot" do
      let session ← startedIn
      inputIn session "print 1"
      stopIn session
      drain 64
      return true,
    slotCheck
      "a session stopped while its input's restart starts a fresh slot holds no slot once the job ends"
      do
      let session ← startedIn
      modify fun world => { world with evaluation := world.evaluation.installed 2 #["reloaded"] }
      inputIn session "print 1"
      interject session .stop (· matches .start)
      drain 64
      return true,
    slotCheck "a session stopped while its input runs holds no slot once the job ends" do
      let session ← startedIn
      inputIn session "editor shown"
      interject session .stop (· matches .run ..)
      drain 64
      return true]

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
        "repl-mode phase 10: the backend lean-editor serves the source buffers under the config directory"
      run := do
        let serves := (backendsOf ReplLeanEditor.package).map (·.serves)
        saw (serves == #[some .configDirectory]) (repr serves).pretty },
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
