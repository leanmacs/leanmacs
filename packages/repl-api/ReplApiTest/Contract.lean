import ReplApi.Session
import ReplApiTest.Protocol

/-!
# The contract of a REPL backend

The properties every backend registered at `ReplApi.Backend` must have
(docs/design/repl.md, "The contract check"), each a program over a small
driver (`Driver`): the backend's four operations, and `advance`, which lets
a session's evaluation go on by one step where a test holds it (the fake's
beats), and does nothing for a backend that runs by itself. One list, run
two ways, so the fake's pure model cannot drift from a backend in a job:

- on the fake's pure model, in this package's `lake test`
  (`Fake.driver`, `StateT Fake.State (Except String)`), where a `next` that
  would wait is an error, never a hang (`ReplApiTest.contractChecks`);
- in a job, through any `Backend` (`Contract.Driver.ofBackend`,
  `Contract.inJob`, `ReplApiTest/Linked/Contract.lean`): over the fake's
  service in this package's linked test, and over each real backend in its
  own package's linked test.

Every property records what it observed of each session it starts, the
client's actions and the session's events in order, and requires the
protocol's checker to replay it (`Protocol.replay`), so each property holds
the backend to every rule of the protocol as well as its own. It reads a
turn's events with `next` until the turn's end, calling `advance` between
reads.

Every session a property starts has ended when the property is done
(`onSession`), so a real backend's session, a child process or an agent's
connection, never outlives the job its property runs in (AGENTS.md,
"Deterministic concurrency in tests"): a property that has not seen its
session's end sends a stop and reads until the end, recorded in its trace,
so the protocol's rule that a stop is followed by the end holds of it too;
a property that fails part way through a session stops it all the same, as
far as the backend lets it; and a start naming `unknownResumeId` that the
backend wrongly accepts is stopped before the property fails.

1. **Turns.** Each of two inputs is answered by one turn; every item after
   the first turn's start is in a turn.
2. **Interrupt.** An interrupt sent after the interruptible input's first
   batch, its turn still in flight, ends that turn `interrupted`, and the
   session then takes an input and answers it in a turn.
3. **Stop.** A stop ends the session: the end is the last event of its
   batch, a `next` after it is refused as `ended`, and nothing follows it.
4. **Completion.** A query sends no event: a session asked it before its
   input, while its turn is in flight and after its end sends exactly the
   events of a session never asked. The answers are said in what it saw.
5. **Resume.** With a resumable id, a start naming it is accepted, and its
   events before the first turn are items and statuses. Whether or not the
   backend resumes, a start naming an id it never gave
   (`unknownResumeId`) is refused `cannotResume`.
-/

namespace ReplApiTest.Contract

open ReplApi

/-- What the contract drives a backend through, in the monad `m`. -/
structure Driver (m : Type → Type) where
  /-- Starts a session. -/
  start : Start → m (Except Refusal Started)
  /-- Takes the session's next events. -/
  next : Nat → m (Except Refusal Batch)
  /-- Hands the session an order. -/
  order : Nat → Order → m (Except Refusal Unit)
  /-- Asks a query of the session. -/
  ask : Nat → (query : Query) → m (Except Refusal query.Reply)
  /-- Lets the session's evaluation go on by one step, where the test holds
  it; nothing for a backend that runs by itself. -/
  advance : Nat → m Unit

/-- What the contract hands a backend. -/
structure Scenario where
  /-- What each session is started in. -/
  context : Context
  /-- Two inputs the backend answers, each in a turn. -/
  inputs : String × String
  /-- An input whose turn is still in flight after its first batch. -/
  interruptible : String
  /-- A query to ask. -/
  query : Query
  /-- The id of an earlier session the backend resumes, if it resumes. -/
  resumable : Option String := none

-- What a property says when a check of its own, beyond the protocol's
-- rules, does not hold: the words its failure starts with.
namespace Failure

/-- An interrupt did not end its turn `interrupted`. -/
def interruptedEnding : String :=
  "the interrupted turn ended"

/-- A query sent events. -/
def querySent : String :=
  "a query sent events"

/-- A start naming an id never given was accepted. -/
def unknownResumed : String :=
  "a start naming an id never given was not refused as one that cannot be resumed"

end Failure

/-- An id no backend gave a session. -/
def unknownResumeId : String :=
  "repl-api-contract-unknown-session"

