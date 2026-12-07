import Editor.Store
import Editor.Value
import Repl.Render
import Std.Data.HashMap

/-!
# Redrawing a REPL buffer item by item

What a REPL buffer shows is kept as extents (`Shown`): the REPL's number,
the key of each piece of its generated part (`Repl/Render.lean`, "Pieces")
with the byte length and row count each took as last written, and the keys
the last redraw wrote. It is plain data, never rich text, so the store that
keeps it encodes it as a tree (`Shown.encode`, `shownStore`), and no
rich-text description is serialised. Pure.

Moved from acp's former `Acp/Conversation/Redraw.lean` (deleted in
repl-mode phase 7) and generalised from a
conversation's header and agent items to the pieces of a transcript of
repl-api items: pieces in place of a header and items, piece keys in place
of indices, an insertion at the next kept piece in place of the
transcript's end, and no set of tool calls shown whole.

Each call that plans takes the generated part's length, `generatedLength`
(`BufferId.generatedEnd`): the transcript, then the input region's marker
(`Input.marker`). The input region after the marker is the core's editable
tail, which no write reaches; the marker is written by `whole` alone.

- **`whole`** is one write of every piece and the marker over the whole
  generated part, every piece's key written: a buffer's first write, and
  the fallback. An empty transcript's is the marker alone, and its record
  holds the one empty queue piece.
- **Agreement** (`Shown.agrees`). A record agrees when it is of the REPL's
  number, its keys are the previous transcript's pieces' keys, and its
  byte total plus the marker's is the generated part's length. Otherwise
  the plan is `whole`.
- **The walk** (`plan`). The next pieces are walked against the previous
  ones by key: a previous piece of equal source, in order, is kept and
  written nowhere (`kept`). Every maximal run of removed, changed or new
  pieces between two kept ones is one write: the previous bytes of the
  run are rewritten with the run's new pieces. So a replace or an append is
  one write over exactly the item's extent; a new item is an insertion at
  the next kept piece's start, before the queue's rows and the marker; and
  `repl-clear` is a deletion. A run whose previous bytes are none and whose
  new pieces are all blank (`Piece.blank`) is no write.
- **Order.** The writes are in descending start, so each one's offsets are
  those of the text before it; applied in order with
  `BufferId.spliceRichText` (the splice rule, `RichText.splice`) they give
  what `whole` gives, every part included.
- **`renders`** names the pieces a redraw writes, in order: every piece for
  `whole`, and otherwise each piece of a run that is written. `plan` writes
  exactly these and records them (`Shown.wrote`), so one definition says
  both what is rendered and what is written.
- **`layoutFor`** is where things are in the buffer of a transcript whose
  record is `shown?` (`Render.Positions`): read from the record's extents
  when it describes the transcript (`Shown.describes`: its number and its
  keys), and otherwise from a fresh render, as acp's former `rowMapFor` and
  `startsFor` read theirs.

Pinned by `ReplTest.redrawChecks`, `layoutFor` by `ReplTest.layoutForChecks`;
the positions a send's landing and the turn keys read after a rendered
Markdown item, in the buffer, by the linked test's `renderedChecks`.
-/

namespace Repl.Redraw

open Repl.Render
open Editor (RichText Store Value)

/-- What one piece of a REPL buffer takes: its bytes and its rows. -/
structure Extent where
  /-- Its byte length. -/
  bytes : Nat
  /-- Its row count. -/
  rows : Nat
  deriving DecidableEq, Repr, Inhabited

/-- The extent of `piece`, a text of rows each ended by a line feed. -/
def Extent.of (piece : RichText) : Extent :=
  { bytes := piece.text.utf8ByteSize, rows := (piece.text.toList.filter (· == '\n')).length }

/-- What a REPL buffer shows, as extents (the module docs). -/
structure Shown where
  /-- The REPL's number. -/
  number : Nat
  /-- The key of each piece, in order. -/
  keys : Array Piece.Key
  /-- The extent of each piece, in order. -/
  extents : Array Extent
  /-- The keys of the pieces the last redraw wrote, in order. -/
  wrote : Array Piece.Key := #[]
  deriving DecidableEq, Repr, Inhabited

/-- The byte length of the transcript `shown` says the buffer holds. -/
def Shown.length (shown : Shown) : Nat :=
  shown.extents.foldl (fun total extent => total + extent.bytes) 0

/-- Whether `shown` agrees with the REPL `number`'s buffer showing the pieces
`previous` over a generated part of `generatedLength` bytes (the module
docs, "Agreement"). -/
def Shown.agrees (shown : Shown) (number : Nat) (previous : Array Piece) (generatedLength : Nat) :
    Bool :=
  shown.number == number && shown.keys == previous.map (·.key) &&
    shown.length + Input.markerBytes == generatedLength

