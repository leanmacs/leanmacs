import Acp.ClaudeCode
import Acp.Conversation
import Acp.Permissions
import Acp.Table
import AcpTest.Check
import AcpTest.Support.View
import AgentsApiTest.Fake
import BuffersApiTest.Fake
import Editor.Api
import Editor.File.Model
import Editor.Folds
import Editor.InputScheme.Test
import Editor.Jumps
import Editor.Links
import Editor.Markdown.View
import Editor.Marks
import Editor.Process.Model
import Editor.SyntaxTree.Model
import Editor.Test.Ex
import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import Editor.Test.Markdown
import Editor.Test.Minibuffer
import Editor.Test.Workspace
import FilesApiTest.Fake
import ReplApiTest.OpenFake
import TransientApiTest.Fake

/-!
# Linked tests' support: the stepped stage of a conversation

What the linked checks of `Acp/Conversation.lean` and `Acp/Permissions.lean`
share (`AcpTest/Linked/Acp/Conversation.lean`,
`AcpTest/Linked/Acp/Permissions.lean`): a host stepped on the check's thread
over a stepped stage whose service `agents` is `agents-api`'s fake and whose
agent's child is the stage's process fake, paused for ever
(`withConversation`); the packages it is handed (`stagePackages`), the
check's own package among them (`probePackage`); and the helpers a check
types, steps and reads the scene with.

