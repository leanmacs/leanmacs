import Acp.Chat
import Acp.ClaudeCode
import Acp.Conversation.References
import Acp.Conversation.View
import Acp.Permissions
import Acp.Repl.Keys
import Acp.Repl.Render
import Acp.Repl.Service
import AgentsApi.Job
import Editor.Api
import Editor.Command.Call
import ReplApi.Backend

/-!
# acp as a REPL backend

A REPL backend (`ReplApi.Backend`) for each agent acp registers, so a REPL
buffer runs an agent's session (docs/design/agent-hosting.md, "acp as a
REPL backend, as built"). Every decision is pure (`Acp/Repl/State.lean`,
`Acp/Repl/Map.lean`, `Acp/Repl/Render.lean`); this module is the wiring:

- **The backend** (`backend`): named after its agent, its input Markdown,
  its sessions started in a workspace, its minor mode `agent-chat`
  (`Acp/Repl/Keys.lean`), its URLs run by `agent-open-url`, which asks
  before one is opened, and no completion triggers. It carries only the
  agent's name, resolved at each open, so config's agent of that name is
  the one run; a start tagged by `agent-start` (`Acp.Repl.Tag`) runs the
  tag's agent instead. `start` mints a session at the service `acp-repl`
  (`Acp/Repl/Service.lean`), posts `acp-repl-open` with the start's tag and
  buffer, and waits until the pump reports it open or refused;
  `next` is the service's long poll; an input is recorded at the service
  and sent to the agents session, its reply told back; an interrupt sends
  the agent's cancel only with a turn in flight; a stop is told to the
  service, which queues the end and wakes a parked `next`, then posts
  `acp-repl-stop`; a query completes nothing.
- **The pump** (`acp-repl-session`, keyed `acp-repl-session <n>`,
  registered over `AgentsApi.ConversationView`): opens the agent's session,
  or loads it on a resume, through `AgentsApi.Job`, owns the agent's
  child, tells the service it is open or refused, then applies each batch
  of the agents session at the service and hands back the renders it owes,
  drawn by the chosen view. It posts the open (`acp-repl-opened`) and every
  batch, with its permit when the policy or the audit log reads it
  (`acp-repl-events`), and its end or loss (`acp-repl-ended`), so the
  session's mirror conversation follows it (`Acp/Chat.lean`). A
  session whose start was cancelled before it opened (repl's close of a
  buffer whose session is starting) is abandoned at the service, which
  refuses the pump's report that it opened, or its next batch: the pump
  then ends, and its child with it, and a refused report ends the
  session's mirror, if one is live. A lost agents session ends the session
  `failed`, and the pump finishes by auditing `closed` the tickets that
  end closed.
- **`acp-repl-open <n> <agent> <root> [resume] [tag] [buffer]`** links the
  session to its mirror (`Acp.Repl.link`), resolves the agent by name
  (`AgentsApi.Agent.named`) and starts the pump with its data, or with
  none, which the pump reports as a refused open, `no such agent`, ending
  the mirror it linked with those words, as a refused open does; when its
  buffer has closed, or its mirror was stopped before the link, it starts
  `acp-repl-halt` instead, so the session is stopped and never run; **`acp-repl-stop <n>
  [ticket…]`** cancels the pump, which ends the child as `agent-stop`
  does, audits `closed` the tickets the stop closed, and ends the mirror.
- **`acp-repl-halt <n>`**, the job `agent-stop` starts in a REPL buffer,
  runs the backend's own stop of session `n`, so the REPL shows the
  session's end and the buffer stays; **`acp-repl-show-output <n> <id>`**,
  the job the show-output span starts, asks the service to show the call
  `id` whole (`Request.showWhole`) and hands back the redrawn call, a
  replace the REPL writes.
- **The policy and the audit log** are the chat's (`Acp/Permissions.lean`):
  **`acp-repl-events <n> <time> <batch> [permit]`** applies the batch to the
  session's mirror (`Acp.Repl.onEvents`) and hands its permit
  (`Acp/Repl/Permit.lean`) to `Acp.Permissions.settle`, the one path of
  the chat's `agent-events` too, which has the chosen policy decide each
  request the batch leaves pending and audits the batch's records, its
  requests named `repl=<n>`; each answer the policy chose is sent by
  `acp-repl-answer` with the origin `policy`.
