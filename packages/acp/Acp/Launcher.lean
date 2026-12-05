import AgentsApi.Start
import AgentsApi.Table
import TransientApi

/-!
# The launcher: the transient `agent-new`

The launcher of a session (`docs/design/agent-sessions-and-usage.md`,
"Launching"; `docs/design/agent-hosting.md`, "The launcher, as built"),
pure: transient data, what its provider computes when it opens, and the
start request its suffixes ask for. It is a front end to the start request
(`AgentsApi.Start`): it imports `agents-api` and `transient-api` alone,
nothing of acp's sessions, and its suffix commands, registered in
`Acp.setup` beside it (`Acp.Conversation.launch`), start a session only
through `AgentsApi.start`, so it could move to a package of its own
unchanged. It has no drawing or key-handling code of its own; the
transient implementation draws it and takes its keys.

- **The declared transient** (`transient`): `agent-new`, titled `New agent
  session`. Its group `Session` holds, in this order, the agent (`a`,
  `--agent=`, a choice), where (`w`, `--where=`, a choice of workspace
  roots) and the name (`n`, `--name=`, an option, its placeholder
  `derived from the title`). Its group `Start` holds `RET`, which runs
  `agent-new-start`, and `s`, which runs `agent-new-start-background`. As
  declared, no choice has candidates.
- **What the provider computes** (`provided`) of a `Scene`, what the
  editor holds when it opens: each infix it knows, by its argument
  (`fill`), filled in; every other infix and group kept as declared, so a
  later phase adds its rows without changing these. The agent row offers
  the registered agents' names, each once, in first-registration order;
  the where row the roots of the workspaces a session of the origin's
  project may start in, each labelled by the workspace's label: the
  project's own that can run commands, each root once, which
  `AgentsApi.startableWorkspaces` decides for the provider and
  `agent-start` alike. Each opens on the
  value of the project's latest session, the record with the largest id
  (`Provided.initial`), while it is still offered: otherwise the agent
  `claude-code` (`AgentsApi.defaultAgent`) if it is offered, else the
  first agent, and the origin's own root. The name row opens unset. An
  implementation's remembered values, which `transient-menu` keeps per
  project, beat these.
- **The request** (`request`) the suffixes ask for, of the values they
  are handed, each read by argument as `Chosen.optionValue?` reads a call:
  the agent, the default one when unset; the root, the origin's own when
  unset, or the empty root, which `agent-start` refuses, with none; the
  name trimmed, an empty or blank one none, so the session's name is
  derived from its title; no prompt; and `visit` as the suffix gives it,
  `true` for `RET`, which shows the conversation with its cursor in the
  input region, and `false` for `s`. Any other argument is ignored.

Pinned by `AcpTest.launcherChecks`.
-/

namespace Acp.Launcher

open Editor
open AgentsApi
open TransientApi

/-- The transient's name, the command that opens it. -/
def name : String :=
  "agent-new"

/-- The name of `RET`'s command, which starts the session and shows it. -/
def startName : String :=
  "agent-new-start"

/-- The name of `s`'s command, which starts the session and shows
nothing. -/
def backgroundName : String :=
  "agent-new-start-background"

/-- The agent's argument. -/
def agentArgument : String :=
  "--agent="

/-- The workspace's argument. -/
def whereArgument : String :=
  "--where="

/-- The name's argument. -/
def nameArgument : String :=
  "--name="

/-- The transient as declared (the module docs). -/
def transient : Transient :=
  { name
    title := "New agent session"
    groups :=
      #[{ title := "Session"
          infixes :=
            #[{ key := "a", description := "Agent", argument := agentArgument, kind := .choice
                pick := .auto },
              { key := "w", description := "Where", argument := whereArgument, kind := .choice
                pick := .auto },
              { key := "n", description := "Name", argument := nameArgument, kind := .option
                placeholder := some "derived from the title" }] },
        { title := "Start"
          suffixes :=
            #[{ key := "RET", description := "start and write the first prompt"
                command := startName },
              { key := "s", description := "start with no prompt", command := backgroundName }] }] }

