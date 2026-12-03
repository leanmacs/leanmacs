import Editor.Display

/-!
# The display model

The pure model of the display interface (`Editor/Display.lean`): it records
every scene published to it, in order, and answers the queries by laying the
text of a snapshot out in fixed-size cells (`Display.Cells`). It is a model
for tests, not a copy of layout kept at run time: an editor with a window
asks the real display every time. The one exception is a host with no
window, which has no layout to ask: there the recorder
(`Editor/Display/Recorder.lean`) answers each query with this module's rule
(`DisplayModel.rows`, `DisplayModel.move`, `DisplayModel.spot`,
`DisplayModel.hit`), over a
model that holds the one snapshot the query names.

It sees a snapshot's text through `texts`, which a test fills, and which the
command loop fills from the text model when it runs both ports together.

## The layout rule

- The text is split into lines at each line feed; a carriage return before
  a line feed is part of the break. A cell is `advance` pixels across.
- A tab takes the cells up to the next multiple of the query's tab width
  (`RowsQuery.tabWidth` and the others', the view's, 8 by default), counted
  from its line's start; a width of 0 is taken as 1. A wide character takes two cells; which are wide is
  the model's own list of blocks (`isWide`), not Unicode's table, and an
  emoji is not in it. Every other character, a carriage return alone
  included, is one cell.
- A row of a view `width` pixels wide holds `columns := max 1 (width /
  advance)` cells. A character's first cell is counted from its line's
  start, and the character is of the row that cell is in (`cell / columns`),
  whole: a line of k one-cell characters takes `max 1 ⌈k / columns⌉` rows,
  wrapped at character boundaries. An empty line takes one empty row. What a
  tab or a wide character does at a wrap is this model's own: the contract
  says nothing of it.
- A view `height` pixels tall shows `height / lineHeight` rows.
- A block (`Editor/Display.lean`, "Blocks") takes the rows its text is
  laid out in by this rule at the view's width, above the first row of the
  line that holds its `before` (`lineOf`), and its rows count among the
  rows a view shows: a line's blocks are shown with its first row or not at
  all, and the first row shown has its blocks only when they fit with it.
  A spot's `k` counts the block rows shown above its row.
- A fold (`Editor/Display.lean`, "Folds") covers the lines that hold a byte
  of its range, or the line of its start when the range is empty
  (`lineOf`); the folds are taken in order of start (and, of two with one
  start, the longer first), and one whose first line an earlier one covers
  is dropped (`foldLines`). The rows of a fold's covered lines are one
  placeholder row (`collapse`): no characters, its range the first covered
  line's start through the last one's stop, holding the positions up to the
  last covered row's `upTo`. A move that lands on it goes to its start, and
  a position on it is at cell 0. Its blocks are those before its first
  covered line.
- A query's padding is in points, and the model lays out at scale 1, where
  a point is a pixel: a view `width` wide with the padding `across` and a
  gutter `gutter` wide lays out as one `width - 2 * across - gutter` wide,
  and one `height` tall with the padding `down` and `top` as one
  `height - 2 * down - top` tall, each at 0 at least. A spot's x has
  `across + gutter` added back.
- A run measures the cells of its first line, placed as a line's are (a
  tab to the next multiple of 8, the library's default tab width, a wide
  character two cells), times `advance`:
  its faces are not looked at, since every face is one cell here, and it
  is in points, which at scale 1 are pixels.
- A wrap indent (`WrapIndent`, `Editor/Scene.lean`) covers the lines that
  hold a byte of its range, or the line of its start when the range is
  empty, as a fold does (`coveredLines`); of two over a line the later
  listed wins. The model reads them from the last scene published to it:
  the last view of that scene whose snapshot is the query's, none when it
  shows no view of the snapshot (`indentsOf`), as the real binding lays a
  query out under the indents of the last frame that showed the text. An
  indent at or past the width is 0. A covered line's first row starts at x
  `first` and holds `max 1 ((width - first) / advance)` cells; each later
  row starts at the continuation `C` and holds `max 1 ((width - C) /
  advance)`. With `.points x`, `C` is `x`; with `.lead n` it is `first`
  plus the cells of the line's first `n` bytes times `advance`, when that is
  short of the width, and `first` otherwise, or for a lead of no byte or at
  or past the line's end (a lead inside a character is moved back to its
  start). A character is of the row its first cell, from the line's start,
  falls in (`Geometry.rowOf`). An empty covered line's row starts at
  `first`. What a leading span that does not fit on the first row does, and
  a tab or a wide character in an indented line, are this model's own: the
  contract says nothing of them. Blocks and fold placeholders take no
  indent.
