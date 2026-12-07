import Acp.ClaudeCode
import Acp.Conversation
import Acp.Generated.Follow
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
store, rendered by the chosen view (`test-probe-mirror`): the open fake
draws nothing in the REPL buffer. The file fake's model (`files`) holds the
workspace's marker, `notes.txt`, the file the scripted edit touches,
`src/v.rs`, which the reference checks' message and output name, and the
marker of a worktree at `/work/example-wt`, which the launcher's checks
open as a second workspace of the project with an attach of their own.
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

/-- The name of the check's command that puts the focused view's cursor on
the first row of the tool call its words name, `call-edit-1` with none. -/
def cursorToCall : String :=
  "test-cursor-to-call"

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

/-- The name of the check's command that says, in the echo area, what acp's
extents record says the conversation its words name shows, or the focused
buffer's with none: `shown: conversation <n>, wrote [<i>, …], header
<bool>, items <k>`; for a chat's mirror (repl-mode phase 6) whose REPL
buffer is the focused one, `shown: conversation <n>, its REPL buffer`;
otherwise `shown: none`. -/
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

/-- The name of the check's command that says, in the echo area, the edits
of the focused buffer's text since the revision its words name, each its
old span and its new: `changes: [<old start>-<old stop>><new start>-<new
stop>, …]`. -/
def changesProbe : String :=
  "test-probe-changes"

/-- The name of the check's command that says, in the echo area, the
focused buffer's text revision: `revision: <n>`. -/
def revisionProbe : String :=
  "test-probe-revision"

/-- The name of the check's command that puts the focused view's cursor at
the start of the row its words name; for `end`, of the transcript's last
line, the row before the input region's marker in a conversation buffer
(the last row in any other); for `input`, at the text's end, the input
region's; for `input <n>`, `n` bytes into the region; for `marker`, on the
marker's last byte, one before the region. -/
def cursorToRow : String :=
  "test-cursor-to-row"

/-- The name of the check's command that says, in the echo area, the
focused view's scroll: `scroll: top <row>:<column>, rows <k>, end shown
<true|false>, cursor <row>`. `top` is its scroll anchor's point, `k` the
number of rows the view shows from it, `end shown` whether the
transcript's last row, the row that holds its last byte, is one of them
(`Acp.Generated.Follow.shown` of their starts), and `cursor` its cursor's
row; `scroll: not laid out` for a view that is not. -/
def scrollProbe : String :=
  "test-probe-scroll"

/-- The name of the check's command that places the focused view's scroll
anchor at the start of the row its words name, or, for `marker`, at the
input region's marker's start (`Target.scrollTo`), its cursor left where
it is. -/
def scrollTo : String :=
  "test-scroll-to"

/-- The name of the check's command that says, in the echo area, the
focused buffer's input region: `input: from <generated part's end>, length
<text's byte length>, text <the region, `regionText`>, head <bytes into the
region, or before <bytes before it>>, parts <k>`, `k` the count of the
buffer's spans, links, folds, stops and indents that reach past the
region's start. -/
def inputProbe : String :=
  "test-probe-input"

/-- The name of the check's command that replaces the bytes of the focused
buffer's text its first two words name with the rest of its words, joined
by spaces, through the text port, as a command's edit: so the core's
read-only guard looks at it (`Editor/Command/Dispatch.lean`). -/
def editName : String :=
  "test-edit"

/-- The name of the check's command that drops the extents record of the
focused buffer's conversation, so its next redraw writes it whole. -/
def dropShownName : String :=
  "test-drop-shown"

/-- The name of the check's command that says, in the echo area, the
focused view's cursor row: `cursor: <row>`. -/
def cursorProbe : String :=
  "test-probe-cursor"

/-- The name of the check's command that says, in the echo area, the byte
the focused view's cursor's head is at: `head: <offset>`. -/
def headProbe : String :=
  "test-probe-head"

/-- The name of the check's command that sets the focused view's selection
to one range, from the byte its first word names, the anchor, to the byte
its second names, the head, its shape kept: what `v` and a motion leave
under the Vim scheme, which the stage does not run. -/
def selectName : String :=
  "test-select"

/-- The name of the check's command that says, in the echo area, the
focused view's selection's primary range and the text between its ends,
the head's byte included, as a yank of a visual selection takes it:
`selection: <anchor>-<head> [<text>]`, each line feed written ` | `, or
`selection: none`. -/
def selectionProbe : String :=
  "test-probe-selection"

/-- The name of the check's command that says, in the echo area, the
unnamed register (`Register.unnamedName`): `register: <linewise|charwise>
<its text>`, each line feed written ` | `, or `register: none`. -/
def registerProbe : String :=
  "test-probe-register"

/-- The name of the check's command that says, in the echo area, the
focused buffer's spans, links and folds, each `<start>-<stop>`:
`parts: spans [...], links [...], folds [...]`; with a face's name for its
words, the spans of that face alone. -/
def partsProbe : String :=
  "test-probe-parts"

/-- An input region's text as `test-probe-input` says it: in brackets, each
line feed written ` | `. -/
def regionText (region : String) : String :=
  s!"[{" | ".intercalate (region.splitOn "\n")}]"

/-- Ranges as a probe says them: `<start>-<stop>`, `, ` between two. -/
def rangesText (ranges : Array (Nat × Nat)) : String :=
  s!"[{", ".intercalate (ranges.toList.map fun (start, stop) => s!"{start}-{stop}")}]"

/-- The name of the check's command that says, in the echo area, how many
block renders the document kept for the item its second word names, of the
conversation its first names, has had (`Doc.rendered`): `rendered: <k>`,
or `rendered: none` when its buffer keeps none. -/
def renderedProbe : String :=
  "test-probe-rendered"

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

/-- The name of the check's command that says, in the echo area, whether
the buffer's parts over the extent of the item its second word names, of
the conversation its first names, are exactly the document its buffer
keeps for it, as the view is handed it (`Rendered.described`: lowered,
its URLs guarded), its fold keys scoped by the item
and moved to the item's first byte (`Redraw.Shown.starts`); then the
item's link targets and its count of stops: `item-parts: <bool>, links
[<target>, …], stops <k>`, or `item-parts: none`. -/
def itemPartsProbe : String :=
  "test-probe-item-parts"

/-- A link's target as a probe says it: `url <url>`, `location <path>`, or
`command <name> <first string argument>`. -/
def targetText : LinkTarget → String
  | .url url => s!"url {url}"
  | .location path _ _ => s!"location {path}"
  | .command invocation =>
    match invocation.arguments with
    | .str first :: _ => s!"command {invocation.command} {first}"
    | _ => s!"command {invocation.command}"
  | _ => "other"

/-- The parts of `rich` that lie in the bytes `start` to `stop`, the text
left out. -/
def partsWithin (rich : RichText) (start stop : Nat) : RichText :=
  let within (first last : Nat) : Bool := start ≤ first && last ≤ stop
  { spans := rich.spans.filter fun span => within span.start span.stop
    stops := rich.stops.filter fun at_ => start ≤ at_.offset && at_.offset < stop
    links := rich.links.filter fun link => within link.start link.stop
    folds := rich.folds.filter fun fold => within fold.start fold.stop
    indents := rich.indents.filter fun indent => within indent.start indent.stop }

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

/-- The conversation, its buffer and the item index the words of `call`
name: `<conversation> <index>`. -/
def itemOf? (call : Call) : EditorM (Option (Acp.Conversation × BufferId × Nat)) := do
  let some [number, index] := (wordsOf call).mapM String.toNat? | return none
  let some conversation ← Acp.Conversation.conversation? number | return none
  let some buffer := conversation.buffer | return none
  return some (conversation, ⟨buffer⟩, index)

/-- The rendered Markdown the buffer of `conversation` keeps for it
(`Acp.Conversation.Rendered.kept`), or none when it has no buffer. -/
def keptOf (conversation : Acp.Conversation) : EditorM Acp.Conversation.Rendered := do
  match conversation.buffer with
  | some index =>
    Acp.Conversation.Rendered.kept ⟨index⟩ conversation
  | none =>
    return Acp.Conversation.Rendered.none

/-- What `test-probe-item-parts` says of the item at `index` of
`conversation`, shown in the buffer `id` (`itemPartsProbe`). -/
def itemPartsText (conversation : Acp.Conversation) (id : BufferId) (index : Nat) :
    EditorM String := do
  let some shown ← Acp.Conversation.shown? conversation.number | return "item-parts: none"
  let some start := shown.starts[index]? | return "item-parts: none"
  let some extent := shown.items[index]? | return "item-parts: none"
  let some doc ← id.document? (Acp.Conversation.itemKey index) | return "item-parts: none"
  let some buffer := (← editorState).buffer? id | return "item-parts: none"
  let held : RichText :=
    { spans := buffer.spans, stops := buffer.stops, links := buffer.links, folds := buffer.folds
      indents := buffer.indents }
  let within := partsWithin held start (start + extent.bytes)
  let expected :=
    {
      (ConversationView.scope (Acp.Conversation.itemKey index)
            (Acp.Conversation.Rendered.described doc)).shift
        start with
      text := "" }
  let targets := within.links.toList.map (targetText ·.target)
  return s!"item-parts: {within == expected}, links [{", ".intercalate targets}], stops {within.stops.size}"

/-- The check's own package: `test-cursor-to-call [id]`, which reads the
conversation from acp's store and the row of the call `id`, `call-edit-1`
with none, from the map of rows `agent-follow-call` reads
(`Acp.Conversation.Redraw.rowMapFor`: the extents
record of its buffer, or its render when the record is missing or
stale), and places the cursor there
as compile places its followers; `test-probe-folds`, which says the
focused buffer's foldable ranges, each with its key, its range and whether
it is folded; `test-probe-place`, which says the focused view's file, or
its buffer's name, and its cursor's row; `test-probe-jumps`, which says
the focused window's jump list's last entry, its buffer's name and the row
its marker is on now (`Marks.offsetOf`); `test-probe-shown [n]`, which says the
extents record of the conversation `n`, or the focused buffer's;
`test-probe-windows`, which says the buffer each tiled and docked window
shows, in the frame's order, the focused one marked; `test-close-others`,
which closes every other tiled and docked window;
`test-probe-revision` and `test-probe-changes <revision>`, which say the
focused buffer's text revision and its edits since a revision;
`test-cursor-to-row <row|end|input [n]|marker>` and `test-probe-cursor`,
which place the focused view's cursor on a row, the transcript's last line,
into the input region or on the marker's last byte, and say its row;
`test-probe-scroll` and `test-scroll-to <row|marker>`, which say the focused
view's scroll anchor, how many rows it shows and whether the transcript's
last row is among them, and place the anchor on a row or at the marker's
start, the cursor left as it is; `test-probe-head`, which
says the byte its cursor's head is at; `test-select <anchor> <head>` and
`test-probe-selection`, which set the focused view's selection to one
range and say its ends and the text between them, the head's byte
included; `test-probe-register`, which says
the unnamed register, line-wise or not, and its text; `test-probe-parts [face]`,
which says the focused buffer's spans, or those of one face, links and
folds; `test-probe-rendered <n> <index>`, which says how many block
renders the document kept for an item of the conversation `n` has had;
`test-probe-item-parts <n> <index>`, which says whether the buffer's parts
over that item's extent are its kept document's, scoped and moved to its
place, with its link targets and its count of stops; `test-cursor-to-request <conversation> <ticket>`, which reads
the focused queue's entries from acp's store and the request's row from its
render (`Acp.Permissions.rowOf`), and places the cursor there likewise;
`test-probe`, which says the pending tickets, the turn in flight,
whether the buffer is read-only and the ids of the tool calls the
conversation keeps shown whole (`Conversation.whole`); an ex name for
acp's `agent-show-output`, which acp gives none since a span runs it, so a
check types it with any id or none; `test-probe-conversation <n>`, which says
the text of the conversation `n` as acp's store holds it, so a check reads a
conversation that no view shows and tells two conversations of one header
apart; `test-probe-settings <n>`, which says the agent's settings the
conversation `n` keeps (`settingsLine`); `test-show-conversation <n>`, which shows the buffer of the conversation
`n` in the focused view; `test-read-only [name]`, which says whether the
focused buffer, or the buffer of that name, is read-only; `test-store`, which says the number of every conversation in the
store, of every queue buffer in acp's queue store, of every agents list in its list
store, the id of every agent whose stall watchdog is armed and the number of
every agents list with a filter in its filter store, then the number of
every agents list with its preview on (`Acp.Table.previewStore`) and the
number of the preview's buffer held (`Acp.Table.previewBufferStore`);
`test-table`, which says each record of the focused buffer's project's agent
table (`recordLine`); `test-facts`, which says the facts the agents list
reads of each of those records (`factsLine`); `test-rename <id> <name>` and
`test-archive <id>`, which rename and archive an agent through
`Acp.Table.change` directly, which phase 2's restart check keeps; `test-cursor-to-agent <id>`, which places the cursor on the
agent's first row of the focused agents list, as it is drawn with its
own filter (`Acp.Table.listed?`, `Acp.Table.rowOf`); and
`test-to-reachable`, which gives the focused buffer a workspace
where commands cannot run; `test-jump-back`, which moves the focused view
one step back through its jump list (`Jumps.move view (-1)`), the core
call the Vim scheme's `C-o` (evil's `jump-backward`) makes, since the test
scheme binds no jump key; `test-probe-prompt`, which says the open
prompt's label; `test-probe-prompt-text`, which says the open prompt's
label and the text its minibuffer holds; `test-probe-candidates`, which says the open prompt's label
and its candidates, each `text=label`; `test-probe-annotated`, which says
the open prompt's label and its candidates, each `text (annotation)`;
`test-probe-mode-line`, which says
the texts of the fields `acp`'s segment `agent-settings` gives for the
focused buffer; `test-probe-transient`, which says the transient open
under `transient-api`'s fake, each row's key, description and what it
shows, an inactive row marked (`transientLine`); `test-probe-input`, which
says the focused buffer's input
region, where the cursor's head is against it and how many parts reach
into it; `test-edit <start> <stop> <text>`, which replaces a range of the
focused buffer's text as a command's edit, so the core's read-only guard
looks at it; and `test-drop-shown`, which drops the focused conversation's
extents record, so its next redraw is whole. -/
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
          let text :=
            AcpTest.textRows
              (Acp.Conversation.render (← Acp.Conversation.chosenView) (← keptOf conversation)
                  conversation).1
          message s!"conversation: {" | ".intercalate text.toList}"
      exCommand conversationProbe conversationProbe (takes := .text)
      commandWith mirrorProbe fun call => do
          let shown ← Acp.Conversation.ofBuffer? call.target.window.buffer
          let newest := (← Acp.Conversation.conversations).back?
          let some conversation := shown.orElse fun _ => newest | message "mirror: none"
          let text :=
            AcpTest.textRows
              (Acp.Conversation.render (← Acp.Conversation.chosenView) (← keptOf conversation)
                  conversation).1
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
      commandWith cursorToCall fun call => do
          let some conversation ← Acp.Conversation.ofBuffer? call.target.window.buffer | return
          let id :=
            match wordsOf call with
            | [id] => id
            | _ => "call-edit-1"
          let view ← Acp.Conversation.chosenView
          let map :=
            Acp.Conversation.Redraw.rowMapFor view (← keptOf conversation) conversation
              (← Acp.Conversation.shown? conversation.number)
          let some row := map.findIdx? (· == some id) | return
          let offset ← call.target.buffer.text.offsetOf ⟨row, 0⟩
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToCall cursorToCall (takes := .text)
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
          let some shown ← Acp.Conversation.shown? number |
            -- A chat's conversation is a mirror: its buffer is the REPL's,
            -- and nothing of the old renderer is kept for it.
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
          message
              s!"shown: conversation {number}, wrote {shown.wrote.toList}, header {shown.wroteHeader}, items {shown.items.size}"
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
      commandWith changesProbe fun call => do
          let some [revision] := (wordsOf call).mapM String.toNat? | message "changes: none"
          let patch ← call.target.buffer.text.changesSince revision
          let edits :=
            patch.edits.toList.map fun edit =>
              s!"{edit.old.start}-{edit.old.stop}>{edit.new.start}-{edit.new.stop}"
          message s!"changes: [{", ".intercalate edits}]"
      exCommand changesProbe changesProbe (takes := .text)
      commandWith cursorToRow fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let offset ←
            match wordsOf call with
            | ["end"] =>
              let (count, _) ←
                Acp.Generated.followedLines id text Acp.Conversation.Input.markerBytes
              text.offsetOf ⟨count - 1, 0⟩
            | ["input"] =>
              text.byteLength
            | ["input", bytes] =>
              pure ((← id.generatedEnd text) + bytes.toNat?.getD 0)
            | ["marker"] =>
              pure ((← id.generatedEnd text) - 1)
            | [word] =>
              text.offsetOf ⟨word.toNat?.getD 0, 0⟩
            | _ =>
              return
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToRow cursorToRow (takes := .text)
      commandWith scrollProbe fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let (_, transcriptEnd) ←
            Acp.Generated.followedLines id text Acp.Conversation.Input.markerBytes
          let last := (transcriptEnd.getD (← text.byteLength)) - 1
          let anchor ← call.target.anchor
          let top ← text.pointOf anchor.offset
          let row ← Acp.Generated.cursorRow call.target.window.id text
          let said ←
            call.target.onArea fun area => do
                let rows ← area.rows anchor.offset
                let lastStart ← area.rowStart last
                let shown := Acp.Generated.Follow.shown (rows.map (·.start)) lastStart
                return s!"scroll: top {top.row}:{top.column}, rows {rows.size}, end shown {shown}, cursor {(row.map toString).getD "none"}"
          message (said.getD "scroll: not laid out")
      commandWith scrollTo fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let offset ←
            match wordsOf call with
            | ["marker"] =>
              pure ((← id.generatedEnd text) - Acp.Conversation.Input.markerBytes)
            | [word] =>
              text.offsetOf ⟨word.toNat?.getD 0, 0⟩
            | _ =>
              return
          call.target.scrollTo offset
      exCommand scrollTo scrollTo (takes := .text)
      commandWith inputProbe fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let some buffer := (← editorState).buffer? id | message "input: none"
          let start ← id.generatedEnd text
          let length ← text.byteLength
          let region ← text.slice start length
          let head ←
            match ← Links.headOf call with
            | some head =>
              pure (if start ≤ head then s!"{head - start}" else s!"before {start - head}")
            | none =>
              pure "none"
          let past (stop : Nat) : Bool := start < stop
          let parts :=
            (buffer.spans.filter (past ·.stop)).size + (buffer.links.filter (past ·.stop)).size +
              (buffer.folds.filter (past ·.stop)).size +
              (buffer.stops.filter (start ≤ ·.offset)).size +
              (buffer.indents.filter (past ·.stop)).size
          message
              s!"input: from {start}, length {length}, text {regionText region}, head {head}, parts {parts}"
      commandWith editName fun call => do
          let start :: stop :: rest := wordsOf call | return
          let some start := start.toNat? | return
          let some stop := stop.toNat? | return
          call.target.buffer.text.replaceRange start stop (" ".intercalate rest)
      exCommand editName editName (takes := .text)
      commandWith dropShownName fun call => do
          let some conversation ← Acp.Conversation.ofBuffer? call.target.window.buffer | return
          Acp.Conversation.dropShown conversation.number
      commandWith cursorProbe fun call => do
          let row ← Acp.Generated.cursorRow call.target.window.id call.target.buffer.text
          message s!"cursor: {(row.map toString).getD "none"}"
      commandWith headProbe fun call => do
          let head ← Links.headOf call
          message s!"head: {(head.map toString).getD "none"}"
      commandWith selectName fun call => do
          let some [anchor, head] := (wordsOf call).mapM String.toNat? | return
          let view := call.target.window.id
          if let .ok selection← view.selection then
            discard <|
                view.select
                  { selection with
                    ranges := #[⟨anchor, head⟩], primary := 0 }
      exCommand selectName selectName (takes := .text)
      commandWith selectionProbe fun call => do
          let text := call.target.buffer.text
          let .ok selection ← call.target.window.id.selection | message "selection: none"
          let some range := selection.ranges[selection.primary]? | message "selection: none"
          let stop := min (← text.byteLength) (max range.anchor range.head + 1)
          let covered ← text.slice (min range.anchor range.head) stop
          message
              s!"selection: {range.anchor}-{range.head} [{" | ".intercalate (covered.splitOn "\n")}]"
      commandWith registerProbe fun _ => do
          match (← editorState).register? Register.unnamedName with
          | some register =>
            message
                s!"register: {if register.linewise then "linewise" else "charwise"} {" | ".intercalate (register.text.splitOn "\n")}"
          | none =>
            message "register: none"
      commandWith partsProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "parts: none"
          let spans : Array Decoration :=
            match wordsOf call with
            | [face] => buffer.spans.filter fun (span : Decoration) => span.face == ⟨face⟩
            | _ => buffer.spans
          message
              s!"parts: spans {rangesText (spans.map fun span => (span.start, span.stop))}, links {rangesText (buffer.links.map fun link => (link.start, link.stop))}, folds {rangesText (buffer.folds.map fun fold => (fold.start, fold.stop))}"
      exCommand partsProbe partsProbe (takes := .text)
      commandWith renderedProbe fun call => do
          let some (_, id, index) ← itemOf? call | message "rendered: none"
          match ← id.document? (Acp.Conversation.itemKey index) with
          | some doc =>
            message s!"rendered: {doc.rendered}"
          | none =>
            message "rendered: none"
      exCommand renderedProbe renderedProbe (takes := .text)
      commandWith itemPartsProbe fun call => do
          let some (conversation, id, index) ← itemOf? call | message "item-parts: none"
          message (← itemPartsText conversation id index)
      exCommand itemPartsProbe itemPartsProbe (takes := .text)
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

/-- The rows of `lines` before the last that starts with the input region's
marker, and the rows from it on; all of `lines` and none when no row
starts with it. -/
def splitAtMarker (lines : Array String) : Array String × Array String :=
  let marker := Acp.Conversation.Input.marker.text
  let rows := (List.range lines.size).filter fun row => (lines[row]?.getD "").startsWith marker
  match rows.getLast? with
  | some row => (lines.extract 0 row, lines.extract row lines.size)
  | none => (lines, #[])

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

/-- The input area the scene shows in a view of the conversation buffer, a
line a row: the marker's row, the region's first, then the region's
others. -/
def inputLines (session : Session) : IO (Array String) := do
  return (splitAtMarker (← bufferLines session s!"{Acp.defaultAgent} in ")).2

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

/-- The ranges `test-probe-parts` says the focused buffer's links cover, as
it says them in `echo`. -/
def linkRanges (echo : String) : Array (Nat × Nat) :=
  match echo.splitOn "links [" with
  | _ :: rest :: _ =>
    let inside := (rest.splitOn "]").headD ""
    ((inside.splitOn ", ").filterMap fun range =>
        match range.splitOn "-" with
        | [start, stop] => do
          return (← start.toNat?, ← stop.toNat?)
        | _ => none).toArray
  | _ => #[]

/-- Steps the session to rest, moves the clock a pause, and steps again. -/
def settledAfter (session : Session) : IO Unit := do
  session.step
  session.clock.advance Acp.Conversation.batchPause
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
