import AcpTest.Acp.ClaudeCode
import AcpTest.Acp.Codec
import AcpTest.Acp.Conversation.Diff
import AcpTest.Acp.Conversation.Navigate
import AcpTest.Acp.Conversation.OpenUrl
import AcpTest.Acp.Conversation.References
import AcpTest.Acp.Conversation.Settings
import AcpTest.Acp.Conversation.SettingsMenu
import AcpTest.Acp.Conversation.State
import AcpTest.Acp.Conversation.View
import AcpTest.Acp.Generated
import AcpTest.Acp.Launcher
import AcpTest.Acp.Permissions.Audit
import AcpTest.Acp.Permissions.Outbox
import AcpTest.Acp.Permissions.Policy
import AcpTest.Acp.Permissions.Queue
import AcpTest.Acp.Repl.Chat
import AcpTest.Acp.Repl.Keys
import AcpTest.Acp.Repl.Map
import AcpTest.Acp.Repl.Permit
import AcpTest.Acp.Repl.Render
import AcpTest.Acp.Repl.Service
import AcpTest.Acp.Repl.State
import AcpTest.Acp.Service
import AcpTest.Acp.Table
import AcpTest.Acp.Table.Every
import AcpTest.Acp.Table.List
import AcpTest.Acp.Table.Preview
import AcpTest.Acp.Table.Visit

/-!
# The test driver of the package `acp`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It imports no module that binds the crate
(`Acp.Real`), so it links no glue and no Rust archive. It only imports the
test modules and runs their checks:

- `codecChecks`: the crate's text read into `agents-api`'s values
  (`Acp/Codec.lean`), on the golden lines `rust/src/event.rs`'s tests hold;
- `serviceChecks`: the service `agents` over a binding written in the test
  (`Acp/Service.lean`);
- `diffChecks`: a tool call's diff as the conversation shows it, its rows
  typed by mark (`Acp/Conversation/Diff.lean`);
- `stateChecks`: a conversation after each event and each of the client's
  steps, and its store's tree (`Acp/Conversation/State.lean`);
- `agentSettingsChecks`: a conversation's model and effort, by name, the
  mode-line segment `agent-settings` drawing them from the buffer's value
  and none without one, the readout's tree, and the settings, choices and
  values `agent-set-option` offers and sends, and a refused set said under
  the command that sent it (`Acp/Conversation/Settings.lean`);
- `settingsMenuChecks`: the transient `agent-settings` as declared, the
  rows its provider computes of a conversation's settings and modes, the
  effort row tied to the session's model, and the orders its suffix sends
  (`Acp/Conversation/SettingsMenu.lean`);
- `launcherChecks`: the transient `agent-new` as declared, the rows and
  initial values its provider computes of the agents, workspaces and
  records it is handed, and the start request its suffixes ask for
  (`Acp/Launcher.lean`);
- `claudeCodeChecks`: Claude Code's adapter, with nothing of the editor's
  in its environment, and what `Acp.setup` registers, the old
  conversation buffer's mode, job and posts not among it
  (`Acp/ClaudeCode.lean`, `Acp/Conversation.lean`);
- `defaultViewChecks`: the default view's faces, each header field's and a
  turn's end's, all in the core's vocabulary, and its Markdown: a message
  is the rendered description it is handed, and a prompt that description
  behind `> `; a tool call's fold, its tool-output and diff faces, its
  truncated output and hidden-lines link, its location's link and its
  output's references, resolved against the root, a URL guarded; and a
  pending permission request's option links (`Acp/Conversation/View.lean`);
- `generatedChecks`: where a kept view's ends and top row go back to
  after a write, its row and column, clamped, the last line's kept on its
  row as every other is (`Acp/Generated.lean`);
- `navigateChecks`: the moves between positions, never wrapping, the
  code block at the cursor and its copy, line-wise without its fence
  lines, over block ranges given directly
  (`Acp/Conversation/Navigate.lean`);
- `referencesChecks`: a URL target made the open-url command with its
  destination, every other target kept; a tool
  output row's references resolved against the root at the row's offsets,
  a URL guarded, a relative one unlinked with no root, a bare `file:` URL
  not linked; and the confirmation's label and the answers that confirm
  (`Acp/Conversation/References.lean`);
- `openUrlChecks`: following an agent's guarded URL link on a hosted driver
  over the kit's minibuffer: the prompt `Open <url>? (y or n) ` and nothing
  for the opener, exactly that URL at `url-open` on `y` or `yes`, nothing
  and a message on any other answer, nothing on a cancel, and a text that
  is no URL refused before any prompt (`Acp/Conversation/OpenUrl.lean`);
