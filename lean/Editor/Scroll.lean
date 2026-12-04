import Editor.Display

/-!
# Scrolling: how a view follows its cursor, and where a scroll puts it

A view shows its text from a scroll anchor: a position of the text, and the
rows shown start at the visual row that holds it. This module is the policy
that says where the anchor goes. It is programs over the display port
(`Editor/Display.lean`) and arithmetic on what they answer. It holds no
state, reads no text and places nothing: it is handed offsets and answers
the offset to place the anchor at, or none to keep it, and its callers read
and place the anchor's marker (the command loop before each scene,
`Editor/Loop.lean`, and the commands that scroll).

## The follow policy: the least movement

`Scroll.follow` is asked before each scene, for each view:

- A view whose cursor's row is among the rows it shows keeps its anchor.
- Otherwise the anchor moves just far enough to show it. A cursor above
  the rows shown becomes the first row shown, and a cursor below them the
  last. So a motion of one row off an edge scrolls one row, and a jump (to
  the text's end, to its start, by a count) leaves the cursor at the edge
  it came in by.
- The anchor placed is where a row starts, as the display answers it.
- A view that shows no row, because it is less than a row tall, keeps its
  anchor: there is no row to show the cursor in.

The cursor is a position of the text, and **the cursor's row** is the first
row the display answers from it. Whether the cursor is shown is decided by
comparing rows, never by comparing its offset with the rows' ranges: a
position at a wrap is the start of the later row, and only a line's last
row holds the position at its end, so "the offset is at or before the last
row's stop" is wrong of a wrapped row. The display says which row holds a
position, by its own rule.

Not done: centring the cursor's row after a far jump, as Vim does, and
scrolling by more than one row at an edge (Vim's `scrolljump`). A margin
larger than half the view gives a view that always centres.

## The margin

The margin is how many rows are kept between the cursor's row and the first
and the last row shown. Vim's `scrolloff` is the model. It is a number of
the editor state, 0 by default, which this module is handed.

- With a margin, a cursor's row that is among the rows shown but nearer an
  edge than the margin moves the anchor too, by as little as holds the
  margin.
- **The margin in force is at most half the rows the view fits**: `min
  margin ((fits - 1) / 2)`. In a view of five rows a margin of 99 keeps
  two, which centres the cursor's row. It is capped by the rows the view
  fits (`Area.fits`), not by the rows shown, which are fewer when the view
  shows past the text's end: capped by those, a second follow would move
  the anchor again.
- **A view that shows its whole text keeps the margin as set**, not half
  the rows it fits ("A view that shows its whole text", below). Such a
  view scrolled away from the text's start, as `z t` leaves it, is brought
  back until the margin's rows are above the cursor's row, or to the
  text's first row where it has fewer.
- **At the text's start and end the margin gives way.** The first row shown
  cannot be above the text's first row, and a cursor fewer than the margin
  from the text's last row keeps as many rows below it as the text has.

## The anchors a scroll places

A command that scrolls asks here where its anchor goes, in the same way:

- **By rows** (`Scroll.down`, `Scroll.up`): the anchor moves the rows
  asked. Going down it stops where the text's last row is the last row
  shown, and never moves up; going up it stops at the text's first row.
  How many rows a scroll is, for half a view and for a view and with a
  count, is `Scroll.Amount.rows`.
- **To the cursor's row** (`Scroll.lineTo`): the anchor that puts the
  cursor's row first, in the middle of the rows the view fits (the upper of
  two when it fits an even number), or last. Near the text's start the
  anchor stops at the first row, so the cursor's row cannot be put in the
  middle or at the bottom there; near its end the view shows past the
  text's end. To the middle, in a view that shows its whole text, the
  anchor is the text's first row ("A view that shows its whole text").

Each answers none in a view that shows no row. None of them reads the
margin: the follow that comes before the next scene holds it.

## Pulling the cursor after a scroll

A scroll that moves the anchor alone, as the wheel's does, would be undone
by that follow wherever the cursor is left outside the margin: the follow
brings the cursor's row back into view. So such a command asks where the
cursor goes (`Scroll.pull`) and moves it there, and the follow then keeps
the anchor it placed, as Vim's `C-e` and `C-y` pull the cursor with
`scrolloff`.

- **The row** is the one nearest the cursor's own that holds the margin in
  force: row `m` of the rows shown for a cursor too high, or above them,
  and row `size - 1 - m` of the `size` rows shown for one too low, or below
  them. `m` is the follow's margin in force: at most half the rows the view
  fits, as set in a view that shows its whole text, and giving way at the
  text's start and end ("The margin").
- **The x** is the cursor's own: a move of no lines with no goal answers it,
  and a move of no lines from the target row's start with that goal answers
  the position (`Editor/Display/Contract.lean`: a move of no lines given a
  goal goes to that x of its row). The caller rests it.
- **None** where the margin holds, in a view that shows no row, and for a
  cursor too high when the first row shown is the text's first, where the
  follow keeps the anchor too.

It shares the follow's reading of where the cursor is and of the margin in
force (`Scroll.held`), so the two cannot drift: the follow after a pull
keeps the anchor, which `ModelTest.scrollChecks` holds from every anchor
that shows a full view and every cursor, with a fold and with blocks.
`Scroll.down` and `Scroll.up` still read no margin. The margin in force is
computed in one place (`Scroll.inForce`), which `held` reads, and so do
evil's motions to a row of the view, `H` and `L`, so that the follow after
them keeps the anchor.

## A view that shows its whole text

How many rows a view has room for is not asked of the display: it answers
the rows shown from an anchor, and `Area.fits`, the rows shown from the
text's start, is the text's rows where the text has fewer than the view
has room for. Half of that number is not half the view. In a view of ten
rows over a text of four, the middle of four would put the anchor on the
text's third row for a cursor on its fourth, and hide two rows that fit.

So a view that shows its whole text from its start (`Area.whole`: the text
has no row after the last row shown from there) is treated on its own:

- **A scroll to the middle places the text's first row.** No row of a text
  that fits its view is scrolled out of sight by `z z`.
- **The follow keeps the margin as set**, as above.
- **A scroll by rows and a scroll to the bottom need nothing**: with the
  text's rows as the rows the view fits, a scroll down places none, and a
  scroll to the bottom places the text's first row.
- **A scroll to the top** still places the cursor's row, and shows past
  the text's end.

**A departure: a text that fills its view exactly is treated as one
shorter than it.** The two cannot be told apart from what the queries
answer. Both show the same rows from the text's start, and the text has no
row after them whose place could say whether the view has room for one
more. Asking the rows again with other heights would count the pixels of
the rows there are and assume the same of rows there are not, which the
contract does not say and real rows do not hold to. So of the two readings
the one taken is the one that never hides a row that would fit. In a view
its text fills exactly, the view's middle is known and is not used: `z z`
on the last of ten rows in a view of ten keeps the anchor at the first
row, where Vim shows from the sixth, and a margin of 99 brings a view of
five rows scrolled to the third of five, with the cursor on the fifth, back
to the first, where half the view would keep it. A text one row longer than its view is not affected.

## What is asked

Layout is the display's, and nothing of it is kept here between two
questions. The two queries of the display port are all that is asked:

- `Display.rowsShown`, three ways: from the view's anchor (the rows shown,
  which the caller asks and hands in), from the cursor (the cursor's row,
  and how many rows of the text are below it, as far as the view is tall),
  and from the text's start (the rows the view fits, `Area.fits`);
