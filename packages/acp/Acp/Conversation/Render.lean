import Acp.Conversation.State
import Editor.RichText

/-!
# A conversation as text

The rich-text description of a conversation's buffer, pure
(`Acp.Conversation.render`): the view's header, an empty row, then each
item's description as the view gives it, in order. Each piece is
terminated by the reader's rule (`ConversationView.terminated`): a text
that does not end in a line feed is ended with one, and an empty text shows
no rows, so a view can neither merge its last row into the next item's nor
break the map of rows. Every part a field gives, at offsets of its own
text, is moved to the item's place in the buffer (`RichText.append`), and
each piece's fold keys are scoped (`ConversationView.scope`): the item at
index `i`'s by `item <i>` (`itemKey`), the header's by `header`, so the
folds of two rendered messages never share a key.

**A prompt, a message and a replayed user's message** (`markdownOf?`) are
handed their rendered Markdown with their text: the description the item
at each index has in a `Rendered`, a lookup the effectful side fills from
the core's rendered-markdown view (`Acp/Conversation/Rendered.lean`), or,
for an index it has none for, the text as one plain line
(`ConversationView.lines`), as before the view rendered Markdown.
`Rendered.none` has none for any.

With the description comes that map: for each row, the id of the tool call
it shows, if it shows one, from each piece's row count
(`ConversationView.rowCount`). `rowOf` gives a call's first row.

**A tool call** is handed what to show of it (`ToolCallShown`): as its
`limit`, `some view.outputLines`, the most lines of each text of its
output the view shows, or `none` once its id is among the conversation's
`whole`; and as its `root`, the conversation's workspace root
(`conversation.location.root?`), against which the view resolves its
output's relative references. Its piece holds all its rows whether it is folded
or not: the view declares the call's fold, which the scope makes
`item <i>: tool call`, and the core keeps that fold's state across a
rewrite of the item by its key (`Fold.merge`), so nothing here knows
whether a call is folded.

The buffer itself is written item by item from the same pieces (`piece`,
`headerPiece`; `Acp/Conversation/Redraw.lean`), and its map of rows is read
from what was written; `render` is the whole of it, which the first write,
a resume and the queue's and the list's writes use, and which the redraw's
checks compare an incremental write with.
-/

namespace Acp.Conversation

open AgentsApi
open Editor (RichText)

/-- The rendered Markdown of the items of a conversation, by index: the
description of the item at an index, or none (the module docs). -/
abbrev Rendered :=
  Nat → Option RichText

/-- The lookup that has no description for any index, so every prompt and
message is shown as its plain text. -/
def Rendered.none : Rendered := fun _ => Option.none

/-- The text `item` is Markdown of: a prompt's, a message's or a replayed
user's message's; none for any other item. -/
def markdownOf? : Item → Option String
  | .prompt text _ => some text
  | .message _ text => some text
  | .userMessage _ text => some text
  | _ => none

/-- The scope of the item at `index`'s fold keys, and the key its rendered
document is kept under: `item <index>`. -/
def itemKey (index : Nat) : String :=
  s!"item {index}"

/-- The description of `item`, at `index` of `conversation`, as `view`
shows it, as the field gives it, a prompt and a message handed the
description `rendered` has for `index` or their text as one plain line
(the module docs). -/
def itemLines (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (index : Nat) : Item → RichText
  | .prompt text _ => view.prompt text ((rendered index).getD (ConversationView.lines #[text]))
  | .message _ text => view.message text ((rendered index).getD (ConversationView.lines #[text]))
  | .toolCall call =>
    view.toolCall call
      { limit := if conversation.whole.contains call.id then none else some view.outputLines
        root := conversation.location.root? }
  | .permission ticket _ call options state => view.permission ticket call options state
  | .turnEnded turn stopReason => view.turnEnded turn stopReason
  | .note text => view.note text
  | .userMessage _ text => view.prompt text ((rendered index).getD (ConversationView.lines #[text]))

/-- The id of the tool call `item` is, if it is one. -/
def callOf? : Item → Option String
  | .toolCall call => some call.id
  | _ => none

/-- `item`'s piece of the buffer, at `index`: its description, terminated,
its fold keys scoped by `item <index>` (the module docs). -/
def piece (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (index : Nat) (item : Item) : RichText :=
  ConversationView.scope (itemKey index)
    (ConversationView.terminated (itemLines view rendered conversation index item))

/-- The header's piece of the buffer: the view's header, terminated, its
fold keys scoped by `header`, and an empty row. -/
def headerPiece (view : ConversationView) (conversation : Conversation) : RichText :=
  (ConversationView.scope "header"
        (ConversationView.terminated (view.header conversation.header))).append
    (ConversationView.lines #[""])

/-- Every item's piece of the buffer, in order. -/
def pieces (view : ConversationView) (rendered : Rendered) (conversation : Conversation) :
    Array RichText :=
  conversation.items.mapIdx (piece view rendered conversation)

/-- The description of `conversation` as `view` shows it, its prompts and
messages from `rendered`, and for each row the id of the tool call it
shows, if any (the module docs). -/
def render (view : ConversationView) (rendered : Rendered) (conversation : Conversation) :
    RichText × Array (Option String) :=
  Id.run do
    let header := headerPiece view conversation
    let mut rich := header
    let mut map : Array (Option String) := Array.replicate (ConversationView.rowCount header) none
    for (item, shown) in conversation.items.zip (pieces view rendered conversation) do
      rich := rich.append shown
      map := map ++ Array.replicate (ConversationView.rowCount shown) (callOf? item)
    return (rich, map)

/-- The text of `conversation` as `view` shows it, its prompts and messages
from `rendered`. -/
def text (view : ConversationView) (rendered : Rendered) (conversation : Conversation) : String :=
  (render view rendered conversation).1.text

/-- The first row that shows the tool call `id`, if one does. -/
def rowOf (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (id : String) : Option Nat :=
  (render view rendered conversation).2.findIdx? (· == some id)

end Acp.Conversation
