import Editor.Indent
import Editor.Jumps
import Evil
import Evil.Characters
import Evil.Fill
import Evil.Motions
import Evil.Objects
import Evil.Registers
import ExApi

/-!
# Evil's operators

Vim's operators as vocabulary entries (`Editor/Vocabulary.lean`,
"Operators"), the table the operate command looks names up in
(`operators`), and the command (`operate`), which composes an operator with
what it acts on (`docs/design/keymaps-and-modes.md`, "Operators as built").
The names are the ones the Vim scheme's default tables bind keys to
(`Evil/Vim/Default.lean`). Nothing here names a key.

## The operate command

`operate operators motions objects` is the command an operator's keys run:
a function of the three tables it looks names up in, as the move command is
of one (`Evil.lean`), so the caller supplies the vocabulary.

- **Its arguments are the layout the Vim scheme compiles an operator to**
  (`Evil/Vim.lean`, "Edits"): the operator's name, the kind
  of what it acts on, that thing's name, the count, 0 for none, and the
  register's name, empty for none. A motion's argument, when it has one, is
  a string right after the motion's name, so the register stays last.
- **It keeps and says what the motion hands back** (`Vocabulary.Taken`):
  the find it made as the last find (`setLastFind`), and its `said` in the
  echo area once the operator has acted. A motion that failed gives the
  command up, or breaks it off, with its `said` in place of `cannotMove`.
  A give-up rolls the find back: `dfz` where the line has no `z` leaves the
  last find as it was, where Vim keeps `z`, a recorded departure.
- **It reads the selection once, when it is called**: the head the stretch
  is worked out from, and the selection every edit of the operator carries
  as the one before (`Operand.before`), so an undo hands back the cursor
  the user saw.
- **It works the stretch out and hands it to the operator**: for the kind
  `motion`, from where the motion leads (`stretch`); for the kind `lines`,
  which is the doubled key, the head's line and `count - 1` lines below,
  stopped at the last line ("The doubled operator on the last line"); for
  the kind `text-object`, from what the object covers ("A text object
  under an operator"); for the kind `selection`, which an operator's key in a visual state
  compiles to, what the selection covers. A selection of the line shape
  is the lines of its two ends. Any other is
  what the text port says its primary range covers by its shape
  (`TextId.extents`), stopped where the last line's content ends. An end
  inside a shown fold (`BufferId.shownFolds`) takes the fold whole
  (`Fold.cover`): for the line shape, the fold's first or last line; for
  the others, the fold's start or where its last line's content ends; the two
  rules below for a stretch that stops at a line's start and for a
  deletion over lines are a motion's and are not applied, as Vim applies
  neither in Visual mode. A count is ignored. The window then keeps no
  wanted column.
- **Whole lines take a shown fold whole**: a motion's stretch of whole
  lines whose first or last row is inside a shown fold reaches from the
  fold's first row or through its last (`Fold.cover`), so `dj` from the
  row above a fold takes the fold. The doubled operator starts at the
  first row of a fold that holds the head's row and counts a fold as one
  line (`Fold.stepRows`), so `dd` on a placeholder takes the fold's rows,
  and its count gives up on a fold that reaches the last line as on the
  last line.
- **The operator's key left the visual state**, so the command is told
  normal state's report, or insert state's for a change, and what it
  leaves is one cursor of that shape.
- **A call that cannot be made gives up** (`giveUp`, `Editor/Api.lean`),
  each with a sentence a function makes: an operator no entry has
  (`noSuchOperator`), a motion no entry has (`noSuchMotion`), a text
  object no entry has (`noSuchObject`, `Evil/Objects.lean`), a text
  object that is not there (`noObjectHere`), and arguments that are not
  the layout (`noOperatorNamed`). It gives up and does not only say so:
  the key that ran it may have entered a state and has been made the last
  change, and a command that gives up is rolled back with the scheme put
  back at rest.

## A text object under an operator

The kind `text-object` names an entry of `objects`, which is asked from the
head with the count (`Vocabulary.Within`, with no anchor) and answers what
it covers (`Vocabulary.Span`).

- **An object that is not there gives up** (`noObjectHere`), as a motion
  that did not move does: nothing is taken, the register is as it was, a
  change begins no insert, and the edit is not the last change. Vim fails
  the object and beeps.
- **What the operator takes is worked out as for a motion** (`stretch`),
  from the span's start, as the head, to its stop, with its reach as the
  motion's: so an exclusive object that stops at a line's start takes
  whole lines from an indent (`di{` over lines), and Vi's rule makes `daw`
  of a last word on its own line whole lines, as Vim's `op_delete` does.
  The operand's `rest` is the span's start.
- **An object that covers no cell first moves the cursor to its start**,
  rested, as Vim's `do_pending_operator` does: `d i (` on `f|()` leaves
  `f(|)`, and `y i (` there empties the register with the cursor on `)`.

## The doubled operator on the last line

A doubled operator with a count above 1 on the last line (`lastLine`)
gives up (`noLineBelow`): `2dd`, `2cc` and `2yy` there, `d2d`, and `dd`
replayed there with a count. Nothing is taken, the register is as it was,
a change begins no insert, and the edit is not the last change.

- **It is Vim's rule.** Vim's doubled operator first goes down `count - 1`
  lines, and going down fails on the last line, which cancels the
  operator, where from a line above a count past the text stops at the
  last line and does not fail. That is the rule of `down` under an
  operator with a count one less (`Evil/Motions.lean`), and `d2$`
  gives up there for the same reason.
- **It holds in a text of one line and in the empty text**, whose one
  line is the last: `2yy` in the empty text gives up, where `yy` yanks a
  line break.
- **A count of 1 never fails**: `dd`, `1dd` and `1d1d` take the last
  line.

## What an operator takes

`stretch` works out what an operator acts on from the head and from where
the motion leads under an operator (`Motion.taken`), by Vim's rules, in
order:

- **A motion that failed cancels the operator** (`cannotMove`), as Vim
  cancels it: nothing is taken, the register is as it was, a change begins
  no insert, and the edit is not the last change. The operate command sees
  to it before it asks for a stretch.
  - **Where the motion did not move**, the command gives up (`giveUp`):
    `dj` on the last line, `d2$` there, `db` at the text's start.
  - **Where the motion moved before it failed**, the cursor goes where it
    got to and the command breaks off (`breakOff`, `Editor/Api.lean`),
    which keeps the cursor and puts the scheme back at rest as a give-up
    does: `d3b` that comes to rest on an empty first line with a step left
    over leaves the cursor on that line, as Vim does. The cursor is one
    range of the shape the selection had before the command, rested as a
    view that extends no selection rests one, since that is the state the
    scheme goes back to; the window then keeps no wanted column. Whether
    the motion moved is asked of the rested position, so a raw target
    that rests where the cursor was has not moved it.
  - Of the motions that ship only `word-backward` and `bigword-backward`
    fail after moving. A replayed change breaks its replay off the same
    way (`Evil/Repeat.lean`).
- **A motion whose reach is `lines`** takes the lines of the head and of
  its target, and those between.
- **Otherwise cells from the lower of the two to the higher.** A motion
  whose reach
  is `inclusive` takes the cell at the higher end too, unless that end is
  where its line's content ends: a line break, or the text's end.
- **The stretch stops no later than where the last line's content ends**
  (`lastLine`): a text that ends in a line feed has an empty last row,
  which is no line, and Vim cannot address the line feed before it.
- **An exclusive stretch that stops at a line's start, and so starts on an
  earlier line**: when it starts at or before its own line's first
  non-blank, it is the whole lines from its first to the line before its
  stop. Otherwise it stops where the line before ends. These are Vim's two
  exceptions for an exclusive motion whose end is in column 1.
- **Vi's rule, for an operator that says so** (`linesOverBlanks`, which
  `delete` alone does): cells that start at or before their line's first
  non-blank, stop on a later line, and have only blanks between their stop
  and that line's end are that many whole lines. So `d2$` from a line's
  indent takes two lines where `y2$` takes cells.