- A position at a wrap is the start of the later row. Only a line's last row
  holds the position at the line's end, before its break.
- The x of a position is where its row starts plus its character's first
  cell in its row times `advance`. Its spot is that x and the top of its
  row, `k * lineHeight` for the `k`-th row shown, each with the padding
  added back, and a row's height. A move aims for the cell `(goal - x) /
  advance` of a row that starts at `x`, its first cell for a goal left of
  `x`, and goes to the character that cell is in.
- The position at a point `(x, y)` of a view is on the first row shown
  whose bottom, `(k + 1) * lineHeight` for the `k` rows shown above it and
  the block rows above it, is below `y` less the padding's `down` and `top`
  (so a point on a block's rows falls to the row below them), or the last
  row shown when none is; there it is what a move that aims for `x` less
  the padding's `across` and `gutter` lands on (`atCell`), so a fold's
  placeholder answers the fold's start. With no row shown it is the
  anchor.

This is arithmetic of tab stops and widths, and it is here because this is
the fake of layout. The editor above the port has none of it: it passes an
x back as the display gave it.

A refusal is `noSuchSnapshot` for a snapshot it has no text for, and
`badPosition` for an anchor or a position that is not a character boundary
within the text.
-/

namespace Editor

/-- The state of the display model. -/
structure DisplayModel where
  /-- The cells it lays text out in. -/
  cells : Display.Cells
  /-- The text of each snapshot it knows. -/
  texts : Array (SnapshotId × String) := #[]
  /-- The scenes published to it, oldest first. -/
  published : Array Scene := #[]
  /-- What it was asked of the window, oldest first. -/
  asked : Array Display.FrameRequest := #[]

namespace DisplayModel

/-- The scenes published so far, oldest first. -/
def scenes (model : DisplayModel) : Array Scene :=
  model.published

/-- The text of `snapshot`, if the model knows it. -/
def text? (model : DisplayModel) (snapshot : SnapshotId) : Option String :=
  (model.texts.find? (·.1 == snapshot)).map (·.2)

/-- Whether `char` is two cells across: the model's own list of blocks of
East Asian characters, not Unicode's table of widths. -/
def isWide (char : Char) : Bool :=
  let code := char.toNat
  (0x1100 ≤ code && code ≤ 0x115F) || (0x2E80 ≤ code && code ≤ 0xA4CF) ||
    (0xAC00 ≤ code && code ≤ 0xD7A3) ||
    (0xF900 ≤ code && code ≤ 0xFAFF) ||
    (0xFE30 ≤ code && code ≤ 0xFE4F) ||
    (0xFF00 ≤ code && code ≤ 0xFF60) ||
    (0xFFE0 ≤ code && code ≤ 0xFFE6)

/-- How many cells `char` takes when its first is `cell` cells from its
line's start: a tab up to the next multiple of `tabWidth` (taken as at least
1), a wide character two, any other one. -/
def span (tabWidth : Nat) (char : Char) (cell : Nat) : Nat :=
  let stop := max 1 tabWidth
  if char == '\t' then stop - cell % stop else if isWide char then 2 else 1

/-- A character of a line as the model places it. -/
structure Placed where
  /-- Its byte offset in the text. -/
  offset : Nat
  /-- Its first cell, counted from its line's start. -/
  cell : Nat
  /-- How many cells it takes. -/
  span : Nat
  deriving Inhabited

/-- One visual row as the model lays it out. -/
structure Laid where
  /-- The row's byte range, without its line break. -/
  row : Display.Row
  /-- The byte offset of each of its characters, in order. -/
  chars : Array Nat
  /-- The first cell of each of its characters, counted from the row's first
  cell. -/
  firsts : Array Nat
  /-- The cells its characters reach to, counted from the row's first cell:
  where the position at its end is. -/
  reach : Nat
  /-- The offset the positions this row holds stop before: the next row's
  start, or, for the last row of the text, one past its end. -/
  upTo : Nat
  /-- Whether it is the last row of its line, the one row of a line that
  holds the position at the line's end. -/
  lastOfLine : Bool
  /-- The index of its line in the text: the line feeds before it. -/
  line : Nat := 0
  /-- Whether it is the first row of its line, the one row of a line that
  the line's blocks are drawn above. -/
  firstOfLine : Bool := true
  /-- Whether it is a fold's placeholder row, which stands for the rows of
  the lines the fold covers (`collapse`). -/
  placeholder : Bool := false
  /-- Where its first cell starts, in pixels from the start of the text row:
  its line's wrap indent, 0 when none covers it ("The layout rule"). -/
  x : Nat := 0
  deriving Inhabited

/-- The lines of a text whose characters, from the byte offset `offset`, are
`chars`, added to `lines`, its tabs reaching to multiples of `tabWidth`, the next character's first cell being `cell`: for
each line, its characters as placed, the offset where they stop, and the
offset after its line break (its stop, for the last line). A carriage return
before a line feed is part of the break; any other character is one of the
line's. -/
def splitLines (tabWidth : Nat) :
    List Char →
      Nat → Nat → Array Placed → Array (Array Placed × Nat × Nat) → Array (Array Placed × Nat × Nat)
  | [], offset, _, line, lines => lines.push (line, offset, offset)
  | '\r' :: '\n' :: rest, offset, _, line, lines =>
    splitLines tabWidth rest (offset + 2) 0 #[] (lines.push (line, offset, offset + 2))
  | '\n' :: rest, offset, _, line, lines =>
    splitLines tabWidth rest (offset + 1) 0 #[] (lines.push (line, offset, offset + 1))
  | char :: rest, offset, cell, line, lines =>
    let width := span tabWidth char cell
    splitLines tabWidth rest (offset + char.utf8Size) (cell + width)
      (line.push { offset, cell, span := width }) lines

/-- How many cells a row of a view `width` pixels wide holds: as many whole
cells as fit, and at least one. -/
def columns (cells : Display.Cells) (width : Nat) : Nat :=
  max 1 (width / cells.advance)

/-- How the rows of one line are laid out: how many cells its first row
holds and how many each later one does, and where each starts, in pixels
from the start of the text row. -/
structure Geometry where
  /-- The cells its first row holds. -/
  firstCells : Nat
  /-- The cells each later row holds. -/
  restCells : Nat
  /-- Where its first row starts. -/
  firstX : Nat := 0
  /-- Where each later row starts. -/
  restX : Nat := 0

/-- The geometry of a line with no wrap indent: rows of `columns` cells,
each at 0. -/
def Geometry.plain (columns : Nat) : Geometry :=
  { firstCells := columns, restCells := columns }

/-- The row of a line laid out by `geometry` that the cell `cell`, counted
from the line's start, is in. -/
def Geometry.rowOf (geometry : Geometry) (cell : Nat) : Nat :=
  if cell < geometry.firstCells then 0
  else 1 + (cell - geometry.firstCells) / max 1 geometry.restCells

/-- The first cell, counted from the line's start, of the row `row` of a
line laid out by `geometry`. -/
def Geometry.startOf (geometry : Geometry) (row : Nat) : Nat :=
  if row == 0 then 0 else geometry.firstCells + (row - 1) * geometry.restCells

/-- The rows of one line whose characters, from the index `first`, are those
of `chars`, added to `laid`: a character is of the row its first cell is in
(`Geometry.rowOf`). `stop` is the offset where the line's characters stop
and `lineUpTo` the offset the positions of its last row stop before. -/
def layoutLine (chars : Array Placed) (geometry : Geometry) (stop lineUpTo first : Nat)
    (laid : Array Laid) : Array Laid :=
  if inLine : first < chars.size then
    let row := geometry.rowOf chars[first].cell
    let start := geometry.startOf row
    let held := (chars.extract first chars.size).takeWhile (geometry.rowOf ·.cell == row)
    let next := first + max 1 held.size
    let last := chars.size ≤ next
    let rowStop := if last then stop else chars[next]!.offset
    let reach := (held.back?.map fun back => back.cell + back.span - start).getD 0
    layoutLine chars geometry stop lineUpTo next
      (laid.push
        { row := ⟨chars[first].offset, rowStop⟩, chars := held.map (·.offset)
          firsts := held.map (·.cell - start), reach
          upTo := if last then lineUpTo else rowStop, lastOfLine := last
          x := if row == 0 then geometry.firstX else geometry.restX })
  else laid
termination_by chars.size - first
decreasing_by omega

/-- The layout rule: `text` in rows, each line's by `geometry`, which is
given the line's index, its characters as placed, the offset where it
starts and the offset where its characters stop. A character is of the row
its first cell is in; an empty line takes one empty row, at its geometry's
first x. -/
def layoutWith (text : String) (geometry : Nat → Array Placed → Nat → Nat → Geometry)
    (tabWidth : Nat := 8) : Array Laid :=
  Id.run do
    let lines := splitLines tabWidth text.toList 0 0 #[] #[]
    let mut laid := #[]
    let mut lineStart := 0
    for index in [0:lines.size] do
      let (chars, stop, after) := lines[index]!
      let lineUpTo := if index + 1 == lines.size then text.utf8ByteSize + 1 else after
      let first := laid.size
      let shape := geometry index chars lineStart stop
      if chars.isEmpty then
        laid :=
          laid.push
            { row := ⟨stop, stop⟩, chars := #[], firsts := #[], reach := 0, upTo := lineUpTo
              lastOfLine := true, x := shape.firstX }
      else
        laid := layoutLine chars shape stop lineUpTo 0 laid
      for place in [first:laid.size] do
        laid :=
          laid.modify place
            ({ · with
              line := index, firstOfLine := place == first })
      lineStart := after
    return laid

/-- The layout rule with no wrap indent: `text` in rows of `columns`
cells, its tabs reaching to multiples of `tabWidth`. -/
def layout (text : String) (columns : Nat) (tabWidth : Nat := 8) : Array Laid :=
  layoutWith text (fun _ _ _ _ => Geometry.plain columns) tabWidth

/-- The line of `text` that holds the byte offset `offset`: the line feeds
before it, an offset past the end being the end. An offset inside a
character is on that character's line, as the boundary before it is. -/
def lineOf (text : String) (offset : Nat) : Nat :=
  (text.toUTF8.extract 0 (min offset text.utf8ByteSize)).foldl
    (fun lines byte => if byte == 10 then lines + 1 else lines) 0

/-- The lines of `text` each fold of `folds` covers, as its first and its
last, for the folds a view shows: taken in order of start, the longer first
of two with one start, a fold whose first line an earlier shown one covers
dropped. A fold covers the lines that hold a byte of `[start, stop)`, a
line feed being the line's it ends, or the line of `start` when the range
is empty. -/
def foldLines (text : String) (folds : Array Fold) : Array (Nat × Nat) :=
  let size := text.utf8ByteSize
  let ordered :=
    folds.insertionSort fun a b => a.start < b.start || (a.start == b.start && a.stop > b.stop)
  ordered.foldl
    (fun shown fold =>
      let start := min fold.start size
      let stop := max start (min fold.stop size)
      let first := lineOf text start
      let last := lineOf text (if start < stop then stop - 1 else start)
      match shown.back? with
      | some (_, covered) => if first ≤ covered then shown else shown.push (first, last)
      | none => shown.push (first, last))
    #[]

/-- The first and the last line of `text` the range `[start, stop)` covers:
the lines that hold a byte of it, a line feed being the line's it ends, or
the line of `start` when it is empty, an offset past the end being the
end. -/
def coveredLines (text : String) (start stop : Nat) : Nat × Nat :=
  let size := text.utf8ByteSize
  let start := min start size
  let stop := max start (min stop size)
  (lineOf text start, lineOf text (if start < stop then stop - 1 else start))

/-- The wrap indent of line `line` of `text` among `indents`: the later
listed of those that cover it (`coveredLines`). -/
def indentOf (text : String) (indents : Array WrapIndent) (line : Nat) : Option WrapIndent :=
  indents.reverse.find? fun indent =>
    let (first, last) := coveredLines text indent.start indent.stop
    first ≤ line && line ≤ last

/-- The geometry of a line under `indent` in a view `width` pixels wide in
`cells` ("The layout rule"), whose characters as placed are `chars`, which
starts at the offset `lineStart` and whose characters stop at `stop`. An
indent at or past the width is 0. A hanging indent's later rows start where
its lead's characters end on the first row, when that is short of the
width; at the first-line indent otherwise, and for a lead of no byte or at
or past the line's end. A lead inside a character is moved back to the
character's start. -/
def indentGeometry (cells : Display.Cells) (width : Nat) (indent : WrapIndent)
    (chars : Array Placed) (lineStart stop : Nat) : Geometry :=
  let applied (x : Nat) : Nat := if x ≥ width then 0 else x
  let first := applied indent.first
  let rest :=
    match indent.rest with
    | .points x => applied x
    | .lead bytes =>
      let target := lineStart + bytes
      if bytes == 0 || stop ≤ target then first
      else
        -- The characters that end at or before the lead, so that one the
        -- lead is inside is not among them.
        let ends := (chars.extract 1 chars.size).map (·.offset) |>.push stop
        let spanned := (chars.zip ends).filter (·.2 ≤ target)
        let reach := (spanned.back?.map fun (char, _) => char.cell + char.span).getD 0
        let pen := first + reach * cells.advance
        if pen < width then pen else first
  let room (x : Nat) : Nat := max 1 ((width - x) / cells.advance)
  { firstCells := room first, restCells := room rest, firstX := first, restX := rest }

/-- The wrap indents the model lays a query of `snapshot` out under: those
of the last view of `snapshot` in the last scene published to it, none when
that scene shows no view of it or none has been published. -/
def indentsOf (model : DisplayModel) (snapshot : SnapshotId) : Array WrapIndent :=
  match model.published.back? with
  | none => #[]
  | some scene => ((scene.views.filter (·.snapshot == snapshot)).back?.map (·.indents)).getD #[]

/-- `laid` with the rows of each fold's covered lines (`foldLines`) made one
placeholder row: no characters, from the first covered line's start to the
last covered line's stop, holding the positions up to the last covered
row's `upTo`, as the first row of the fold's first line. -/
def collapse (laid : Array Laid) (folded : Array (Nat × Nat)) : Array Laid :=
  if folded.isEmpty then laid
  else
    laid.foldl
      (fun out row =>
        match folded.find? fun (first, last) => first ≤ row.line && row.line ≤ last with
        | none => out.push row
        | some (first, last) =>
          if row.line == first && row.firstOfLine then
            let final := (laid.filter (·.line == last)).back?.getD row
            out.push
              { row := ⟨row.row.start, final.row.stop⟩, chars := #[], firsts := #[], reach := 0
                upTo := final.upTo, lastOfLine := true, line := first, firstOfLine := true
                placeholder := true }
          else out)
      #[]

/-- Whether `offset` is a position of `text`: a character boundary within
it, its end included. -/
def isPosition (text : String) (offset : Nat) : Bool :=
  offset == text.utf8ByteSize ||
    (text.toList.foldl (fun (here, found) char => (here + char.utf8Size, found || here == offset))
        (0, false)).2

/-- The index of the row of `laid` that holds the position `offset`. -/
def rowOf (laid : Array Laid) (offset : Nat) : Nat :=
  (laid.findIdx? fun row => row.row.start <= offset && offset < row.upTo).getD 0

/-- The text of `snapshot`, laid out for a view `width` pixels wide under
the wrap indents of the last scene published (`indentsOf`), its tabs
reaching to multiples of `tabWidth`, with `folds` collapsed, with the
position `offset` checked: refused with `noSuchSnapshot` or
`badPosition`. -/
def laidOut (model : DisplayModel) (snapshot : SnapshotId) (width offset : Nat)
    (folds : Array Fold := #[]) (tabWidth : Nat := 8) : Except DisplayError (Array Laid) := do
  let some text := model.text? snapshot | throw .noSuchSnapshot
  unless isPosition text offset do
    throw .badPosition
  let indents := model.indentsOf snapshot
  let plain := Geometry.plain (columns model.cells width)
  let laid :=
    layoutWith text
      (fun line chars lineStart stop =>
        match indentOf text indents line with
        | some indent => indentGeometry model.cells width indent chars lineStart stop
        | none => plain)
      tabWidth
  return collapse laid (foldLines text folds)

/-- How many rows of a view `columns` cells wide the blocks of `blocks`
before the row `row` of a text laid out as `text` take: none unless it is
its line's first row, and otherwise, for each block whose `before` is on
its line, the rows its text wraps to. -/
def blockRows (text : String) (columns : Nat) (blocks : Array Block) (row : Laid) : Nat :=
  if !row.firstOfLine then 0
  else
    blocks.foldl
      (fun rows block =>
        if lineOf text block.before == row.line then rows + (layout block.text columns).size
        else rows)
      0

/-- The rows of `laid` a view `capacity` rows tall shows from the row
`first`, each with the block rows shown above it (`above` gives a row's
blocks' rows): a row's blocks with it or not at all, the walk stopping at
the first that does not fit, but the first row's left out when they do not
fit with it (`Editor/Display.lean`, "Blocks"). -/
def shownFrom (laid : Array Laid) (first capacity : Nat) (above : Laid → Nat) : Array (Nat × Nat) :=
  Id.run do
    let mut shown := #[]
    let mut used := 0
    for index in [first:laid.size] do
      let blocks := above laid[index]!
      if used + 1 + blocks ≤ capacity then
        shown := shown.push (index, blocks)
        used := used + 1 + blocks
      else if index == first && 1 ≤ capacity then
        shown := shown.push (index, 0)
        used := 1
      else
        break
    return shown

/-- The rows a view shows, each with the block rows above it: from the row
that holds the anchor, as many as fit its height with its blocks, fewer at
the end of the text; the view less its padding, as points at scale 1. -/
def shownRows (model : DisplayModel) (snapshot : SnapshotId) (width height anchor : Nat)
    (blocks : Array Block) (folds : Array Fold := #[]) (tabWidth : Nat := 8) :
    Except DisplayError (Array Laid × Array (Nat × Nat)) := do
  let laid ← model.laidOut snapshot width anchor folds tabWidth
  let text := (model.text? snapshot).getD ""
  let columns := columns model.cells width
  let shown :=
    shownFrom laid (rowOf laid anchor) (height / model.cells.lineHeight)
      (blockRows text columns blocks)
  return (laid, shown)

/-- The rows a view shows: from the row that holds the anchor, as many as
whole rows fit its height, its blocks' rows counted among them, fewer at the
end of the text; the view less its padding, as points at scale 1. -/
def rows (model : DisplayModel) (query : Display.RowsQuery) :
    Except DisplayError (Array Display.Row) := do
  let width := query.width - 2 * query.padding.across - query.padding.gutter
  let height := query.height - 2 * query.padding.down - query.padding.top
  let (laid, shown) ←
    model.shownRows query.snapshot width height query.anchor query.blocks query.folds query.tabWidth
  return shown.map fun (index, _) => laid[index]!.row

/-- The position at the cell `aimed` of `row`, counted from its first cell:
the character that cell is in; past its last character the row's end on a
line's last row and the row's last character on any other; on a fold's
placeholder the fold's start. -/
def atCell (row : Laid) (aimed : Nat) : Nat :=
  if row.placeholder then row.row.start
  else
    if aimed < row.reach then row.chars[(row.firsts.filter (· ≤ aimed)).size - 1]?.getD row.row.stop
    else if row.lastOfLine then row.row.stop else row.chars.back?.getD row.row.stop

/-- Where a position goes: to the row `query.lines` from the one that holds
it, kept within the first and the last row, at the cell the goal aims for
(`(goal - x) / advance` of a row whose first cell is at `x`, its first cell
for a goal left of it, or the position's own first cell when there is no
goal, whose x, its row's `x` and its cells, is the goal passed back):
the character that cell is in. Past the row's last character it is the
row's end on a line's last row and the row's last character on any other.
On a fold's placeholder it is the fold's start. The goal passed back is the
one aimed for. -/
def move (model : DisplayModel) (query : Display.MoveQuery) : Except DisplayError Display.Moved :=
  do
  let laid ←
    model.laidOut query.snapshot (query.width - 2 * query.across - query.gutter) query.position
        query.folds query.tabWidth
  let here := rowOf laid query.position
  let held := laid[here]!
  let own := held.firsts[(held.chars.filter (· < query.position)).size]?.getD held.reach
  let goal := query.goal.getD (held.x + own * model.cells.advance)
  let target := (max 0 (min (here + query.lines) (laid.size - 1 : Int))).toNat
  let row := laid[target]!
  -- A goal left of the row's start aims at its first cell.
  return { position := atCell row ((goal - row.x) / model.cells.advance), goal }

/-- Where a position is drawn in a view: on its row, when that is among the
rows `rows` shows, at `y = down + top + k * lineHeight`, where `k` is the
rows shown above it, block rows included, `lineHeight` tall, and at `x =
across + gutter + rowX + cell * advance`, where `rowX` is where its row
starts and `cell` the position's first cell in its row as a move counts it;
none when the rows shown do not hold it. -/
def spot (model : DisplayModel) (query : Display.SpotQuery) :
    Except DisplayError (Option Display.Spot) := do
  let width := query.width - 2 * query.padding.across - query.padding.gutter
  let height := query.height - 2 * query.padding.down - query.padding.top
  let (laid, shown) ←
    model.shownRows query.snapshot width height query.anchor query.blocks query.folds query.tabWidth
  discard <| model.laidOut query.snapshot width query.position
  let here := rowOf laid query.position
  let some place := shown.findIdx? (·.1 == here) | return none
  let above := (shown.extract 0 place).foldl (fun rows (_, blocks) => rows + 1 + blocks) 0
  let rowsDown := above + shown[place]!.2
  let held := laid[here]!
  let cell := held.firsts[(held.chars.filter (· < query.position)).size]?.getD held.reach
  return some
      { x := query.padding.across + query.padding.gutter + held.x + cell * model.cells.advance
        y := query.padding.down + query.padding.top + rowsDown * model.cells.lineHeight
        height := model.cells.lineHeight }

/-- The position at the point `(query.x, query.y)` of a view, the view less
its padding as for `spot`: on the first row shown whose bottom, `(k + 1) *
lineHeight` below the first row's top for the `k` rows above it and itself,
block rows included, is below `y - down - top`, or the last row shown when
none is; there, `atCell` of the cell `(x - across - gutter - rowX) /
advance`, each subtraction stopping at 0. The anchor when no row is
shown. Every edge here is a whole pixel, so the pixel's centre, which the
real binding hits at (`Display.positionAt`), is in the cell and the row its
corner is in, and the whole-pixel division answers the same. -/
def hit (model : DisplayModel) (query : Display.HitQuery) : Except DisplayError Nat := do
  let width := query.width - 2 * query.padding.across - query.padding.gutter
  let height := query.height - 2 * query.padding.down - query.padding.top
  let (laid, shown) ←
    model.shownRows query.snapshot width height query.anchor query.blocks query.folds query.tabWidth
  let some last := shown.back? | return query.anchor
  let down := query.y - query.padding.down - query.padding.top
  let (_, under) :=
    shown.foldl
      (fun (above, found) (index, blocks) =>
        let rows := above + blocks + 1
        match found with
        | some _ => (rows, found)
        | none => (rows, if down < rows * model.cells.lineHeight then some index else none))
      (0, none)
  let row := laid[under.getD last.1]!
  let across := query.x - query.padding.across - query.padding.gutter
  return atCell row ((across - row.x) / model.cells.advance)

/-- How wide a run is ("The layout rule"): the cells of its first line
times `advance`. -/
def measure (cells : Display.Cells) (query : Display.MeasureQuery) : Nat :=
  let first := (splitLines 8 query.text.toList 0 0 #[] #[])[0]?.map (·.1) |>.getD #[]
  ((first.back?.map fun last => last.cell + last.span).getD 0) * cells.advance

/-- Answers `request`: a scene is recorded, a request of the window is
recorded and answers nothing, and a query is answered from the model as it
is. -/
def handle : (request : DisplayRequest) → DisplayModel → request.Reply × DisplayModel
  | .publish scene, model => ((), { model with published := model.published.push scene })
  | .rows query, model => (model.rows query, model)
  | .move query, model => (model.move query, model)
  | .spot query, model => (model.spot query, model)
  | .hit query, model => (model.hit query, model)
  | .heights, model => (model.cells.heights, model)
  | .measure query, model => (measure model.cells query, model)
  | .frame request, model => ((), { model with asked := model.asked.push request })

end DisplayModel

/-- Runs a display program against the model `model`: its result, or the
refusal it failed with, and the model after its last request. -/
def DisplayM.runModel {α : Type} (program : DisplayM α) (model : DisplayModel) :
    Except DisplayError α × DisplayModel :=
  Program.run (port := displayPort) DisplayModel.handle program.run model

end Editor
