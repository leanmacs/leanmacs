import Acp.Conversation.Input
import Acp.Conversation.Render
import Editor.Value

/-!
# Redrawing a conversation's buffer item by item

What a conversation's buffer shows is kept as extents (`Shown`): the byte
length and row count of the header, with its empty row, and of each item,
as last written, with which items the last redraw wrote. It is plain `Nat`
data, never rich text, so the store that keeps it encodes it as a tree of
numbers (`Shown.encode`, `Acp.Conversation.shownStore`), and the rich-text
description itself is never serialised (`docs/design/text-and-display.md`,
"An in-process value, not a wire format"). Pure.

Each call that renders takes the conversation's rendered Markdown
(`Rendered`, `Acp/Conversation/Render.lean`), the description of each
prompt and message it writes, which the effectful side fills for exactly
the items `renders` names. A changed message is still written over its
whole extent: only its rendering is incremental, its blocks before the
tail kept by its document (`Acp/Conversation/Rendered.lean`).

Each call that plans takes the generated part's length, `generatedLength`
(`BufferId.generatedEnd`): the transcript, the header and the items, then
the input region's marker (`Input.marker`, `Acp/Conversation/Input.lean`).
The record holds the transcript alone, as the marker is a constant, so the
transcript's end is `generatedLength - Input.markerBytes`. The input region
after the marker is the core's editable tail, which no write reaches.

- **`renders previous shown next generatedLength`** names the items a redraw
  writes: every item when there is no previous, no record or a record
  that disagrees (`whole`), and otherwise each held item that changed,
  then each new one. `plan` writes exactly these and records them
  (`Shown.wrote`), so one definition says both what is rendered and what
  is written.
- **`whole view rendered conversation generatedLength`** is one write of the
  whole description (`render`) followed by the marker over the generated
  part, every item and the header marked written: the first write of a
  buffer, a resume, and the fallback.
- **`plan view rendered previous shown next generatedLength`** renders only what changed
  between the conversation before and after a change. Item `i` changed when
  it is new, when it differs from the one before, or when it is a tool call
  the user has since asked to see whole (`whole`); the header changed when
  the `Header` differs. Folding or unfolding a call changes nothing here:
  its fold is the core's, and a spliced piece keeps each surviving fold
  key's state (`Fold.merge`).
  It makes one write for the header when it changed, one for each changed
  held item, over that item's extent, and one insertion at the transcript's
  end, before the marker, holding every new item's piece. The marker is
  written by `whole` alone. The writes are in descending start,
  so each one's offsets are those of the text before it, and applied in
  order with `BufferId.spliceRichText` they give what `whole` would. It is
  `whole` when the record disagrees with what it is handed: another
  conversation's, another count of items than `previous` has, fewer items
  in `next` than in `previous`, or a byte total that with the marker's is
  not the generated length.
- **`rowMap conversation shown`** is the map of rows: the header's rows
  none, and each item's rows its tool call's id when it is one. It comes
  from the extents, so no view runs to find a row, and it describes the
  buffer as written, even after a reload changed the view. `rowAt` and
  `firstRow` are read from it.
- **`rowMapFor view rendered conversation shown?`** is the map of rows a command
  reads (`agent-follow-call`): `rowMap`'s when the record is of `conversation`,
  its number and its count of items (`Shown.describes`), and otherwise,
  with no record or a stale one, whose own map would drop or misplace
  rows, the map of a fresh render by `view`.
- **`startsFor view rendered conversation shown?`** is, by the same rule,
  the byte each item starts at, which the conversation's turn and
  code-block commands read (`Acp/Conversation/Navigate.lean`): the
  record's `Shown.starts`, or the running total of a fresh render's
  header and pieces.

Pinned by `AcpTest.redrawChecks`.
-/

namespace Acp.Conversation.Redraw

open AgentsApi
open Editor (RichText Value)

/-- What one piece of a conversation's buffer takes: its bytes and its rows. -/
structure Extent where
  /-- Its byte length. -/
  bytes : Nat
  /-- Its row count. -/
  rows : Nat
  deriving DecidableEq, Repr, Inhabited

/-- The extent of `piece`, a terminated text (`ConversationView.terminated`). -/
def Extent.of (piece : RichText) : Extent :=
  { bytes := piece.text.utf8ByteSize, rows := ConversationView.rowCount piece }