/-- A workspace the where row offers: its root and its label. -/
structure Place where
  /-- The workspace's root. -/
  root : String
  /-- How the workspace is shown (`Workspace.label`). -/
  label : String
  deriving DecidableEq, Repr

/-- What the editor holds when the launcher opens, as the provider reads
it. -/
structure Scene where
  /-- The names of the agents registered at `AgentsApi.Agent`, in
  registration order, a name registered again among them. -/
  agents : Array String := #[]
  /-- The workspaces a session of the origin's project may start in
  (`AgentsApi.startableWorkspaces`), in the editor's order. -/
  places : Array Place := #[]
  /-- The root of the origin buffer's own workspace, if it has one. -/
  own : Option String := none
  /-- The records of the origin's project's agent table. -/
  records : Array AgentRecord := #[]
  deriving Repr

/-- The agents `scene` offers: each name once, in first-registration
order. -/
def Scene.offered (scene : Scene) : Array String :=
  scene.agents.foldl (fun held agent => if held.contains agent then held else held.push agent) #[]

/-- The project's latest session: the record with the largest id. -/
def Scene.latest? (scene : Scene) : Option AgentRecord :=
  scene.records.foldl
    (fun latest record =>
      match latest with
      | some held => if record.id > held.id then some record else some held
      | none => some record)
    none

/-- The agent the agent row opens on (the module docs). -/
def Scene.initialAgent? (scene : Scene) : Option String :=
  let offered := scene.offered
  match scene.latest? with
  | some record => if offered.contains record.agent then some record.agent else fallback offered
  | none => fallback offered
where
  /-- `claude-code` when it is offered, else the first agent. -/
  fallback (offered : Array String) : Option String :=
    if offered.contains defaultAgent then some defaultAgent else offered[0]?

/-- The root the where row opens on (the module docs). -/
def Scene.initialWhere? (scene : Scene) : Option String :=
  let roots := scene.places.map (·.root)
  let latest := (scene.latest?.bind fun record => record.location.root?).map (·.toString)
  match latest with
  | some root => if roots.contains root then some root else scene.own
  | none => scene.own

/-- `declared` filled in from `scene` (the module docs): the agent and
where rows given their candidates, the where row its labels; any other
infix as declared. -/
def fill (scene : Scene) (declared : Infix) : Infix :=
  if declared.argument == agentArgument then { declared with candidates := scene.offered }
  else
    if declared.argument == whereArgument then
      { declared with
        candidates := scene.places.map (·.root)
        labels := scene.places.map fun place => { value := place.root, text := place.label } }
    else declared

/-- What the provider computes of `scene` over `t`, the transient as
declared (the module docs). -/
def provided (scene : Scene) (t : Transient) : Provided :=
  let groups := t.groups.map fun group => { group with infixes := group.infixes.map (fill scene) }
  let initial :=
    (scene.initialAgent?.map fun agent => #[agentArgument ++ agent]).getD #[] ++
      (scene.initialWhere?.map fun root => #[whereArgument ++ root]).getD #[]
  { transient := { t with groups }, initial := { arguments := initial } }

/-- The start request a suffix asks for (the module docs), of the value
`handed` reads for each argument, the origin's own root `own`, and
`visit`. -/
def request (handed : String → Option String) (own : Option String) (visit : Bool) : Start :=
  let agent := (handed agentArgument).filter (!·.isEmpty) |>.getD defaultAgent
  let root := ((handed whereArgument).filter (!·.isEmpty)).orElse (fun _ => own) |>.getD ""
  let given := (handed nameArgument).map fun text => text.trimAscii.toString
  { root, agent, name := given.filter (!·.isEmpty), visit }

end Acp.Launcher
