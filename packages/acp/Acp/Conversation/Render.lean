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
text, is moved to the item's place in the buffer (`RichText.append`).

With the description comes that map: for each row, the id of the tool call
it shows, if it shows one, from each piece's row count
(`ConversationView.rowCount`). `rowOf` gives a call's first row. A tool
call is folded unless its id is among the conversation's `unfolded`.

The buffer itself is written item by item from the same pieces (`piece`,
`headerPiece`; `Acp/Conversation/Redraw.lean`), and its map of rows is read
from what was written; `render` is the whole of it, which the first write,
a resume and the queue's and the list's writes use, and which the redraw's
checks compare an incremental write with.
-/

namespace Acp.Conversation

open AgentsApi
open Editor (RichText)

/-- The description of `item` in `conversation` as `view` shows it, as the
field gives it. -/
def itemLines (view : ConversationView) (conversation : Conversation) : Item → RichText
  | .prompt text _ => view.prompt text
  | .message _ text => view.message text
  | .toolCall call => view.toolCall call (!conversation.unfolded.contains call.id)
  | .permission ticket _ call options state => view.permission ticket call options state
  | .turnEnded turn stopReason => view.turnEnded turn stopReason
  | .note text => view.note text
  | .userMessage _ text => view.prompt text

/-- The id of the tool call `item` is, if it is one. -/
def callOf? : Item → Option String
  | .toolCall call => some call.id
  | _ => none

/-- `item`'s piece of the buffer: its description, terminated (the module
docs). -/
def piece (view : ConversationView) (conversation : Conversation) (item : Item) : RichText :=
  ConversationView.terminated (itemLines view conversation item)

/-- The header's piece of the buffer: the view's header, terminated, and
an empty row. -/
def headerPiece (view : ConversationView) (conversation : Conversation) : RichText :=
  (ConversationView.terminated (view.header conversation.header)).append
    (ConversationView.lines #[""])

/-- The description of `conversation` as `view` shows it, and for each row
the id of the tool call it shows, if any (the module docs). -/
def render (view : ConversationView) (conversation : Conversation) :
    RichText × Array (Option String) :=
  Id.run do
    let header := headerPiece view conversation
    let mut rich := header
    let mut map : Array (Option String) := Array.replicate (ConversationView.rowCount header) none
    for item in conversation.items do
      let shown := piece view conversation item
      rich := rich.append shown
      map := map ++ Array.replicate (ConversationView.rowCount shown) (callOf? item)
    return (rich, map)

/-- The text of `conversation` as `view` shows it. -/
def text (view : ConversationView) (conversation : Conversation) : String :=
  (render view conversation).1.text

/-- The first row that shows the tool call `id`, if one does. -/
def rowOf (view : ConversationView) (conversation : Conversation) (id : String) : Option Nat :=
  (render view conversation).2.findIdx? (· == some id)

end Acp.Conversation