/-- What a conversation's buffer shows, as extents (the module docs). -/
structure Shown where
  /-- The conversation's number. -/
  number : Nat
  /-- The header's extent, with its empty row. -/
  header : Extent
  /-- Each item's extent, in order. -/
  items : Array Extent
  /-- The indices of the items the last redraw wrote, in order. -/
  wrote : Array Nat := #[]
  /-- Whether the last redraw wrote the header. -/
  wroteHeader : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- The byte length of the text `shown` says the buffer holds. -/
def Shown.length (shown : Shown) : Nat :=
  shown.items.foldl (fun total extent => total + extent.bytes) shown.header.bytes

/-- The byte each of `shown`'s items starts at. -/
def Shown.starts (shown : Shown) : Array Nat :=
  (shown.items.foldl (fun (starts, next) extent => (starts.push next, next + extent.bytes))
      (#[], shown.header.bytes)).1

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

/-- One write of the whole of `conversation` as `view` shows it, its
prompts and messages from `rendered`, then the input region's marker, over
a generated part of `generatedLength` bytes, every item and the header
written (the module docs). -/
def whole (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (generatedLength : Nat) : Plan :=
  let header := headerPiece view conversation
  let pieces := Acp.Conversation.pieces view rendered conversation
  { writes :=
      #[{ start := 0, stop := generatedLength
          piece := (pieces.foldl RichText.append header).append Input.marker }]
    shown :=
      { number := conversation.number, header := .of header, items := pieces.map .of
        wrote := Array.range pieces.size, wroteHeader := true } }

/-- Whether the item `index` changed from `previous` to `next`: it is new,
it differs, or it is a tool call the user has since asked to see whole. -/
def itemChanged (previous next : Conversation) (index : Nat) : Bool :=
  match previous.items[index]?, next.items[index]? with
  | some before, some after =>
    before != after ||
      match after with
      | .toolCall call => previous.whole.contains call.id != next.whole.contains call.id
      | _ => false
  | _, _ => true

/-- Whether `shown` agrees with the change from `previous` to `next` over a
generated part of `generatedLength` bytes, the transcript `shown` records
then the marker (the module docs). -/
def Shown.agrees (shown : Shown) (previous next : Conversation) (generatedLength : Nat) : Bool :=
  shown.number == next.number && shown.items.size == previous.items.size &&
    previous.items.size ≤ next.items.size &&
    shown.length + Input.markerBytes == generatedLength

/-- The items a redraw from `previous`, as `shown` says the buffer shows it,
over a generated part of `generatedLength` bytes, to `next` writes, in order: every
item of `next` when there is no `previous` or no record, or the record
disagrees (`whole`), and otherwise each held item that changed, then each
new one (the module docs). `plan` writes exactly these, so the effectful
side renders the Markdown of exactly what the plan writes. -/
def renders (previous : Option Conversation) (shown : Option Shown) (next : Conversation)
    (generatedLength : Nat) : Array Nat :=
  match previous, shown with
  | some before, some record =>
    if record.agrees before next generatedLength then
      let held := before.items.size
      (Array.range held).filter (itemChanged before next) ++
        (Array.range (next.items.size - held)).map (· + held)
    else Array.range next.items.size
  | _, _ => Array.range next.items.size

/-- The writes that take a buffer showing `previous` as `shown` says, over a
generated part of `generatedLength` bytes, to `next` as `view` shows it,
its prompts and messages from `rendered` (the module docs). -/
def plan (view : ConversationView) (rendered : Rendered) (previous : Conversation) (shown : Shown)
    (next : Conversation) (generatedLength : Nat) : Plan :=
  if !shown.agrees previous next generatedLength then whole view rendered next generatedLength
  else
    Id.run do
      let held := previous.items.size
      let starts := shown.starts
      let transcriptEnd := generatedLength - Input.markerBytes
      let wrote := renders (some previous) (some shown) next generatedLength
      let fresh := wrote.filter (· ≥ held)
      let mut writes : Array Write := #[]
      let mut items := shown.items
      if !fresh.isEmpty then
        let pieces :=
          fresh.filterMap fun index => next.items[index]?.map (piece view rendered next index)
        writes :=
          writes.push
            { start := transcriptEnd, stop := transcriptEnd
              piece := pieces.foldl RichText.append {} }
        items := items ++ pieces.map .of
      for index in (wrote.filter (· < held)).reverse do
        if let some item := next.items[index]? then
          let written := piece view rendered next index item
          let start := starts[index]?.getD transcriptEnd
          let stop := start + (shown.items[index]?.map (·.bytes)).getD 0
          writes := writes.push { start, stop, piece := written }
          items := items.set! index (.of written)
      let headerChanged := previous.header != next.header
      let mut header := shown.header
      if headerChanged then
        let written := headerPiece view next
        writes := writes.push { start := 0, stop := shown.header.bytes, piece := written }
        header := .of written
      return {
          writes
          shown := { number := next.number, header, items, wrote, wroteHeader := headerChanged } }

/-- The map of rows of a buffer showing `conversation` as `shown` says: the
header's rows none, and each item's rows its tool call's id when it is one
(the module docs). -/
def rowMap (conversation : Conversation) (shown : Shown) : Array (Option String) :=
  (conversation.items.zip shown.items).foldl
    (fun map (item, extent) => map ++ Array.replicate extent.rows (callOf? item))
    (Array.replicate shown.header.rows none)

/-- Whether `shown` is a record of `conversation`: of its number and its
count of items. -/
def Shown.describes (shown : Shown) (conversation : Conversation) : Bool :=
  shown.number == conversation.number && shown.items.size == conversation.items.size

/-- The map of rows of the buffer showing `conversation`, whose record is
`shown?`: the record's when it describes `conversation`, and a fresh
render's by `view`, its prompts and messages from `rendered`, otherwise
(the module docs). -/
def rowMapFor (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (shown? : Option Shown) : Array (Option String) :=
  match shown? with
  | some shown =>
    if shown.describes conversation then rowMap conversation shown
    else (render view rendered conversation).2
  | none => (render view rendered conversation).2

/-- The byte each item of the buffer showing `conversation`, whose record
is `shown?`, starts at: the record's when it describes `conversation`, and a
fresh render's by `view`, its prompts and messages from `rendered`,
otherwise, as `rowMapFor` reads (the module docs). -/
def startsFor (view : ConversationView) (rendered : Rendered) (conversation : Conversation)
    (shown? : Option Shown) : Array Nat :=
  let fresh :=
    (Acp.Conversation.pieces view rendered conversation).foldl
        (fun (starts, next) piece => (starts.push next, next + piece.text.utf8ByteSize))
        (#[], (headerPiece view conversation).text.utf8ByteSize) |>.1
  match shown? with
  | some shown => if shown.describes conversation then shown.starts else fresh
  | none => fresh

/-- The id of the tool call the row `row` shows, if it shows one. -/
def rowAt (conversation : Conversation) (shown : Shown) (row : Nat) : Option String :=
  ((rowMap conversation shown)[row]?).join

/-- The first row that shows the tool call `id`, if one does. -/
def firstRow (conversation : Conversation) (shown : Shown) (id : String) : Option Nat :=
  (rowMap conversation shown).findIdx? (· == some id)

/-- An extent as a tree: its bytes and its rows. -/
def Extent.encode (extent : Extent) : Value :=
  .list [.nat extent.bytes, .nat extent.rows]

/-- The extent a tree stands for, if any. -/
def Extent.decode : Value → Option Extent
  | .list [.nat bytes, .nat rows] => some { bytes, rows }
  | _ => none

/-- A record as a tree: its number, its header's extent, its items' extents,
what it wrote and whether it wrote the header. -/
def Shown.encode (shown : Shown) : Value :=
  .list
    [.nat shown.number, shown.header.encode, .list (shown.items.toList.map Extent.encode),
      .list (shown.wrote.toList.map .nat), .bool shown.wroteHeader]

/-- The record a tree stands for, if any. -/
def Shown.decode : Value → Option Shown
  | .list [.nat number, header, .list items, .list wrote, .bool wroteHeader] => do
    let header ← Extent.decode header
    let items ← items.toArray.mapM Extent.decode
    let wrote ←
      wrote.toArray.mapM fun
          | .nat index => some index
          | _ => none
    return { number, header, items, wrote, wroteHeader }
  | _ => none

end Acp.Conversation.Redraw
