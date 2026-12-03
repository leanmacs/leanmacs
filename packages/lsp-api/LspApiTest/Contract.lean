import Editor.Bound
import Editor.Job.Runner
import LspApi
import LspApiTest.Protocol

/-!
# The contract of the service `lsp`

What every implementation of the service (`LspApi/Request.lean`) does, as
one list of properties over the port the runner reaches it through
(`Editor.PackageService`), run against the fake (`LspApiTest/Fake.lean`) by
the package's test driver, and to be run against the `lsp` crate on a real
scripted server (lsp-diagnostics-runner phase 4). That keeps the fake and
the crate from drifting apart.

Every property plays the canonical scenario, or a part of it, against the
rig's canonical server: the fake's script (`LspApiTest.Fake.canonical`), or
a scripted server that plays the same exchange.

- `start`, of the language `lean` in the root `/work/example`, answers a
  session whose positions are in UTF-16 and whose sync is incremental.
- An open of `/work/example/Main.lean` at version 1 gives the progress
  `checking`, then the document's diagnostics at version 1, one error
  `type mismatch` at 0:15–0:18, then the progress `checked`.
- A change of its whole text at version 2 gives `checking`, the
  document's diagnostics at version 2, none, then `checked`.
- A hover at 0:4 gives the hover's answer, `x : Nat` as a Lean code block,
  of the span 0:4–0:5.
- A completion at 0:5 gives an incomplete answer of two items (`completed`):
  `foldl`, a function, with a detail and markdown documentation and no
  edit; and `forM`, a method, with plain documentation and an edit of
  0:4–0:5.
- A resolve of any item gives the markdown documentation `resolvedText`.
- An end gives `ended .shutDown`, the session's last event.

A property waits on each completion itself, within the rig's patience, a
hang guard: a wait that runs out fails the property as a hang. Each records
what it observed as a trace of the protocol's model (`Driven.record`):

- the start as `request 0 .initialize`, `respond 0` and
  `notify .initialized`;
- each notice taken as its notification;
- a hover taken as `request n (.hover path)`, `n` its number, and its
  answer event as `respond n`;
- a completion taken as `request n (.completion path)` and a resolve as
  `request n (.resolve path)`, the resolve's document the completion's, and
  each one's answer event, which names its ticket, as `respond n` of the
  request asked with that ticket;
- a document's diagnostics as `publish path`;
- the end as `request m .shutdown`, `respond m` and `notify .exit`, `m`
  past every request's number; another end of the session as `close`.

Each property's trace must replay on the model with no violation
(`Protocol.replay`), which `withSession` checks after the property's own
observations.
-/

namespace LspApiTest.Contract

open LspApi
open Editor (PackageError PackageReply PackageService HangGuard)

/-- The root a property starts its session in. -/
def root : String :=
  "/work/example"

/-- The language a property starts its session of. -/
def language : String :=
  "lean"

/-- The document a property opens. -/
def document : String :=
  "/work/example/Main.lean"

/-- The document's text when it is opened: a type error. -/
def text : String :=
  "def x : Nat := \"a\"\n"

/-- The document's text after the change: no error. -/
def fixed : String :=
  "def x : Nat := 1\n"

/-- The canonical server's encoding. -/
def encoding : Encoding :=
  .utf16

/-- The canonical server's sync. -/
def sync : Sync :=
  .incremental

/-- A range of the first line, from `start` to `stop`. -/
def firstLine (start stop : Nat) : LspApi.Range :=
  { start := { line := 0, character := start }, stop := { line := 0, character := stop } }

/-- The canonical server's diagnostic of the opened text. -/
def mismatch : Diagnostic :=
  { range := firstLine 15 18, message := "type mismatch" }

/-- What an open at version 1 gives. -/
def opening : Array LspApi.Event :=
  #[.state .checking, .diagnostics document (some 1) encoding #[mismatch], .state .checked]

/-- What a change at version 2 gives. -/
def changing : Array LspApi.Event :=
  #[.state .checking, .diagnostics document (some 2) encoding #[], .state .checked]

/-- Where a property asks a hover. -/
def hoverAt : Position :=
  { line := 0, character := 4 }

