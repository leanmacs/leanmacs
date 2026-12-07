import Acp.Repl.Map
import AcpTest.Check
import AcpTest.Support.Repl
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Repl/Map.lean`

`replMapChecks`: a conversation's changes as a REPL's items, pure. A
message's chunks are one Markdown output item of the id scoped by its turn
(`1/message/msg-1`), added then appended (repl-mode phase 5's **criterion
2**, the pure half); a tool call pending then completed is one item of its
call's id, drawn by the view, added then replaced (**criterion 3**, the
pure half); a replayed history's items are ids of their own turn, its
user's message an input item, so the REPL's turns start at it, and a
replayed call's id is apart from a live one; a call's item id, replayed or
live, reads back as its call's id (`callIdOf?` of `callItemId`), and every
other item's as none; a turn's end is its ending by
stop reason; an apply that changes the header queues one status of the
changed fields (**criterion 6**, the pure half); the status field `usage`
says what the chat header's usage line says; and the agent's model and
effort are status fields by name.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Repl
open AcpTest.Repl

/-- A conversation opened in `/work/example`, its first prompt sent. -/
def replPrompted : Acp.Conversation :=
  (({ number := 1, agent := "claude-code", location := .local "/work/example" } :
            Acp.Conversation).opened
        { session := 1, sessionId := "sess-0001", mode := some "mode-auto",
          modes := Contract.modes }).prompted
    "Read notes.txt."

/-- The checks of `Acp/Repl/Map.lean`. -/
def replMapChecks : List Check :=
  [{  name :=
        "two chunks of one message map to one Markdown output item, added then appended, its id 1/message/msg-1"
      run := do
        let first := replPrompted.apply (.chunk (some "msg-1") "Do")
        let second := first.apply (.chunk (some "msg-1") "ne.")
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "Read notes.txt.")
        let client :=
          client.drawAll session #[.chunk (some "msg-1") "Do", .chunk (some "msg-1") "ne."]
        let (events, _) := client.take session
        saw
            (changes replPrompted first == #[.text "1/message/msg-1" .output "Do"] &&
              changes first second == #[.text "1/message/msg-1" .output "Done."] &&
              events ==
                #[.turnStarted,
                  .add { id := "1/message/msg-1", kind := .output, content := .markdown "Do" },
                  .append "1/message/msg-1" "ne."])
            s!"{repr events}" },
    { name :=
        "a tool call pending then completed is one add then one replace of call/call-edit-1, drawn by the view"
      run := do
        let pending := replPrompted.apply (.toolCall Fake.editPending)
        let completed := pending.apply (.toolCall Fake.editCompleted)
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "Read notes.txt.")
        let client :=
          client.drawAll session #[.toolCall Fake.editPending, .toolCall Fake.editCompleted]
        let (events, _) := client.take session
        let shape :=
          events.map fun event =>
            match event with
            | .add item => s!"add {item.id}"
            | .replace item => s!"replace {item.id}"
            | .turnStarted => "turn"
            | _ => "other"
        saw
            (changes replPrompted pending ==
                #[.drawn "call/call-edit-1" (.toolCall Fake.editPending)] &&
              changes pending completed ==
                #[.drawn "call/call-edit-1" (.toolCall Fake.editCompleted)] &&
              shape == #["turn", "add call/call-edit-1", "replace call/call-edit-1"])
            s!"{shape}" },
    { name :=
        "a replayed history's user message, reply and call are items of their own turn, the call's id apart from a live one, and a permission is keyed by its ticket"
      run := do
        let loaded :=
          ({ number := 1, agent := "claude-code", location := .local "/work/example" } :
                Acp.Conversation).opened
            { session := 1, sessionId := "sess-0001" } (loaded := true)
        let replayed := loaded.applyBatch { events := Fake.resumedHistory }
        let asked :=
          (replayed.prompted "ask").apply
            (.permission 1 (some 1) Fake.editAsked Fake.adapterOptions)
        let ids := (List.range asked.items.size).filterMap (itemId? asked.items ·)
        saw
            (ids ==
              ["1/user/msg-u1", "1/message/msg-1", "replayed/call/call-edit-1", "permission/1"])
            s!"{ids}" },
    { name :=
        "a replayed history's user message is an input item of its own id, so the REPL's turns start at it, and never an output"
      run := do
        let loaded :=
          ({ number := 1, agent := "claude-code", location := .local "/work/example" } :
                Acp.Conversation).opened
            { session := 1, sessionId := "sess-0001" } (loaded := true)
        let replayed := loaded.applyBatch { events := Fake.resumedHistory }
        let found := changes loaded replayed
        saw
            (found.contains (.text "1/user/msg-u1" .input "Read notes.txt.") &&
              !found.any fun change => change matches .text "1/user/msg-u1" .output _)
            s!"{repr found}" },
    { name :=
        "a tool call's item id, replayed or live, reads back as its call's id, and every other item's id as none"
      run := do
        let loaded :=
          ({ number := 1, agent := "claude-code", location := .local "/work/example" } :
                Acp.Conversation).opened
            { session := 1, sessionId := "sess-0001" } (loaded := true)
        let replayed := loaded.applyBatch { events := Fake.resumedHistory }
        let live :=
          ((replayed.prompted "ask").apply (.toolCall Fake.bashRunning)).apply
            (.permission 1 (some 1) Fake.editAsked Fake.adapterOptions)
        let read :=
          (List.range live.items.size).filterMap fun index =>
            (itemId? live.items index).map fun id =>
              let call :=
                match live.items[index]? with
                | some (.toolCall call) => some call.id
                | _ => none
              (id, callIdOf? id, call)
        saw
            (read.all (fun (_, back, call) => back == call) &&
              read.filterMap (·.2.2) == ["call-edit-1", "call-bash-1"] &&
              callIdOf? (callItemId true "call-r") == some "call-r" &&
              callIdOf? (callItemId false "call-r") == some "call-r" &&
              callItemId true "call-r" != callItemId false "call-r")
            s!"{read}" },
    { name :=
        "a turn's end is completed for end_turn, interrupted for cancelled, and failed with any other stop reason"
      run :=
        pure
          (turnEnding "end_turn" == .completed && turnEnding "cancelled" == .interrupted &&
            turnEnding "max_tokens" == .failed "max_tokens") },
    { name :=
        "an apply that changes the header queues one status of the changed fields: title Example title, usage 1200 of 200000, 0.01 USD, mode the mode's name"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "Read notes.txt.")
        let (moves, _) := movesEvents (Fake.conversation.onPrompt 1 "Read notes.txt.") 1 1
        let client := client.drawAll session moves
        let (events, _) := client.take session
        let statuses :=
          events.filterMap fun event =>
            match event with
            | .status fields => some fields
            | _ => none
        let modeName := ((Contract.modes.find? (·.id == "mode-ask")).map (·.name)).getD "mode-ask"
        saw
            (statuses ==
              #[#[{ name := "title", value := "Example title" },
                  { name := "usage", value := "1200 of 200000, 0.01 USD" },
                  { name := "mode", value := modeName }]])
            s!"{repr statuses}" },
    { name :=
        "the status field usage says what the chat header's usage line says, with a cost and without"
      run := do
        let withCost := replPrompted.apply (.usage 1200 200000 (some ("0.01", "USD")))
        let without := replPrompted.apply (.usage 5 10 none)
        let usageOf (conversation : Acp.Conversation) :=
          (fields conversation).find? (·.name == "usage") |>.map (·.value)
        saw
            ([withCost, without].all fun conversation =>
              usageOf conversation == some (Acp.Conversation.usageText conversation.header))
            s!"{usageOf withCost} {usageOf without}" },
    { name :=
        "settings with a model and an effort put both into the status by name, and a switch is a change of both"
      run := do
        let opening := replPrompted.apply (.settings Fake.openingSettings)
        let switched := opening.apply (.settings Fake.switchedSettings)
        let held := fields opening
        let changed := statusChange opening switched
        saw
            (held.contains { name := "model", value := "Large" } &&
              held.contains { name := "effort", value := "High" } &&
              changed ==
                #[{ name := "model", value := "Small" }, { name := "effort", value := "Medium" }])
            s!"{repr held} {repr changed}" }]

end AcpTest
