import AgentsApi.Start
import AgentsApiTest.Check

/-!
# Model tests: `AgentsApi/Start.lean`

`startRequestChecks`: a start request read back as it was written, with
the default agent, with another, with a session's item, with no first
prompt, with a user's name and with `visit` false; a truncated list,
every prefix of one with an item, a name or no prompt among them, the
shape before the name and `visit` were added, a list with more after it,
and the typed forms of `agent-start` (a root as text, and nothing) read
as none, so a typed `agent-start` is never a request; a request with no
agent, prompt, name or `visit` given names `claude-code`, sends no prompt,
names no session and visits it; and each refusal's words, which are
`agent-start`'s. The test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open AgentsApi

/-- A start request with the default agent. -/
def defaultStart : Start :=
  { root := "/work/example", prompt := some "Plan the next phase." }

/-- A start request that names another agent. -/
def namedStart : Start :=
  { root := "/work/other", prompt := some "ask", agent := "other-agent" }

/-- A start request that names the item the session works on. -/
def itemStart : Start :=
  { root := "/work/example", prompt := some "Do the task."
    item := some { reference := "rdm:task/example", label := "Example task" } }

/-- A start request with no first prompt, as the launcher asks. -/
def quietStart : Start :=
  { root := "/work/example-wt" }

/-- A start request that names the session and is not visited. -/
def namedQuietStart : Start :=
  { root := "/work/example", agent := "other-agent", name := some "Launcher check"
    visit := false }

/-- A start request with every field given. -/
def fullStart : Start :=
  { itemStart with
    name := some "Named", visit := false }

/-- Every start request the checks write. -/
def everyStart : List Start :=
  [defaultStart, namedStart, itemStart, quietStart, namedQuietStart, fullStart]

/-- The checks of `AgentsApi/Start.lean`. -/
def startRequestChecks : List Check :=
  [{  name :=
        "a start request is read back as it was written, with the default agent, another, a session's item, no first prompt, a user's name and visit false"
      run := do
        let back := everyStart.map fun request => Start.ofArguments? request.toArguments
        saw (back == everyStart.map some && defaultStart.item.isNone && namedStart.item.isNone)
            s!"{repr back}" },
    { name :=
        "a truncated start request, the shape before the name and visit, one with more after it, and typed agent-start's arguments read as none"
      run := do
        let truncated :=
          everyStart.all fun request =>
            let written := request.toArguments
            (List.range written.length).all fun count =>
              (Start.ofArguments? (written.take count)).isNone
        let extra :=
          everyStart.all fun request =>
            (Start.ofArguments? (request.toArguments ++ [.str "more"])).isNone
        -- The shape before the name and visit: a prompt as text, the item
        -- last.
        let older :=
          (Start.ofArguments?
              [.str "start", .str "/work/example", .str "claude-code", .str "ask",
                .bool false]).isNone
        let typed :=
          (Start.ofArguments? [.str "/work/example"]).isNone && (Start.ofArguments? []).isNone &&
            (Start.ofArguments? [.str "start"]).isNone
        saw (truncated && extra && older && typed)
            s!"truncated {truncated}, extra {extra}, older {older}, typed {typed}" },
    { name :=
        "a start request with no agent, prompt, name or visit given names claude-code, sends no prompt, names no session and visits it"
      run :=
        saw
          (quietStart.agent == "claude-code" && defaultAgent == "claude-code" &&
            quietStart.prompt.isNone &&
            quietStart.name.isNone &&
            quietStart.visit)
          s!"{repr quietStart}" },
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
