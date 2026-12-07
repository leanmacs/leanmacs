import Acp.ClaudeCode
import Acp.Conversation.State
import AcpTest.Check
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Conversation/State.lean`

`stateChecks`: a conversation after each kind of event, and after the
client's own steps, a tool call asked whole among them (agent-chat-interface
phase 3's **criterion 4**, the state half); the agent's settings, kept
from the open and replaced whole by each settings event; a message id
scoped to its turn and a live tool call kept apart from a replayed one of
its id (repl-mode phase 5's AC7, the pure half); and its tree,
read back as it was written, and a tree written before the calls shown
whole were kept, holding the old fold field, or before the settings were
kept, read with none; a conversation with a session's item read back with
it, and a tree written before the item was kept read with none; and a
conversation with a user's name for its session read back with it, a tree
written before the name was kept read with none, and the name carried to
its header. The test driver's root,
`AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Conversation (Item)

/-- A conversation in `/work/example`, as `agent-start` makes one. -/
def example1 : Acp.Conversation :=
  { number := 1, agent := Acp.defaultAgent, location := .local "/work/example", buffer := some 3 }

/-- The events of `Fake.conversation`'s prompt, in order, with its turn. -/
def conversationEvents : Array Event :=
  #[.mode "mode-ask", .chunk (some "msg-1") "Do", .chunk (some "msg-1") "ne.",
    .toolCall Fake.editPending, .toolCall Fake.editCompleted,
    .usage 1200 200000 (some ("0.01", "USD")), .title "Example title", .turnEnded 1 "end_turn"]

