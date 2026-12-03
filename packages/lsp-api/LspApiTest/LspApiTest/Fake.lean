import LspApiTest.Check
import LspApiTest.Fake

/-!
# Model tests: `LspApiTest/Fake.lean`

`fakeChecks`: the fake of the service `lsp`, at the port the runner reaches
it through, over a table of waits whose completions it finishes at once:
what `start` answers, when a `next` completes, a second hover's and a
close's withdrawals, over one document and over two, a request of the
server's answered once, a crash, an exit at once that refuses every later
request before its `ended` is taken, the server's moves dropped once a session
has ended, a withdrawn `next`, when it holds nothing and how a fresh fake is made, and
its log of every request with the model state it arrived in. The test
driver's root, `LspApiTest/Model.lean`, runs them.
-/

namespace LspApiTest

open LspApi

/-- A request of the fake's port, started as a fresh wait of `completions`:
the wait's id and promise, and whether it was taken. -/
def started (service : Editor.PackageService) (completions : Editor.Job.Completions)
    (request : Request) : IO (UInt64 × IO.Promise Editor.Job.Completion × Bool) := do
  let (id, wait) ← completions.register
  return (id, wait, ← service.start id request.toPackage)

/-- Starts `request`, and takes its reply if its wait has ended. -/
def answered (service : Editor.PackageService) (completions : Editor.Job.Completions)
    (request : Request) : IO (Option Editor.PackageReply) := do
  let (id, wait, taken) ← started service completions request
  if taken && (← wait.isResolved) then
    return some (← service.take id request.toPackage)
  return none

/-- The events of a `next` of session 1, taken at once. -/
def eventsNow (service : Editor.PackageService) (completions : Editor.Job.Completions) :
    IO (Option (Array LspApi.Event)) := do
  match ← answered service completions (.next 1) with
  | some (.ok reply) =>
    return (reply.get? Batch).map (·.events)
  | _ =>
    return none

/-- The hover number `reply` answers. -/
def askedNumber (reply : Option Editor.PackageReply) : Option Nat :=
  match reply with
  | some (.ok reply) => (reply.get? Asked).map (·.request)
  | _ => none

/-- Whether `reply` is a refusal. -/
def refusedReply (reply : Option Editor.PackageReply) : Bool :=
  match reply with
  | some (.error (.refused _)) => true
  | _ => false

/-- A fake of the canonical script with session 1 started, its port over a
fresh table. -/
def startedFake (flaws : Fake.Flaws := .none) :
    IO (Fake × Editor.PackageService × Editor.Job.Completions) := do
  let fake ← Fake.new (flaws := flaws)
  let completions ← Editor.Job.Completions.new
  let service := fake.service completions
  discard <| answered service completions (.start 0 Contract.root Contract.language)
  return (fake, service, completions)

/-- The canonical open of session 1. -/
def openDocument : Request :=
  .send 1 (.open Contract.document 1 Contract.text)