- **Otherwise the stretch is those cells, with the motion's reach.**

## What an operator does

| | Cells that are not empty | No cell | Lines |
|---|---|---|---|
| `delete` | The register is the cells' text. They are deleted. The cursor goes to their start, rested | Nothing is done, and the register is as it was | The register is the lines, line-wise. They are deleted, and the buffer's lowercase marks on them erased (`Jumps.deleteRows`). The cursor goes to the first non-blank of the line now where the first was |
| `yank` | The register is the cells' text. The cursor goes to their start, rested | The register is the empty text. The cursor stays | The register is the lines, line-wise. The cursor goes to the operand's `rest`, rested |
| `change` | The register is the cells' text. They are deleted. The selection is a bar at their start | Nothing is deleted. The register is as it was, unless the reach is `inclusive` and the text is not empty, when it is the empty text. The selection is a bar where the cells would start | The register is the lines, line-wise. The text from the first line's start to where the last line's content ends is deleted, so one line break stays, and the buffer's lowercase marks on the lines after the first are erased and those on the first kept (`Jumps.deleteRows`), so the edit, which stops at a row's start when the last line is empty, does not erase them. The selection is a bar at that line's start |
| `replace` | The text of the register the call names (`fetch`) goes in place of the cells, as it is, line breaks included. The cursor goes on the last cell put, or on the first when the text holds a line break, as a character-wise `P` leaves it. The unnamed register is the cells' text | The text is put where the cells would start, as for cells | The text goes in place of the lines, with the buffer's line ending added to a character-wise one; below a last line with no line break its last line break is left out, so the text ends the way it ended. The cursor goes to the first non-blank of the first line put. The unnamed register is the lines, line-wise |
| `indent` | The rows from the first cell's through the last cell's | The row the cells would start on | The lines |
| `join`, `join-raw` | The rows of the cells, joined, at least two; no key reaches this yet | The row the cells would start on and the next | The lines, joined, at least two |
| `upcase`, `downcase`, `invert-case` | The cells' text is mapped. The cursor goes to their start, rested | Nothing is changed, and the cursor rests where the cells would start | The lines' text is mapped, their line breaks kept. The cursor goes to the first line's start |
| `shift-right`, `shift-left` | The rows from the first cell's through the last cell's | The row the cells would start on | The lines |
| `format`, `format-keep` | The rows from the first cell's through the last cell's | The row the cells would start on | The lines |
| `filter` | The rows from the first cell's through the last cell's | The row the cells would start on | The lines |

- **`indent` is Vim's `=`.** Whatever it is handed, it acts on whole rows,
  as Vim's `=` does: each row's leading whitespace becomes its level times
  the buffer's indent unit (`Target.indentUnit`), and a blank row's
  becomes nothing; a row inside a multi-line string or block comment keeps
  its own (`TextId.reindentEdits`, `Editor/Indent.lean`). All the rows'
  edits are one edit that carries the selection from before the command
  (`Target.replaceEachCarrying`), so one `u` gives back the text and the
  cursor; with no edit the text is not touched. The cursor goes to the
  first non-blank of the first row, rested, as Vim's `op_reindent` leaves
  it. No register is read or written: a register named before `=` is
  taken and ignored. With no levels to read, a buffer with no syntax tree,
  a tree that keeps no indents query, or a text whose last edit's tree is
  not delivered yet, it gives up (`cannotIndent`), having changed nothing,
  so it is not the last change. `.` replays it over the rows from the
  cursor, as for any operator; over a visual selection it is not repeated.
  Vim's own `=` reads `indentexpr` or `cindent`, so its levels are its own;
  ours are the indents query's, a recorded departure.
- **`join` and `join-raw` are Vim's `J` and `gJ`** ("Joining lines",
  below).
- **`upcase`, `downcase` and `invert-case` are Vim's `gU`, `gu` and `g~`**
  ("Changing case", below), **`shift-right` and `shift-left` its `>`
  and `<`** ("Shifting lines", below), **`format` and `format-keep`
  its `gq` and `gw`** ("Filling lines", below), and **`filter` its `!`**
  ("Filtering lines", below).
- **`replace` is the visual Paste** (`Evil/Clipboard.lean`), which
  no default key binds. It fetches the register first, before any edit,
  so with nothing to put (`nothingToPut`, `clipboardUnavailable`) it gives
  up having changed nothing. It sets the unnamed register directly and
  never through `store`, so the text it replaces never reaches the
  clipboard and is not pushed on the kill ring: a put is no yank or
  deletion. Its one request of the clipboard is that first read. As in
  Vim, the register it put from is otherwise as it was. A line-wise text
  put in place of a character-wise selection goes in as it is, where Vim
  would split the line.

- **In the empty text `delete` and `change` do nothing to the text or the
  register**, and `change` still leaves its bar; `yank` follows the table,
  so `yy` there yanks one line break, line-wise.
- **A line-wise register's text** is the lines from the first line's start
  through the last line's line break (`linesOf`), and the buffer's line
  ending (`Buffer.lineEnding`) is added when the last line has none.
- **A line-wise deletion leaves the text ending the way it ended.** The
  lines go from the first line's start through the last line's line break.
  When the last of them is the text's last line and has no line break, the
  line break before the first goes instead (`Lines.cut`), so deleting the
  last line of `a⏎b` leaves `a`, and of `a⏎b⏎` leaves `a⏎`. The cursor
  then goes to the first non-blank of the line before, there being none
  after.

- **The no-cell column is Vim's**, quirks included: `yh` at a line's start
  empties the register, `dh` and `ch` there leave it, and `c$` on an empty
  line empties it, which is the `inclusive` case.
- **`change` begins an insert only when a key that enters insert state
  runs it.** It leaves one range of the shape its call's report says, at
  the start of what it took, put where the report's state lets a cursor
  rest (`settle`): under insert state's report that is a bar there. Run by
  its name in normal state it is told normal state's report: it deletes,
  and the cursor rests there. The deletion and the text typed after it are
  one step of the history, which is the loop's rule for an insert session
  (`Editor/Loop.lean`, "Insert sessions"); nothing here sets a boundary.
- **An edit carries the selection from before the command and the cursor
  it leaves**, before that cursor is rested, in the shape of the call's
  report (`Target.replaceCarrying`).
