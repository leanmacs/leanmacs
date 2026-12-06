import ReplApiTest.Check
import ReplApiTest.Fake.Service

/-!
# Model tests: `ReplApiTest/Fake/Service.lean`

`serviceChecks`: the fake backend's service, at the port the runner reaches
it through, over a table of waits whose completions it finishes at once:
each request read back as written, a start's tag and buffer among them,
and a malformed one refused; each start recorded with its tag and
buffer (`Fake.starts`); a `next`
completed at once when its session has events, and a pending one on a step
or an order; a withdrawn `next` never completed; two backends' sessions
kept apart; a query answered with the script's candidates; and a fresh
fake (`Fake.fresh`) made anew by each make, so no run sees another's
sessions. The test driver's root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi

/-- A request of the fake's port, started as a fresh wait of `completions`:
the wait's id and promise, and whether it was taken. -/
def startedAt (service : Editor.PackageService) (completions : Editor.Job.Completions)
    (request : Fake.Request) : IO (UInt64 × IO.Promise Editor.Job.Completion × Bool) := do
  let (id, wait) ← completions.register
  return (id, wait, ← service.start id request.toPackage)

/-- The reply to the wait `id` of `request`, read as the fake's. -/
def replyOf (service : Editor.PackageService) (id : UInt64) (request : Fake.Request) :
    IO (Option Fake.Reply) := do
  match ← service.take id request.toPackage with
  | .ok reply =>
    return reply.get? Fake.Reply
  | .error _ =>
    return none

/-- Starts `request`, and takes its reply if its wait has ended. -/
def answeredAt (service : Editor.PackageService) (completions : Editor.Job.Completions)
    (request : Fake.Request) : IO (Option Fake.Reply) := do
  let (id, wait, taken) ← startedAt service completions request
  if taken && (← wait.isResolved) then
    return ← replyOf service id request
  return none

/-- The events of a batch reply. -/
def eventsOf : Option Fake.Reply → Option (Array Event)
  | some (.batch (.ok batch)) => some batch.events
  | _ => none

/-- A fake of `echo` as `lean` and `rich` as `agent`, its port over a fresh
table. -/
def servedFake : IO (Fake × Editor.PackageService × Editor.Job.Completions) := do
  let fake ← Fake.new #[("lean", Fake.echo), ("agent", Fake.rich)]
  let completions ← Editor.Job.Completions.new
  return (fake, fake.service completions, completions)