/-- The canonical server's answer to a hover at `hoverAt`. -/
def hoverContents : String :=
  "```lean\nx : Nat\n```"

/-- The span of the canonical server's answer to a hover. -/
def hoverRange : Option LspApi.Range :=
  some (firstLine 4 5)

/-- Where a property asks a completion. -/
def completeAt : Position :=
  { line := 0, character := 5 }

/-- The canonical server's answer to a completion: incomplete, `foldl`, a
function with a detail and markdown documentation and no edit, then
`forM`, a method with plain documentation and an edit of 0:4–0:5. -/
def completed : LspApi.Completion.Answer :=
  { incomplete := true
    items :=
      #[{ label := "foldl", kind := LspApi.Completion.Kind.ofNumber? 3, detail := some "Nat"
          documentation := some (.markdown "Folds *left*."), text := "foldl" },
        { label := "forM", kind := LspApi.Completion.Kind.ofNumber? 2
          documentation := some (.plain "Runs."), text := "forM", edit := some (firstLine 4 5) }] }

/-- The text of the canonical server's answer to a resolve. -/
def resolvedText : String :=
  "Folds a function over an array from the left."

/-- A session no implementation holds. -/
def unknown : Nat :=
  404

/-- What a property runs on: the service, the table it completes through,
how long a property waits for one completion, and the canonical server. -/
structure Rig where
  /-- The rig's name, for a failure. -/
  name : String
  /-- The service, as the runner reaches it. -/
  service : PackageService
  /-- The table of waits its completions end. -/
  completions : Editor.Job.Completions
  /-- How long a property waits for one completion: a hang guard. -/
  patience : HangGuard
  /-- Starts the canonical server, and gives the number of its streaming child
  for `start` to hand over: any number for a fake that opens none. -/
  opened : IO Nat
  /-- Ends the child `opened` gave, at a property's end, whatever state the
  session is in. -/
  release : Nat → IO Unit

/-- One property of the service. -/
structure Property where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- Observes the property; `true` when it holds. -/
  holds : Rig → IO Bool

/-- A session a property drives: its rig, its child, what `start` answered,
and what it observed. -/
structure Driven where
  /-- The rig. -/
  rig : Rig
  /-- The server's child. -/
  child : Nat
  /-- What `start` answered. -/
  started : Started
  /-- The trace of the protocol's model it observed, oldest first. -/
  trace : IO.Ref (Array Protocol.Action)
  /-- The greatest request number it was answered, 0 before any. -/
  latest : IO.Ref Nat
  /-- Each completion and resolve it asked, by its ticket: the request's
  number and its document. -/
  tickets : IO.Ref (List (Nat × Nat × String))

/-- Starts `request` at the rig's service as a wait of the rig's table, waits
for its completion within the rig's patience, and takes its reply: a refusal
when the service did not take it; a hang thrown when it did not complete. -/
def ask (rig : Rig) (request : Request) : IO PackageReply := do
  let (id, wait) ← rig.completions.register
  let request := request.toPackage
  unless ← rig.service.start id request do
    rig.completions.finish id .cancelled
    return .error (.refused s!"{rig.name} did not take {request.operation}")
  -- Waited for on the wait itself; the rig's patience is a hang guard.
  match ← Editor.Job.awaitWithin rig.patience wait.result? with
  | some (some .completed) =>
    rig.service.take id request
  | _ =>
    throw (IO.userError s!"{rig.name}: {request.operation} did not complete: {rig.patience.hang}")

/-- `ask`, its reply read back as `α`. -/
def askAs (α : Type) [TypeName α] (rig : Rig) (request : Request) : IO (Except PackageError α) := do
  match ← ask rig request with
  | .ok reply =>
    match reply.get? α with
    | some value =>
      return .ok value
    | none =>
      return .error (.refused "a reply of another type")
  | .error refusal =>
    return .error refusal

/-- Records `action` in the trace. -/
def Driven.record (driven : Driven) (action : Protocol.Action) : IO Unit :=
  driven.trace.modify (·.push action)

