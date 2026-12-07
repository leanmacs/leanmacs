import Acp.Repl.Chat
import AcpTest.Check
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Repl/Chat.lean`

`replChatChecks`: the opener's tag and the mirror conversation of a REPL
session, pure (repl-mode phase 6, D9 and D10). The tag reads back as
itself and anything else is no tag; a tagged open links the record's
mirror to the session and the buffer, an untagged one asks for a record of
its own, and a restart's open relinks the same mirror to the new session,
its end forgotten; the posts of the backend's jobs give the chat's table
changes: an open `opened` or `resumed`, a batch heard at its time then each
event, an answer the agent took `answered`, a prompt `prompted` then `sent` with its turn, or none when the
agent refused it, the refusal noted, and an end `stopped`, its pending
requests closed; and a mirror that has ended, or that mirrors another
session, takes no post. A mirror linked is a REPL buffer's (`chat`);
`agent-stop` before its first session is linked ends it at once
(`onStoppedUnlinked`), and that session's open then keeps it ended and is
not run (`relink`), where a mirror never stopped, or a restart's, is
linked and run.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Repl

/-- The mirror of record 1, `claude-code` in `/work/example`, as
`agent-start` saves it. -/
def chatMirror : Acp.Conversation :=
  { number := 1, agent := "claude-code", location := .local "/work/example" }

/-- The opened session the agents fake's script gives. -/
def chatOpened : Opened :=
  { session := 4, sessionId := "sess-0001", mode := none }

/-- The checks of `Acp/Repl/Chat.lean`. -/
def replChatChecks : List Check :=
  [{  name := "a tag reads back as itself, and text that is no record and agent is no tag"
      run := do
        let tag : Tag := { record := 12, agent := "claude code" }
        saw
            (Tag.decode? tag.encode == some tag && Tag.decode? "12" == none &&
              Tag.decode? "x claude-code" == none &&
              Tag.decode? "12 " == none &&
              tag.encode == "12 claude code")
            tag.encode },
    { name :=
        "a tagged open links its record's mirror to the session and the buffer; an untagged one asks for a record of its own"
      run := do
        let linkedOne := linked chatMirror 3 (some 7)
        saw
            (linkOf (some "1 claude-code") == .record 1 && linkOf none == .mint &&
              linkOf (some "nonsense") == .mint &&
              linkedOne.repl == some 3 &&
              linkedOne.buffer == some 7)
            (repr linkedOne.repl).pretty },
    { name :=
        "a restart's open relinks the same mirror to the new session, its end forgotten, and keeps its buffer"
      run := do
        let first := linked chatMirror 3 (some 7)
        let some (ended, _) := onEnded first 3 "stopped" | saw false "no end"
        let again := linked ended 4 none
        saw
            (again.repl == some 4 && again.buffer == some 7 && again.ended == none &&
              (onEnded again 3 "late").isNone)
            (repr again.ended).pretty },
    { name :=
        "agent-stop before the first link ends the mirror at once with stopped; a linked mirror or an ended one takes no such stop"
      run := do
        let opening :=
          { chatMirror with
            buffer := some 7, chat := true }
        let stopped := onStoppedUnlinked opening "session stopped"
        let linkedOne := linked chatMirror 3 (some 7)
        saw
            ((stopped.map (·.2)) == some #[.stopped "session stopped"] &&
              (stopped.map (·.1.ended)) == some (some "session stopped") &&
              (stopped.any fun (held, _) =>
                held.items.back? == some (.note "session ended: session stopped")) &&
              (onStoppedUnlinked linkedOne "session stopped").isNone &&
              (stopped.bind fun (held, _) => onStoppedUnlinked held "again").isNone)
            "" },
    { name :=
        "the first open of a mirror stopped before it keeps it ended, naming the session, and is not run; any other open is linked and run"
      run := do
        let opening :=
          { chatMirror with
            buffer := some 7, chat := true }
        let some (stopped, _) := onStoppedUnlinked opening "session stopped" | saw false "no stop"
        let (kept, keptRuns) := relink stopped 3 (some 7)
        let (fresh, freshRuns) := relink opening 3 (some 7)
        let some (ended, _) := onEnded (linked chatMirror 3 (some 7)) 3 "stopped"
          | saw false "no end"
        let (restarted, restartRuns) := relink ended 4 none
        saw
            (!keptRuns && kept.repl == some 3 && kept.ended == some "session stopped" &&
              kept.chat &&
              (onOpened kept 3 chatOpened false).isNone &&
              freshRuns &&
              fresh == linked opening 3 (some 7) &&
              restartRuns &&
              restarted == linked ended 4 none &&
              (linked chatMirror 3 (some 7)).chat)
            s!"{repr kept.ended}" },
    { name := "an open gives opened, a load resumed, each with the session's id"
      run := do
        let mirror := linked chatMirror 3 (some 7)
        let opened := onOpened mirror 3 chatOpened false
        let loaded := onOpened mirror 3 chatOpened true
        saw
            ((opened.map (·.2)) == some #[.opened "sess-0001"] &&
              (loaded.map (·.2)) == some #[.resumed "sess-0001"] &&
              (opened.map (·.1.session)) == some (some 4) &&
              (loaded.map (·.1.replaying)) == some true)
            "" },
    { name :=
        "a batch gives heard at its time then each event, applied to the mirror as the chat applies it"
      run := do
        let mirror := (linked chatMirror 3 (some 7)).opened chatOpened
        let batch : Batch := { events := #[.chunk (some "m") "Hi", .toolCall Fake.editPending] }
        let applied := onEvents mirror 3 21 batch
        saw
            ((applied.map (·.2)) ==
                some
                  #[.heardAt 21, .event (.chunk (some "m") "Hi"),
                    .event (.toolCall Fake.editPending)] &&
              (applied.map (·.1)) == some (mirror.applyBatch batch))
            "" },
    { name :=
        "a batch that ends the session gives stopped after its events, its pending requests closed"
      run := do
        let mirror := (linked chatMirror 3 (some 7)).opened chatOpened
        let batch : Batch :=
          {
            events :=
              #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions, .ended (.exited 0)] }
        let applied := onEvents mirror 3 5 batch
        saw
            ((applied.map (·.2.back?)) == some (some (.stopped (Ending.exited 0).describe)) &&
              (applied.any fun (held, _) =>
                (held.permission? 1).all fun (_, _, state) => state != .pending))
            "" },
    { name :=
        "a prompt gives prompted then sent with its turn; one the agent refused sent none, its refusal noted and nothing awaited"
      run := do
        let mirror := (linked chatMirror 3 (some 7)).opened chatOpened
        let taken := onPrompted mirror 3 "Hi" (.ok (some 2))
        let refused := onPrompted mirror 3 "refuse" (.error "agent-prompt: no")
        saw
            ((taken.map (·.2)) == some #[.prompted, .sent (some 2)] &&
              (taken.map (·.1)) == some ((mirror.prompted "Hi").sent 2) &&
              (refused.map (·.2)) == some #[.prompted, .sent none] &&
              (refused.map (·.1.awaiting)) == some false &&
              (refused.any fun (held, _) => held.items.back? == some (.note "agent-prompt: no")))
            "" },
    { name :=
        "an answer the agent took gives answered, the mirror's request answered with its option"
      run := do
        let mirror := (linked chatMirror 3 (some 7)).opened chatOpened
        let asked :=
          mirror.applyBatch
            { events := #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions] }
        let answered := onAnswered asked 3 1 "allow-once"
        saw
            ((answered.map (·.2)) == some #[.answered 1] &&
              (answered.map (·.1)) == some (asked.answered 1 "allow-once"))
            "" },
    { name :=
        "an end gives stopped with how it ended, the mirror ended with its pending requests closed; an ended mirror and another session's take no post"
      run := do
        let mirror := (linked chatMirror 3 (some 7)).opened chatOpened
        let asked :=
          mirror.applyBatch
            { events := #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions] }
        let ended := onEnded asked 3 "stopped"
        let batch : Batch := { events := #[.chunk none "late"] }
        let after := ended.bind fun (held, _) => onEvents held 3 30 batch
        saw
            ((ended.map (·.2)) == some #[.stopped "stopped"] &&
              (ended.map (·.1.ended)) == some (some "stopped") &&
              (ended.any fun (held, _) =>
                (held.permission? 1).all fun (_, _, state) => state != .pending) &&
              after.isNone &&
              (onEvents mirror 9 30 batch).isNone &&
              (onPrompted mirror 9 "x" (.ok none)).isNone)
            "" }]

end AcpTest
