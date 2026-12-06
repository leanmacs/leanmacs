import Acp.Repl.Service
import AcpTest.Check
import AgentsApiTest.Fake
import Editor.Job.Contract.Stepped

/-!
# Model tests: `Acp/Repl/Service.lean`

`replServiceChecks`: the service `acp-repl` written in Lean. Every request
reads back from the arguments it is written as; made over a completer the
check records, its waits complete on the changes that free them, a cancel
withdraws one and keeps the events queued after it for the next `next`,
and it is quiescent exactly when it holds none; and the job port's package
contract (`JobContract.packageProperties`) holds of the service made over
the stepped runner's pump (`JobContract.PackageStepped.madeRig`): its
subject's requests, `next 7` and `next 8` of sessions it does not hold, are
answered at once with the refusals `no session 7` and `no session 8` as its
own replies, and its parked request, a `next` of a session with nothing
queued, ends only by a cancel, which leaves the service holding no wait.
-/

namespace AcpTest

open Editor
open AgentsApiTest
open Acp.Repl

/-- Whether `reply` is the service's answer to a `next` of the session
`session` it does not hold. -/
def noSessionReply (session : Nat) (reply : Dynamic) : Bool :=
  match reply.get? Reply with
  | some (.batch (.error refusal)) => refusal == .noSession session
  | _ => false

/-- The service's subject for the package contract: two `next`s of sessions
it does not hold. -/
def replSubject : JobContract.PackageSubject :=
  { service := serviceName, request := (Request.next 7).toPackage
    answers := noSessionReply 7, other := (Request.next 8).toPackage
    otherAnswers := noSessionReply 8 }

/-- The service's parked request: a `next` of a session just minted, with
nothing queued. -/
def replParked : JobContract.PackageParked :=
  { setup :=
      [(Request.create "claude-code" "/work/example" none).toPackage,
        (Request.opened 1 { session := 1, sessionId := "sess-0001" } false).toPackage]
    held := (Request.next 1).toPackage }

/-- One of each request. -/
def everyRequest : List Request :=
  [.create "claude-code" "/work/example" none,
    .create "claude-code" "/work/example" (some "sess-0001"),
    .opened 1 { session := 2, sessionId := "sess-0001", mode := some "mode-auto" } true,
    .refused 1 "no", .awaitOpened 1, .next 1,
    .apply 1 #[.chunk (some "msg-1") "Do", .toolCall Fake.editPending, .turnEnded 1 "end_turn"],
    .rendered 1 #[(1, { text := "drawn\n" }), (2, {})], .prompted 1 "Read notes.txt.",
    .sent 1 (some 1), .sent 1 none, .promptRefused 1 "busy", .interrupt 1, .stop 1, .lost 1 "gone",
    .answer 1 2 "allow-once", .answered 1 2 "allow-once"]

/-- The checks of `Acp/Repl/Service.lean`. -/
def replServiceChecks : List Check :=
  [{  name := "every request of acp-repl reads back from the arguments it is written as"
      run := do
        let failed :=
          everyRequest.filter fun request =>
            ((Request.ofPackage? request.toPackage).map (·.toPackage)) != some request.toPackage
        saw failed.isEmpty s!"{failed.map (·.toPackage.operation)}" },
    { name :=
        "made over a completer the test records: a parked next completes on apply and on stop, awaitOpened on opened and on refused, a request after the end is refused ended, a cancel withdraws a parked next and keeps the events queued after it, and it is quiescent exactly when it holds no wait"
      run := do
        let completed ← IO.mkRef (#[] : Array UInt64)
        let made ← Service.maker.make fun id => completed.modify (·.push id)
        let service := made.service
        let ask (id : UInt64) (request : Request) : IO (Option Reply) := do
          discard <| service.start id request.toPackage
          if (← completed.get).contains id then
            match ← service.take id request.toPackage with
            | .ok reply =>
              return reply.get? Reply
            | .error _ =>
              return none
          else
            return none
        let isNone (reply : Option Reply) := reply.isNone
        discard <| ask 1 (.create "claude-code" "/work/example" none)
        discard <| ask 2 (.create "claude-code" "/work/example" (some "sess-9"))
        let awaiting ← ask 3 (.awaitOpened 1)
        let refusedWait ← ask 4 (.awaitOpened 2)
        let quietWhileHeld := !(← made.quiescent)
        discard <| ask 5 (.opened 1 { session := 1, sessionId := "sess-0001" } false)
        discard <| ask 6 (.refused 2 "none")
        let openedWoken := (← completed.get).contains 3 && (← completed.get).contains 4
        let started ← service.take 3 (Request.awaitOpened 1).toPackage
        let refusedStart ← service.take 4 (Request.awaitOpened 2).toPackage
        let parked ← ask 7 (.next 1)
        discard <| ask 8 (.prompted 1 "x")
        discard <| ask 9 (.apply 1 #[.chunk (some "m") "Hi"])
        let appliedWoken := (← completed.get).contains 7
        discard <| service.take 7 (Request.next 1).toPackage
        let cancelled ← ask 10 (.next 1)
        service.cancel 10
        discard <| ask 11 (.apply 1 #[.chunk (some "m") "Hi there"])
        let cancelNotWoken := !(← completed.get).contains 10
        let kept ← ask 12 (.next 1)
        let keptOk :=
          match kept with
          | some (.batch (.ok { events := #[.append "1/message/m" "Hi there"] })) => true
          | _ => false
        let stopParked ← ask 13 (.next 1)
        discard <| ask 14 (.stop 1)
        let stopWoken := (← completed.get).contains 13
        discard <| service.take 13 (Request.next 1).toPackage
        let afterEnd ← ask 15 (.prompted 1 "y")
        let startedOk :=
          match started with
          | .ok reply =>
            match reply.get? Reply with
            | some (.started (.ok { session := 1, resumeId := some "sess-0001" })) => true
            | _ => false
          | .error _ => false
        let refusedOk :=
          match refusedStart with
          | .ok reply =>
            match reply.get? Reply with
            | some (.started (.error (.cannotResume "sess-9"))) => true
            | _ => false
          | .error _ => false
        let endedOk :=
          match afterEnd with
          | some (.agents (.error .ended)) => true
          | _ => false
        let checks :=
          [isNone awaiting, isNone refusedWait, quietWhileHeld, openedWoken, startedOk, refusedOk,
            isNone parked, appliedWoken, isNone cancelled, cancelNotWoken, keptOk,
            isNone stopParked, stopWoken, endedOk, ← made.quiescent]
        saw (checks.all id) s!"{checks}" },
    { name :=
        "the package contract holds of acp-repl made over the stepped runner's pump: next 7 and next 8 answered no session as replies, and a parked next ended only by a cancel"
      run := do
        let failed ←
          JobContract.packageFailures
              [JobContract.PackageStepped.madeRig Service.maker replSubject replParked]
        saw failed.isEmpty s!"{failed}" }]

end AcpTest