/-- Whether `shown` is a record of the REPL `number` showing `pieces`: of its
number and its pieces' keys. -/
def Shown.describes (shown : Shown) (number : Nat) (pieces : Array Piece) : Bool :=
  shown.number == number && shown.keys == pieces.map (·.key)

/-- One write of a plan: the held bytes `start` to `stop` are written from
`piece` (`BufferId.spliceRichText`). -/
structure Write where
  /-- The first byte written, of the text before the write. -/
  start : Nat
  /-- The byte the written range stops at, of the text before the write. -/
  stop : Nat
  /-- What is written there. -/
  piece : RichText
  deriving DecidableEq, Repr

/-- A redraw's writes, in descending start, and what the buffer shows once
they are made. -/
structure Plan where
  /-- The writes, each one's offsets those of the text before it. -/
  writes : Array Write
  /-- What the buffer shows after them. -/
  shown : Shown
  deriving Repr

/-- One write of the whole of `transcript`, its Markdown from `rendered`, then
the marker, over a generated part of `generatedLength` bytes, every piece
written, for the REPL `number` (the module docs). -/
def whole (number : Nat) (rendered : Rendered) (transcript : Transcript) (generatedLength : Nat) :
    Plan :=
  let pieces := Render.pieces transcript
  let rows := pieces.map (pieceRows rendered)
  { writes :=
      #[{ start := 0, stop := generatedLength
          piece := (rows.foldl RichText.append {}).append Input.marker }]
    shown :=
      { number, keys := pieces.map (·.key), extents := rows.map .of
        wrote := pieces.map (·.key) } }