/-- Records the response to the request asked with `ticket`; a ticket never
asked is recorded as a response to no request, which the model refuses. -/
def Driven.respondTo (driven : Driven) (ticket : Nat) : IO Unit := do
  match (← driven.tickets.get).lookup ticket with
  | some (request, _) =>
    driven.record (.respond request)
  | none =>
    driven.record (.respond ((← driven.latest.get) + 1000))

/-- The trace's action for an observed event, recorded: a document's
diagnostics are a publish; a hover's answer is the response to its request,
and a completion's or a resolve's the response to the request of its
ticket; a session's end by itself, a crash, is the close. The end the
client asked for was recorded with the end, and progress is no action of
the model's. -/
def Driven.observe (driven : Driven) : LspApi.Event → IO Unit
  | .diagnostics path .. => driven.record (.publish path)
  | .hover request .. => driven.record (.respond request)
  | .completion ticket .. => driven.respondTo ticket
  | .resolved ticket _ => driven.respondTo ticket
  | .ended .shutDown => pure ()
  | .ended _ => driven.record .close
  | .state _ => pure ()

/-- Starts a session of the rig's canonical server, or says why it did not
start. -/
def startSession (rig : Rig) : IO (Except String Driven) := do
  let child ← rig.opened
  match ← askAs Started rig (.start child root language) with
  | .ok started =>
    let driven : Driven :=
      { rig, child, started, trace := ← IO.mkRef #[], latest := ← IO.mkRef 0
        tickets := ← IO.mkRef [] }
    driven.record (.request 0 .initialize)
    driven.record (.respond 0)
    driven.record (.notify .initialized)
    return .ok driven
  | .error refusal =>
    rig.release child
    return .error s!"start was refused: {repr refusal}"

/-- The session's next batch of events, each observed. -/
def Driven.next (driven : Driven) : IO (Except PackageError (Array LspApi.Event)) := do
  match ← askAs Batch driven.rig (.next driven.started.session) with
  | .ok batch =>
    for event in batch.events do
      driven.observe event
    return .ok batch.events
  | .error refusal =>
    return .error refusal

