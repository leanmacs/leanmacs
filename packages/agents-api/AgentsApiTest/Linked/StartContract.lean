import AgentsApi.Sessions
import AgentsApi.Start
import AgentsApi.Table
import AgentsApiTest.Check
import AgentsApiTest.Fake
import Editor.Api
import Editor.Extension
import Editor.File.Model
import Editor.Job.Fake
import Editor.Process.Model
import Editor.Setup
import Editor.Test.Linked.Host
import Editor.Test.Workspace
import FilesApiTest.Fake

/-!
# The start contract

The properties every implementation of the start request is held to
(`AgentsApi/Start.lean`), published for an implementation's linked test:
`startContractChecks context implementation` runs each on a host stepped
on the check's thread (`Editor.Test.Linked.Stage.stepped`), so every job's
code and every request runs on a step of the check's. `agents-api`'s own
linked test runs it on the start fake (`AgentsApiTest/StartFake.lean`), the
model, and `acp`'s on its `agent-start`.

Each check's stage (`withStartStage`) is handed `files-api`'s fake, the
core's test kit's attach stand-in (a buffer that takes in a file gets the
workspace at `/work/example`), the implementation's packages, and a caller
package of the contract's own (`callerPackage`), which registers the
agents `contract-agent` and `contract-unstartable` at `AgentsApi.Agent` and
the command `contract-start`, which asks for the check's request with
`AgentsApi.start` and keeps whether it ran, the command
`contract-item-sessions`, which says the sessions
`AgentsApi.sessionsWithItem` finds for `contractItem`'s reference and how
many it finds for another, and the command `contract-session-names`,
which says the display name (`AgentRecord.name`) of each session of the
calling buffer's project's agent table (`Table.store`). Its service `agents` is
`agents-api`'s fake (`AgentsApiTest.Fake`) over `Fake.conversation`, whose
prompt ends its turn; its process fake runs `contract-agent`'s child,
paused for ever, and refuses any other.

1. A start request for `/work/example` with the first prompt `ask`, from a buffer
   of that workspace: once the caller's command has been handled, and
   before any fake steps, the service has been asked nothing; stepped to
   rest, it was asked to open a session in `/work/example`, and then sent
   the prompt `ask`, to that session; once the turn has ended, the orders
   it was sent are exactly that prompt; `AgentsApi.start` answered that
   it ran; and the request, which names no item, left no session that
   `AgentsApi.sessionsWithItem` finds for `contractItem`'s reference.
2. A start request for a root no workspace of the project is at, and one
   from a buffer with no workspace, are refused with `agent-start`'s words
   (`StartRefusal.noWorkspaceAt`, `StartRefusal.noWorkspace`): the service
   is asked nothing and no child starts.
3. A start request naming an agent nobody registered is refused
   (`StartRefusal.noAgent`): nothing is asked, no child starts.
4. A start request with a first prompt given and blank is refused
   (`StartRefusal.noPrompt`): nothing is asked, no child starts.
5. A start request whose agent's child cannot start, its program refused by
   the process fake, sends the service no order.
6. A start request naming an item (`contractItem`), stepped to rest,
   leaves exactly one session that `AgentsApi.sessionsWithItem` finds for
   the item's reference: `contract-agent`'s, in `/work/example`, with the
   item's label; and none for another reference. The implementation keeps
   the item in the session's record of the agent table.
7. A start request with no first prompt, stepped to rest, asks the service
   to open a session in its root, and sends it no order.
8. A start request naming the session (`contractName`), stepped to rest,
   leaves its session's record of the agent table with that name as its
   display name (`AgentRecord.name`): the implementation keeps the name as
   the record's `userName`.

What happens with no implementation registered at all, `agent-start: no
such command`, is `AgentsApi.start`'s own, not an implementation's: the
contract does not hold it, since its stage always holds the
implementation. `agents-api`'s linked test pins it on a stage of its own
(`AgentsApiTest/Linked/AgentsApi/Start.lean`).
-/

