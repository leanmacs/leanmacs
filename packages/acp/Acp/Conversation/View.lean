import Acp.Conversation.Diff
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
`agent.turn-marker` (`turnFace`) over a turn's end's row. Every other field
is plain text, built from its lines (`ConversationView.lines`), with no
faces, links or folds, so a field config replaces may add them over its own
text. Markdown faces stay out of tool output (agent-chat-interface phase
3) and the input area (phase 7). The lines are:

- **The header**: `<agent> in <root>`, `title: <title>` (`(untitled)`
  before the agent sets one), `mode: <name> (<id>)`, the id alone when no
  offered mode names it and `-` before the agent reports one, and
  `usage: <used> of <size>`, with `, <amount> <currency>` when the agent
  says what it cost, `-` before it reports any.
- **A prompt**: `> ` and its rendered Markdown. **A message**: its
  rendered Markdown. A plain one-paragraph text renders to its own bytes,
  and a text whose parse was refused is handed in as its plain text.
- **A tool call**: `[+] <kind>: <title> (<status>) <first location>`,
  folded; unfolded, `[-] …` and then each item of its content, indented by
  two spaces: its text, or a diff as its path and then the change
  (`Acp/Conversation/Diff.lean`), indented by two more.
- **A permission request**: `? permission <ticket>: <title> [<option
  names>]`, followed by ` (withdrawn)`, ` (answered <option name>)` or
  ` (closed)` once it is.
- **The end of a turn**: `-- turn <n>: <stop reason>`. **A note**:
  `-- <text>`.
- **A listed session**, as a project's agents list shows it, one row:
  `<id> <name>: <attention>, <activity> — <agent> in <root>`, the
  attention `waiting`, `finished, unread`, `working` or `idle`, the
  activity `nothing in flight`, `<k> in flight (<title>, …)` or `activity
  unknown`; then `, session <id>` once it has one, and, when no session of
  its id runs, `, not running` and `; ended: <reason>` when it ended.
- **A user's message** replayed from a loaded session's history is shown
  as a prompt is.
- **A queued request**, as the queue of a project's pending requests lists
  it: `? <agent> in <root>, conversation <n>, ticket <t>: <title>`, then
  `  input: <raw input>` (`(none)` when the agent sent none), each item of
  the call's content as an unfolded call shows it, so a diff is its path
  and its change, and `  options: <id> (<name>), …`.
-/

namespace Acp.Conversation

open AgentsApi
open Editor (RichText FaceName)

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

/-- The header's usage line's value, or `-` before the agent reports any. -/
def usageText (header : Header) : String :=
  match header.usage with
  | none => "-"
  | some usage =>
    let cost :=
      match usage.cost with
      | some (amount, currency) => s!", {amount} {currency}"
      | none => ""
    s!"{usage.used} of {usage.size}{cost}"

/-- A location as the folded row shows it: its path, and its line when the
agent gave one. -/
def placeText (place : String × Option Nat) : String :=
  match place.2 with
  | some line => s!"{place.1}:{line}"
  | none => place.1

/-- A tool call's first row. -/
def callRow (call : ToolCall) (folded : Bool) : String :=
  let mark := if folded then "[+]" else "[-]"
  let place :=
    match call.locations[0]? with
    | some place => s!" {placeText place}"
    | none => ""
  s!"{mark} {call.kind}: {call.title} ({call.status}){place}"

/-- One content item of an unfolded call, indented by two spaces. -/
def contentLines : ToolContent → Array String
  | .text words => (words.splitOn "\n").toArray.map ("  " ++ ·)
  | .diff path old new => #[s!"  {path}"] ++ (diffLines old new).map ("    " ++ ·)

/-- A permission request's row. -/
def permissionRow (ticket : Nat) (call : ToolCall) (options : Array PermissionOption)
    (state : PermissionState) : String :=
  let names := ", ".intercalate (options.toList.map (·.name))
  let suffix :=
    match state with
    | .pending => ""
    | .withdrawn => " (withdrawn)"
    | .closed => " (closed)"
    | .answered optionId =>
      let chosen :=
        (options.find? fun (option : PermissionOption) => option.id == optionId).map
          PermissionOption.name
      s!" (answered {chosen.getD optionId})"
  s!"? permission {ticket}: {call.title} [{names}]{suffix}"

/-- A queued permission request's lines (the module docs). -/
def queuedLines (conversation : Nat) (request : PermissionRequest) : Array String :=
  let input := if request.call.rawInput.isEmpty then "(none)" else request.call.rawInput
  let options :=
    ", ".intercalate (request.options.toList.map fun option => s!"{option.id} ({option.name})")
  #[s!"? {request.agent} in {request.root}, conversation {conversation}, ticket {request.ticket}: {request.call.title}",
      s!"  input: {input}"] ++
    request.call.content.flatMap contentLines ++
    #[s!"  options: {options}"]

/-- An attention's words, as a listed session says it. -/
def attentionWords : Attention → String
  | .waiting => "waiting"
  | .finished => "finished, unread"
  | .working => "working"
  | .idle => "idle"

/-- An activity's words, as a listed session says it. -/
def activityWords : Activity → String
  | .unknown => "activity unknown"
  | .items work =>
    if work.isEmpty then "nothing in flight"
    else s!"{work.size} in flight ({", ".intercalate (work.toList.map (·.title))})"

/-- A listed session's row (the module docs). -/
def listedRow (record : AgentRecord) (running : Bool) : String :=
  let root := ((record.location.root?).map (·.toString)).getD record.location.describe
  let session := (record.sessionId.map fun id => s!", session {id}").getD ""
  let stopped :=
    if running then ""
    else ", not running" ++ (record.ended.map fun reason => s!"; ended: {reason}").getD ""
  s!"{record.id} {record.name}: {attentionWords record.attention}, {activityWords record.activity} — {record.agent} in {root}{session}{stopped}"

/-- How `acp` shows a conversation (the module docs). -/
def defaultView : ConversationView where
  name := ConversationView.defaultName
  header header :=
    #[row #[faced agentFace header.agent, plain " in ", faced rootFace header.root],
          row #[plain "title: ", faced titleFace (header.title.getD "(untitled)")],
          row #[plain "mode: ", faced modeFace (modeText header)],
          row #[plain "usage: ", faced usageFace (usageText header)]].foldl
      RichText.append {}
  prompt _ rendered := (plain "> ").append rendered
  message _ rendered := rendered
  toolCall call folded :=
    ConversationView.lines <|
      if folded then #[callRow call true]
      else #[callRow call false] ++ call.content.flatMap contentLines
  permission ticket call options state :=
    ConversationView.lines #[permissionRow ticket call options state]
  turnEnded turn stopReason := row #[faced turnFace s!"-- turn {turn}: {stopReason}"]
  note text := ConversationView.lines #[s!"-- {text}"]
  queued conversation request := ConversationView.lines (queuedLines conversation request)
  listed record running := ConversationView.lines #[listedRow record running]

end Acp.Conversation
