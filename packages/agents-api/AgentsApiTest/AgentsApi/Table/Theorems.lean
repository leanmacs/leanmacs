import AgentsApi.Table

/-!
# What is proved of the agent table

Activity never feeds attention (`AgentsApi/Table.lean`): a record's
attention reads only its pending tickets, its prompt on its way, its turn
in flight and its unread mark, so neither its work nor its stall changes
it, and the stall watchdog's verdict, which changes only the stall, keeps
it. `lake build` checks them: the test library `AgentsApiTest` is a
default target of the package. Each theorem's axioms are pinned below it
(`#print axioms`), so a proof that came to need another axiom, `sorryAx`
among them, fails the build. `stalled_keeps_attention` names
`AgentRecord.apply`, so it carries the axioms of what the reducer calls:
since a rename trims the name and a chunk builds the last line
(agent-launcher-and-list phase 2), that is the core library's string
functions (`String.trimAscii`, `String.length`), which depend on
`Classical.choice` and `Quot.sound`; the proof itself adds only `propext`.

- `attention_ignores_activity`: a record's work and stall do not change its
  attention.
- `stalled_keeps_attention`: the watchdog's verdict keeps a record's
  attention.
- `session_facts_keep_attention`: the facts the agents list reads (the last
  activity, the last line and the message it is built from, the user's
  name, archived) do not change a record's attention.
-/

namespace AgentsApiTest.AgentsApi.Table

open _root_.AgentsApi

/-- A record's work and stall do not change its attention. -/
theorem attention_ignores_activity (record : AgentRecord) (work : Array WorkItem) (stalled : Bool) :
    ({ record with
          work, stalled }).attention =
      record.attention :=
  rfl

/-- The stall watchdog's verdict keeps a record's attention. -/
theorem stalled_keeps_attention (record : AgentRecord) (heard : Nat) :
    (record.apply (.stalled heard)).attention = record.attention := by
  simp only [AgentRecord.apply]
  split <;> rfl

/-- The facts the agents list reads do not change a record's attention. -/
theorem session_facts_keep_attention (record : AgentRecord) (lastActivity : Option Nat)
    (lastLine userName : Option String) (archived : Bool) (line : MessageLine) :
    ({ record with
          lastActivity, lastLine, userName, archived, line }).attention =
      record.attention :=
  rfl

/--
info: 'AgentsApiTest.AgentsApi.Table.attention_ignores_activity' does not depend on any axioms
-/
#guard_msgs in
#print axioms attention_ignores_activity

/--
info: 'AgentsApiTest.AgentsApi.Table.stalled_keeps_attention' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms stalled_keeps_attention

/--
info: 'AgentsApiTest.AgentsApi.Table.session_facts_keep_attention' does not depend on any axioms
-/
#guard_msgs in
#print axioms session_facts_keep_attention

end AgentsApiTest.AgentsApi.Table
