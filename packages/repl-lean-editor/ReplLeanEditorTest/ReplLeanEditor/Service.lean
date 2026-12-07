import Editor.Job.Contract.Stepped
import ReplLeanEditor.Service
import ReplLeanEditorTest.Check

/-!
# Tests: `ReplLeanEditor/Service.lean`

`serviceChecks`: the service `repl-lean-editor` written in Lean. Every
request reads back from the arguments it is written as; made over a
completer the check records, a parked `next` completes on the transition
that queues an event, a cancel withdraws one and keeps the events queued
after it for the next `next`, and it is quiescent exactly when it holds no
wait; a request of a session it does not hold is answered with that
session's refusal as its own reply; and the job port's package contract
(`JobContract.packageProperties`) holds of the service made over the
stepped runner's pump (`JobContract.PackageStepped.madeRig`): `next 7` and
`next 8` of sessions it does not hold answered `no session 7` and `no
session 8`, and its parked request, a `next` of a session with nothing
queued, ended only by a cancel.
-/

namespace ReplLeanEditorTest

open Editor
open ReplLeanEditor

/-- Whether `reply` is the service's answer to a `next` of the session
`session` it does not hold. -/
def noSessionReply (session : Nat) (reply : Dynamic) : Bool :=
  match reply.get? Reply with
  | some (.batch (.error refusal)) => refusal == .noSession session
  | _ => false

/-- The service's subject for the package contract: two `next`s of sessions
it does not hold. -/
def serviceSubject : JobContract.PackageSubject :=
  { service := serviceName, request := (Request.next 7).toPackage
    answers := noSessionReply 7, other := (Request.next 8).toPackage
    otherAnswers := noSessionReply 8 }

/-- The service's parked request: a `next` of a session just made, with
nothing queued. -/
def serviceParked : JobContract.PackageParked :=
  { setup := [(Request.create { number := 1 } 1).toPackage], held := (Request.next 1).toPackage }

/-- One of each request, and of each argument each holds. -/
def everyRequest : List Request :=
  [.create { number := 3 } 2, .next 1, .input 1 "#eval 1 + 1\n#eval 2", .interrupt 1, .stop 1,
    .begin 1 2 3, .restarted 1 2 (.ok { slot := { number := 4 }, generation := 5 }),
    .restarted 1 2 (.error "no config environment yet"),
    .settle 1 2
      (.ran
        #[{ severity := .information, line := 1, column := 0, text := "2" },
          { severity := .warning, line := 2, column := 4, text := "careful" },
          { severity := .error, line := 3, column := 7, text := "unknown" }]
        { number := 6 } true),
    .settle 1 2 (.ran #[] { number := 6 } false), .settle 1 2 (.refused "no slot 6"),
    .result 1 2 (.ok none), .result 1 2 (.ok (some "notes.txt")), .result 1 2 (.error "refused")]

/-- The checks of `ReplLeanEditor/Service.lean`. -/
def serviceChecks : List Check :=
  [{  name := "every request of repl-lean-editor reads back from the arguments it is written as"
      run := do
        let failed :=
          everyRequest.filter fun request =>
            ((Request.ofPackage? request.toPackage).map (·.toPackage)) != some request.toPackage
        saw failed.isEmpty s!"{failed.map (·.toPackage.operation)}" },
    { name :=
        "a request of another service, or with arguments it does not write, is not the service's"
      run := do
        let other := { (Request.next 1).toPackage with service := "acp-repl" }
        let malformed := { (Request.next 1).toPackage with arguments := [.str "one"] }
        saw ((Request.ofPackage? other).isNone && (Request.ofPackage? malformed).isNone) "read" },
    { name :=
        "made over a completer the test records: an input's turn start is taken at once; a parked next completes on the settle that queues its items; a cancel withdraws a parked next and keeps the events queued after it; a request of a session it does not hold is answered with that refusal; and it is quiescent exactly when it holds no wait"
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
        let created ← ask 1 (.create { number := 0 } 1)
        let stepped ← ask 2 (.input 1 "#eval 1")
        let first ← ask 3 (.next 1)
        let parked ← ask 4 (.next 1)
        let heldWhileParked := !(← made.quiescent)
        discard <| ask 5 (.begin 1 1 1)
        let notYet := !(← completed.get).contains 4
        discard <|
            ask 6
              (.settle 1 1
                (.ran #[{ severity := .information, line := 1, column := 0, text := "1" }]
                  { number := 1 } false))
        let woken := (← completed.get).contains 4
        let taken ← service.take 4 (Request.next 1).toPackage
        let cancelled ← ask 7 (.next 1)
        service.cancel 7
        discard <| ask 8 (.input 1 "#eval 2")
        let cancelNotWoken := !(← completed.get).contains 7
        let kept ← ask 9 (.next 1)
        let unknown ← ask 10 (.input 9 "x")
        let createdOk :=
          match created with
          | some (.created 1) => true
          | _ => false
        let steppedOk :=
          match stepped with
          | some (.step (.ok { evaluate := some (1, "#eval 1"), .. })) => true
          | _ => false
        let firstOk :=
          match first with
          | some (.batch (.ok { events := #[.turnStarted] })) => true
          | _ => false
        let takenOk :=
          match taken with
          | .ok reply =>
            match reply.get? Reply with
            |
            some
                (.batch
                  (.ok
                    {
                      events :=
                        #[.add { id := "1/1", kind := .output, content := .plain "1" },
                          .turnEnded .completed] })) =>
              true
            | _ => false
          | .error _ => false
        let keptOk :=
          match kept with
          | some (.batch (.ok { events := #[.turnStarted] })) => true
          | _ => false
        let unknownOk :=
          match unknown with
          | some (.step (.error (.noSession 9))) => true
          | _ => false
        let checks :=
          [createdOk, steppedOk, firstOk, parked.isNone, heldWhileParked, notYet, woken, takenOk,
            cancelled.isNone, cancelNotWoken, keptOk, unknownOk, ← made.quiescent]
        saw (checks.all id) s!"{checks}" },
    { name :=
        "the package contract holds of repl-lean-editor made over the stepped runner's pump: next 7 and next 8 answered no session as replies, and a parked next ended only by a cancel"
      run := do
        let failed ←
          JobContract.packageFailures
              [JobContract.PackageStepped.madeRig Service.maker serviceSubject serviceParked]
        saw failed.isEmpty s!"{failed}" }]

end ReplLeanEditorTest