- **The register is set last** (`store`, `Evil/Registers.lean`), and the
  store also pushes what it took onto the kill ring, labelled a yank or, by
  Vim's numbering rule over the text and the motion the operand was taken
  by (`deletionMade`, `Vocabulary.Operand.motion`), a deletion that
  `"1` to `"9` or `"-` read, and under a letter register that label
  filtered by `Made.forLetter` ("The numbered registers" and "The named
  registers", in that module's docs).

## Joining lines

`join` and `join-raw` (`joining`) take the rows of what they are handed,
and the row below when that is one row, so `J` and `2J` both join two
lines. With no line below the last row (`lastLine`) they give up
(`noLineBelow`), having changed nothing. Each line break between the rows
goes:

- **`join`, `J`**, takes the next line's leading blanks with it, so a
  blank-only line goes whole, and puts `joinSeparator` in their place: one
  space, or none when the line joined so far is empty or ends in a blank,
  when the next line's rest is empty, or when it starts with `)`, as Vim's
  `do_join` rules. The rule reads the joined line's ending, so `3J` over
  `a`, an empty line and `b` gives `a b`.
- **`join-raw`, `gJ`**, takes only the line break and puts nothing.

Rows are cells, so a CRLF line break goes whole. All the joins are one
edit that carries the selection from before the command
(`Target.replaceEachCarrying`), so one `u` gives them back. The cursor goes
to the last join: on the space put, or on the first character the last
line brought, or rested on the line's last cell when it brought none. No
register is read or written. Comment-leader removal (`formatoptions` `j`)
is deferred.

## Changing case

`upcase`, `downcase` and `invert-case` (`casing`, over `Evil.upcase`,
`Evil.downcase` and `Evil.invertCase` of `Evil/Characters.lean`) map the
text of what they are handed: cells as they are, and whole lines from the
first's start to where the last's content ends, so no line break is
touched and a CRLF one stays whole.

- **The map is ASCII only**: a letter outside ASCII is left as it is, and
  no special casing (`ß` to `SS`) is done, a recorded departure
  (`Evil/Characters.lean`, "Case is mapped for ASCII letters only").
- **The cursor goes to the stretch's start**, rested, as evil's operators
  leave it: for lines, the first line's start, as `evil-upcase` over lines
  moves point to the stretch's beginning.
- **The edit is made only when the text changed**, and it carries the
  selection from before the command, so one `u` gives back the text and
  the cursor. No register is read or written: a register named before the
  key is taken and ignored.

## Shifting lines

`shift-right` and `shift-left` (`shifting`) take the rows of what they are
handed as `=` does (`rowsOf`): whole lines, the rows of the first and last
cells, or the row an empty stretch would start on. Each row's leading
blanks, spaces and tabs, become:

- **On a blank row, nothing**, for both: an empty row stays empty and a row
  of blanks only is emptied, evil's rule without `preserve-empty`; Vim
  shifts a row of blanks, a recorded departure.
- **On any other row, `shiftedIndent`**: the blanks' width in columns
  (the core's `Indent.columnsOf`, a tab going to the next multiple of the
  buffer's tab width, `Target.tabWidth`, the one the display draws it at) rounded to a
  whole level of the buffer's indent unit (`Target.indentUnit`, the one `=`
  reads) and moved one level, written in the unit: spaces for a unit of
  spaces, tabs for a tab. Rounding is evil's `evil-shift-round`, on by
  default: `>` on two spaces with a unit of four gives four and `<` on two
  gives none, where Vim's default `noshiftround` keeps the remainder, a
  recorded departure.

The rows' edits are one edit that carries the selection from before the
command (`Target.replaceEachCarrying`), so one `u` gives them back; with no
edit the text is not touched. The cursor goes to the first non-blank of the
first row, rested, as Vim's `op_shift` leaves it. No register is read or
written, and nothing gives up: a shift needs no syntax tree. A count is the
stretch's: `3>>` is the doubled operator over three lines, and `2>>` on the
last line gives up as `2dd` does.

## Filling lines

`format` and `format-keep` (`formatting`) take the rows of what they are
handed as `=` does (`rowsOf`): whole lines, the rows of the first and last
cells, or the row an empty stretch would start on. The rows' contents,
from the first's start to where the last's content ends, each ending at its
own line break as the text model reads rows (`textRows`: a line feed with
the carriage return before it, if any, so a text that mixes LF and CRLF
splits at each), are refilled at the text width (`fill` and `Fill.width`,
`Evil/Fill.lean`, which hold the rules). When that changes them, the
refilled lines are joined by the buffer's line ending
(`Buffer.lineEnding`), the one evil writes for every line break it makes,
as a line-wise register's added ending and `o` do; so a line break of the
other kind among the rows becomes the buffer's. When it changes nothing
the text is not touched, its line breaks included. The text after the last
row's content is not touched, so a last line with no line break keeps
none.

- **The text width** is `evil-api`'s package setting `EvilApi.textWidth`,
  read at the extension point `EvilApi.TextWidth`; with none, or 0, it is
  79 (`EvilApi.defaultTextWidth`).
- **`format`, `gq`, leaves the cursor on the first non-blank of the last
  row the refilled lines take**, rested, as evil's `evil-fill-and-move`
  does.
- **`format-keep`, `gw`, leaves the cursor on the character it was on**
  (`keptHead`), as `evil-fill`'s `save-excursion` keeps point on text the
  fill does not change: where it was when the text is unchanged or the
  cursor is before the rows; after them, moved by the change in length; on
  a blank row among them, on the same column of that row, since a fill
  keeps each blank row as it is and makes no row blank;
  elsewhere inside them, on the character with as many characters a fill
  keeps before it, since a fill changes only blanks and line breaks. In the
  indent of a paragraph's first row (the rows' first, or one after a blank
  row), which the fill keeps, it stays on the same column of the row that
  paragraph starts on, whatever paragraphs come before it. On any other
  blank of a row with words, or its line break, it goes after the word
  before it: on the space the fill leaves after that word, or on the word's
  last character when the word ends its line; so on trailing blanks and
  between words it stays on its row, and in the indent of a paragraph's
  later row, which the fill removes, it goes to the row the word before it
  ends on.
- **The edit is made only when the text changed**, and it carries the
  selection from before the command, so one `u` gives back the text and
  the cursor. No register is read or written: a register named before the
  key is taken and ignored. Nothing gives up but the doubled operator with
  a count on the last line.

## Filtering lines