- **The answer** (`answer`, `acp-repl-answer`): `agent-answer <ticket>
  <option-id> <n>`, which a REPL item's option span runs, answers the
  request of REPL session `n`: checked at the service, sent to the agents
  session, its reply audited `answered` or `refused` by its origin, the
  user's or the policy's, then the answered request drawn and handed back;
  a refusal is said under `agent-answer`. The reply is audited as soon as
  it comes, by **`acp-repl-sent <n> <ticket> <option-id> <origin>
  [refusal]`**, posted before the job asks anything more, so two answers of
  one request are audited in the order the agent took them, as the chat's
  are: the one taken `answered`, then the other `refused`.

Pinned by `AcpTest.claudeCodeChecks` (the registration and the agent's
codec), `AcpTest.Linked.replChecks` (repl-api's contract, the orders, the
policy and the audit log, on a stepped stage) and the fixtures `repl-*` of
`packages/acp/tests/headless`.
-/

namespace Acp.Repl

open Editor
open AgentsApi (Agent ConversationView McpServer)

/-- The name of the command that starts a session's pump. -/
def openName : String :=
  "acp-repl-open"

/-- The name of the command that stops a session's pump. -/
def stopName : String :=
  "acp-repl-stop"

/-- The name of the command that hands a batch's permit to the policy and
the audit log. -/
def eventsName : String :=
  "acp-repl-events"

/-- The name of the pump job. -/
def pumpJob : String :=
  "acp-repl-session"

/-- The name of the job that runs the backend's stop of a session. -/
def haltJob : String :=
  "acp-repl-halt"

/-- The name of the job that shows a tool call whole. -/
def showOutputJob : String :=
  "acp-repl-show-output"

/-- The name of the command that audits the reply to an answer. -/
def sentName : String :=
  "acp-repl-sent"

/-- The name of the job that answers a REPL session's permission request. -/
def answerJob : String :=
  "acp-repl-answer"

/-- The key of session `session`'s pump. -/
def pumpKey (session : Nat) : String :=
  s!"{pumpJob} {session}"

/-! ## The agent as arguments

What the pump is handed of the agent, acp's own: its name, program,
arguments, environment and MCP servers. -/

/-- `items` as their count, then each written by `write`. -/
def arrayArguments {α : Type} (write : α → List Argument) (items : Array α) : List Argument :=
  .nat items.size :: items.toList.flatMap write

