import Acp.Launcher
import AcpTest.Check

/-!
# Model tests: `Acp/Launcher.lean`

`launcherChecks`: the transient `agent-new` as declared, well formed, its
keys, arguments and suffix commands; what its provider computes of a
scene (`Launcher.Scene`): the agent row offering every registered agent
once, in first-registration order, the where row every workspace given,
labelled by its label, each opening on the value of the project's latest
session (the record with the largest id), falling back to `claude-code`
or the first agent and to the origin's own root when that value is no
longer offered, or with no records, and the name row opening unset; the
start request its suffixes build of the values they are handed
(`Launcher.request`): the agent, the root and the name read by argument,
a name trimmed and an empty one none, unset rows falling back to the
default agent and the origin's own root, or the empty root with none, no
prompt, and `visit` as given; and a foreign group added to the transient,
as a later phase adds its rows, kept by the provider and ignored by the
request. The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open TransientApi
open Acp.Launcher

/-- A record of the project's table: `agent` in `root`, with the id `id`. -/
def launchRecord (id : Nat) (agent root : String) : AgentRecord :=
  { id, agent, location := .local root }

/-- A scene of two agents, two workspaces, the origin in the first, and
two records, the latest `test-agent` in the worktree. -/
def launchScene : Scene :=
  { agents := #["claude-code", "test-agent", "claude-code"]
    places :=
      #[{ root := "/work/example", label := "example@main" },
        { root := "/work/example-wt", label := "example@feature" }]
    own := some "/work/example"
    records :=
      #[launchRecord 2 "test-agent" "/work/example-wt",
        launchRecord 1 "claude-code" "/work/example"] }

/-- What a suffix reads of `pairs`, the values it is handed by argument. -/
def launchHanded (pairs : List (String × String)) (argument : String) : Option String :=
  (pairs.find? (·.1 == argument)).map (·.2)

/-- The values the provider opens `scene` on. -/
def launchInitial (scene : Scene) : Array String :=
  (provided scene transient).initial.arguments

/-- The checks of `Acp/Launcher.lean`. -/
def launcherChecks : List Check :=
  [{  name :=
        "agent-new is well formed: its group Session holds a, w and n, a choice of the agent, a choice of the workspace and an option of the name, and its group Start holds RET and s, which run agent-new-start and agent-new-start-background"
      run := do
        let infixes := transient.infixes
        let suffixes := transient.suffixes
        saw
            (transient.problem? == none && transient.name == "agent-new" && name == "agent-new" &&
              transient.groups.map (·.title) == #["Session", "Start"] &&
              infixes.map (·.key) == #["a", "w", "n"] &&
              infixes.map (·.argument) == #["--agent=", "--where=", "--name="] &&
              infixes.map (·.kind) == #[.choice, .choice, .option] &&
              suffixes.map (fun suffix => (suffix.key, suffix.command)) ==
                #[("RET", "agent-new-start"), ("s", "agent-new-start-background")] &&
              Acp.Launcher.startName == "agent-new-start" &&
              backgroundName == "agent-new-start-background")
            s!"{repr transient}" },
    { name :=
        "the provider offers every registered agent once, in first-registration order, and every workspace, labelled, each opening on the project's latest session's values; the name row opens unset"
      run := do
        let computed := provided launchScene transient
        let t := computed.transient
        let agentRow := t.infixes.find? (·.argument == agentArgument)
        let whereRow := t.infixes.find? (·.argument == whereArgument)
        let nameRow := t.infixes.find? (·.argument == nameArgument)
        saw
            (t.problem? == none &&
              (agentRow.map (·.candidates)) == some #["claude-code", "test-agent"] &&
              (whereRow.map (·.candidates)) == some #["/work/example", "/work/example-wt"] &&
              (whereRow.bind (·.label? "/work/example-wt")) == some "example@feature" &&
              (whereRow.bind (·.label? "/work/example")) == some "example@main" &&
              (nameRow.map (·.candidates)) == some #[] &&
              computed.initial.arguments == #["--agent=test-agent", "--where=/work/example-wt"])
            s!"{repr computed}" },
    { name :=
        "with no records the rows open on claude-code and the origin's own root, and a latest session's agent or root no longer offered falls back to claude-code, or the first agent, and the own root"
      run := do
        let none' := launchInitial { launchScene with records := #[] }
        let gone :=
          launchInitial
            { launchScene with records := #[launchRecord 3 "retired" "/work/elsewhere"] }
        let noDefault :=
          launchInitial
            { launchScene with
              agents := #["test-agent", "other"], records := #[] }
        let laterDefault :=
          launchInitial
            { launchScene with
              agents := #["test-agent", "claude-code"]
              records := #[launchRecord 3 "retired" "/work/example-wt"] }
        let noOwn :=
          launchInitial
            { launchScene with
              own := none, records := #[] }
        saw
            (none' == #["--agent=claude-code", "--where=/work/example"] &&
              gone == #["--agent=claude-code", "--where=/work/example"] &&
              noDefault == #["--agent=test-agent", "--where=/work/example"] &&
              laterDefault == #["--agent=claude-code", "--where=/work/example-wt"] &&
              noOwn == #["--agent=claude-code"])
            s!"none {none'}; gone {gone}; noDefault {noDefault}; laterDefault {laterDefault}; noOwn {noOwn}" },
    { name :=
        "the request reads the agent, the root and the name it is handed, a name trimmed, with no prompt and visit as given"
      run := do
        let asked :=
          request
            (launchHanded
              [(agentArgument, "test-agent"), (whereArgument, "/work/example-wt"),
                (nameArgument, "  Launcher check ")])
            (some "/work/example") true
        let quiet := request (launchHanded [(agentArgument, "test-agent")]) (some "/w") false
        saw
            (asked ==
                { root := "/work/example-wt", agent := "test-agent", name := some "Launcher check"
                  prompt := none, visit := true } &&
              quiet == { root := "/w", agent := "test-agent", visit := false })
            s!"{repr asked}; {repr quiet}" },
    { name :=
        "unset rows fall back to the default agent and the origin's own root, or the empty root with none, and an empty or blank name is none"
      run := do
        let unset := request (launchHanded []) (some "/work/example") true
        let noOwn := request (launchHanded [(nameArgument, "   ")]) none true
        let empty := request (launchHanded [(nameArgument, "")]) (some "/w") true
        saw
            (unset == { root := "/work/example" } && noOwn == { root := "" } && empty.name.isNone &&
              unset.agent == defaultAgent)
            s!"{repr unset}; {repr noOwn}; {repr empty}" },
    { name :=
        "a foreign group added before Start is kept by the provider, and its argument is ignored by the request"
      run := do
        let foreign : Group :=
          { title := "Settings"
            infixes :=
              #[{ key := "m", description := "Model", argument := "--model=", kind := .choice
                  candidates := #["model-large"] }] }
        let extended :=
          { transient with
            groups := transient.groups.take 1 ++ #[foreign] ++ transient.groups.drop 1 }
        let computed := provided launchScene extended
        let asked :=
          request (launchHanded [(agentArgument, "test-agent"), ("--model=", "model-large")])
            (some "/work/example") true
        saw
            (computed.transient.problem? == none &&
              computed.transient.groups.map (·.title) == #["Session", "Settings", "Start"] &&
              (computed.transient.groups[1]?.map (·.infixes)) == some foreign.infixes &&
              asked == { root := "/work/example", agent := "test-agent" })
            s!"{repr computed.transient.groups}; {repr asked}" }]

end AcpTest
