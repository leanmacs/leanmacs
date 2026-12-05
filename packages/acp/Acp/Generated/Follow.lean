/-!
# Where a generated buffer's views go around a write

The pure rules `Acp.Generated.keepingCursors` applies to each view of a
buffer acp generates, around each write (`Acp/Generated.lean`, the module
docs; `docs/design/agent-hosting.md`, "Autoscroll"). It imports nothing of
the editor's: the wiring reads the cursors, the rows and the scroll
anchors, and places them.

- **The sort** (`kind`). Before the write, each view is sorted by where
  its cursor's head is. On a buffer with an editable tail, a head at or
  after the generated part's end is in the region (`region`), and one in
  `[transcriptEnd, generatedEnd)` on the trailer's bytes (`trailer`), which
  keeps its distance back from the generated part's end. Otherwise, with
  the follow rule, a head on the transcript's last line or the row after
  it follows (`follows`) when the view's selection is collapsed, and every
  other is kept on its row (`kept`): a selection being made (`v` and a
  motion, whose anchor and head differ) holds still even on the last line,
  so the output that streams in does not take it away.
- **Follow is stateless** (Decision 1 of agent-chat-interface phase 9).
  Whether a view follows (`follows`: the region, the trailer and the last
  line) is decided at each write from where its cursor is, and nothing is
  kept between writes. A cursor moved back into the region is in the input
  area at the next write, so it follows; a flag would need rules of its own
  to set, reset and drop with its window, and would disagree with the
  cursor the moment the user moves. claude-repl's rule is the same: it
  follows until the cursor leaves the end.
- **A following view's scroll** (Decision 2). After the write, the view's
  scroll anchor is kept when the transcript's last row, the visual row
  that holds its last byte, starts at one of the rows the view shows from
  it (`shown`), the least movement; otherwise it is placed so that the row
  of `target`, the later of the cursor and that byte, is the view's last.
  For a view in the input area that is the cursor's row, with the
  transcript's last row above it; for a view on the last line it is that
  line's last row, the cursor at its start above it.
- **A kept view's selection**. Both ends of its selection's primary range
  are read as points before the write and put back after it, each at its
  row, clamped to the last line, and its column, clamped to the row's
  length (`keptPoint`, the rule of the scroll anchor below): so a cursor
  keeps its column as well as its row, and a selection between two rows
  keeps the text between its ends when the write rewrote none of it. An
  end in the input area is left where the core keeps it.
- **A kept view's scroll** (Decision 3). Its anchor's point before the
  write is put back after it at the same row, clamped to the last line,
  and the same column, clamped to the row's length (`keptPoint`), as its
  cursor keeps its row: so a rewrite of the range that holds it, which
  sends the anchor to the range's start, moves neither its top row nor
  its cursor.

Pinned by `AcpTest.generatedFollowChecks`.
-/

namespace Acp.Generated.Follow

/-- Where a view's cursor is before a write (the module docs, "The sort"). -/
inductive Kind where
  /-- In the input region, at or after the generated part's end: the core
  keeps its offset within the tail. -/
  | region
  /-- On the trailer's bytes, `back` bytes before the generated part's end,
  which it keeps. -/
  | trailer (back : Nat)
  /-- On the transcript's last line, or the row after it, with the follow
  rule: moved to the new last line. -/
  | follows
  /-- On the row `row` of the transcript, which it keeps, clamped. -/
  | kept (row : Nat)
  deriving DecidableEq, Repr

/-- Whether a head at `head` is in the input area, at or after the
transcript's end `transcriptEnd`: never on a buffer with no tail
(`transcriptEnd` none). -/
def inInput (head : Nat) (transcriptEnd : Option Nat) : Bool :=
  transcriptEnd.any (· ≤ head)

/-- The kind of a view whose cursor's head is at `head`, on the row `row`
(read only outside the input area), of a buffer whose followed lines are
`count`, whose transcript ends at `transcriptEnd` (none with no tail) and
whose generated part ends at `generatedEnd`, with the follow rule when
`follow`, its selection collapsed (anchor and head at one byte) when
`collapsed` (the module docs, "The sort"). -/
def kind (follow : Bool) (head row count : Nat) (transcriptEnd : Option Nat) (generatedEnd : Nat)
    (collapsed : Bool := true) : Kind :=
  if inInput head transcriptEnd then
    if head < generatedEnd then .trailer (generatedEnd - head) else .region
  else if follow && collapsed && row + 1 ≥ count then .follows else .kept row

/-- Whether a view of `kind` follows the transcript's end: has its scroll
placed so that its newest output is shown (the module docs). -/
def follows : Kind → Bool
  | .region | .trailer _ | .follows => true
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
clamped to `rowLength`, the length of that clamped row (the module docs,
"A kept view's selection", "A kept view's scroll"). -/
def keptPoint (row column count rowLength : Nat) : Nat × Nat :=
  (min row (count - 1), min column rowLength)

end Acp.Generated.Follow
