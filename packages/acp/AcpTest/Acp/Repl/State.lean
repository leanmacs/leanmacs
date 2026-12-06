import Acp.Repl.State
import AcpTest.Check
import AcpTest.Support.Repl
import AgentsApiTest.Fake
import ReplApiTest.Protocol

/-!
# Model tests: `Acp/Repl/State.lean`

`replStateChecks`: the sessions' state, pure, driven by a client that
plays the pump's part over the agents fake's scripts
(`AcpTest/Support/Repl.lean`):

- **the protocol** (repl-mode phase 5's **criterion 1**, the pure half):
  what a session hands over for the fake's turns (`conversation`'s reply,
  `table`'s and `permissionRequest`'s permission answered, `table`'s turn
  left open and stopped, `cancellable`'s turn interrupted, a `burst`, and
  `resumable`'s history then a turn), the send's reply before its events
  and after, replays through `repl-api`'s protocol model unrefused;
- **a resume** (**criterion 8**, the pure half): a replay's items keep
  their ids, and a new turn reusing `msg-1` is an item of its own,
  `2/message/msg-1`;
- **head of line**: a render owed holds every event behind it until it is
  handed back, and is then an add, a replace after;
- **the waits**: a `next` of a session not minted is refused `no session 7`
  at once, as a reply; a `next` with nothing queued parks and completes on
  the change that queues; a withdrawn `next` is never completed and its
  events stay for the next one, and a withdraw of a wait not held changes
  nothing; a withdrawn `awaitOpened`, parked or completed and not taken, is
  never completed and abandons its session, whose start was cancelled, so
  the pump's report that it opened is refused `ended`, and so is its next
  batch;
- **a turn**: started once per input, at the send's reply or the first
  change, whichever comes first; a call's update between turns waits for
  the next turn's start;
- **the end**: a stop ends the turn in flight `interrupted`, sends a render
  owed as its plain summary and ends `stopped`, after which a request is
  refused `ended` and a `next` once the end is taken; the agent's exit ends
  the turn and the session `failed`, and so does the pump's lost session,
  with its words;
- **the orders**: an interrupt names the agents session only with a turn
  in flight; an answer names it only for a pending ticket's offered option;
  a refused load of a resume is `cannot resume`, a refused open of no
  resume the refusal's own words; an input the agent refuses starts no
  turn;
- **a message's text** that does not extend the text sent is a replace;
- **a call shown whole** (`showWhole`, repl-mode phase 6): one render owed
  of its item, drawn whole, which replaces it in a turn, so between turns
  at the next turn's start, as any change between turns, and its later
  changes drawn whole too; an id that is no call's is refused.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Repl
open AcpTest.Repl

/-- The actions a client observes of `events` taken. -/
def observed (events : Array ReplApi.Event) : List ReplApiTest.Protocol.Action :=
  events.toList.map .event

/-- The client after one input `text` to session `session` over `script`,
the agent's turn `turn`, its tickets from `ticket`, the send's reply
`sentFirst` or after its events: the events then taken. -/
def turnOver (script : Fake.Script) (client : Client) (session turn ticket : Nat) (text : String)
    (sentFirst : Bool) : Array ReplApi.Event × Client × Nat :=
  let client := client.tell (.prompted session text)
  let (events, next) := movesEvents (script.onPrompt turn text) turn ticket
  let client :=
    if sentFirst then (client.tell (.sent session (some turn))).drawAll session events
    else (client.drawAll session events).tell (.sent session (some turn))
  let (taken, client) := client.take session
  (taken, client, next)

/-- Whether `actions` replay through the protocol model, and its words. -/
def replays (actions : List ReplApiTest.Protocol.Action) : Bool × String :=
  match ReplApiTest.Protocol.replay actions with
  | .ok _ => (true, "")
  | .error violation => (false, violation.text)

/-- The checks of `Acp/Repl/State.lean`. -/
def replStateChecks : List Check :=
  [{  name :=
        "a session's events for the fake's turns replay through the protocol model, the send's reply before its events and after: a reply, a permission answered, a turn stopped while open, a resumed history then a turn"
      run := do
        let results :=
          [true, false].flatMap fun sentFirst =>
            let (client, session) := Client.opened
            let (opening, client) := client.take session
            -- a conversation's turn
            let (first, client, ticket) :=
              turnOver Fake.conversation client session 1 1 "Read notes.txt." sentFirst
            -- a permission asked, then answered
            let (asked, client, _) := turnOver Fake.table client session 2 ticket "ask" sentFirst
            let client :=
              match client.ask (.answer session ticket "allow-once") with
              | (_, client) =>
                match client.ask (.answered session ticket "allow-once") with
                | (some (.owed (.ok owed)), client) => client.drawn session owed
                | (_, client) => client
            let (answerEvents, _) := movesEvents (Fake.table.onAnswer 1 "allow-once") 2 2
            let client := client.drawAll session answerEvents
            let (answered, client) := client.take session
            -- a turn left open, then stopped
            let (working, client, _) := turnOver Fake.table client session 3 ticket "work" sentFirst
            let client := client.tell (.stop session)
            let (stopped, _) := client.take session
            let live :=
              [.started] ++ observed opening ++ [.input] ++ observed first ++ [.input] ++
                observed asked ++
                observed answered ++
                [.input] ++
                observed working ++
                [.stop] ++
                observed stopped
            -- a resumed history, then a turn
            let (resumed, number) :=
              Client.opened (resume := some "sess-0001") (opened :=
                { session := 1, sessionId := "sess-0001" }) (loaded := true)
            let resumed := resumed.drawAll number Fake.resumedHistory
            let (history, resumed) := resumed.take number
            let (again, _, _) := turnOver Fake.table resumed number 1 1 "Again." sentFirst
            let replayed := [.started] ++ observed history ++ [.input] ++ observed again
            [replays live, replays replayed]
        saw (results.all (·.1)) s!"{results.map (·.2)}" },
    { name :=
        "the fake's cancellable turn interrupted, a burst of chunks and permissionRequest's ask then answer replay through the protocol model"
      run := do
        let results :=
          [true, false].flatMap fun sentFirst =>
            -- an interrupted turn
            let (client, session) := Client.opened
            let (opening, client) := client.take session
            let client := client.tell (.prompted session "work")
            let client := client.tell (.sent session (some 1))
            let client := client.drawAll session #[.chunk (some "msg-1") "Hel"]
            let (_, client) := client.ask (.interrupt session)
            let (cancelled, _) := movesEvents Fake.cancellable.onCancel 1 1
            let client := client.drawAll session cancelled
            let (interrupted, _) := client.take session
            let first :=
              [.started] ++ observed opening ++ [.input, .interrupt] ++ observed interrupted
            -- a burst
            let (client, session) := Client.opened
            let (opening, client) := client.take session
            let (burst, client, _) := turnOver (Fake.burst 5) client session 1 1 "go" sentFirst
            let client := client.tell (.stop session)
            let (stopped, _) := client.take session
            let second :=
              [.started] ++ observed opening ++ [.input] ++ observed burst ++ [.stop] ++
                observed stopped
            -- a permission asked, then answered
            let (client, session) := Client.opened
            let (opening, client) := client.take session
            let (asked, client, _) :=
              turnOver Fake.permissionRequest client session 1 1 "x" sentFirst
            let client :=
              match
                (client.ask (.answer session 1 "allow-once")).2.ask
                  (.answered session 1 "allow-once") with
              | (some (.owed (.ok owed)), client) => client.drawn session owed
              | (_, client) => client
            let (more, _) := movesEvents (Fake.permissionRequest.onAnswer 1 "allow-once") 1 2
            let client := client.drawAll session more
            let (answered, _) := client.take session
            let third :=
              [.started] ++ observed opening ++ [.input] ++ observed asked ++ observed answered
            [replays first, replays second, replays third]
        saw (results.all (·.1)) s!"{results.map (·.2)}" },
    { name :=
        "repl-mode phase 5 AC8: a replay then a turn reusing msg-1 queue 1/message/msg-1 then 2/message/msg-1, and nothing touches the replayed items"
      run := do
        let (client, session) :=
          Client.opened (resume := some "sess-0001") (opened :=
            { session := 1, sessionId := "sess-0001" }) (loaded := true)
        let client := client.drawAll session Fake.resumedHistory
        let (history, client) := client.take session
        let (again, _, _) := turnOver Fake.table client session 1 1 "Again." true
        let ids (events : Array ReplApi.Event) :=
          events.filterMap fun event =>
            match event with
            | .add item => some s!"add {item.id}"
            | .append id _ => some s!"append {id}"
            | .replace item => some s!"replace {item.id}"
            | _ => none
        let replayed := ids history
        let live := ids again
        saw
            (replayed ==
                #["add 1/user/msg-u1", "add 1/message/msg-1", "add replayed/call/call-edit-1"] &&
              live.contains "add 2/message/msg-1" &&
              live.contains "append 2/message/msg-1" &&
              live.all fun change =>
                !["1/user/msg-u1", "1/message/msg-1", "replayed/call/call-edit-1"].any fun id =>
                    change.endsWith s!" {id}")
            s!"{replayed} then {live}" },
    { name :=
        "a render owed holds every event behind it until it is handed back, then is an add, and the call's next change a replace"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let (owed, client) :=
          match
            client.ask
              (.apply session #[.toolCall Fake.editPending, .chunk (some "msg-1") "Hi"]) with
          | (some (.applied (.ok (owed, _))), client) => (owed, client)
          | (_, client) => (#[], client)
        let (held, client) := client.take session
        let client := client.drawn session owed
        let (released, client) := client.take session
        let client := client.drawAll session #[.toolCall Fake.editCompleted]
        let (replaced, _) := client.take session
        let shape (events : Array ReplApi.Event) :=
          events.map fun event =>
            match event with
            | .add item => s!"add {item.id}"
            | .replace item => s!"replace {item.id}"
            | .turnStarted => "turn"
            | _ => "other"
        saw
            (owed.size == 1 && shape held == #["turn"] &&
              shape released == #["add call/call-edit-1", "add 1/message/msg-1"] &&
              shape replaced == #["replace call/call-edit-1"])
            s!"{shape held} {shape released} {shape replaced}" },
    { name :=
        "a next of a session not minted is answered at once with the refusal no session 7, as a reply"
      run := do
        let (reply, _) := ({} : Client).ask (.next 7)
        match reply with
        | some (.batch (.error refusal)) =>
          saw (refusal == .noSession 7) refusal.describe
        | _ =>
          saw false "not answered with a refusal" },
    { name := "a next with nothing queued parks, and completes on the change that queues an event"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let (parked, client) := client.ask (.next session)
        let wait := client.nextId - 1
        let client := client.tell (.prompted session "x")
        let client := client.tell (.sent session (some 1))
        let woken := client.completed.contains wait
        let (reply, _) := State.take wait client.state
        let events :=
          match reply with
          | .ok (.batch (.ok batch)) => batch.events
          | _ => #[]
        saw (parked.isNone && woken && events == #[.turnStarted])
            s!"woken {woken}, {repr events}" },
    { name :=
        "a withdrawn next is never completed, and the events queued after it stay for the next one"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let (_, client) := client.ask (.next session)
        let wait := client.nextId - 1
        let client := { client with state := State.withdraw wait client.state }
        let client := client.tell (.prompted session "x")
        let client := client.tell (.sent session (some 1))
        let (events, client) := client.take session
        let before := client.state
        let unknown := State.withdraw 99 before
        saw
            (!client.completed.contains wait && events == #[.turnStarted] &&
              client.state.quiescent &&
              unknown.pending.size == before.pending.size &&
              unknown.parked == before.parked)
            s!"{repr events}" },
    { name :=
        "a withdrawn awaitOpened, parked or completed and not taken, is never completed and abandons its session: the pump's report that it opened is refused ended, and so is its next batch"
      run := do
        let minted (client : Client) : Nat × Client :=
          match client.ask Client.create with
          | (some (.created number), client) => (number, client)
          | (_, client) => (0, client)
        let opened : AgentsApi.Opened := { session := 1, sessionId := "s" }
        -- parked: the start is cancelled before the pump reports
        let (first, client) := minted {}
        let (_, client) := client.ask (.awaitOpened first)
        let parked := client.nextId - 1
        let client := { client with state := State.withdraw parked client.state }
        let (reported, client) := client.ask (.opened first opened false)
        let (applied, client) := client.ask (.apply first #[.chunk (some "msg-1") "Hi"])
        -- completed and not taken: the pump reported, the start never took it
        let (second, client) := minted client
        let client := client.tell (.opened second opened false)
        let client := { client with state := (State.start 60 (.awaitOpened second) client.state).2 }
        let client := { client with state := State.withdraw 60 client.state }
        let (late, client) := client.ask (.apply second #[.chunk (some "msg-1") "Hi"])
        let refusedEnded (reply : Option Reply) : Bool :=
          match reply with
          | some (.done (.error .ended)) | some (.applied (.error .ended)) => true
          | _ => false
        saw
            (!client.completed.contains parked && refusedEnded reported && refusedEnded applied &&
              refusedEnded late &&
              client.state.quiescent &&
              [first, second].all fun number => (client.state.session? number).any (·.ended))
            s!"reported {repr reported}; applied {repr applied}; late {repr late}" },
    { name :=
        "a turn starts once per input, at the send's reply or the first change, whichever comes first"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let client := client.drawAll session #[.chunk (some "msg-1") "Hi"]
        let client := client.tell (.sent session (some 1))
        let (first, client) := client.take session
        let client := client.drawAll session #[.turnEnded 1 "end_turn"]
        let client := client.tell (.prompted session "y")
        let client := client.tell (.sent session (some 2))
        let client := client.drawAll session #[.chunk (some "msg-2") "Yo"]
        let (second, _) := client.take session
        let turns (events : Array ReplApi.Event) := (events.filter (· == .turnStarted)).size
        saw (turns first == 1 && turns second == 1 && second[1]? == some .turnStarted)
            s!"{repr first} {repr second}" },
    { name :=
        "a call shown whole is one render owed of its item, drawn whole, which replaces it in a turn, so between turns at the next turn's start, and later changes of it are drawn whole; an id that is no call's is refused"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let (_, client, _) := turnOver Fake.table client session 1 1 "bg" true
        let (reply, client) := client.ask (.showWhole session "call-bash-1")
        let shown :=
          match reply with
          | some (.owed (.ok owed)) => owed.map (·.drawn)
          | _ => #[]
        let client :=
          match reply with
          | some (.owed (.ok owed)) => client.drawn session owed
          | _ => client
        let (between, client) := client.take session
        let client := client.tell (.prompted session "y")
        let client := client.tell (.sent session (some 2))
        let (events, client) := client.take session
        let done := { Fake.bashRunning with status := "completed" }
        let later :=
          match client.ask (.apply session #[.toolCall done]) with
          | (some (.applied (.ok (owed, _))), _) => owed.map (·.drawn)
          | _ => #[]
        let unknown :=
          match (client.ask (.showWhole session "call-none")).1 with
          | some (.owed (.error (.refused words))) => words
          | _ => ""
        saw
            (shown == #[.wholeCall Fake.bashRunning] && between.isEmpty &&
              (events.map fun event =>
                  match event with
                  | .replace item => item.id
                  | .turnStarted => "turn"
                  | _ => "other") ==
                #["turn", "call/call-bash-1"] &&
              later == #[.wholeCall done] &&
              unknown == "no tool call call-none")
            s!"{repr shown} {repr later} {unknown}" },
    { name := "a call's update between turns waits for the next turn's start, then replaces it"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let (_, client, _) := turnOver Fake.table client session 1 1 "bg" true
        let done := { Fake.bashRunning with status := "completed" }
        let client := client.drawAll session #[.toolCall done]
        let (between, client) := client.take session
        let client := client.tell (.prompted session "y")
        let client := client.tell (.sent session (some 2))
        let (next, _) := client.take session
        let shape :=
          next.map fun event =>
            match event with
            | .replace item => s!"replace {item.id}"
            | .turnStarted => "turn"
            | _ => "other"
        saw (between.isEmpty && shape == #["turn", "replace call/call-bash-1"]) s!"{shape}" },
    { name :=
        "a stop ends the turn in flight interrupted, sends a render owed as its plain summary, and ends stopped; then a request is refused ended, and a next once the end is taken"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let client := client.tell (.sent session (some 1))
        let (_, client) := client.ask (.apply session #[.toolCall Fake.editPending])
        let client := client.tell (.stop session)
        let (events, client) := client.take session
        let (prompted, client) := client.ask (.prompted session "y")
        let (after, _) := client.ask (.next session)
        let summary :=
          events.any fun event =>
            match event with
            | .add { id := "call/call-edit-1", kind := .note, content := .plain _ } => true
            | _ => false
        let refusedEnded :=
          match prompted with
          | some (.agents (.error .ended)) => true
          | _ => false
        let nextEnded :=
          match after with
          | some (.batch (.error .ended)) => true
          | _ => false
        saw
            (summary && events.back? == some (.ended .stopped) &&
              events.contains (.turnEnded .interrupted) &&
              refusedEnded &&
              nextEnded)
            s!"{repr events}" },
    { name := "the agent's exit in a turn ends the turn and the session failed, saying why"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let client := client.tell (.sent session (some 1))
        let client := client.drawAll session #[.ended (.exited 0)]
        let (events, _) := client.take session
        saw
            (events ==
              #[.turnStarted, .turnEnded (.failed "the agent exited 0"),
                .ended (.failed "the agent exited 0")])
            s!"{repr events}" },
    { name :=
        "an interrupt names the agents session only with a turn in flight; an answer only for a pending ticket's offered option; a refused load of a resume is cannot resume"
      run := do
        let (client, session) := Client.opened
        let (idle, client) := client.ask (.interrupt session)
        let client := client.tell (.prompted session "ask")
        let (busy, client) := client.ask (.interrupt session)
        let client :=
          client.drawAll session #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions]
        let (offered, client) := client.ask (.answer session 1 "allow-once")
        let (other, _) := client.ask (.answer session 1 "nope")
        let (resumed, number) :=
          match ({} : Client).ask (Client.create (some "sess-9")) with
          | (some (.created number), client) =>
            (client.tell (.refused number "no such session"), number)
          | (_, client) => (client, 0)
        let (opened, _) := resumed.ask (.awaitOpened number)
        let checks :=
          [match idle with
            | some (.interrupt (.ok none)) => true
            | _ => false,
            match busy with
            | some (.interrupt (.ok (some 1))) => true
            | _ => false,
            match offered with
            | some (.agents (.ok 1)) => true
            | _ => false,
            match other with
            | some (.agents (.error (.refused _))) => true
            | _ => false,
            match opened with
            | some (.started (.error (.cannotResume "sess-9"))) => true
            | _ => false]
        saw (checks.all id) s!"{checks}" },
    { name :=
        "the pump's lost session in a turn ends the turn failed, then the session failed, with its words, and a later request is refused ended"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let client := client.tell (.sent session (some 1))
        let client := client.tell (.lost session "gone")
        let (events, client) := client.take session
        let (prompted, _) := client.ask (.prompted session "y")
        let refusedEnded :=
          match prompted with
          | some (.agents (.error .ended)) => true
          | _ => false
        saw
            (events == #[.turnStarted, .turnEnded (.failed "gone"), .ended (.failed "gone")] &&
              refusedEnded)
            s!"{repr events}; refused ended {refusedEnded}" },
    { name := "an input the agent refuses starts no turn, and a later change queues no turnStarted"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "x")
        let client := client.tell (.promptRefused session "busy")
        let (refused, client) := client.take session
        let client := client.drawAll session #[.chunk (some "msg-1") "Hi"]
        let (later, _) := client.take session
        saw (refused.isEmpty && !later.contains .turnStarted && !later.isEmpty)
            s!"{repr refused} {repr later}" },
    { name :=
        "an apply that brings a permission request answers its permit, of the session's agent and root, and a stop answers the tickets still pending, once; an apply of chunks alone answers none, and a stop after the agent's end closes nothing"
      run := do
        let (client, session) := Client.opened
        let (_, client) := client.take session
        let client := client.tell (.prompted session "ask")
        let (quiet, client) := client.ask (.apply session #[.chunk (some "msg-1") "Asking."])
        let (asked, client) :=
          client.ask (.apply session #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions])
        let (stopped, client) := client.ask (.stop session)
        let (again, _) := client.ask (.stop session)
        -- the agent's end, then a stop
        let (other, number) := Client.opened
        let other := other.tell (.prompted number "ask")
        let other :=
          other.drawAll number #[.permission 1 (some 1) Fake.editAsked Fake.adapterOptions]
        let (ending, other) := other.ask (.apply number #[.ended (.exited 0)])
        let (late, _) := other.ask (.stop number)
        let permitOf (reply : Option Reply) : Option Permit :=
          match reply with
          | some (.applied (.ok (_, permit))) => permit
          | _ => none
        let closedOf (reply : Option Reply) : Option (Array Nat) :=
          match reply with
          | some (.closed (.ok tickets)) => some tickets
          | _ => none
        let askedOk :=
          (permitOf asked).any fun permit =>
            permit.conversation.agent == "claude-code" &&
              permit.conversation.root == "/work/example" &&
              permit.conversation.pending == #[1]
        let endingOk := (permitOf ending).any fun permit => permit.conversation.pending == #[1]
        saw
            ((permitOf quiet).isNone && askedOk && closedOf stopped == some #[1] &&
              closedOf again == some #[] &&
              endingOk &&
              closedOf late == some #[])
            s!"stopped {repr stopped}; again {repr again}; late {repr late}" },
    { name := "a refused open that is no resume answers awaitOpened with the refusal's own words"
      run := do
        let (client, number) :=
          match ({} : Client).ask Client.create with
          | (some (.created number), client) =>
            (client.tell (.refused number "no such agent"), number)
          | (_, client) => (client, 0)
        let (opened, _) := client.ask (.awaitOpened number)
        match opened with
        | some (.started (.error refusal)) =>
          saw (refusal == .refused "no such agent") refusal.describe
        | _ =>
          saw false "not answered with a refusal" },
    { name :=
        "a message's text that does not extend the text sent queues a replace of the whole item"
      run := do
        let session := Session.new 1 none
        let session :=
          (session.text "1/message/msg-1" .output "Hello").text "1/message/msg-1" .output "Help"
        let events :=
          session.queue.filterMap fun entry =>
            match entry with
            | .event event => some event
            | .owed .. => none
        saw
            (events ==
              #[.add { id := "1/message/msg-1", kind := .output, content := .markdown "Hello" },
                .replace { id := "1/message/msg-1", kind := .output, content := .markdown "Help" }])
            s!"{repr events}" }]

end AcpTest
