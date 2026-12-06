import Acp.Repl.Permit
import AcpTest.Check
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Repl/Permit.lean`

`replPermitChecks`: what the policy and the audit log read of a REPL
session's batch, pure. A batch with no permission request, withdrawal or
end gives no permit; one with a request gives the conversation kept to its
number, agent, workspace, session id, end and pending requests, with the
batch; and a permit reads back from the arguments it is written as.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Repl

/-- A REPL session's conversation in `/work/example`, open, its first
prompt sent, ticket 1 answered and ticket 2 pending. -/
def permitConversation : Acp.Conversation :=
  let opened :=
    (({ number := 3, agent := "claude-code", location := .local "/work/example" } :
              Acp.Conversation).opened
          { session := 1, sessionId := "sess-0001" }).prompted
      "ask"
  let asked :=
    opened.applyBatch
      {
        events :=
          #[.chunk (some "msg-1") "Asking.",
            .permission 1 (some 1) Fake.editAsked Fake.adapterOptions,
            .permission 2 (some 1) Fake.editAsked Fake.adapterOptions] }
  asked.answered 1 "allow-once"

/-- The checks of `Acp/Repl/Permit.lean`. -/
def replPermitChecks : List Check :=
  [{  name :=
        "a batch with no permission request, withdrawal or end gives no permit; one with a request, a withdrawal or an end gives one"
      run := do
        let quiet : Batch := { events := #[.chunk (some "msg-1") "Hi", .title "t"] }
        let asking : Batch :=
          { events := #[.permission 2 (some 1) Fake.editAsked Fake.adapterOptions] }
        let withdrawing : Batch := { events := #[.withdrawn 2] }
        let ending : Batch := { events := #[.ended (.exited 0)] }
        saw
            ((Permit.of? permitConversation quiet).isNone &&
              [asking, withdrawing, ending].all fun batch =>
                (Permit.of? permitConversation batch).isSome)
            "" },
    { name :=
        "a permit keeps the conversation's number, agent, workspace, session id and end, and its pending requests alone, so the policy and the audit log read it as the chat's"
      run := do
        let batch : Batch :=
          { events := #[.permission 2 (some 1) Fake.editAsked Fake.adapterOptions] }
        match Permit.of? permitConversation batch with
        | none =>
          saw false "no permit"
        | some permit =>
          let kept := permit.conversation
          saw
              (kept.number == 3 && kept.agent == "claude-code" && kept.root == "/work/example" &&
                kept.sessionId == some "sess-0001" &&
                kept.ended.isNone &&
                kept.pending == permitConversation.pending &&
                kept.pending == #[2] &&
                kept.items.size == 1 &&
                permit.batch == batch)
              s!"{repr kept}" },
    { name := "a permit reads back from the arguments it is written as, ended or not"
      run := do
        let batches : List Batch :=
          [{ events := #[.permission 2 (some 1) Fake.editAsked Fake.adapterOptions] },
            { events := #[.withdrawn 2, .ended (.exited 1)] }]
        let failed :=
          batches.filter fun batch =>
            let conversation :=
              if batch.events.any (· matches .ended _) then permitConversation.applyBatch batch
              else permitConversation
            match Permit.of? conversation batch with
            | some permit => Permit.ofArguments? permit.toArguments != some permit
            | none => true
        saw failed.isEmpty s!"{failed.length} failed" }]

end AcpTest