/-- The checks of the fake of the service `lsp`. -/
def fakeChecks : List Check :=
  [{  name := "start answers a session with the script's encoding and sync"
      run := do
        let fake ← Fake.new
        let completions ← Editor.Job.Completions.new
        let reply ←
          answered (fake.service completions) completions (.start 0 Contract.root Contract.language)
        let started :=
          match reply with
          | some (.ok reply) => reply.get? Started
          | _ => none
        saw (started == some { session := 1, encoding := .utf16, sync := .incremental })
            s!"{repr started}" },
    { name :=
        "a next with nothing to take stays pending, and completes once an open makes events, which it takes; a second next while one is pending is refused at its start"
      run := do
        let (_, service, completions) ← startedFake
        let (id, wait, taken) ← started service completions (.next 1)
        let pendingFirst := taken && !(← wait.isResolved)
        let (_, _, second) ← started service completions (.next 1)
        discard <| answered service completions openDocument
        let woken ← wait.isResolved
        let events ←
          match ← service.take id (Request.next 1).toPackage with
          | .ok reply =>
            pure ((reply.get? Batch).map (·.events))
          | .error _ =>
            pure none
        saw (pendingFirst && !second && woken && events == some Contract.opening)
            s!"pending first {pendingFirst}, second taken {second}, woken {woken}, events {repr events}" },
    { name :=
        "two hovers before a next give one hover event, the second's, and the model's cancels hold the first's number"
      run := do
        let (fake, service, completions) ← startedFake
        discard <| answered service completions openDocument
        discard <| eventsNow service completions
        let first :=
          askedNumber (← answered service completions (.hover 1 Contract.document Contract.hoverAt))
        let second :=
          askedNumber (← answered service completions (.hover 1 Contract.document Contract.hoverAt))
        let events ← eventsNow service completions
        let cancels := (← fake.session?).map (·.protocol.cancels)
        saw
            (first == some 1 && second == some 2 &&
              events == some #[.hover 2 .utf16 Contract.hoverContents Contract.hoverRange] &&
              cancels == some [1])
            s!"first {first}, second {second}, events {repr events}, cancels {cancels}" },
    -- Seen to bite once by hand, on 2026-11-28: with the model's close rule
    -- withdrawing every hover, or its hover rule only the same document's,
    -- this check fails.
    { name :=
        "with two documents open, a close of the other leaves a hover's answer live, and a hover of the other withdraws it: the events hold the first hover's answer, then only the third's"
      run := do
        let (fake, service, completions) ← startedFake
        let other := "/work/example/Other.lean"
        discard <| answered service completions openDocument
        discard <| answered service completions (.send 1 (.open other 1 Contract.fixed))
        discard <| eventsNow service completions
        let first :=
          askedNumber (← answered service completions (.hover 1 Contract.document Contract.hoverAt))
        discard <| answered service completions (.send 1 (.close other))
        let kept ← eventsNow service completions
        discard <| answered service completions (.send 1 (.open other 2 Contract.fixed))
        discard <| eventsNow service completions
        let second :=
          askedNumber (← answered service completions (.hover 1 Contract.document Contract.hoverAt))
        let third := askedNumber (← answered service completions (.hover 1 other Contract.hoverAt))
        let withdrawn ← eventsNow service completions
        let cancels := (← fake.session?).map (·.protocol.cancels)
        saw
            (first == some 1 && second == some 2 && third == some 3 &&
              kept == some #[.hover 1 .utf16 Contract.hoverContents Contract.hoverRange] &&
              withdrawn == some #[.hover 3 .utf16 Contract.hoverContents Contract.hoverRange] &&
              cancels == some [2])
            s!"first {first}, second {second}, third {third}, kept {repr kept}, withdrawn {repr withdrawn}, cancels {cancels}" },
    { name := "a close drops the document's diagnostics and hover answer not yet taken"
      run := do
        let (fake, service, completions) ← startedFake
        discard <| answered service completions openDocument
        discard <| answered service completions (.hover 1 Contract.document Contract.hoverAt)
        let closed ← answered service completions (.send 1 (.close Contract.document))
        let events ← eventsNow service completions
        let delivered := (← fake.session?).map (·.protocol.delivered)
        saw
            (closed.any (·.toOption.isSome) &&
              events == some #[.state .checking, .state .checked] &&
              delivered == some [])
            s!"events {repr events}, delivered {repr delivered}" },
    { name :=
        "a request of the server's is answered once, and shows in the trace as asked and answered; a second of the same id is not"
      run := do
        let (fake, _, _) ← startedFake
        fake.serverSends 1 [.ask 7]
        fake.serverSends 1 [.ask 7]
        let trace ← fake.trace
        let answers := (← fake.session?).map (·.protocol.answers)
        saw (trace.drop 3 == [.ask 7, .answer 7] && answers == some [7])
            s!"trace {repr trace}, answers {repr answers}" },
    { name :=
        "the server's own late publish wakes a parked next, and its crash hands over what came before and then ends the session exited, after which a request is refused"
      run := do
        let (fake, service, completions) ← startedFake
        discard <| answered service completions openDocument
        discard <| eventsNow service completions
        let (id, wait, _) ← started service completions (.next 1)
        fake.serverSends 1 [.publish Contract.document (some 1) #[]]
        let woken ← wait.isResolved
        let late ←
          match ← service.take id (Request.next 1).toPackage with
          | .ok reply =>
            pure ((reply.get? Batch).map (·.events))
          | .error _ =>
            pure none
        fake.serverSends 1 [.state .checking, .exit 1]
        let crashed ← eventsNow service completions
        let after ← answered service completions (.send 1 (.save Contract.document))
        let closed := (← fake.session?).map (·.protocol.closed)
        saw
            (woken && late == some #[.diagnostics Contract.document (some 1) .utf16 #[]] &&
              crashed == some #[.state .checking, .ended (.exited 1)] &&
              refusedReply after &&
              closed == some true)
            s!"woken {woken}, late {repr late}, crashed {repr crashed}" },
    { name :=
        "a server that exits at once refuses every later request before a next hands over its ended, and drops the answer it had not handed over"
      run := do
        let (fake, service, completions) ← startedFake
        discard <| answered service completions openDocument
        discard <| eventsNow service completions
        let asked ← answered service completions (.complete 1 1 Contract.document Contract.hoverAt)
        fake.exits 1 1
        let queued := (← fake.session?).map (·.queue)
        let refused ← answered service completions (.send 1 (.save Contract.document))
        let hover ← answered service completions (.hover 1 Contract.document Contract.hoverAt)
        let ended ← eventsNow service completions
        let later ← answered service completions (.next 1)
        let closed := (← fake.session?).map (·.protocol.closed)
        let replayed := (Protocol.replay (← fake.trace)).toOption.isSome
        saw
            (asked.any (·.toOption.isSome) && queued == some #[] && refusedReply refused &&
              refusedReply hover &&
              ended == some #[.ended (.exited 1)] &&
              later.isNone &&
              closed == some true &&
              replayed)
            s!"queued {repr queued}, ended {repr ended}, later {repr (later.map (·.toOption.isSome))}, replayed {replayed}" },
    -- Seen to bite once by hand, on 2026-11-28: with `Session.push`'s guard
    -- on the session's end taken out, the progress is handed over after
    -- `ended` and this check fails; with the `next`'s guard on the last
    -- event taken out, the `next` started while `ended` waits to be taken
    -- is taken, and it fails.
    { name :=
        "once an end's ended event is handed over, a next is refused, even before it is taken, and the server's own moves are dropped, so no event follows ended"
      run := do
        let (fake, service, completions) ← startedFake
        discard <| answered service completions openDocument
        discard <| eventsNow service completions
        let ended ← answered service completions (.end 1)
        let (id, wait, _) ← started service completions (.next 1)
        let (_, _, beforeTaken) ← started service completions (.next 1)
        let last ←
          match ← service.take id (Request.next 1).toPackage with
          | .ok reply =>
            pure ((reply.get? Batch).map (·.events))
          | .error _ =>
            pure none
        fake.serverSends 1 [.state .checking, .publish Contract.document (some 1) #[], .exit 1]
        let later ← answered service completions (.next 1)
        let session ← fake.session?
        saw
            (ended.any (·.toOption.isSome) && (← wait.isResolved) && !beforeTaken &&
              last == some #[.ended .shutDown] &&
              later.isNone &&
              session.map (·.outbox.isEmpty) == some true &&
              session.map (·.queue.isEmpty) == some true)
            s!"before taken {beforeTaken}, last {repr last}, later {repr (later.map (·.toOption.isSome))}, outbox {repr (session.map (·.outbox))}" },
    { name := "a withdrawn next is never completed, and the events go to the next one"
      run := do
        let (_, service, completions) ← startedFake
        let (id, wait, _) ← started service completions (.next 1)
        service.cancel id
        discard <| answered service completions openDocument
        let events ← eventsNow service completions
        saw (!(← wait.isResolved) && events == some Contract.opening) s!"events {repr events}" },
    { name :=
        "the fake is quiescent once nothing is pending, and a fresh fake is made anew by each make"
      run := do
        let (fake, service, completions) ← startedFake
        let (id, _, _) ← started service completions (.next 1)
        let busy ← fake.quiescent
        service.cancel id
        let idle ← fake.quiescent
        let fresh := Fake.fresh Fake.canonical
        let first ← fresh.make completions .atOnce
        let second ← fresh.make completions .atOnce
        discard <| answered first.service completions (.start 0 Contract.root Contract.language)
        let (_, _, waiting) ← started first.service completions (.next 1)
        let firstBusy ← first.quiescent
        let secondIdle ← second.quiescent
        let secondSession ←
          match
            ← answered second.service completions (.start 0 Contract.root Contract.language) with
          | some (.ok reply) =>
            pure ((reply.get? Started).map (·.session))
          | _ =>
            pure none
        saw (!busy && idle && waiting && !firstBusy && secondIdle && secondSession == some 1)
            s!"busy {!busy}, idle {idle}, first busy {!firstBusy}, second idle {secondIdle}, second session {secondSession}" },
    { name :=
        "the fake records each request it receives, in order, a session's start and end among them, each with the model state it arrived in"
      run := do
        let fake ← Fake.new
        let completions ← Editor.Job.Completions.new
        let service := fake.service completions
        let requests : List Request :=
          [.start 0 Contract.root Contract.language, openDocument,
            .send 1 (.change Contract.document 2 #[.whole Contract.fixed]),
            .send 1 (.save Contract.document), .hover 1 Contract.document Contract.hoverAt,
            .send 1 (.close Contract.document), .end 1]
        for request in requests do
          discard <| answered service completions request
          discard <| answered service completions (.next 1)
        let log ← fake.log
        let thread ← IO.getTID
        let handed := log.toList.filter fun (request, _, _) => !(request matches .next _)
        let stages := handed.map fun (_, state, _) => state.stage
        saw
            (handed.map (·.1) == requests && stages.head? == some .fresh &&
              stages.getLast? == some .running &&
              log.all (·.2.2 == thread) &&
              log.size == 2 * requests.length)
            s!"log {repr (log.map (·.1))}, stages {repr stages}" }]

end LspApiTest