`filter` (`filter`), Vim's `!`, takes the rows of what it is handed as `=`
does (`rowsOf`) and changes no text itself: it rests the cursor at the
first row's start, as evil's operators move point to the stretch's start,
and asks the ex line for its line with the rows' range and `!` already
typed (`ExApi.asking`, `filterRange`): `4,6!`, or `4!` for one row. Typing
a command there and accepting it runs the ex line's own filter of a range
(`:{range}!cmd`, `shell-api`'s `shell-filter`), which replaces the rows
with what the command prints.

- **The range is written as absolute line numbers**, where Vim writes
  `.,.+2!` from normal state and `'<,'>!` from a visual one: the ex line's
  parser (`Ex.parse`, `lean/Editor/Ex/Line.lean`) has neither offsets nor
  marks as addresses. The numbers name the same lines.
- **`!` is not the last change**: it changes no text, so `.` does not
  repeat a filter, where Vim's `.` does, a recorded departure.
- No register is read or written: a register named before the key is
  taken and ignored.

Pinned by `EvilTest.evilOperatorChecks`, by key, under the Vim scheme
that ships, `indent` by `EvilTest.evilIndentChecks` and, over the
library's Rust grammar, `EvilTest.Linked.evilIndentChecks`, `join` and
`join-raw` by `EvilTest.evilJoinChecks`, the case operators by
`EvilTest.evilCaseChecks`, the shift operators by
`EvilTest.evilShiftChecks`, and the format operators by
`EvilTest.evilFillChecks` and `EvilTest.evilFormatChecks`, and `filter` by
`EvilTest.evilFilterChecks`.
-/

namespace Editor.Evil

/-- What the operate command gives up with for a name the vocabulary has no
operator of. -/
def noSuchOperator (name : String) : String :=
  s!"{name}: no such operator"

/-- What the operate command gives up with when its arguments are not the
layout an operator is compiled to: the call is malformed, so it says what
the command expects. -/
def noOperatorNamed : String :=
  "no operator named (expects an operator's name, the kind of what it acts on, that thing's name, a count and a register's name)"

/-- What the operate command gives up with when a doubled operator with a
count above 1 is on the last line, where no line is below to count. -/
def noLineBelow : String :=
  "no line below"

/-- What `operator` acts on in `text` when its head is at `head` and the
motion it waits for leads to `taken` ("What an operator takes", in the
module docs). -/
def stretch (operator : Vocabulary.Operator) (text : TextId) (head : Nat)
    (taken : Vocabulary.Taken) : TextM Vocabulary.Stretch := do
  let high := max head taken.head
  if taken.reach == .lines then
    return .lines (← rowOf text (min head taken.head)) (← rowOf text high)
  -- Through the cell at the higher end, where there is one on its line.
  let through ←
    if taken.reach == .inclusive && high < (← text.motion .lineEnd high) then
      text.motion .nextCell high
    else
      pure high
  let limit ← text.motion .lineEnd (← text.offsetOf ⟨← lastLine text, 0⟩)
  let stop := min through limit
  let start := min (min head taken.head) stop
  -- An exclusive stretch that stops at a line's start began on an earlier
  -- line: from that line's indent it is whole lines, and otherwise it stops
  -- where the line before ends.
  if taken.reach == .exclusive && start < stop && (← text.motion .lineStart stop) == stop then
    if start ≤ (← text.motion .lineFirstNonBlank start) then
      return .lines (← rowOf text start) ((← rowOf text stop) - 1)
    return .cells ⟨start, ← text.motion .previousCell stop⟩ taken.reach
  -- Vi's rule: cells from a line's indent to the blanks that end a later
  -- line are whole lines, for an operator that says so.
  if operator.linesOverBlanks then
    let first ← rowOf text start
    let last ← rowOf text stop
    if
        first < last && start ≤ (← text.motion .lineFirstNonBlank start) &&
          blanksOnly (← text.slice stop (← text.motion .lineEnd stop)) then
      return .lines first last
  return .cells ⟨start, stop⟩ taken.reach

/-- Whole lines of a text, as offsets. -/
structure Lines where
  /-- Where the first line starts. -/
  start : Nat
  /-- Where the last line's content ends. -/
  content : Nat
  /-- Where the line after the last starts, past the last line's line break,
  or the text's end. -/
  stop : Nat
  /-- Where a deletion of the lines starts, so that the text ends the way it
  ended: `start`, or, when the last of them has no line break and a line
  is before the first, where that line's content ends, so its line break
  goes instead. -/
  cut : Nat
  /-- Whether the lines run to the text's end: no line follows them. -/
  final : Bool
  /-- The lines' text as a line-wise register holds it: from `start` up to
  `stop`, and then the buffer's line ending when the last line has no line
  break. -/
  taken : String

/-- The lines of `target`'s text from the row `first` through the row
`last`. -/
def linesOf (target : Target) (first last : Nat) : TextM Lines := do
  let text := target.buffer.text
  let length ← text.byteLength
  let start ← text.offsetOf ⟨first, 0⟩
  let content ← text.motion .lineEnd (← text.offsetOf ⟨last, 0⟩)
  let stop ←
    if last + 1 < (← text.rowCount) then
      text.offsetOf ⟨last + 1, 0⟩
    else
      pure length
  let bare := stop == content
  let cut ←
    if bare && first > 0 then
      text.motion .lineEnd (← text.offsetOf ⟨first - 1, 0⟩)
    else
      pure start
  return {
      start, content, stop, cut, final := stop == length
      taken := (← text.slice start stop) ++ if bare then target.buffer.lineEnding.text else "" }

/-- The operator that deletes what it is handed into the register and onto
the kill ring, numbered or small by Vim's rule (`deletionMade`) ("What an
operator does", in the module docs). -/
def delete : Vocabulary.Operator :=
  { name := "delete"
    linesOverBlanks := true
    act := fun call operand => do
      match operand.stretch with
      | .cells extent _ =>
        unless extent.start == extent.stop do
          let taken ← call.target.buffer.text.slice extent.start extent.stop
          call.target.replaceCarrying extent "" operand.before (cursorAt call extent.start)
          settle call extent.start
          store operand.register { text := taken } (deletionMade { text := taken } operand.motion)
      | .lines first last =>
        let text := call.target.buffer.text
        -- The empty text has no line to delete.
        if (← text.byteLength) == 0 then
          return
        let lines ← linesOf call.target first last
        -- The first non-blank of the line that follows, in the text the
        -- deletion leaves; of the line before when none follows; and 0 when
        -- there is neither.
        let after ←
          if !lines.final then
            pure ((← text.motion .lineFirstNonBlank lines.stop) - (lines.stop - lines.cut))
          else if first > 0 then
            text.motion .lineFirstNonBlank (← text.offsetOf ⟨first - 1, 0⟩)
          else
            pure 0
        Jumps.deleteRows call.target.window.buffer first last
        call.target.replaceCarrying ⟨lines.cut, lines.stop⟩ "" operand.before (cursorAt call after)
        settle call after
        store operand.register { text := lines.taken, linewise := true } .numbered }

/-- The operator that puts an insert in place of what it is handed, which
goes into the register ("What an operator does", in the module docs). It
leaves the selection as its call's report says a view's is, at the start of
what it took: a bar there when a key that enters insert state ran it, and
the cursor resting there otherwise. -/
def change : Vocabulary.Operator :=
  { name := "change"
    replaces := true
    act := fun call operand => do
      match operand.stretch with
      | .cells extent reach =>
        if extent.start == extent.stop then
          settle call extent.start
          if reach == .inclusive && (← call.target.buffer.text.byteLength) > 0 then
            store operand.register { text := "" } (deletionMade { text := "" } operand.motion)
        else
          let taken ← call.target.buffer.text.slice extent.start extent.stop
          call.target.replaceCarrying extent "" operand.before (cursorAt call extent.start)
          settle call extent.start
          store operand.register { text := taken } (deletionMade { text := taken } operand.motion)
      | .lines first last =>
        -- The empty text has no line to change: the insert begins, and the
        -- register is as it was.
        if (← call.target.buffer.text.byteLength) == 0 then
          settle call 0
          return
        let lines ← linesOf call.target first last
        -- The lines after the first are deleted, as Vim's `op_change`
        -- deletes them, and the first is emptied, keeping its marks.
        Jumps.deleteRows call.target.window.buffer first last (keepFirst := true)
        -- One line break stays: the lines' content goes, and not the last
        -- line's line break.
        unless lines.start == lines.content do
          call.target.replaceCarrying ⟨lines.start, lines.content⟩ "" operand.before
              (cursorAt call lines.start)
        settle call lines.start
        store operand.register { text := lines.taken, linewise := true } .numbered }

/-- The operator that copies what it is handed into the register and
changes no text ("What an operator does", in the module docs). -/
def yank : Vocabulary.Operator :=
  { name := "yank"
    act := fun call operand => do
      match operand.stretch with
      | .cells extent _ =>
        let taken ← call.target.buffer.text.slice extent.start extent.stop
        unless extent.start == extent.stop do
          settle call extent.start
        store operand.register { text := taken } .yank
      | .lines first last =>
        let lines ← linesOf call.target first last
        settle call operand.rest
        store operand.register { text := lines.taken, linewise := true } .yank }

/-- The operator that puts the register its call names in place of what it
is handed, a visual Paste ("What an operator does", in the module docs).
The register is fetched first (`fetch`), before any edit, so with nothing to
put it gives up having changed nothing. The text it replaces goes to the
unnamed register alone, never through `store`, so a Paste in place of a
selection never writes the clipboard and pushes nothing on the kill ring:
its one request of the clipboard is the read, made first. -/
def replace : Vocabulary.Operator :=
  { name := "replace"
    act := fun call operand => do
      let put ← fetch operand.register
      let text := call.target.buffer.text
      match operand.stretch with
      | .cells extent _ =>
        let taken ← text.slice extent.start extent.stop
        let start := extent.start
        let stop := start + put.text.utf8ByteSize
        if put.text.any (· == '\n') then
          call.target.replaceCarrying extent put.text operand.before (cursorAt call start)
          settle call start
        else
          -- On the last cell put, as a character-wise `P` leaves it.
          let last := stop - put.text.back.utf8Size
          call.target.replaceCarrying extent put.text operand.before (cursorAt call last)
          settle call (← text.motion .previousCell stop)
        setRegister unnamed { text := taken }
      | .lines first last =>
        let lines ← linesOf call.target first last
        let body :=
          if put.linewise then put.text else put.text ++ call.target.buffer.lineEnding.text
        -- Below a last line with no line break the text ends the way it
        -- ended: the replacement's last line break is left out.
        let body := if lines.stop == lines.content then withoutLastBreak body else body
        let indent := (body.takeWhile fun char => char == ' ' || char == '\t').utf8ByteSize
        let cursor := lines.start + indent
        call.target.replaceCarrying ⟨lines.start, lines.stop⟩ body operand.before
            (cursorAt call cursor)
        settle call cursor
        setRegister unnamed { text := lines.taken, linewise := true } }

/-- What the indent operator gives up with when its text's indent levels are
refused: the buffer has no syntax tree, its tree keeps no indents query, or
the tree of the text's last edit is not delivered yet. -/
def cannotIndent (refusal : SyntaxTreeError) : String :=
  match refusal with
  | .notAttached => "indent: this buffer has no syntax tree"
  | .noQuery => "indent: its language has no indents query"
  | .notParsed => "indent: the syntax tree is not parsed yet"
  | refusal => s!"indent: {refusal.describe}"

/-- The rows from the first through the last an operator's stretch touches,
as `=` takes them: whole lines, or the rows of the first and last cells. -/
def rowsOf (text : TextId) (stretched : Vocabulary.Stretch) : TextM (Nat × Nat) := do
  match stretched with
  | .lines first last =>
    return (first, last)
  | .cells extent _ =>
    let first ← rowOf text extent.start
    if extent.stop > extent.start then
      return (first, ← rowOf text (← text.motion .previousCell extent.stop))
    return (first, first)

/-- The first non-blank of the row `first` in the text the edits `edits`
leave, each a row's leading whitespace and what goes in its place, sorted:
the first edit, when it is the first row's, starts where the row does, and
otherwise the row's first non-blank is where it was. -/
private def firstNonBlankAfter (text : TextId) (first : Nat) (edits : Array (Extent × String)) :
    TextM Nat := do
  let firstStart ← text.offsetOf ⟨first, 0⟩
  match edits[0]? with
  | some (extent, leading) =>
    if extent.start == firstStart then
      return firstStart + leading.utf8ByteSize
    text.motion .lineFirstNonBlank firstStart
  | none =>
    text.motion .lineFirstNonBlank firstStart

/-- The operator that re-indents the rows of what it is handed by the
indents query its text keeps, Vim's `=` ("What an operator does", in the
module docs): each row's leading whitespace becomes its level in the
buffer's indent unit (`TextId.reindentEdits`, `Editor/Indent.lean`), in one
edit that carries the selection from before the command, and the cursor
goes to the first non-blank of the first row, rested. No register is read
or written. With no indent levels to read it gives up (`cannotIndent`),
having changed nothing. -/
def indent : Vocabulary.Operator :=
  { name := "indent"
    act := fun call operand => do
      let text := call.target.buffer.text
      let (first, last) ← rowsOf text operand.stretch
      let unit ← call.target.indentUnit
      match ← text.reindentEdits first last unit with
      | .error refusal =>
        giveUp (cannotIndent refusal)
      | .ok edits =>
        let cursor ← firstNonBlankAfter text first edits
        unless edits.isEmpty do
          call.target.replaceEachCarrying edits operand.before (cursorAt call cursor)
        settle call cursor }

