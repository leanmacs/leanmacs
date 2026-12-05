import AgentsApi.Arguments
import AgentsApi.Table
import Editor.Api
import Editor.Command.Call

/-!
# The start request

How a package, or the launcher `agent-new`, asks for a session in a given
root (`docs/design/agent-hosting.md`, "Starting a session from a package,
as built"): a start request (`Start`), its workspace root, the name of the
agent, `claude-code` unless it names another, the first prompt, if it
gives one, the item the session works on, if it names one
(`SessionItem`, opaque: the implementation stores it in the session's
record of the agent table and shows its label, never parses its
reference), the user's name for the session, if it gives one (kept as the
record's `AgentRecord.userName`, which a title never overwrites), and
whether the conversation is shown (`visit`, by default: where the display
rules say for `agent-start`, its cursor at the start of the input region;
otherwise its buffer is made and nothing shown, the focused view and its
cursor left where they were); and
`start`, which runs the implementation's `agent-start` by name
(`startName`) with the request as its arguments, so a request is
`agent-start` given structured arguments and refused as `agent-start` is.

The implementation registers `agent-start`; it reads a request back with
`Start.ofArguments?`, and anything else as its typed form. It resolves the
workspace with `startingWorkspace`, which is this package's so that the
implementation and the start fake (`AgentsApiTest/StartFake.lean`) share
it, and says each refusal with `StartRefusal.describe`, so the words are
one function's. It opens the session in the workspace's root and sends the
first prompt, if there is one, once the session has opened, never before
and once; with none it sends nothing: the start contract
(`AgentsApiTest/Linked/StartContract.lean`) holds the implementation and
the start fake to that.

A request's arguments are its kind's word, `start`, then its fields, as
`AgentsApi/Arguments.lean` lays out a value: its root, its agent, its
prompt as an optional (`Arguments.optionalString`), its item as an
optional (`false`, or `true`, its reference and its label), its name as an
optional, and `visit` last. They are read wholly, so the shape before the
name and `visit` were added is no request. They are never persisted:
`start` writes them and `agent-start` reads them within one command.
-/

namespace AgentsApi

open Editor

/-- The name of the command a start request runs, which the implementation
registers. -/
def startName : String :=
  "agent-start"

/-- The name of the agent a start request names when it names none. -/
def defaultAgent : String :=
  "claude-code"

/-- A request for a session: in the workspace whose root is `root`, with
the agent named `agent`, sent `prompt`, if it gives one, once it has
opened, working on `item` if it names one, named `name` if it gives one,
and shown unless `visit` is false. -/
structure Start where
  /-- The root of the workspace the session runs in, one of the calling
  buffer's project's workspaces. -/
  root : String
  /-- The first prompt, sent once the session has opened; none sends
  nothing. -/
  prompt : Option String := none
  /-- The name of the agent, as registered at `AgentsApi.Agent`. -/
  agent : String := defaultAgent
  /-- What the session works on, kept in its record of the agent table
  (`AgentRecord.item`). -/
  item : Option SessionItem := none
  /-- The user's name for the session, kept in its record of the agent
  table (`AgentRecord.userName`); none derives it from the title. -/
  name : Option String := none
  /-- Whether the conversation is shown, its cursor at the start of the
  input region; with false its buffer is made and the focused view and its
  cursor are left where they were. -/
  visit : Bool := true
  deriving DecidableEq, Repr

/-- An optional session's item as arguments: `false`, or `true`, its
reference and its label. -/
def SessionItem.toArguments : Option SessionItem → List Argument
  | none => [.bool false]
  | some item => [.bool true, .str item.reference, .str item.label]

/-- An optional session's item read wholly from `arguments`
(`SessionItem.toArguments`). -/
def SessionItem.ofArguments? : List Argument → Option (Option SessionItem)
  | [.bool false] => some none
  | [.bool true, .str reference, .str label] => some (some { reference, label })
  | _ => none

/-- An optional session's item off the front of `arguments`
(`SessionItem.toArguments`), and the rest. -/
def SessionItem.take? : List Argument → Option (Option SessionItem × List Argument)
  | .bool false :: rest => some (none, rest)
  | .bool true :: .str reference :: .str label :: rest => some (some { reference, label }, rest)
  | _ => none

/-- A start request as command arguments: its kind's word, `start`, then
its root, its agent, its prompt, its item, its name and `visit`. -/
def Start.toArguments (request : Start) : List Argument :=
  [.str "start", .str request.root, .str request.agent] ++
    Arguments.optionalString request.prompt ++
    SessionItem.toArguments request.item ++
    Arguments.optionalString request.name ++
    [.bool request.visit]

/-- The start request `arguments` are, wholly (`Start.toArguments`): none
for any other list, a typed `agent-start`'s among them. -/
def Start.ofArguments? : List Argument → Option Start
  | .str "start" :: .str root :: .str agent :: rest => do
    let (prompt, rest) ← Arguments.optionalString? rest
    let (item, rest) ← SessionItem.take? rest
    let (name, rest) ← Arguments.optionalString? rest
    let [.bool visit] := rest | none
    some { root, prompt, agent, item, name, visit }
  | _ => none

/-- Why `agent-start` starts no session, typed or asked by a request. -/
inductive StartRefusal where
  /-- The calling buffer, named `buffer`, has no workspace. -/
  | noWorkspace (buffer : String)
  /-- No workspace of the project named `project` is at `root`. -/
  | noWorkspaceAt (project root : String)
  /-- The workspace labelled `label` is at `place`, where commands cannot
  run. -/
  | cannotRun (label place : String)
  /-- No agent is registered under `name`. -/
  | noAgent (name : String)
  /-- The request's first prompt is given and blank. -/
  | noPrompt
  deriving DecidableEq, Repr

/-- What `agent-start` says for `refusal`, under its name. -/
def StartRefusal.describe : StartRefusal → String
  | .noWorkspace buffer => s!"{startName}: {buffer} has no workspace"
  | .noWorkspaceAt project root => s!"{startName}: no workspace of {project} is at {root}"
  | .cannotRun label place => s!"{startName}: {label} is {place}, where commands cannot run"
  | .noAgent name => s!"{startName}: no agent named {name}"
  | .noPrompt => s!"{startName}: no prompt"

/-- The workspaces of `workspaces` a session of the project `project` may
start in: the project's own, at a root, where commands can run, each root
once, the first workspace at it, in the order of `workspaces`. It is the
one rule `startingWorkspace` accepts a root by and the launcher offers its
roots by, so the two cannot disagree. -/
def startableWorkspaces (project : Project.Identity) (workspaces : Array Workspace) :
    Array Workspace :=
  workspaces.foldl
    (fun (held : Array Workspace) (workspace : Workspace) =>
      match workspace.location.root? with
      | some root =>
        if
            workspace.project.identity == project && workspace.location.can.runCommands &&
              !held.any (·.location.root? == some root) then
          held.push workspace
        else held
      | none => held)
    #[]

/-- The workspace a session asked from `target` starts in: with `root?`, the
workspace at that root of the target buffer's project's startable ones
(`startableWorkspaces`); with none, the target buffer's own. Refused when
the buffer has no workspace, when no workspace of its project is at the
root, and when the workspace's location cannot run commands. -/
def startingWorkspace (target : Target) (root? : Option String) :
    EditorM (Except StartRefusal Workspace) := do
  let state ← editorState
  let some (own, project) := state.workspaceOf? target.window.buffer
    | return .error (.noWorkspace target.buffer.name)
  let refuse (workspace : Workspace) : Except StartRefusal Workspace :=
    .error (.cannotRun workspace.label workspace.location.describe)
  match root? with
  | none =>
    return if own.location.can.runCommands then .ok own else refuse own
  | some root =>
    let at? (workspace : Workspace) : Bool :=
      (workspace.location.root?.map System.FilePath.toString) == some root
    let all : Array Workspace := state.workspaces.workspaces.map Prod.fst
    match (startableWorkspaces project.identity all).find? at? with
    | some workspace =>
      return .ok workspace
    | none =>
      match
        all.find? fun workspace =>
          workspace.project.identity == project.identity && at? workspace with
      | some workspace =>
        return refuse workspace
      | none =>
        return .error (.noWorkspaceAt project.name root)

/-- Asks for the session `request` describes, from `target`: runs the
implementation's `agent-start` (`startName`) with the request's arguments,
as part of this command, and answers whether an implementation ran it.
With none registered it says `agent-start: no such command`. The
implementation says its own refusals. -/
def start (target : Target) (request : Start) : EditorM Bool := do
  if ← runCommand startName { target, arguments := request.toArguments } then
    return true
  message s!"{startName}: no such command"
  return false

end AgentsApi
