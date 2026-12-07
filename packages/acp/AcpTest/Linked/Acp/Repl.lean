import AcpTest.Acp.Permissions.Audit
import AcpTest.Linked.Support.Audit
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Stage
import ReplApi.Backend
import ReplApiTest.Contract
import ReplApiTest.Linked.Contract

/-!
# Linked tests: `Acp/Repl.lean`, acp as a REPL backend

acp's backend for `claude-code` through jobs on the headless host stepped
on the check's thread over `agents-api`'s fake (`Fake.resumable`, whose
prompts' texts say what they give and whose store holds `sess-0001`), its
agent's child the stage's process fake, paused for ever
(`AcpTest/Linked/Support/Stage.lean`). The service `acp-repl` is made by
the stage over its stepped completions, as each host makes a package's
Lean service. A check runs as one job of its own package's
(`checkPackage`), registered over `ReplApi.Backend` so it reaches the
backend by name, as repl does; it finishes by saying what it saw in the
echo area, and the check steps the session to rest. Every session a check
starts is stopped before its job ends. The backend's start posts to the
editor thread, so these run on a stage and not in a job with no editor
thread (`Contract.inJob`).

- **AC1** (repl-mode phase 5): each of `repl-api`'s contract properties
  (`ReplApiTest.Contract.properties`), driven through the backend
  (`Contract.Driver.ofBackend`), holds, one check a property: the inputs
  `Read notes.txt.` and `Again.`, the interruptible `work`, the query
  `.complete "/" 1`, the resumable `sess-0001`, in the workspace's root.
- **AC2**, on a stage whose syntax tree answers the core's Markdown
  fixtures (`withConversation`'s `markdown`), over `markdownReply`: the
  fixtures' agent reply (`Editor.Test.Markdown.agentReply`), sent in two
  chunks of one message, is one Markdown item, `1/message/msg-1`, added
  then appended, its text the whole reply, and the core's rendered
  Markdown view, the one a REPL buffer draws each Markdown item through
  (`Repl/Rendered.lean`), renders that text, its prose in `text.prose`.
  It is acp's half: that a REPL buffer draws a Markdown item rendered,
  whatever its backend, is repl's (its linked `renderedChecks`). The
  fixture `repl-reply` cannot show it: the fixture harness registers no
  Markdown grammar, so there the item is drawn as its source, in
  `repl.output`.
- **AC3**: the edit's tool call item, as added pending by the input `ask`
  and as replaced completed by the answer, carries the chosen view's one
  fold over the whole call, `folded`, its placeholder the call's folded
  summary row (`Acp.Conversation.callRow call true`), keyed
  `Acp.Conversation.toolCallKey`.
- **AC4**: a REPL session's permission item's answer, `agent-answer 1
  allow-once <n>` as its option span runs it, sends the agents session
  the answer, and the item is replaced in its answered form.
- **AC5**: an interrupt of the in-flight `work` turn sends the agents
  session `cancel`, and the turn ends interrupted.
- **An agent config does not define**: a backend named after it refuses its
  start, `no such agent`, and the agents fake is handed nothing.
- **A resume of a record whose agent config no longer defines**
  (`goneRecordPackage`): `agent-visit` of a record of `gone-agent`, as one
  renamed or removed from config leaves, links its mirror, then the pump
  refuses it, `no such agent`, and ends the mirror and the record with
  those words, the agents fake handed nothing.
- **A start cancelled while the session opens** (`startPackage`): the
  start parked in `awaitOpened`, its post of `acp-repl-open` on the host's
  queue, the host takes the post, which starts the pump, then the cancel,
  as repl's close of a buffer whose session is starting cancels its
  session job; stepped to rest, the pump has ended, the agent's child is
  killed and nothing holds a request.
- **The policy and the audit log** (`replPermissionChecks`), on a stage
  with a state directory: a REPL session's requests are audited as the
  chat's are, under `repl=<n>`: `asked` and `decided` by the default
  policy, which asks, `answered` by the user from the item's span, and a
  request still pending at the stop `closed`; and a configured policy that
  answers `allow_once` (`allowOncePolicy`) sends its answer, audited
  `by=policy`, and the turn ends.
- **The answer's refusals** (`replAnswerRefusalChecks`; plan D8: a refusal
  finishes with a message under `agent-answer`, as the chat's does), on a
  stage with a state directory, the check's job leaving session 1 open on
  the input `ask` (`askedWork`) and `agent-answer 1 allow-once 1` run
  from the check's thread with the arguments an option span holds
  (`driverPackage`): refused at the session for a request the configured
  policy answered first, and after the stop, each sending the agent
  nothing and auditing nothing; and, by a forced interleaving (both
  commands run before any fake steps), a second answer queued beside the
  first, refused by the agents session and audited `refused` after the
  first's `answered`, and an answer queued beside the stop, sent, audited
  `answered`, and its report to the stopped session refused.

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- The name of the check's command and job. -/
def replCheckName : String :=
  "test-repl-check"

/-- A package whose command `test-repl-check` starts its job, which runs
`work` over the backend `claude-code`, then what `work` hands back on the
editor thread, and says what that returns. -/
def checkPackageOnEditor (work : ReplApi.Backend → JobM (EditorM String)) : Package :=
  { name := "test-repl-check"
    setup := do
      Extension.workJob ReplApi.Backend replCheckName fun backends _ _ => do
          match ReplApi.Backend.choose backends Acp.claudeCode.name with
          | none =>
            return message s!"{replCheckName}: no backend"
          | some backend =>
            let onEditor ← work backend
            return do
              let saw ← onEditor
              message s!"{replCheckName}: {saw}"
      commandWith replCheckName fun _ => discard <| startJob replCheckName }

/-- A package whose command `test-repl-check` starts its job, which runs
`work` over the backend `claude-code` and says what it returns. -/
def checkPackage (work : ReplApi.Backend → JobM String) : Package :=
  checkPackageOnEditor fun backend => do
    let saw ← work backend
    return pure saw

/-- The name of the check's command that starts its start job, keyed by its
name, and of that job, which starts a session of the backend `claude-code`
in the workspace's root. -/
def replStartName : String :=
  "test-repl-start"

/-- The name of the check's command that cancels the start job, as repl's
close of a buffer whose session is starting cancels its session job. -/
def replCancelName : String :=
  "test-repl-cancel"

/-- A package whose command `test-repl-start` starts its keyed job, which
starts a session of the backend `claude-code` and says how it went, and
whose command `test-repl-cancel` cancels that job. -/
def startPackage : Package :=
  { name := "test-repl-start"
    setup := do
      Extension.workJob ReplApi.Backend replStartName fun backends _ _ => do
          match ReplApi.Backend.choose backends Acp.claudeCode.name with
          | none =>
            return message s!"{replStartName}: no backend"
          | some backend =>
            match ← backend.start { context := .workspace root } with
            | .ok started =>
              return message s!"{replStartName}: started {started.session}"
            | .error refusal =>
              return message s!"{replStartName}: {refusal.describe}"
      commandWith replStartName fun _ =>
          discard <| startJob replStartName (key := some replStartName)
      commandWith replCancelName fun _ => cancelJob replStartName }

/-- The contract's scenario on the stage. -/
def replScenario : ReplApiTest.Contract.Scenario :=
  { context := .workspace root, inputs := ("Read notes.txt.", "Again."), interruptible := "work"
    query := .complete "/" 1, resumable := some "sess-0001" }

/-- Runs `checking`'s command `test-repl-check` on a stage over `script`,
by default `Fake.resumable`, with the state directory `state`, the packages
`extra` before `checking`, and the Markdown fixtures' parses with
`markdown` (`withConversation`), steps to rest, and hands `check` what the
job said, the fake and the stage's fakes, with the session to go on
driving. -/
def onReplStageOf (context : HostContext) (packages : Array Package) (checking : Package)
    (check : Session → String → Fake → Stage.Fakes → IO Bool)
    (state : Option System.FilePath := none) (extra : Array Package := #[])
    (script : Fake.Script := Fake.resumable) (markdown : Bool := false) : IO Bool :=
  withConversation context packages script (state := state) (markdown := markdown) (extra :=
    extra.push checking) fun session fake fakes => do
    session.ask [.reload]
    session.ask [.open opened]
    session.step
    session.ask [.run replCheckName]
    session.step
    check session (← session.echo) fake fakes

/-- Runs `work` as the check's job on a stage over `Fake.resumable`, with the
state directory `state` and the packages `extra` before the check's own,
steps to rest, and hands `check` what the job said, the fake and the
stage's fakes. -/
def onReplStageWith (context : HostContext) (packages : Array Package)
    (work : ReplApi.Backend → JobM String) (check : String → Fake → Stage.Fakes → IO Bool)
    (state : Option System.FilePath := none) (extra : Array Package := #[]) : IO Bool :=
  onReplStageOf context packages (checkPackage work) (fun _ => check) (state := state) (extra :=
    extra)

/-- Runs `work` as the check's job on a stage over `Fake.resumable`, steps
to rest, and hands `check` what the job said and the fake. -/
def onReplStage (context : HostContext) (packages : Array Package)
    (work : ReplApi.Backend → JobM String) (check : String → Fake → IO Bool) : IO Bool :=
  onReplStageWith context packages work fun echo fake _ => check echo fake

/-- Reads `session`'s batches in a job until one holds an event `done`
accepts: every event read, or none past `ReplApiTest.Contract.readBound`
batches or a refusal. -/
def takeUntil (backend : ReplApi.Backend) (session : Nat) (done : ReplApi.Event → Bool) :
    JobM (Array ReplApi.Event) := do
  let mut events := #[]
  for _ in [0:ReplApiTest.Contract.readBound] do
    match ← backend.next session with
    | .error _ =>
      return events
    | .ok batch =>
      events := events ++ batch.events
      if batch.events.any done then
        return events
  return events

/-- Stops `session` and reads to its end. -/
def stopRepl (backend : ReplApi.Backend) (session : Nat) : JobM Unit := do
  discard <| backend.order session .stop
  discard <| takeUntil backend session fun event => event matches .ended _

/-- The command a REPL permission item's option span `option` runs, among
`events`: the span of the first add of `permission/<ticket>`. -/
def answerSpan? (events : Array ReplApi.Event) (ticket : Nat) (option : String) :
    Option Invocation :=
  events.findSome? fun event =>
    match event with
    | .add { id, content := .rich rich, .. } =>
      if id != s!"permission/{ticket}" then none
      else
        rich.links.findSome? fun link =>
          match link.target with
          | .command invocation =>
            if invocation.arguments.take 2 == [.nat ticket, .str option] then some invocation
            else none
          | _ => none
    | _ => none

/-- Whether `event` adds the item `id`. -/
def adds (id : String) (event : ReplApi.Event) : Bool :=
  match event with
  | .add item => item.id == id
  | _ => false

/-- Whether `event` appends to the item `id`. -/
def appendsTo (id : String) (event : ReplApi.Event) : Bool :=
  match event with
  | .append appended _ => appended == id
  | _ => false

/-- The Markdown text of the item `id` among `events`: its add's source,
then each append's text; none unless it was added as Markdown. -/
def markdownText? (events : Array ReplApi.Event) (id : String) : Option String :=
  events.foldl
    (fun text event =>
      match event with
      | .add { id := added, content := .markdown source, .. } =>
        if added == id then some source else text
      | .append appended more => if appended == id then text.map (· ++ more) else text
      | _ => text)
    none

/-- The Markdown fixtures' agent reply (`Editor.Test.Markdown.agentReply`)
in two chunks: its first paragraph, then the rest. -/
def replyChunks : String × String :=
  let source := Editor.Test.Markdown.agentReply.source
  match source.splitOn "\n\n" with
  | first :: rest => (first ++ "\n\n", "\n\n".intercalate rest)
  | [] => (source, "")

/-- `Fake.resumable`, but the prompt `md` gives `replyChunks` as two chunks
of the message `msg-1`, then the turn's end. -/
def markdownReply : Fake.Script :=
  { Fake.resumable with
    onPrompt := fun turn text =>
      if text == "md" then
        [.event (.chunk (some "msg-1") replyChunks.1), .event (.chunk (some "msg-1") replyChunks.2),
          .endTurn "end_turn"]
      else Fake.resumable.onPrompt turn text }

/-- The name of the check's command that runs `agent-answer 1 allow-once 1`,
as a REPL item's option span runs it: the request 1 of REPL session 1
answered `allow-once`. -/
def replAnswerName : String :=
  "test-repl-answer"

/-- The name of the check's command and job that stops REPL session 1 and
reads to its end. -/
def replStopName : String :=
  "test-repl-stop"

/-- A package whose command `test-repl-answer` runs `agent-answer 1
allow-once 1` with the arguments an option span holds, and whose command
`test-repl-stop` starts its job, which stops REPL session 1, reads to its
end and says nothing. -/
def driverPackage : Package :=
  { name := "test-repl-driver"
    setup := do
      Extension.workJob ReplApi.Backend replStopName fun backends _ _ => do
          if let some backend := ReplApi.Backend.choose backends Acp.claudeCode.name then
            stopRepl backend 1
          return pure ()
      commandWith replStopName fun _ => discard <| startJob replStopName
      commandWith replAnswerName fun _ =>
          invoke
            { command := Acp.Conversation.answerName
              arguments := [.nat 1, .str "allow-once", .nat 1] } }

/-- The `asked` line of the request the table's `ask` parks as ticket
`ticket` of turn `turn`, held by REPL session `session`. -/
def replAskedLine (session ticket turn : Nat) : String :=
  (askedLine.replace "conversation=1" s!"repl={session}").replace "\tticket=1\tturn=1"
    s!"\tticket={ticket}\tturn={turn}"

/-- The checks of acp's REPL backend's permission requests: the policy and
the audit log they share with the chat. -/
def replPermissionChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a REPL session's permission requests are audited as the chat's are, under repl=<n>: asked and decided by the default policy, answered by the user from the item's span, and a request pending at the stop closed"
      run := do
        onReplStageWith context packages (state := some stateDirectory)
            (fun backend => do
              let .ok started ← backend.start { context := .workspace root } | return "not started"
              let n := started.session
              discard <| backend.order n (.input "ask")
              let asked ← takeUntil backend n (adds "permission/1")
              let some invocation := answerSpan? asked 1 "allow-once"
                | return s!"no answer link: {repr asked}"
              post invocation
              discard <| takeUntil backend n fun event => event matches .turnEnded _
              discard <| backend.order n (.input "ask")
              discard <| takeUntil backend n (adds "permission/2")
              stopRepl backend n
              return s!"session {n}")
            fun echo fake fakes => do
            let held ← logHeld fakes
            let orders ← ordersOf fake
            let expected :=
              logText
                [replAskedLine 1 1 1, "decided\trepl=1\tticket=1\tpolicy=default\tdecision=ask",
                  "answered\trepl=1\tticket=1\toption=allow-once\tby=user", replAskedLine 1 2 2,
                  "decided\trepl=1\tticket=2\tpolicy=default\tdecision=ask",
                  "closed\trepl=1\tticket=2\treason=session stopped"]
            saw
                (says echo "session 1" && held == expected &&
                  orders == #[.prompt "ask", .answer 1 "allow-once", .prompt "ask"])
                s!"{echo}; held {repr held}; orders {repr orders}" },
    { name :=
        "a REPL session's permission request is decided by the configured policy: one that answers allow_once sends the answer, audited by=policy, and the turn ends"
      run := do
        onReplStageWith context packages (state := some stateDirectory) (extra :=
            #[allowOncePolicy])
            (fun backend => do
              let .ok started ← backend.start { context := .workspace root } | return "not started"
              let n := started.session
              discard <| backend.order n (.input "ask")
              let events ← takeUntil backend n fun event => event matches .turnEnded _
              stopRepl backend n
              return s!"ended {events.contains (.turnEnded .completed)}")
            fun echo fake fakes => do
            let held ← logHeld fakes
            let orders ← ordersOf fake
            let expected :=
              logText
                [replAskedLine 1 1 1,
                  "decided\trepl=1\tticket=1\tpolicy=default\tdecision=allow-once",
                  "answered\trepl=1\tticket=1\toption=allow-once\tby=policy"]
            saw
                (says echo "ended true" && held == expected &&
                  orders == #[.prompt "ask", .answer 1 "allow-once"])
                s!"{echo}; held {repr held}; orders {repr orders}" }]

/-- The check's job for the answer's refusals: starts session 1, sends it
`ask`, reads until an event `done` accepts, stops the session when `stop`,
and says the session and whether the turn completed. -/
def askedWork (done : ReplApi.Event → Bool) (stop : Bool := false) (backend : ReplApi.Backend) :
    JobM String := do
  let .ok started ← backend.start { context := .workspace root } | return "not started"
  let n := started.session
  discard <| backend.order n (.input "ask")
  let events ← takeUntil backend n done
  if stop then
    stopRepl backend n
  return s!"session {n}, completed {events.contains (.turnEnded .completed)}"

/-- The checks of `acp-repl-answer`'s refusals (plan D8: a refusal finishes
with a message under `agent-answer`, as the chat's does), on a stage with a
state directory, `agent-answer 1 allow-once 1` run as a REPL item's option
span runs it (`driverPackage`): refused at the session, for a request the
configured policy answered first and after the stop; refused by the agents
session, for a second answer queued beside the first; and the session
stopped between the answer's send and its report. -/
def replAnswerRefusalChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a user's answer from a REPL item's span to a request the configured policy answered first is refused at the session, said under agent-answer, sends the agent no second answer and is not audited"
      run := do
        onReplStageOf context packages (state := some stateDirectory) (extra :=
            #[allowOncePolicy, driverPackage])
            (checkPackage (askedWork fun event => event matches .turnEnded _))
            fun session echo fake fakes => do
            session.ask [.run replAnswerName]
            session.step
            let answered ← session.echo
            session.ask [.run replStopName]
            session.step
            let held ← logHeld fakes
            let orders ← ordersOf fake
            saw
                (says echo "session 1, completed true" &&
                  says answered
                    s!"{Acp.Conversation.answerName}: no permission request 1 is pending" &&
                  orders == #[.prompt "ask", .answer 1 "allow-once"] &&
                  held ==
                    logText
                      [replAskedLine 1 1 1,
                        "decided\trepl=1\tticket=1\tpolicy=default\tdecision=allow-once",
                        "answered\trepl=1\tticket=1\toption=allow-once\tby=policy"])
                s!"{echo}; {answered}; held {repr held}; orders {repr orders}" },
    { name :=
        "a user's answer from a REPL item's span after the session was stopped is refused at the session, said under agent-answer, sends the agent nothing and is not audited"
      run := do
        onReplStageOf context packages (state := some stateDirectory) (extra := #[driverPackage])
            (checkPackage (askedWork (adds "permission/1") (stop := true)))
            fun session echo fake fakes => do
            session.ask [.run replAnswerName]
            session.step
            let answered ← session.echo
            let held ← logHeld fakes
            let orders ← ordersOf fake
            saw
                (says echo "session 1, completed false" &&
                  says answered
                    s!"{Acp.Conversation.answerName}: {ReplApi.Refusal.ended.describe}" &&
                  orders == #[.prompt "ask"] &&
                  held ==
                    logText
                      [replAskedLine 1 1 1,
                        "decided\trepl=1\tticket=1\tpolicy=default\tdecision=ask",
                        "closed\trepl=1\tticket=1\treason=session stopped"])
                s!"{echo}; {answered}; held {repr held}; orders {repr orders}" },
    { name :=
        "a second answer from a REPL item's span, queued beside the first before either is sent, is refused by the agents session: audited refused by=user after the first's answered, and said under agent-answer"
      run := do
        onReplStageOf context packages (state := some stateDirectory) (extra := #[driverPackage])
            (checkPackage (askedWork (adds "permission/1"))) fun session echo fake fakes => do
            -- The forced interleaving: both commands run before any fake
            -- steps, so both answer jobs wait in the fake scheduler, each
            -- checked at the session while the request is still pending.
            session.send (.run replAnswerName)
            session.send (.run replAnswerName)
            unless ← session.handled do
              return false
            session.step
            let answered ← session.echo
            session.ask [.run replStopName]
            session.step
            let held ← logHeld fakes
            let orders ← ordersOf fake
            saw
                (says echo "session 1, completed false" &&
                  says answered
                    s!"{Acp.Conversation.answerName}: refused: the ticket 1 is not parked" &&
                  orders == #[.prompt "ask", .answer 1 "allow-once", .answer 1 "allow-once"] &&
                  held ==
                    logText
                      [replAskedLine 1 1 1,
                        "decided\trepl=1\tticket=1\tpolicy=default\tdecision=ask",
                        "answered\trepl=1\tticket=1\toption=allow-once\tby=user",
                        "refused\trepl=1\tticket=1\toption=allow-once\tby=user\treason=refused: the ticket 1 is not parked"])
                s!"{echo}; {answered}; held {repr held}; orders {repr orders}" },
    { name :=
        "an answer from a REPL item's span, queued beside the stop before either runs, is checked at the session before the stop and sent to the agent, audited answered after the stop's closed, and the refusal of its report to the stopped session said under agent-answer"
      run := do
        onReplStageOf context packages (state := some stateDirectory) (extra := #[driverPackage])
            (checkPackage (askedWork (adds "permission/1"))) fun session echo fake fakes => do
            -- The forced interleaving: the answer and the stop run before
            -- any fake steps, so the answer job is checked at the session
            -- first, then the stop ends the session before the answer's
            -- report.
            session.send (.run replAnswerName)
            session.send (.run replStopName)
            unless ← session.handled do
              return false
            session.step
            let answered ← session.echo
            let held ← logHeld fakes
            let orders ← ordersOf fake
            saw
                (says echo "session 1, completed false" &&
                  says answered
                    s!"{Acp.Conversation.answerName}: {ReplApi.Refusal.ended.describe}" &&
                  orders == #[.prompt "ask", .answer 1 "allow-once"] &&
                  held ==
                    logText
                      [replAskedLine 1 1 1,
                        "decided\trepl=1\tticket=1\tpolicy=default\tdecision=ask",
                        "closed\trepl=1\tticket=1\treason=session stopped",
                        "answered\trepl=1\tticket=1\toption=allow-once\tby=user"])
                s!"{echo}; {answered}; held {repr held}; orders {repr orders}" }]

/-- The agent no config defines, as one renamed or removed from config
since its record was kept. -/
def goneAgent : String :=
  "gone-agent"

/-- The name of the check's command that adds to the workspace's table a
record of `goneAgent`, not running, whose session `sess-0001` the agent's
store holds, and says its id. -/
def goneRecordName : String :=
  "test-repl-gone-record"

/-- The package of `test-repl-gone-record`. -/
def goneRecordPackage : Package :=
  { name := "test-repl-gone-record"
    setup := do
      commandWith goneRecordName fun _ => do
          let id ← Acp.Table.mint
          let added ←
            Acp.Table.add
                { id, agent := goneAgent, location := .local root, sessionId := some "sess-0001" }
          message s!"gone record: {id} {added}" }

/-- The checks of acp's REPL backend. -/
def replChecks (context : HostContext) (packages : Array Package) : List Check :=
  (ReplApiTest.Contract.properties.map fun property =>
      { name :=
          s!"repl-mode phase 5 AC1: acp's backend for claude-code over agents-api's fake: {property.name}"
        run := do
          onReplStage context packages
              (fun backend => do
                let (held, saw) ←
                  property.holds (ReplApiTest.Contract.Driver.ofBackend backend fun _ => pure ())
                      replScenario
                return s!"held {held}: {saw}")
              fun echo _ => saw (says echo s!"{replCheckName}: held true") echo }) ++
    [{  name :=
          "repl-mode phase 5 AC2: a reply streamed in two chunks of one message is one Markdown item, added then appended, its text the whole reply, which the core's rendered Markdown view, the one a REPL buffer draws a Markdown item through, renders with its prose in text.prose"
        run := do
          onReplStageOf context packages (script := markdownReply) (markdown := true)
              (checkPackageOnEditor fun backend => do
                let .ok started ←
                  backend.start { context := .workspace root } | return pure "not started"
                let n := started.session
                discard <| backend.order n (.input "md")
                let events ← takeUntil backend n fun event => event matches .turnEnded _
                stopRepl backend n
                let id := "1/message/msg-1"
                let added := (events.filter (adds id)).size
                let appended := (events.filter (appendsTo id)).size
                let some text := markdownText? events id
                  | return pure s!"no Markdown item {id}: {repr events}"
                let whole := text == Editor.Test.Markdown.agentReply.source
                return do
                  match ← Editor.Markdown.renderDocument text with
                  | .error _ =>
                    return s!"added {added}, appended {appended}, whole {whole}, its parse refused"
                  | .ok doc =>
                    let faces := doc.richText.spans.map (·.face.name)
                    return s!"added {added}, appended {appended}, whole {whole}, prose {faces.contains "text.prose"}")
              fun _ echo _ _ =>
              saw (says echo "added 1, appended 1, whole true, prose true") echo },
      { name :=
          "repl-mode phase 5 AC4: agent-answer 1 allow-once <n>, as a REPL item's option span runs it, sends the agents session the answer, and the permission item is replaced in its answered form"
        run := do
          onReplStage context packages
              (fun backend => do
                let .ok started ←
                  backend.start { context := .workspace root } | return "not started"
                let n := started.session
                discard <| backend.order n (.input "ask")
                let asked ←
                  takeUntil backend n fun event =>
                      match event with
                      | .add item => item.id == "permission/1"
                      | _ => false
                let link :=
                  asked.findSome? fun event =>
                    match event with
                    | .add { id := "permission/1", content := .rich rich, .. } =>
                      rich.links.findSome? fun link =>
                        match link.target with
                        | .command invocation =>
                          if invocation.arguments.take 2 == [.nat 1, .str "allow-once"] then
                            some invocation
                          else none
                        | _ => none
                    | _ => none
                let some invocation := link | return s!"no answer link: {repr asked}"
                post invocation
                let answered ←
                  takeUntil backend n fun event =>
                      match event with
                      | .turnEnded _ => true
                      | _ => false
                stopRepl backend n
                let answers (rich : RichText) :=
                  rich.links.any fun link =>
                    match link.target with
                    | .command invocation => invocation.command == Acp.Conversation.answerName
                    | _ => false
                let replaced :=
                  answered.any fun event =>
                    match event with
                    | .replace { id := "permission/1", content := .rich rich, .. } => !answers rich
                    | _ => false
                let spanRuns :=
                  invocation.command == Acp.Conversation.answerName &&
                    invocation.arguments == [.nat 1, .str "allow-once", .nat n]
                return s!"span {spanRuns}, replaced {replaced}, ended {answered.contains (.turnEnded .completed)}")
              fun echo fake => do
              let orders ← ordersOf fake
              saw
                  (says echo "span true, replaced true, ended true" &&
                    orders == #[.prompt "ask", .answer 1 "allow-once"])
                  s!"{echo}; orders {repr orders}" },
      { name :=
          "repl-mode phase 5 AC3: the edit's tool call item, added pending and replaced completed, carries the chosen view's one fold over the whole call, folded, its placeholder the call's folded summary row"
        run := do
          onReplStage context packages
              (fun backend => do
                let .ok started ←
                  backend.start { context := .workspace root } | return "not started"
                let n := started.session
                discard <| backend.order n (.input "ask")
                let asked ← takeUntil backend n (adds "permission/1")
                let some invocation :=
                  answerSpan? asked 1 "allow-once" | return s!"no answer link: {repr asked}"
                post invocation
                let answered ←
                  takeUntil backend n fun event =>
                      match event with
                      | .turnEnded _ => true
                      | _ => false
                stopRepl backend n
                let foldedWhole (call : ToolCall) (rich : RichText) : Bool :=
                  rich.folds ==
                    #[{ start := 0, stop := rich.text.utf8ByteSize
                        key := Acp.Conversation.toolCallKey
                        text := Acp.Conversation.callRow call true, folded := true }]
                let added :=
                  asked.any fun event =>
                    match event with
                    | .add { id := "call/call-edit-1", content := .rich rich, .. } =>
                      foldedWhole Fake.editPending rich
                    | _ => false
                let replaced :=
                  answered.any fun event =>
                    match event with
                    | .replace { id := "call/call-edit-1", content := .rich rich, .. } =>
                      foldedWhole Fake.editCompleted rich
                    | _ => false
                return s!"added folded {added}, replaced folded {replaced}")
              fun echo _ => saw (says echo "added folded true, replaced folded true") echo },
      { name :=
          "repl-mode phase 5 AC5: an interrupt of the in-flight work turn sends the agents session cancel, and the turn ends interrupted"
        run := do
          onReplStage context packages
              (fun backend => do
                let .ok started ←
                  backend.start { context := .workspace root } | return "not started"
                let n := started.session
                discard <| backend.order n (.input "work")
                discard <|
                    takeUntil backend n fun event =>
                      match event with
                      | .add item => item.id == "call/call-bash-1"
                      | _ => false
                discard <| backend.order n .interrupt
                let ended ← takeUntil backend n fun event => event matches .turnEnded _
                stopRepl backend n
                return s!"interrupted {ended.contains (.turnEnded .interrupted)}")
              fun echo fake => do
              let orders ← ordersOf fake
              saw (says echo "interrupted true" && orders == #[.prompt "work", .cancel])
                  s!"{echo}; orders {repr orders}" },
      { name :=
          "a backend for an agent config does not define refuses its start, no such agent, and starts no child"
        run := do
          onReplStage context packages
              (fun _ => do
                match ← (Acp.Repl.backend "no-such-agent").start { context := .workspace root } with
                | .ok started =>
                  return s!"started {started.session}"
                | .error refusal =>
                  return s!"no such agent {refusal == .refused "no such agent"}: {refusal.describe}")
              fun echo fake => do
              let log ← fake.log
              saw (says echo "no such agent true" && log.isEmpty) s!"{echo}; log {log.size}" },
      { name :=
          "a resume of a record whose agent config no longer defines is refused, no such agent, and ends the mirror it linked and the record, asking the agent nothing"
        run :=
          withConversation context packages Fake.resumable (extra := #[goneRecordPackage])
            fun session fake _ => do
            session.ask [.reload]
            session.ask [.open opened]
            session.step
            session.ask [.run goneRecordName]
            session.step
            let added ← session.echo
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let table ← tableText session
            let lines ← conversationLines session
            let log ← fake.log
            saw
                (says added "gone record: 1 true" &&
                  table ==
                    s!"1|sess-0001|{goneAgent} 1|{goneAgent}|{root}|idle|nothing|no such agent" &&
                  lines.contains "-- session ended: no such agent" &&
                  log.isEmpty)
                s!"{added}; table {table}; lines {lines}; log {log.size}" },
      { name :=
          "a start cancelled before the pump reports the session open, as closing a REPL buffer whose session is starting cancels it, ends the pump, which kills the agent's child"
        run :=
          withConversation context packages Fake.resumable (extra := #[startPackage])
            fun session fake fakes => do
            session.ask [.reload]
            session.ask [.open opened]
            session.step
            -- The start job runs, mints the session, posts acp-repl-open and
            -- parks in awaitOpened; the post waits on the host's queue.
            session.ask [.run replStartName]
            discard <| stepFakes fakes
            let killedBefore := (← fakes.services.processes.model).killed
            let openedBefore := (← fake.log).size
            -- The host takes the post, which starts the pump, not yet run,
            -- then the cancel, which withdraws the start's awaitOpened.
            session.ask [.run replCancelName]
            session.step
            let killed := (← fakes.services.processes.model).killed
            let quiescent ← fake.quiescent
            let unquiet ← fakes.unquiet
            saw
                (killedBefore.isEmpty && openedBefore == 0 && killed == #[agentChild.command] &&
                  quiescent &&
                  unquiet.isEmpty)
                s!"killed before {repr killedBefore}; opened before {openedBefore}; killed {repr killed}; quiescent {quiescent}; unquiet {unquiet}" }] ++
    replPermissionChecks context packages ++
    replAnswerRefusalChecks context packages

end AcpTest.Linked
