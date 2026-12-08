import Editor.Job.Contract.Stepped
import ReplLeanProject.Service
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Service.lean`

`serviceChecks`: the service `repl-lean-project` written in Lean. Every
request reads back from the arguments it is written as; made over a
completer the check records, a parked `next` completes on the transition
that queues an event, a parked `take` completes with the held input's
command once the child is ready, and another completes `done` on a stop, a
cancel withdraws only its own wait, and it is quiescent exactly when it
holds no wait; a request of a session it does not hold is answered with
that session's refusal as its own reply; and the job port's package
contract (`JobContract.packageProperties`) holds of the service made over
the stepped runner's pump (`JobContract.PackageStepped.madeRig`): `next 7`
and `next 8` of sessions it does not hold answered `no session 7` and `no
session 8`, and its parked request, a `next` of a session with nothing
queued, ended only by a cancel.
-/

namespace ReplLeanProjectTest

open Editor
open ReplLeanProject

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
  { setup := [(Request.create "/work/p").toPackage], held := (Request.next 1).toPackage }

/-- One of each request. -/
def everyRequest : List Request :=
  [.create "/work/p", .next 1, .input 1 "#eval 1\n#eval 2", .interrupt 1, .stop 1, .begin 1 2,
    .ready 1 2, .take 1 2, .answered 1 2 "{\"env\": 0}", .failed 1 2 "it exited with status 1"]

/-- A service made over a completer the check records, and that record. -/
structure Recorded where
  /-- The service as made. -/
  made : PackageService.Made
  /-- The waits it completed, oldest first. -/
  completed : IO.Ref (Array UInt64)

/-- A fresh service over a recording completer. -/
def recorded : IO Recorded := do
  let completed ← IO.mkRef (#[] : Array UInt64)
  let made ← Service.maker.make fun id => completed.modify (·.push id)
  return { made, completed }

namespace Recorded

/-- Takes the reply of the wait `id`, started as `request`. -/
def took (service : Recorded) (id : UInt64) (request : Request) : IO (Option Reply) := do
  match ← service.made.service.take id request.toPackage with
  | .ok reply =>
    return reply.get? Reply
  | .error _ =>
    return none

/-- Starts `request` as the wait `id`: its reply when it completed at once,
taken; none when it parked. -/
def ask (service : Recorded) (id : UInt64) (request : Request) : IO (Option Reply) := do
  discard <| service.made.service.start id request.toPackage
  if (← service.completed.get).contains id then
    service.took id request
  else
    return none

/-- Whether the wait `id` was completed. -/
def completedNow (service : Recorded) (id : UInt64) : IO Bool := do
  return (← service.completed.get).contains id

end Recorded

/-- Whether `reply` is a take's answer `taken`. -/
def takenAs (reply : Option Reply) (taken : Taken) : Bool :=
  match reply with
  | some (.taken (.ok found)) => found == taken
  | _ => false

/-- The checks of `ReplLeanProject/Service.lean`. -/
def serviceChecks : List Check :=
  [{  name := "every request of repl-lean-project reads back from the arguments it is written as"
      run := do
        let failed :=
          everyRequest.filter fun request => Request.ofPackage? request.toPackage != some request
        saw failed.isEmpty s!"{failed.map (·.toPackage.operation)}" },
    { name :=
        "a request of another service, or with arguments it does not write, is not the service's"
      run := do
        let other := { (Request.next 1).toPackage with service := "repl-lean-editor" }
        let malformed := { (Request.next 1).toPackage with arguments := [.str "one"] }
        saw ((Request.ofPackage? other).isNone && (Request.ofPackage? malformed).isNone) "read" },
    { name :=
        "made over a completer the test records: an input's turn start is taken at once; the child's take parks until its probe is answered, then hands the input; a parked next completes on the answer that queues its items; and it is quiescent exactly when it holds no wait"
      run := do
        let service ← recorded
        let created ← service.ask 1 (.create "/work/p")
        let begun ← service.ask 2 (.begin 1 1)
        let input ← service.ask 3 (.input 1 "#eval 1")
        let first ← service.ask 4 (.next 1)
        let takeParked ← service.ask 5 (.take 1 1)
        let notYet := !(← service.completedNow 5)
        discard <| service.ask 6 (.ready 1 1)
        let takeWoken ← service.completedNow 5
        let taken ← service.took 5 (.take 1 1)
        let nextParked ← service.ask 7 (.next 1)
        let heldWhileParked := !(← service.made.quiescent)
        discard <|
            service.ask 8
              (.answered 1 1
                "{\"messages\": [{\"severity\": \"info\", \"pos\": {\"line\": 1, \"column\": 0}, \"data\": \"1\"}], \"env\": 1}")
        let nextWoken ← service.completedNow 7
        let batch ← service.took 7 (.next 1)
        let createdOk :=
          match created with
          | some (.created 1) => true
          | _ => false
        let begunOk :=
          match begun with
          | some (.begun (.ok (some "/work/p"))) => true
          | _ => false
        let inputOk :=
          match input with
          | some (.done (.ok ())) => true
          | _ => false
        let firstOk :=
          match first with
          | some (.batch (.ok { events := #[.turnStarted] })) => true
          | _ => false
        let batchOk :=
          match batch with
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
        let checks :=
          [createdOk, begunOk, inputOk, firstOk, takeParked.isNone, notYet, takeWoken,
            takenAs taken (.command "{\"cmd\":\"#eval 1\"}\n\n"), nextParked.isNone,
            heldWhileParked, nextWoken, batchOk, ← service.made.quiescent]
        saw (checks.all id) s!"{checks}" },
    { name :=
        "a parked take completes done on a stop, and on an interrupt that moves the session to the next epoch, and a take of the new epoch then waits for its child's probe"
      run := do
        let service ← recorded
        discard <| service.ask 1 (.create "/work/p")
        discard <| service.ask 2 (.ready 1 1)
        let parked ← service.ask 3 (.take 1 1)
        discard <| service.ask 4 (.input 1 "#eval 1")
        let handed ← service.took 3 (.take 1 1)
        let again ← service.ask 5 (.take 1 1)
        let interrupt ← service.ask 6 (.interrupt 1)
        let staleWoken ← service.completedNow 5
        let stale ← service.took 5 (.take 1 1)
        let fresh ← service.ask 7 (.take 1 2)
        discard <| service.ask 8 (.stop 1)
        let stoppedWoken ← service.completedNow 7
        let stopped ← service.took 7 (.take 1 2)
        let begun ← service.ask 9 (.begin 1 2)
        let interruptOk :=
          match interrupt with
          | some (.step (.ok { start := some (2, "/work/p"), kill := false })) => true
          | _ => false
        let begunOk :=
          match begun with
          | some (.begun (.ok none)) => true
          | _ => false
        let checks :=
          [parked.isNone, takenAs handed (.command "{\"cmd\":\"#eval 1\"}\n\n"), again.isNone,
            interruptOk, staleWoken, takenAs stale .done, fresh.isNone, stoppedWoken,
            takenAs stopped .done, begunOk, ← service.made.quiescent]
        saw (checks.all id) s!"{checks}" },
    { name := "a cancel withdraws a parked take and keeps the rest"
      run := do
        let service ← recorded
        discard <| service.ask 1 (.create "/work/p")
        discard <| service.ask 2 (.ready 1 1)
        let parked ← service.ask 3 (.take 1 1)
        service.made.service.cancel 3
        discard <| service.ask 4 (.input 1 "#eval 1")
        let notWoken := !(← service.completedNow 3)
        let next ← service.ask 5 (.take 1 1)
        saw
            (parked.isNone && notWoken && takenAs next (.command "{\"cmd\":\"#eval 1\"}\n\n") &&
              (← service.made.quiescent))
            "withdrawn" },
    { name := "a request of a session it does not hold is answered with that refusal, in its kind"
      run := do
        let service ← recorded
        let input ← service.ask 1 (.input 9 "x")
        let take ← service.ask 2 (.take 9 1)
        let begin ← service.ask 3 (.begin 9 1)
        let ok :=
          (match input with
            | some (.done (.error (.noSession 9))) => true
            | _ => false) &&
            (match take with
            | some (.taken (.error (.noSession 9))) => true
            | _ => false) &&
            match begin with
            | some (.begun (.error (.noSession 9))) => true
            | _ => false
        saw ok "not refused" },
    { name :=
        "the package contract holds of repl-lean-project made over the stepped runner's pump: next 7 and next 8 answered no session as replies, and a parked next ended only by a cancel"
      run := do
        let failed ←
          JobContract.packageFailures
              [JobContract.PackageStepped.madeRig Service.maker serviceSubject serviceParked]
        saw failed.isEmpty s!"{failed}" }]

end ReplLeanProjectTest
