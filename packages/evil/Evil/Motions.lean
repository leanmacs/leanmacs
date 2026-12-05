import Editor.Api
import Editor.Text.Word
import Editor.Vocabulary
import Evil.Boundaries
import Evil.Marks
import Evil.SearchCommand

/-!
# Evil's motions

Vim's motions as vocabulary entries (`Editor/Vocabulary.lean`), each
composed from the text port's motion primitives (`Editor/Text.lean`), with
the display's move query where a column is the display's (`down`, `up`), the
rows of the view where a motion goes to one (`windowLine`, `visualLine`), and
the table the move command looks names up in (`motions`). The names are the
ones the Vim scheme's default tables bind keys to
(`Evil/Vim/Default.lean`): a name is changed in its row there
and in its entry here together. Nothing here names a key.

`Editor.lean` imports this module, so config can name the entries and the
table: a command of config's hands the move command the vocabulary that
ships, or that vocabulary with motions of its own added
(`EvilTest.Linked.evilChecks`). Nothing here names the registry: the move
and operate commands evil registers put the motions a `setup` contributes
over this table (`withContributed`, `Evil/Compiled.lean`).

Each entry answers the raw target, which the move command then rests by the
view's state (`Evil.lean`, "Where a cursor rests"). What a count
means, and what a motion does when it cannot go the whole way, is Vim's
(`docs/design/keymaps-and-modes.md`, "Motions as built"):