The stage's host is handed the core's test kit's ex line, minibuffer and
attach stand-in (a buffer that takes in a file gets the workspace at
`/work/example`), `files-api`'s fake, `buffers-api`'s fake (whose
`close-buffer` runs the hook `BuffersApi.Closing`), then the packages the
root hands in, `acp`'s, with its crate's service dropped (a stepped
stage's package services are its fakes), then the core's links and folds
modes and their commands (`Links.setup`, `Folds.setup`, as the default set's
`link-commands` and `fold-commands` register them), so `TAB`, `RET` and
`M-n` in a conversation are what the default set binds, then `repl-api`'s
open fake (`ReplApiTest.OpenFake`), which takes the open requests
`agent-start` and resume make and the REPL's commands acp's aliases run, in
place of the REPL (repl-mode phase 6), unless a check hands no REPL, as a
set without one, then a check's own extra packages,
then the check's own package (`probePackage`). It imports no implementation
package.

A conversation's transcript (`conversationLines`) is its mirror's in acp's
store, described by the chosen view (`test-probe-mirror`, `mirrorRich`):
the open fake draws nothing in the REPL buffer.

No job of the stage pauses between batches: the open fake's session job
and acp's pump each take the next batch as soon as one is posted, so a
check steps to apply a batch and moves no clock for it. The pause between
a REPL session's posts is the REPL's (`Repl.batchPause`, `repl`'s own
checks), which this stage does not run (repl-mode phase 7).

The file fake's model (`files`) holds the workspace's marker, `notes.txt`,
the file the scripted edit touches, `src/v.rs`, which the reference
checks' message and output name, and the marker of a worktree at
`/work/example-wt`, which the launcher's checks open as a second workspace
of the project with an attach of their own.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- The workspace's root. -/
def root : String :=
  "/work/example"

/-- The file each check opens: a marker of the workspace. -/
def opened : String :=
  "/work/example/lakefile.lean"

/-- The prompt each check types. -/
def promptText : String :=
  "Read notes.txt."

/-- The agent's child, as the stage's process fake runs it: exactly the
command the session job starts, paused for ever, as an agent lives until it
is ended. -/
def agentChild : Process.StreamScript :=
  { command := Acp.claudeCode.command root, steps := #[.pause 1000000000] }

/-- The name of the check's command that says, in the echo area, the
focused buffer's foldable ranges: `folds: [<key> <start>-<stop>
<folded|shown>, …]`. -/
def foldsProbe : String :=
  "test-probe-folds"

/-- The name of the check's command that says, in the echo area, what the
focused view shows and its cursor's row: `place: <file path, or buffer
name> <row>`. -/
def placeProbe : String :=
  "test-probe-place"

/-- The name of the check's command that says, in the echo area, the last
entry of the focused window's jump list, the name of the buffer it is held
in and the row its marker is on: `jumps: <buffer name>@<row>`, a file's
`jumps: <path>@<row>`, or `jumps: none`. -/
def jumpsProbe : String :=
  "test-probe-jumps"

/-- The path of the file the scripted edit touches, in the file fake's
model. -/
def notes : String :=
  "/work/example/notes.txt"

/-- The text of `notes` in the file fake's model. -/
def notesText : String :=
  "alpha\nbeta\ngamma\ndelta\n"

/-- The name of the check's command that says, in the echo area, what the
focused buffer's conversation holds. -/
def probeName : String :=
  "test-probe"

/-- The name of the check's command that says, in the echo area, the
number of every conversation in acp's store, and the stores beside it
(`probePackage`). -/
def storeName : String :=
  "test-store"

/-- The name of the check's command that gives the focused buffer a
workspace on another machine, where commands cannot run. -/
def toReachable : String :=
  "test-to-reachable"

/-- The workspace `test-to-reachable` gives: a pod's `/app`, which a command
would reach through `kube`. -/
def reachable : Location :=
  .reachable "kube" "pod" "/app"

/-- The name of the check's command that puts the focused view's cursor on
the first row of a request in the permission queue the view shows: the
words name its conversation and its ticket. -/
def cursorToRequest : String :=
  "test-cursor-to-request"

/-- The name of the check's command that says, in the echo area, the text
of the conversation its words name, as acp's store holds it, whatever view
shows it: each row, ` | ` between two. -/
def conversationProbe : String :=
  "test-probe-conversation"

/-- The name of the check's command that says, in the echo area, the text
of the mirror conversation of the focused buffer, or of the newest
conversation when the focused buffer is none's, as the chosen view renders
it: each row, ` | ` between two. -/
def mirrorProbe : String :=
  "test-probe-mirror"

/-- The name of the check's command that says, in the echo area, what the
open fake took: each request's backend, context's root, resume, tag,
name, first input, visit and opener, and each order, by buffer. -/
def openFakeProbe : String :=
  "test-probe-open-fake"

/-- The name of the check's command that says, in the echo area, the agent's
settings the conversation its words name keeps, in order
(`settingsLine`). -/
def settingsProbe : String :=
  "test-probe-settings"

/-- A setting's kind as a word. -/
def kindWord : AgentsApi.SettingKind → String
  | .model => "model"
  | .effort => "effort"
  | .mode => "mode"
  | .other => "other"

/-- The settings a conversation keeps, as `test-probe-settings` says them:
`settings:`, then each setting as `id=value[kind]`, a space between two. -/
def settingsLine (settings : Array AgentsApi.Setting) : String :=
  " ".intercalate
    ("settings:" ::
      settings.toList.map fun setting => s!"{setting.id}={setting.value}[{kindWord setting.kind}]")

/-- The name of the check's command that says, in the echo area, whether
the focused buffer is read-only, or, with words, the buffer they name. -/
def readOnlyProbe : String :=
  "test-read-only"

/-- The name of the check's command that shows the buffer of the
conversation its words name in the focused view. -/
def showConversation : String :=
  "test-show-conversation"

/-- The name of the check's command that says, in the echo area, each
record of the focused buffer's project's agent table, as acp's project
store holds it. -/
def tableName : String :=
  "test-table"

/-- The name of the check's command that renames the agent its first word
names to the rest of its words, as a rename command would
(`Acp.Table.change` with `Change.renamed`). -/
def renameName : String :=
  "test-rename"

/-- The name of the check's command that archives the agent its words name,
as an archive command would (`Acp.Table.change` with `Change.archived`). -/
def archiveName : String :=
  "test-archive"

/-- The name of the check's command that says, in the echo area, the facts
the agents list reads of each record of the focused buffer's project's
agent table (`factsLine`). -/
def factsName : String :=
  "test-facts"

/-- The name of the check's command that puts the focused view's cursor on
the first row of the agent its words name, in the focused agents list. -/
def cursorToAgent : String :=
  "test-cursor-to-agent"

/-- The name of the check's command that says, in the echo area, whether
the focused buffer is the REPL buffer of the conversation its words name,
or of the focused buffer's with none: `shown: conversation <n>, its REPL
buffer`, or `shown: none`. -/
def shownProbe : String :=
  "test-probe-shown"

/-- The name of the check's command that says, in the echo area, the name
of the buffer each tiled and docked window shows, in the frame's order, the
focused one marked: `windows: <name>, <name>[focused], …`. -/
def windowsProbe : String :=
  "test-probe-windows"

/-- The name of the check's command that closes every tiled and docked
window but the focused one, so a check starts from one window. -/
def closeOthers : String :=
  "test-close-others"

/-- The name of the check's command that says, in the echo area, the
focused buffer's text revision: `revision: <n>`. -/
def revisionProbe : String :=
  "test-probe-revision"

/-- The name of the check's command that puts the focused view's cursor at
the start of the row its words name. -/
def cursorToRow : String :=
  "test-cursor-to-row"

/-- The name of the check's command that says, in the echo area, the
focused view's cursor row: `cursor: <row>`. -/
def cursorProbe : String :=
  "test-probe-cursor"

/-- The name of the check's command that says, in the echo area, the byte
the focused view's cursor's head is at: `head: <offset>`. -/
def headProbe : String :=
  "test-probe-head"

/-- The name of the check's command that says, in the echo area, the
unnamed register (`Register.unnamedName`): `register: <linewise|charwise>
<its text>`, each line feed written ` | `, or `register: none`. -/
def registerProbe : String :=
  "test-probe-register"

/-- The name of the check's command that moves the focused view one step
back through its window's jump list (`Jumps.move view (-1)`), the core
call the Vim scheme's `C-o` (`jump-backward`) makes; the test scheme binds
no jump key. -/
def jumpBackName : String :=
  "test-jump-back"

/-- The name of the check's command that says, in the echo area, the label
of the open prompt: `prompt: <label>`, or `prompt: none`. -/
def promptProbe : String :=
  "test-probe-prompt"

/-- The name of the check's command that says, in the echo area, the label
of the open prompt and the text its minibuffer holds, such as a prefilled
answer: `prompt-text: <label>[<text>]`, or `prompt-text: none`. -/
def promptTextProbe : String :=
  "test-probe-prompt-text"

/-- The name of the check's command that says, in the echo area, the texts
of the fields `acp`'s mode-line segment `agent-settings` gives for the
focused buffer: `mode-line: [<text>, …]`. -/
def modeLineProbe : String :=
  "test-probe-mode-line"

/-- The name of the check's command that says, in the echo area, the open
prompt's label and its candidates, each `text=label`:
`candidates: <label> [<text>=<label>, …]`, or `candidates: none`. -/
def candidatesProbe : String :=
  "test-probe-candidates"

/-- The name of the check's command that says, in the echo area, the open
prompt's label and its candidates' texts, each with its annotation:
`candidates: <label> [<text> (<annotation>), …]`, or `candidates: none`
with no prompt open. -/
def annotatedProbe : String :=
  "test-probe-annotated"

/-- The name of the check's command that says, in the echo area, the
transient open under `transient-api`'s fake (`transientLine`). -/
def transientProbe : String :=
  "test-probe-transient"

/-- The transient `opened` as `test-probe-transient` says it:
`transient: <name> [<key> <description>=<shown>, …]`, `<shown>` the words
of the row's value (`Infix.label?`), the value itself when none names it,
or the row's placeholder while it is unset, and ` (inactive)` after a row
that does not apply (`Transient.infixApplies`); `transient: none` when none
is open. -/
def transientLine : Option TransientApiTest.Opened → String
  | none => "transient: none"
  | some opened =>
    let t := opened.transient
    let rows :=
      t.infixes.toList.zipIdx.map fun (declared, index) =>
        let shown :=
          match opened.chosen.value? t index with
          | some value => (declared.label? value).getD value
          | none => declared.placeholder.getD ""
        let inactive := if t.infixApplies opened.chosen index then "" else " (inactive)"
        s!"{declared.key} {declared.description}={shown}{inactive}"
    s!"transient: {opened.name} [{", ".intercalate rows}]"

/-- The path of the file a conversation's references name besides `notes`,
in the file fake's model. -/
def sourcePath : String :=
  "/work/example/src/v.rs"

/-- The text of `sourcePath` in the file fake's model: five lines. -/
def sourceText : String :=
  "one\ntwo\nthree\nfour\nfive\n"

/-- A record as `test-table` says it:
`<id>|<sessionId>|<name>|<agent>|<root>|<attention>|<activity>|<ended>`, with
`-` for none, the attention's word and the activity `nothing`, `unknown`
or the titles in flight. -/
def recordLine (record : AgentRecord) : String :=
  let attention :=
    match record.attention with
    | .waiting => "waiting"
    | .finished => "finished"
    | .working => "working"
    | .idle => "idle"
  let activity :=
    match record.activity with
    | .unknown => "unknown"
    | .items work => if work.isEmpty then "nothing" else ",".intercalate (work.toList.map (·.title))
  let root := ((record.location.root?).map (·.toString)).getD record.location.describe
  "|".intercalate
    [toString record.id, record.sessionId.getD "-", record.name, record.agent, root, attention,
      activity, record.ended.getD "-"]

/-- A record as `test-facts` says it: `<id>|<name>|<user's name>|archived
<bool>`, with `-` for no user's name. -/
def factsLine (record : AgentRecord) : String :=
  s!"{record.id}|{record.name}|{record.userName.getD "-"}|archived {record.archived}"

/-- The words of a command's text argument, split at spaces. -/
def wordsOf (call : Call) : List String :=
  match call.arguments with
  | .str text :: _ => (text.splitOn " ").filter fun (word : String) => !word.isEmpty
  | _ => []

/-- The text of `conversation` as `view` describes it, each item's
description handed its prompts and messages as plain lines, as the old
buffer's whole render was with no rendered Markdown: the header, an empty
row, then each item, each terminated (`ConversationView.terminated`). What
the transcript probes read, the open fake drawing nothing in the REPL
buffer (the module docs). -/
def mirrorRich (view : ConversationView) (conversation : Acp.Conversation) : RichText :=
  Id.run do
    let plain (text : String) := ConversationView.lines #[text]
    let mut rich :=
      (ConversationView.terminated (view.header conversation.header)).append
        (ConversationView.lines #[""])
    for item in conversation.items do
      let shown :=
        match item with
        | .prompt text _ => view.prompt text (plain text)
        | .message _ text => view.message text (plain text)
        | .userMessage _ text => view.prompt text (plain text)
        | .toolCall call =>
          view.toolCall call
            { limit := if conversation.whole.contains call.id then none else some view.outputLines
              root := conversation.location.root? }
        | .permission ticket _ call options state => view.permission ticket call options state
        | .turnEnded turn stopReason => view.turnEnded turn stopReason
        | .note text => view.note text
      rich := rich.append (ConversationView.terminated shown)
    return rich

/-- The check's own package: `test-probe-folds`, which says the focused
buffer's foldable ranges, each with its key, its range and whether it is
folded; `test-probe-place`, which says the focused view's file, or its
buffer's name, and its cursor's row; `test-probe-jumps`, which says the
focused window's jump list's last entry, its buffer's name and the row its
marker is on now (`Marks.offsetOf`); `test-probe-shown [n]`, which says
whether the focused buffer is the REPL buffer of the conversation `n`, or
of the focused buffer's; `test-probe-windows`, which says the buffer each
tiled and docked window shows, in the frame's order, the focused one
marked; `test-close-others`, which closes every other tiled and docked
window; `test-probe-revision`, which says the focused
buffer's text revision; `test-cursor-to-row <row>` and
`test-probe-cursor`, which place the focused view's cursor on a row and
say its row; `test-probe-head`, which says the byte its cursor's head is
at; `test-probe-register`, which says the unnamed register, line-wise or
not, and its text; `test-cursor-to-request <conversation> <ticket>`,
which reads the focused queue's entries from acp's store and the
request's row from its render (`Acp.Permissions.rowOf`), and places the
cursor there; `test-probe`, which says the pending tickets, the turn in
flight, whether the buffer is read-only and the ids of the tool calls the
conversation keeps shown whole (`Conversation.whole`); an ex name for
acp's `agent-show-output`, which acp gives none since a span runs it, so
a check types it with any id or none; `test-probe-conversation <n>` and
`test-probe-mirror`, which say the text of the conversation `n`, or of the
focused buffer's mirror or the newest, as acp's store holds it
(`mirrorRich`), so a check reads a conversation that no view shows and
tells two conversations of one header apart; `test-probe-open-fake`,
which says what the open fake took; `test-probe-settings <n>`, which says
the agent's settings the conversation `n` keeps (`settingsLine`);
`test-show-conversation <n>`, which shows the buffer of the conversation
`n` in the focused view; `test-read-only [name]`, which says whether the
focused buffer, or the buffer of that name, is read-only; `test-store`, which says the number of every
conversation in the store, of every queue buffer in acp's queue store, of
every agents list in its list store, the id of every agent whose stall
watchdog is armed and the number of every agents list with a filter in its
filter store, then the number of every agents list with its preview on
(`Acp.Table.previewStore`) and the number of the preview's buffer held
(`Acp.Table.previewBufferStore`); `test-table`, which says each record of the focused
buffer's project's agent table (`recordLine`); `test-facts`, which says
the facts the agents list reads of each of those records (`factsLine`);
`test-rename <id> <name>` and `test-archive <id>`, which rename and
archive an agent through `Acp.Table.change` directly, which phase 2's
restart check keeps; `test-cursor-to-agent <id>`, which places the cursor
on the agent's first row of the focused agents list, as it is drawn with
its own filter (`Acp.Table.listed?`, `Acp.Table.rowOf`);
`test-to-reachable`, which gives the focused buffer a workspace where
commands cannot run; `test-jump-back`, which moves the focused view one
step back through its jump list (`Jumps.move view (-1)`), the core call
the Vim scheme's `C-o` (evil's `jump-backward`) makes, since the test
scheme binds no jump key; `test-probe-prompt`, which says the open
prompt's label; `test-probe-prompt-text`, which says the open prompt's
label and the text its minibuffer holds; `test-probe-candidates`, which
says the open prompt's label and its candidates, each `text=label`;
`test-probe-annotated`, which says the open prompt's label and its
candidates, each `text (annotation)`; `test-probe-mode-line`, which says the texts of the fields `acp`'s segment
`agent-settings` gives for the focused buffer; and
`test-probe-transient`, which says the transient open under
`transient-api`'s fake, each row's key, description and what it shows, an
inactive row marked (`transientLine`). -/
def probePackage : Package :=
  { name := "acp-test"
    setup := do
      commandWith cursorToRequest fun call => do
          let some [conversation, ticket] := (wordsOf call).mapM String.toNat? | return
          let some (project, entries) ← Acp.Permissions.queueOf? call.target.window.buffer | return
          let view ← Acp.Conversation.chosenView
          let some row := Acp.Permissions.rowOf view project entries conversation ticket | return
          let offset ← call.target.buffer.text.offsetOf ⟨row, 0⟩
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToRequest cursorToRequest (takes := .text)
      commandWith conversationProbe fun call => do
          let some [number] := (wordsOf call).mapM String.toNat? | message "conversation: none"
          let some conversation ←
            Acp.Conversation.conversation? number | message "conversation: none"
          let text := AcpTest.textRows (mirrorRich (← Acp.Conversation.chosenView) conversation)
          message s!"conversation: {" | ".intercalate text.toList}"
      exCommand conversationProbe conversationProbe (takes := .text)
      commandWith mirrorProbe fun call => do
          let shown ← Acp.Conversation.ofBuffer? call.target.window.buffer
          let newest := (← Acp.Conversation.conversations).back?
          let some conversation := shown.orElse fun _ => newest | message "mirror: none"
          let text := AcpTest.textRows (mirrorRich (← Acp.Conversation.chosenView) conversation)
          message s!"mirror: {" | ".intercalate text.toList}"
      commandWith openFakeProbe fun _ => do
          let requests :=
            (← ReplApiTest.OpenFake.requests).toList.map fun request =>
              let root :=
                match request.context with
                | .workspace root | .directory root => root
                | .editor => "editor"
              s!"{request.backend} {root} {request.resume} {request.tag} {request.name} {request.input} {request.visit} {request.opener}"
          let orders :=
            (← ReplApiTest.OpenFake.orders).toList.map fun (buffer, order) =>
              s!"{buffer}:{repr order}"
          message
              s!"open-fake: requests [{"; ".intercalate requests}] orders [{"; ".intercalate orders}]"
      commandWith settingsProbe fun call => do
          let some [number] := (wordsOf call).mapM String.toNat? | message "settings: none"
          let some conversation ← Acp.Conversation.conversation? number | message "settings: none"
          message (settingsLine conversation.settings)
      exCommand settingsProbe settingsProbe (takes := .text)
      commandWith showConversation fun call => do
          let some [number] := (wordsOf call).mapM String.toNat? | return
          let some conversation ← Acp.Conversation.conversation? number | return
          let some index := conversation.buffer | return
          discard <| call.target.window.id.show ⟨index⟩
      exCommand showConversation showConversation (takes := .text)
      commandWith readOnlyProbe fun call => do
          let state ← editorState
          let named := " ".intercalate (wordsOf call)
          let buffer? :=
            if named.isEmpty then state.buffer? call.target.window.buffer
            else state.buffers.findSome? fun buffer? => buffer?.filter (·.name == named)
          message s!"read-only {buffer?.any (·.readOnly)}"
      exCommand readOnlyProbe readOnlyProbe (takes := .text)
      commandWith foldsProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "folds: none"
          let folds :=
            buffer.folds.toList.map fun fold =>
              s!"{fold.key} {fold.start}-{fold.stop} {if fold.folded then "folded" else "shown"}"
          message s!"folds: [{", ".intercalate folds}]"
      commandWith placeProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "place: none"
          let shown := (buffer.file.map (·.path.toString)).getD buffer.name
          let row ← Acp.Generated.cursorRow call.target.window.id call.target.buffer.text
          message s!"place: {shown} {(row.map toString).getD "none"}"
      commandWith jumpsProbe fun call => do
          let some window := (← editorState).window? call.target.window.id
            | message "jumps: none"
          match window.jumps.list.entries.back? with
          | some (.held buffer marker) =>
            let offset ← Marks.offsetOf marker
            let point ← marker.text.pointOf offset
            let name := (((← editorState).buffer? buffer).map (·.name)).getD "?"
            message s!"jumps: {name}@{point.row}"
          | some (.file path row _) =>
            message s!"jumps: {path}@{row}"
          | none =>
            message "jumps: none"
      commandWith shownProbe fun call => do
          let number? ←
            match (wordsOf call).mapM String.toNat? with
            | some [number] =>
              pure (some number)
            | _ =>
              pure ((← Acp.Conversation.ofBuffer? call.target.window.buffer).map (·.number))
          let some number := number? | message "shown: none"
          match ← Acp.Conversation.conversation? number with
          | some conversation =>
            if
                conversation.repl.isSome &&
                  conversation.buffer == some call.target.window.buffer.index then
              message s!"shown: conversation {number}, its REPL buffer"
            else
              message "shown: none"
          | none =>
            message "shown: none"
      exCommand shownProbe shownProbe (takes := .text)
      commandWith windowsProbe fun _ => do
          let state ← editorState
          let names :=
            state.frame.all.toList.map fun view =>
              let name := ((state.target? view).map (·.buffer.name)).getD "?"
              if view == state.frame.focused then s!"{name}[focused]" else name
          message s!"windows: {", ".intercalate names}"
      commandWith closeOthers fun _ => do
          let state ← editorState
          for view in state.frame.all do
            if view != state.frame.focused then
              discard <| view.close
      commandWith revisionProbe fun call => do
          message s!"revision: {← call.target.buffer.text.revision}"
      commandWith cursorToRow fun call => do
          let some [row] := (wordsOf call).mapM String.toNat? | return
          let offset ← call.target.buffer.text.offsetOf ⟨row, 0⟩
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToRow cursorToRow (takes := .text)
      commandWith cursorProbe fun call => do
          let row ← Acp.Generated.cursorRow call.target.window.id call.target.buffer.text
          message s!"cursor: {(row.map toString).getD "none"}"
      commandWith headProbe fun call => do
          let head ← Links.headOf call
          message s!"head: {(head.map toString).getD "none"}"
      commandWith registerProbe fun _ => do
          match (← editorState).register? Register.unnamedName with
          | some register =>
            message
                s!"register: {if register.linewise then "linewise" else "charwise"} {" | ".intercalate (register.text.splitOn "\n")}"
          | none =>
            message "register: none"
      commandWith probeName fun call => do
          let some conversation ←
            Acp.Conversation.ofBuffer? call.target.window.buffer | message "probe: none"
          let readOnly := ((← editorState).buffer? call.target.window.buffer).any (·.readOnly)
          message
              s!"probe: pending {conversation.pending.toList}, turn {conversation.turn}, read-only {readOnly}, whole {conversation.whole.toList}"
      exCommand Acp.Conversation.showOutputName Acp.Conversation.showOutputName (takes := .text)
      commandWith storeName fun _ => do
          message
              s!"store: {((← Acp.Conversation.conversations).map (·.number)).toList}, queues {(← Acp.Permissions.queueBuffers).toList}, lists {(← Acp.Table.listBuffers).toList}, armed {(← Acp.Table.armedIds).toList}, filters {((← editorState).workspaces.getUnscoped Acp.Table.filterStore).toList.map (·.1)}, previews {((← editorState).workspaces.getUnscoped Acp.Table.previewStore).toList.map (·.1)}, preview-buffer {(← editorState).workspaces.getUnscoped Acp.Table.previewBufferStore}"
      commandWith tableName fun call => do
          let some (_, project) := (← editorState).workspaceOf? call.target.window.buffer
            | message "table: none"
          let held ← Acp.Table.records project.identity
          message s!"table: {" ; ".intercalate (held.toList.map recordLine)}"
      commandWith factsName fun call => do
          let some (_, project) := (← editorState).workspaceOf? call.target.window.buffer
            | message "facts: none"
          let held ← Acp.Table.records project.identity
          message s!"facts: {" ; ".intercalate (held.toList.map factsLine)}"
      commandWith renameName fun call => do
          let id :: words := wordsOf call | return
          let some id := id.toNat? | return
          Acp.Table.change id #[.renamed (" ".intercalate words)]
      exCommand renameName renameName (takes := .text)
      commandWith archiveName fun call => do
          let some [id] := (wordsOf call).mapM String.toNat? | return
          Acp.Table.change id #[.archived]
      exCommand archiveName archiveName (takes := .text)
      commandWith cursorToAgent fun call => do
          let some [id] := (wordsOf call).mapM String.toNat? | return
          let some (_, map) ← Acp.Table.listed? call.target.window.buffer | return
          let some row := Acp.Table.rowOf map id | return
          let offset ← call.target.buffer.text.offsetOf ⟨row, 0⟩
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToAgent cursorToAgent (takes := .text)
      commandWith toReachable fun call => do
          discard <| Workspace.register reachable "git@example.invalid:o/r.git"
          Workspace.setBufferWorkspace call.target.window.buffer reachable
      commandWith jumpBackName fun call => discard <| Jumps.move call.target.window.id (-1)
      commandWith promptProbe fun _ => do
          let label := ((← editorState).prompt.map (·.label)).getD "none"
          message s!"prompt: {label}"
      commandWith promptTextProbe fun _ => do
          let state ← editorState
          let some asked := state.prompt | message "prompt-text: none"
          let some minibuffer := state.target? asked.view | message "prompt-text: none"
          let text := minibuffer.buffer.text
          message s!"prompt-text: {asked.label}[{← text.slice 0 (← text.byteLength)}]"
      commandWith candidatesProbe fun _ => do
          let some asked := (← editorState).prompt | message "candidates: none"
          let shown :=
            asked.candidates.all.toList.map fun candidate =>
              s!"{candidate.text}={candidate.label.getD candidate.text}"
          message s!"candidates: {asked.label} [{", ".intercalate shown}]"
      commandWith annotatedProbe fun _ => do
          let some asked := (← editorState).prompt | message "candidates: none"
          let shown :=
            asked.candidates.all.toList.map fun candidate =>
              s!"{candidate.text} ({candidate.annotation.getD "-"})"
          message s!"candidates: {asked.label} [{", ".intercalate shown}]"
      commandWith transientProbe fun _ => do
          message
              (transientLine ((← editorState).workspaces.getUnscoped TransientApiTest.fakeStore))
      commandWith modeLineProbe fun call => do
          let fields := Acp.Conversation.Settings.segment.fields { buffer := call.target.buffer }
          message s!"mode-line: [{", ".intercalate (fields.toList.map (·.text))}]" }

/-- The links mode and its commands as a package, its `setup` the core's
`Links.setup`, as the default set's `link-commands` registers it. -/
def linksPackage : Package :=
  { name := "test-links", setup := Links.setup }

/-- The folds mode and its command as a package, its `setup` the core's
`Folds.setup`, as the default set's `fold-commands` registers it. -/
def foldsPackage : Package :=
  { name := "test-folds", setup := Folds.setup }

/-- The packages a stage's host is handed (the module docs): the links and
folds packages after `packages`, then `repl`, then `extra`; `attach` stands
in for the workspace's attach, the attach stand-in at `/work/example`
unless a check gives another, and `repl` for the REPL, the open fake
unless a check gives another, or none, as a set with no REPL. -/
def stagePackages (packages : Array Package) (extra : Array Package := #[])
    (attach : Package := attachPackage (Workspace.Found.ofMarker root))
    (repl : Array Package := #[ReplApiTest.OpenFake.package]) : Array Package :=
  #[exLinePackage, Minibuffer.package, FilesApiTest.fake, BuffersApiTest.fake, attach] ++
    packages.map (fun package => { package with services := #[] }) ++
    #[linksPackage, foldsPackage] ++
    repl ++
    extra ++
    #[probePackage]

/-- The root of a linked worktree of the workspace's repository, which the
launcher's checks open as a second workspace of the project. -/
def worktreeRoot : String :=
  "/work/example-wt"

/-- The worktree's marker, which the launcher's checks open. -/
def worktreeMarker : String :=
  "/work/example-wt/lakefile.lean"

/-- The file fake's model: `/work/example` holding an empty
`lakefile.lean`, `notes.txt` holding `notesText` and `src/v.rs` holding
`sourceText`, and the worktree `/work/example-wt` holding an empty
`lakefile.lean`. -/
def files : FileModel :=
  (((((({} : FileModel).withDirectory "/").withDirectory "/work").withDirectory root |>.withFile
                    opened .empty).withFile
                notes notesText.toUTF8 |>.withDirectory
              "/work/example/src").withFile
          sourcePath sourceText.toUTF8 |>.withDirectory
        worktreeRoot).withFile
    worktreeMarker .empty

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with the config `config`, handed `stagePackages
packages extra`, whose service `agents` is a fake over `script` and whose
agent's child is `agentChild`. With `state`, the host has that state
directory, its session journal the recording fake
(`Stage.recordingJournal`), and the file fake's model holds the directory,
so nothing real is written. With `markdown`, the stage's syntax tree is the
fake syntax service (`Stage.fakeSyntaxService`) over the model with the
test grammars and the core's Markdown fixtures' canned answers of a text
parsed once (`Editor.Test.Markdown.canned`), so a prompt or a message of a
fixture's text renders as the core renders it; without it the stage's
default, the real binding, registers no Markdown grammar, and every parse
is refused. `check` is handed the session, the fake and the stage's
fakes. `attach` stands in for the workspace's attach, and `children` are
the scripts the process fake runs, `agentChild` alone unless a check
gives others, `model` the file fake's model, `files` unless a check
gives another, `repl` the REPL's packages (`stagePackages`), and
`config` the config files the stage's source holds in memory
(`memorySource`), none unless a check gives some. -/
def withConversation (context : HostContext) (packages : Array Package) (script : Fake.Script)
    (check : Session → Fake → Stage.Fakes → IO Bool) (state : Option System.FilePath := none)
    (extra : Array Package := #[]) (markdown : Bool := false)
    (attach : Package := attachPackage (Workspace.Found.ofMarker root))
    (children : Array Process.StreamScript := #[agentChild]) (model : FileModel := files)
    (repl : Array Package := #[ReplApiTest.OpenFake.package])
    (config : List (String × String) := []) : IO Bool := do
  let fake ← Fake.new script
  let stage ←
    Stage.new context context.elaborator (memorySource config)
        { packages := stagePackages packages extra attach repl }
  let model := (state.map model.withDirectory).getD model
  let stage ← stage.stepped model { streams := children } (packageFakes := #[fake.packageFake])
  let stage ←
    if markdown then
      pure
          (←
              stage.fakeSyntaxService (model :=
                  { SyntaxTreeModel.withTestGrammars with once := Editor.Test.Markdown.canned })).1
    else
      pure stage
  let stage ←
    match state with
    | some directory =>
      pure (← stage.recordingJournal directory).1
    | none =>
      pure stage
  let some fakes := stage.fakes | return false
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake fakes

/-- Types `line` on the kit's ex line: the command `ex` asks, `line` is
committed into the minibuffer and the accept key pressed. Sends the
requests and waits for nothing. -/
def sendEx (session : Session) (line : String) : IO Unit := do
  session.send (.run ExLine.name)
  session.commit line
  for key in acceptKeys do
    session.press key

/-- Types `line` on the kit's ex line, drains the host's queue, and steps
the session to rest. -/
def exStepped (session : Session) (line : String) : IO Bool := do
  sendEx session line
  unless ← session.handled do
    return false
  session.step
  return true

/-- The text a quoted string of a scene line holds, from the quote at its
start to the one that ends it, and what follows; none when it is no quoted
string. -/
partial def unquote? (chars : List Char) (done : String := "") : Option (String × List Char) :=
  match chars with
  | '"' :: rest => some (done, rest)
  | '\\' :: 'n' :: rest => unquote? rest (done.push '\n')
  | '\\' :: 't' :: rest => unquote? rest (done.push '\t')
  | '\\' :: 'r' :: rest => unquote? rest (done.push '\r')
  | '\\' :: c :: rest => unquote? rest (done.push c)
  | c :: rest => unquote? rest (done.push c)
  | [] => none

/-- The text the scene shows in a view of a buffer, a line a row: the first
view whose text starts with `start`. -/
def bufferLines (session : Session) (start : String) : IO (Array String) := do
  for line in ← session.sceneLines do
    if line.startsWith "view " then
      match (line.splitOn ": \"").drop 1 with
      | [] =>
        pure ()
      | parts =>
        if let some (text, _) := unquote? (": \"".intercalate parts).toList then
          if text.startsWith start then
            return ((text.splitOn "\n").toArray.popWhile (·.isEmpty))
  return #[]

/-- The transcript of the focused buffer's conversation, a line a row: its
mirror in acp's store, as the chosen view renders it (`test-probe-mirror`,
the module docs), or the newest conversation's when the focused buffer is
none's. -/
def conversationLines (session : Session) : IO (Array String) := do
  session.ask [.run mirrorProbe]
  let said ← session.echo
  let some (text, _) := unquote? (said.toList.drop 1) | return #[]
  match text.dropPrefix? "mirror: " with
  | some rows =>
    return (rows.toString.splitOn " | ").toArray
  | none =>
    return #[]

/-- Opens the marker file, starts a session and steps to rest: the session
open and its job parked on `next`. -/
def started (session : Session) : IO Bool := do
  session.ask [.reload]
  session.ask [.open opened]
  session.step
  exStepped session Acp.Conversation.startName

/-- The check's thread's requests, as the fake logged them. -/
def onThread (fake : Fake) : IO Bool := do
  let thread ← IO.getTID
  return (← fake.log).all (·.2.2 == thread)

/-- Whether the trace of the fake's session replays on the protocol's model
with no violation. -/
def replays (fake : Fake) : IO Bool := do
  return (Protocol.replay (← fake.trace)).toOption.isSome

/-- Stops the session (`agent-stop`) and steps to rest, so the check leaves
no job running. -/
def stopped (session : Session) : IO Bool :=
  exStepped session Acp.Conversation.stopName

/-- The echo area's text after `test-probe`. -/
def probe (session : Session) : IO String := do
  session.ask [.run probeName]
  session.echo

/-- Every piece of the stage's fakes' work that can run, run, and no host
queue drained: whether any ran. -/
def stepFakes (fakes : Stage.Fakes) : IO Bool := do
  let mut ran := false
  while ← fakes.stepWork do
    ran := true
  return ran

/-- The order the session's requests carried, as a check reads the fake's
log. -/
def ordersOf (fake : Fake) : IO (Array Order) := do
  return (← fake.log).filterMap fun (request, _, _) =>
      match request with
      | .send _ order => some order
      | _ => none

/-- Whether the echo area's text `echo` says `text`. -/
def says (echo text : String) : Bool :=
  (echo.splitOn text).length > 1

/-- Types `line` on the kit's ex line, steps the session to rest, and returns
what the echo area then says. -/
def echoAfter (session : Session) (line : String) : IO String := do
  unless ← exStepped session line do
    return "the ex line was not handled"
  session.echo

/-- The bytes of `rows`, each with its line feed: where the row after them
starts. -/
def bytesOf (rows : Array String) : Nat :=
  rows.foldl (fun total row => total + row.utf8ByteSize + 1) 0

/-- Presses the keys the test scheme puts `role` on, and steps the session
to rest. -/
def pressRole (session : Session) (role : Role) : IO Unit := do
  for key in (TestScheme.scheme.roleKey role).getD [] do
    session.press key
  discard <| session.handled
  session.step

/-- Presses the test scheme's localleader in force (its leader, `C-c`) and
then the keys `suffix` names, and steps the session to rest. -/
def pressLocal (session : Session) (suffix : String) : IO Unit := do
  let keys :=
    Key.expand { leader := TestScheme.leader } TestScheme.localLeader ++
      (Key.parse suffix).toOption.getD []
  for key in keys do
    session.press key
  discard <| session.handled
  session.step

/-- Steps the session to rest, and steps again: a batch the first step's
work posted is applied by the second. No clock moves: no job of the stage
pauses between batches (the module docs). -/
def settledAfter (session : Session) : IO Unit := do
  session.step
  session.step

/-- The echo area's text after `test-probe-windows`: the buffer each tiled
and docked window shows, the focused one marked. -/
def windowsOf (session : Session) : IO String := do
  session.ask [.run windowsProbe]
  session.echo

/-- The echo area's text after `test-store`. -/
def storeProbe (session : Session) : IO String := do
  session.ask [.run storeName]
  session.echo

end AcpTest.Linked
