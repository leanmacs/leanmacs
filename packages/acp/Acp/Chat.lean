import Acp.Conversation.Settings
import Acp.Conversation.Store
import Acp.Permissions
import Acp.Repl.Chat
import Acp.Table
import AgentsApi.Arguments
import Editor.Api
import ReplApi.Open

/-!
# The chat on the REPL: the mirrors on the editor thread

An agent's chat is a REPL buffer on acp's backend (docs/design/agent-hosting.md,
"The chat on the REPL, as built"). Each REPL session of acp's backend has a
mirror conversation in acp's store (`Acp/Conversation/Store.lean`), which
the posts of the backend's jobs feed in order, each a pure step
(`Acp/Repl/Chat.lean`). This module is their wiring on the editor thread,
under `Acp/Repl.lean` and `Acp/Conversation.lean`, which both import it:

- **`update`** applies a change to a conversation and keeps it, then writes
  its readout on its buffer, the REPL buffer, as the value `agent-settings`
  the mode-line segment reads (`showSettings`), writes the queues and the
  agents lists again, and the count of other waiting sessions on every
  chat's buffer (`Acp.Table.showWaiting`). It writes no buffer's text: the REPL draws the
  session, from the backend's events.
- **The link** (`link`): an open of REPL session `n` links the mirror its
  tag names to `n` and the buffer (`Acp.Repl.relink`), made from the agent
  table's record when the store holds none; an untagged open relinks the
  mirror shown in its buffer, as the REPL's restart of a `:repl
  claude-code` buffer opens one, and otherwise mints a record for the
  workspace at the root, and its mirror, so every session is in the agent
  table, once. It answers whether the session runs: an open naming a
  buffer that has closed links and makes no mirror, and an open of a
  mirror stopped before its first link keeps it ended; either session is
  stopped instead of run (`acp-repl-halt`).
- **The posts** `acp-repl-opened <n> <loaded> <opened>`,
  `acp-repl-prompted <n> <text> [turn | refusal]` and
  `acp-repl-ended <n> <how>`: each applies its step to the mirror of
  session `n` and hands the agent table its changes; a post of a session no
  mirror is live for changes nothing. `acp-repl-events` is `Acp/Repl.lean`'s,
  since it hands the policy's answers to the answer job.
-/

namespace Acp.Conversation

open Editor
open AgentsApi

/-- Keeps `conversation`'s readout on its buffer as the value
`agent-settings` (`Settings.localName`), when it differs from `previous`'s
or there is no `previous`: `.null` when it is empty (the module docs). -/
def showSettings (previous : Option Conversation) (conversation : Conversation) : EditorM Unit := do
  let some index := conversation.buffer | return
  let readout := Settings.readout conversation
  if previous.all (Settings.readout · != readout) then
    discard <| BufferId.setValue ⟨index⟩ Settings.localName readout.encode

/-- Applies `change` to the conversation `number`, keeps it, writes its
readout, the queues, the agents lists and the waiting counts again (the
module docs);
nothing for a conversation there is none of. -/
def update (number : Nat) (change : Conversation → Conversation) : EditorM Unit := do
  let some conversation ← conversation? number | return
  let changed := change conversation
  save changed
  showSettings (some conversation) changed
  Permissions.redrawQueues
  Acp.Table.redrawLists
  Acp.Table.showWaiting

end Acp.Conversation

namespace Acp.Repl

open Editor
open AgentsApi
open Acp.Conversation (conversations conversation? save update)

/-- The name of the command the pump posts a session's open with. -/
def openedName : String :=
  "acp-repl-opened"

/-- The name of the command the backend's input order posts the agent's
reply with. -/
def promptedName : String :=
  "acp-repl-prompted"

/-- The name of the command a session's end is posted with. -/
def endedName : String :=
  "acp-repl-ended"

/-- The mirror of REPL session `session`, if there is one. -/
def mirrorOf? (session : Nat) : EditorM (Option Conversation) := do
  return (← conversations).find? (·.repl == some session)

/-- Applies `step` to the mirror of REPL session `session`, keeps it and
hands the agent table the changes it gives; nothing when it gives none. -/
def stepMirror (session : Nat)
    (step : Conversation → Option (Conversation × Array AgentsApi.Change)) : EditorM Unit := do
  let some mirror ← mirrorOf? session | return
  let some (after, changes) := step mirror | return
  update mirror.number fun _ => after
  Acp.Table.change mirror.number changes

/-- A mirror for the record `record`, made from the agent table's record. -/
def ofRecord (record : AgentRecord) : Conversation :=
  { number := record.id, agent := record.agent, location := record.location, item := record.item
    name := record.userName }

/-- Links REPL session `session` of the agent `agent`, at `root`, shown in
`buffer`, to its mirror (the module docs), and answers whether the
session is to run: not when `buffer` has closed, for which no mirror is
linked or made, nor when the mirror was stopped before any session of it
was linked (`relink`). -/
def link (session : Nat) (agent root : String) (tag : Option String) (buffer : Option Nat) :
    EditorM Bool := do
  if let some index := buffer then
    if ((← editorState).buffer? ⟨index⟩).isNone then
      return false
  match linkOf tag with
  | .record record =>
    match ← conversation? record with
    | some mirror =>
      let (mirror, runs) := relink mirror session buffer
      save mirror
      return runs
    | none =>
      if let some (_, held)← Acp.Table.locate? record then
        save (linked (ofRecord held) session buffer)
      return true
  | .mint =>
    -- An untagged restart starts afresh in the same buffer: it relinks the
    -- mirror shown there, never a second one.
    if let some index := buffer then
      if let some mirror := (← conversations).find? (·.buffer == some index) then
        let (mirror, runs) := relink mirror session buffer
        save mirror
        return runs
    let some workspace ← ReplApi.workspaceAt root | return true
    let number ← Acp.Table.mint
    discard <| Acp.Table.add { id := number, agent, location := workspace.location }
    save (linked { number, agent, location := workspace.location } session buffer)
    return true

/-- `acp-repl-opened <n> <loaded> <opened>` (the module docs). -/
def openedCommand (call : Call) : EditorM Unit := do
  let .nat session :: .bool loaded :: rest := call.arguments | return
  let some opened := Opened.ofArguments? rest | return
  stepMirror session (onOpened · session opened loaded)

/-- The arguments of `acp-repl-prompted` for the input `text` of REPL session
`session` and the agent's reply: its turn, if it began one, or its
refusal's words. -/
def promptedArguments (session : Nat) (text : String) (reply : Except String (Option Nat)) :
    List Argument :=
  [.nat session, .str text] ++
    match reply with
    | .ok (some turn) => [.nat turn]
    | .ok none => []
    | .error words => [.str words]

/-- `acp-repl-prompted <n> <text> [turn | refusal]` (the module docs). -/
def promptedCommand (call : Call) : EditorM Unit := do
  let .nat session :: .str text :: rest := call.arguments | return
  let reply : Except String (Option Nat) :=
    match rest with
    | [.nat turn] => .ok (some turn)
    | [.str words] => .error words
    | _ => .ok none
  stepMirror session (onPrompted · session text reply)

/-- `acp-repl-ended <n> <how>` (the module docs). -/
def endedCommand (call : Call) : EditorM Unit := do
  let [.nat session, .str how] := call.arguments | return
  stepMirror session (onEnded · session how)

end Acp.Repl
