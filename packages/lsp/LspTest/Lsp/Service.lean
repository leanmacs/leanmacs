import Lsp.Service
import LspTest.Check

/-!
# Model tests: `Lsp/Service.lean`

`serviceChecks`: the service `lsp` over a binding written in the test,
which records each call and answers from a table: each request of
`lsp-api`'s vocabulary reaches the binding's own call with its arguments,
a change's list as the crate reads it; a request of another service is not
taken; a reply is read back as the request's own type, or refused; and a
binding that throws answers false or a refusal, never a panic. The test
driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open LspApi

/-- A binding that records each call it is handed and takes every request,
its replies read from `replies`. -/
def recording (calls : IO.Ref (Array String)) (replies : List (UInt64 × String)) : Lsp.Binding where
  start request child root language := do
    calls.modify (·.push s!"start {request} {child} {root} {language}")
    return true
  next request session := do
    calls.modify (·.push s!"next {request} {session}")
    return true
  «open» request session path version text := do
    calls.modify (·.push s!"open {request} {session} {path} {version} {repr text}")
    return true
  change request session path version changes := do
    calls.modify (·.push s!"change {request} {session} {path} {version} {repr changes}")
    return true
  save request session path := do
    calls.modify (·.push s!"save {request} {session} {path}")
    return true
  close request session path := do
    calls.modify (·.push s!"close {request} {session} {path}")
    return true
  hover request session path line character := do
    calls.modify (·.push s!"hover {request} {session} {path} {line} {character}")
    return true
  complete request session ticket path line character := do
    calls.modify (·.push s!"complete {request} {session} {ticket} {path} {line} {character}")
    return true
  resolve request session ticket completion index := do
    calls.modify (·.push s!"resolve {request} {session} {ticket} {completion} {index}")
    return true
  «end» request session := do
    calls.modify (·.push s!"end {request} {session}")
    return true
  take request := return (replies.find? (·.1 == request)).map (·.2)
  withdraw request := do
    calls.modify (·.push s!"withdraw {request}")
    return true
  flush request := calls.modify (·.push s!"flush {request}")

/-- A binding every call of which throws. -/
def throwing : Lsp.Binding where
  start _ _ _ _ := throw (IO.userError "start")
  next _ _ := throw (IO.userError "next")
  «open» _ _ _ _ _ := throw (IO.userError "open")
  change _ _ _ _ _ := throw (IO.userError "change")
  save _ _ _ := throw (IO.userError "save")
  close _ _ _ := throw (IO.userError "close")
  hover _ _ _ _ _ := throw (IO.userError "hover")
  complete _ _ _ _ _ _ := throw (IO.userError "complete")
  resolve _ _ _ _ _ := throw (IO.userError "resolve")
  «end» _ _ := throw (IO.userError "end")
  take _ := throw (IO.userError "take")
  withdraw _ := throw (IO.userError "withdraw")
  flush _ := throw (IO.userError "flush")

/-- The checks of the service over a binding. -/
def serviceChecks : List Check :=
  [{  name :=
        "each request of lsp-api's vocabulary reaches the binding's own call with its arguments, and a request of another service is not taken"
      run := do
        let calls ← IO.mkRef #[]
        let service := Lsp.jobService (recording calls [])
        let requests : List Request :=
          [.start 7 "/work/example" "lean", .next 1,
            .send 1 (.open "/work/example/Main.lean" 1 "a"),
            .send 1 (.change "/work/example/Main.lean" 2 #[.whole "b"]),
            .send 1 (.save "/work/example/Main.lean"), .send 1 (.close "/work/example/Main.lean"),
            .hover 1 "/work/example/Main.lean" { line := 0, character := 4 },
            .complete 1 5 "/work/example/Main.lean" { line := 0, character := 17 },
            .resolve 1 6 5 2, .«end» 1]
        let mut taken := true
        for (request, id) in requests.zip (List.range requests.length) do
          taken := taken && (← service.start id.toUInt64 request.toPackage)
        let other ← service.start 9 { service := "agents", operation := "next" }
        service.cancel 3
        service.flush 4
        let seen ← calls.get
        saw
            (taken && !other &&
              seen ==
                #["start 0 7 /work/example lean", "next 1 1",
                  "open 2 1 /work/example/Main.lean 1 \"a\"",
                  "change 3 1 /work/example/Main.lean 2 \"whole\\ttext=b\"",
                  "save 4 1 /work/example/Main.lean", "close 5 1 /work/example/Main.lean",
                  "hover 6 1 /work/example/Main.lean 0 4",
                  "complete 7 1 5 /work/example/Main.lean 0 17", "resolve 8 1 6 5 2", "end 9 1",
                  "withdraw 3", "flush 4"])
            s!"{seen}" },
    { name :=
        "a reply is read back as the request's own type, a hover's, a completion's and a resolve's `asked` alike; the crate's refusal, text that does not read and no reply at all are refused"
      run := do
        let calls ← IO.mkRef #[]
        let service :=
          Lsp.jobService
            (recording calls
              [(1, "asked\trequest=2"), (2, "refused\treason=the session 1 has ended"),
                (3, "asked\trequest=x")])
        let request := (Request.hover 1 "/w/Main.lean" { line := 0, character := 4 }).toPackage
        let asked ← service.take 1 request
        let refused ← service.take 2 request
        let garbled ← service.take 3 request
        let missing ← service.take 4 request
        let other ← service.take 1 { service := "agents", operation := "next" }
        let completed ←
          service.take 1
              (Request.complete 1 5 "/w/Main.lean" { line := 0, character := 4 }).toPackage
        let resolved ← service.take 1 (Request.resolve 1 6 5 0).toPackage
        let numberOf (reply : Editor.PackageReply) : Option Nat :=
          match reply with
          | .ok value => (value.get? Asked).map (·.request)
          | .error _ => none
        let number := numberOf asked
        let reason (reply : Editor.PackageReply) : Option String :=
          match reply with
          | .error (.refused reason) => some reason
          | _ => none
        saw
            (number == some 2 && numberOf completed == some 2 && numberOf resolved == some 2 &&
              reason refused == some "the session 1 has ended" &&
              (reason garbled).isSome &&
              (reason missing).isSome &&
              (reason other).isSome)
            s!"number {number}, refused {reason refused}, garbled {reason garbled}, missing {reason missing}" },
    { name := "a binding that throws answers false, or a refusal, never a panic"
      run := do
        let service := Lsp.jobService throwing
        let request := (Request.next 1).toPackage
        let started ← service.start 1 request
        let taken ← service.take 1 request
        service.cancel 1
        service.flush 2
        let refused :=
          match taken with
          | .error (.refused _) => true
          | _ => false
        saw (!started && refused) s!"started {started}, refused {refused}" }]

end LspTest