/-- The session's events through successive `next`s, until one of them is
`last`, which is the final one given; or the events so far and the refusal
that stopped them. -/
partial def Driven.until (driven : Driven) (last : LspApi.Event → Bool)
    (seen : Array LspApi.Event := #[]) :
    IO (Except (Array LspApi.Event × PackageError) (Array LspApi.Event)) := do
  match ← driven.next with
  | .error refusal =>
    return .error (seen, refusal)
  | .ok events =>
    let seen := seen ++ events
    if events.any last then
      return .ok seen
    else
      driven.until last seen

/-- The session's events through successive `next`s, until at least `count`
have come; or the events so far and the refusal that stopped them. -/
partial def Driven.taking (driven : Driven) (count : Nat) (seen : Array LspApi.Event := #[]) :
    IO (Except (Array LspApi.Event × PackageError) (Array LspApi.Event)) := do
  if seen.size ≥ count then
    return .ok seen
  match ← driven.next with
  | .error refusal =>
    return .error (seen, refusal)
  | .ok events =>
    driven.taking count (seen ++ events)

/-- The model's notification of a notice. -/
def notification : Notice → Protocol.Notice
  | .open path .. => .didOpen path
  | .change path .. => .didChange path
  | .save path => .didSave path
  | .close path => .didClose path

/-- Sends the session `notice`, recording its notification once it is
taken. -/
def Driven.send (driven : Driven) (notice : Notice) : IO (Except PackageError Sent) := do
  let sent ← askAs Sent driven.rig (.send driven.started.session notice)
  if sent.toOption.isSome then
    driven.record (.notify (notification notice))
  return sent

/-- Asks the session a hover of `path` at `position`, recording the request
under its number once it is taken. -/
def Driven.hover (driven : Driven) (path : String) (position : Position) :
    IO (Except PackageError Asked) := do
  let asked ← askAs Asked driven.rig (.hover driven.started.session path position)
  if let .ok answer := asked then
    driven.record (.request answer.request (.hover path))
    driven.latest.modify (max answer.request)
  return asked

/-- Asks the session, with `ticket`, a completion of `path` at `position`,
recording the request under its number once it is taken. -/
def Driven.complete (driven : Driven) (ticket : Nat) (path : String) (position : Position) :
    IO (Except PackageError Asked) := do
  let asked ← askAs Asked driven.rig (.complete driven.started.session ticket path position)
  if let .ok answer := asked then
    driven.record (.request answer.request (.completion path))
    driven.latest.modify (max answer.request)
    driven.tickets.modify ((ticket, answer.request, path) :: ·)
  return asked

/-- Asks the session, with `ticket`, a resolve of the item `item` of the
completion asked with `completion`, recording the request under its number,
of the completion's document, once it is taken. -/
def Driven.resolve (driven : Driven) (ticket completion item : Nat) :
    IO (Except PackageError Asked) := do
  let asked ← askAs Asked driven.rig (.resolve driven.started.session ticket completion item)
  if let .ok answer := asked then
    let path := (((← driven.tickets.get).lookup completion).map (·.2)).getD ""
    driven.record (.request answer.request (.resolve path))
    driven.latest.modify (max answer.request)
    driven.tickets.modify ((ticket, answer.request, path) :: ·)
  return asked

/-- Ends the session, recording the protocol's end once it is taken: the
`shutdown` request under a number past every request's, its response and
`exit`. -/
def Driven.end (driven : Driven) : IO (Except PackageError Ended) := do
  let ended ← askAs Ended driven.rig (.end driven.started.session)
  if ended.toOption.isSome then
    let request := (← driven.latest.get) + 1
    driven.record (.request request .shutdown)
    driven.record (.respond request)
    driven.record (.notify .exit)
  return ended

/-- The model's state after the trace the session observed, or the first step
it breaks. -/
def Driven.replay (driven : Driven) : IO (Except Protocol.Violation Protocol.State) := do
  return Protocol.replay (← driven.trace.get).toList

/-- Runs `body` on a session of the rig's canonical server, and releases its
child afterwards, whether `body` returned or threw: whether `body` held and
the trace it observed replays on the model with no violation. -/
def withSession (rig : Rig) (body : Driven → IO Bool) : IO Bool := do
  match ← startSession rig with
  | .error reason =>
    throw (IO.userError reason)
  | .ok driven =>
    try
      let held ← body driven
      match ← driven.replay with
      | .ok _ =>
        return held
      | .error violation =>
        throw (IO.userError s!"the observed trace breaks the model: {violation.text}")
    finally
      rig.release driven.child

/-- Opens the document at version 1 and takes its events: whether they are
`opening`. -/
def opened (driven : Driven) : IO Bool := do
  let sent ← driven.send (.open document 1 text)
  let events ← driven.taking opening.size
  return sent.toOption.isSome && events.toOption == some opening

/-- Whether `reply` is a refusal. -/
def refused {α : Type} : Except PackageError α → Bool
  | .error (.refused _) => true
  | _ => false

/-- Whether `event` is of the document `path`, or answers one of `hovers`. -/
def concerns (path : String) (hovers : List Nat) : LspApi.Event → Bool
  | .diagnostics of .. => of == path
  | .hover request .. => hovers.contains request
  | _ => false

/-- The tickets of the completion answers among `events`, in order. -/
def completionTickets (events : Array LspApi.Event) : Array Nat :=
  events.filterMap fun
    | .completion ticket .. => some ticket
    | _ => none

/-- The properties every implementation of the service has. -/
def properties : List Property :=
  [{  name := "start answers a session with the server's encoding and sync"
      holds := fun rig =>
        withSession rig fun driven =>
          return driven.started.encoding == encoding && driven.started.sync == sync },
    { name :=
        "an open's events arrive through successive nexts: checking, the document's diagnostics at its version, then checked"
      holds := fun rig => withSession rig opened },
    { name := "a change's diagnostics carry the change's version"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let sent ← driven.send (.change document 2 #[.whole fixed])
          let events ← driven.taking changing.size
          return held && sent.toOption.isSome && events.toOption == some changing },
    { name := "a hover is answered with its number, and its answer event carries that number"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          match ← driven.hover document hoverAt with
          | .ok asked =>
            let events ← driven.until (· matches .hover ..)
            return held &&
                events.toOption == some #[.hover asked.request encoding hoverContents hoverRange]
          | .error _ =>
            return false },
    { name :=
        "a second hover asked before the session's events are taken withdraws the first: the events hold one hover answer, the second's"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let first ← driven.hover document hoverAt
          let second ← driven.hover document hoverAt
          match first, second with
          | .ok first, .ok second =>
            let answered ← driven.until (· matches .hover ..)
            let ended ← driven.end
            let rest ← driven.until (· matches .ended _)
            let events := answered.toOption.getD #[] ++ rest.toOption.getD #[]
            let hovers :=
              events.filterMap fun
                | .hover request .. => some request
                | _ => none
            return held && first.request != second.request && ended.toOption.isSome &&
                rest.toOption.isSome &&
                hovers == #[second.request]
          | _, _ =>
            return false },
    { name :=
        "a close of a document whose diagnostics and hover answer are not yet taken is followed by no event of that document, up to the session's end"
      holds := fun rig =>
        withSession rig fun driven => do
          let sent ← driven.send (.open document 1 text)
          let asked ← driven.hover document hoverAt
          let closed ← driven.send (.close document)
          let ended ← driven.end
          let events ← driven.until (· matches .ended _)
          match asked, events with
          | .ok asked, .ok events =>
            return sent.toOption.isSome && closed.toOption.isSome && ended.toOption.isSome &&
                !events.any (concerns document [asked.request]) &&
                events.back? == some (.ended .shutDown)
          | _, _ =>
            return false },
    { name :=
        "an open of a document already open, a change, save, close or hover of one not open, a change whose version is not greater, and any request naming an unknown session are refused"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let session := driven.started.session
          let other := "/work/example/Other.lean"
          let again ← askAs Sent rig (.send session (.open document 1 text))
          let notOpen ←
            [Notice.change other 2 #[.whole fixed], .save other, .close other].mapM fun notice =>
                askAs Sent rig (.send session notice)
          let hover ← askAs Asked rig (.hover session other hoverAt)
          let stale ← askAs Sent rig (.send session (.change document 1 #[.whole fixed]))
          let nextUnknown ← askAs Batch rig (.next unknown)
          let sendUnknown ← askAs Sent rig (.send unknown (.open document 1 text))
          let hoverUnknown ← askAs Asked rig (.hover unknown document hoverAt)
          let endUnknown ← askAs Ended rig (.end unknown)
          return held && refused again && notOpen.all refused && refused hover && refused stale &&
              refused nextUnknown &&
              refused sendUnknown &&
              refused hoverUnknown &&
              refused endUnknown },
    { name :=
        "end is answered, the session's last event is its end, shut down, and a later next, send, hover or end is refused"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let ended ← driven.end
          let events ← driven.until (· matches .ended _)
          let session := driven.started.session
          let next ← askAs Batch rig (.next session)
          let send ← askAs Sent rig (.send session (.save document))
          let hover ← askAs Asked rig (.hover session document hoverAt)
          let again ← askAs Ended rig (.end session)
          return held && ended.toOption.isSome &&
              (events.toOption.bind (·.back?)) == some (.ended .shutDown) &&
              refused next &&
              refused send &&
              refused hover &&
              refused again },
    { name :=
        "a withdrawn next is never completed: the events it would have had go to the next one, and once the service is flushed it is still pending"
      holds := fun rig =>
        withSession rig fun driven => do
          let (id, wait) ← rig.completions.register
          let request := (Request.next driven.started.session).toPackage
          let started ← rig.service.start id request
          rig.service.cancel id
          let held ← opened driven
          let (flush, flushed) ← rig.completions.register
          rig.service.flush flush
          -- Waited for on the flush itself; the rig's patience is a hang
          -- guard.
          let behind ← Editor.Job.awaitWithin rig.patience flushed.result?
          let pending := !(← wait.isResolved)
          rig.completions.finish id .cancelled
          return started && held && behind == some (some .completed) && pending },
    { name :=
        "the whole canonical scenario's trace, start, open, change, hover, save, close and end, replays on the protocol's model with no violation, and leaves it exited with each event of the document handed to Lean"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let changed ← driven.send (.change document 2 #[.whole fixed])
          let afterChange ← driven.taking changing.size
          let asked ← driven.hover document hoverAt
          let answer ← driven.until (· matches .hover ..)
          let saved ← driven.send (.save document)
          let closed ← driven.send (.close document)
          let ended ← driven.end
          let last ← driven.until (· matches .ended _)
          match ← driven.replay with
          | .ok state =>
            return held && changed.toOption.isSome && afterChange.toOption == some changing &&
                asked.toOption.isSome &&
                answer.toOption.isSome &&
                saved.toOption.isSome &&
                closed.toOption.isSome &&
                ended.toOption.isSome &&
                last.toOption.isSome &&
                state.stage == .exited &&
                state.delivered == [document, document, document] &&
                state.opened == []
          | .error _ =>
            return false },
    { name :=
        "a completion is answered with its request's number, and its answer event carries its ticket, the incomplete flag as the server sent it, and the items in order with each kind, detail, documentation, text and edit"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let asked ← driven.complete 7 document completeAt
          let events ← driven.until (· matches .completion ..)
          return held && asked.toOption.isSome &&
              events.toOption == some #[.completion 7 encoding completed] },
    { name :=
        "a second completion asked before the session's events are taken withdraws the first: the events hold one completion answer, the second's"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let first ← driven.complete 1 document completeAt
          let second ← driven.complete 2 document completeAt
          let answered ← driven.until (· matches .completion ..)
          let ended ← driven.end
          let rest ← driven.until (· matches .ended _)
          let events := answered.toOption.getD #[] ++ rest.toOption.getD #[]
          return held && first.toOption.isSome && second.toOption.isSome && ended.toOption.isSome &&
              rest.toOption.isSome &&
              completionTickets events == #[2] },
    { name :=
        "a resolve of an item of the completion last handed over is answered, and its event carries its ticket and the item's documentation; a resolve before any completion, of another completion or of an item past the last is refused, and so are a completion of a document not open and one of an unknown session"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let session := driven.started.session
          let early ← askAs Asked rig (.resolve session 9 1 0)
          let asked ← driven.complete 1 document completeAt
          let answered ← driven.until (· matches .completion ..)
          let other ← askAs Asked rig (.resolve session 9 5 0)
          let past ← askAs Asked rig (.resolve session 9 1 completed.items.size)
          let notOpen ← askAs Asked rig (.complete session 9 "/work/example/Other.lean" completeAt)
          let unknownSession ← askAs Asked rig (.complete unknown 9 document completeAt)
          let resolved ← driven.resolve 2 1 0
          let events ← driven.until (· matches .resolved ..)
          return held && refused early && asked.toOption.isSome && answered.toOption.isSome &&
              refused other &&
              refused past &&
              refused notOpen &&
              refused unknownSession &&
              resolved.toOption.isSome &&
              events.toOption == some #[.resolved 2 (some (.markdown resolvedText))] },
    { name :=
        "a close withdraws the document's completion not yet taken, so no completion event of it follows up to the session's end, and a resolve of the items of its completion handed over before is refused"
      holds := fun rig =>
        withSession rig fun driven => do
          let held ← opened driven
          let first ← driven.complete 1 document completeAt
          let answered ← driven.until (· matches .completion ..)
          let second ← driven.complete 2 document completeAt
          let closed ← driven.send (.close document)
          let resolve ← askAs Asked rig (.resolve driven.started.session 3 1 0)
          let ended ← driven.end
          let events ← driven.until (· matches .ended _)
          return held && first.toOption.isSome && answered.toOption.isSome &&
              second.toOption.isSome &&
              closed.toOption.isSome &&
              refused resolve &&
              ended.toOption.isSome &&
              (events.toOption.map completionTickets) == some #[] }]

/-- The names of the properties that do not hold of `rig`, each with the
rig's name; a property that throws, a hang among them, has failed. -/
def failures (rig : Rig) : IO (List String) :=
  properties.filterMapM fun property => do
    try
      return if ← property.holds rig then none else some s!"{rig.name}: {property.name}"
    catch error =>
      return some s!"{rig.name}: {property.name} ({error})"

end LspApiTest.Contract