/-- The most batches a property reads for one turn, or for a session's end,
before it says the backend never got there. -/
def readBound : Nat :=
  64

/-- What a property observes of one session in `m`: its trace so far, and a
failure with what it saw. -/
abbrev Observe (m : Type → Type) :=
  StateT (Array Protocol.Action) (ExceptT String m)

/-- A query's answer in words. -/
def answerText : (query : Query) → Except Refusal query.Reply → String
  | .complete .., .ok none => "none"
  | .complete .., .ok (some completion) => (repr completion).pretty
  | .complete .., .error refusal => refusal.describe

section

variable {m : Type → Type} [Monad m] (driver : Driver m)

/-- Starts a session with `start`, recording it: its number, or a failure
saying why it was refused. -/
def started (start : Start) : Observe m Started := do
  match ← (driver.start start : m _) with
  | .ok started =>
    modify (·.push .started)
    return started
  | .error refusal =>
    throw s!"the start was refused: {refusal.describe}"

/-- Sends `session` the order `order`, recording it, or a failure saying why
it was refused. -/
def send (session : Nat) (order : Order) : Observe m Unit := do
  match ← (driver.order session order : m _) with
  | .ok () =>
    modify
        (·.push
          (match order with
          | .input _ => .input
          | .interrupt => .interrupt
          | .stop => .stop))
  | .error refusal =>
    throw s!"the order {(repr order).pretty} was refused: {refusal.describe}"

/-- Asks `session` the query `query`, recording it, and gives its answer. -/
def asked (session : Nat) (query : Query) : Observe m (Except Refusal query.Reply) := do
  let answer ← (driver.ask session query : m _)
  modify (·.push .ask)
  return answer

/-- Takes `session`'s next batch, recording its events, or a failure saying
why it was refused. -/
def take (session : Nat) : Observe m (Array Event) := do
  match ← (driver.next session : m _) with
  | .ok batch =>
    modify (· ++ batch.events.map .event)
    return batch.events
  | .error refusal =>
    throw s!"a next was refused: {refusal.describe}"

/-- Takes `session`'s batches until one holds an event `done` accepts,
advancing between reads: the batches read, or a failure saying the backend
never got there within `readBound` batches. -/
def takeUntil (session : Nat) (what : String) (done : Event → Bool) :
    Observe m (Array (Array Event)) := do
  let mut batches := #[]
  for _ in [0:readBound] do
    let events ← take driver session
    batches := batches.push events
    if events.any done then
      return batches
    (driver.advance session : m _)
  throw s!"{what} did not come within {readBound} batches: {(repr batches).pretty}"

/-- Whether `event` ends a turn. -/
def endsTurn : Event → Bool
  | .turnEnded _ => true
  | _ => false

/-- Whether `event` ends the session. -/
def endsSession : Event → Bool
  | .ended _ => true
  | _ => false

/-- Takes `session`'s batches until a turn's end. -/
def takeTurn (session : Nat) : Observe m (Array (Array Event)) :=
  takeUntil driver session "the turn's end" endsTurn

/-- Takes `session`'s batches until its end. -/
def takeEnd (session : Nat) : Observe m (Array (Array Event)) :=
  takeUntil driver session "the session's end" endsSession

/-- Sends `session` a stop and takes its batches until its end, recording
both. -/
def stopSession (session : Nat) : Observe m Unit := do
  send driver session .stop
  discard <| takeEnd driver session

/-- Whether `trace` holds the session's end. -/
def endedIn (trace : Array Protocol.Action) : Bool :=
  trace.any fun
    | .event (.ended _) => true
    | _ => false

/-- Runs `observe` on a session of its own, started with `start`, from an
empty trace, and ends the session before it is done: when `observe` has not
seen the end, it stops the session and takes its batches until its end,
recording both, so no session outlives its property (AGENTS.md,
"Deterministic concurrency in tests") and the protocol's rule that a stop is
followed by the end applies; when `observe` fails, it stops the session all
the same, as far as the backend lets it, and fails as `observe` did. Then it
requires the protocol's checker to replay what it recorded: its value and
the trace, or a failure saying the rule broken. -/
def onSession {α : Type} (start : Start) (observe : Nat → Observe m α) :
    ExceptT String m (α × Array Protocol.Action) := do
  let (value, trace) ←
    (do
            let session := (← started driver start).session
            let value ←
              tryCatch (observe session) fun failure => do
                  tryCatch (stopSession driver session) fun _ => pure ()
                  throw failure
            unless endedIn (← get) do
              stopSession driver session
            return value).run
        #[]
  match Protocol.replay trace.toList with
  | .ok _ =>
    return (value, trace)
  | .error violation =>
    throw s!"{violation.text}; the trace was {(repr trace).pretty}"

