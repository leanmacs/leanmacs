import Acp.Conversation.Diff
import Acp.Conversation.References
import AgentsApi.View

/-!
# The default view of a conversation

How `acp` shows each item of a conversation (`Acp.Conversation.defaultView`),
registered at `agents-api`'s extension point `AgentsApi.ConversationView`
under its default name, which config replaces by registering a view of that
name, built from this one with a field changed if it likes
(`{ Acp.Conversation.defaultView with toolCall := … }`). A prompt and a
message are their rendered Markdown, the description the reader hands the
field (`AgentsApi/View.lean`): prose in the prose face, fences in the
monospace face with their language's highlighting, tables aligned by
stops and links followable. The header's fields and a turn's end are drawn
in faces of their own, the core's vocabulary's (`Editor/Face/Vocabulary.lean`):
`agent.header.agent` (`agentFace`), `agent.header.root` (`rootFace`),
`agent.header.title` (`titleFace`), `agent.header.mode` (`modeFace`) and
`agent.header.usage` (`usageFace`), each over its value alone, and
`agent.turn-marker` (`turnFace`) over a turn's end's row. A tool call and a
permission request have the parts their entries below say. Every other
field is plain text, built from its lines (`ConversationView.lines`), with
no faces, links or folds, so a field config replaces may add them over its
own text. Markdown faces stay out of tool output, which is never rendered
as Markdown (the reader hands only prompts and messages their rendered
Markdown), and out of the input region after the transcript, which no view
draws: it is never handed to the rendered-markdown view, the core places
no part in a buffer's editable tail, and the region's marker
(`Input.marker`, `Acp/Conversation/Input.lean`) has one span that stops
at the region. The lines are:

- **The header**: `<agent> in <root>`, `title: <title>` (`(untitled)`
  before the agent sets one), `name: <name>` when the user named the
  session at its start, `item: <label>` when a package started the
  session on an item, `mode: <name> (<id>)`, the id alone when no
  offered mode names it and `-` before the agent reports one, and
  `usage: <used> of <size>`, with `, <amount> <currency>` when the agent
  says what it cost, `-` before it reports any.
- **A prompt**: `> ` and its rendered Markdown. **A message**: its
  rendered Markdown. A plain one-paragraph text renders to its own bytes,
  and a text whose parse was refused is handed in as its plain text.
- **A tool call** (`toolCallRich`): `[-] <kind>: <title> (<status>)
  <first location>`, and then each item of its content, indented by two
  spaces: its text, or a diff as its path and then the change
  (`Acp/Conversation/Diff.lean`), indented by two more. Its parts:
  - **a fold** over all its rows, keyed `tool call` (`toolCallKey`, which
    the reader scopes by its item), declared folded, whose placeholder is
    the summary row as `[+] …` (`callRow call true`). Folding and unfolding
    it is the core's `fold-toggle`, which never touches the text;
  - **the tool-output face** (`agent.tool-output`, `toolOutputFace`, the
    monospace family) over every row after the summary, to the call's end;
  - **a text longer than the limit** the reader hands shows its first lines
    up to it (lines as `linesOf` splits them: a last line feed ends the
    last line), then the row `  (<k> more lines)` (`(1 more line)` for
    one), a link over that row to `agent-show-output <id>`
    (`showOutputName`), which has the reader show the call whole;
  - **a diff is shown whole**, its path in `diff.header`
    (`diffHeaderFace`), each removed line from its `- ` in `diff.removed`
    (`removedFace`) and each added line from its `+ ` in `diff.added`
    (`addedFace`), drawn over the tool-output span; its context and the
    no-line-feed row in none;
  - **its location** (`callTarget`): the summary row's place text is a
    link to the file of the first location, on its line (read from 1; a
    location with no line, or line 0, is the file's first row), when its
    path is absolute, and no link otherwise. The target is a location the
    editor visits, never a URL, so no path the agent sent reaches the
    system opener. A folded call's placeholder holds no link (the core
    hides links under a shown fold), so the mode's `activate` follows the
    same target (`agent-follow-call`, `followCallName`);
  - **its output's references** (agent-chat-interface phase 6): each shown
    row of a text of its output links the references the core's rule
    finds in it (`References.outputLinks`, `Acp/Conversation/References.lean`):
    a `path:line[:column]`, alone or starting a grep line's
    `path:line:text`, is a location, a relative path resolved against the
    root the reader hands (`ToolCallShown.root`) and unlinked with none;
    a bare `http(s)://` URL is the guarded `agent-open-url` command, which
    asks before it opens. The summary row keeps its absolute-only place
    link, and a diff's rows, the hidden-lines row and a queued request's
    lines link nothing of their text.