| Motion | Composed from | Count |
|---|---|---|
| `left`, `right` | `previousCell`, `nextCell`, stopped at the line's start and at where its content ends | Repeats. Goes as far as the line allows |
| `down`, `up` | `rowsDown`, `rowsUp` to the line's start, then the display's position at the wanted column of that line; in a buffer with shown folds a folded range is one line (`Fold.stepRows`), and a line that starts a fold is rested on at the fold's start | Rows, a folded range one row. Stops at the last line and at the first |
| `word-forward`, `word-backward`, `word-end` and the three `bigword` names | `nextWordStart`, `previousWordStart`, `nextWordEnd` of a word or a WORD | Repeats. Stops when the position no longer changes |
| `line-start` | `lineStart` | None is ever given: a `0` after a digit is part of the count. A count is ignored |
| `line-first-non-blank` | `lineFirstNonBlank` | Ignored, as Vim documents |
| `line-end` | `rowsDown (count - 1)`, then `lineEnd` | The end of the line `count - 1` lines below. With fewer lines below it goes to the last line's end. On the last line with a count above 1 it does not move, which is Vim's failed motion |
| `first-line`, `last-line` | `offsetOf` of the row's start, then `lineFirstNonBlank` | The line number, from 1, stopped at the last line. With none: the first line, and the last |
| `word-end-backward`, `bigword-end-backward` | `previousWordEnd` of a word or a WORD | Repeats. Stops when the position no longer changes |
| `line-last-non-blank` | The line `line-end` goes to (`lineBelow`), then the last of its cells (`lineCells`) that is not a blank, or the line's start | As `line-end` |
| `next-line-first-non-blank`, `previous-line-first-non-blank` | `Fold.stepRows` down or up, as `down` and `up` step rows, then `lineFirstNonBlank`, or a fold's start on a line that starts a shown fold (`firstNonBlankAway`) | Lines, a folded range one line. Stops at the last line and at the first |
| `lines-first-non-blank` | The same, `count - 1` rows down | This line with no count |
| `to-column` | `rowsDown 0 (count - 1)` | The column, in cells, from 1: the line's first with no count, where its content ends past it |
| `find-forward`, `find-backward`, `till-forward`, `till-backward` | The line's cells (`lineCells`: `slice` from `lineStart` to `lineEnd`), walked from the cursor (`foundIn`) | The `count`th occurrence of the character the argument names. A till stops one cell short, and with the character beside the cursor it does not move |
| `find-again`, `find-again-reverse` | The last find (`EditorState.lastFind`), and for the second in the other direction | As the find it runs; a till with a count of 1 passes over the character beside the cursor (Vim's `cpo` without `;`) |
| `search-forward`, `search-backward` | Each part of the search line the argument names (`SearchCommand.parse`): the text port's `search` of its pattern, or the last search's when it is empty or absent, from where the part before led, with its offset (`searchOnce`) | The `count`th match of each part, each step from the last, then the offset. Every step must find one |
| `search-next`, `search-previous` | The same, of the last search (`EditorState.lastSearch`) with its offset, in its direction and in the other | As above |
| `word-search-forward`, `word-search-backward` | The same, of the word under the cursor as a whole word (`starWord`, `starPattern`), from the word's start | As above |
| `matching-bracket` | The first bracket of the line at or after the cursor (`lineCells`), then the text port's `unmatched` walk to its partner, counting only brackets of its escapedness | With a count, Vim's `N%`: the first non-blank of the line `(N * lines + 99) / 100`. A count above 100 fails |
| `paragraph-forward`, `paragraph-backward` | `findPar` (`Evil/Boundaries.lean`): to the start of the next or previous blank row after a row that is not blank, or on the last line to where its content ends | Repeats. A count past the text stops at its end or start, and does not fail |
| `sentence-forward`, `sentence-backward` | `findSent` (`Evil/Boundaries.lean`): to the start of the next sentence, or of this one or the one before | As above |
| `section-forward`, `section-backward` | `findPar` over sections, rows whose first cell is `{`, then `lineFirstNonBlank` of the row it stops on | As above |
| `window-top`, `window-middle`, `window-bottom` | The rows the view shows from its scroll anchor (`Area.rows` through `Target.onArea`), less the empty row after a final line feed (`windowRows`), then `lineFirstNonBlank` of the row's line, not above the first row shown, or a fold's start (`rowTarget`) | `H` and `L`: rows from the top and from the bottom, stopped at the rows shown and kept the margin in force from the edges, and a cursor its line would put inside the top margin moved to the next line that starts below it, or the row's start. `M` ignores the count |
| `next-visual-line`, `previous-visual-line` | `Display.linesFrom` over the view's area, at its width, aiming for the wanted column's x; `down` and `up`'s target where the view is not laid out or shows no row | Display rows, a shown fold one row. Stops at the last row and at the first |
| `fold-next`, `fold-previous` | The buffer's foldable ranges (`BufferId.foldsCovered`), then `Fold.nextStart` or `Fold.previousEnd` from the head's row, then that row's start: a closed fold is one, the ranges inside it skipped, and the previous fold's end on a closed fold is its placeholder | Repeats. A count past the last fold stops at the last one found |

What each says of itself for an operator (`Editor/Vocabulary.lean`,
"Motions"; what an operator then takes is `Evil/Operators.lean`):

| Motion | Reach | Where it leads an operator, where that is not its target | Fails |
|---|---|---|---|
| `left`, `right` | exclusive | | Never |
| `down`, `up` | lines | | On the last line, and on the first, a fold that reaches either counting as that line. A count past the text stops there and does not fail |
| `word-forward`, `bigword-forward` | exclusive | The last step stops where its line's content ends, and from an empty line goes to the next line's start. For an operator that replaces, on a cell that is neither a blank nor a line break: the end of the word, inclusive | Never |
| `word-backward`, `bigword-backward` | exclusive | | When a step is asked of it at the text's start: where it starts, and where it has come to rest on an empty first line with steps left over, which is the one failure here that comes after the motion moved |
| `word-end`, `bigword-end` | inclusive | | Never |
| `line-start` | exclusive | | Never |
| `line-first-non-blank` | exclusive | On a line of blanks only, the line's last blank | Never |
| `line-end` | inclusive | | With a count above 1 on the last line |
| `first-line`, `last-line` | lines | | Never |
| `word-end-backward`, `bigword-end-backward` | inclusive | | Where it starts at offset 0, as evil's does |
| `line-last-non-blank` | inclusive | | With a count above 1 on the last line |
| `next-line-first-non-blank`, `previous-line-first-non-blank` | lines | | On the last line, and on the first, a fold that reaches either counting as that line |
| `lines-first-non-blank` | lines | | With a count above 1 on the last line |
| `to-column` | exclusive | | Never |
| `find-forward`, `till-forward` | inclusive | | With fewer occurrences in the line than the count, and with no argument: where it starts |
| `find-backward`, `till-backward` | exclusive | | The same |
| `find-again`, `find-again-reverse` | that of the find it runs: inclusive forward, exclusive back | | As the find it runs, and with no last find |
| The six searches | exclusive; for `/`, `?`, `n` and `N` line-wise when the last part has a line offset (`/foo/+1`) and inclusive when any part has an `e` offset (`searchReach`) | | With no match (`E486`), a pattern the syntax refuses (its sentence), no last search to repeat (`E35`), and for `*` and `#` no word in the line (`E348`): where it starts, saying why |
| `matching-bracket` | inclusive | With a count, the line it goes to, as whole lines | With no bracket on the line at or after the cursor, with no partner, and with a count above 100: where it starts, saying nothing |
| `paragraph-forward`, `sentence-forward` | exclusive | | On the last line at or past its last cell (`boundaryStuck`, evil's `evil-signal-at-bob-or-eob`): where it starts, saying nothing |
| `paragraph-backward`, `sentence-backward` | exclusive | | At offset 0: where it starts, saying nothing |
| `section-forward`, `section-backward` | exclusive | The start of the row `findPar` stops on, or where the last line's content ends, not its first non-blank (`sectionTaken`) | As the paragraph motions of its direction |
| `window-top`, `window-middle`, `window-bottom` | lines | | In a view that is not laid out, and in one that shows no row: where it starts, saying nothing |
| `next-visual-line`, `previous-visual-line` | exclusive | | On the last display row, and on the first, the empty row after a final line feed no row. A count past the text stops there and does not fail |
| `fold-next`, `fold-previous` | exclusive | | With no fold after (or before) the head's row, and in a buffer with no foldable range: where it starts, saying nothing |

- **The jump motions** (`Vocabulary.Motion.jumps`, Vim's `jump-motions`):
  `first-line`, `last-line`, the six searches, `matching-bracket`, the
  two marks, the six by paragraphs, sentences and sections, and the three
  to a row of the view. `fold-next` and `fold-previous` are no jumps, a
  recorded departure from Vim's `zj` and `zk`, which set the previous
  context mark: a jump unfolds a folded range it lands in, and these step
  over a closed fold as one.
- **The last line** (`lastLine`) is the last row a cursor may rest in
  outside insert state: the row before the empty last row of a text that
  ends in a line feed, and the last row otherwise.
- **The wanted column** (`Editor/Vocabulary.lean`, "Motions"; where it is
  kept is `Editor/State.lean`, "The wanted column"):
  - `down` and `up` aim for the column they are handed, or for the
    cursor's own when they are handed none, and keep it.
  - `line-end` keeps the line's end, also when it does not move.
  - `left` and `right` keep none when the cursor moves, and what was kept
    when it does not: Vim leaves the column alone when `h` or `l` fails.
  - Every other motion keeps none, also when the cursor does not move.
  - **The column is a display column, as Vim's is, and it is the
    display's.** `down` and `up` take the line they go to from the text
    port and ask the display, with the move query (`Display.linesFrom`),
    for the cursor's own x and for the position at an x of that line
    (`inLine`). What they keep is the x the display passed back
    (`WantedColumn.goal`), and nothing here computes with it: a tab's stop
    and a character's width are layout's.
  - **The display is asked about the line unwrapped** (`unwrapped`), so
    the column is one of the line and not of a visual row, whatever the
    view's width, and nothing of the view's rectangle is read: `j` and `k`
    are the same in a view that is not laid out. Each takes a snapshot of
    the text round its questions and releases it (`TextId.withSnapshot`,
    `Editor/Command.lean`).
  - **What they ask**: nothing of the display when they are handed the
    line's end; one question when they are handed a goal, which is every
    `j` or `k` after the first, and none when they then cannot move; two
    when they are handed none, and one when they then cannot move. A count
    asks no more: the text port goes to the line in one request. In a
    buffer with shown folds they ask nothing for a line that starts a fold,
    which is rested on at the fold's start with the column kept, and as
    above for any other line; with no shown fold the requests are as here.
  - **A cursor on a tab counts at the tab's first column**, where Vim's
    counts at its last: the x the display answers for a position is where
    its character starts. A recorded departure.
  - **`next-visual-line` and `previous-visual-line` ask the same query at
    the view's width** (`visualLine`), so the x they aim for and keep is
    one of the display row, counted from the row's start. They aim for the
    column they are handed when it is a goal, and for the cursor's own x
    when they are handed the line's end or none, and keep the x the display
    passed back. The column is one for all four, so on a wrapped line `j`
    after `g j` aims for an x of the line that `g j` counted from its row's
    start: a recorded departure, where Vim keeps `curswant` across them.
- **The rows of the view.** `window-top`, `window-middle`,
  `window-bottom`, `next-visual-line` and `previous-visual-line` read the
  view they are made in (`Vocabulary.From.view`) through its area
  (`Target.onArea`, `onView`), so they are the motions that depend on the
  view's rectangle, its scroll anchor and its folds; every other motion
  reads only the text and the buffer. Vim's `H`, `M` and `L` (evil's
  `evil-window-top`, `-middle`, `-bottom`): a shown fold is one row and a
  wrapped line as many rows as it wraps to; the row is no nearer an edge
  than the scroll margin in force (`Scroll.inForce`), except at the text's
  start and end, so the follow before the next scene keeps the anchor, as
  evil respects `scroll-margin` and Vim `scrolloff`, also under an
  operator, where Vim drops it (a recorded departure); the cursor goes to
  the first non-blank of the row's line, Vim's `startofline` (a recorded
  departure from evil and Neovim, which keep the column), and keeps no
  wanted column. As every jump that lands in a folded range, one onto a
  fold's placeholder unfolds it, which Vim's does not (a recorded
  departure). `g j` and `g k` move by display rows (`visualLine`).
- **A find hands back the find it made** (`Vocabulary.To.find`), also
  when it fails, for its caller to keep as the last find; `;` and `,` read
  it from the editor state (`editorState`) and hand back none, so the last
  find is kept as it was, its direction included. A find never leaves the
  line.
- **A search hands back the search it made** (`Vocabulary.To.search`), its
  pattern and direction, also when it fails, for its caller to keep as the
  last search; `n` and `N` hand back the last search as it was, so `N`
  does not change the direction kept, and keeping it shows its matches
  again after `:nohlsearch` (`Evil/SearchHighlight.lean`). A search that wraps says Vim's warning
  (`wrapWarning`), and one that fails says why (`Vocabulary.To.said`).
- **A search's offset** (`:help search-offset`, Vim 9.1's `do_search`;
  `searchOnce`): a character offset is first taken from the cursor, so `n`
  does not stick where the offset led, and the search then starts outside
  the text if that ran off it; an `e` offset searches by the matches' ends
  (the port's `byEnd`) and is reckoned from the match's last character; a
  step (`offsetStep`, Vim's `incl` and `decl`) never rests on the line
  break of a row with content, rests on an empty row and stops at the
  text's ends; a line offset goes to that line's start, the first and last
  line at most. `n` and `N` reuse the offset kept, and an operator takes a
  search by it (`searchReach`). A line of several parts joined by `;`
  (`:help //;`) runs each from where the one before led, with the count
  each time, as one motion and one jump; it keeps the last part run, in the
  first part's direction.
- **A search folds case as the settings say when it runs**
  (`searchCaseOf`, the core's `Editor/State.lean`, "The search's case"):
  `ignorecase` and `smartcase` (`Evil/SearchOptions.lean`), and `\c` or
  `\C` in the pattern over both. `*` and `#` hand back a search
  `smartcase` does not apply to (`Search.smartCase`), as Vim keeps
  `no_scs`, so `n`, `N` and an empty pattern after them fold by
  `ignorecase` alone.
- **`*` and `#` search from the word's start**, as Vim moves the cursor
  there first, and an operator still takes from the cursor. The word is
  the first of: the keyword under the cursor, the first keyword after it
  in the line, the run of punctuation under the cursor and the first one
  after it; a keyword is a run of word characters (`wordCharacter`), and
  punctuation is what is neither that nor a blank, which is Vim's
  `find_ident_under_cursor` with the text's word class for `iskeyword`.
- **`%` passes over brackets Vim guesses are quoted**, as Vim's default
  `cpoptions` does (the text port's `unmatched` with `skipQuoted`). It
  departs from that default in one way, recorded: it matches the brackets
  `( [ { } ] )` only, and not `/* */` or `#if`, `#else` and `#endif`,
  which are syntax's or a plugin's.
- **What a word is is the text port's** (`Editor/Text.lean`): a run of word
  characters or of punctuation, or the line break of an empty line; a WORD
  is a run of characters that are not blank. It is Vim's on ASCII and not
  beyond it, which is recorded and pinned with the text port and not here.
- **Where there is no word further on**, the raw target is the text's end,
  which an operator wants; the cursor then rests on the last character.
- **`to-column` departs from Vim and from evil**, recorded in
  `docs/design/keymaps-and-modes.md` ("Motions as built"): it counts
  cells, so a tab or a wide character is one column, where Vim counts
  screen columns; it keeps no wanted column, where Vim keeps the column;
  and it counts from 1, as Vim's `[count]|` does, where evil's
  `evil-goto-column` counts from 0.
- **A count is bounded by the text.** A motion that repeats stops when it
  can go no further, and each turn is a request of the text port, which
  the interrupt guards, so a count far past a large text can be stopped.

Pinned by `EvilTest.evilMotionChecks`, by key, under the Vim scheme that
ships.
-/

namespace Editor.Evil

/-- Where `step` leads from `head` of `text`, taken `count` times, or until
`past` says the position reached is as far as the motion may go, or until
a step moves no further. -/
def stepped (text : TextId) (step : Motion) (count : Nat) (past : Nat → Bool) (head : Nat) :
    TextM Nat := do
  let mut head := head
  for _ in [0:count] do
    if past head then
      break
    let next ← text.motion step head
    if next == head then
      break
    head := next
  return head

/-- Where a motion along the line leads, `head` being its raw target: no
wanted column is kept when the cursor moves, and the one that was kept is
kept when the cursor comes to rest where it was, as Vim leaves it when `h`
or `l` fails. -/
def along (origin : Vocabulary.From) (head : Nat) : Vocabulary.To :=
  { head, unmoved := origin.wanted }

/-- One cell back, `count` times, 1 with no count, and no further than the
line's start. -/
def left : Vocabulary.Motion :=
  { name := "left"
    target := fun text origin => do
      let start ← text.motion .lineStart origin.head
      return along origin
          (← stepped text .previousCell (origin.count.getD 1) (· ≤ start) origin.head) }

/-- One cell on, `count` times, 1 with no count, and no further than where
the line's content ends: the raw target may be the line break, where an
operator's range stops. -/
def right : Vocabulary.Motion :=
  { name := "right"
    target := fun text origin => do
      let stop ← text.motion .lineEnd origin.head
      return along origin (← stepped text .nextCell (origin.count.getD 1) (· ≥ stop) origin.head) }

/-- The motion called `name` that takes `step` `count` times, 1 with no
count, and stops when a step moves no further: where the text has no such
place further on, the primitive answers the text's end going forward and 0
going back, and answers it again from there. -/
def repeating (name : String) (step : Motion) (reach : Vocabulary.Reach := .exclusive) :
    Vocabulary.Motion :=
  { name
    reach
    target := fun text origin =>
      return { head := ← stepped text step (origin.count.getD 1) (fun _ => false) origin.head } }

/-- The motion called `name` to the start of the word of `kind` before,
`count` times, 1 with no count, and no further than the text's start. It
has failed, as Vim's does, when a step is asked of it at the text's start:
when it starts there, and when it has come to rest on an empty first line
with steps left over. Come to rest at the start of a first line that has
content, it has not. -/
def backward (name : String) (kind : WordKind) : Vocabulary.Motion :=
  { name
    target := fun text origin => do
      let mut head := origin.head
      let mut failed := false
      for _ in [0:origin.count.getD 1] do
        if head == 0 then
          failed := origin.head == 0 || (← text.byteLength) > 0 && (← text.motion .lineEnd 0) == 0
          break
        head ← text.motion (.previousWordStart kind) head
      return { head, failed } }

/-- The motion called `name` to the start of the next word of `kind`,
`count` times, 1 with no count. Under an operator its last step is another
(`taken`), which is Vim's special case for a word motion with an operator:
it stops where its line's content ends, so the last word of a line is taken
with the blanks after it and not the line break; and from an empty line it
goes to the next line's start, so that line is what is taken.

For an operator that puts an insert in place of what it takes, on a cell
that is neither a blank (a space or a tab) nor a line break, it leads to
the end of the word instead, and is taken inclusively: Vim's `cw`, which
changes a word and leaves the blanks after it. The word under the cursor
counts as the first of a count, also when the cursor is on its last cell,
which it is when the next word's start is not after the next word's end;
then `count - 1` word ends on. -/
def forward (name : String) (kind : WordKind) : Vocabulary.Motion :=
  let step : Motion := .nextWordStart kind
  let wordEnd : Motion := .nextWordEnd kind
  { name
    target := fun text origin =>
      return { head := ← stepped text step (origin.count.getD 1) (fun _ => false) origin.head }
    taken := fun replaces text origin => do
      let head := origin.head
      if replaces && head < (← text.motion .lineEnd head) then
        let cell ← text.slice head (← text.motion .nextCell head)
        unless cell == " " || cell == "\t" do
          let stop ← text.motion wordEnd head
          let first := if (← text.motion step head) ≤ stop then head else stop
          return {
              head := ← stepped text wordEnd (origin.count.getD 1 - 1) (fun _ => false) first
              reach := .inclusive }
      let last ← stepped text step (origin.count.getD 1 - 1) (fun _ => false) head
      let stop ← text.motion .lineEnd last
      if last < (← text.byteLength) && (← text.motion .lineStart last) == stop then
        return { head := ← text.motion .nextCell last, reach := .exclusive }
      return { head := min (← text.motion step last) stop, reach := .exclusive } }

/-- To the start of the next word. -/
def wordForward : Vocabulary.Motion :=
  forward "word-forward" .word

/-- To the start of the word before. -/
def wordBackward : Vocabulary.Motion :=
  backward "word-backward" .word

/-- To the end of the next word. An operator takes that end's cell. -/
def wordEnd : Vocabulary.Motion :=
  repeating "word-end" (.nextWordEnd .word) .inclusive

/-- To the start of the next WORD. -/
def bigwordForward : Vocabulary.Motion :=
  forward "bigword-forward" .bigWord

/-- To the start of the WORD before. -/
def bigwordBackward : Vocabulary.Motion :=
  backward "bigword-backward" .bigWord

/-- To the end of the next WORD. An operator takes that end's cell. -/
def bigwordEnd : Vocabulary.Motion :=
  repeating "bigword-end" (.nextWordEnd .bigWord) .inclusive

/-- The motion called `name` back to the end of the word of `kind` before,
`count` times, 1 with no count, and no further than the text's start: the
primitive answers 0 where there is no such end before. An empty line is a
word, so it stops there, and a line of blanks only holds none. An operator
takes the cell at the cursor too. It has failed when it starts at the
text's start, as evil's `evil-backward-word-end` does; one that comes to
the text's start with steps left over has not. -/
def endBackward (name : String) (kind : WordKind) : Vocabulary.Motion :=
  { name
    reach := .inclusive
    target := fun text origin => do
      let step : Motion := .previousWordEnd kind
      let head ← stepped text step (origin.count.getD 1) (fun _ => false) origin.head
      return { head, failed := origin.head == 0 } }

/-- Back to the end of the word before, Vim's `ge`. -/
def wordEndBackward : Vocabulary.Motion :=
  endBackward "word-end-backward" .word

/-- Back to the end of the WORD before, Vim's `gE`. -/
def bigwordEndBackward : Vocabulary.Motion :=
  endBackward "bigword-end-backward" .bigWord

/-- To the line's start, whatever the count: a `0` typed after a digit is
part of a count, so none is ever given. -/
def lineStart : Vocabulary.Motion :=
  { name := "line-start"
    target := fun text origin => return { head := ← text.motion .lineStart origin.head } }

/-- To the column `count` of the line, counted in cells from 1, its first
with no count, or to where its content ends when it is shorter: Vim's `|`.
An operator takes up to it. -/
def toColumn : Vocabulary.Motion :=
  { name := "to-column"
    target := fun text origin =>
      return { head := ← text.motion (.rowsDown 0 (origin.count.getD 1 - 1)) origin.head } }

/-- To the line's first character that is not a blank, or to where its
content ends when it has none, whatever the count. Under an operator, on a
line of blanks only, it leads to the line's last blank, which is where
Vim's cursor goes: the operator takes the blanks before it and not that
one. -/
def lineFirstNonBlank : Vocabulary.Motion :=
  { name := "line-first-non-blank"
    target := fun text origin => return { head := ← text.motion .lineFirstNonBlank origin.head }
    taken := fun _ text origin => do
      let first ← text.motion .lineFirstNonBlank origin.head
      let stop ← text.motion .lineEnd origin.head
      if first == stop && (← text.motion .lineStart origin.head) < stop then
        return { head := ← text.motion .previousCell stop, reach := .exclusive }
      return { head := first, reach := .exclusive } }

/-- The start of the line `count - 1` lines below the head of `origin`, 1
with no count, so of this line, and of the last line when the text has
fewer below: `none` from the last line with a count above 1, which is Vim's
failed motion for `$` and `g_`. -/
def lineBelow (text : TextId) (origin : Vocabulary.From) : TextM (Option Nat) := do
  let count := origin.count.getD 1
  let row := (← text.pointOf origin.head .cells).row
  let last ← lastLine text
  if count > 1 && row ≥ last then
    return none
  return some (← text.motion (.rowsDown (min (count - 1) (last - row)) 0) origin.head)

/-- To where the content ends of the line `count - 1` lines below, of this
line with no count, and of the last line when the text has fewer below.
From the last line with a count above 1 it does not move, which is Vim's
failed motion. The raw target is the line break, or the text's end. It
keeps the line's end as the wanted column, also when it does not move, so
the vertical motions after it stay at line ends. An operator takes it
through the cell at its target (`inclusive`), which on a line break is no
cell more; where it does not move for want of a line below it has failed. -/
def lineEnd : Vocabulary.Motion :=
  { name := "line-end"
    reach := .inclusive
    target := fun text origin => do
      let some below ←
        lineBelow text
            origin | return { head := origin.head, wanted := some .lineEnd, failed := true }
      return { head := ← text.motion .lineEnd below, wanted := some .lineEnd } }

/-- The width a text is laid out at when a column of a line is asked for: a
width no line reaches, since it is wider than any machine word holds, which
the display takes for wider than any view (`Editor/Display/Contract.lean`).
At it a row of the display is a line of the text, and an x is counted from
the line's start. -/
def unwrapped : Nat :=
  2 ^ 64

/-- What the display answers of `position` in its line of `snapshot`, laid
out unwrapped: with no goal, the position's own x, as the goal passed back;
with one, the position at that x of the line, or the line's end past its
last character. A move of no lines, so the line is the position's. Its tabs
reach to multiples of `tabWidth`, the buffer's (`BufferId.indentation`). -/
def inLine (snapshot : SnapshotId) (tabWidth position : Nat) (goal : Option Nat) :
    DisplayM Display.Moved :=
  Display.linesFrom { snapshot, width := unwrapped, position, lines := 0, goal, tabWidth }

/-- `vertical`'s target in a buffer whose shown folds are `shown`, with their
rows: `origin.count` lines down (up when not `down`), a shown fold one line
(`Fold.stepRows`), no further than the last line or the first; at a fold's
first line the fold's start, keeping the wanted column; on any other line
the column the wanted column, or the cursor's own x, aims for, as
`vertical` asks it. With no line to go to it stays and has failed. -/
def foldedVertical (text : TextId) (origin : Vocabulary.From) (shown : Array Fold.Covered)
    (down : Bool) : EditorM Vocabulary.To := do
  let head := origin.head
  let row := (← text.pointOf head .cells).row
  let last ← lastLine text
  let here := Fold.stepRows shown row 0 last down
  let target := Fold.stepRows shown row (origin.count.getD 1) last down
  let tabWidth := (← origin.buffer.indentation).tabWidth
  -- The column to keep: the wanted one, or the cursor's own x, asked once.
  let keep : EditorM WantedColumn := do
    match origin.wanted with
    | some wanted =>
      return wanted
    | none =>
      return .goal (← text.withSnapshot fun snapshot => inLine snapshot tabWidth head none).goal
  if target == here then
    return { head, wanted := some (← keep), failed := true }
  if Fold.startsAt shown target |>.isSome then
    return { head := ← text.offsetOf ⟨target, 0⟩, wanted := some (← keep) }
  let line ← text.offsetOf ⟨target, 0⟩
  match ← keep with
  | .lineEnd =>
    return { head := ← text.motion .lineEnd line, wanted := some .lineEnd }
  | .goal x =>
    let moved ← text.withSnapshot fun snapshot => inLine snapshot tabWidth line (some x)
    return { head := moved.position, wanted := some (.goal x) }

/-- The motion called `name` by lines of the text, down when `down` and up
otherwise: `count` lines, 1 with no count, and no further than the last
line (`lastLine`) or the first. An operator takes the whole lines of both
ends. With no line to go to, on the last line going down and on the first
going up, it has failed.

The line it goes to is the text port's. The column on that line is the
display's ("The wanted column", in the module docs):

- handed the line's end, it goes to where the line's content ends and asks
  the display nothing;
- handed a goal, it asks the display for the position at that x of the
  line, and with no line to go to it asks nothing and stays;
- handed none, it first asks the display for the cursor's own x, and aims
  for that.

It keeps the column it aimed for: on a line that does not reach it the raw
target is where the line's content ends.

In a buffer with shown folds (`BufferId.shownFolds`) a folded range is one
line (`Fold.stepRows`): from the line above it one line down is the fold's
first line, and one more the line after it. A line that starts a fold is
rested on at the fold's start, its placeholder, keeping the wanted column
and asking the display nothing for that line; on any other the column is
asked as above. A step that cannot leave the line it starts on, the fold it
is in included, has failed. -/
def vertical (name : String) (down : Bool) : Vocabulary.Motion :=
  { name
    reach := .lines
    target := fun text origin => do
      let shown ← origin.buffer.shownFolds
      if !shown.isEmpty then
        return ← foldedVertical text origin shown down
      let head := origin.head
      let row := (← text.pointOf head .cells).row
      let last ← lastLine text
      let rows := min (origin.count.getD 1) (if down then last - row else row)
      let line ← text.motion (if down then .rowsDown rows 0 else .rowsUp rows 0) head
      let tabWidth := (← origin.buffer.indentation).tabWidth
      match origin.wanted with
      | some .lineEnd =>
        return { head := ← text.motion .lineEnd line, wanted := some .lineEnd, failed := rows == 0 }
      | some (.goal x) =>
        if rows == 0 then
          return { head, wanted := some (.goal x), failed := true }
        let moved ← text.withSnapshot fun snapshot => inLine snapshot tabWidth line (some x)
        return { head := moved.position, wanted := some (.goal x) }
      | none =>
        text.withSnapshot fun snapshot => do
            let own ← inLine snapshot tabWidth head none
            if rows == 0 then
              return { head, wanted := some (.goal own.goal), failed := true }
            let moved ← inLine snapshot tabWidth line (some own.goal)
            return { head := moved.position, wanted := some (.goal own.goal) } }

/-- Down by lines of the text. -/
def down : Vocabulary.Motion :=
  vertical "down" true

/-- Up by lines of the text. -/
def up : Vocabulary.Motion :=
  vertical "up" false

/-- Where a motion by `rows` lines of the text and then to the line's first
character that is not a blank leads from the head of `origin`: down when
`down` and up otherwise, no further than the last line (`lastLine`) or the
first, a shown fold one line (`Fold.stepRows`, with none shown a line being
a row), as `vertical` goes. On a line that starts a shown fold it is the
fold's start, as `vertical` rests there; on any other the line's first
character that is not a blank, or where its content ends when it has
none. Asked to move, with no line to go to it stays and has failed. It
keeps no wanted column. -/
def firstNonBlankAway (text : TextId) (origin : Vocabulary.From) (rows : Nat) (down : Bool) :
    EditorM Vocabulary.To := do
  let shown ← origin.buffer.shownFolds
  let row := (← text.pointOf origin.head .cells).row
  let last ← lastLine text
  let target := Fold.stepRows shown row rows last down
  if rows > 0 && target == Fold.stepRows shown row 0 last down then
    return { head := origin.head, failed := true }
  let line ← text.offsetOf ⟨target, 0⟩
  if (Fold.startsAt shown target).isSome then
    return { head := line }
  return { head := ← text.motion .lineFirstNonBlank line }

/-- `count` lines down, 1 with no count, to the line's first character that
is not a blank (`firstNonBlankAway`): Vim's `+` and `<CR>`. An operator
takes the whole lines of both ends. -/
def nextLineFirstNonBlank : Vocabulary.Motion :=
  { name := "next-line-first-non-blank"
    reach := .lines
    target := fun text origin => firstNonBlankAway text origin (origin.count.getD 1) true }

/-- `count` lines up, 1 with no count, to the line's first character that is
not a blank (`firstNonBlankAway`): Vim's `-`. An operator takes the whole
lines of both ends. -/
def previousLineFirstNonBlank : Vocabulary.Motion :=
  { name := "previous-line-first-non-blank"
    reach := .lines
    target := fun text origin => firstNonBlankAway text origin (origin.count.getD 1) false }

/-- `count - 1` lines down, this line with no count, to the line's first
character that is not a blank (`firstNonBlankAway`): Vim's `_`. An
operator takes the whole lines of both ends, so `d_` deletes the line. -/
def linesFirstNonBlank : Vocabulary.Motion :=
  { name := "lines-first-non-blank"
    reach := .lines
    target := fun text origin => firstNonBlankAway text origin (origin.count.getD 1 - 1) true }

/-- The motion called `name` to a line: with a count, the line of that
number, from 1, or the last line (`lastLine`) when the text has fewer; with
none, the last line when `last` and the first otherwise. It goes to the
line's first character that is not a blank, which is Vim's default. An
operator takes the whole lines of both ends. -/
def toLine (name : String) (last : Bool) : Vocabulary.Motion :=
  { name
    reach := .lines
    jumps := true
    target := fun text origin => do
      let final ← lastLine text
      let row :=
        match origin.count with
        | some line => min (line - 1) final
        | none => if last then final else 0
      return { head := ← text.motion .lineFirstNonBlank (← text.offsetOf ⟨row, 0⟩) } }

/-- To the first line, or to the line a count numbers. -/
def firstLine : Vocabulary.Motion :=
  toLine "first-line" false

/-- To the last line, or to the line a count numbers. -/
def lastLineMotion : Vocabulary.Motion :=
  toLine "last-line" true

/-- The cells of the line of `head` in `text`, each with the offset it
starts at: the core's (`Text.Word.cells`, `Editor/Text/Word.lean`). -/
def lineCells (text : TextId) (head : Nat) : TextM (Array (Nat × String)) :=
  Text.Word.cells text head

/-- To the last character that is not a blank (`Text.Word.isBlank`) of the
line `count - 1` lines below, of this line with no count, and of the last
line when the text has fewer below (`lineBelow`), or to the line's start
when it has none: Vim's `g_`. From the last line with a count above 1 it
does not move and has failed, as `line-end` does. Unlike `line-end` it
keeps no wanted column. An operator takes the cell at its target. -/
def lineLastNonBlank : Vocabulary.Motion :=
  { name := "line-last-non-blank"
    reach := .inclusive
    target := fun text origin => do
      let some line ← lineBelow text origin | return { head := origin.head, failed := true }
      let cells ← lineCells text line
      match cells.toList.reverse.find? (fun (_, cell) => !Text.Word.isBlank cell) with
      | some (offset, _) =>
        return { head := offset }
      | none =>
        return { head := ← text.motion .lineStart line } }

/-- Where `find` leads among `cells`, the cells of a line, from `head`,
`count` times: the offset of the `count`th cell after `head` (before it,
going back) that holds the character, or of the cell next to that one on
the side of `head` for a till; `none` when the line has fewer. With
`skipNext`, the cell next to `head` is passed over, which is Vim's rule for
`;` and `,` after a till with a count of 1 (`cpo` without `;`): the cursor
moves although the character is right beside it. -/
def foundIn (cells : Array (Nat × String)) (head : Nat) (find : Find) (count : Nat)
    (skipNext : Bool) : Option Nat :=
  let indexed := (List.range cells.size).zip cells.toList
  let ahead :=
    if find.forward then indexed.filter (·.2.1 > head) else (indexed.filter (·.2.1 < head)).reverse
  let ahead := if skipNext then ahead.drop 1 else ahead
  match (ahead.filter (·.2.2 == find.char))[count - 1]? with
  | none => none
  | some (index, (offset, _)) =>
    if !find.till then some offset
    else
      if find.forward then (cells[index - 1]?.map (·.1)).filter (· ≥ head)
      else some ((cells[index + 1]?.map (·.1)).getD head)

/-- How an operator takes a find: through the cell it leads to going
forward, and up to it going back. -/
def findReach (find : Find) : Vocabulary.Reach :=
  if find.forward then .inclusive else .exclusive

/-- Where `find` leads in the line of the head of `origin`, `count` times, 1
with no count (`foundIn`). It has failed, and stays where it is, when the
line has fewer. -/
def findTarget (text : TextId) (origin : Vocabulary.From) (find : Find) (skipNext : Bool) :
    TextM Vocabulary.To := do
  let cells ← lineCells text origin.head
  match foundIn cells origin.head find (origin.count.getD 1) skipNext with
  | some head =>
    return { head }
  | none =>
    return { head := origin.head, failed := true }

/-- The motion called `name` to the character its argument names, in the
line: forward when `forward` and back otherwise, onto it, or one cell short
of it for a till. It hands the find back to be kept as the last one, also
when it fails. With no argument it fails where it is and hands back none. -/
def charFind (name : String) (forward till : Bool) : Vocabulary.Motion :=
  { name
    reach := if forward then .inclusive else .exclusive
    target := fun text origin => do
      let some char := origin.argument | return { head := origin.head, failed := true }
      let find : Find := { char, forward, till }
      return { (← findTarget text origin find false) with find := some find } }

/-- To the `count`th character the argument names after the cursor in the
line. An operator takes the cell there. -/
def findForward : Vocabulary.Motion :=
  charFind "find-forward" true false

/-- To the `count`th character the argument names before the cursor in the
line. -/
def findBackward : Vocabulary.Motion :=
  charFind "find-backward" false false

/-- To one cell before the `count`th character the argument names after the
cursor in the line. An operator takes the cell there. -/
def tillForward : Vocabulary.Motion :=
  charFind "till-forward" true true

/-- To one cell after the `count`th character the argument names before the
cursor in the line. -/
def tillBackward : Vocabulary.Motion :=
  charFind "till-backward" false true

/-- The last find, as `;` repeats it, and in the other direction when
`reverse`, as `,` does: none when no find was made. -/
def lastFindOf (reverse : Bool) : EditorM (Option Find) := do
  return (← editorState).lastFind.map fun find =>
      if reverse then { find with forward := !find.forward } else find

/-- Where the last find leads again, in the other direction when `reverse`,
taken as the motion it is: a till with a count of 1 passes over the cell
next to the cursor, as Vim's `;` does under its default `cpo`. It fails
where it is with no last find, and hands back no find: the last one is
kept as it was, its direction included. -/
def findAgainTaken (reverse : Bool) (text : TextId) (origin : Vocabulary.From) :
    EditorM Vocabulary.Taken := do
  let some find ←
    lastFindOf reverse | return { head := origin.head, reach := .exclusive, failed := true }
  let to ← findTarget text origin find (find.till && origin.count.getD 1 == 1)
  return { head := to.head, reach := findReach find, failed := to.failed }

/-- The motion called `name` that repeats the last find, in the other
direction when `reverse`. -/
def findAgainMotion (name : String) (reverse : Bool) : Vocabulary.Motion :=
  { name
    target := fun text origin => do
      let taken ← findAgainTaken reverse text origin
      return { head := taken.head, failed := taken.failed }
    taken := fun _ text origin => findAgainTaken reverse text origin }

/-- Repeats the last find, Vim's `;`. -/
def findAgain : Vocabulary.Motion :=
  findAgainMotion "find-again" false

/-- Repeats the last find in the other direction, Vim's `,`. -/
def findAgainReverse : Vocabulary.Motion :=
  findAgainMotion "find-again-reverse" true

/-- What the echo area says when a search goes past the text's end, going
forward, or its start, going back, to find its match: Vim's warnings. -/
def wrapWarning (forward : Bool) : String :=
  if forward then "search hit BOTTOM, continuing at TOP" else "search hit TOP, continuing at BOTTOM"

/-- What a search with no match says: Vim's E486. -/
def patternNotFound (pattern : String) : String :=
  s!"E486: Pattern not found: {pattern}"

/-- What a search says when there is no last search to repeat: Vim's E35. -/
def noPreviousPattern : String :=
  "E35: No previous regular expression"

/-- What `*` and `#` say when the line has no word at or after the cursor:
Vim's E348, the core's (`Text.Word.noneUnderCursor`). -/
def noStringUnderCursor : String :=
  Text.Word.noneUnderCursor

/-- One step of a character offset (`:help search-offset`) from `place` in
`text`, forward when `forward`: Vim's `incl` and `decl`. Forward it goes to
the next character, and from a row's last character, or from an empty row,
to the next row's start, never resting on the line break of a row that has
content; back, to the character before, and from a row's start to the row
above's last character, or its start when it is empty. `none` where the
text ends that way: past its last character, or at its start. -/
def offsetStep (text : TextId) (forward : Bool) (place : Nat) : TextM (Option Nat) := do
  if forward then
    let lineEnd ← text.motion .lineEnd place
    let textEnd ← text.motion .textEnd place
    let next ←
      if place == lineEnd then
        pure place
      else
        text.motion .nextCell place
    if next == lineEnd then
      return if next < textEnd then some (next + 1) else none
    return some next
  else
    if place > (← text.motion .lineStart place) then
      return some (← text.motion .previousCell place)
    if place == 0 then
      return none
    if (← text.motion .lineStart (place - 1)) == place - 1 then
      return some (place - 1)
    return some (← text.motion .previousCell (place - 1))

/-- Where `count` steps of `offsetStep` lead from `place`, forward when
`forward`, and whether they ran off the text's end that way before all were
taken, where they stop. -/
def offsetSteps (text : TextId) (forward : Bool) (count : Nat) (place : Nat) : TextM (Nat × Bool) :=
  do
  let mut here := place
  for _ in [0:count] do
    match ← offsetStep text forward here with
    | some next =>
      here := next
    | none =>
      return (here, true)
  return (here, false)

/-- The last character of the match from `start` to `stop` in `text`, which
an `e` offset is reckoned from: the character before `stop`, the line feed
before it when it ends at a row's start, and the match itself at the text's
start (an empty match there). -/
def lastCharacter (text : TextId) (stop : Nat) : TextM Nat := do
  if stop == 0 then
    return 0
  if (← text.motion .lineStart stop) == stop then
    return stop - 1
  text.motion .previousCell stop

/-- Where one search, `search` with its offset, leads in `text` from `head`,
`count` times, folding case as `case` says (`:help search-offset`, Vim
9.1's `do_search`), and whether it wrapped; or why it failed
(`patternNotFound`, or the syntax's sentence).

1. A character offset is first taken back from `head` (forward for a
   negative one), a step at a time (`offsetStep`), so `n` does not stick
   on the place the offset led to. Run off the text, the search starts
   outside it (the port's offset `none`), and it has wrapped when it ran
   off the end it then searches toward.
2. Each of the `count` searches goes on from the last one's match: from its
   last character for an `e` offset, by the matches' ends
   (`TextId.search`'s `byEnd`), and from its start otherwise.
3. The offset is applied to the last match: a line offset to the start of
   that many rows down or up, the first and the last row at most; a
   character offset that many `offsetStep`s from the match's start, or
   from its last character for `e`, stopping where the text ends. -/
def searchOnce (text : TextId) (search : Search) (case : SearchCase) (count : Nat) (head : Nat) :
    TextM (Except String (Nat × Bool)) := do
  let offset := search.offset
  let byEnd := offset.kind == .last
  let mut searchFrom : Option Nat := some head
  let mut wrapped := false
  if offset.kind != .line && offset.count != 0 then
    let back := offset.count > 0
    let (start, ranOff) ← offsetSteps text (!back) offset.count.natAbs head
    searchFrom := if ranOff then none else some start
    -- Off the start, a search back goes round; off the end, one forward.
    wrapped := ranOff && back != search.forward
  let mut reached := head
  for _ in [0:count] do
    match ← text.search search.pattern search.forward searchFrom case (byEnd := byEnd) with
    | .found start stop wraps =>
      reached ←
        if byEnd then
          lastCharacter text stop
        else
          pure start
      searchFrom := some reached
      wrapped := wrapped || wraps
    | .notFound =>
      return .error (patternNotFound search.pattern)
    | .invalid reason =>
      return .error reason
  match offset.kind with
  | .line =>
    let rows :=
      if offset.count ≥ 0 then Motion.rowsDown offset.count.toNat 0
      else Motion.rowsUp offset.count.natAbs 0
    reached ← text.motion rows reached
  | _ =>
    if offset.count != 0 then
      reached := (← offsetSteps text (offset.count > 0) offset.count.natAbs reached).1
  return .ok (reached, wrapped)

/-- Where `search` leads in `text` from `start`, `count` times
(`searchOnce`): a match that wraps still counts, and the warning is said
(`wrapWarning`); one that finds none, or a pattern the syntax refuses,
fails where the motion was, `head`, saying why. It hands `kept` back, to be
kept as the last search, also when it fails, as Vim keeps the pattern. -/
def searchSteps (text : TextId) (search : Search) (case : SearchCase) (count : Nat)
    (head start : Nat) (kept : Option Search) : TextM Vocabulary.To := do
  match ← searchOnce text search case count start with
  | .error reason =>
    return { head, failed := true, said := some reason, search := kept }
  | .ok (reached, wrapped) =>
    return {
        head := reached, said := if wrapped then some (wrapWarning search.forward) else none
        search := kept }

/-- How an operator takes a search with `offset` as the last of its parts,
after parts of which `anyEnd` says whether one had an `e` offset: the whole
lines for a line offset, through the cell it leads to for an `e` offset
anywhere in it, and up to that cell otherwise (`:help search-offset`). -/
def searchReach (offset : SearchOffset) (anyEnd : Bool) : Vocabulary.Reach :=
  if offset.kind == .line then .lines else if anyEnd then .inclusive else .exclusive

/-- Where the search line typed after `/` (`forward`) or `?` leads from
`origin`, and how an operator takes it: each part of the line
(`SearchCommand.parse`) from where the one before led, with the count each
time. An empty pattern is the last search's (`:help last-pattern`), with
its `smartcase` as it was, an empty part keeps its offset too, and with no
last search the motion fails (`noPreviousPattern`). A part that fails, and
an `E386`, fail the motion where it started, saying why. It hands back the
last part run, in the direction of the first (as Vim's `n` keeps it), to be
kept as the last search, also when a later part fails. -/
def searchLineTaken (text : TextId) (origin : Vocabulary.From) (forward : Bool) :
    EditorM (Vocabulary.To × Vocabulary.Reach) := do
  let line := SearchCommand.parse (origin.argument.getD "") (if forward then '/' else '?')
  let count := origin.count.getD 1
  let mut last? := (← editorState).lastSearch
  let mut kept : Option Search := none
  let mut head := origin.head
  let mut warning : Option String := none
  let mut anyEnd := false
  let mut reach : Vocabulary.Reach := .exclusive
  let failed (said : String) (kept : Option Search) : Vocabulary.To :=
    { head := origin.head, failed := true, said := some said, search := kept }
  for part in line.parts do
    let some pattern :=
      part.pattern <|> last?.map (·.pattern) | return (failed noPreviousPattern kept, reach)
    let search : Search :=
      { pattern, forward := part.forward
        smartCase := if part.pattern.isSome then true else (last?.map (·.smartCase)).getD true
        offset := part.offset.getD ((last?.map (·.offset)).getD {}) }
    let made := { search with forward }
    anyEnd := anyEnd || search.offset.kind == .last
    reach := searchReach search.offset anyEnd
    match ← searchOnce text search (← searchCaseOf search) count head with
    | .error reason =>
      return (failed reason (some made), reach)
    | .ok (reached, wrapped) =>
      head := reached
      if wrapped then
        warning := some (wrapWarning search.forward)
      last? := some made
      kept := some made
  if let some reason := line.error then
    return (failed reason kept, reach)
  return ({ head, said := warning, search := kept }, reach)

/-- A motion's `taken` from `to` and `reach`, as `Vocabulary.Motion.taken`
makes it. -/
def takenOf (to : Vocabulary.To) (reach : Vocabulary.Reach) : Vocabulary.Taken :=
  { head := to.head, reach, failed := to.failed, said := to.said, find := to.find
    search := to.search, history := to.history }

/-- The motion called `name` along the search line its argument holds,
typed after `/` when `forward` and `?` otherwise, `count` times each part
(`searchLineTaken`): Vim's `/` and `?`, with their offsets and `;`. An
operator takes it by its offsets (`searchReach`). -/
def searchMotion (name : String) (forward : Bool) : Vocabulary.Motion :=
  { name
    jumps := true
    target := fun text origin => (·.1) <$> searchLineTaken text origin forward
    taken := fun _ text origin =>
      (fun (to, reach) => takenOf to reach) <$> searchLineTaken text origin forward }

/-- To the next match forward, Vim's `/`. -/
def searchForward : Vocabulary.Motion :=
  searchMotion "search-forward" true

/-- To the match before, Vim's `?`. -/
def searchBackward : Vocabulary.Motion :=
  searchMotion "search-backward" false

/-- Where the last search leads from `origin` again, in its direction, or in
the other when `reverse`, `count` times, with its offset (`searchOnce`), and
how an operator takes it (`searchReach`). It hands back the last search as
it was, so `N` does not change the direction kept. With no last search it
fails where it is (`noPreviousPattern`). -/
def searchAgainTaken (text : TextId) (origin : Vocabulary.From) (reverse : Bool) :
    EditorM (Vocabulary.To × Vocabulary.Reach) := do
  let some last := (← editorState).lastSearch
    | return ({ head := origin.head, failed := true, said := some noPreviousPattern }, .exclusive)
  let search := { last with forward := last.forward != reverse }
  let reach := searchReach last.offset (last.offset.kind == .last)
  let to ←
    searchSteps text search (← searchCaseOf search) (origin.count.getD 1) origin.head origin.head
        (some last)
  return (to, reach)

/-- The motion called `name` that repeats the last search, in its direction,
or in the other when `reverse`: Vim's `n` and `N` (`searchAgainTaken`).
Keeping the search it hands back shows its matches again, as any Vim search
does. -/
def searchAgain (name : String) (reverse : Bool) : Vocabulary.Motion :=
  { name
    jumps := true
    target := fun text origin => (·.1) <$> searchAgainTaken text origin reverse
    taken := fun _ text origin =>
      (fun (to, reach) => takenOf to reach) <$> searchAgainTaken text origin reverse }

/-- Repeats the last search, Vim's `n`. -/
def searchNext : Vocabulary.Motion :=
  searchAgain "search-next" false

/-- Repeats the last search in the other direction, Vim's `N`. -/
def searchPrevious : Vocabulary.Motion :=
  searchAgain "search-previous" true

/-- Whether `cell`, a cell of a line's content, is a blank: a space or a
tab, by the core's rule (`Text.Word.isBlank`). -/
def isBlankCell (cell : String) : Bool :=
  Text.Word.isBlank cell

/-- Whether `cell` holds a word character, by the core's rule
(`Text.Word.isWord`). -/
def isWordCell (cell : String) : Bool :=
  Text.Word.isWord cell

/-- The word `*` and `#` search for from `head`, among `cells`, the cells of
its line, with the offset it starts at: the word under the cursor, the
core's (`Text.Word.underCursor`, Vim's `:help star`). `none` when the line
has none at or after the cursor. -/
def starWord (cells : Array (Nat × String)) (head : Nat) : Option (Nat × String) :=
  Text.Word.underCursor cells head

/-- `word` as the pattern Vim's `*` builds (`nv_ident`), the core's
(`Text.Word.wholePattern`). -/
def starPattern (word : String) : String :=
  Text.Word.wholePattern word

/-- The line `*` (when `forward`) or `#` adds to the searches' history for
`pattern`, the pattern it searches for (`starPattern`), as Vim 9.1's
`nv_ident` adds it: with no separator, Vim's `NUL`, so it is apart from the
same line typed after `/` or `?`, and for `#` with each `?` escaped, as Vim
builds the line for `?` (its search finds `pattern` as it is). -/
def starHistory (pattern : String) (forward : Bool) : HistoryEntry :=
  { text := if forward then pattern else pattern.replace "?" "\\?" }

/-- The motion called `name` to the next whole-word occurrence of the word
under the cursor (`starWord`), forward when `forward` and back otherwise,
`count` times: Vim's `*` and `#`. The search starts from the word's start,
as Vim moves the cursor there first, so `*` passes over the word under the
cursor and `#` finds the occurrence before it; an operator still takes what
lies from the cursor. It hands back the pattern (`starPattern`) and the
direction as the last search, one `smartcase` does not apply to, as Vim's
`no_scs`, and the line to add to the searches' history (`starHistory`).
With no word it fails where it is (`noStringUnderCursor`). -/
def wordSearch (name : String) (forward : Bool) : Vocabulary.Motion :=
  { name
    jumps := true
    target := fun text origin => do
      let cells ← lineCells text origin.head
      let some (start, word) :=
        starWord cells
          origin.head | return { head := origin.head, failed := true, said := some noStringUnderCursor }
      let search := { pattern := starPattern word, forward, smartCase := false }
      let to ←
        searchSteps text search (← searchCaseOf search) (origin.count.getD 1) origin.head start
            (some search)
      return { to with history := some (starHistory search.pattern forward) } }

/-- To the next occurrence of the word under the cursor, Vim's `*`. -/
def wordSearchForward : Vocabulary.Motion :=
  wordSearch "word-search-forward" true

/-- To the occurrence before of the word under the cursor, Vim's `#`. -/
def wordSearchBackward : Vocabulary.Motion :=
  wordSearch "word-search-backward" false

/-- The kind of bracket `cell` is, and whether it is the opening one, when it
is one of `( [ { } ] )`. -/
def bracketOf (cell : String) : Option (Bracket × Bool) :=
  [Bracket.round, .square, .curly].findSome? fun bracket =>
    if cell == bracket.opening.toString then some (bracket, true)
    else if cell == bracket.closing.toString then some (bracket, false) else none

/-- Where `%` leads in `text` from the head of `origin` ("Motions as built"),
and how an operator takes it. With no count: the first bracket of the line at
or after the cursor (`lineCells`), and then its partner, by the text port's
walk (`TextId.unmatched`): forward to the closing bracket from an opening
one and back to the opening one from a closing one, counting only brackets
of the first one's escapedness, which is whether an odd number of
backslashes is right before it. It fails where it is with no bracket on the
line at or after the cursor, and with no partner. Taken inclusively.

With a count, Vim's `N%`: the first non-blank of the line
`(N * lines + 99) / 100`, of the text's lines, taken as whole lines. A count
above 100 fails where it is. -/
def matchingBracketTaken (text : TextId) (origin : Vocabulary.From) : TextM Vocabulary.Taken := do
  let failed : Vocabulary.Taken := { head := origin.head, reach := .inclusive, failed := true }
  match origin.count with
  | some count =>
    if count > 100 then
      return failed
    let last ← lastLine text
    let row := min ((count * (last + 1) + 99) / 100 - 1) last
    return { head := ← text.motion .lineFirstNonBlank (← text.offsetOf ⟨row, 0⟩), reach := .lines }
  | none =>
    let cells ← lineCells text origin.head
    let found :=
      (List.range cells.size).findSome? fun index =>
        let (offset, cell) := cells[index]!
        if offset ≥ origin.head then (bracketOf cell).map fun found => (index, offset, found)
        else none
    let some (index, offset, bracket, opening) := found | return failed
    let backslashes := ((cells.extract 0 index).toList.reverse.takeWhile (·.2 == "\\")).length
    let partner ← text.unmatched bracket (!opening) opening (backslashes % 2 == 1) true offset
    match partner with
    | some head =>
      return { head, reach := .inclusive }
    | none =>
      return failed

/-- To the bracket that matches the first one on the line at or after the
cursor, Vim's `%`; with a count, to the line that many percent into the
text (`matchingBracketTaken`). An operator takes it inclusively, or with a
count as whole lines. -/
def matchingBracket : Vocabulary.Motion :=
  { name := "matching-bracket"
    reach := .inclusive
    jumps := true
    target := fun text origin => do
      let taken ← matchingBracketTaken text origin
      return { head := taken.head, failed := taken.failed }
    taken := fun _ text origin => matchingBracketTaken text origin }

/-- Whether a motion by sentences, paragraphs or sections from `head`, on
when `forward` and back otherwise, can go nowhere and so fails: going on,
on the last line (`lastLine`) at or past its last cell; going back, at
offset 0. Evil's `evil-signal-at-bob-or-eob`. -/
def boundaryStuck (text : TextId) (forward : Bool) (head : Nat) : TextM Bool := do
  if !forward then
    return head == 0
  if (← rowOf text head) < (← lastLine text) then
    return false
  let stop ← text.motion .lineEnd head
  return head ≥ stop || (← text.motion .nextCell head) ≥ stop

/-- The motion called `name` on when `forward`, and back otherwise, to
where `find` leads with the count, 1 with none (`Evil/Boundaries.lean`): a
jump, exclusive, that fails where it can go nowhere (`boundaryStuck`) and
stays. A count past the text stops at its end or its start. -/
def boundaryMotion (name : String) (forward : Bool) (find : TextId → Nat → Nat → TextM Nat) :
    Vocabulary.Motion :=
  { name
    jumps := true
    target := fun text origin => do
      if ← boundaryStuck text forward origin.head then
        return { head := origin.head, failed := true }
      return { head := ← find text (origin.count.getD 1) origin.head } }

/-- To the blank row after the paragraph, Vim's `}`. -/
def paragraphForward : Vocabulary.Motion :=
  boundaryMotion "paragraph-forward" true fun text count head => findPar text true count false head

/-- To the blank row before the paragraph, Vim's `{`. -/
def paragraphBackward : Vocabulary.Motion :=
  boundaryMotion "paragraph-backward" false fun text count head =>
    findPar text false count false head

/-- To the start of the next sentence, Vim's `)`. -/
def sentenceForward : Vocabulary.Motion :=
  boundaryMotion "sentence-forward" true fun text count head => findSent text true count head

/-- To the start of the sentence, or of the one before, Vim's `(`. -/
def sentenceBackward : Vocabulary.Motion :=
  boundaryMotion "sentence-backward" false fun text count head => findSent text false count head

/-- Where a section motion leads an operator, on when `forward` and back
otherwise: the start of the row `findPar` stops on, or where the last
line's content ends, exclusive; failed and where it starts where it can go
nowhere (`boundaryStuck`). -/
def sectionTaken (forward : Bool) (text : TextId) (origin : Vocabulary.From) :
    TextM Vocabulary.Taken := do
  if ← boundaryStuck text forward origin.head then
    return { head := origin.head, reach := .exclusive, failed := true }
  let head ← findPar text forward (origin.count.getD 1) true origin.head
  return { head, reach := .exclusive }

/-- The motion called `name` to the next row whose first cell is `{` when
`forward`, and to the one before otherwise: alone, to that row's first
non-blank, which is Vim's `beginline(BL_WHITE | BL_FIX)`; under an
operator, to that row's start (`sectionTaken`). A jump. -/
def sectionMotion (name : String) (forward : Bool) : Vocabulary.Motion :=
  { name
    jumps := true
    target := fun text origin => do
      let taken ← sectionTaken forward text origin
      if taken.failed then
        return { head := taken.head, failed := true }
      return { head := ← text.motion .lineFirstNonBlank taken.head }
    taken := fun _ text origin => sectionTaken forward text origin }

/-- To the next `{` in the first column, Vim's `]]`. -/
def sectionForward : Vocabulary.Motion :=
  sectionMotion "section-forward" true

/-- To the `{` in the first column before, Vim's `[[`. -/
def sectionBackward : Vocabulary.Motion :=
  sectionMotion "section-backward" false

/-- Runs `run` with what the display is asked about the view a motion is
made in (`Vocabulary.From.view`): its area (`Target.onArea`), a snapshot of
its text that is released when `run` ends, and its target. `none`, running
nothing, for a view the state has no window of, and for one that is not
laid out. -/
def onView {α : Type} (origin : Vocabulary.From) (run : Scroll.Area → Target → EditorM α) :
    EditorM (Option α) := do
  let some target := (← editorState).target? origin.view | return none
  target.onArea fun area => run area target

/-- The rows of `shown`, the rows a view shows from its scroll anchor, that
hold a line of `text`: all but a row that starts after the last line
(`lastLine`) ends, which is the empty row after a final line feed. -/
def windowRows (text : TextId) (shown : Array Display.Row) : TextM (Array Display.Row) := do
  let lastEnd ← text.motion .lineEnd (← text.offsetOf ⟨← lastLine text, 0⟩)
  return shown.filter (·.start ≤ lastEnd)

/-- Where `H`, `M` and `L` put the cursor on `row`, one of the rows a view
shows from `first`: on a line that starts a shown fold of `folds`, the
row's start, the fold's placeholder, as `vertical` rests there; on any
other the first non-blank of the row's line (`lineFirstNonBlank`), but not
above `first`, so in a view that starts inside a wrapped line it is that
row's start. -/
def rowTarget (text : TextId) (folds : Array Fold.Covered) (first row : Display.Row) : TextM Nat :=
  do
  let line := (← text.pointOf row.start .cells).row
  if (Fold.startsAt folds line).isSome then
    return row.start
  return max first.start (← text.motion .lineFirstNonBlank row.start)

/-- The motion called `name` to a row of the view it is made in ("The rows
of the view", in the module docs): to the row `pick` answers of the rows the
view shows from its scroll anchor that hold a line (`windowRows`), handed
how many there are and the count, 1 with none, and then to where
`rowTarget` puts the cursor on it. The row is no nearer the first row shown
than the margin in force (`Scroll.inForce`) unless that row is the text's
first, nor nearer the last unless that holds the text's last line; where the
cursor would go back up the row's line into the top margin, it goes to the
next line that starts below the margin, as Vim's `cursor_correct`, or to
the row's start where none does before the bottom margin. So the follow
before the next scene keeps the anchor. An operator takes the whole
lines of both ends, and it is a jump. In a view that is not laid out or
shows no row it stays and has failed. -/
def windowLine (name : String) (pick : Nat → Nat → Nat) : Vocabulary.Motion :=
  { name
    reach := .lines
    jumps := true
    target := fun text origin => do
      let folds ← origin.buffer.shownFolds
      let answered ←
        onView origin fun area target => do
            let shown ← area.rows (← target.anchor).offset
            let rows ← windowRows text shown
            let (some first, some last) := (rows[0]?, rows.back?) | return none
            let { margin, .. } ← Scroll.inForce area (← editorState).scrollMargin shown
            -- The margin gives way at the text's start and at its end: where
            -- the empty row after a final line feed is shown, or no row is
            -- below the last.
            let top := if first.start == 0 then 0 else margin
            let bottom ←
              if margin == 0 || rows.size < shown.size then
                pure 0
              else if (← area.rowStart (← area.below last.start 1)) == last.start then
                pure 0
              else
                pure margin
            let index :=
              min (max (pick rows.size (max 1 (origin.count.getD 1))) top) (rows.size - 1 - bottom)
            let some row := rows[index]? | return none
            let head ← rowTarget text folds first row
            -- The cursor goes back up the row's line to its first non-blank,
            -- which may be inside the top margin: then, as Vim's
            -- `cursor_correct`, to the next line that starts below it, or,
            -- where none does before the bottom margin, to the row's start.
            if (rows.findIdx? (·.start > head)).getD rows.size ≥ top + 1 then
              return some ({ head } : Vocabulary.To)
            let below := (rows.extract (index + 1) (rows.size - bottom)).toList
            let starts ←
              below.filterM fun row => do
                  return (← text.motion .lineStart row.start) == row.start
            let head ←
              match starts.head? with
              | some next =>
                rowTarget text folds first next
              | none =>
                pure row.start
            return some ({ head } : Vocabulary.To)
      return answered.join.getD { head := origin.head, failed := true } }

/-- To the first non-blank of the first line the view shows, or of the line
`count` rows from its top: Vim's `H`. -/
def windowTop : Vocabulary.Motion :=
  windowLine "window-top" fun _ count => count - 1

/-- To the first non-blank of the middle line the view shows, the upper of
two, whatever the count: Vim's `M`. -/
def windowMiddle : Vocabulary.Motion :=
  windowLine "window-middle" fun size _ => (size - 1) / 2

/-- To the first non-blank of the last line the view shows, or of the line
`count` rows from its bottom: Vim's `L`. -/
def windowBottom : Vocabulary.Motion :=
  windowLine "window-bottom" fun size count => size - count

/-- The motion called `name` by display rows of the view it is made in,
down when `down` and up otherwise: `count` rows, 1 with no count, over
wrapped lines, a shown fold one row, as the display's move query answers
them at the view's width (`Display.linesFrom` over its area, which
`Evil.scroll`'s move asks too). A count past the text stops at its last or
first row. The empty row after a final line feed is no row for it, as
`lastLine` excludes it for `j`: a move that lands there goes one row back
up, with the goal the first passed back. Where the row it comes to is the
head's own, on the last row or the first, it stays and has failed.

Handed a goal it aims for that x; handed the line's end, or none, it aims
for the cursor's own x. It keeps the x the display passed back
(`WantedColumn.goal`), so the column is one of the row, where `j`'s is one
of the line ("The wanted column", in the module docs). In a view that is not
laid out, or shows no row, where the display cannot say where rows wrap, it
goes where `vertical` goes, a line being a row. An operator takes up to its
target, exclusive. -/
def visualLine (name : String) (down : Bool) : Vocabulary.Motion :=
  { name
    target := fun text origin => do
      let count := max 1 (origin.count.getD 1)
      let answered ←
        onView origin fun area _ => do
            -- The head's row; none in a view that shows no row.
            let some here := (← area.rows origin.head)[0]? | return none
            let move (position : Nat) (lines : Int) (goal : Option Nat) : EditorM Display.Moved :=
              Display.linesFrom
                { snapshot := area.snapshot, width := area.width, across := area.padding.across
                  gutter := area.padding.gutter
                  position, lines, goal, folds := area.folds, tabWidth := area.tabWidth }
            let goal :=
              match origin.wanted with
              | some (.goal x) => some x
              | _ => none
            let moved ← move origin.head (if down then (count : Int) else -(count : Int)) goal
            let length ← text.byteLength
            -- The empty last row of a text that ends in a line break is no
            -- row: one row back up, at the same x.
            let moved ←
              if
                  down && moved.position == length && origin.head < length &&
                    (← text.motion .lineStart length) == length then
                move length (-1) (some moved.goal)
              else
                pure moved
            let wanted := some (WantedColumn.goal moved.goal)
            if (← area.rowStart moved.position) == here.start then
              return some ({ head := origin.head, wanted, failed := true } : Vocabulary.To)
            return some { head := moved.position, wanted }
      match answered.join with
      | some to =>
        return to
      | none =>
        (vertical name down).target text origin }

/-- Down by display rows: Vim's `gj`. -/
def nextVisualLine : Vocabulary.Motion :=
  visualLine "next-visual-line" true

/-- Up by display rows: Vim's `gk`. -/
def previousVisualLine : Vocabulary.Motion :=
  visualLine "previous-visual-line" false

/-- The motion called `name` to a fold (`Editor/Fold.lean`, "The next and
the previous fold"): the row `row` answers from the buffer's foldable
ranges, the head's row and the count, 1 with none, then that row's start,
which for a closed fold is its placeholder. With no fold to go to it stays
and has failed, saying nothing. It keeps no wanted column and is no jump:
a jump unfolds a folded range it lands in, and these step over a closed
fold as one. An operator takes up to its target, exclusive. -/
def foldMotion (name : String) (row : Array Fold.Covered → Nat → Nat → Option Nat) :
    Vocabulary.Motion :=
  { name
    target := fun text origin => do
      let covered ← origin.buffer.foldsCovered
      let here := (← text.pointOf origin.head .cells).row
      let some target :=
        row covered here
          (max 1 (origin.count.getD 1)) | return { head := origin.head, failed := true }
      return { head := ← text.offsetOf ⟨target, 0⟩ } }

/-- To the start of the next fold, a closed fold one and the ranges inside
it skipped (`Fold.nextStart`): Vim's `zj`. -/
def foldNext : Vocabulary.Motion :=
  foldMotion "fold-next" Fold.nextStart

/-- To the end of the previous fold, a closed fold one and shown on its
placeholder (`Fold.previousEnd`): Vim's `zk`. -/
def foldPrevious : Vocabulary.Motion :=
  foldMotion "fold-previous" Fold.previousEnd

/-- The table the move command looks a motion's name up in: one entry for
each name the Vim scheme's default tables bind a key to. -/
def motions : Array Vocabulary.Motion :=
  #[left, down, up, right, wordForward, wordBackward, wordEnd, bigwordForward, bigwordBackward,
    bigwordEnd, lineStart, lineFirstNonBlank, lineEnd, firstLine, lastLineMotion, findForward,
    findBackward, tillForward, tillBackward, findAgain, findAgainReverse, searchForward,
    searchBackward, searchNext, searchPrevious, wordSearchForward, wordSearchBackward,
    matchingBracket, markExact, markLine, wordEndBackward, bigwordEndBackward, lineLastNonBlank,
    nextLineFirstNonBlank, previousLineFirstNonBlank, linesFirstNonBlank, toColumn,
    paragraphForward, paragraphBackward, sentenceForward, sentenceBackward, sectionForward,
    sectionBackward, windowTop, windowMiddle, windowBottom, nextVisualLine, previousVisualLine,
    foldNext, foldPrevious]

/-- The table the move and operate commands look a motion's name up in when
`contributed` are the motions registered at the vocabulary's point
(`Editor/Vocabulary.lean`, "A motion may be contributed"), in registration
order: the contributed motions, the latest first, then `motions`. So of two
motions of one name the latest registered is found, config's over a
package's, and a contributed motion of a compiled name runs in its place,
as a later command of a name runs in place of an earlier one. -/
def withContributed (contributed : Array Vocabulary.Motion) : Array Vocabulary.Motion :=
  contributed.reverse ++ motions

end Editor.Evil