- `Display.linesFrom`, aiming for the row's start (`goal := some 0`): the
  row some rows above or below a position, as an anchor (`Area.above`,
  `Area.below`). A command that moves its cursor by rows asks the same
  query itself, with no goal, so that the move aims for the cursor's own
  x.

What is relied on is in the display interface's contract
(`Editor/Display/Contract.lean`): an anchor in the middle of a row starts
at that row; the rows stop at the end of the text; a move past the first or
the last row stops on that row. One thing is not in it and is not relied
on: that a move aiming for x 0 answers the row's first byte. The model
does, so on the model a placed anchor is a row's start. Where a display
answers another position of that row, the rows shown from it are the same.

## Blocks

A view with blocks (`Area.blocks`, an excerpt buffer's headers) has rows of
differing heights: a row with blocks above it takes their rows too. The
rows and a spot are asked with the blocks, so the rows shown, the cursor's
row and the rows a view fits count them. A move is not: a block holds no
position (`Editor/Display.lean`, "Blocks").

A view with folds (`Area.folds`) asks every question with them: a fold is
one row to the rows shown, to a spot and to a move, so the follow counts a
folded range as one row and keeps a cursor below it in view
(`Editor/Display.lean`, "Folds").

The follow counts text rows, so the anchor it places in such a view may
show too few rows to hold the cursor's row. **It then settles**: it asks
the rows from that anchor, and while they do not hold the cursor's row
with the margin below it, and the anchor is not the cursor's row, it steps
the anchor down one row, to the second row of that answer (or, where it is
one row, to the row a move of one goes to). So the cursor's
row is always shown, though not always as the last row: where the old view
held more block rows than the new one, the cursor's row may end short of
the bottom. "Least movement" is kept exactly only where the rows are one
height. A view with no block asks nothing more.

## What it costs

In requests of the display, for one view, after the rows shown from its
anchor, which the caller asked:

| The view | Requests |
|---|---|
| Shows no row | 0 |
| Keeps its anchor, the margin as set holding | 1: the rows from the cursor |
| Cursor above, no margin | 1 |
| Cursor below, no margin | 2: and one move; 1 in a view of one row |
| A margin set that does not hold as set | 2: and the rows the view fits; 3 where the anchor moves |
| The same, in a view scrolled from the text's start that shows fewer rows than it fits | 2 more: whether it shows its whole text |
| A view with blocks whose anchor is placed | 1 more: the rows from the anchor placed, and 1 more per row the settle steps (2 where only one row is shown) |

A scroll by rows is one move going up and two going down, after the rows
the view fits, which its caller asks. A scroll to the cursor's row is one
request to the top, and two to the middle and to the bottom; to the
middle it is two more where the anchor would leave the text's first row,
which ask whether the view shows its whole text. A pull asks what the
follow asks up to the margin in force (the table's first five rows, less
the move that places an anchor), and two moves more where it moves the
cursor. The margin in force alone (`Scroll.inForce`, which `H` and `L`
read) asks nothing with no margin, the rows the view fits with one, and
whether the view shows its whole text as the table's sixth row says.

Not done: answering "is the cursor shown" from the rows shown alone, which
would write the display's wrap rule here for one request a view; and
remembering that a view was fine until something changed, which is a
verdict of layout kept in Lean, stale when layout changes for a reason Lean
does not see.

## What is the display's

- **The height of a view's text area.** The rows query takes a height, and
  the display's frame gives a view's bottom row to its status line, or to
  the prompt for the minibuffer's view. The display answers those rows'
  heights (`Display.heights`), which the state keeps, so a view is asked
  about with its height less its bottom row (`Area.ofRect`, the one
  definition that says which height, handed `EditorState.bottomRow`). Over
  real layout the rows query then answers exactly the rows the frame shows
  (`crates/editor-layout/tests/heights.rs`).
- **The padding.** A view's padding is in points, and the display lays out
  at a scale Lean never sees. So a view is asked about with its whole width
  and its height less its bottom row, and its padding beside them
  (`Area.padding`, from `EditorState.paddingOf`): the display takes the
  padding off at its scale, by the rule its frame takes it off by, and
  Lean subtracts nothing. The width a command's rows wrap at is layout's
  answer, not a Lean computation.

## What is missing

- **How many rows fit a view.** The display answers the rows shown from an
  anchor, which are fewer at the text's end. `Area.fits` is the rows shown
  from the text's start: the rows that fit, or all of the text's rows when
  it has fewer. It is right where rows are one height, which is the
  model's.
- **How many rows a view has room for**, where its text has fewer, or
  exactly as many. With it the middle of a view taller than its text would
  be known, and a text that fills its view would be told from a shorter
  one. Without it a view that shows its whole text is treated as taller
  than the text ("A view that shows its whole text", the departure).

Pinned by `ModelTest.scrollChecks`, on the display model alone.
-/

namespace Editor

namespace Scroll

/-- What the display is asked about a view with: a snapshot of its text, its
width and its height in pixels, and its padding in points, which the display
takes off at its own scale. -/
structure Area where
  /-- The text the view shows. -/
  snapshot : SnapshotId
  /-- The view's width, in pixels: where rows wrap, less its padding. -/
  width : Nat
  /-- The height the rows are asked with, in pixels, less its padding. -/
  height : Nat
  /-- The view's padding, in points (`EditorState.paddingOf`): asked with,
  and taken off by the display. -/
  padding : Padding := {}
  /-- The view's blocks (`View.blocks`): asked with by the questions that
  count heights, the rows and a spot, and never by a move (the module docs,
  "Blocks"). None by default. -/
  blocks : Array Block := #[]
  /-- The view's folds (`View.folds`): asked with by every question, since a
  fold changes which rows there are (`Editor/Display.lean`, "Folds"). None
  by default. -/
  folds : Array Fold := #[]
  /-- The columns a tab of the view's text reaches to (`View.tabWidth`):
  asked with by every question, since it changes where rows wrap and where
  a column is. The display's default, 8, by default. -/
  tabWidth : Nat := 8
  deriving DecidableEq, Repr

namespace Area

/-- The area of a view that shows `snapshot` in `rect`, whose bottom row is
`bottom` tall and whose content is padded `padding` points: its width, its
height less that row, and the padding, which Lean takes off nothing of. This
is the one definition that says which height a view's rows are asked with
(the module docs, "What is the display's"); the bottom row's height is the
state's (`EditorState.bottomRow`), and so is the padding
(`EditorState.paddingOf`). -/
def ofRect (snapshot : SnapshotId) (rect : Rect) (bottom : Nat) (padding : Padding := {})
    (blocks : Array Block := #[]) (folds : Array Fold := #[]) (tabWidth : Nat := 8) : Area :=
  { snapshot, width := rect.width, height := rect.height - bottom, padding, blocks, folds,
    tabWidth }

/-- The rows the view shows from `anchor`, its blocks counted among them. -/
def rows (area : Area) (anchor : Nat) : DisplayM (Array Display.Row) :=
  Display.rowsShown
    { snapshot := area.snapshot, width := area.width, height := area.height, anchor
      padding := area.padding, blocks := area.blocks, folds := area.folds
      tabWidth := area.tabWidth }

/-- Where `position` is drawn in the view when it shows from `anchor`
(`Display.spotOf`), its blocks counted above it. -/
def spot (area : Area) (anchor position : Nat) : DisplayM (Option Display.Spot) :=
  Display.spotOf
    { snapshot := area.snapshot, width := area.width, height := area.height, anchor
      padding := area.padding, position, blocks := area.blocks, folds := area.folds
      tabWidth := area.tabWidth }

/-- The position at the point `(x, y)` of the view when it shows from
`anchor` (`Display.positionAt`), its blocks and folds counted: the point in
whole pixels from the view's top left, its padding included, as `spot`
answers one. The loop resolves a pointer press with it (`Loop.hitAt`). -/
def positionAt (area : Area) (anchor x y : Nat) : DisplayM Nat :=
  Display.positionAt
    { snapshot := area.snapshot, width := area.width, height := area.height, anchor
      padding := area.padding, x, y, blocks := area.blocks, folds := area.folds
      tabWidth := area.tabWidth }

/-- Where the row that holds `position` starts; `position` itself in a view
that shows no row. -/
def rowStart (area : Area) (position : Nat) : DisplayM Nat :=
  return ((← area.rows position)[0]?.map (·.start)).getD position

/-- A position of the row `lines` rows from the one that holds `position`,
down when positive and up when negative, as an anchor: the move aims for
the row's start, and stops at the text's first and last row. No rows away,
it is where the position's own row starts. -/
def away (area : Area) (position : Nat) (lines : Int) : DisplayM Nat := do
  if lines == 0 then
    return ← area.rowStart position
  return (←
        Display.linesFrom
            { snapshot := area.snapshot, width := area.width, across := area.padding.across,
              gutter := area.padding.gutter
              position, lines, goal := some 0, folds := area.folds
              tabWidth := area.tabWidth }).position

/-- A position of the row `lines` rows above the one that holds `position`,
as an anchor; the text's first row when there are fewer above. -/
def above (area : Area) (position lines : Nat) : DisplayM Nat :=
  area.away position (-(lines : Int))

/-- A position of the row `lines` rows below the one that holds `position`,
as an anchor; the text's last row when there are fewer below. -/
def below (area : Area) (position lines : Nat) : DisplayM Nat :=
  area.away position lines

/-- How many rows the view fits: the rows it shows from the text's start,
which are all of the text's rows when it has fewer. -/
def fits (area : Area) : DisplayM Nat :=
  return (← area.rows 0).size

/-- Whether the view shows the whole text from its start, where `fitted` is
the rows it shows from there (`area.rows 0`): whether the text has no row
after the last of them. It is asked as a move one row down from that row,
which stops on it where it is the text's last, and the row the move's answer
is in. False of a view that shows no row.

True both of a text shorter than its view and of one that fills it exactly:
the two are not told apart (the module docs, "What is the display's, and
missing"). -/
def whole (area : Area) (fitted : Array Display.Row) : DisplayM Bool := do
  let some last := fitted.back? | return false
  return (← area.rowStart (← area.below last.start 1)) == last.start

end Area

/-- Where the cursor's row is in a view whose margin in force it does not
hold, as the follow and the pull read it (`held`): the first row shown, the
cursor's row, its index among the rows shown, the rows of the text below
it, the rows the view fits, the margin in force, and whether it is too high
or above the rows shown. -/
structure Held where
  /-- The first row shown. -/
  first : Display.Row
  /-- The cursor's row: the first row the display answers from the cursor. -/
  row : Display.Row
  /-- Where the cursor's row is among the rows shown, if it is one of them. -/
  index : Option Nat
  /-- How many rows of the text are below the cursor's row, as far as the view
  is tall. -/
  below : Nat
  /-- How many rows the view fits: the rows it shows from the text's start,
  or, with no margin, the rows it shows. -/
  size : Nat
  /-- The margin in force: at most half the rows the view fits, or as set in
  a view that shows its whole text (the module docs, "The margin"). -/
  margin : Nat
  /-- Whether the cursor's row is nearer the top than the margin, or above
  the rows shown; otherwise it is too near the bottom, or below them. -/
  high : Bool
  deriving DecidableEq, Repr

/-- The margin in force in a view (the module docs, "The margin"), as the
follow, the pull and the motions to a row of the view (evil's `H` and `L`)
read it: the rows the view fits, and the margin kept from its edges. -/
structure InForce where
  /-- How many rows the view fits: the rows it shows from the text's start,
  or, with no margin, the rows it shows. -/
  size : Nat
  /-- The margin in force: at most half the rows the view fits, or as set in
  a view that shows its whole text. -/
  margin : Nat
  deriving DecidableEq, Repr

/-- The margin in force in a view that shows `shown` from its anchor, kept
`margin` rows from each edge (`InForce`): the one computation of it. With no
margin it asks nothing, and the rows shown stand for the rows the view fits;
otherwise it asks the rows the view fits (`area.rows 0`), and whether the
view shows its whole text only of a view scrolled away from the text's start
that shows fewer rows than fit from there. -/
def inForce (area : Area) (margin : Nat) (shown : Array Display.Row) : DisplayM InForce := do
  -- The margin in force is at most half the rows the view fits. With no
  -- margin the rows shown stand for them: they are used only for a cursor
  -- below the rows shown, where the view is full.
  if margin == 0 then
    return { size := shown.size, margin := 0 }
  let fitted ← area.rows 0
  let size := fitted.size
  -- A view that shows its whole text keeps the margin as set: the rows it
  -- fits are then the text's rows, which may be fewer than the view's, and
  -- half of them would hide rows the margin asks for. Only a view scrolled
  -- away from the text's start that shows fewer rows than fit from there
  -- can be one, so only that is asked.
  let scrolled := (shown[0]?.map (·.start != 0)).getD false
  let whole ←
    if scrolled && shown.size < size then
      area.whole fitted
    else
      pure false
  return { size, margin := if whole then margin else min margin ((size - 1) / 2) }

/-- Where the cursor at `head` is in a view that shows `shown` from its
anchor, kept `margin` rows from each edge: none where the view shows no row,
and where the cursor's row holds the margin in force, so that nothing is to
move; otherwise where it is (`Held`). It reads the margin in force of
`inForce`, the one computation of it, so the follow and the pull (`follow`,
`pull`) cannot drift apart. Where the margin as set holds, it asks only the
rows from the cursor. -/
def held (area : Area) (margin : Nat) (shown : Array Display.Row) (head : Nat) :
    DisplayM (Option Held) := do
  -- A view that shows no row has none to show the cursor in.
  let some first := shown[0]? | return none
  -- The rows from the cursor: the first is the cursor's row, and the rest
  -- are the rows of the text below it, as far as the view is tall.
  let under ← area.rows head
  let some row := under[0]? | return none
  let below := under.size - 1
  let index := shown.findIdx? (·.start == row.start)
  -- Whether the cursor's row is shown with `margin` rows each side of it.
  -- Below it the margin gives way to the text's end.
  let holds (margin : Nat) : Bool :=
    match index with
    | some index => index ≥ margin && shown.size - 1 - index ≥ min margin below
    | none => false
  -- The common case, which asks nothing more.
  if holds margin then
    return none
  let { size, margin } ← inForce area margin shown
  if holds margin then
    return none
  -- The cursor's row is too near the top, or above it.
  let high :=
    match index with
    | some index => index < margin
    | none => row.start < first.start
  return some { first, row, index, below, size, margin, high }

/-- The follow policy (the module docs): where to place the scroll anchor of
a view that shows `shown` from its anchor, so that the row of the cursor at
`head` is among the rows shown with `margin` rows kept each side of it; none
to keep the anchor. `shown` is `area.rows` from the anchor, which the caller
asks. -/
def follow (area : Area) (margin : Nat) (shown : Array Display.Row) (head : Nat) :
    DisplayM (Option Nat) := do
  let some held ← held area margin shown head | return none
  let { first, row, below, size, margin, high, .. } := held
  -- At the text's start there is no row above to show.
  if high && first.start == 0 then
    return none
  -- How many rows above the cursor's row the first row shown is to be.
  let up := if high then margin else size - 1 - min margin below
  let target ←
    if up == 0 then
      pure row.start
    else
      area.above row.start up
  -- In a view with blocks the rows are of differing heights, and the
  -- anchor counted by rows may show too few: it settles (the module docs,
  -- "Blocks").
  let target ←
    if area.blocks.isEmpty then
      pure target
    else
      settle area (min margin below) row.start up target
  return if target == first.start then none else some target
where
  /-- From `anchor`, steps the anchor down a row at a time until the rows
  shown from it hold the row that starts at `cursor` with `after` rows after
  it, or the anchor is that row: at most `fuel` steps, the rows between the
  two, so it ends. Each step is one request, the rows from the anchor, and
  the next anchor is the second of them; where they are one row, it is the
  row a move of one goes to, one request more. -/
  settle (area : Area) (after cursor : Nat) : Nat → Nat → DisplayM Nat
    | 0, anchor => pure anchor
    | fuel + 1, anchor => do
      if anchor == cursor then
        return anchor
      let shown ← area.rows anchor
      let index := (shown.findIdx? (·.start == cursor)).getD shown.size
      if index < shown.size && shown.size - 1 - index ≥ after then
        return anchor
      -- The next row: the second shown, or, where only one row is shown,
      -- the row a move of one goes to.
      let next ←
        match shown[1]? with
        | some next =>
          pure next.start
        | none =>
          area.below anchor 1
      if next == anchor then
        return anchor
      settle area after cursor fuel next

/-- Where to move the cursor at `head` of a view that shows `shown` from its
anchor so that the follow with the same `margin` keeps that anchor (the
module docs, "Pulling the cursor after a scroll"): the position at the
cursor's x of the row nearest its own that holds the margin in force, row
`margin` of the rows shown for a cursor too high, and row `shown.size - 1 -
margin` for one too low; none to leave it. None in a view that shows no
row, where the margin holds, and for a cursor too high when the first row
shown is the text's first, where the follow keeps the anchor too. The
position is the one before resting: the caller rests it. `shown` is
`area.rows` from the anchor, which the caller asks. -/
def pull (area : Area) (margin : Nat) (shown : Array Display.Row) (head : Nat) :
    DisplayM (Option Nat) := do
  let some held ← held area margin shown head | return none
  -- At the text's start the margin gives way, and the follow keeps the
  -- anchor.
  if held.high && held.first.start == 0 then
    return none
  let index := if held.high then held.margin else shown.size - 1 - held.margin
  let some target := shown[min index (shown.size - 1)]? | return none
  -- Two moves of no lines: the first answers the cursor's x, the second the
  -- position at that x of the target row.
  let move (position : Nat) (goal : Option Nat) : DisplayM Display.Moved :=
    Display.linesFrom
      { snapshot := area.snapshot, width := area.width, across := area.padding.across,
        gutter := area.padding.gutter
        position, lines := 0, goal, folds := area.folds, tabWidth := area.tabWidth }
  let x ← move head none
  return some (← move target.start (some x.goal)).position

/-- How far a scroll by rows goes. -/
inductive Amount where
  /-- Half the rows the view fits. -/
  | half
  /-- The rows the view fits. -/
  | page
  deriving DecidableEq, Repr

/-- How many rows a scroll of `amount` is in a view that fits `fits` rows,
with the count `count` typed before it, 0 for none. Half a view is half the
rows it fits and at least one row, and a count typed before it is the rows
themselves. A view is the rows it fits, a count times over. -/
def Amount.rows : Amount → (count fits : Nat) → Nat
  | .half, count, fits => if count == 0 then max 1 (fits / 2) else count
  | .page, count, fits => max 1 count * fits

/-- Where in a view a scroll to the cursor's row puts that row. -/
inductive Place where
  /-- The first row shown. -/
  | top
  /-- The middle row of those the view fits, the upper of two. -/
  | middle
  /-- The last row shown. -/
  | bottom
  deriving DecidableEq, Repr

/-- Where a scroll down by `rows` rows places the anchor of a view whose
anchor is at `anchor` and which fits `fits` rows (`Area.fits`, which the
caller asks once); none to keep it. The anchor moves that many rows, and no
further than where the text's last row is the last row shown; it never
moves up. None in a view that fits no row.

It is asked as the row `fits - 1 + rows` below the anchor, which stops at
the text's last row, and then the row `fits - 1` above that. -/
def down (area : Area) (anchor rows fits : Nat) : DisplayM (Option Nat) := do
  if fits == 0 then
    return none
  let last ← area.below anchor (fits - 1 + rows)
  let target ← area.above last (fits - 1)
  return if target ≤ anchor then none else some target

/-- Where a scroll up by `rows` rows places the anchor of a view whose
anchor is at `anchor` and which fits `fits` rows; none to keep it. The
anchor moves that many rows and stops at the text's first row. None in a
view that fits no row. -/
def up (area : Area) (anchor rows fits : Nat) : DisplayM (Option Nat) := do
  if fits == 0 then
    return none
  let target ← area.above anchor rows
  return if target == anchor then none else some target

/-- Where a scroll that puts the row of the cursor at `head` at `place`
places the anchor; none in a view that shows no row. To the top it is where
the cursor's row starts; to the middle `(fits - 1) / 2` rows above that, and
to the bottom `fits - 1` rows above it, for the rows the view fits
(`Area.fits`), and the text's first row where it has fewer rows above the
cursor.

The rows the view fits, and not the rows it shows: after a scroll to the
top on the text's last line the view shows one row, and with that as its
rows a scroll to the bottom would do nothing.

To the middle, in a view that shows its whole text from its start
(`Area.whole`), it is the text's first row: the rows the view fits are then
the text's rows, which may be fewer than the view's, and their middle would
scroll rows out of sight that fit. It is asked only where the anchor would
leave the text's first row. -/
def lineTo (place : Place) (area : Area) (head : Nat) : DisplayM (Option Nat) := do
  if place == .top then
    return (← area.rows head)[0]?.map (·.start)
  let fitted ← area.rows 0
  let some first := fitted[0]? | return none
  let fits := fitted.size
  let target ← area.above head (if place == .middle then (fits - 1) / 2 else fits - 1)
  if place == .middle && target != first.start && (← area.whole fitted) then
    return some first.start
  return some target

end Scroll

end Editor