- **A permission request** (`permissionRich`): `? permission <ticket>:
  <title> [<option names>]`, followed by ` (withdrawn)`, ` (answered
  <option name>)` or ` (closed)` once it is. While it is pending each
  option's name is a link that runs `agent-answer` (`answerName`) with the
  item's own ticket and the option's id, each one argument: the command
  the user types, so the span answers only its own request, through the
  same checks.
- **The end of a turn**: `-- turn <n>: <stop reason>`. **A note**:
  `-- <text>`.
- **A listed session**, as a project's agents list shows it, one row of
  cells (`listedCells`), in no face: its id; its name (`AgentRecord.name`),
  then ` · <label>` when a package started it on an item; its agent; its
  workspace (`workspaceWords`), the branch checked out there or the last
  segment of its root, never the root; how long since it last did
  something (`ageWords`), `-` when that is not known (after a restart, or
  before the list read the clock), `now` under a minute, then `<m>m`,
  `<h>h` or `<d>d`, rounded down; and what it wants (`wantsWords`), by its
  attention: waiting, `? <title>` of its first pending request (`?
  permission` when no title is known); finished, its last line; working,
  its activity, `<k> in flight (<title>, …)`, `nothing in flight` or
  `activity unknown`; idle, nothing while it runs, and `ended: <reason>`
  or `not running` when it does not.
- **A user's message** replayed from a loaded session's history is shown
  as a prompt is.
- **A queued request**, as the queue of a project's pending requests lists
  it: `? <agent> in <root>, conversation <n>, ticket <t>: <title>`, then
  `  input: <raw input>` (`(none)` when the agent sent none), each item of
  the call's content as an unfolded call shows it, a text whole, so a diff
  is its path and its change, and `  options: <id> (<name>), …`. It is
  plain text, with no faces or links.
-/

namespace Acp.Conversation

open AgentsApi
open Editor (RichText FaceName LinkTarget)

/-- The name of the command that answers a permission request, which a
pending request's option spans run. -/
def answerName : String :=
  "agent-answer"

/-- The name of the command that shows a tool call's output whole, which a
hidden-lines row's span runs. -/
def showOutputName : String :=
  "agent-show-output"

/-- The name of the command that follows the location of the tool call on
the cursor's row, the conversation mode's `activate`. -/
def followCallName : String :=
  "agent-follow-call"

/-- The key of a tool call's fold, before the reader scopes it by its item. -/
def toolCallKey : String :=
  "tool call"

/-- The face of an unfolded tool call's content. -/
def toolOutputFace : FaceName :=
  ⟨"agent.tool-output"⟩

/-- The face of the path a tool call's diff changes. -/
def diffHeaderFace : FaceName :=
  ⟨"diff.header"⟩

/-- The face of a line a tool call's diff adds. -/
def addedFace : FaceName :=
  ⟨"diff.added"⟩

/-- The face of a line a tool call's diff removes. -/
def removedFace : FaceName :=
  ⟨"diff.removed"⟩

/-- The face of the agent's name in the header. -/
def agentFace : FaceName :=
  ⟨"agent.header.agent"⟩

/-- The face of the workspace root in the header. -/
def rootFace : FaceName :=
  ⟨"agent.header.root"⟩

