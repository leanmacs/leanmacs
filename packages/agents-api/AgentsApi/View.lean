import AgentsApi.Policy
import AgentsApi.Request
import AgentsApi.Table
import Editor.Extension
import Editor.RichText

/-!
# How a conversation is shown: the extension point `ConversationView`

A conversation with an agent is shown as text in a buffer, and how each of
its items reads is a value registered at the extension point
`AgentsApi.ConversationView` (`Extension.add`): a structure of pure
functions, one for each kind of item, each returning the item's rich-text
description (`Editor.RichText`, the core's `Editor/RichText.lean`, the shape
the rendered-markdown view lowers its document to): its text, and the face
spans, span targets, fold ranges, align-to stops and wrap indents drawn over
it, at byte offsets of the field's own text, which the reader moves to the
item's place in the buffer. A view that wants text alone builds it from
lines (`ConversationView.lines`).

It is a **choice** by name (`docs/design/extension-points.md`, "A hook, or
a choice"): the reader takes the latest value registered under
`defaultName` (`ConversationView.named`, `ConversationView.choose`), so
config's, registered after a package's, replaces it. An implementation of
agents registers one under that name (`acp`'s `Acp.Conversation.defaultView`),
and config may register its own, built from that one with a field changed.

**A prompt and a message are handed their rendered Markdown.** `prompt`
and `message` take the item's text and `rendered`, the core's
rendered-markdown description of that text (`Doc.richText`, through
`Markdown.renderDocument` and `Markdown.appendDocument`,
`Editor/Markdown/View.lean`): its prose in the prose face, its fences
highlighted, its tables' stops and its links. When the parse was refused,
as before the declared grammars' registration has answered, `rendered` is
the text as one plain line (`ConversationView.lines #[text]`), as the
items were shown before they rendered Markdown. A view may return it, wrap it (acp's default
puts a prompt's behind `> `) or ignore it and build its own from the text.
A user's message replayed from a loaded history is shown through `prompt`.

An item shows the rows of its text, under the reader's rule
(`ConversationView.terminated`, `ConversationView.rowCount`): a non-empty
text that does not end in a line feed is ended with one, and an empty text
shows no rows. So a view can neither merge its last row into the next
item's nor break the reader's map of rows.

Each piece's fold keys are scoped by the reader (`ConversationView.scope`):
every key becomes `<scope>: <key>`, the scope `item <i>` for the item at
index `i` and `header` for the header, every other part kept as it is.
Every rendered message numbers its folds from `code 1` and `heading 1`, so
two messages would otherwise declare one key, and the splice rule drops a
held fold whose key a piece declares; scoped, a toggled fold keeps its
state across a re-render of its own item (`Fold.merge`).

A code block of a prompt or a message is a fold its description keys with
the core Markdown's code key (`Markdown.codeKey`, picked by
`Markdown.isCodeKey`), which the conversation's code-block commands read
from the field's own description, before the reader scopes it: a view
keeps its code blocks by keeping the rendered description's folds, as the
default does and one that wraps the description does, and one that builds
its own text has none. A view that declares a fold keyed `code <n>` over
something else has it read as a code block.

**A tool call** is written with all its content, whatever the user has
folded: the view declares the call's fold range itself, with a placeholder
(acp's default folds the whole call under its summary row), and the
reader scopes its key, so folding and unfolding it is the core's
`fold-toggle`, which never touches the text, and a toggled call keeps its
state when its item is written again. The field is handed what to show as
data (`ToolCallShown`), so the next thing a call's field needs is a field
of it, not another argument: `limit`, the most lines of each text of the
call's output to show, which the reader hands as `some outputLines`, the
view's own count (ten unless a view names another), or `none` once the
user asked to see that call whole; and `root`, the conversation's
workspace root, against which a view resolves the relative `path:line`
references of the call's output (acp's default links them), `none` when
the conversation has none. A diff is the view's to show whole, whatever
the limit.

Besides the conversation's own items, it shows a permission request as the
queue of a project's pending requests lists it (`queued`), and a session
of the agent table as a project's agents list shows it (`listed`), so
config restyles them as it restyles a conversation's item.

**A listed session is one row of cells** (`ListedCell`): its text, and a
face to draw it in when the cell names one. The reader owns everything
around the rows: it groups them under their attention, writes the
header, aligns the cells of every row in columns at align-to stops and
makes each group a fold. A view gives only each session's cells, so config
restyles a row by replacing `listed`, or by putting a face on a cell. A
cell is one row: a line feed in its text reads as a space. The field is
handed what to show as data (`ListedShown`), as a tool call's is: whether a
session of its id runs, how long since it last did something, the branch
of its workspace and the title of its first pending permission request. The
next fact a row needs is a field of `ListedShown`, not another argument.
-/

namespace AgentsApi

/-- Where a permission request stands, as the conversation holds it. -/
inductive PermissionState where
  /-- It is parked, waiting for an answer. -/
  | pending
  /-- A cancel of its turn answered it `cancelled` (`Event.withdrawn`). -/
  | withdrawn
  /-- The client's answer, this option's id, was taken. -/
  | answered (optionId : String)
  /-- Its session ended with it pending, so the protocol's close answered
  it: the agent ended, the session was stopped or its buffer closed. -/
  | closed
  deriving DecidableEq, Repr, Inhabited

/-- How much of the context window a session uses, of how much, and what it
has cost, when the agent says: the amount as decimal text, and the
currency (`Event.usage`). -/
structure Usage where
  /-- The tokens used. -/
  used : Nat
  /-- The window's size. -/
  size : Nat
  /-- What it has cost so far. -/
  cost : Option (String × String) := none
  deriving DecidableEq, Repr, Inhabited

/-- What the header of a conversation shows. -/
structure Header where
  /-- The agent's name. -/
  agent : String
  /-- The root of the workspace the session runs in. -/
  root : String
  /-- The session's title, once the agent sets one. -/
  title : Option String := none
  /-- The user's name for the session, if they gave one
  (`AgentRecord.userName`). -/
  name : Option String := none
  /-- The mode the session reports, once it reports one. -/
  mode : Option String := none
  /-- The modes the agent offers. -/
  modes : Array Mode := #[]
  /-- The usage the session reports, once it reports any. -/
  usage : Option Usage := none
  /-- What a package started the session to work on, if it did
  (`AgentRecord.item`): a view shows its label, never its reference. -/
  item : Option SessionItem := none
  deriving DecidableEq, Repr, Inhabited

/-- What the reader hands a tool call's field (the module docs, "A tool
call"), as data, so a field can be added without another argument. -/
structure ToolCallShown where
  /-- The most lines of each text of the call's output to show: `some
  outputLines` from the reader, or `none` once the user asked to see the
  call whole. -/
  limit : Option Nat
  /-- The conversation's workspace root, against which the relative
  references of the call's output resolve; `none`, the default, when the
  conversation has none, so a relative reference is not linked. -/
  root : Option System.FilePath := none
  deriving DecidableEq, Repr, Inhabited

/-- A cell of a listed session's row (the module docs, "A listed session is
one row of cells"): its text, one row, and the face it is drawn in when it
names one. -/
structure ListedCell where
  /-- What it says. -/
  text : String
  /-- The face it is drawn in over the default face, if any. -/
  face : Option Editor.FaceName := none
  deriving DecidableEq, Repr, Inhabited

/-- What the reader hands a listed session's field, as data, so a fact can
be added without another argument (the module docs). -/
structure ListedShown where
  /-- Whether a session of its id runs in this process. -/
  running : Bool
  /-- How many milliseconds ago on the job clock it last did something
  (`AgentRecord.lastActivity`); `none` when that, or the time, is not
  known, as after a restart. -/
  age : Option Nat := none
  /-- What is checked out in its workspace, when the workspace is known
  and is a repository. -/
  branch : Option Editor.Workspace.Branch := none
  /-- The title of its first pending permission request, when it has one
  and its conversation is live. -/
  permission : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- How each item of a conversation is shown: the extension point, a choice
by `name`. Each field gives an item's description, at offsets of its own
text (the module docs). -/
structure ConversationView where
  /-- Its name, which a choice finds it by. -/
  name : String
  /-- The conversation's header. -/
  header : Header → Editor.RichText
  /-- A prompt the user sent, and its rendered Markdown (the module docs). -/
  prompt : (text : String) → (rendered : Editor.RichText) → Editor.RichText
  /-- A message of the agent's, its chunks joined, and its rendered Markdown
  (the module docs). -/
  message : (text : String) → (rendered : Editor.RichText) → Editor.RichText
  /-- A tool call, as it stands, with all its content (the module docs,
  "A tool call"), and what to show of it (`ToolCallShown`): the most lines
  of each text of its output, and the root its output's relative
  references resolve against. -/
  toolCall : (call : ToolCall) → (shown : ToolCallShown) → Editor.RichText
  /-- The most lines of each text of a tool call's output shown before the
  user asks to see the call whole (`toolCall`'s `shown.limit`). -/
  outputLines : Nat := 10
  /-- A permission request and where it stands. -/
  permission :
    (ticket : Nat) →
      (call : ToolCall) →
      (options : Array PermissionOption) → (state : PermissionState) → Editor.RichText
  /-- The end of a turn, for its stop reason. -/
  turnEnded : (turn : Nat) → (stopReason : String) → Editor.RichText
  /-- A note of the client's: a refusal, the session's end. -/
  note : (text : String) → Editor.RichText
  /-- A pending permission request of the conversation `conversation`, as
  the queue of a project's pending requests lists it: the tool call's
  title, its input, its diff and its options. -/
  queued : (conversation : Nat) → (request : PermissionRequest) → Editor.RichText
  /-- A session of the agent table, as a project's agents list shows it: the
  cells of its row (the module docs), from its record (`AgentsApi/Table.lean`)
  and what to show of it (`ListedShown`). -/
  listed : (record : AgentRecord) → (shown : ListedShown) → Array ListedCell
  deriving TypeName

namespace ConversationView

/-- The name a reader chooses the view by. -/
def defaultName : String :=
  "default"

/-- The latest of `views` named `name`, as a choice reads the point: so
config's, registered after a package's, replaces it. -/
def choose (views : Array ConversationView) (name : String := defaultName) :
    Option ConversationView :=
  views.findRev? (·.name == name)

/-- The view registered under `name`, the latest of that name. -/
def named (name : String := defaultName) : Editor.EditorM (Option ConversationView) :=
  Editor.Extension.named ConversationView (·.name) name

/-- A plain description of `lines`: each line ended by a line feed, and no
parts, for a view that wants text alone. -/
def lines (lines : Array String) : Editor.RichText :=
  { text := String.join (lines.toList.map (· ++ "\n")) }

/-- `rich` under the reader's rule (the module docs): a non-empty text that
does not end in a line feed ended with one, every part kept as it is. -/
def terminated (rich : Editor.RichText) : Editor.RichText :=
  if rich.text.isEmpty || rich.text.endsWith "\n" then rich
  else { rich with text := rich.text ++ "\n" }

/-- The rows `rich` shows under the reader's rule (the module docs): the
line feeds of its terminated text. -/
def rowCount (rich : Editor.RichText) : Nat :=
  ((terminated rich).text.toList.filter (· == '\n')).length

/-- `rich` with each fold key scoped by `name` (the module docs): `<name>: <key>`,
every other part, and each fold's range, placeholder and state, kept as
they are. -/
def scope (name : String) (rich : Editor.RichText) : Editor.RichText :=
  { rich with folds := rich.folds.map fun fold => { fold with key := s!"{name}: {fold.key}" } }

end ConversationView

end AgentsApi
