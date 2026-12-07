import Acp.ClaudeCode
import Acp.Conversation
import Acp.Launcher
import Acp.Repl
import AcpTest.Check
import Editor.BeforeScene
import Editor.Config.Packages
import TransientApi

/-!
# Model tests: `Acp/ClaudeCode.lean`, and what `Acp.setup` registers

`claudeCodeChecks`: Claude Code's adapter is `claude-agent-acp` with no
arguments, the editor's environment untouched and no MCP server, so its
child's environment has no `CLAUDE_CONFIG_DIR` of the editor's; and a
package whose setup is `Acp.setup`, registered alone as a host registers
it (`Config.State.ofPackages`), registers it at `AgentsApi.Agent`, the
default view at `AgentsApi.ConversationView`, the default policy, which
asks, at `AgentsApi.PermissionPolicy`, the session and queue commands, their
jobs and the conversation's and the queue's modes, and the transient
`agent-settings` with its provider at `TransientApi.Transient` and
`TransientApi.Provider`, bound under the conversation mode's localleader
`o`, the agents list's mode with its roles and localleader keys and each
of the list's commands with its ex name (agent-launcher-and-list phase
4), and the transient `agent-new` with its provider, its ex name and its
suffixes `agent-new-start` and `agent-new-start-background`, with nothing
refused; and a REPL backend for Claude Code at `ReplApi.Backend` (repl-mode
phase 5), with the commands `acp-repl-open`, `acp-repl-stop` and
`acp-repl-sent` and the jobs `acp-repl-session` and `acp-repl-answer`, the
pump's arguments, its agent among them, read back whole, and
`acp-repl-sent`'s arguments read back as the reply's audit records. The
test driver's
root, `AcpTest/Model.lean`, runs them; it imports nothing of the crate's
binding, so it builds `Acp.setup`'s package here rather than taking
`Acp.package`.
-/

namespace AcpTest

open Editor
open AgentsApi

/-- The package `acp` as its setup registers it, without the crate's
service, which this driver does not link. -/
def conversationPackage : Package :=
  { name := "acp", setup := Acp.setup }

/-- The values `package` registers at the extension point `α`, in order. -/
def registeredAt (α : Type) [TypeName α] (package : Package) : Array α :=
  package.registered.extensions.filterMap fun (key, value) =>
    if key == TypeName.typeName α then value.get? α else none