/-- The operator that maps the text of what it is handed by `map`, Vim's
`gU`, `gu` or `g~` ("Changing case", in the module docs): cells as they
are, and lines from the first's start to where the last's content ends, so
their line breaks are untouched. The edit carries the selection from
before the command, and is made only when the text changed. The cursor goes
to the stretch's start, rested, which for lines is the first line's start.
No register is read or written. -/
def casing (name : String) (map : String → String) : Vocabulary.Operator :=
  { name
    act := fun call operand => do
      let (start, stop) ←
        match operand.stretch with
        | .cells extent _ =>
          pure (extent.start, extent.stop)
        | .lines first last =>
          let lines ← linesOf call.target first last
          pure (lines.start, lines.content)
      let taken ← call.target.buffer.text.slice start stop
      let mapped := map taken
      if mapped != taken then
        call.target.replaceCarrying ⟨start, stop⟩ mapped operand.before (cursorAt call start)
      settle call start }

/-- The operator `upcase`, Vim's `gU` (`casing`). -/
def upcaseOperator : Vocabulary.Operator :=
  casing "upcase" upcase

/-- The operator `downcase`, Vim's `gu` (`casing`). -/
def downcaseOperator : Vocabulary.Operator :=
  casing "downcase" downcase

/-- The operator `invert-case`, Vim's `g~` (`casing`). -/
def invertCaseOperator : Vocabulary.Operator :=
  casing "invert-case" invertCase