/-- The face of the session's title in the header. -/
def titleFace : FaceName :=
  ⟨"agent.header.title"⟩

/-- The face of the session's mode in the header. -/
def modeFace : FaceName :=
  ⟨"agent.header.mode"⟩

/-- The face of the session's usage in the header. -/
def usageFace : FaceName :=
  ⟨"agent.header.usage"⟩

/-- The face of a turn's end. -/
def turnFace : FaceName :=
  ⟨"agent.turn-marker"⟩

/-- `text` under one span of `face` over all of it. -/
def faced (face : FaceName) (text : String) : RichText :=
  { text, spans := #[{ start := 0, stop := text.utf8ByteSize, face }] }

/-- Plain `text`, with no parts. -/
def plain (text : String) : RichText :=
  { text }

/-- One row of `parts`, joined, ended by a line feed. -/
def row (parts : Array RichText) : RichText :=
  (parts.foldl RichText.append {}).append (plain "\n")

/-- The header's mode line's value: the mode's name and id, its id alone
when no offered mode names it, or `-` before the agent reports one. -/
def modeText (header : Header) : String :=
  match header.mode with
  | none => "-"
  | some id =>
    match header.modes.find? (·.id == id) with
    | some mode => s!"{mode.name} ({id})"
    | none => id

/-- A session's usage in words: `<used> of <size>`, then `, <amount>
<currency>` when the agent gives a cost. The one wording of usage: the
header's usage line (`usageText`) and a REPL session's status field
`usage` (`Acp.Repl.fields`) both say it. -/
def usageWords (usage : Usage) : String :=
  let cost :=
    match usage.cost with
    | some (amount, currency) => s!", {amount} {currency}"
    | none => ""
  s!"{usage.used} of {usage.size}{cost}"

/-- The header's usage line's value (`usageWords`), or `-` before the agent
reports any. -/
def usageText (header : Header) : String :=
  (header.usage.map usageWords).getD "-"

/-- A location as the folded row shows it: its path, and its line when the
agent gave one. -/
def placeText (place : String × Option Nat) : String :=
  match place.2 with
  | some line => s!"{place.1}:{line}"
  | none => place.1

/-- A tool call's summary row, folded or not: the one source of both, so
folding a call changes only its mark. It ends with the place text of the
call's first location, when it has one. -/
def callRow (call : ToolCall) (folded : Bool) : String :=
  let mark := if folded then "[+]" else "[-]"
  let place :=
    match call.locations[0]? with
    | some place => s!" {placeText place}"
    | none => ""
  s!"{mark} {call.kind}: {call.title} ({call.status}){place}"

/-- The rows of a text of a tool call's output: its lines as `linesOf`
splits them, so a last line feed ends the last line and starts no empty
one. -/
def outputRows (words : String) : Array String :=
  (linesOf words).map (·.1)

/-- One content item of an unfolded call, all of it, indented by two
spaces. -/
def contentLines : ToolContent → Array String
  | .text words => (outputRows words).map ("  " ++ ·)
  | .diff path old new => #[s!"  {path}"] ++ (diffLines old new).map ("    " ++ ·)

/-- `text` under one link to `target` over all of it. -/
def linked (target : LinkTarget) (text : String) : RichText :=
  { text, links := #[{ start := 0, stop := text.utf8ByteSize, target }] }

/-- The row that says how many lines of a text of `call`'s output are
hidden, a link that shows the call whole. -/
def hiddenRow (call : ToolCall) (hidden : Nat) : RichText :=
  let words := if hidden == 1 then "1 more line" else s!"{hidden} more lines"
  row
    #[linked (.command { command := showOutputName, arguments := [.str call.id] }) s!"  ({words})"]

/-- A text of `call`'s output, its rows indented by two spaces: its first
`shown.limit` lines and then the hidden-lines row when it has more, or all
of them with no limit (the module docs). -/
def textRows (shown : ToolCallShown) (call : ToolCall) (words : String) : RichText :=
  let rows := outputRows words
  let kept := (shown.limit.map rows.take).getD rows
  let body :=
    kept.foldl
      (fun rich line =>
        let text := "  " ++ line
        rich.append { text := text ++ "\n", links := References.outputLinks shown.root text })
      {}
  if kept.size < rows.size then body.append (hiddenRow call (rows.size - kept.size)) else body

/-- A diff of `path` from `old` to `new`, whole: its path indented by two
spaces in the header face, then each row of the change indented by four,
a removed or an added line in its face from its mark (the module docs). -/
def diffRich (path : String) (old : Option String) (new : String) : RichText :=
  let header := row #[plain "  ", faced diffHeaderFace path]
  (diffRows old new).foldl
    (fun rich (diff : DiffRow) =>
      let marked :=
        match diff.mark with
        | .removed => faced removedFace diff.written
        | .added => faced addedFace diff.written
        | .context | .noLineFeed => plain diff.written
      rich.append (row #[plain "    ", marked]))
    header

/-- One content item of an unfolded call, as `shown` says (the module docs). -/
def contentRich (shown : ToolCallShown) (call : ToolCall) : ToolContent → RichText
  | .text words => textRows shown call words
  | .diff path old new => diffRich path old new

/-- What following a tool call's location visits: the file of its first
location, on its line (from 1; no line or line 0 is the first row), when
the path is absolute, and none otherwise (the module docs). -/
def callTarget (call : ToolCall) : Option LinkTarget :=
  match call.locations[0]? with
  | some (path, line) =>
    let file : System.FilePath := path
    if file.isAbsolute then some (.location file ((line.getD 1) - 1) 0) else none
  | none => none

/-- A tool call's unfolded summary row, `callRow call false`, its place
text, which ends it, a link to `callTarget` when it has one. -/
def summaryRich (call : ToolCall) : RichText :=
  let text := callRow call false
  match call.locations[0]?, callTarget call with
  | some place, some target =>
    let stop := text.utf8ByteSize
    row #[{ text, links := #[{ start := stop - (placeText place).utf8ByteSize, stop, target }] }]
  | _, _ => row #[plain text]

/-- A tool call as the default view shows it, as `shown` says (the module
docs): its summary row, its content under the tool-output face, and one
fold over all of it whose placeholder is the folded summary row. -/
def toolCallRich (call : ToolCall) (shown : ToolCallShown) : RichText :=
  let content := call.content.foldl (fun rich item => rich.append (contentRich shown call item)) {}
  let size := content.text.utf8ByteSize
  let output :=
    if size == 0 then content
    else
      { content with
        spans := #[{ start := 0, stop := size, face := toolOutputFace }] ++ content.spans }
  let whole := (summaryRich call).append output
  { whole with
    folds :=
      #[{ start := 0, stop := whole.text.utf8ByteSize, key := toolCallKey
          text := callRow call true, folded := true }] }

/-- What follows a permission request's options once it is no longer
pending. -/
def permissionSuffix (options : Array PermissionOption) : PermissionState → String
  | .pending => ""
  | .withdrawn => " (withdrawn)"
  | .closed => " (closed)"
  | .answered optionId =>
    let chosen :=
      (options.find? fun (option : PermissionOption) => option.id == optionId).map
        PermissionOption.name
    s!" (answered {chosen.getD optionId})"

/-- A permission request's row. -/
def permissionRow (ticket : Nat) (call : ToolCall) (options : Array PermissionOption)
    (state : PermissionState) : String :=
  let names := ", ".intercalate (options.toList.map (·.name))
  s!"? permission {ticket}: {call.title} [{names}]{permissionSuffix options state}"

/-- A permission request's row, each option's name a link that answers the
request with it while it is pending (the module docs). -/
def permissionRich (ticket : Nat) (call : ToolCall) (options : Array PermissionOption)
    (state : PermissionState) : RichText :=
  let name (option : PermissionOption) : RichText :=
    match state with
    | .pending =>
      linked (.command { command := answerName, arguments := [.nat ticket, .str option.id] })
        option.name
    | _ => plain option.name
  let names :=
    (options.mapIdx fun index option =>
          (if index == 0 then {} else plain ", ").append (name option)).foldl
      RichText.append {}
  row
    #[plain s!"? permission {ticket}: {call.title} [", names,
      plain s!"]{permissionSuffix options state}"]

/-- A queued permission request's lines (the module docs). -/
def queuedLines (conversation : Nat) (request : PermissionRequest) : Array String :=
  let input := if request.call.rawInput.isEmpty then "(none)" else request.call.rawInput
  let options :=
    ", ".intercalate (request.options.toList.map fun option => s!"{option.id} ({option.name})")
  #[s!"? {request.agent} in {request.root}, conversation {conversation}, ticket {request.ticket}: {request.call.title}",
      s!"  input: {input}"] ++
    request.call.content.flatMap contentLines ++
    #[s!"  options: {options}"]

/-- An activity's words, as a listed session says it. -/
def activityWords : Activity → String
  | .unknown => "activity unknown"
  | .items work =>
    if work.isEmpty then "nothing in flight"
    else s!"{work.size} in flight ({", ".intercalate (work.toList.map (·.title))})"

/-- How long ago a listed session last did something, from its age in
milliseconds (the module docs): `-` when unknown, `now` under a minute,
then whole minutes, hours or days, each rounded down. -/
def ageWords : Option Nat → String
  | none => "-"
  | some age =>
    let minutes := age / 60000
    if minutes == 0 then "now"
    else
      if minutes < 60 then s!"{minutes}m"
      else if minutes < 24 * 60 then s!"{minutes / 60}h" else s!"{minutes / (24 * 60)}d"

/-- A listed session's workspace (the module docs): the branch checked out
there, or the last segment of its root; never the root. -/
def workspaceWords (location : Editor.Location) : Option Editor.Workspace.Branch → String
  | some (.named branch) => branch
  | _ => location.name

/-- What a listed session wants (the module docs), by its attention. -/
def wantsWords (record : AgentRecord) (shown : ListedShown) : String :=
  match record.attention with
  | .waiting => s!"? {shown.permission.getD "permission"}"
  | .finished => record.lastLine.getD ""
  | .working => activityWords record.activity
  | .idle =>
    if shown.running then ""
    else (record.ended.map fun reason => s!"ended: {reason}").getD "not running"

/-- A listed session's cells (the module docs). -/
def listedCells (record : AgentRecord) (shown : ListedShown) : Array ListedCell :=
  let item := (record.item.map fun item => s!" · {item.label}").getD ""
  #[{ text := s!"{record.id}" }, { text := record.name ++ item }, { text := record.agent },
    { text := workspaceWords record.location shown.branch }, { text := ageWords shown.age },
    { text := wantsWords record shown }]

/-- How `acp` shows a conversation (the module docs). -/
def defaultView : ConversationView where
  name := ConversationView.defaultName
  header header :=
    let name := (header.name.map fun name => #[row #[plain s!"name: {name}"]]).getD #[]
    let item := (header.item.map fun item => #[row #[plain s!"item: {item.label}"]]).getD #[]
    (#[row #[faced agentFace header.agent, plain " in ", faced rootFace header.root],
            row #[plain "title: ", faced titleFace (header.title.getD "(untitled)")]] ++
          name ++
          item ++
          #[row #[plain "mode: ", faced modeFace (modeText header)],
            row #[plain "usage: ", faced usageFace (usageText header)]]).foldl
      RichText.append {}
  prompt _ rendered := (plain "> ").append rendered
  message _ rendered := rendered
  toolCall := toolCallRich
  permission := permissionRich
  turnEnded turn stopReason := row #[faced turnFace s!"-- turn {turn}: {stopReason}"]
  note text := ConversationView.lines #[s!"-- {text}"]
  queued conversation request := ConversationView.lines (queuedLines conversation request)
  listed := listedCells

end Acp.Conversation