/-- `count` items off the front of `arguments`, each read by `item?`. -/
def arrayTake? {α : Type} (item? : List Argument → Option (α × List Argument)) :
    Nat → List Argument → Option (Array α × List Argument)
  | 0, rest => some (#[], rest)
  | count + 1, arguments => do
    let (item, rest) ← item? arguments
    let (items, rest) ← arrayTake? item? count rest
    return (#[item] ++ items, rest)

/-- An array written by `arrayArguments`, off the front of `arguments`. -/
def array? {α : Type} (item? : List Argument → Option (α × List Argument)) :
    List Argument → Option (Array α × List Argument)
  | .nat count :: rest => arrayTake? item? count rest
  | _ => none

/-- A string off the front. -/
def string? : List Argument → Option (String × List Argument)
  | .str text :: rest => some (text, rest)
  | _ => none

/-- A pair of strings off the front. -/
def pair? : List Argument → Option ((String × String) × List Argument)
  | .str name :: .str value :: rest => some ((name, value), rest)
  | _ => none

/-- `agent` as arguments. -/
def agentArguments (agent : Agent) : List Argument :=
  [.str agent.name, .str agent.program] ++
    arrayArguments (fun text => [.str text]) agent.arguments ++
    [.bool agent.environment.clear] ++
    arrayArguments (fun (name, value) => [.str name, .str value]) agent.environment.set ++
    arrayArguments (fun text => [.str text]) agent.environment.unset ++
    arrayArguments
      (fun (server : McpServer) =>
        [.str server.name, .str server.command] ++
          arrayArguments (fun text => [.str text]) server.arguments ++
          arrayArguments (fun (name, value) => [.str name, .str value]) server.environment)
      agent.mcpServers

/-- An MCP server off the front. -/
def server? : List Argument → Option (McpServer × List Argument)
  | .str name :: .str command :: rest => do
    let (arguments, rest) ← array? string? rest
    let (environment, rest) ← array? pair? rest
    return ({ name, command, arguments, environment }, rest)
  | _ => none

/-- The agent `agentArguments` wrote, off the front of `arguments`. -/
def agent? : List Argument → Option (Agent × List Argument)
  | .str name :: .str program :: rest => do
    let (arguments, rest) ← array? string? rest
    let .bool clear :: rest := rest | none
    let (set, rest) ← array? pair? rest
    let (unset, rest) ← array? string? rest
    let (mcpServers, rest) ← array? server? rest
    return ({ name, program, arguments, environment := { clear, set, unset }, mcpServers }, rest)
  | _ => none

/-- The pump's arguments: the session, the root, the session id to resume,
if any, and the agent, if one is named so. -/
def pumpArguments (session : Nat) (root : String) (resume : Option String) (agent : Option Agent) :
    List Argument :=
  [.nat session, .str root] ++ AgentsApi.Arguments.optionalString resume ++
    match agent with
    | some agent => .bool true :: agentArguments agent
    | none => [.bool false]

/-- The pump's arguments read back (`pumpArguments`). -/
def pumpArguments? : List Argument → Option (Nat × String × Option String × Option Agent)
  | .nat session :: .str root :: rest => do
    let (resume, rest) ← AgentsApi.Arguments.optionalString? rest
    match rest with
    | [.bool false] =>
      some (session, root, resume, none)
    | .bool true :: rest =>
      let (agent, rest) ← agent? rest
      if rest.isEmpty then
        some (session, root, resume, some agent)
      else
        none
    | _ =>
      none
  | _ => none

/-! ## The jobs -/

/-- The view `views` choose, or acp's default. -/
def chosen (views : Array ConversationView) : ConversationView :=
  (ConversationView.choose views).getD Acp.Conversation.defaultView

/-- Each render of `owed` drawn by `view` for session `session`, whose root
is `root`. -/
def renders (view : ConversationView) (session : Nat) (root : Option System.FilePath)
    (owed : Array Owed) : Array (Nat × RichText) :=
  owed.map fun owed => (owed.key, draw view session root owed.drawn)

/-- Hands the service the renders of `owed`, if any. -/
def handBack (view : ConversationView) (session : Nat) (root : Option System.FilePath)
    (owed : Array Owed) : JobM Unit := do
  unless owed.isEmpty do
    discard <| Job.done (.rendered session (renders view session root owed))

/-- The most batches a pump takes: more than any session lives for, as the
chat's session job. -/
def takeLimit : Nat :=
  1000000000

/-- Tells the service the pump lost session `session`'s agents session, for
`words`: what the pump's job finishes with, the tickets the end closes
audited `closed` and the mirror ended. -/
def lost (session : Nat) (words : String) : JobM (EditorM Unit) := do
  match ← Job.closed (.lost session words) with
  | .ok tickets =>
    return do
      Acp.Permissions.audit
          (Acp.Permissions.closedOf session tickets (Acp.Permissions.endedReason words)) .repl
      stepMirror session (onEnded · session words)
  | .error _ =>
    return pure ()

/-- The arguments of `acp-repl-events`: the session, the time the batch was
taken at, the batch, and its permit, if any (the module docs). -/
def eventsArguments (session time : Nat) (batch : AgentsApi.Batch) (permit : Option Permit) :
    List Argument :=
  [.nat session, .nat time] ++ batch.toArguments ++ ((permit.map (·.toArguments)).getD [])

/-- `acp-repl-events`' arguments read back (`eventsArguments`). -/
def eventsArguments? : List Argument → Option (Nat × Nat × AgentsApi.Batch × Option Permit)
  | .nat session :: .nat time :: rest => do
    let (batch, rest) ← AgentsApi.Batch.take? rest
    match rest with
    | [] =>
      some (session, time, batch, none)
    | rest =>
      do
        let permit ← Permit.ofArguments? rest
        some (session, time, batch, some permit)
  | _ => none

/-- The pump (the module docs). -/
def pumpWork (views : Array ConversationView) (arguments : List Argument) : Work := fun _ => do
  let some (session, root, resume, agent?) := pumpArguments? arguments
    | throw s!"{pumpJob}: its arguments are not a session, a root, maybe a session id and maybe an agent"
  let view := chosen views
  let some agent := agent?
    |
    do
      let words := "no such agent"
      discard <| Job.done (.refused session words)
      -- The mirror `acp-repl-open` linked ends with the refusal, as an open
      -- the agent refused ends it.
      return stepMirror session (onEnded · session words)
  let reply ←
    match resume with
    | none =>
      AgentsApi.Job.open agent root
    | some id =>
      AgentsApi.Job.load agent root id
  match reply with
  | .error refusal =>
    discard <| Job.done (.refused session refusal.describe)
    -- The chat's mirror records the refusal as its session's end, as the
    -- old buffer's session job did.
    let failed := if resume.isSome then "the session did not resume" else "the session did not open"
    return stepMirror session (onEnded · session s!"{failed}: {refusal.describe}")
  | .ok opened =>
    -- A session nobody holds, its start cancelled, refuses the report:
    -- the pump ends, and its child with it, and a live mirror ends.
    match ← Job.done (.opened session opened resume.isSome) with
    | .error _ =>
      return stepMirror session (onEnded · session Acp.Permissions.stoppedReason)
    | .ok () =>
      pure ()
    post {
          command := openedName
          arguments := .nat session :: .bool resume.isSome :: opened.toArguments }
    for _ in [0:takeLimit] do
      match ← AgentsApi.Job.next opened.session with
      | .error refusal =>
        return ← lost session refusal.describe
      | .ok batch =>
        match ← Job.applied session batch.events with
        | .error _ =>
          return pure ()
        | .ok (owed, permit) =>
          handBack view session (some root) owed
          post { command := eventsName, arguments := eventsArguments session (← now) batch permit }
          if
              batch.events.any fun event =>
                match event with
                | .ended _ => true
                | _ => false then
            return pure ()
    lost session s!"no end after {takeLimit} batches"

/-- The words of a refusal said under `agent-answer`. -/
def refusalWords : ReplApi.Refusal → String
  | .refused words => words
  | refusal => refusal.describe

/-- The arguments of `acp-repl-sent` for the reply `reply` to the answer
`option` of the request `ticket` of REPL session `session`, given by
`origin`: the refusal's words last when the agents session refused it. -/
def sentArguments (session ticket : Nat) (option : String) (origin : Acp.Permissions.Origin)
    (reply : Except AgentsApi.Refusal AgentsApi.Sent) : List Argument :=
  [.nat session, .nat ticket, .str option, .str origin.word] ++
    match reply with
    | .ok _ => []
    | .error refusal => [.str refusal.describe]

/-- The records `acp-repl-sent` audits for `arguments` (`sentArguments`):
`answered`, or `refused` with the refusal's words; none for arguments it
did not write. -/
def sentRecords? (arguments : List Argument) : Option (Array Acp.Permissions.Record) := do
  let .nat session :: .nat ticket :: .str option :: .str word :: rest := arguments | none
  let origin ← Acp.Permissions.Origin.ofWord? word
  match rest with
  | [] =>
    some #[.answered session ticket option origin]
  | [.str words] =>
    some #[.refused session ticket option origin words]
  | _ =>
    none

/-- `acp-repl-sent <n> <ticket> <option-id> <origin> [refusal]`: audits the
reply to an answer of REPL session `n` (`sentRecords?`), and marks the
mirror's request answered when the agent took it (`onAnswered`). -/
def sentCommand (call : Call) : EditorM Unit := do
  let some records := sentRecords? call.arguments | return
  Acp.Permissions.audit records .repl
  for record in records do
    if let .answered session ticket option _ := record then
      stepMirror session (onAnswered · session ticket option)

/-- `acp-repl-answer`: answers the request `ticket` of REPL session `session`
with `option` (the module docs). -/
def answerWork (views : Array ConversationView) (arguments : List Argument) : Work := fun _ => do
  let [.nat session, .nat ticket, .str option, .str word] := arguments
    | throw s!"{answerJob}: its arguments are not a session, a ticket, an option and an origin"
  let some origin :=
    Acp.Permissions.Origin.ofWord? word | throw s!"{answerJob}: {word} is no origin"
  let said (words : String) : EditorM Unit := message s!"{Acp.Conversation.answerName}: {words}"
  match ← Job.agents (.answer session ticket option) with
  | .error refusal =>
    return said (refusalWords refusal)
  | .ok agents =>
    let reply ← AgentsApi.Job.send agents (.answer ticket option)
    post { command := sentName, arguments := sentArguments session ticket option origin reply }
    match reply with
    | .error refusal =>
      return said refusal.describe
    | .ok _ =>
      match ← Job.owed (.answered session ticket option) with
      | .error refusal =>
        return said (refusalWords refusal)
      | .ok owed =>
        handBack (chosen views) session none owed
        return pure ()

/-- Starts `acp-repl-answer` for the request `ticket` of REPL session
`session`, answered `option` by `origin`: `agent-answer`'s form with a
session, the user's, or the policy's answer (`eventsCommand`). -/
def answer (session ticket : Nat) (option : String) (origin : Acp.Permissions.Origin := .user) :
    EditorM Unit := do
  match ← startJob answerJob [.nat session, .nat ticket, .str option, .str origin.word] with
  | .error refusal =>
    message s!"{Acp.Conversation.answerName}: {refusal.describe}"
  | .ok () =>
    pure ()

/-! ## The commands -/

/-- The arguments of `acp-repl-open`: the session, the agent's name, the
root, the session to resume, if any, the opener's tag, if any, and the
REPL's buffer, if the start named one. -/
def openArguments (session : Nat) (agent root : String) (start : ReplApi.Start) : List Argument :=
  [.nat session, .str agent, .str root] ++ AgentsApi.Arguments.optionalString start.resume ++
    AgentsApi.Arguments.optionalString start.tag ++
    match start.buffer with
    | some buffer => [.nat buffer]
    | none => []

/-- `acp-repl-open`'s arguments read back (`openArguments`). -/
def openArguments? :
    List Argument → Option (Nat × String × String × Option String × Option String × Option Nat)
  | .nat session :: .str name :: .str root :: rest => do
    let (resume, rest) ← AgentsApi.Arguments.optionalString? rest
    let (tag, rest) ← AgentsApi.Arguments.optionalString? rest
    match rest with
    | [] =>
      some (session, name, root, resume, tag, none)
    | [.nat buffer] =>
      some (session, name, root, resume, tag, some buffer)
    | _ =>
      none
  | _ => none

/-- `acp-repl-open <n> <agent> <root> [resume] [tag] [buffer]` (the module
docs). -/
def openCommand (call : Call) : EditorM Unit := do
  let some (session, name, root, resume, tag, buffer) := openArguments? call.arguments
    | message s!"{openName}: give a session, an agent and a root"
  unless ← link session name root tag buffer do
    -- Its buffer closed, or its mirror stopped, before the open was
    -- posted: the session is stopped, never run.
    match ← startJob haltJob [.nat session] with
    | .error refusal =>
      message s!"{openName}: {refusal.describe}"
    | .ok () =>
      pure ()
    return
  let agent ← Agent.named name
  match
    ←
      startJob pumpJob (pumpArguments session root resume agent) (key :=
          some (pumpKey session)) with
  | .error refusal =>
    message s!"{openName}: {refusal.describe}"
  | .ok () =>
    pure ()

/-- `acp-repl-stop <n> [ticket…]`: cancels the pump of session `n`, and
audits closed the tickets its stop closed. -/
def stopCommand (call : Call) : EditorM Unit := do
  let .nat session :: rest := call.arguments | message s!"{stopName}: give a session"
  let some tickets :=
    rest.mapM fun argument =>
      match argument with
      | .nat ticket => some ticket
      | _ => none
    | message s!"{stopName}: give a session and the tickets it closed"
  cancelJob (pumpKey session)
  Acp.Permissions.audit
      (Acp.Permissions.closedOf session tickets.toArray Acp.Permissions.stoppedReason) .repl
  stepMirror session (onEnded · session Acp.Permissions.stoppedReason)

/-- `acp-repl-events <n> <time> <batch> [permit]`: the batch of REPL session
`n`, taken at `time`, applied to its mirror (`onEvents`), and its permit,
if any, handed to the policy and the audit log, as the chat's
`agent-events` hands its batch (`Acp.Permissions.settle`), and each answer
the policy chose sent by `acp-repl-answer` with the origin `policy`. -/
def eventsCommand (call : Call) : EditorM Unit := do
  let some (session, time, batch, permit?) := eventsArguments? call.arguments | return
  stepMirror session (onEvents · session time batch)
  let some permit := permit? | return
  for (request, option) in ← Acp.Permissions.settle permit.conversation permit.batch .repl do
    answer session request.ticket option.id .policy

/-- `acp-repl-halt <n>`: the backend's own stop of session `n`, as the
REPL's close orders it (the module docs); a refusal is said under
`agent-stop`. -/
def haltWork (arguments : List Argument) : Work := fun _ => do
  let [.nat session] := arguments | throw s!"{haltJob}: its arguments are not a session"
  match ← Job.closed (.stop session) with
  | .error refusal =>
    return message s!"{haltJob}: {refusalWords refusal}"
  | .ok tickets =>
    post { command := stopName, arguments := .nat session :: tickets.toList.map .nat }
    return pure ()

/-- `acp-repl-show-output <n> <id>`: shows the tool call `id` of REPL session
`n` whole, its redrawn call handed back (the module docs); a refusal is
said under `agent-show-output`. -/
def showOutputWork (views : Array ConversationView) (arguments : List Argument) : Work := fun _ =>
  do
  let [.nat session, .str id] := arguments
    | throw s!"{showOutputJob}: its arguments are not a session and a call's id"
  match ← Job.owed (.showWhole session id) with
  | .error refusal =>
    return message s!"{Acp.Conversation.showOutputName}: {refusalWords refusal}"
  | .ok owed =>
    handBack (chosen views) session none owed
    return pure ()

/-! ## The backend -/

/-- The root a session starts in, or why it cannot start there. -/
def rootOf : ReplApi.Context → Except ReplApi.Refusal String
  | .workspace root => .ok root
  | .directory path => .ok path
  | .editor => .error (.refused "acp's sessions start in a workspace")

/-- Hands session `session` the order `order` (the module docs). -/
def order (session : Nat) : ReplApi.Order → JobM (Except ReplApi.Refusal Unit)
  | .input text => do
    match ← Job.agents (.prompted session text) with
    | .error refusal =>
      return .error refusal
    | .ok agents =>
      match ← AgentsApi.Job.send agents (.prompt text) with
      | .ok sent =>
        discard <| Job.done (.sent session sent.turn)
        post
            { command := promptedName, arguments := promptedArguments session text (.ok sent.turn) }
        return .ok ()
      | .error refusal =>
        discard <| Job.done (.promptRefused session refusal.describe)
        post {
              command := promptedName
              arguments := promptedArguments session text (.error refusal.describe) }
        return .error (.refused refusal.describe)
  | .interrupt => do
    match ← Job.interrupt session with
    | .error refusal =>
      return .error refusal
    | .ok none =>
      return .ok ()
    | .ok (some agents) =>
      discard <| AgentsApi.Job.send agents .cancel
      return .ok ()
  | .stop => do
    match ← Job.closed (.stop session) with
    | .error refusal =>
      return .error refusal
    | .ok tickets =>
      post { command := stopName, arguments := .nat session :: tickets.toList.map .nat }
      return .ok ()

/-- The agent a start of the backend of `agent` runs: its tag's, when an
opener tagged it, else `agent` (the module docs). -/
def startedAgent (agent : String) (start : ReplApi.Start) : String :=
  ((start.tag.bind Tag.decode?).map (·.agent)).getD agent

/-- acp's REPL backend for the agent named `agent` (the module docs). -/
def backend (agent : String) : ReplApi.Backend where
  name := agent
  language := "markdown"
  startsIn := .workspace
  minorMode := some chatModeName
  urlCommand := some Acp.Conversation.References.openUrlName
  start start := do
    match rootOf start.context with
    | .error refusal =>
      return .error refusal
    | .ok root =>
      let agent := startedAgent agent start
      match ← Job.create agent root start.resume with
      | .error refusal =>
        return .error refusal
      | .ok session =>
        post { command := openName, arguments := openArguments session agent root start }
        Job.awaitOpened session
  next session := Job.next session
  order := order
  ask _ query :=
    match query with
    | .complete .. => pure (.ok none)

/-- What acp registers for its REPL backend: a backend for Claude Code, the
commands, the mirror's posts among them, and the jobs. -/
def register : SetupM Unit := do
  Extension.add (backend Acp.claudeCode.name)
  commandWith openName openCommand
  commandWith stopName stopCommand
  commandWith eventsName eventsCommand
  commandWith sentName sentCommand
  commandWith openedName openedCommand
  commandWith promptedName promptedCommand
  commandWith endedName endedCommand
  Extension.workJob ConversationView pumpJob pumpWork
  Extension.workJob ConversationView answerJob answerWork
  Extension.workJob ConversationView showOutputJob showOutputWork
  workJob haltJob haltWork

end Acp.Repl
