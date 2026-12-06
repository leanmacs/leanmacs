/-!
# Where a REPL buffer's views go around a write

The pure rules `Repl.Generated.keepingCursors` applies to each view of a
REPL buffer around each write (`Repl/Generated.lean`; docs/design/repl.md,
"The follow and landing rules"). They are lifted from the agent
conversation's (`packages/acp/Acp/Generated/Follow.lean`) and changed so
that only the input area follows. It imports nothing of the editor's: the
wiring reads the cursors, the rows and the scroll anchors, and places them.

- **The sort** (`kind`). Before the write, each view is sorted by where its
  cursor's head is. On a buffer with an editable tail, a head at or after
  the generated part's end is in the region (`region`), and one in
  `[transcriptEnd, generatedEnd)` on the trailer's bytes (`trailer`), which
  keeps its distance back from the generated part's end. Every other head
  is kept on its row (`kept`), the transcript's last line included: acp's
  rule that a cursor on the last line follows is dropped, since a turn's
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
  primary range, and its scroll anchor, are read as points before the
  write and put back after it, each at its row, clamped to the last line,
  and its column, clamped to the row's length (`keptPoint`). An end in the
  input area is left where the core keeps it.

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

end Repl.Generated.Follow
