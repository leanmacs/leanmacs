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
- **AC4**: a REPL session's permission item's answer, `agent-answer 1
  allow-once <n>` as its option span runs it, sends the agents session
  the answer, and the item is replaced in its answered form.
- **AC5**: an interrupt of the in-flight `work` turn sends the agents
  session `cancel`, and the turn ends interrupted.
- **An agent config does not define**: a backend named after it refuses its
  start, `no such agent`, and the agents fake is handed nothing.
- **A start cancelled while the session opens** (`startPackage`): the
  start parked in `awaitOpened`, its post of `acp-repl-open` on the host's
  queue, the host takes the post, which starts the pump, then the cancel,
  as repl's close of a buffer whose session is starting cancels its
  session job; stepped to rest, the pump has ended, the agent's child is
  killed and nothing holds a request.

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
`work` over the backend `claude-code` and says what it returns. -/
def checkPackage (work : ReplApi.Backend → JobM String) : Package :=
  { name := "test-repl-check"
    setup := do
      Extension.workJob ReplApi.Backend replCheckName fun backends _ _ => do
          match ReplApi.Backend.choose backends Acp.claudeCode.name with
          | none =>
            return message s!"{replCheckName}: no backend"
          | some backend =>
            let saw ← work backend
            return message s!"{replCheckName}: {saw}"
      commandWith replCheckName fun _ => discard <| startJob replCheckName }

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

/-- Runs `work` as the check's job on a stage over `Fake.resumable`, steps
to rest, and hands `check` what the job said and the fake. -/
def onReplStage (context : HostContext) (packages : Array Package)
    (work : ReplApi.Backend → JobM String) (check : String → Fake → IO Bool) : IO Bool :=
  withConversation context packages Fake.resumable (extra := #[checkPackage work])
    fun session fake _ => do
    session.ask [.reload]
    session.ask [.open opened]
    session.step
    session.ask [.run replCheckName]
    session.step
    check (← session.echo) fake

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
                s!"killed before {repr killedBefore}; opened before {openedBefore}; killed {repr killed}; quiescent {quiescent}; unquiet {unquiet}" }]

end AcpTest.Linked
