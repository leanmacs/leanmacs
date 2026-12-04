import AgentsApi.Start
import AgentsApiTest.Check

/-!
# Model tests: `AgentsApi/Start.lean`

`startRequestChecks`: a start request read back as it was written, with
the default agent, with another and with a session's item; a truncated
list, every prefix of one with an item among them, a list with more
after it, and the typed forms of `agent-start` (a root as text, and
nothing) read as none, so a typed `agent-start` is never a request; a
request with no agent given names `claude-code`; and each refusal's words,
which are `agent-start`'s. The test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open AgentsApi

/-- A start request with the default agent. -/
def defaultStart : Start :=
  { root := "/work/example", prompt := "Plan the next phase." }

/-- A start request that names another agent. -/
def namedStart : Start :=
  { root := "/work/other", prompt := "ask", agent := "other-agent" }

/-- A start request that names the item the session works on. -/
def itemStart : Start :=
  { root := "/work/example", prompt := "Do the task."
    item := some { reference := "rdm:task/example", label := "Example task" } }

/-- The checks of `AgentsApi/Start.lean`. -/
def startRequestChecks : List Check :=
  [{  name :=
        "a start request is read back as it was written, with the default agent, another, and a session's item"
      run := do
        let back :=
          [defaultStart, namedStart, itemStart].map fun request =>
            Start.ofArguments? request.toArguments
        saw
            (back == [some defaultStart, some namedStart, some itemStart] &&
              defaultStart.item.isNone &&
              namedStart.item.isNone)
            s!"{repr back}" },
    { name :=
        "a truncated start request, one with more after it, and typed agent-start's arguments read as none"
      run := do
        let written := namedStart.toArguments
        let truncated :=
          [namedStart, itemStart].all fun request =>
            let written := request.toArguments
            (List.range written.length).all fun count =>
              (Start.ofArguments? (written.take count)).isNone
        let extra := (Start.ofArguments? (written ++ [.str "more"])).isNone
        let typed :=
          (Start.ofArguments? [.str "/work/example"]).isNone && (Start.ofArguments? []).isNone &&
            (Start.ofArguments? [.str "start"]).isNone
        saw (truncated && extra && typed) s!"truncated {truncated}, extra {extra}, typed {typed}" },
    { name := "a start request with no agent given names claude-code"
      run :=
        saw (defaultStart.agent == "claude-code" && defaultAgent == "claude-code")
          s!"{defaultStart.agent}, {defaultAgent}" },
    { name := "a start request is agent-start run by name"
      run := saw (startName == "agent-start") startName },
    { name := "each refusal of a start request is said in agent-start's words"
      run := do
        let said :=
          [StartRefusal.noWorkspace "scratch", .noWorkspaceAt "example" "/work/nowhere",
                .cannotRun "app" "/app on pod", .noAgent "claude-code", .noPrompt].map
            StartRefusal.describe
        saw
            (said ==
              ["agent-start: scratch has no workspace",
                "agent-start: no workspace of example is at /work/nowhere",
                "agent-start: app is /app on pod, where commands cannot run",
                "agent-start: no agent named claude-code", "agent-start: no prompt"])
            s!"{said}" }]

end AgentsApiTest