/-- The checks of Claude Code's registration. -/
def claudeCodeChecks : List Check :=
  [{  name :=
        "Claude Code's adapter is claude-agent-acp with no arguments, an environment that clears, sets and unsets nothing, so no CLAUDE_CONFIG_DIR, and no MCP server; its command runs in the session's root"
      run := do
        let agent := Acp.claudeCode
        let command := agent.command "/work/example"
        saw
            (agent.name == "claude-code" && agent.program == "claude-agent-acp" &&
              agent.arguments.isEmpty &&
              agent.environment == {} &&
              !agent.environment.clear &&
              agent.environment.set.isEmpty &&
              agent.environment.unset.isEmpty &&
              agent.mcpServers.isEmpty &&
              command ==
                { program := "claude-agent-acp", directory := "/work/example" : Process.Command })
            s!"{repr agent}" },
    { name :=
        "acp's setup registers Claude Code's adapter, which a choice finds as claude-code, the default view, which a choice finds by the default name, and the default policy, which asks"
      run := do
        let agents := registeredAt Agent conversationPackage
        let views := registeredAt ConversationView conversationPackage
        let policies := registeredAt PermissionPolicy conversationPackage
        let chosen := Agent.choose agents Acp.defaultAgent
        let request : PermissionRequest :=
          { agent := Acp.defaultAgent, root := "/work/example", sessionId := "sess-0001"
            ticket := 1, turn := none, call := { id := "call-1" }
            options := #[{ id := "allow-once", name := "Yes", kind := "allow_once" }] }
        let policy := PermissionPolicy.choose policies
        saw
            (agents == #[Acp.claudeCode] && chosen == some Acp.claudeCode && views.size == 1 &&
              (ConversationView.choose views).map (·.name) == some ConversationView.defaultName &&
              policies.size == 1 &&
              (policy.map (·.name)) == some PermissionPolicy.defaultName &&
              (policy.map (·.answer request)) == some none)
            s!"agents {repr agents}, views {views.size}, policies {policies.size}" },
    { name :=
        "acp's package registers alone with nothing refused: its session, queue and agents list commands, agent-send-input, agent-activate, agent-follow-call and agent-show-output and no agent-toggle, the turn and code-block commands, agent-open-url and agent-open-url-confirm, agent-set-option with its ex name and agent-set-option-value with none, the transient agent-settings naming its provider agent-settings and its suffix agent-settings-apply, neither with an ex name, the mode-line segments agent-settings and agent-waiting, its jobs agent-session, agent-send, agent-audit, agent-stall and agent-switch-ask, the codec of the agent table, the mode agent-conversation, whose activate is agent-activate, whose next and previous item move between turns, whose localleader p, s, P, N, c, k, ], [, y and o prompt, send the input region, walk the sent prompts back and forward, cancel, stop, move between code blocks, copy one and open the agent settings, and which fills no toggle, the mode agent-permissions, whose localleader a answers, the mode agent-list, whose activate visits and whose refresh refreshes, and whose localleader o, n, p, a, k, r, x, /, N, g and v visit, move to the next and previous session, answer, stop, rename, archive, narrow, open agent-new, refresh and turn the preview on and off, each of the list's commands, agent-list-all and agent-list-preview among them, found by name and by its ex name, agent-list! running agent-list with its prefix, agent-switch, agent-next-session, agent-previous-session and agent-next-waiting each found by name and by its ex name, and the transient agent-new naming its provider agent-new, with an ex name, and its suffixes agent-new-start and agent-new-start-background, neither with one, and the list's preview's value before the scene acp-list-preview"
      run := do
        let (state, refused) : Config.State Unit Unit × Array String :=
          Config.State.ofPackages #[conversationPackage]
        let registry := state.registry
        let commands :=
          [Acp.Conversation.startName, Acp.Conversation.promptName, Acp.Conversation.answerName,
            Acp.Conversation.cancelName, Acp.Conversation.stopName, Acp.Conversation.followCallName,
            Acp.Conversation.sendInputName, Acp.Conversation.previousPromptName,
            Acp.Conversation.nextPromptName, Acp.Conversation.activateName,
            Acp.Conversation.showOutputName, Acp.Conversation.openedName,
            Acp.Conversation.eventsName, Acp.Conversation.queueName,
            Acp.Conversation.queueAnswerName, Acp.Conversation.listName, Acp.Conversation.visitName,
            Acp.Conversation.nextTurnName, Acp.Conversation.previousTurnName,
            Acp.Conversation.nextCodeName, Acp.Conversation.previousCodeName,
            Acp.Conversation.copyCodeName, Acp.Conversation.References.openUrlName,
            Acp.Conversation.References.confirmUrlName, Acp.Conversation.setOptionName,
            Acp.Conversation.setOptionValueName, Acp.Conversation.SettingsMenu.name,
            Acp.Conversation.SettingsMenu.applyName, Acp.Launcher.name, Acp.Launcher.startName,
            Acp.Launcher.backgroundName]
        let listCommands :=
          [Acp.Conversation.listName, Acp.Conversation.listAllName, Acp.Conversation.visitName,
            Acp.Conversation.listNextName, Acp.Conversation.listPreviousName,
            Acp.Conversation.listAnswerName, Acp.Conversation.listStopName,
            Acp.Conversation.listRenameName, Acp.Conversation.listArchiveName,
            Acp.Conversation.listNarrowName, Acp.Conversation.listRefreshName,
            Acp.Table.previewName, Acp.Conversation.switchName, Acp.Conversation.nextSessionName,
            Acp.Conversation.previousSessionName, Acp.Conversation.nextWaitingName]
        let transients := registeredAt TransientApi.Transient conversationPackage
        let providers := registeredAt TransientApi.Provider conversationPackage
        let menu := Acp.Conversation.SettingsMenu.name
        saw
            (refused.isEmpty && commands.all (fun name => (registry.find? name).isSome) &&
              listCommands.all
                (fun name =>
                  (registry.find? name).isSome &&
                    (registry.ex? name).map (·.command) == some name) &&
              transients.map (fun t => (t.name, t.provider)) ==
                #[(menu, some menu), (Acp.Launcher.name, some Acp.Launcher.name)] &&
              providers.map (·.name) == #[menu, Acp.Launcher.name] &&
              (registry.ex? Acp.Launcher.name).map (·.command) == some Acp.Launcher.name &&
              !registry.exNames.contains Acp.Launcher.startName &&
              !registry.exNames.contains Acp.Launcher.backgroundName &&
              !registry.exNames.contains menu &&
              !registry.exNames.contains Acp.Conversation.SettingsMenu.applyName &&
              Acp.Conversation.setOptionName == "agent-set-option" &&
              Acp.Conversation.setOptionValueName == "agent-set-option-value" &&
              (registry.ex? Acp.Conversation.setOptionName).map (·.command) ==
                some Acp.Conversation.setOptionName &&
              !registry.exNames.contains Acp.Conversation.setOptionValueName &&
              (registry.segment? Acp.Conversation.Settings.segmentName).isSome &&
              (registry.segment? "agent-waiting").isSome &&
              (registry.ex? "agent-list!").map
                  (fun binding => (binding.command, binding.arguments)) ==
                some (Acp.Conversation.listName, [.bool true]) &&
              [Acp.Conversation.switchName, Acp.Conversation.nextSessionName,
                  Acp.Conversation.previousSessionName, Acp.Conversation.nextWaitingName] ==
                ["agent-switch", "agent-next-session", "agent-previous-session",
                  "agent-next-waiting"] &&
              Acp.Conversation.followCallName == "agent-follow-call" &&
              (registry.find? "agent-toggle").isNone &&
              [Acp.Conversation.sessionJob, Acp.Conversation.sendJob, Acp.Permissions.auditJob,
                    Acp.Table.stallJob, "agent-switch-ask"].all
                (fun name => registry.jobs.any (·.registration.name == name)) &&
              conversationPackage.registered.codecs.any (·.name == AgentsApi.Table.store.name) &&
              (registry.modes.any fun entry =>
                entry.mode.name == Acp.Table.modeName &&
                  entry.mode.roles ==
                    [(Role.activate, Acp.Conversation.visitName),
                      (Role.refresh, Acp.Conversation.listRefreshName)] &&
                  entry.mode.locals ==
                    [("o", Acp.Conversation.visitName), ("n", Acp.Conversation.listNextName),
                      ("p", Acp.Conversation.listPreviousName),
                      ("a", Acp.Conversation.listAnswerName), ("k", Acp.Conversation.listStopName),
                      ("r", Acp.Conversation.listRenameName),
                      ("x", Acp.Conversation.listArchiveName),
                      ("/", Acp.Conversation.listNarrowName), ("N", Acp.Launcher.name),
                      ("g", Acp.Conversation.listRefreshName), ("v", Acp.Table.previewName)]) &&
              (registeredAt BeforeScene conversationPackage).map (·.name) ==
                #["acp-list-preview"] &&
              Acp.Table.previewName == "agent-list-preview" &&
              (registry.modes.any fun entry =>
                entry.mode.name == Acp.Conversation.modeName &&
                  entry.mode.roles ==
                    [(Role.activate, Acp.Conversation.activateName),
                      (Role.nextItem, Acp.Conversation.nextTurnName),
                      (Role.previousItem, Acp.Conversation.previousTurnName)] &&
                  entry.mode.locals ==
                    [("p", Acp.Conversation.promptName), ("s", Acp.Conversation.sendInputName),
                      ("P", Acp.Conversation.previousPromptName),
                      ("N", Acp.Conversation.nextPromptName), ("c", Acp.Conversation.cancelName),
                      ("k", Acp.Conversation.stopName), ("]", Acp.Conversation.nextCodeName),
                      ("[", Acp.Conversation.previousCodeName),
                      ("y", Acp.Conversation.copyCodeName),
                      ("o", Acp.Conversation.SettingsMenu.name)]) &&
              registry.modes.any fun entry =>
                entry.mode.name == Acp.Permissions.modeName &&
                  entry.mode.locals == [("a", Acp.Conversation.queueAnswerName)])
            s!"refused {refused}; transients {transients.map (·.name)}; providers {providers.map (·.name)}" },
    { name :=
        "acp's setup registers a REPL backend named claude-code, its input Markdown, started in a workspace, with the minor mode agent-chat, its URLs run by agent-open-url and no completion triggers, the mode agent-chat, and the commands acp-repl-open, acp-repl-stop and acp-repl-sent and the jobs acp-repl-session and acp-repl-answer, with nothing refused"
      run := do
        let (state, refused) : Config.State Unit Unit × Array String :=
          Config.State.ofPackages #[conversationPackage]
        let registry := state.registry
        let backends := registeredAt ReplApi.Backend conversationPackage
        let registrations := backends.map (·.toRegistration)
        saw
            (refused.isEmpty &&
              registrations ==
                #[{ name := "claude-code", language := "markdown", startsIn := .workspace
                    minorMode := some "agent-chat", completionTriggers := #[]
                    urlCommand := some Acp.Conversation.References.openUrlName }] &&
              registry.modes.any (·.mode.name == Acp.Repl.chatModeName) &&
              [Acp.Repl.openName, Acp.Repl.stopName, Acp.Repl.sentName, Acp.Repl.openedName,
                    Acp.Repl.promptedName, Acp.Repl.endedName].all
                (fun name => (registry.find? name).isSome) &&
              [Acp.Repl.pumpJob, Acp.Repl.answerJob, Acp.Repl.haltJob, Acp.Repl.showOutputJob].all
                fun name => registry.jobs.any (·.registration.name == name))
            s!"refused {refused}; backends {repr registrations}" },
    { name :=
        "the REPL pump's arguments read back whole: the session, the root, the resume and an agent with its arguments, environment and MCP servers, or none"
      run := do
        let agent : Agent :=
          { name := "custom", program := "agent-bin", arguments := #["--acp", "-v"]
            environment := { clear := true, set := #[("A", "1"), ("B", "")], unset := #["C"] }
            mcpServers :=
              #[{ name := "files", command := "mcp-files", arguments := #["--root", "/"]
                  environment := #[("TOKEN", "x")] }] }
        let full := Acp.Repl.pumpArguments 3 "/work/example" (some "sess-0001") (some agent)
        let bare := Acp.Repl.pumpArguments 4 "/w" none none
        let plain := Acp.Repl.pumpArguments 5 "/w" none (some Acp.claudeCode)
        saw
            (Acp.Repl.pumpArguments? full ==
                some (3, "/work/example", some "sess-0001", some agent) &&
              Acp.Repl.pumpArguments? bare == some (4, "/w", none, none) &&
              Acp.Repl.pumpArguments? plain == some (5, "/w", none, some Acp.claudeCode) &&
              Acp.Repl.pumpArguments? (full ++ [.nat 0]) == none)
            s!"{repr full}" },
    { name :=
        "the arguments of acp-repl-sent read back as the reply's audit records: answered by its origin when the agents session took the answer, refused with the refusal's words when it did not, and none for arguments it did not write"
      run := do
        let taken := Acp.Repl.sentArguments 2 1 "allow-once" .user (.ok {})
        let refusal : Refusal := .service (.refused "the ticket 1 is not parked")
        let refused := Acp.Repl.sentArguments 2 1 "allow-once" .policy (.error refusal)
        saw
            (Acp.Repl.sentRecords? taken == some #[.answered 2 1 "allow-once" .user] &&
              Acp.Repl.sentRecords? refused ==
                some #[.refused 2 1 "allow-once" .policy "refused: the ticket 1 is not parked"] &&
              Acp.Repl.sentRecords? (taken ++ [.nat 0]) == none &&
              Acp.Repl.sentRecords? [.nat 2, .nat 1, .str "allow-once", .str "nobody"] == none)
            s!"{repr taken}; {repr refused}" }]

end AcpTest
