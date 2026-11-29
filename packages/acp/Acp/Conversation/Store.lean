import Acp.Conversation.Redraw
import Acp.Conversation.State
import Acp.Conversation.View
import AgentsApi.View
import Editor.Api

/-!
# Where the conversations are kept

Every conversation in an unscoped store (`Acp.Conversation.store`), so they
survive a reload of config, and how the editor side reads and keeps them:
every conversation, one by its number or by its buffer, and one kept in
place of the one of its number; and the view they are shown with, the one
chosen at `AgentsApi.ConversationView` or the default view. The
conversation's commands (`Acp/Conversation.lean`) and the queue of a
project's permission requests (`Acp/Permissions.lean`) both read them here.

Beside them, in an unscoped store of its own (`shownStore`), what each
conversation's buffer shows as extents (`Acp.Conversation.Redraw.Shown`,
`Acp/Conversation/Redraw.lean`), which the redraw plans its writes from
and the map of rows is read from: `shown?` reads a conversation's record,
`saveShown` keeps one and `dropShown` drops one. A reload leaves it as it
leaves the conversations; no codec keeps it across a restart, where the
conversations' buffers are gone too, and a resumed conversation's first
redraw writes its buffer whole and records fresh extents.
-/

namespace Acp.Conversation

open Editor
open AgentsApi

/-- Every conversation, in the unscoped store. -/
def store : Store (Array Conversation) :=
  { name := "acp-conversations", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map Conversation.encode)
    decode := fun
      | .list items => items.toArray.mapM Conversation.decode
      | _ => none }

/-- Every conversation, oldest first. -/
def conversations : EditorM (Array Conversation) := do
  return (← editorState).workspaces.getUnscoped store

/-- The conversation `number`, if there is one. -/
def conversation? (number : Nat) : EditorM (Option Conversation) := do
  return (← conversations).find? (·.number == number)

/-- The conversation the buffer `buffer` shows, if it is one's. -/
def ofBuffer? (buffer : BufferId) : EditorM (Option Conversation) := do
  return (← conversations).find? (·.buffer == some buffer.index)

/-- Keeps `conversation` in the store, in place of the one of its number. -/
def save (conversation : Conversation) : EditorM Unit := do
  let all ← conversations
  let all :=
    if all.any (·.number == conversation.number) then
      all.map fun held => if held.number == conversation.number then conversation else held
    else all.push conversation
  Workspace.setUnscoped store all

/-- What each conversation's buffer shows, as extents, in the unscoped store
(the module docs). -/
def shownStore : Store (Array Redraw.Shown) :=
  { name := "acp-conversation-shown", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map Redraw.Shown.encode)
    decode := fun
      | .list items => items.toArray.mapM Redraw.Shown.decode
      | _ => none }

/-- What the buffer of the conversation `number` shows, if acp recorded it. -/
def shown? (number : Nat) : EditorM (Option Redraw.Shown) := do
  return ((← editorState).workspaces.getUnscoped shownStore).find? (·.number == number)

/-- Keeps `shown` in place of the record of its conversation's number. -/
def saveShown (shown : Redraw.Shown) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped shownStore
  Workspace.setUnscoped shownStore (all.filter (·.number != shown.number) |>.push shown)

/-- Drops the record of the conversation `number`. -/
def dropShown (number : Nat) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped shownStore
  Workspace.setUnscoped shownStore (all.filter (·.number != number))

/-- The view a conversation is shown with: the one chosen at the extension
point, or the default view when none is registered. -/
def chosenView : EditorM ConversationView := do
  return (← ConversationView.named).getD defaultView

end Acp.Conversation
