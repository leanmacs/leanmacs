import Editor.Evaluation
import ReplApi.Event
import ReplApi.Session

/-!
# A session of the Lean editor backend, as pure rules

One REPL session of the backend `lean-editor` (docs/design/repl.md, "The
Lean editor backend"): its environment's slot and that slot's generation,
its turns, the events it has queued, the evaluation it has out, and an
input waiting for that evaluation to settle. Each transition below is one
request of the service (`ReplLeanEditor/Service.lean`), and none touches
Lean: the evaluation job asks the core's evaluation port
(`Editor/Evaluation.lean`) and tells the session what it answered. What a
transition hands back for the caller to do is a `Step`.

- **At most one evaluation of a session is out at a time.** An input
  starts its turn at once (`turnStarted`) and is evaluated now when no
  evaluation is out (`Step.evaluate`); otherwise it waits, and is handed
  on when the evaluation out settles.
- **A reload is seen at each input** (`begin`): when the generation in
  force differs from the slot's, the job starts a fresh slot first
  (`Step.restart`), the old one is released, and the turn's first item is a
  note (`reloadNote`). The old environment is never carried over.
- **All or nothing** (`settle`): an outcome with no error keeps its after
  slot and releases the old one; one with an error keeps the old slot,
  releases the after slot, and ends its turn failed (`didNotElaborate`).
  Information is an output item, a warning or an error a diagnostic at the
  input's line and column. An `EditorM` term's program is handed to the
  editor thread (`Step.handOver`) while the turn is live, and its printed
  value comes back as a result (`result`).
- **An interrupt ends the turn at once**, and the evaluation out runs on:
  its outcome adds no event when it settles, and its after slot is
  released. A stop ends the session (after ending a turn in flight,
  interrupted) and hands back the slot to release; an evaluation still out
  then releases its slots as it settles.

Item ids are `<turn>/<n>`, `n` from 1 in each turn.
-/

namespace ReplLeanEditor

open Editor

/-- What an evaluation came to, as the job tells the session: the run's
messages, its after slot and whether it has a program for the editor
thread; or the port's refusal of the run. -/
inductive Settled where
  /-- The run answered. -/
  | ran (messages : Array Evaluation.Message) (after : Evaluation.Slot) (program : Bool)
  /-- The port refused the run, for `reason`. -/
  | refused (reason : String)
  deriving DecidableEq, Repr, Inhabited

/-- What a transition hands its caller to do. -/
structure Step where
  /-- The slots to release. -/
  release : Array Evaluation.Slot := #[]
  /-- The slot to run the turn's input on now. -/
  run : Option Evaluation.Slot := none
  /-- Whether to start a fresh slot first, and say so with `restarted`. -/
  restart : Bool := false
  /-- Whether to hand the evaluated program to the editor thread. -/
  handOver : Bool := false
  /-- An input to evaluate next: its turn and its text. -/
  evaluate : Option (Nat × String) := none
  deriving DecidableEq, Repr, Inhabited

/-- The note a turn starts with when its session started afresh on a
reloaded config. -/
def reloadNote : String :=
  "a new environment started on the reloaded config"

/-- How a turn whose input did not elaborate ends. -/
def didNotElaborate : String :=
  "the input did not elaborate; the session's environment is unchanged"

/-- One session's state. -/
structure Session where
  /-- The backend's number for it. -/
  number : Nat
  /-- The slot holding its environment. -/
  slot : Evaluation.Slot
  /-- The generation of the config the slot's environment is of. -/
  generation : Nat
  /-- How many turns it has started. -/
  turns : Nat := 0
  /-- The turn in flight: started, and not ended. -/
  live : Option Nat := none
  /-- The items added in the turn in flight. -/
  items : Nat := 0
  /-- The turn whose evaluation is out. -/
  out : Option Nat := none
  /-- An input whose turn has started, waiting for the evaluation out to
  settle. -/
  waiting : Option (Nat × String) := none
  /-- The events queued for the next `next`, oldest first. -/
  queue : Array ReplApi.Event := #[]
  /-- Whether it has ended. -/
  ended : Bool := false
  deriving DecidableEq, Repr, Inhabited

namespace Session

/-- A fresh session `number` on `slot`, of `generation`. -/
def new (number : Nat) (slot : Evaluation.Slot) (generation : Nat) : Session :=
  { number, slot, generation }

/-- Whether `turn` is the turn in flight. -/
def isLive (session : Session) (turn : Nat) : Bool :=
  session.live == some turn

/-- `session` with an item of `kind` holding `text` added to the turn in
flight. -/
def item (session : Session) (kind : ReplApi.Kind) (text : String) : Session :=
  match session.live with
  | none => session
  | some turn =>
    let items := session.items + 1
    { session with
      items,
      queue :=
        session.queue.push (.add { id := s!"{turn}/{items}", kind, content := .plain text }) }

/-- `session` with the turn in flight ended `ending`. -/
def endTurn (session : Session) (ending : ReplApi.TurnEnding) : Session :=
  if session.live.isNone then session
  else
    { session with
      live := none, items := 0, queue := session.queue.push (.turnEnded ending) }

/-- `session` with nothing out, and the waiting input, if its turn is
still in flight, out in its place: the input to evaluate next. -/
def free (session : Session) : Session × Option (Nat × String) :=
  let session := { session with out := none }
  match session.waiting with
  | some (turn, text) =>
    if session.isLive turn && !session.ended then
      ({ session with
          out := some turn, waiting := none },
        some (turn, text))
    else ({ session with waiting := none }, none)
  | none => (session, none)

/-- `session` given the input `text`: its turn started, and evaluated now
when nothing is out; or why it is refused. -/
def input (session : Session) (text : String) : Except ReplApi.Refusal (Session × Step) :=
  if session.ended then .error .ended
  else
    if session.live.isSome then .error (.refused "a turn is in flight")
    else
      let turn := session.turns + 1
      let session :=
        { session with
          turns := turn, live := some turn, items := 0
          queue := session.queue.push .turnStarted }
      if session.out.isNone then
        .ok ({ session with out := some turn }, { evaluate := some (turn, text) })
      else .ok ({ session with waiting := some (turn, text) }, {})

/-- `session` interrupted: the turn in flight ended at once. -/
def interrupt (session : Session) : Session :=
  session.endTurn .interrupted

/-- `session` stopped: a turn in flight ended interrupted, then the
session, with its slot to release. A session already ended changes
nothing. -/
def stop (session : Session) : Session × Step :=
  if session.ended then (session, {})
  else
    let session := session.endTurn .interrupted
    ({ session with
        ended := true, waiting := none, queue := session.queue.push (.ended .stopped) },
      { release := #[session.slot] })

/-- `session` when the evaluation of `turn` begins, with `generation` in
force: run on the slot when the generation is the slot's, start afresh
first when it is not, and drop it when the turn is no longer in flight,
handing on the waiting input. -/
def begin (session : Session) (turn generation : Nat) : Session × Step :=
  if session.ended || !session.isLive turn then
    let (session, evaluate) := session.free
    (session, { evaluate })
  else
    if generation == session.generation then (session, { run := some session.slot })
    else (session, { restart := true })

/-- `session` when the fresh slot of `turn`'s restart was started, or
refused: the new slot and its generation kept, the old slot released, and
the note the turn's first item; a refusal ends the turn failed; and a turn
no longer in flight releases the new slot and is dropped. -/
def restarted (session : Session) (turn : Nat) (started : Except String Evaluation.Started) :
    Session × Step :=
  if session.ended || !session.isLive turn then
    let (session, evaluate) := session.free
    match started with
    | .ok fresh => (session, { release := #[fresh.slot], evaluate })
    | .error _ => (session, { evaluate })
  else
    match started with
    | .error reason =>
      let (session, evaluate) := (session.endTurn (.failed reason)).free
      (session, { evaluate })
    | .ok fresh =>
      let old := session.slot
      let session :=
        { session with
          slot := fresh.slot, generation := fresh.generation }
      (session.item .note reloadNote, { release := #[old], run := some fresh.slot })

/-- The item a message of an input's elaboration is. -/
def messageItem (session : Session) (message : Evaluation.Message) : Session :=
  match message.severity with
  | .information => session.item .output message.text
  | .warning | .error => session.item (.diagnostic message.line message.column) message.text

/-- `session` when the evaluation of `turn` settled as `settled`. -/
def settle (session : Session) (turn : Nat) (settled : Settled) : Session × Step :=
  if session.ended || !session.isLive turn then
    let (session, evaluate) := session.free
    match settled with
    | .ran _ after _ => (session, { release := #[after], evaluate })
    | .refused _ => (session, { evaluate })
  else
    match settled with
    | .refused reason =>
      let (session, evaluate) := (session.endTurn (.failed reason)).free
      (session, { evaluate })
    | .ran messages after program =>
      let session := messages.foldl messageItem session
      if messages.any (·.severity == .error) then
        let (session, evaluate) := (session.endTurn (.failed didNotElaborate)).free
        (session, { release := #[after], evaluate })
      else
        let old := session.slot
        let session := { session with slot := after }
        let session := if program then session else session.endTurn .completed
        let (session, evaluate) := session.free
        (session, { release := #[old], handOver := program, evaluate })

/-- `session` when the program of `turn` ran on the editor thread: its
printed value a result item, or the refusal an error item, and the turn
ended; nothing for a turn no longer in flight. -/
def result (session : Session) (turn : Nat) (printed : Except String (Option String)) : Session :=
  if session.ended || !session.isLive turn then session
  else
    match printed with
    | .ok none => session.endTurn .completed
    | .ok (some text) => (session.item .result text).endTurn .completed
    | .error reason => (session.item .error reason).endTurn (.failed reason)

/-- The events queued, and `session` with none. -/
def take (session : Session) : Array ReplApi.Event × Session :=
  (session.queue, { session with queue := #[] })

end Session

end ReplLeanEditor
