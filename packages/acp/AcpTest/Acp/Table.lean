import Acp.Table
import AcpTest.Acp.Permissions.Queue
import AcpTest.Acp.Table.List

/-!
# Model tests: `Acp/Table.lean`

`liveRowChecks`: the one rule the agents list's row and its keys read for
an agent's conversation and its request. The live conversation of an agent
(`liveOf`) is the one of its number that has not ended, so an ended one is
none and `running` says no; the request a row shows and `a` answers
(`rowRequest`) is the first pending request of that conversation, none
for an ended conversation or one with nothing pending; and the row's
permission cell (`shownOf`) is that request's title. The test driver's
root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest

/-- The checks of `Acp/Table.lean`. -/
def liveRowChecks : List Check :=
  [{  name :=
        "the live conversation of an agent is the one of its number that has not ended; an ended one is none and does not run"
      run := do
        let ended := { numbered 1 with ended := some "stopped" }
        let live := numbered 2
        let conversations := #[ended, live]
        saw
            ((Acp.Table.liveOf conversations 1).isNone && !Acp.Table.running conversations 1 &&
              ((Acp.Table.liveOf conversations 2).map (·.number)) == some 2 &&
              Acp.Table.running conversations 2 &&
              (Acp.Table.liveOf conversations 3).isNone)
            s!"{repr ((Acp.Table.liveOf conversations 2).map (·.number))}" },
    { name :=
        "the request a row shows and a answers is the first pending one of the live conversation, its title the row's permission cell; none when ended or nothing is pending"
      run := do
        let two :=
          { askedBatch with
            events :=
              askedBatch.events.push (.permission 2 (some 1) Fake.editAsked Fake.adapterOptions) }
        let firstAnswered := (numbered 1 two).answered 1 "allow-once"
        let conversations :=
          #[numbered 1 two, { numbered 2 with ended := some "stopped" }, firstAnswered]
        let first := Acp.Table.rowRequest conversations 1
        let shown :=
          Acp.Table.shownOf conversations (fun _ => none) none
            { (agentRecord 1) with location := .local "/work/example" }
        let afterAnswer := Acp.Table.rowRequest #[firstAnswered] 1
        saw
            ((first.map fun (conversation, request) => (conversation.number, request.ticket)) ==
                some (1, 1) &&
              shown.permission == first.map (·.2.call.title) &&
              shown.permission.isSome &&
              (Acp.Table.rowRequest conversations 2).isNone &&
              (afterAnswer.map (·.2.ticket)) == some 2 &&
              (Acp.Table.rowRequest
                  #[(numbered 3 two).answered 1 "allow-once" |>.answered 2 "reject"] 3).isNone)
            s!"first {repr (first.map (·.2.ticket))}; shown {shown.permission}; after {repr (afterAnswer.map (·.2.ticket))}" }]

end AcpTest