namespace AgentsApiTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi

/-- The root of the workspace every check's buffer is in. -/
def startRoot : String :=
  "/work/example"

/-- The file a check opens: a marker of the workspace. -/
def startMarker : String :=
  "/work/example/lakefile.lean"

/-- The agent the contract's requests name: a child the stage's process
fake runs. -/
def contractAgent : Agent :=
  { name := "contract-agent", program := "/bin/sh", arguments := #["-c", "exec sleep 600"] }

/-- An agent whose child the stage's process fake refuses to start: no
script runs its program. -/
def unstartableAgent : Agent :=
  { name := "contract-unstartable", program := "/nonexistent/contract-agent" }

/-- `contract-agent`'s child, as the stage's process fake runs it: a pause no
step ends, as an agent's child lives until it is ended. -/
def contractChild : Process.StreamScript :=
  { command := contractAgent.command startRoot, steps := #[.pause 1000000000] }

/-- The first prompt of the contract's request. -/
def firstPrompt : String :=
  "ask"

/-- The contract's request: a session of `contract-agent` in `startRoot`,
sent `firstPrompt`. -/
def startRequest : Start :=
  { root := startRoot, prompt := some firstPrompt, agent := contractAgent.name }

/-- The name property 8's request gives its session. -/
def contractName : String :=
  "Contract session"

/-- The name of the caller's command that says the display name of each
session of the calling buffer's project's agent table: `names: [<name>,
…]`. -/
def callerSessionNames : String :=
  "contract-session-names"

/-- The item the contract's request names in property 6. -/
def contractItem : SessionItem :=
  { reference := "rdm:task/contract", label := "Contract task" }

/-- A reference no request names. -/
def otherReference : String :=
  "rdm:task/other"

/-- The name of the caller's command that says the sessions of
`contractItem`: `sessions: [<agent> <root> <label>, …]; other: <n>`. -/
def callerItemSessions : String :=
  "contract-item-sessions"

/-- The name of the caller's command that asks for its request. -/
def callerStart : String :=
  "contract-start"

/-- The name of the caller's command that says what `AgentsApi.start`
answered, each time it was asked: `answers: [<bool>, …]`. -/
def callerAnswers : String :=
  "contract-answers"

/-- What `AgentsApi.start` answered the caller, oldest first, in the
unscoped store. -/
def answerStore : Store (Array Bool) :=
  { name := "agents-api-start-contract", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map .bool)
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .bool value => some value
          | _ => none
      | _ => none }

/-- The caller package (the module docs): the contract's agents, and
`contract-start`, which asks for `request` from its own call's target. -/
def callerPackage (request : Start) : Package :=
  { name := "agents-api-start-caller"
    setup := do
      Extension.add contractAgent
      Extension.add unstartableAgent
      commandWith callerStart fun call => do
          let answered ← AgentsApi.start call.target request
          let held := (← editorState).workspaces.getUnscoped answerStore
          Workspace.setUnscoped answerStore (held.push answered)
      commandWith callerAnswers fun _ => do
          let held := (← editorState).workspaces.getUnscoped answerStore
          message s!"answers: {held.toList}"
      commandWith callerItemSessions fun _ => do
          let found ← AgentsApi.sessionsWithItem contractItem.reference
          let other ← AgentsApi.sessionsWithItem otherReference
          let said :=
            found.toList.map fun record =>
              let root := (record.location.root?.map (·.toString)).getD "?"
              let label := (record.item.map (·.label)).getD "?"
              s!"{record.agent} {root} {label}"
          message s!"sessions: {said}; other: {other.size}"
      commandWith callerSessionNames fun call => do
          let state ← editorState
          let names :=
            match state.workspaceOf? call.target.window.buffer with
            | some (_, project) =>
              (state.workspaces.getOfProject Table.store project.identity).toList.map
                AgentRecord.name
            | none => []
          message s!"names: {names}" }

/-- The file fake's model: `/work/example` holding an empty
`lakefile.lean`. -/
def startFiles : FileModel :=
  ((({} : FileModel).withDirectory "/").withDirectory "/work").withDirectory startRoot |>.withFile
    startMarker .empty

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with no config, handed `files-api`'s fake,
the attach stand-in, `implementation` and the caller package asking for
`request`, whose service `agents` is a fake over `Fake.conversation` and
whose process fake runs `contractChild` alone. `check` is handed the
session, the fake and the stage's fakes. -/
def withStartStage (context : HostContext) (implementation : Array Package) (request : Start)
    (check : Session → Fake → Stage.Fakes → IO Bool) : IO Bool := do
  let fake ← Fake.new Fake.conversation
  let packages :=
    #[FilesApiTest.fake, attachPackage (Workspace.Found.ofMarker startRoot)] ++ implementation ++
      #[callerPackage request]
  let stage ← Stage.new context context.elaborator (memorySource []) { packages }
  let stage ←
    stage.stepped startFiles { streams := #[contractChild] } (packageFakes := #[fake.packageFake])
  let some fakes := stage.fakes | return false
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake fakes

/-- Whether `text` holds `part`. -/
def holdsText (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- The commands the stage's process fake was asked to start. -/
def childrenStarted (fakes : Stage.Fakes) : IO (Array Process.Command) := do
  return (← fakes.services.processes.started).filterMap fun (_, request) =>
      match request with
      | .start command _ => some command
      | _ => none

/-- The requests the service's fake was handed, oldest first. -/
def requestsOf (fake : Fake) : IO (Array Request) := do
  return (← fake.log).map (·.1)

/-- The orders the service's fake was sent, oldest first. -/
def ordersSent (fake : Fake) : IO (Array Order) := do
  return (← requestsOf fake).filterMap fun request =>
      match request with
      | .send _ order => some order
      | _ => none

/-- Opens the workspace's marker, so the focused buffer is in the
workspace at `startRoot`, and steps to rest. -/
def inWorkspace (session : Session) : IO Unit := do
  session.ask [.reload]
  session.ask [.open startMarker]
  session.step

/-- Runs the caller's command, steps to rest, and returns what the echo area
then says. -/
def askedStart (session : Session) : IO String := do
  session.ask [.run callerStart]
  session.step
  session.echo

/-- The sessions of `contractItem`, as `contract-item-sessions` says them. -/
def itemSessionsOf (session : Session) : IO String := do
  session.ask [.run callerItemSessions]
  session.echo

/-- The display names of the agent table's sessions, as
`contract-session-names` says them. -/
def sessionNamesOf (session : Session) : IO String := do
  session.ask [.run callerSessionNames]
  session.echo

/-- What the caller's command was answered, as `contract-answers` says it. -/
def answersOf (session : Session) : IO String := do
  session.ask [.run callerAnswers]
  session.echo

/-- A check that `request`, asked from a buffer of the workspace (or from the
first buffer, with `inside` false), is refused with `refusal`'s words, and
that nothing is asked of the service and no child starts. -/
def refusedCheck (context : HostContext) (implementation : Array Package) (name : String)
    (request : Start) (refusal : StartRefusal) (inside : Bool := true) : Check :=
  { name
    run :=
      withStartStage context implementation request fun session fake fakes => do
        if inside then
          inWorkspace session
        else
          session.ask [.reload]
        let said ← askedStart session
        let requests ← requestsOf fake
        let children ← childrenStarted fakes
        saw (holdsText said refusal.describe && requests.isEmpty && children.isEmpty)
            s!"said {said}; requests {repr requests}; children {repr children}" }

/-- The start contract's checks (the module docs) of `implementation`, the
packages that register `agent-start` and what it needs. -/
def startContractChecks (context : HostContext) (implementation : Array Package) : List Check :=
  [{  name :=
        "start contract 1: a start request opens a session in its root and sends its first prompt after the open, never before, exactly once"
      run :=
        withStartStage context implementation startRequest fun session fake fakes => do
          inWorkspace session
          session.send (.run callerStart)
          unless ← session.handled do
            return false
          -- The caller's command has run, and no fake has stepped: the
          -- service has been asked nothing.
          let early ← requestsOf fake
          session.step
          let requests ← requestsOf fake
          let openedAt :=
            requests.findIdx? fun request =>
              match request with
              | .open _ cwd _ => cwd == startRoot
              | _ => false
          let promptedAt :=
            requests.findIdx? fun request => request == .send 1 (.prompt firstPrompt)
          let after :=
            match openedAt, promptedAt with
            | some opened, some prompted => opened < prompted
            | _, _ => false
          let opened ← fake.session?
          let ended := opened.any fun held => held.protocol.outstanding.isEmpty
          let orders ← ordersSent fake
          let children ← childrenStarted fakes
          let answers ← answersOf session
          let sessions ← itemSessionsOf session
          saw
              (early.isEmpty && after && ended && orders == #[.prompt firstPrompt] &&
                children == #[contractAgent.command startRoot] &&
                holdsText answers "answers: [true]" &&
                holdsText sessions "sessions: []; other: 0")
              s!"early {repr early}; requests {repr requests}; orders {repr orders}; children {repr children}; answers {answers}; sessions {sessions}" },
    refusedCheck context implementation
      "start contract 2: a start request for a root no workspace of the project is at is refused with agent-start's words, and nothing starts"
      { startRequest with root := "/work/nowhere" }
      (.noWorkspaceAt (Workspace.Found.ofMarker startRoot).project.name "/work/nowhere"),
    refusedCheck context implementation
      "start contract 2: a start request from a buffer with no workspace is refused with agent-start's words, and nothing starts"
      startRequest (.noWorkspace EditorState.scratchName) (inside := false),
    refusedCheck context implementation
      "start contract 3: a start request naming an agent nobody registered is refused with agent-start's words, and nothing starts"
      { startRequest with agent := "nobody" } (.noAgent "nobody"),
    refusedCheck context implementation
      "start contract 4: a start request with a blank prompt is refused, and nothing starts"
      { startRequest with prompt := some "  " } .noPrompt,
    { name :=
        "start contract 5: a session whose agent's child cannot start is never sent its first prompt"
      run :=
        withStartStage context implementation { startRequest with agent := unstartableAgent.name }
          fun session fake _ => do
          inWorkspace session
          discard <| askedStart session
          let orders ← ordersSent fake
          saw orders.isEmpty s!"orders {repr orders}" },
    { name :=
        "start contract 6: a start request naming an item leaves one session found by the item's reference, with its agent, root and label, and none for another reference"
      run :=
        withStartStage context implementation { startRequest with item := some contractItem }
          fun session _ _ => do
          inWorkspace session
          discard <| askedStart session
          let sessions ← itemSessionsOf session
          saw
              (holdsText sessions
                "sessions: [contract-agent /work/example Contract task]; other: 0")
              s!"sessions {sessions}" },
    { name :=
        "start contract 7: a start request with no first prompt opens a session in its root and sends it no order"
      run :=
        withStartStage context implementation { startRequest with prompt := none }
          fun session fake fakes => do
          inWorkspace session
          discard <| askedStart session
          let requests ← requestsOf fake
          let opened :=
            requests.any fun request =>
              match request with
              | .open _ cwd _ => cwd == startRoot
              | _ => false
          let orders ← ordersSent fake
          let children ← childrenStarted fakes
          saw (opened && orders.isEmpty && children == #[contractAgent.command startRoot])
              s!"requests {repr requests}; orders {repr orders}; children {repr children}" },
    { name :=
        "start contract 8: a start request naming the session leaves its record of the agent table with that name"
      run :=
        withStartStage context implementation { startRequest with name := some contractName }
          fun session _ _ => do
          inWorkspace session
          discard <| askedStart session
          let names ← sessionNamesOf session
          saw (holdsText names s!"names: [{contractName}]") s!"names {names}" }]

end AgentsApiTest.Linked
