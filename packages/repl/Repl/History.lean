import Editor.Store

/-!
# A backend's history of sent inputs, and the walk through it

What the localleader's `P` and `N` walk from a REPL buffer's input region
(docs/design/repl.md, "The history"). Pure: the effectful side
(`Repl.lean`, `walkHistory`) feeds these the backend's entries, the walk the
REPL holds and the region's text, and acts on the `Step`. The walk's rules
are lifted unchanged from acp's former conversation buffer's
(`Acp/Conversation/History.lean`, deleted in repl-mode phase 7); what it
walks is a stored
history instead of a conversation's items.

- **The history is kept per backend name** (`Entries`), across sessions
  and across a restart of the editor: the store `repl-history`
  (`historyStore`), with a codec, which the package registers kept across a
  restart. Its `lines` are the inputs sent, oldest first, and `sent`
  counts every send, so it grows on a resent duplicate too.
- **Consecutive duplicates collapse** to one entry (`Entries.push`); an
  input repeated apart is kept where it was sent. No input is blank, since
  the send refuses one. It is capped at `historyLimit` entries, the oldest
  dropped.
- **The walk** (`Walk`) holds the REPL's number, the backend's `sent` when
  it began (`count`), how far back from the newest entry it shows (`back`,
  at least 1), the region's text when it began (`draft`) and what it last
  put in the region (`shown`). It is kept in the unscoped store `repl-walk`
  (`walkStore`), by the REPL's number, and is not kept across a restart.
- **`previous`** steps one entry older while the held walk is live, and
  otherwise begins a fresh walk at the newest with the region as its
  draft; at the oldest entry, or with none, it is `noEarlier`.
  **`next`** steps one newer while the walk is live and `back > 1`, at
  `back = 1` puts the draft back and ends the walk, and with no live walk
  is `noNewer`.
- **A walk is live** (`Walk.live`) only while its count is the entries'
  `sent` and its `shown` is the region's text. So a send, or an edit in the
  region, ends it with no hook: the next `previous` begins again from the
  newest, an edited region becoming the draft, so an edit is never lost.

Pinned by `ReplTest.historyChecks`.
-/

namespace Repl.History

open Editor (Store Value)

/-- The most entries a backend's history keeps: the oldest are dropped past
it. -/
def historyLimit : Nat :=
  1000

/-- A backend's history (the module docs). -/
structure Entries where
  /-- The inputs sent, oldest first, consecutive duplicates collapsed. -/
  lines : Array String := #[]
  /-- How many inputs were sent, duplicates counted. -/
  sent : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- `entries` with `text` sent: the entry kept unless it is the newest
already, at most `limit` entries, the oldest dropped, and every send
counted (the module docs). -/
def Entries.push (entries : Entries) (text : String) (limit : Nat := historyLimit) : Entries :=
  let lines := if entries.lines.back? == some text then entries.lines else entries.lines.push text
  let lines := if lines.size > limit then lines.extract (lines.size - limit) lines.size else lines
  { lines, sent := entries.sent + 1 }

/-- `entries` as a tree, for its store: its lines, then its count. -/
def Entries.encode (entries : Entries) : Value :=
  .list [.list (entries.lines.toList.map .str), .nat entries.sent]

/-- The entries a tree stands for, if any. -/
def Entries.decode : Value → Option Entries
  | .list [.list lines, .nat sent] => do
    let lines ←
      lines.toArray.mapM fun
          | .str line => some line
          | _ => none
    return { lines, sent }
  | _ => none

/-- Every backend's history, by its name: the store `repl-history`, kept
across a restart (the module docs). -/
def historyStore : Store (Array (String × Entries)) :=
  { name := "repl-history", version := 1, initial := #[]
    encode := fun all =>
      .list (all.toList.map fun (backend, entries) => .list [.str backend, entries.encode])
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .list [.str backend, entries] => (Entries.decode entries).map (backend, ·)
          | _ => none
      | _ => none }

/-- The history of the backend `backend` in `all`; none sent if it has
none. -/
def entriesOf (all : Array (String × Entries)) (backend : String) : Entries :=
  ((all.find? (·.1 == backend)).map (·.2)).getD {}

/-- `all` with `text` sent to the backend `backend` (`Entries.push`). -/
def recorded (all : Array (String × Entries)) (backend text : String) : Array (String × Entries) :=
  let entries := (entriesOf all backend).push text
  if all.any (·.1 == backend) then
    all.map fun (name, held) => (name, if name == backend then entries else held)
  else all.push (backend, entries)

/-- A walk through a backend's history from one REPL's region (the module
docs). -/
structure Walk where
  /-- The REPL's number. -/
  number : Nat
  /-- The entries' `sent` when the walk began. -/
  count : Nat
  /-- How many entries back from the newest the shown one is, at least 1. -/
  back : Nat
  /-- The region's text when the walk began. -/
  draft : String
  /-- What the walk last put in the region. -/
  shown : String
  deriving DecidableEq, Repr, Inhabited

/-- Whether `walk` still stands over `entries` with the region holding
`region` (the module docs). -/
def Walk.live (walk : Walk) (entries : Entries) (region : String) : Bool :=
  walk.count == entries.sent && walk.shown == region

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

/-- The entry `back` from the newest of `lines`, if there is one. -/
private def entryBack? (lines : Array String) (back : Nat) : Option String :=
  if back == 0 || back > lines.size then none else lines[lines.size - back]?

/-- The previous-input press of the REPL `number` (the module docs). -/
def previous (number : Nat) (entries : Entries) (held : Option Walk) (region : String) : Step :=
  let walk : Walk :=
    match held with
    | some walk => if walk.live entries region then walk else fresh
    | none => fresh
  let back := if walk == fresh then 1 else walk.back + 1
  match entryBack? entries.lines back with
  | some text =>
    .show text
      (some
        { walk with
          back, shown := text })
  | none => .noEarlier
where fresh : Walk := { number, count := entries.sent, back := 0, draft := region, shown := region }

/-- The next-input press (the module docs). -/
def next (entries : Entries) (held : Option Walk) (region : String) : Step :=
  match held with
  | some walk =>
    if !walk.live entries region then .noNewer
    else
      if walk.back ≤ 1 then .show walk.draft none
      else
        match entryBack? entries.lines (walk.back - 1) with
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

/-- The walk each REPL's region holds, by the REPL's number: the unscoped
store `repl-walk`, not kept across a restart (the module docs). -/
def walkStore : Store (Array Walk) :=
  { name := "repl-walk", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map Walk.encode)
    decode := fun
      | .list items => items.toArray.mapM Walk.decode
      | _ => none }

end Repl.History