/-- The checks of `Acp/Conversation/State.lean`. -/
def stateChecks : List Check :=
  [{  name :=
        "a turn's events give one message of its chunks joined, one tool call replaced whole by its completed post, the usage, title and mode, and the turn's end, which clears the turn in flight"
      run := do
        let conversation :=
          ((example1.prompted "Read notes.txt.").sent 1).applyBatch { events := conversationEvents }
        saw
            (conversation.items ==
                #[.prompt "Read notes.txt." (some 1), .message (some "msg-1") "Done.",
                  .toolCall Fake.editCompleted, .turnEnded 1 "end_turn"] &&
              conversation.mode == some "mode-ask" &&
              conversation.title == some "Example title" &&
              conversation.usage ==
                some { used := 1200, size := 200000, cost := some ("0.01", "USD") } &&
              conversation.turn.isNone &&
              !conversation.awaiting)
            s!"{repr conversation}" },
    { name :=
        "a turn's end that comes before the prompt's reply leaves no turn in flight, and a chunk of another id or of none starts a message of its own"
      run := do
        let early := ((example1.prompted "p").apply (.turnEnded 1 "end_turn")).sent 1
        let messages :=
          (example1.applyBatch
              {
                events :=
                  #[.chunk (some "a") "1", .chunk none "2", .chunk none "3", .chunk (some "b") "4",
                    .chunk (some "a") "5"] }).items
        saw
            (early.turn.isNone && !early.busy &&
              messages == #[.message (some "a") "15", .message none "23", .message (some "b") "4"])
            s!"early {repr early.turn}, messages {repr messages}" },
    { name :=
        "a permission request is pending until withdrawn or answered, both final: a withdrawal of an answered ticket and a turn's end change nothing, and pending is empty"
      run := do
        let asked :=
          (example1.prompted "p").sent 1 |>.applyBatch
            {
              events :=
                #[.permission 1 (some 1) Contract.call Contract.options,
                  .permission 2 (some 1) Contract.second Contract.options] }
        let pendingFirst := asked.pending
        let settled :=
          (asked.answered 1 Contract.allow).applyBatch
            { events := #[.withdrawn 2, .withdrawn 1, .turnEnded 1 "cancelled"] }
        let states :=
          settled.items.filterMap fun item =>
            match item with
            | .permission ticket _ _ _ state => some (ticket, state)
            | _ => none
        saw
            (pendingFirst == #[1, 2] && settled.pending.isEmpty &&
              states == #[(1, .answered Contract.allow), (2, .withdrawn)] &&
              settled.turn.isNone)
            s!"pending first {pendingFirst}, states {repr states}" },
    { name :=
        "closing a conversation's tickets turns every pending one closed, final, and leaves answered and withdrawn ones; the session's end alone closes none, so the audit still sees them pending"
      run := do
        let asked :=
          (example1.prompted "p").sent 1 |>.applyBatch
            {
              events :=
                #[.permission 1 (some 1) Contract.call Contract.options,
                  .permission 2 (some 1) Contract.second Contract.options,
                  .permission 3 (some 1) Contract.second Contract.options, .withdrawn 3] }
        let answered := asked.answered 1 Contract.allow
        let ended := answered.apply (.ended (.exited 0))
        let closed := ended.closePending
        let states :=
          closed.items.filterMap fun item =>
            match item with
            | .permission ticket _ _ _ state => some (ticket, state)
            | _ => none
        let again := (closed.answered 2 Contract.allow).apply (.withdrawn 2)
        saw
            (ended.pending == #[2] && closed.pending.isEmpty &&
              states == #[(1, .answered Contract.allow), (2, .closed), (3, .withdrawn)] &&
              again.items == closed.items)
            s!"{repr states}" },
    { name :=
        "a user's chunks are joined by id into the user's message while a loaded history is replayed, and ignored otherwise; a prompt ends the replay"
      run := do
        let opened : Opened := { session := 1, sessionId := Contract.sessionId }
        let chunks : Batch :=
          {
            events :=
              #[.userChunk (some "msg-u1") "Read ", .userChunk (some "msg-u1") "notes.txt.",
                .chunk (some "msg-1") "Done.", .userChunk none "Again."] }
        let loaded := (example1.opened opened (loaded := true)).applyBatch chunks
        let live := (example1.opened opened).applyBatch chunks
        let prompted := (example1.opened opened (loaded := true)).prompted "p"
        saw
            (loaded.items ==
                #[.userMessage (some "msg-u1") "Read notes.txt.", .message (some "msg-1") "Done.",
                  .userMessage none "Again."] &&
              live.items == #[.message (some "msg-1") "Done."] &&
              loaded.replaying &&
              !prompted.replaying)
            s!"{repr loaded.items}; {repr live.items}" },
    { name :=
        "a chunk whose message id matches only an earlier turn's message starts a new message: a resumed history's msg-1 and the next turn's msg-1 are two messages, the replayed text unchanged"
      run := do
        let opened : Opened := { session := 1, sessionId := "sess-0001" }
        let replayed :=
          (example1.opened opened (loaded := true)).applyBatch { events := Fake.resumedHistory }
        let turned :=
          ((replayed.prompted "Again.").sent 1).applyBatch
            { events := #[.chunk (some "msg-1") "Do", .chunk (some "msg-1") "ne."] }
        let messages :=
          turned.items.filterMap fun item =>
            match item with
            | .message id text => some (id, text)
            | _ => none
        saw (messages == #[(some "msg-1", "Done."), (some "msg-1", "Done.")])
            s!"{repr turned.items}" },
    { name :=
        "a live tool call whose id matches only a replayed tool call is added, the replayed one unchanged; a live call's update still replaces it across live turns"
      run := do
        let opened : Opened := { session := 1, sessionId := "sess-0001" }
        let replayed :=
          (example1.opened opened (loaded := true)).applyBatch { events := Fake.resumedHistory }
        let turned :=
          (((replayed.prompted "Again.").sent 1).applyBatch
                { events := #[.toolCall Fake.editPending, .turnEnded 1 "end_turn"] }).prompted
            "More."
        let updated := (turned.sent 2).apply (.toolCall Fake.editCompleted)
        let callsOf (conversation : Acp.Conversation) :=
          conversation.items.filterMap fun item =>
            match item with
            | .toolCall call => some call
            | _ => none
        saw
            (callsOf turned == #[Fake.editCompleted, Fake.editPending] &&
              callsOf updated == #[Fake.editCompleted, Fake.editCompleted])
            s!"{repr updated.items}" },
    { name :=
        "the session's open gives its number, id, mode and modes; its end is kept and clears the turn; a tool call asked whole is kept whole, once, and asking again leaves it so"
      run := do
        let opened :=
          example1.opened
            { session := 4, sessionId := Contract.sessionId, mode := some "mode-auto"
              modes := Contract.modes }
        let ended := ({ opened with turn := some 1 }).apply (.ended (.exited 0))
        let whole := opened.shownWhole "call-edit-1"
        saw
            (opened.session == some 4 && opened.sessionId == some Contract.sessionId &&
              opened.mode == some "mode-auto" &&
              opened.modes == Contract.modes &&
              ended.ended == some "the agent exited 0" &&
              ended.turn.isNone &&
              opened.whole.isEmpty &&
              whole.whole == #["call-edit-1"] &&
              (whole.shownWhole "call-edit-1").whole == #["call-edit-1"] &&
              ((whole.shownWhole "call-bash-1").whole == #["call-edit-1", "call-bash-1"]))
            s!"{repr ended.ended}" },
    { name :=
        "the session's open keeps the agent's settings in its order, and a settings event replaces them whole, so a setting the new list leaves out is gone"
      run := do
        let opened :=
          example1.opened
            { session := 1, sessionId := Contract.sessionId, settings := Fake.openingSettings }
        let noEffort := Fake.switchedSettings.filter (·.kind != .effort)
        let switched := opened.apply (.settings Fake.switchedSettings)
        let dropped := switched.apply (.settings noEffort)
        let emptied := dropped.apply (.settings #[])
        saw
            (opened.settings == Fake.openingSettings &&
              switched.settings == Fake.switchedSettings &&
              dropped.settings == noEffort &&
              emptied.settings.isEmpty &&
              switched.items.isEmpty)
            s!"{repr dropped.settings}" },
    { name :=
        "a conversation holding every kind of item is read back from its tree as it was written"
      run := do
        let full : Acp.Conversation :=
          { example1 with
            session := some 1, sessionId := some Contract.sessionId, mode := some "mode-ask"
            modes := Contract.modes, settings := Fake.openingSettings, title := some "Example title"
            usage := some { used := 1200, size := 200000, cost := some ("0.01", "USD") }
            items :=
              #[.prompt "Read notes.txt." (some 1), .prompt "again" none,
                .message (some "msg-1") "Done.", .message none "", .toolCall Fake.editCompleted,
                .permission 1 (some 1) Contract.call Contract.options .pending,
                .permission 2 none Contract.second #[] .withdrawn,
                .permission 3 (some 1) Contract.call Contract.options (.answered "allow"),
                .permission 4 (some 1) Contract.call Contract.options .closed,
                .turnEnded 1 "end_turn", .note "session stopped",
                .userMessage (some "msg-u1") "Read notes.txt.", .userMessage none ""]
            whole := #["call-edit-1"], turn := some 2, awaiting := true
            ended := some "stopped", replaying := true
            item := some { reference := "rdm:task/example", label := "Example task" }
            name := some "Launcher check", repl := some 3, chat := true }
        let bare : Acp.Conversation := { number := 2, agent := "other", location := .local "/" }
        saw
            (Acp.Conversation.decode full.encode == some full &&
              Acp.Conversation.decode bare.encode == some bare)
            s!"{repr (Acp.Conversation.decode full.encode)}" },
    { name := "a tree written before the chat field decodes as no REPL buffer's mirror"
      run := do
        let held : Acp.Conversation :=
          { example1 with
            repl := some 3, chat := true }
        let older :=
          match held.encode with
          | .record fields => Editor.Value.record (fields.filter (·.1 != "chat"))
          | tree => tree
        saw (Acp.Conversation.decode older == some { held with chat := false })
            s!"{repr (Acp.Conversation.decode older)}" },
    { name :=
        "a tree written before the whole field, holding unfolded, decodes with no call shown whole and every other field as it was"
      run := do
        let held : Acp.Conversation :=
          { example1 with
            items := #[.toolCall Fake.editCompleted], whole := #["call-edit-1"] }
        let older :=
          match held.encode with
          | .record fields =>
            Editor.Value.record
              ((fields.filter (·.1 != "whole")) ++ [("unfolded", .list [.str "call-edit-1"])])
          | tree => tree
        saw (Acp.Conversation.decode older == some { held with whole := #[] })
            s!"{repr (Acp.Conversation.decode older)}" },
    { name :=
        "a tree written before the settings field decodes with no settings and every other field as it was"
      run := do
        let held : Acp.Conversation :=
          { example1 with
            mode := some "mode-ask", items := #[.toolCall Fake.editCompleted]
            settings := Fake.openingSettings }
        let older :=
          match held.encode with
          | .record fields => Editor.Value.record (fields.filter (·.1 != "settings"))
          | tree => tree
        saw (Acp.Conversation.decode older == some { held with settings := #[] })
            s!"{repr (Acp.Conversation.decode older)}" },
    { name :=
        "a tree written before the item field decodes with no item and every other field as it was"
      run := do
        let held : Acp.Conversation :=
          { example1 with
            title := some "Example title"
            item := some { reference := "rdm:task/example", label := "Example task" } }
        let older :=
          match held.encode with
          | .record fields => Editor.Value.record (fields.filter (·.1 != "item"))
          | tree => tree
        saw (Acp.Conversation.decode older == some { held with item := none })
            s!"{repr (Acp.Conversation.decode older)}" },
    { name :=
        "a tree written before the name field decodes with no name and every other field as it was, and a conversation's header carries its name"
      run := do
        let held : Acp.Conversation :=
          { example1 with
            title := some "Example title", name := some "Launcher check" }
        let older :=
          match held.encode with
          | .record fields => Editor.Value.record (fields.filter (·.1 != "name"))
          | tree => tree
        saw
            (Acp.Conversation.decode older == some { held with name := none } &&
              held.header.name == some "Launcher check" &&
              example1.header.name.isNone)
            s!"{repr (Acp.Conversation.decode older)}" }]

end AcpTest
