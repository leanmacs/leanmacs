/-!
# Where a REPL buffer's views go around a write

The pure rules `Repl.Generated.keepingCursors` applies to each view of a
REPL buffer around each write (`Repl/Generated.lean`; docs/design/repl.md,
"The follow and landing rules"). They are lifted from acp's former
conversation buffer's (`Acp/Generated/Follow.lean`, deleted in repl-mode
phase 7) and changed so
that only the input area follows. It imports nothing of the editor's: the
wiring reads the cursors, the rows and the scroll anchors, and places them.

- **The sort** (`kind`). Before the write, each view is sorted by where its
  cursor's head is. On a buffer with an editable tail, a head at or after
  the generated part's end is in the region (`region`), and one in
  `[transcriptEnd, generatedEnd)` on the trailer's bytes (`trailer`), which
  keeps its distance back from the generated part's end. Every other head
  is kept on its row (`kept`), the transcript's last line included: the
  old buffer's rule that a cursor on the last line follows is dropped, since a turn's
  first output line is often the transcript's last, and following it would
  scroll the reply away from the reader.
- **Follow is stateless.** Whether a view follows (`follows`: the region
  and the trailer) is decided at each write from where its cursor is, and
  nothing is kept between writes. A cursor moved back into the input area,
  by the return key, `G`, a click or a history walk, follows at the next
  write.
- **A following view's scroll.** After the write, the view's scroll anchor
  is kept when the transcript's last row, the visual row that holds its
  last byte, starts at one of the rows the view shows from it (`shown`),
  the least movement; otherwise it is placed so that the row of `target`,
  the later of the cursor and that byte, is the view's last.
- **A kept view's selection and scroll.** Both ends of its selection's
  primary range, and its scroll anchor, are read before the writes, each
  as its offset, row and column, and placed after them through every write
  (`through`; the writes are a redraw's, `Repl/Redraw.lean`, disjoint and
  in descending start, each described by its range, its rows and its
  piece's length and rows, `Spliced`):
  - before every write's range, at the same offset;
  - at or after a write's stop, moved by the byte length change of every
    write before it, so it stays on the same text: a replace of an item
    above the cursor that changes its row count leaves the cursor, and the
    top row, on the text they were on;
  - inside a write's range, at the same row and column relative to the
    range's first row, clamped to the written piece's rows, and then to
    the last line and the row's length (`keptPoint`). A whole write is one
    range over everything, so it keeps phase 2's rule exactly, and a
    streamed item holding the cursor holds its row and column.

  An end in the input area is left where the core keeps it.

Pinned by `ReplTest.followChecks`.
-/

namespace Repl.Generated.Follow

/-- Where a view's cursor is before a write (the module docs, "The sort"). -/
inductive Kind where
  /-- In the input region, at or after the generated part's end: the core
  keeps its offset within the tail. -/
  | region
  /-- On the trailer's bytes, `back` bytes before the generated part's end,
  which it keeps. -/
  | trailer (back : Nat)
  /-- On the row `row` of the transcript, which it keeps, clamped. -/
  | kept (row : Nat)
  deriving DecidableEq, Repr

/-- Whether a head at `head` is in the input area, at or after the
transcript's end `transcriptEnd`: never on a buffer with no tail
(`transcriptEnd` none). -/
def inInput (head : Nat) (transcriptEnd : Option Nat) : Bool :=
  transcriptEnd.any (· ≤ head)

/-- The kind of a view whose cursor's head is at `head`, on the row `row`
(read only outside the input area), of a buffer whose transcript ends at
`transcriptEnd` (none with no tail) and whose generated part ends at
`generatedEnd` (the module docs, "The sort"). -/
def kind (head row : Nat) (transcriptEnd : Option Nat) (generatedEnd : Nat) : Kind :=
  if inInput head transcriptEnd then
    if head < generatedEnd then .trailer (generatedEnd - head) else .region
  else .kept row

/-- Whether a view of `kind` follows the transcript's end: has its scroll
placed so that its newest output is shown (the module docs). -/
def follows : Kind → Bool
  | .region | .trailer _ => true
  | .kept _ => false

/-- The position whose row a following view whose cursor is at `head`
puts last when the transcript's last row, holding `last`, is not shown:
the later of the two (the module docs, "A following view's scroll"). -/
def target (head last : Nat) : Nat :=
  max head last

/-- Whether the row that starts at `lastStart` is among the rows that start
at `starts`, those a view shows. -/
def shown (starts : Array Nat) (lastStart : Nat) : Bool :=
  starts.contains lastStart

/-- Where a kept view's scroll anchor, or an end of its selection, goes
back to: at `row`, clamped to the last of `count` lines, and at `column`,
clamped to `rowLength`, the length of that clamped row (the module docs). -/
def keptPoint (row column count rowLength : Nat) : Nat × Nat :=
  (min row (count - 1), min column rowLength)

/-- A write as the kept rule reads it (the module docs, "A kept view's
selection and scroll"): the bytes `start` to `stop` of the text before the
writes, on the rows `startRow` to `stopRow`, rewritten with a piece of
`length` bytes over `rows` rows (`rowsOf`). -/
structure Spliced where
  /-- The first byte written, of the text before the writes. -/
  start : Nat
  /-- The byte the written range stops at, of the text before the writes. -/
  stop : Nat
  /-- The row `start` is on, before the writes. -/
  startRow : Nat
  /-- The row `stop` is on, before the writes. -/
  stopRow : Nat
  /-- The written piece's byte length. -/
  length : Nat
  /-- The written piece's rows. -/
  rows : Nat
  deriving DecidableEq, Repr

/-- Where a kept point goes after the writes (`through`). -/
inductive Kept where
  /-- At this byte of the text after the writes. -/
  | at (offset : Nat)
  /-- At this row and column of the text after the writes, clamped to the
  text's lines and the row's length as `keptPoint` clamps. -/
  | point (row column : Nat)
  deriving DecidableEq, Repr

/-- The rows a written text spans: its line feeds, and one more for a last row
that has none. -/
def rowsOf (text : String) : Nat :=
  let feeds := (text.toList.filter (· == '\n')).length
  if text.isEmpty || text.endsWith "\n" then feeds else feeds + 1

/-- How far the writes among `writes` move a byte after them. -/
private def bytesMoved (writes : Array Spliced) : Int :=
  writes.foldl (fun moved write => moved + write.length - (write.stop - write.start : Nat)) 0

/-- How far the writes among `writes` move a row after them. -/
private def rowsMoved (writes : Array Spliced) : Int :=
  writes.foldl (fun moved write => moved + write.rows - (write.stopRow - write.startRow : Nat)) 0

/-- Where a kept point at `offset`, on `row` at `column` before the writes,
goes after `writes`, disjoint and in descending start (the module docs):
before every write's range, at the same offset; at or after a write's stop,
moved by the length change of every write before it, so it stays on the same
text; inside a write's range, at the same row and column relative to the
range's first row, clamped to the piece's rows. -/
def through (writes : Array Spliced) (offset row column : Nat) : Kept :=
  match writes.find? fun write => write.start ≤ offset && offset < write.stop with
  | none => .at (offset + bytesMoved (writes.filter (·.stop ≤ offset))).toNat
  | some write =>
    let earlier := writes.filter (·.stop ≤ write.start)
    if write.rows == 0 then .at (write.start + bytesMoved earlier).toNat
    else
      .point
        ((write.startRow + rowsMoved earlier).toNat + min (row - write.startRow) (write.rows - 1))
        column

end Repl.Generated.Follow