- `permissionPolicyChecks`: a policy's decisions on a batch
  (`Acp/Permissions/Policy.lean`);
- `queueChecks`: the queue of a project's pending permission requests, its
  order, its text and its map of rows (`Acp/Permissions/Queue.lean`);
- `auditChecks`: the audit log's records, each a golden line, escaped and
  read back, in event order (`Acp/Permissions/Audit.lean`);
- `outboxChecks`: the audit log's outbox, one write at a time, each
  dropping exactly the lines it held (`Acp/Permissions/Outbox.lean`);
- `listChecks`: a project's agents list, the default view's cells of each
  attention, its groups by attention, its header's counts, its archived
  sessions hidden, its columns at stops, its groups' folds and its map of
  rows (`Acp/Table/List.lean`, the default view's `listed`);
- `liveRowChecks`: an agent's live conversation and the request its row
  of the agents list shows and `a` answers, the first pending one of that
  conversation (`Acp/Table.lean`);
- `visitChecks`: what a visit of an agent does (`Acp/Table/Visit.lean`);
- `previewChecks`: what the agents list's preview shows as the cursor
  moves, and where, never a resume (`Acp/Table/Preview.lean`);
- `everyChecks`: every project's sessions: their order across projects,
  the neighbours and the waiting sessions in it, `agent-switch`'s
  candidates, the every-project list grouped by attention and then by
  project, and the segment `agent-waiting` (`Acp/Table/Every.lean`);
- `replMapChecks`: a conversation's changes as a REPL's items, their ids
  scoped by turn, a replayed user's message an input item, a turn's
  ending and the status's changed fields (`Acp/Repl/Map.lean`);
- `replStateChecks`: the REPL sessions' state of acp's backend over the
  agents fake's scripts, accepted by `repl-api`'s protocol model, its
  renders owed, its waits, its turns and its end (`Acp/Repl/State.lean`);
- `replPermitChecks`: what the policy and the audit log read of a REPL
  session's batch, and its arguments (`Acp/Repl/Permit.lean`);
- `replRenderChecks`: a tool call and a permission request drawn for a REPL
  item, the request's option spans naming the REPL session
  (`Acp/Repl/Render.lean`);
- `replChatChecks`: the opener's tag and the mirror conversation of a
  REPL session, the posts' steps and their table changes
  (`Acp/Repl/Chat.lean`);
- `replKeysChecks`: the minor mode `agent-chat`, the code blocks and the
  tool call on a row read from a REPL buffer's folds
  (`Acp/Repl/Keys.lean`);
- `replServiceChecks`: the service `acp-repl` written in Lean, its
  requests' codec, its waits over a completer the check records, and the
  job port's package contract on the stepped runner
  (`Acp/Repl/Service.lean`).

The service over the real crate, with `agents-api`'s contract, is the
linked test's (`AcpTest/Linked.lean`).
-/

/-- Every check of the test driver, in the order they run. -/
def AcpTest.checks : List AcpTest.Check :=
  AcpTest.codecChecks ++ AcpTest.serviceChecks ++ AcpTest.diffChecks ++ AcpTest.stateChecks ++
    AcpTest.agentSettingsChecks ++
    AcpTest.settingsMenuChecks ++
    AcpTest.launcherChecks ++
    AcpTest.defaultViewChecks ++
    AcpTest.generatedChecks ++
    AcpTest.navigateChecks ++
    AcpTest.referencesChecks ++
    AcpTest.openUrlChecks ++
    AcpTest.claudeCodeChecks ++
    AcpTest.permissionPolicyChecks ++
    AcpTest.queueChecks ++
    AcpTest.auditChecks ++
    AcpTest.outboxChecks ++
    AcpTest.listChecks ++
    AcpTest.liveRowChecks ++
    AcpTest.visitChecks ++
    AcpTest.previewChecks ++
    AcpTest.everyChecks ++
    AcpTest.replMapChecks ++
    AcpTest.replChatChecks ++
    AcpTest.replKeysChecks ++
    AcpTest.replStateChecks ++
    AcpTest.replPermitChecks ++
    AcpTest.replRenderChecks ++
    AcpTest.replServiceChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← AcpTest.failures AcpTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"acp-test: {AcpTest.checks.length} checks passed"
    return 0
  else
    return 1
