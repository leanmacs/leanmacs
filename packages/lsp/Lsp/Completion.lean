import Editor.Completion
import Editor.Store
import Lsp.Session.State
import LspApi.Completion

/-!
# Completions at point, pure

Every rule of the completion the package `lsp` answers at point
(`docs/design/language-servers.md`, "Completions at point, as built"), as
pure data the editor side (`Lsp/Completion/Listed.lean` and `Lsp/Session.lean`)
reads and writes.

## The names

The at-point source `lsp` (`atPointName`) answers the identifier before the
cursor, completed from the completion source `lsp` (`sourceName`, of the
category `lsp`), which answers later from the job `lsp-complete`
(`jobName`) and is asked again as the text changes while its last answer
was incomplete (`Reask.whileIncomplete`).

## What an ask carries

The protocol's request cannot carry the session at point it was asked for,
so lsp keeps it: the unscoped store `lsp-completion`, version 1 (`store`),
holds the next ticket, the completion asked and not yet answered
(`Asked`): its ticket, its session's key and run, the window's view, its
buffer, the offsets of the region's start and of the cursor, the asking
source's index and generation, the region as the server's range, and the
line's text before the cursor; and the answer last delivered (`Delivered`),
with the item each listed candidate came from, so a resolve names it. A
new ask replaces the one asked before: the service withdraws its request
anyway.

## What an answer comes to

`verdict`: an answer is listed only when the session at point it was asked
for is still open in the same view on the same buffer, its region starts at
the same offset, and the cursor is at the region's end; otherwise it is
dropped, and the source is answered with nothing. Typing in the region
keeps all three, so the core matches a complete answer against the typed
text; a cursor moved inside the region, an edit before it, or another
buffer drops the answer.

## A resolve

When the session at point's choice lands on a candidate the delivered
answer listed with no documentation, not resolved yet and with no resolve
pending, the reconciler asks a resolve of its item (`Delivered.toResolve`),
and its answer documents the candidate (`Delivered.resolved`).

Pinned by `LspTest.completionChecks`.
-/

namespace Lsp.Completion

open Editor

/-- The name of the at-point source. -/
def atPointName : String :=
  "lsp"

/-- The name of the completion source, which is also its candidates'
group. -/
def sourceName : String :=
  "lsp"

/-- The category of the completion source. -/
def category : String :=
  "lsp"

/-- The name of the job that hands an order to the editor thread. -/
def jobName : String :=
  "lsp-complete"

/-- The completion source `lsp`: answered later, by the job `lsp-complete`,
asked again with no pause while its last answer was incomplete. -/
def source : Editor.Completion.Source :=
  Editor.Completion.Source.answeringLater sourceName category jobName (.whileIncomplete 0)

