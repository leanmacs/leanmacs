import Acp.Conversation.State
import Editor.Value

/-!
# A session's history of sent prompts, and the walk through it

What the localleader's `P` and `N` walk from a conversation's input region
(agent-chat-interface phase 8). Pure: the effectful side
(`Acp/Conversation.lean`, `walkHistory`) feeds these the conversation's
items, the walk it holds and the region's text, and acts on the `Step`.

- **The history is derived from the items, never stored again.**
  `entries items` is the texts of the conversation's `.prompt` items,
  oldest first, so it is per session by construction and lives as long as
  the conversation does: a reload keeps it, and a closed buffer or a
  restart loses it. A resumed session's replayed user messages are
  `.userMessage` items and are left out. Both send paths (`agent-prompt`
  and the region's `agent-send-input`) push a `.prompt` item, so both
  enter it.
- **Consecutive duplicates collapse** to one entry; a prompt repeated
  apart is kept where it was sent. No prompt is blank, since neither send
  path sends one, so no entry looks like an empty draft. There is no cap.
- **The walk** (`Walk`) holds the conversation's number, the count of
  sent prompts (`sentCount`, the raw `.prompt` items, which grow on every
  send even when the entries collapse a resent duplicate) when it began,
  how far back from the newest entry it shows (`back`, at least 1), the
  region's text when it began (`draft`) and what it last put in the
  region (`shown`).
- **`previous`** steps one entry older while the held walk is live, and
  otherwise begins a fresh walk at the newest with the region as its
  draft; at the oldest entry, or with none, it is `noEarlier`.
  **`next`** steps one newer while the walk is live and `back > 1`, at
  `back = 1` puts the draft back and ends the walk, and with no live walk
  is `noNewer`.
- **A walk is live** (`Walk.live`) only while its count is the
  conversation's `sentCount` and its `shown` is the region's text. So a
  send by either path, or an edit in the region, ends it with no hook: the
  next `previous` begins again from the newest, an edited region becoming
  the draft, so an edit is never lost.

Pinned by `AcpTest.historyChecks`.
-/

namespace Acp.Conversation.History

open Editor (Value)

/-- The history of `items`: their prompts' texts, oldest first, consecutive
duplicates collapsed (the module docs). -/
def entries (items : Array Item) : Array String :=
  items.foldl
    (fun entries item =>
      match item with
      | .prompt text _ => if entries.back? == some text then entries else entries.push text
      | _ => entries)
    #[]

/-- How many prompts `items` holds, duplicates counted. -/
def sentCount (items : Array Item) : Nat :=
  items.foldl
    (fun count item =>
      match item with
      | .prompt .. => count + 1
      | _ => count)
    0

/-- A walk through a conversation's history (the module docs). -/
structure Walk where
  /-- The conversation's number. -/
  number : Nat
  /-- The conversation's `sentCount` when the walk began. -/
  count : Nat
  /-- How many entries back from the newest the shown one is, at least 1. -/
  back : Nat
  /-- The region's text when the walk began. -/
  draft : String
  /-- What the walk last put in the region. -/
  shown : String
  deriving DecidableEq, Repr, Inhabited

/-- Whether `walk` still stands over `items` with the region holding
`region` (the module docs). -/
def Walk.live (walk : Walk) (items : Array Item) (region : String) : Bool :=
  walk.count == sentCount items && walk.shown == region

/-- What a press does: show `text` in the region and hold `walk` (none ends
the walk), or a refusal that leaves the region and the walk as they are. -/
inductive Step where
  /-- Put `text` in the region and hold `walk`, none ending the walk. -/
  | show (text : String) (walk : Option Walk)
  /-- Previous refused: no earlier entry. -/
  | noEarlier
  /-- Next refused: no live walk to step newer in. -/
  | noNewer
  deriving DecidableEq, Repr

/-- The entry `back` from the newest of `entries`, if there is one. -/
private def entryBack? (entries : Array String) (back : Nat) : Option String :=
  if back == 0 || back > entries.size then none else entries[entries.size - back]?

/-- The previous-prompt press on the conversation `number` (the module
docs). -/
def previous (number : Nat) (items : Array Item) (held : Option Walk) (region : String) : Step :=
  let entries := entries items
  let walk : Walk :=
    match held with
    | some walk => if walk.live items region then walk else fresh
    | none => fresh
  let back := if walk == fresh then 1 else walk.back + 1
  match entryBack? entries back with
  | some text =>
    .show text
      (some
        { walk with
          back, shown := text })
  | none => .noEarlier
where fresh : Walk :=
    { number, count := sentCount items, back := 0, draft := region, shown := region }

/-- The next-prompt press (the module docs). -/
def next (items : Array Item) (held : Option Walk) (region : String) : Step :=
  match held with
  | some walk =>
    if !walk.live items region then .noNewer
    else
      if walk.back ≤ 1 then .show walk.draft none
      else
        match entryBack? (entries items) (walk.back - 1) with
        | some text =>
          .show text
            (some
              { walk with
                back := walk.back - 1, shown := text })
        | none => .noNewer
  | none => .noNewer

/-- `walk` as a tree, for its store. -/
def Walk.encode (walk : Walk) : Value :=
  .list [.nat walk.number, .nat walk.count, .nat walk.back, .str walk.draft, .str walk.shown]

/-- The walk a tree stands for, if any. -/
def Walk.decode : Value → Option Walk
  | .list [.nat number, .nat count, .nat back, .str draft, .str shown] =>
    some { number, count, back, draft, shown }
  | _ => none

end Acp.Conversation.History