/-- Fails with `saw` unless `holds`. -/
def require (holds : Bool) (saw : String) : ExceptT String m Unit :=
  unless holds do
    throw saw

/-- How many of `batches`' events `chosen` accepts. -/
def countOf (batches : Array (Array Event)) (chosen : Event → Bool) : Nat :=
  (batches.flatMap id).filter chosen |>.size

/-- Whether `event` starts a turn. -/
def startsTurn : Event → Bool
  | .turnStarted => true
  | _ => false

/-- Fails unless `batches`, read for one input, hold one turn. -/
def oneTurn (input : String) (batches : Array (Array Event)) : ExceptT String m Unit :=
  require (countOf batches startsTurn == 1 && countOf batches endsTurn == 1)
    s!"the input {input} was answered by {countOf batches startsTurn} turn starts and {countOf batches endsTurn} turn ends: {(repr batches).pretty}"

end

/-- One property, a sentence, and the program that observes it. -/
structure Property where
  /-- What must hold, as a sentence. -/
  name : String
  /-- Observes it of the backend `driver` drives, from `scenario`: whether
  it held, and what it saw. -/
  holds : {m : Type → Type} → [Monad m] → Driver m → Scenario → m (Bool × String)

/-- A property's program that fails by throwing, as a property's `holds`:
`(true, saw)`, or `(false, failure)`. -/
def judged {m : Type → Type} [Monad m] (observe : ExceptT String m String) : m (Bool × String) := do
  match ← observe.run with
  | .ok saw =>
    return (true, saw)
  | .error failure =>
    return (false, failure)

/-- Property 1, turns. -/
def turns : Property where
  name :=
    "each of two inputs is answered by one turn, every item after the first turn's start is in a turn, and the trace keeps the protocol"
  holds := fun {m} [Monad m] driver scenario =>
    judged (m := m) do
      let ((first, second), trace) ←
        onSession driver { context := scenario.context } fun session => do
            send driver session (.input scenario.inputs.1)
            let first ← takeTurn driver session
            send driver session (.input scenario.inputs.2)
            return (first, ← takeTurn driver session)
      oneTurn scenario.inputs.1 first
      oneTurn scenario.inputs.2 second
      return (repr trace).pretty

/-- The ending of the first turn's end among `batches`, if any. -/
def turnEnding (batches : Array (Array Event)) : Option TurnEnding :=
  (batches.flatMap id).findSome? fun
    | .turnEnded ending => some ending
    | _ => none

