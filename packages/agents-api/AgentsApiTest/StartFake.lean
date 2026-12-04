import AgentsApi.Job
import AgentsApi.Start
import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.Package
import Editor.Setup

/-!
# The start fake: a model of `agent-start` taking a start request

A package, published for other packages' tests, that registers
`agent-start` (`AgentsApi.startName`) in place of an implementation's, so
a package that asks for sessions with `AgentsApi.start` is tested with no
implementation in its set. It is the model of the start request: the start
contract (`AgentsApiTest/Linked/StartContract.lean`) holds it and the
implementation, `acp`, to the same properties.

- **The command** reads a start request (`Start.ofArguments?`), and says
  anything else is no request and does nothing. It refuses as `agent-start`
  does, through `AgentsApi.startingWorkspace`, `Agent.named` and a blank
  prompt, each said with `StartRefusal.describe`. Otherwise it keeps the
  request (`requests`) and starts the job `agent-start-fake-session` keyed
  by the request's count.
- **The job** opens the session of the named agent in the workspace's root
  (`AgentsApi.Job.open`), and only once the service answered sends it the
  request's prompt, once, then loops on `next` until the session's end or
  a refusal. A refused open sends nothing.

The requests it kept are in an unscoped store, read with `requests`.
-/

namespace AgentsApiTest.StartFake

open Editor
open AgentsApi

/-- The name of the job that runs a session the fake started. -/
def sessionJob : String :=
  "agent-start-fake-session"

/-- How many batches the session job takes at most. -/
def takeLimit : Nat :=
  100000

/-- A start request as a stored value. -/
def encode (request : Start) : Value :=
  .list [.str request.root, .str request.agent, .str request.prompt]

/-- A start request off a stored value. -/
def decode? : Value → Option Start
  | .list [.str root, .str agent, .str prompt] => some { root, prompt, agent }
  | _ => none

/-- The start requests the fake took, oldest first, in the unscoped store. -/
def store : Store (Array Start) :=
  { name := "agents-api-start-fake", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map encode)
    decode := fun
      | .list items => items.toArray.mapM decode?
      | _ => none }

/-- The start requests the fake took, oldest first. -/
def requests : EditorM (Array Start) := do
  return (← editorState).workspaces.getUnscoped store

/-- The session job (the module docs): its arguments are the agent's name,
the root and the first prompt. -/
def sessionWork (agents : Array Agent) (arguments : List Argument) : Work := fun _ => do
  let [.str name, .str root, .str prompt] := arguments
    | throw s!"{sessionJob}: its arguments are not an agent, a root and a prompt"
  let some agent := Agent.choose agents name | return pure ()
  match ← AgentsApi.Job.open agent root with
  | .error _ =>
    return pure ()
  | .ok opened =>
    discard <| AgentsApi.Job.send opened.session (.prompt prompt)
    for _ in [0:takeLimit] do
      match ← AgentsApi.Job.next opened.session with
      | .error _ =>
        return pure ()
      | .ok batch =>
        if batch.events.any (· matches .ended _) then
          return pure ()
    return pure ()

/-- The fake's `agent-start` (the module docs). -/
def startCommand (call : Call) : EditorM Unit := do
  let some request := Start.ofArguments? call.arguments
    | message s!"{startName}: the start fake takes only a start request"
  let workspace ←
    match ← startingWorkspace call.target (some request.root) with
    | .ok workspace =>
      pure workspace
    | .error refusal =>
      message refusal.describe
      return
  let some agent ← Agent.named request.agent | message (StartRefusal.noAgent request.agent).describe
  if request.prompt.trimAscii.isEmpty then
    message StartRefusal.noPrompt.describe
    return
  let root := ((workspace.location.root?).map (·.toString)).getD request.root
  let taken := (← requests).push request
  Workspace.setUnscoped store taken
  match
    ←
      startJob sessionJob [.str agent.name, .str root, .str request.prompt] (key :=
          some s!"{sessionJob} {taken.size}") with
  | .error refusal =>
    message s!"{startName}: {refusal.describe}"
  | .ok () =>
    pure ()

/-- The start fake as a package: `agent-start` and its session job. -/
def package : Package :=
  { name := "agents-api-start-fake"
    setup := do
      commandWith startName startCommand
      Extension.workJob AgentsApi.Agent sessionJob sessionWork }

end AgentsApiTest.StartFake
