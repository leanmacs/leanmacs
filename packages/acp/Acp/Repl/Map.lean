import Acp.Conversation.Settings
import Acp.Conversation.State
import Acp.Conversation.View
import ReplApi.Event

/-!
# acp as a REPL backend: a conversation's changes as a REPL's items

What a change of an agent session's conversation (`Acp.Conversation`, the
store today's chat reads) is as `repl-api`'s items and events
(docs/design/agent-hosting.md, "acp as a REPL backend, as built"), pure:

- **Item ids** (`itemId?`), scoped by turn and agent id. A conversation's
  turn ordinal at an item is the number of prompts and replayed user's
  messages at or before it, as `Acp/Conversation/Navigate.lean` counts
  turns. A message is `<t>/message/<agent message id>`, a replayed user's
  message `<t>/user/<agent message id>`, and one with no id
  `<t>/message/#<item index>` (`<t>/user/#<item index>`); a tool call is
  `call/<call id>`, and `replayed/call/<call id>` before the first prompt,
  so a live call never updates a replayed one, while a background call's
  late update still reaches it across live turns; a permission request is
  `permission/<ticket>`. A call's item id is written by `callItemId` and
  read back by `callIdOf?`, its one owner, which the chat's keys read a
  row's call with (`Acp/Repl/Keys.lean`).
- **The changes** of one step of the conversation (`changes`), in item
  order: a message's text, whole, as Markdown output, and a replayed user's
  message's as Markdown input, which the service turns into an add, an
  append of the new text or a replace (`Acp/Repl/State.lean`); a tool call
  or a permission request as it now stands, which the view draws
  (`Drawn`, `Acp/Repl/Render.lean`); and a turn's end, with its ending
  (`turnEnding`). A prompt is shown by the REPL itself and a note is the
  chat's own line, so neither is a change.
- **A call shown whole** (`shownAs`, `wholeChange?`): a tool call the user
  asked to see whole is drawn whole, its output not cut, from then on.
- **A turn's ending** (`turnEnding`): `end_turn` completed, `cancelled`
  interrupted, any other stop reason failed with it.
- **The status** (`fields`, `statusChange`): the session's title, its
  usage in the chat header's one wording (`Acp.Conversation.usageWords`,
  `Acp/Conversation/View.lean`), its mode (the mode's name
  from the modes the agent offers, else its id), and the names of its
  current model and effort, each a field once known; a change is the
  fields that differ from before.

Pinned by `AcpTest.replMapChecks`.
-/

namespace Acp.Repl

open AgentsApi
open Acp.Conversation (Item)

/-- What a tool call's or a permission request's item is drawn from, by the
chosen view (`Acp/Repl/Render.lean`). -/
inductive Drawn where
  /-- A tool call, as it stands. -/
  | toolCall (call : ToolCall)
  /-- A tool call the user asked to see whole (`Conversation.whole`), as it
  stands, its output not cut. -/
  | wholeCall (call : ToolCall)
  /-- A permission request, its call, its options and where it stands. -/
  |
  permission (ticket : Nat) (call : ToolCall) (options : Array PermissionOption)
    (state : PermissionState)
  deriving DecidableEq, Repr, Inhabited

/-- A row of text a drawn item falls back to when nothing draws it: its
summary, plain. -/
def Drawn.summary : Drawn → String
  | .toolCall call | .wholeCall call => s!"{call.kind}: {call.title} ({call.status})"
  | .permission ticket call _ _ => s!"permission {ticket}: {call.title}"

/-- One change of a conversation, as the REPL shows it. -/
inductive Change where
  /-- The item `id` now holds the Markdown `text`, whole, of `kind`. -/
  | text (id : String) (kind : ReplApi.Kind) (text : String)
  /-- The item `id` is now `drawn`, which the view draws. -/
  | drawn (id : String) (drawn : Drawn)
  /-- A turn ended, as `ending` says. -/
  | turnEnded (ending : ReplApi.TurnEnding)
  deriving DecidableEq, Repr, Inhabited

/-- The ending of a turn the agent ended for `stopReason`. -/
def turnEnding (stopReason : String) : ReplApi.TurnEnding :=
  match stopReason with
  | "end_turn" => .completed
  | "cancelled" => .interrupted
  | reason => .failed reason

/-- The turn ordinal of `items` at the index `index`: the prompts and
replayed user's messages at or before it. -/
def ordinal (items : Array Item) (index : Nat) : Nat :=
  ((items.extract 0 (index + 1)).filter Acp.Conversation.startsTurn).size

