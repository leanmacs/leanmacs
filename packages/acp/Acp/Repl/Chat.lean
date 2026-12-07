import Acp.Conversation.State
import AgentsApi.Table

/-!
# The chat on the REPL: the opener's tag and the mirror conversation

An agent's chat is a REPL buffer on acp's backend (docs/design/agent-hosting.md,
"The chat on the REPL, as built"). Every REPL session of acp's backend has
one mirror conversation in acp's store (`Acp.Conversation.store`), kept on
the editor thread so the agent table, the agents list, the queue, the
settings transient, `agent-set-option` and the mode-line segment read it
synchronously, as they read the chat's. This module is what is pure of it:

- **The tag** (`Tag`): what `agent-start` hands the REPL in its open
  request (`ReplApi.Open.tag`), which the REPL hands every start of its
  sessions unchanged (`ReplApi.Start.tag`): the agent table's record the
  session belongs to and the agent it runs, as `<record> <agent>`.
- **The link** (`linked`, `relink`): the open of REPL session `n` in a buffer links
  the record's mirror to that session and that buffer: a restart's new
  session relinks the same mirror, its ending forgotten. An untagged open
  (a typed `:repl claude-code`) has a record minted for it (`Link.mint`),
  unless its buffer already shows a mirror, as after the REPL's restart,
  which relinks that one.