/-- The pairs of indices, of `previous` and of `next`, of the pieces the walk
keeps: a piece of `next` whose key a piece of `previous` has, of equal
source and after the last kept one, in order (the module docs, "The
walk"). -/
def kept (previous next : Array Piece) : Array (Nat × Nat) :=
  Id.run do
    let index : Std.HashMap Piece.Key Nat :=
      previous.zipIdx.foldl (fun index (piece, at_) => index.insert piece.key at_) {}
    let mut pairs : Array (Nat × Nat) := #[]
    let mut after := 0
    for (piece, at_) in next.zipIdx do
      if let some held := index[piece.key]? then
        if after ≤ held && previous[held]? == some piece then
          pairs := pairs.push (held, at_)
          after := held + 1
    return pairs

/-- A run of the walk: the previous pieces `[from, to)` replaced by the next
pieces `[nextFrom, nextTo)`, and whether a piece of either side is there. -/
structure Run where
  /-- The first previous piece it replaces. -/
  «from» : Nat
  /-- The previous piece it stops before. -/
  to : Nat
  /-- The first next piece it writes. -/
  nextFrom : Nat
  /-- The next piece it stops before. -/
  nextTo : Nat
  deriving DecidableEq, Repr

/-- Every run of the walk from `previous` to `next`, in order, each between
two kept pieces, the first from the start and the last to the end; a run of
no piece on either side is left out. -/
def runs (previous next : Array Piece) : Array Run :=
  Id.run do
    let mut out : Array Run := #[]
    let mut at_ := (0, 0)
    for (held, fresh) in (kept previous next).push (previous.size, next.size) do
      if at_.1 < held || at_.2 < fresh then
        out := out.push { «from» := at_.1, to := held, nextFrom := at_.2, nextTo := fresh }
      at_ := (held + 1, fresh + 1)
    return out

/-- The byte each piece of `shown` starts at, and its total last. -/
def starts (shown : Shown) : Array Nat :=
  shown.extents.foldl (fun starts extent => starts.push (starts.back?.getD 0 + extent.bytes)) #[0]

/-- Whether `run` writes: its previous bytes, `start` to `stop`, are some, or a
new piece of it is not blank (the module docs, "The walk"). -/
def Run.writes (run : Run) (next : Array Piece) (start stop : Nat) : Bool :=
  start < stop || !((next.extract run.nextFrom run.nextTo).all (·.blank))

/-- The pieces a redraw from `previous`, shown as `shown` says over a
generated part of `generatedLength` bytes, to `next` writes, of the REPL
`number`: every piece when there is no previous or no record, or the record
disagrees (`whole`), and otherwise the pieces of each run that writes, in
order (the module docs). -/
def renders (previous : Option Transcript) (shown : Option Shown) (number : Nat) (next : Transcript)
    (generatedLength : Nat) : Array Piece.Key :=
  let fresh := Render.pieces next
  match previous, shown with
  | some previous, some shown =>
    let held := Render.pieces previous
    if !shown.agrees number held generatedLength then fresh.map (·.key)
    else
      let starts := starts shown
      (runs held fresh).foldl
        (fun keys run =>
          if run.writes fresh (starts[run.from]?.getD 0) (starts[run.to]?.getD 0) then
            keys ++ (fresh.extract run.nextFrom run.nextTo).map (·.key)
          else keys)
        #[]
  | _, _ => fresh.map (·.key)

/-- The writes that take the REPL `number`'s buffer, showing `previous` as
`shown` says over a generated part of `generatedLength` bytes, to `next`,
its Markdown from `rendered` (the module docs). -/
def plan (rendered : Rendered) (previous : Option Transcript) (shown : Option Shown) (number : Nat)
    (next : Transcript) (generatedLength : Nat) : Plan :=
  match previous, shown with
  | some previous, some record =>
    let held := Render.pieces previous
    if !record.agrees number held generatedLength then whole number rendered next generatedLength
    else
      Id.run do
        let fresh := Render.pieces next
        let starts := starts record
        let keptAt : Std.HashMap Nat Nat :=
          (kept held fresh).foldl (fun map (before, after) => map.insert after before) {}
        let mut writes : Array Write := #[]
        let mut wrote : Array Piece.Key := #[]
        let mut written : Std.HashMap Nat Extent := {}
        for run in runs held fresh do
          let start := starts[run.from]?.getD 0
          let stop := starts[run.to]?.getD start
          let pieces := fresh.extract run.nextFrom run.nextTo
          let rows := pieces.map (pieceRows rendered)
          for (piece, at_) in rows.zipIdx do
            written := written.insert (run.nextFrom + at_) (.of piece)
          if run.writes fresh start stop then
            writes := writes.push { start, stop, piece := rows.foldl RichText.append {} }
            wrote := wrote ++ pieces.map (·.key)
        let extents :=
          (Array.range fresh.size).map fun at_ =>
            match keptAt[at_]? with
            | some before => record.extents[before]?.getD { bytes := 0, rows := 0 }
            | none => written.getD at_ { bytes := 0, rows := 0 }
        return {
            writes := writes.reverse
            shown := { number, keys := fresh.map (·.key), extents, wrote } }
  | _, _ => whole number rendered next generatedLength

/-- Where things are in the REPL `number`'s buffer showing `transcript`, whose
record is `shown?`: read from the record's extents when it describes the
transcript, and from a fresh render, its Markdown from `rendered`, otherwise
(the module docs). -/
def layoutFor (rendered : Rendered) (number : Nat) (transcript : Transcript)
    (shown? : Option Shown) : Positions :=
  let pieces := Render.pieces transcript
  match shown? with
  | some shown =>
    if shown.describes number pieces then layoutOf pieces (shown.extents.map (·.bytes))
    else (layout transcript rendered).toPositions
  | none => (layout transcript rendered).toPositions

/-! ## The store -/

/-- A piece's key as a tree. -/
def keyValue : Piece.Key → Value
  | .input turn => .list [.str "input", .nat turn]
  | .item key => .list [.str "item", .str key]
  | .ending turn => .list [.str "ending", .nat turn]
  | .note index => .list [.str "note", .nat index]
  | .queue => .list [.str "queue"]

/-- The key a tree stands for, if any. -/
def keyOf? : Value → Option Piece.Key
  | .list [.str "input", .nat turn] => some (.input turn)
  | .list [.str "item", .str key] => some (.item key)
  | .list [.str "ending", .nat turn] => some (.ending turn)
  | .list [.str "note", .nat index] => some (.note index)
  | .list [.str "queue"] => some .queue
  | _ => none

/-- An extent as a tree: its bytes and its rows. -/
def Extent.encode (extent : Extent) : Value :=
  .list [.nat extent.bytes, .nat extent.rows]

/-- The extent a tree stands for, if any. -/
def Extent.decode : Value → Option Extent
  | .list [.nat bytes, .nat rows] => some { bytes, rows }
  | _ => none

/-- A record as a tree: its number, its keys, its extents and what it wrote. -/
def Shown.encode (shown : Shown) : Value :=
  .list
    [.nat shown.number, .list (shown.keys.toList.map keyValue),
      .list (shown.extents.toList.map Extent.encode), .list (shown.wrote.toList.map keyValue)]

/-- The record a tree stands for, if any. -/
def Shown.decode : Value → Option Shown
  | .list [.nat number, .list keys, .list extents, .list wrote] => do
    let keys ← keys.toArray.mapM keyOf?
    let extents ← extents.toArray.mapM Extent.decode
    let wrote ← wrote.toArray.mapM keyOf?
    if keys.size != extents.size then
      none
    return { number, keys, extents, wrote }
  | _ => none

/-- Every REPL buffer's record of what it shows, in the unscoped store
`repl-shown`, written by each redraw and not kept across a restart, as the
records of `repl-sessions` are not. -/
def shownStore : Store (Array Shown) :=
  { name := "repl-shown", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map Shown.encode)
    decode := fun
      | .list items => items.toArray.mapM Shown.decode
      | _ => none }

end Repl.Redraw