/-- The index of the first prompt of `items`, or their size with none. -/
def firstPrompt (items : Array Item) : Nat :=
  (items.findIdx? fun item =>
        match item with
        | .prompt .. => true
        | _ => false).getD
    items.size

/-- The prefix of a live tool call's item id. -/
private def callPrefix : String :=
  "call/"

/-- The prefix of a replayed tool call's item id. -/
private def replayedCallPrefix : String :=
  "replayed/call/"

/-- The item id of the tool call `id`, replayed before the first prompt
when `replayed` (the module docs). -/
def callItemId (replayed : Bool) (id : String) : String :=
  s!"{if replayed then replayedCallPrefix else callPrefix}{id}"

/-- The id of the tool call whose item id is `item` (`callItemId`), live or
replayed; none for any other item's id. -/
def callIdOf? (item : String) : Option String :=
  ((item.dropPrefix? callPrefix).orElse fun _ => item.dropPrefix? replayedCallPrefix).map
    (·.toString)

/-- The id of the item of `items` at `index`, if the REPL shows it (the
module docs). -/
def itemId? (items : Array Item) (index : Nat) : Option String :=
  match items[index]? with
  | some (.message messageId _) =>
    some s!"{ordinal items index}/message/{messageId.getD s!"#{index}"}"
  | some (.userMessage messageId _) =>
    some s!"{ordinal items index}/user/{messageId.getD s!"#{index}"}"
  | some (.toolCall call) => some (callItemId (index < firstPrompt items) call.id)
  | some (.permission ticket ..) => some s!"permission/{ticket}"
  | _ => none

/-- The change the item `item`, at `index` of `items`, is, if the REPL shows
it. -/
def changeOf? (items : Array Item) (index : Nat) (item : Item) : Option Change := do
  match item with
  | .turnEnded _ stopReason =>
    some (.turnEnded (turnEnding stopReason))
  | .message _ text =>
    some (.text (← itemId? items index) .output text)
  | .userMessage _ text =>
    some (.text (← itemId? items index) .input text)
  | .toolCall call =>
    some (.drawn (← itemId? items index) (.toolCall call))
  | .permission ticket _ call options state =>
    some (.drawn (← itemId? items index) (.permission ticket call options state))
  | .prompt .. | .note _ =>
    none

/-- `change` as `conversation` shows it: a tool call it shows whole drawn
whole (`Drawn.wholeCall`), every other change as it is. -/
def shownAs (conversation : Conversation) : Change → Change
  | .drawn id (.toolCall call) =>
    if conversation.whole.contains call.id then .drawn id (.wholeCall call)
    else .drawn id (.toolCall call)
  | change => change

/-- The changes from `before` to `after`, where `after` is `before` after a
step that only adds items at its end and changes items in place (the module
docs): each item added or changed, in item order, a call `after` shows
whole drawn whole. -/
def changes (before after : Conversation) : Array Change :=
  (List.range after.items.size).toArray.filterMap fun index =>
    match after.items[index]? with
    | none => none
    | some item =>
      if before.items[index]? == some item then none
      else (changeOf? after.items index item).map (shownAs after)

/-- The change that draws the tool call `id` of `conversation` again, whole,
once it is shown whole: its item's last occurrence; none for an id that is
no call's. -/
def wholeChange? (conversation : Conversation) (id : String) : Option Change := do
  let index ←
    ((List.range conversation.items.size).reverse).find? fun index =>
        match conversation.items[index]? with
        | some (Item.toolCall call) => call.id == id
        | _ => false
  let some (Item.toolCall call) := conversation.items[index]? | none
  let item ← itemId? conversation.items index
  return .drawn item (.wholeCall call)

/-- The status fields `conversation` holds (the module docs), each once
known. -/
def fields (conversation : Conversation) : Array ReplApi.Field :=
  let mode :=
    conversation.mode.map fun id => ((conversation.modes.find? (·.id == id)).map (·.name)).getD id
  let settings := conversation.settings
  let named : List (String × Option String) :=
    [("title", conversation.title), ("usage", conversation.usage.map Acp.Conversation.usageWords),
      ("mode", mode),
      ("model",
        (Acp.Conversation.Settings.ofKind? settings .model).map
          Acp.Conversation.Settings.currentName),
      ("effort",
        (Acp.Conversation.Settings.ofKind? settings .effort).map
          Acp.Conversation.Settings.currentName)]
  named.toArray.filterMap fun (name, value) => value.map fun value => { name, value }

/-- The fields of `after` that differ from `before`'s. -/
def statusChange (before after : Conversation) : Array ReplApi.Field :=
  let held := fields before
  (fields after).filter (!held.contains ·)

end Acp.Repl