/-- The columns one level of `unit` takes: its spaces, or a tab's
`tabWidth`. -/
def unitColumns (tabWidth : Nat) : Language.IndentUnit → Nat
  | .spaces count => count
  | .tab => tabWidth

/-- The leading whitespace a shift gives a row whose leading blanks are
`leading`, one level of `unit` to the right, or to the left when `right` is
false, by evil's rule with `evil-shift-round` ("Shifting lines", in the
module docs): the indent's width rounded down to a whole level and moved
one level right, or rounded up and moved one level left, never below none,
written in the unit (`Indent.whitespace`). A tab is `tabWidth` columns. -/
def shiftedIndent (unit : Language.IndentUnit) (tabWidth : Nat) (leading : String) (right : Bool) :
    String :=
  let width := max 1 (unitColumns tabWidth unit)
  let columns := Indent.columnsOf tabWidth leading
  let levels := if right then columns / width + 1 else (columns + width - 1) / width - 1
  Indent.whitespace unit levels

/-- The operator that shifts each row of what it is handed one level of the
buffer's indent unit, Vim's `>`, or with `right` false its `<` ("Shifting
lines", in the module docs). A blank row's leading blanks go. All the rows'
edits are one edit that carries the selection from before the command;
with no edit the text is not touched. The cursor goes to the first
non-blank of the first row, rested. No register is read or written. -/
def shifting (name : String) (right : Bool) : Vocabulary.Operator :=
  { name
    act := fun call operand => do
      let text := call.target.buffer.text
      let (first, last) ← rowsOf text operand.stretch
      let indentation ← call.target.indentation
      let mut edits : Array (Extent × String) := #[]
      for row in [first:last + 1] do
        let start ← text.offsetOf ⟨row, 0⟩
        let content ← text.slice start (← text.motion .lineEnd start)
        let leading := (content.takeWhile fun char => char == ' ' || char == '\t').toString
        let wanted :=
          if blanksOnly content then ""
          else shiftedIndent indentation.unit indentation.tabWidth leading right
        if wanted != leading then
          edits := edits.push (⟨start, start + leading.utf8ByteSize⟩, wanted)
      let cursor ← firstNonBlankAfter text first edits
      unless edits.isEmpty do
        call.target.replaceEachCarrying edits operand.before (cursorAt call cursor)
      settle call cursor }

/-- The operator `shift-right`, Vim's `>` (`shifting`). -/
def shiftRight : Vocabulary.Operator :=
  shifting "shift-right" true

/-- The operator `shift-left`, Vim's `<` (`shifting`). -/
def shiftLeft : Vocabulary.Operator :=
  shifting "shift-left" false

/-- The characters of `text`, each with its byte offset. -/
def offsetChars (text : String) : List (Nat × Char) :=
  (text.foldl (fun (chars, offset) char => (chars.push (offset, char), offset + char.utf8Size))
      ((#[] : Array (Nat × Char)), 0)).1.toList

/-- The rows of `text`, each as the byte offset it starts at and its
content, as the text model reads rows: a row's content ends at its line
break, a line feed with the carriage return before it, if there is one, so
a text with mixed line endings splits at each of them. A carriage return
with no line feed after it is a character of its row. -/
def textRows (text : String) : List (Nat × String) :=
  let (rows, start, content, _) :=
    text.foldl
      (fun (rows, start, content, offset) char =>
        if char == '\n' then
          let content := if content.endsWith "\r" then (content.dropEnd 1).toString else content
          (rows.push (start, content), offset + 1, "", offset + 1)
        else (rows, start, content.push char, offset + char.utf8Size))
      ((#[] : Array (Nat × String)), 0, "", 0)
  (rows.push (start, content)).toList

/-- The characters of the rows `rows` (`textRows`) that a fill keeps, all
but the blanks, each with its byte offset in their text, in order. -/
def keptChars (rows : List (Nat × String)) : List (Nat × Char) :=
  rows.flatMap fun (start, content) =>
    (offsetChars content).filterMap fun (at_, char) =>
      if isBlankChar char then none else some (start + at_, char)

/-- Where `format-keep` leaves a head that was at `head` once the text
`old`, from `start`, is replaced by `new` ("Filling lines", in the module
docs), as `evil-fill`'s `save-excursion` keeps point by the text the fill
does not change: the blank rows, and every character of the other rows
but blanks (`keptChars`), in order. Where it was when `new` is `old` or the
head is before the text; at or after its end, moved by the change in
length. Inside it, on the row of `old` (`textRows`) the head is on:

- **On a blank row**, on the same column of the same blank row, counted
  among the blank rows, since a fill keeps each blank row as it is and
  makes no row blank.
- **On a kept character**, on the kept character of `new` with as many
  before it, which is that character.
- **In the indent of a paragraph's first row**, the leading blanks of the
  range's first row or of a row with words after a blank row, on the same
  column of the row that paragraph starts on in `new`, as far before its
  first word as it was, whatever paragraphs come before it: the fill keeps
  each paragraph's indent.
- **On any other blank or the line break of a row with words**, which
  comes after a kept character (trailing blanks, blanks between words, the
  indent of a paragraph's later row), on the blank after that character in
  `new` when there is one, the space the fill leaves between it and the
  next word on its line; otherwise, the character ending its line, on that
  character, so it stays on its row.

A row or a kept character `new` does not have, which a fill never leaves,
keeps the head where it was. -/
def keptHead (head start : Nat) (old new : String) : Nat :=
  if new == old || head < start then head
  else
    if head ≥ start + old.utf8ByteSize then head + new.utf8ByteSize - old.utf8ByteSize
    else
      let offset := head - start
      let oldRows := textRows old
      let newRows := textRows new
      let row :=
        ((List.range oldRows.length).reverse.find? fun row =>
              (oldRows.getD row (0, "")).1 ≤ offset).getD
          0
      let (rowStart, content) := oldRows.getD row (0, "")
      let column := offset - rowStart
      let oldKept := keptChars oldRows
      let newKept := keptChars newRows
      let seen := (oldKept.filter (·.1 < offset)).length
      if blanksOnly content then
        let nth := ((oldRows.take row).filter (blanksOnly ·.2)).length
        match (newRows.filter (blanksOnly ·.2))[nth]? with
        | some (newStart, _) => start + newStart + column
        | none => head
      else
        if oldKept.any (·.1 == offset) then
          match newKept[seen]? with
          | some (at_, _) => start + at_
          | none => head
        else
          -- A paragraph's first row: the range's first, or one after a
          -- blank row.
          let opens := row == 0 || blanksOnly (oldRows.getD (row - 1) (0, "")).2
          if opens && column < (content.takeWhile isBlankChar).utf8ByteSize then
            -- In the indent the fill keeps: as far before the paragraph's
            -- first word as it was.
            match oldKept[seen]?, newKept[seen]? with
            | some (oldAt, _), some (newAt, _) => start + newAt - (oldAt - offset)
            | _, _ => head
          else
            match newKept[seen - 1]? with
            | some (at_, char) =>
              let after := at_ + char.utf8Size
              if ((offsetChars new).lookup after).any isBlankChar then start + after
              else start + at_
            | none => head

/-- The operator that refills the rows of what it is handed at the text
width (`Fill.width`), Vim's `gq`, or with `keep` its `gw` ("Filling
lines", in the module docs): the rows' contents, from the first's start to
where the last's content ends, each row ending at its own line break
(`textRows`), are filled (`fill`). When that changes them they are joined
by the buffer's line ending, in one edit carrying the selection from
before the command; otherwise the text is not touched, its line breaks
included. The cursor goes to the first non-blank of the last row the
filled lines take, rested, or with `keep` stays on the character it was on
(`keptHead`). No register is read or written. -/
def formatting (name : String) (keep : Bool) : Vocabulary.Operator :=
  { name
    act := fun call operand => do
      let text := call.target.buffer.text
      let (first, last) ← rowsOf text operand.stretch
      let lines ← linesOf call.target first last
      let ending := call.target.buffer.lineEnding.text
      let old ← text.slice lines.start lines.content
      let rows := (textRows old).map (·.2)
      let filled := fill (← call.target.tabWidth) (← Fill.width) rows
      let new := if filled == rows then old else ending.intercalate filled
      let cursor :=
        if keep then keptHead operand.head lines.start old new
        else
          -- The first non-blank of the last row the filled lines take.
          let (rowStart, line) := (textRows new).getD (filled.length - 1) (0, "")
          lines.start + rowStart + (line.takeWhile isBlankChar).utf8ByteSize
      if new != old then
        call.target.replaceCarrying ⟨lines.start, lines.content⟩ new operand.before
            (cursorAt call cursor)
      settle call cursor }

/-- The operator `format`, Vim's `gq` (`formatting`). -/
def format : Vocabulary.Operator :=
  formatting "format" false

/-- The operator `format-keep`, Vim's `gw` (`formatting`). -/
def formatKeep : Vocabulary.Operator :=
  formatting "format-keep" true

/-- The ex line's text that `!` opens the ex line holding for the rows
`first` through `last`, counted from 0 ("Filtering lines", in the module
docs): their line numbers, from 1, absolute, then `!`; one number for one
row. -/
def filterRange (first last : Nat) : String :=
  if first == last then s!"{first + 1}!" else s!"{first + 1},{last + 1}!"

/-- The operator that filters the rows of what it is handed through a
shell command, Vim's `!` ("Filtering lines", in the module docs): it
changes no text itself. The cursor goes to the first row's start, rested,
and the ex line is asked for holding the rows' range and `!`
(`ExApi.asking`, `filterRange`), so the ex line's own filter of a range
does the rest once a command is typed and accepted. No register is read or
written. -/
def filter : Vocabulary.Operator :=
  { name := "filter"
    act := fun call operand => do
      let text := call.target.buffer.text
      let (first, last) ← rowsOf text operand.stretch
      settle call (← text.offsetOf ⟨first, 0⟩)
      invoke (ExApi.asking (filterRange first last)) }

/-- The white space `J` puts at a join (Vim's `do_join`): one space, or
none when the line joined so far is empty (`ending` is none) or ends in a
blank, or when `next`, the next line's text once its leading blanks are
dropped, is empty or starts with `)`. -/
def joinSeparator (ending : Option Char) (next : String) : String :=
  match ending with
  | none => ""
  | some char =>
    if char == ' ' || char == '\t' || next.isEmpty || next.startsWith ")" then "" else " "

/-- The operator that joins the rows of what it is handed, at least two,
Vim's `J`, or with `raw` its `gJ` ("Joining lines", in the module docs).
Each line break goes with, for `J`, the next line's leading blanks, and
`joinSeparator` is put in its place; for `gJ` nothing is put and no blank
goes. All the joins are one edit that carries the selection from before
the command, and the cursor goes to the last join, rested. No register is
read or written. With no line below the last row it gives up
(`noLineBelow`), having changed nothing. -/
def joining (name : String) (raw : Bool) : Vocabulary.Operator :=
  { name
    act := fun call operand => do
      let text := call.target.buffer.text
      let (first, last) ← rowsOf text operand.stretch
      let last := if last == first then first + 1 else last
      if last > (← lastLine text) then
        giveUp noLineBelow
      let firstStart ← text.offsetOf ⟨first, 0⟩
      let firstEnd ← text.motion .lineEnd firstStart
      let mut ending := (← text.slice firstStart firstEnd).toList.getLast?
      let mut edits : Array (Extent × String) := #[]
      let mut cursor := firstEnd
      let mut added := 0
      let mut removed := 0
      for row in [first:last] do
        let stop ← text.motion .lineEnd (← text.offsetOf ⟨row, 0⟩)
        let nextStart ← text.offsetOf ⟨row + 1, 0⟩
        let cut ←
          if raw then
            pure nextStart
          else
            text.motion .lineFirstNonBlank nextStart
        let rest ← text.slice cut (← text.motion .lineEnd nextStart)
        let separator := if raw then "" else joinSeparator ending rest
        cursor := stop + added - removed
        edits := edits.push (⟨stop, cut⟩, separator)
        added := added + separator.utf8ByteSize
        removed := removed + (cut - stop)
        ending := (rest.toList.getLast?).orElse fun _ => ending
      call.target.replaceEachCarrying edits operand.before (cursorAt call cursor)
      settle call cursor }

/-- The operator `join`, Vim's `J` (`joining`). -/
def join : Vocabulary.Operator :=
  joining "join" false

/-- The operator `join-raw`, Vim's `gJ` (`joining`). -/
def joinRaw : Vocabulary.Operator :=
  joining "join-raw" true

/-- The table the operate command looks an operator's name up in: one entry
for each name the Vim scheme's default tables bind a key to (`join` and
`join-raw` through `Bound.composed`, and the case operators by two keys and
one, the format operators and `filter`), and `replace`, which the clipboard commands' run tables name
(`Evil/Clipboard.lean`). -/
def operators : Array Vocabulary.Operator :=
  #[delete, change, yank, replace, indent, join, joinRaw, upcaseOperator, downcaseOperator,
    invertCaseOperator, shiftRight, shiftLeft, format, formatKeep, filter]

/-- The operate command over the vocabulary `operators`, `motions` and
`objects`, as it is called ("The operate command", in the module docs): its
arguments name the operator, the kind of what it acts on, that thing, the
count, 0 for none, and the register. The operator is handed the stretch its target
amounts to from the head of the primary range of the target's selection,
and the window then keeps no wanted column. A call that cannot be made
gives up, and so does one whose motion failed where the cursor is; one
whose motion failed after it moved leaves the cursor where the motion got
to and breaks off ("What an operator takes", in the module docs). A
doubled operator with a count above 1 on the last line gives up too ("The
doubled operator on the last line", in the module docs). A motion that is a
jump and did not fail records the place the cursor started from in the
window's jump list (`Jumps.record`), and once the operator has acted gives
the window back the previous-context mark it had when the cursor is on
that place (`Jumps.checkPrevious`). The motion is told the resting rule of
the state the view was in before the operator's key (`Vocabulary.From.rest`).
-/
def operate (operators : Array Vocabulary.Operator) (motions : Array Vocabulary.Motion)
    (objects : Array Vocabulary.TextObject) (call : Call) : EditorM Unit := do
  -- A motion's argument, when it has one, is the string after its name.
  let (operator, kind, name, argument, count, register) ←
    match call.arguments with
    | [.str operator, .str kind, .str name, .nat count, .str register] =>
      pure (operator, kind, name, none, count, register)
    | [.str operator, .str kind, .str name, .str argument, .nat count, .str register] =>
      pure (operator, kind, name, some argument, count, register)
    | _ =>
      giveUp noOperatorNamed
  let some operator := operators.find? (·.name == operator) | giveUp (noSuchOperator operator)
  -- Before anything is taken: an operator may never reach its store.
  discard <| registerNamed register
  let text := call.target.buffer.text
  let before ← call.target.selection
  let some range := before.ranges[before.primary]? | throw .badSelection
  let head := range.head
  -- The previous-context mark before a jump motion records, given back
  -- once the operator has acted when the cursor did not move.
  let previous ← Jumps.previousOf call.target.window.id
  let jumped := kind == "motion" && (motions.find? (·.name == name)).any (·.jumps)
  -- A row inside a shown fold stands for the fold whole: whole lines reach
  -- from its first row and through its last.
  let shown ← call.target.window.buffer.shownFolds
  let firstOf (row : Nat) : Nat := ((Fold.cover shown row).map (·.2.1)).getD row
  let lastOf (row : Nat) : Nat := ((Fold.cover shown row).map (·.2.2)).getD row
  let widened : Vocabulary.Stretch → Vocabulary.Stretch
    | .lines first last => .lines (firstOf first) (lastOf last)
    | other => other
  -- What the echo area is to say once the operator has acted: what the
  -- motion handed back to be said.
  let (operand, said) : Vocabulary.Operand × Option String ←
    match kind with
    | "motion" =>
      let some motion := motions.find? (·.name == name) | giveUp (noSuchMotion name)
      -- The state the view was in before the operator's key, where the
      -- cursor rests when the operator is cancelled.
      let cursor :=
        { call.report with
          shape := before.shape, selecting := false }
      let taken ←
        motion.taken operator.replaces text
            { head, view := call.target.window.id, buffer := call.target.window.buffer
              count := if count == 0 then none else some count, argument
              rest := restOf cursor }
      if let some find := taken.find then
        setLastFind find
      if let some search := taken.search then
        setLastSearch search
      if taken.failed then
        -- Vim cancels the operator and leaves the cursor where the motion
        -- got to, as the state the view was in before the key has it: the
        -- scheme goes back to that state.
        let reached ← Vocabulary.rested (restOf cursor) text taken.head
        if reached == head then
          giveUp (taken.said.getD (cannotMove name))
        call.target.select { ranges := #[⟨reached, reached⟩], shape := before.shape }
        discard <| call.target.window.id.setWanted none
        breakOff (taken.said.getD (cannotMove name))
      -- A jump under an operator records where the cursor started from, as
      -- one without does.
      if motion.jumps then
        Jumps.record call.target.window.id
      pure
          ({ stretch := widened (← stretch operator text head taken), head,
             rest := min head taken.head, register, before, motion := some name },
            taken.said)
    | "lines" =>
      -- The doubled operator: the head's line and `count - 1` lines below,
      -- stopped at the last line, a shown fold counting as one line. Vim
      -- goes down those lines first, which fails on the last line and
      -- cancels the operator.
      let first := firstOf (← rowOf text head)
      let last ← lastLine text
      if count > 1 && lastOf first ≥ last then
        giveUp noLineBelow
      pure
          ({ stretch := .lines first (lastOf (Fold.stepRows shown first (count - 1) last true)),
             head, rest := head, register, before },
            none)
    | "selection" =>
      -- An end inside a shown fold takes the fold whole.
      if before.shape == .line then
        -- The lines of the selection's two ends. A yank leaves the cursor
        -- at the start of the anchor's line, or on the head when the head
        -- is before the anchor.
        let rest ←
          if range.head < range.anchor then
            pure head
          else
            text.motion .lineStart range.anchor
        pure
            ({
                stretch :=
                  .lines (firstOf (← rowOf text (min range.anchor head)))
                    (lastOf (← rowOf text (max range.anchor head))),
                head, rest, register, before },
              none)
      else
        -- What the text says the range covers, by the selection's shape,
        -- and nothing past where the last line's content ends.
        let covered ←
          text.extents
              { before with
                ranges := #[range], primary := 0 }
        let some extent := covered[0]? | throw .badSelection
        let limit ← text.motion .lineEnd (← text.offsetOf ⟨← lastLine text, 0⟩)
        let startRow ← rowOf text extent.start
        -- The row of the last byte covered: the stop is exclusive, and a
        -- range that ends on a line break stops at the next row's start.
        let stopRow ←
          if extent.stop > extent.start then
            rowOf text (extent.stop - 1)
          else
            pure startRow
        let widenedStart ←
          if (Fold.cover shown startRow).isSome then
            text.offsetOf ⟨firstOf startRow, 0⟩
          else
            pure extent.start
        let widenedStop ←
          if (Fold.cover shown stopRow).isSome then
            text.motion .lineEnd (← text.offsetOf ⟨lastOf stopRow, 0⟩)
          else
            pure extent.stop
        let stop := min widenedStop limit
        let start := min widenedStart stop
        pure
            ({ stretch := .cells ⟨start, stop⟩ .exclusive, head, rest := start, register, before },
              none)
    | "text-object" =>
      let some object := objects.find? (·.name == name) | giveUp (noSuchObject name)
      let some span ←
        object.span text
            { head, count := if count == 0 then none else some count } | giveUp (noObjectHere name)
      let stretched ← stretch operator text span.start { head := span.stop, reach := span.reach }
      -- An object of no cell: the cursor goes to where it starts.
      if let .cells extent _ := stretched then
        if extent.start == extent.stop then
          settle call extent.start
      pure ({ stretch := stretched, head, rest := span.start, register, before }, none)
    | _ =>
      giveUp noOperatorNamed
  discard <| call.target.window.id.setWanted none
  operator.act call operand
  -- A motion that failed has given up or broken off by now.
  if jumped then
    Jumps.checkPrevious call.target.window.id previous
  if let some said := said then
    message said

/-- The command that deletes the cell under the cursor, Vim's `x`, as it is
called: with the count and the register a command's key compiles to
(`Evil/Vim.lean`, "Edits"), each of which may be left out. It
is the operate command's own path, with the operator `delete` over the
motion `right`, and has no rule of its own: it deletes up to `count` cells
and no further than the line's end, into the register, and the cursor
rests on the cell that follows or on the line's last cell. -/
def deleteChar (call : Call) : EditorM Unit :=
  let (count, register) :=
    match call.arguments with
    | .nat count :: .str register :: _ => (count, register)
    | .nat count :: _ => (count, "")
    | _ => (0, "")
  operate operators motions #[]
    { call with
      arguments := [.str delete.name, .str "motion", .str right.name, .nat count, .str register] }

end Editor.Evil