/-- The checks of the fake's service. -/
def serviceChecks : List Check :=
  [{  name :=
        "each request of the fake's service reads back as it was written, and a malformed one is refused"
      run := do
        let requests : List Fake.Request :=
          [.start "lean" { context := .editor },
            .start "lean"
              { context := .directory "/work/example", resume := some "fake-session-1" },
            .start "agent" { context := .workspace "/work/project" },
            .start "agent"
              { context := .workspace "/work/project", resume := some "fake-session-1"
                tag := some "record 1", buffer := some 7 },
            .start "agent" { context := .workspace "/work/project", buffer := some 3 },
            .next "lean" 2, .order "lean" 1 (.input "1 + 1"), .order "lean" 1 .interrupt,
            .order "lean" 1 .stop, .ask "agent" 3 (.complete "#ev" 3), .step "agent" 4]
        let back := requests.map fun request => Fake.Request.ofPackage? request.toPackage
        let (_, service, completions) ← servedFake
        let (id, _) ← completions.register
        let malformed : Editor.PackageRequest :=
          { service := Fake.serviceName, operation := "order",
            arguments := [.str "lean", .str "x"] }
        let takenMalformed ← service.start id malformed
        saw
            (back == requests.map some && Fake.Request.ofPackage? malformed == none &&
              !takenMalformed)
            (repr back).pretty },
    { name :=
        "a next completes at once when its session has events, and a pending one completes once a step, or an order, queues some"
      run := do
        let (fake, service, completions) ← servedFake
        discard <| answeredAt service completions (.start "lean" { context := .editor })
        let ordered ← answeredAt service completions (.order "lean" 1 (.input "1 + 1"))
        let first ← answeredAt service completions (.next "lean" 1)
        let (id, wait, _) ← startedAt service completions (.next "lean" 1)
        let parked := !(← wait.isResolved)
        fake.step "lean" 1
        let woken ← wait.isResolved
        let second ← replyOf service id (.next "lean" 1)
        let (stopId, stopWait, _) ← startedAt service completions (.next "lean" 1)
        let parkedAgain := !(← stopWait.isResolved)
        discard <| answeredAt service completions (.order "lean" 1 .stop)
        let stopped ← replyOf service stopId (.next "lean" 1)
        saw
            ((ordered matches some (.ordered (.ok ()))) &&
              eventsOf first ==
                some #[.turnStarted, .add (Fake.plainItem "out-1" .output "1 + 1")] &&
              parked &&
              woken &&
              eventsOf second == some #[.turnEnded .completed] &&
              parkedAgain &&
              eventsOf stopped == some #[.ended .stopped] &&
              (← fake.quiescent))
            s!"{(repr (eventsOf first)).pretty}, {(repr (eventsOf second)).pretty}, {(repr (eventsOf stopped)).pretty}" },
    { name := "a withdrawn next is never completed, and leaves the fake holding nothing"
      run := do
        let (fake, service, completions) ← servedFake
        discard <| answeredAt service completions (.start "lean" { context := .editor })
        let (id, wait, _) ← startedAt service completions (.next "lean" 1)
        service.cancel id
        discard <| answeredAt service completions (.order "lean" 1 (.input "1 + 1"))
        fake.step "lean" 1
        saw (!(← wait.isResolved) && (← fake.quiescent)) "the withdrawn next completed" },
    { name :=
        "two backends' sessions are kept apart: each numbers its own, and an order to one wakes no next of the other"
      run := do
        let (_, service, completions) ← servedFake
        let lean ← answeredAt service completions (.start "lean" { context := .editor })
        let agent ← answeredAt service completions (.start "agent" { context := .workspace "/w" })
        let (_, agentWait, _) ← startedAt service completions (.next "agent" 1)
        discard <| answeredAt service completions (.order "lean" 1 (.input "x"))
        let leanEvents ← answeredAt service completions (.next "lean" 1)
        let unknown ← answeredAt service completions (.start "python" { context := .editor })
        saw
            ((lean matches some (.started (.ok { session := 1, .. }))) &&
              (agent matches some (.started (.ok { session := 1, .. }))) &&
              !(← agentWait.isResolved) &&
              eventsOf leanEvents ==
                some #[.turnStarted, .add (Fake.plainItem "out-1" .output "x")] &&
              (unknown matches some (.started (.error (.refused _)))))
            (repr (eventsOf leanEvents)).pretty },
    { name :=
        "a query of a session of the completing backend is answered at once with the script's candidates and their annotations"
      run := do
        let fake ← Fake.new #[("lean", Fake.completing)]
        let completions ← Editor.Job.Completions.new
        let service := fake.service completions
        discard <| answeredAt service completions (.start "lean" { context := .editor })
        let answer ← answeredAt service completions (.ask "lean" 1 (.complete "#ev" 3))
        saw
            ((match answer with
              | some (.completed (.ok (some completion))) => completion == Fake.evCandidates
              | _ => false) &&
              (← fake.quiescent))
            (repr
                (answer.map fun
                  | .completed reply => reply
                  | _ => .error (.refused "not a completion"))).pretty },
    { name :=
        "a fresh fake is made anew by each make: each starts holding nothing, and a session started on one is not seen by the next"
      run := do
        let fresh := Fake.fresh #[("lean", Fake.echo)]
        let completions ← Editor.Job.Completions.new
        let first ← fresh.make completions .atOnce
        let second ← fresh.make completions .atOnce
        let idle ← second.quiescent
        let started ← answeredAt first.service completions (.start "lean" { context := .editor })
        let again ← answeredAt second.service completions (.start "lean" { context := .editor })
        let taken ← answeredAt second.service completions (.next "lean" 2)
        saw
            (fresh.name == Fake.serviceName && idle &&
              (started matches some (.started (.ok { session := 1, .. }))) &&
              (again matches some (.started (.ok { session := 1, .. }))) &&
              (taken matches some (.batch (.error (.noSession 2)))) &&
              (← first.quiescent) &&
              (← second.quiescent))
            "fresh" },
    { name :=
        "the fake records each start it is handed, with its backend, context, resume, tag and buffer"
      run := do
        let (fake, service, completions) ← servedFake
        let how : Start :=
          { context := .workspace "/work/project", tag := some "record 1", buffer := some 4 }
        discard <| answeredAt service completions (.start "agent" how)
        discard <| answeredAt service completions (.start "lean" { context := .editor })
        let starts ← fake.starts
        saw (starts == #[("agent", how), ("lean", { context := .editor })]) (repr starts).pretty }]

end ReplApiTest
