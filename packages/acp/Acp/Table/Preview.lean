import Acp.Conversation.State
import AgentsApi.Table

/-!
# What the agents list's preview shows

With the agents list's preview on (`agent-list-preview`, `Acp/Table.lean`,
"The preview"), the row under the list's cursor is shown in another window
as the cursor moves onto it, the focus kept in the list. What is shown, and
where, is decided pure here (`Preview.decide`), from what the list's
preview last showed (`Preview.Held`), the row's record and the conversation
of its id:

- **Off** (no `Held`): nothing.
- **A header or group row**: nothing; the last preview stays shown.
- **A row whose conversation holds a buffer**: that buffer, the REPL
  buffer of an open session, read as a visit reads it
  (`Acp/Table/Visit.lean`).
- **A row no conversation holds a buffer for**, as after a restart: its
  record, written read-only (`Preview.recordText`) into one buffer acp
  keeps for it. A preview never resumes a session: only a visit does.
- **What it shows already**: nothing again, so a redraw of the list, or a
  move within one row, changes no window.
- **Where**: in the window the last preview went to while it is still a
  window and is not the list's own, so moving through the rows piles up no
  windows; otherwise where the display rules say (`Preview.Place.display`).

A preview never counts as a visit: it marks no session seen, so a finished
session stays unread until it is visited.
-/

namespace Acp.Table

open AgentsApi

/-- What a preview shows (the module docs). -/
inductive Preview.Shown where
  /-- The buffer of this number: a conversation's. -/
  | buffer (number : Nat)
  /-- The record of the agent of this id, as this text. -/
  | record (id : Nat) (text : String)
  deriving DecidableEq, Repr

/-- What a list's preview holds while it is on: what it last showed and the
view index of the window it showed it in. -/
structure Preview.Held where
  /-- What it last showed. -/
  shown : Option Preview.Shown := none
  /-- The view index of the window it last showed it in. -/
  view : Option Nat := none
  deriving DecidableEq, Repr, Inhabited

/-- Where a preview goes (the module docs). -/
inductive Preview.Place where
  /-- In the window of this view index, which the last preview used. -/
  | reuse (view : Nat)
  /-- Where the display rules say. -/
  | display
  deriving DecidableEq, Repr

/-- What the preview does after a step (the module docs). -/
inductive Preview where
  /-- Nothing. -/
  | stay
  /-- Show this, there. -/
  | show (what : Preview.Shown) (place : Preview.Place)
  deriving DecidableEq, Repr

/-- The text a preview shows of `record`, read-only (the module docs). -/
def Preview.recordText (record : AgentRecord) : String :=
  let closing :=
    match record.sessionId with
    | some _ => "Not open here: visit it (o) to resume the session."
    | none => "Never opened a session."
  s!"{record.id}  {record.name}\n\n" ++ s!"agent      {record.agent}\n" ++
    s!"workspace  {record.location.describe}\n" ++
    s!"session    {record.sessionId.getD "none"}\n" ++
    s!"last       {record.lastLine.getD "-"}\n\n" ++
    s!"{closing}\n"

/-- What the preview does (the module docs): `held?` what the list's
preview holds, none when it is off; `row?` the record on the list's
cursor's row, none on a header or group row; `conversation?` the
conversation of its id, if one is held; `list` the list's view index and
`windows` the view indices of the windows now. -/
def Preview.decide (held? : Option Preview.Held) (row? : Option AgentRecord)
    (conversation? : Option Conversation) (list : Nat) (windows : Array Nat) : Preview :=
  match held?, row? with
  | some held, some record =>
    let what : Preview.Shown :=
      match conversation?.bind (·.buffer) with
      | some buffer => .buffer buffer
      | none => .record record.id (Preview.recordText record)
    if held.shown == some what then .stay
    else
      let place :=
        match held.view with
        | some view => if windows.contains view && view != list then .reuse view else .display
        | none => .display
      .show what place
  | _, _ => .stay

end Acp.Table