/-- Property 2, interrupt. -/
def interrupt : Property where
  name :=
    "an interrupt sent while a turn is in flight ends it interrupted, and the session then answers an input in a turn"
  holds := fun {m} [Monad m] driver scenario =>
    judged (m := m) do
      let ((first, interrupted, after), trace) ←
        onSession driver { context := scenario.context } fun session => do
            send driver session (.input scenario.interruptible)
            let first ← take driver session
            if first.any endsTurn then
              return (first, #[first], #[])
            send driver session .interrupt
            let interrupted ← takeTurn driver session
            send driver session (.input scenario.inputs.1)
            return (first, interrupted, ← takeTurn driver session)
      require (!first.any endsTurn)
          s!"the interruptible input's turn ended in its first batch, so nothing was in flight: {(repr first).pretty}"
      require (turnEnding interrupted == some .interrupted)
          s!"{Failure.interruptedEnding} {(repr (turnEnding interrupted)).pretty}: {(repr interrupted).pretty}"
      oneTurn scenario.inputs.1 after
      return (repr trace).pretty

/-- Property 3, stop. -/
def stop : Property where
  name :=
    "a stop ends the session: its end is the last event, a next after it is refused as ended, and nothing follows it"
  holds := fun {m} [Monad m] driver scenario =>
    judged (m := m) do
      let ((ending, afterEnd), trace) ←
        onSession driver { context := scenario.context } fun session => do
            send driver session (.input scenario.inputs.1)
            discard <| takeTurn driver session
            send driver session .stop
            let ending ← takeEnd driver session
            return (ending, ← (driver.next session : m _))
      let last := ending.back?.getD #[]
      require (last.back?.any endsSession)
          s!"{Protocol.Rule.afterEnd}, but the end's batch holds events after it: {(repr last).pretty}"
      require (afterEnd matches .error .ended)
          s!"a next after the end was answered {(repr (afterEnd.map (·.events))).pretty}"
      return (repr trace).pretty

/-- A session started with `scenario`'s context that takes its first input
and its turn, then a stop and its end, asked `scenario`'s query before its
input, while the turn is in flight and after its end when `ask` is: its
events, flattened, and the answers. -/
def completionRun {m : Type → Type} [Monad m] (driver : Driver m) (scenario : Scenario)
    (ask : Bool) : ExceptT String m (Array Event × List String) := do
  let ((events, answers), _) ←
    onSession driver { context := scenario.context } fun session => do
        let mut answers := []
        if ask then
          answers := answers ++ [answerText scenario.query (← asked driver session scenario.query)]
        send driver session (.input scenario.inputs.1)
        let first ← take driver session
        let mut turn := #[first]
        if !first.any endsTurn then
          if ask then
            answers :=
              answers ++ [answerText scenario.query (← asked driver session scenario.query)]
          (driver.advance session : m _)
          turn := turn ++ (← takeTurn driver session)
        send driver session .stop
        let ending ← takeEnd driver session
        if ask then
          answers := answers ++ [answerText scenario.query (← asked driver session scenario.query)]
        return ((turn ++ ending).flatMap id, answers)
  return (events, answers)

/-- Property 4, completion. -/
def completion : Property where
  name :=
    "a query sends no event: a session asked it before its input, in its turn and after its end sends the events of one never asked"
  holds := fun {m} [Monad m] driver scenario =>
    judged (m := m) do
      let (plain, _) ← completionRun driver scenario false
      let (asked, answers) ← completionRun driver scenario true
      require (plain == asked)
          s!"{Failure.querySent}: asked, it sent {(repr asked).pretty}; never asked, {(repr plain).pretty}"
      return s!"the answers {answers}"

/-- Whether `event` is an item or a status, what a session may send before
its first turn. -/
def beforeTurns : Event → Bool
  | .add _ | .append .. | .replace _ | .status _ => true
  | _ => false

/-- Property 5, resume. -/
def resume : Property where
  name :=
    "a start naming a resumable session is accepted and sends only items and statuses before its first turn, and a start naming an id never given is refused as one that cannot be resumed"
  holds := fun {m} [Monad m] driver scenario =>
    judged (m := m) do
      let resumed ←
        match scenario.resumable with
        | none =>
          pure "no resumable session"
        | some resumeId =>
          let (replayed, _) ←
            onSession driver { context := scenario.context, resume := some resumeId } fun session =>
                do
                send driver session (.input scenario.inputs.1)
                let turn ← takeTurn driver session
                return (turn.flatMap id).takeWhile (!startsTurn ·)
          require (replayed.all beforeTurns)
              s!"the resumed session sent before its first turn {(repr replayed).pretty}"
          pure s!"the resumed session sent {(repr replayed).pretty}"
      let unknown ←
        (driver.start { context := scenario.context, resume := some unknownResumeId } : m _)
      if let .ok accepted := unknown then
        -- Accepted, wrongly: the session is stopped all the same, as far as
        -- the backend lets it, so it does not outlive the property.
        discard <| ((stopSession driver accepted.session).run #[]).run
      require (unknown matches .error (.cannotResume _))
          s!"{Failure.unknownResumed}: a start naming {unknownResumeId} was answered {(repr (unknown.map (·.session))).pretty}"
      return resumed

/-- Every property, in order. -/
def properties : List Property :=
  [turns, interrupt, stop, completion, resume]

/-- The names of the properties that do not hold of the backend `driver`
drives, each run by `run` from `scenario`, with what it saw. -/
def failures {m : Type → Type} [Monad m] (driver : Driver m)
    (run : m (Bool × String) → Except String (Bool × String)) (scenario : Scenario) : List String :=
  properties.filterMap fun property =>
    match run (property.holds driver scenario) with
    | .ok (true, _) => none
    | .ok (false, saw) => some s!"{property.name} (saw {saw})"
    | .error message => some s!"{property.name} ({message})"

end ReplApiTest.Contract