- **The posts** of the backend's jobs, each a pure step of the mirror and
  the agent table's changes it gives, the chat's: `onOpened` (`opened` or
  `resumed`), `onEvents` (the batch applied, heard at its time, each event),
  `onPrompted` (the prompt and the agent's reply, `prompted` then `sent`) and
  `onEnded` (the end noted, `stopped`); a batch that ends the session
  closes its pending requests and gives `stopped` too, as the chat's end
  of its session job did. An ended mirror takes none of them
  (`none`): a late post of a session that has ended changes nothing.
- **Before the link**: a mirror is a REPL buffer's (`chat`) from the
  moment the REPL is asked for its buffer, so its buffer's commands are the
  REPL's aliases before any session is linked. `agent-stop` there ends it
  at once (`onStoppedUnlinked`), and the open then posted keeps it ended,
  naming its session, which is stopped and never run (`relink`); a mirror
  never stopped, or a restart's, ended by its old session, is linked and
  run.

Pinned by `AcpTest.replChatChecks`.
-/

namespace Acp.Repl

open AgentsApi

/-- The opener's tag (the module docs): the agent table's record and the
agent's name. -/
structure Tag where
  /-- The agent table's record, which is the mirror's number. -/
  record : Nat
  /-- The name of the agent the session runs. -/
  agent : String
  deriving DecidableEq, Repr, Inhabited

/-- `tag` as text: `<record> <agent>`. -/
def Tag.encode (tag : Tag) : String :=
  s!"{tag.record} {tag.agent}"

/-- The tag `text` is (`Tag.encode`), if it is one: a record's number, a
space, and a non-empty agent's name. -/
def Tag.decode? (text : String) : Option Tag :=
  match text.splitOn " " with
  | record :: rest@(_ :: _) => do
    let record ← record.toNat?
    let agent := " ".intercalate rest
    if agent.isEmpty then
      none
    else
      some { record, agent }
  | _ => none

/-- What an open of a REPL session asks of the mirrors. -/
inductive Link where
  /-- Link the mirror of the record `record`. -/
  | record (record : Nat)
  /-- Mint a record, and a mirror of it, for the session. -/
  | mint
  deriving DecidableEq, Repr

/-- What an open with the tag `tag` asks (the module docs). -/
def linkOf (tag : Option String) : Link :=
  match tag.bind Tag.decode? with
  | some tag => .record tag.record
  | none => .mint

/-- `mirror` linked to REPL session `session` shown in `buffer`: its
session's end forgotten, as a restart's new session starts (the module
docs). -/
def linked (mirror : Conversation) (session : Nat) (buffer : Option Nat) : Conversation :=
  { mirror with
    repl := some session, buffer := buffer.orElse fun _ => mirror.buffer, ended := none
    turn := none, awaiting := false, chat := true }

/-- What the open of REPL session `session` shown in `buffer` does to the
mirror `mirror` it links, and whether the session is run (the module
docs): a mirror stopped before any session of it was linked (`agent-stop`
in its buffer before the open was posted) stays ended, now naming the
session, which is stopped and never run (`false`); any other is linked
(`linked`) and run. -/
def relink (mirror : Conversation) (session : Nat) (buffer : Option Nat) : Conversation × Bool :=
  if mirror.repl.isNone && mirror.ended.isSome then
    ({ mirror with
        repl := some session, buffer := buffer.orElse fun _ => mirror.buffer, chat := true },
      false)
  else (linked mirror session buffer, true)

/-- The mirror `mirror` of REPL session `session`, unless it has ended or it
mirrors another session. -/
def live? (mirror : Conversation) (session : Nat) : Option Conversation :=
  if mirror.repl == some session && mirror.ended.isNone then some mirror else none

/-- `acp-repl-opened`: the session opened, `opened`, loaded from the agent's
store or not, and the agent table's change. -/
def onOpened (mirror : Conversation) (session : Nat) (opened : Opened) (loaded : Bool) :
    Option (Conversation × Array Change) := do
  let mirror ← live? mirror session
  return (mirror.opened opened loaded,
      #[if loaded then .resumed opened.sessionId else .opened opened.sessionId])

/-- `acp-repl-events`: the batch `batch`, taken at `time` on the job clock,
applied, and the agent table's changes: heard at `time`, then each event,
and `stopped` with its pending requests closed when the batch ends the
session. -/
def onEvents (mirror : Conversation) (session : Nat) (time : Nat) (batch : Batch) :
    Option (Conversation × Array Change) := do
  let mirror ← live? mirror session
  let applied := mirror.applyBatch batch
  let changes := #[.heardAt time] ++ batch.events.map .event
  let ending :=
    batch.events.findSome? fun event =>
      match event with
      | .ended how => some how
      | _ => none
  match ending with
  | some how =>
    return (applied.closePending, changes.push (.stopped how.describe))
  | none =>
    return (applied, changes)

/-- `acp-repl-prompted`: the input `text` handed to the agent, and its reply:
the turn it began, or the agent's refusal; and the agent table's changes. -/
def onPrompted (mirror : Conversation) (session : Nat) (text : String)
    (reply : Except String (Option Nat)) : Option (Conversation × Array Change) := do
  let mirror ← live? mirror session
  let prompted := mirror.prompted text
  match reply with
  | .ok (some turn) =>
    return (prompted.sent turn, #[.prompted, .sent (some turn)])
  | .ok none =>
    return ({ prompted with awaiting := false }, #[.prompted, .sent none])
  | .error words =>
    return ({ prompted with awaiting := false }.noted words, #[.prompted, .sent none])

/-- `acp-repl-sent` of an answer the agent took: the request `ticket`
answered `option`, and the agent table's change. -/
def onAnswered (mirror : Conversation) (session ticket : Nat) (option : String) :
    Option (Conversation × Array Change) := do
  let mirror ← live? mirror session
  return (mirror.answered ticket option, #[.answered ticket])

/-- `mirror` ended as `how` says, its pending requests closed, and the agent
table's change. -/
def endedAs (mirror : Conversation) (how : String) : Conversation × Array Change :=
  ({ mirror.closePending with
          ended := some how, turn := none, awaiting := false }.noted
      s!"session ended: {how}",
    #[.stopped how])

/-- `acp-repl-ended`: the session ended, as `how` says, its pending requests
closed, and the agent table's change. -/
def onEnded (mirror : Conversation) (session : Nat) (how : String) :
    Option (Conversation × Array Change) := do
  let mirror ← live? mirror session
  return endedAs mirror how

/-- `agent-stop` in a REPL buffer before any session of its mirror `mirror`
was linked: the mirror ended now, as `how` says, and the agent table's
change; the open, once posted, stops its session (`relink`). None for a
mirror that is linked or has ended. -/
def onStoppedUnlinked (mirror : Conversation) (how : String) :
    Option (Conversation × Array Change) :=
  if mirror.repl.isNone && mirror.ended.isNone then some (endedAs mirror how) else none

end Acp.Repl