/-- The completion asked and not yet answered (the module docs, "What an ask
carries"). -/
structure Asked where
  /-- Its ticket. -/
  ticket : Nat
  /-- The session it was asked of. -/
  key : Session.Key
  /-- That session's run. -/
  run : Nat
  /-- The view of the session at point it was asked for. -/
  view : Nat
  /-- The buffer that view showed. -/
  buffer : Nat
  /-- The offset of the region's start. -/
  start : Nat
  /-- The cursor's offset. -/
  cursor : Nat
  /-- The asking source's index in the session's sources. -/
  index : Nat
  /-- The asking source's generation. -/
  generation : Nat
  /-- The region, the identifier before the cursor, as the server's
  range. -/
  region : LspApi.Range
  /-- The line's text before the cursor. -/
  before : String
  deriving DecidableEq, Repr, Inhabited

/-- The answer last delivered, whose items a resolve names (the module
docs, "A resolve"). -/
structure Delivered where
  /-- The ticket of the completion it answered. -/
  ticket : Nat
  /-- The session it was asked of. -/
  key : Session.Key
  /-- That session's run. -/
  run : Nat
  /-- The view of the session at point it was delivered to. -/
  view : Nat
  /-- The source's index there. -/
  index : Nat
  /-- The source's generation. -/
  generation : Nat
  /-- The item of the answer each delivered candidate came from, by the
  candidate's position. -/
  items : Array Nat
  /-- The positions of the candidates a resolve was asked for. -/
  resolved : Array Nat := #[]
  /-- The resolve pending: its ticket and the candidate's position. -/
  pending : Option (Nat × Nat) := none
  deriving DecidableEq, Repr, Inhabited

/-- What the store keeps. -/
structure Kept where
  /-- The next ticket. -/
  next : Nat := 1
  /-- The completion asked and not yet answered, if one is. -/
  asked : Option Asked := none
  /-- The answer last delivered, if one was. -/
  delivered : Option Delivered := none
  deriving DecidableEq, Repr, Inhabited

/-- Where a session at point is now: its view, its buffer, its region's
offsets and the cursor's. -/
structure Now where
  /-- Its view. -/
  view : Nat
  /-- The buffer it completes in. -/
  buffer : Nat
  /-- The offset of its region's start. -/
  start : Nat
  /-- The offset of its region's end. -/
  stop : Nat
  /-- The cursor's offset. -/
  cursor : Nat
  deriving DecidableEq, Repr, Inhabited

/-- What an answer comes to. -/
inductive Verdict where
  /-- Its candidates are listed. -/
  | list
  /-- It is dropped, and the source answered with nothing. -/
  | drop
  deriving DecidableEq, Repr, Inhabited

/-- What the answer to `asked` comes to, with the session at point where
`now` says, or none open (the module docs, "What an answer comes to"). -/
def verdict (asked : Asked) : Option Now → Verdict
  | some now =>
    if
        now.view == asked.view && now.buffer == asked.buffer && now.start == asked.start &&
          now.cursor == now.stop then
      .list
    else .drop
  | none => .drop

/-- The candidates of `answer` for `asked`, each with the index of the item
it came from: each item mapped by `LspApi.Completion.Item.candidate`, those
that give none left out. -/
def candidates (asked : Asked) (encoding : LspApi.Encoding) (answer : LspApi.Completion.Answer) :
    Array (Editor.Completion.Candidate × Nat) :=
  answer.items.zipIdx.filterMap fun (item, index) =>
    (item.candidate asked.region asked.before encoding).map (·, index)

/-- The item a resolve of the candidate at `position` names, when the
candidate has `documented` documentation or not: none when it has, when it
was resolved before, when a resolve is pending, or when no item is at that
position. -/
def Delivered.toResolve (delivered : Delivered) (position : Nat) (documented : Bool) : Option Nat :=
  if documented || delivered.resolved.contains position || delivered.pending.isSome then none
  else delivered.items[position]?

/-- `delivered` once the resolve of the candidate at `position` is asked with
`ticket`. -/
def Delivered.asking (delivered : Delivered) (ticket position : Nat) : Delivered :=
  { delivered with
    resolved := delivered.resolved.push position, pending := some (ticket, position) }

/-- The candidate's position the resolve answered with `ticket` documents,
and `delivered` with it no longer pending; none when it is not the resolve
pending. -/
def Delivered.resolved? (delivered : Delivered) (ticket : Nat) : Option (Nat × Delivered) := do
  let (pending, position) ← delivered.pending
  guard (pending == ticket)
  return (position, { delivered with pending := none })

/-- A range as a tree: its four numbers. -/
def encodeRange (range : LspApi.Range) : Value :=
  .list
    [.nat range.start.line, .nat range.start.character, .nat range.stop.line,
      .nat range.stop.character]

/-- The range a tree is, if it is one. -/
def decodeRange : Value → Option LspApi.Range
  | .list [.nat line, .nat character, .nat stopLine, .nat stopCharacter] =>
    some { start := { line, character }, stop := { line := stopLine, character := stopCharacter } }
  | _ => none

/-- The completion asked, as a tree. -/
def Asked.encode (asked : Asked) : Value :=
  .list
    [.nat asked.ticket, .str asked.key.language, .str asked.key.root, .nat asked.run,
      .nat asked.view, .nat asked.buffer, .nat asked.start, .nat asked.cursor, .nat asked.index,
      .nat asked.generation, encodeRange asked.region, .str asked.before]

/-- The completion asked a tree is (`Asked.encode`), if it is one. -/
def Asked.decode : Value → Option Asked
  |
  .list
      [.nat ticket, .str language, .str root, .nat run, .nat view, .nat buffer, .nat start,
        .nat cursor, .nat index, .nat generation, region, .str before] =>
    do
    return {
        ticket, key := { language, root }, run, view, buffer, start, cursor, index, generation
        region := ← decodeRange region, before }
  | _ => none

/-- A list of numbers as a tree. -/
def encodeNats (values : Array Nat) : Value :=
  .list (values.toList.map Value.nat)

/-- The list of numbers a tree is, if it is one. -/
def decodeNats : Value → Option (Array Nat)
  | .list values =>
    (values.mapM fun (value : Value) =>
          match value with
          | .nat value => some value
          | _ => none).map
      List.toArray
  | _ => none

/-- The answer delivered, as a tree. -/
def Delivered.encode (delivered : Delivered) : Value :=
  .list
    [.nat delivered.ticket, .str delivered.key.language, .str delivered.key.root,
      .nat delivered.run, .nat delivered.view, .nat delivered.index, .nat delivered.generation,
      encodeNats delivered.items, encodeNats delivered.resolved,
      match delivered.pending with
      | none => .null
      | some (ticket, position) => .list [.nat ticket, .nat position]]

/-- The answer delivered a tree is (`Delivered.encode`), if it is one. -/
def Delivered.decode : Value → Option Delivered
  |
  .list
      [.nat ticket, .str language, .str root, .nat run, .nat view, .nat index, .nat generation,
        items, resolved, pending] =>
    do
    let pending ←
      match pending with
      | .null =>
        some none
      | .list [.nat ticket, .nat position] =>
        some (some (ticket, position))
      | _ =>
        none
    return {
        ticket, key := { language, root }, run, view, index, generation
        items := ← decodeNats items, resolved := ← decodeNats resolved, pending }
  | _ => none

/-- An optional tree, decoded by `decode`: `null` is none. -/
def decodeOptional {α : Type} (decode : Value → Option α) : Value → Option (Option α)
  | .null => some none
  | tree => (decode tree).map some

/-- What is kept of the completions, in the unscoped store. -/
def store : Editor.Store Kept :=
  { name := "lsp-completion", version := 1, initial := {}
    encode := fun kept =>
      .list
        [.nat kept.next, (kept.asked.map Asked.encode).getD .null,
          (kept.delivered.map Delivered.encode).getD .null]
    decode := fun tree =>
      match tree with
      | .list [.nat next, asked, delivered] => do
        return {
            next, asked := ← decodeOptional Asked.decode asked
            delivered := ← decodeOptional Delivered.decode delivered }
      | _ => none }

end Lsp.Completion
