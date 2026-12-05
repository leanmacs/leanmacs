import Editor.Diff.Script
import Editor.Program

/-!
# The text port

The editor's interface to text storage, in the editor's own terms: make a
text, insert into it, delete from it, apply a transaction to it, read it,
take a snapshot of it, ask a text or a snapshot a question, ask a text's
edit log what changed and who wrote a range, forget the start of that log,
mark a text with anchors and selections that every edit moves, apply the
inverse of a run of its edits, drop the inverses it keeps, make a text of
what a text or a snapshot holds, make a text of ranges of other texts and
replace those ranges, take in a snapshot a job made, and release a text or a
snapshot. It is deliberately small. The point is the
pattern every later interface follows:

- the port, here: the requests, the reply to each, and the operations a
  command is written with;
- its pure model, `Editor/Text/Model.lean`, which tests run against and
  theorems are stated about;
- its real binding, `Editor/Text/Real.lean`, the only module of the port that
  imports `Editor.Ffi`;
- its contract, `Editor/Text/Contract.lean`: one list of properties, run
  against the model by `model-test` and against the real binding by
  `contract-test`.

A program over this port that may be refused is a value of `TextM`. Every
operation here is one, and the same value runs against the model and against
the real binding. A command is written at `EditorM`, over the editor's port,
of which this port is a part (`Editor/Command.lean`), and uses these
operations as they are: they are lifted into it.

## The rules of the port

- A text is named by a `TextId`, which is plain data. Only `createText`,
  `TextSource.copy` and `createExcerpts` make one that names a text; any
  other is refused with `noSuchText`.
- A *copy* is a new text holding what a text or a snapshot holds
  (`TextSource.copy`). It takes the source's string and nothing else: it is
  at revision 0, its edit log starts there and is empty, and it has no
  marker and no kept inverse, whatever the source's revision and whatever
  its text holds of those. It is a text of its own, with the next id: an
  edit to it or to its source leaves the other as it was, and it outlives
  the release of its source. A copy of a source that names nothing is
  refused as any request of that source is, and makes no text.
- Offsets are byte offsets into the text's UTF-8, as `Nat`. A *position* is
  an offset that is a character boundary of the text, within it: its end is
  one.
- An edit is refused with `badRange` unless both of its offsets are
  positions and the start is not after the stop.
- A *transaction* is the changes to make to a text and, optionally, the
  selection before them and the selection after them (`Transaction`). It is
  plain data, applied by one request, all or nothing.
- The *changes* walk the text from its start to its end: each keeps the next
  bytes, removes them, or puts text in (`Change`). Changes that do nothing
  (an empty insert, a retain or a delete of no bytes) are ignored, and a run
  of deletes and inserts between two retains is one changed range, whatever
  order its changes are given in. The changes *fit* a text only when they
  end exactly at its length and every changed range starts and stops at a
  position. Changes that stop short are refused, not padded, so a
  transaction built for another state of the text is caught where the
  lengths differ.
- A *selection* is one or more ranges of two offsets, an anchor and a head,
  the index of the primary one, and one shape for them all (`Selection`,
  `Shape`). One with no range, or whose primary names none, is not a
  selection.
- The store keeps a selection in one *form*, whatever it was given: its
  ranges sorted by where they start (the lower end) and then by
  where they end, and ranges that overlap made one, from the lowest start
  to the highest end. In the exclusive shape two ranges overlap when the
  later starts before the earlier ends, or both start at one offset: two
  cursors at one place are one, and ranges that only touch stay two. In the
  other shapes both ends are on characters, so two overlap when the later
  starts at or before the earlier's end. A merged range points the way the
  primary did if the primary is one of those it is made of, and otherwise
  the way the first of them did, in the sorted order (of two that start and
  end alike, the one given first); a range with equal ends points forward.
  The primary is the range the one given as primary ended in. A selection
  is checked against a text in this form: an end of a range that merged
  into another is no end of the selection.
- A transaction is refused, in this order: with `noSuchText`; with
  `badSelection` when a selection it carries is not one; with `badChange`
  when its changes do not fit; with `badSelection` when an end of the
  selection before is not a position of the text before; and with
  `badSelection` when an end of the selection after is not a position of
  the text after.
- A *marker* is an anchor or a selection that a text holds (`Marker`,
  `TextId.mark`), named by a `MarkerId`. An *anchor* is an offset and a
  bias (`Anchor`, `Bias`). A marker is refused unless it is in the text as
  it is: with `badPosition` for an anchor whose offset is not a position,
  and with `badSelection` for a selection that is none or has an end that
  is not a position. A selection read back (`TextId.marker`) is in the form
  above.
- Every accepted edit moves every marker of its text: an insert, a delete
  or a transaction. A refused edit moves none. Where the edit keeps the
  text round a position, the position moves with it. Otherwise the bias
  decides:

  | Where the position is | `before` | `after` |
  |---|---|---|
  | Where text is inserted and nothing removed | Stays before the inserted text | Goes after it |
  | At the start of, or inside, a range that is replaced | The start of the replacement | The end of the replacement |
  | At the start of, or inside, a range that is removed | Where the range was | The same |
  | At the end of a removed or replaced range | After the replacement | The same |

  An anchor moves by its own bias. The ends of a selection's ranges move as
  anchors, and the selection is put in its form again, so ranges an edit
  brought together are one. Both ends of a range are moved with the bias
  `after`, but for the higher end of an exclusive range whose ends differ,
  which is moved with `before`: text inserted at either edge of such a
  range stays outside it, and text inserted at a cursor is before it. Those
  two ends are the one pair that can pass each other, when all of the range
  is replaced at once; the range is then a cursor after the replacement.
- Two anchors of one bias never pass each other, and one that stays before
  inserted text never passes one that goes after it. An anchor that goes
  after and a later one that stays before can swap.
- A marker id belongs to its text: it is refused with `noSuchMarker` by any
  other, and once it is given up (`TextId.unmark`), for good. An id is
  never used again. The id says which text gave it out (`MarkerId.text`)
  beside that text's number for the marker, since each text numbers its
  own: so another text refuses it even where it holds a marker under the
  same number (`MarkerId.numberIn?`). `TextId.place` puts another marker
  under an id, of
  either kind. It is refused, in this order: with `noSuchText`; with
  `badSelection` for a selection that is none; with `noSuchMarker`; and
  then as marking is.
- Marking, placing and giving a marker up are not edits: the revision and
  the edit log are as they were. A snapshot holds no marker. Releasing a
  text gives up its markers.
- A *cell* is the unit a cursor is on: one character, or a carriage return
  and the line feed after it together. A character is a Unicode scalar
  value, not an extended grapheme cluster. At the end of the text there is
  no cell. A row's *content* is its bytes without its line break: without
  its line feed, and without the carriage return before that line feed.
- The ends of a selection's range say where two cursors are. What the range
  *covers* is a question of a text or a snapshot (`TextQuery.extents`),
  answered by the selection's shape, for a range from `start`, its lower
  end, to `stop`, its higher:

  | Shape | Covers |
  |---|---|
  | `exclusive` | From `start` up to, not including, `stop` |
  | `inclusive` | From `start` through the cell at `stop` |
  | `line` | From the start of `start`'s row to the end of `stop`'s row, and through its line feed if it has one |
  | `block` | For each row from `start`'s to `stop`'s, one extent: with the anchor's and the head's columns counted in cells from their rows' starts, from the lower column through the cell at the higher, cut off at the row's content. A row too short for the lower column gives an empty extent at the end of its content |

  So a cursor on a character is an inclusive range with equal ends: on the
  last character of a line it covers that character and not the line break,
  on an empty line it covers the line break, and at the end of the text it
  covers nothing. No end is clamped: keeping a cursor off a line break is
  the editor's rule.
- The extents come back sorted by start and then by stop, and two of them
  are one when the later starts before the earlier stops or both start at
  one offset. Extents that only touch stay two, and an extent may be empty.
  The question is refused with `badSelection` for a selection that is none
  or has an end that is not a position.
- An *origin* says who made an edit (`Origin`): a number the editor chooses
  and the store never reads. It is given when a transaction is applied, not
  carried in it. An insert and a delete are the transaction with that one
  change and no selection, made by `Origin.unattributed`.
- A text has an *edit log*: what each accepted edit changed, and its origin.
  It holds no text. A snapshot has none.
- An *edit* is one changed range (`Edit`): a span of the text before and a
  span of the text after, each as byte offsets and as points with their
  columns in bytes. An insertion has an empty old span and a deletion an
  empty new one.
- What changed since a revision is one *patch* (`Patch`), however many edits
  were made since. Its old spans are ranges of the text at that revision and
  its new spans ranges of the text now; they are in order, and no two
  overlap or touch, because changes that came to overlap or touch are one
  edit. Text inserted and deleted again in between is in none. It is refused
  with `unknownRevision` for a revision the text has not reached.
- A *subscriber* is a revision the asker keeps: it asks what changed since
  the revision of the last patch it got. Nothing is registered with the
  store, so nothing is queued for a subscriber and there is nothing to
  release.
- A *trace* of a range of the text as it is now cuts it into pieces, in
  order, each with its author (`Author`): the edit that inserted its bytes,
  by the revision it produced and its origin, or `earlier`, for bytes that
  were in the text where its log starts. Neighbours with one author are one
  piece. A range that is not two positions in order is refused with
  `badRange`.
- `forget` moves where a text's log starts to a revision; it starts at 0,
  the text as it was made. From then on what changed since an earlier
  revision is refused with `forgotten`, and a trace names bytes written at
  or before that revision as `earlier` than it. Forgetting to a revision at
  or before where the log starts changes nothing, and to one the text has
  not reached is refused with `unknownRevision`. The text is untouched.
  Nothing else shortens a log: when to forget is the editor's to decide.
- A text has a *revision*, a number. A new text is at 0, and every accepted
  edit adds one, an edit that changes nothing included: an insert, a delete,
  or a transaction, however many changes it has. A refused edit adds none.
- A *snapshot* is a text as it was when the snapshot was taken, at the
  revision it had then. It never changes: an edit to the text, and releasing
  the text, leave it as it was. It is named by a `SnapshotId`. Only
  `TextId.snapshot` and `JobSnapshotId.adopt` make one that names a
  snapshot; any other is refused with `noSuchSnapshot`.
- A job may hold snapshots too: the text of each file it loaded. Such a
  snapshot is the job's and not the store's, and is named by a
  `JobSnapshotId`, another kind of id: a `SnapshotId` of the same number
  names something else. A job's thread never writes the store. When a job
  has ended, whoever runs the job's command *hands* that run what the job
  held, and the command takes a snapshot into the store with
  `JobSnapshotId.adopt`: it becomes a snapshot of the store under the
  store's next id, like one `TextId.snapshot` took, and is the store's
  until a command releases it. Adopting does not use the job's id up:
  adopted again it gives another id. An id the run was not handed is
  refused with `noSuchSnapshot` and takes nothing in: an id no job was
  given, another job's, and any id at all in a command that is not a job's,
  since such a run is handed nothing. What a run was handed and did not
  adopt is not in the store, before or after: the runtime releases what the
  job held once the job's command has run, and what the command adopted is
  the store's and outlives that.
- A text and a snapshot answer the same questions (`TextQuery`), and a text
  answers as a snapshot taken at that moment would.
- A *row* begins at the start of the text and after each line feed. So a
  text has one more row than it has line feeds: an empty text has one row,
  and a text that ends in a line feed has an empty last row. A carriage
  return is an ordinary character of its row and starts none.
- A *point* is a row and a column. The column counts from the row's start,
  in bytes of UTF-8, in UTF-16 code units or in cells: the query says which
  (`ColumnUnit`). A character outside the Basic Multilingual Plane is two
  code units. A column in cells is how many cells of the row start before
  the position: the column a block's corners are counted in.
- A conversion answers only for a position, and clamps nothing. The point of
  an offset that is not a position is refused with `badPosition`. So is the
  offset of a point that names none: in a row the text does not have, past
  the end of its row, inside a character, or between the two code units of
  one. The column just past a row's last character is the position before
  its line feed.
- In cells, a row that ends in a carriage return and a line feed has two
  columns past its content's cells. With `k` cells of content, column `k` is
  the carriage return's position, where the content ends, and column `k + 1`
  the position between the two bytes, which the line break's cell starts
  before; column `k + 2` is refused. In `"ab\r\ncd"` the point `⟨0, 2⟩` is
  the offset 2, `⟨0, 3⟩` is 3, and `⟨0, 4⟩` names nothing.
- One row and a range are read without reading the whole text. A row is
  read as its content (`TextQuery.rowContent`): an empty row and the empty
  last row read as nothing, and a carriage return with no line feed after
  it is kept. A row the text does not have is refused with `badPosition`,
  as the offset of a point in such a row is. A range (`TextQuery.slice`) is
  the text from one position up to, not including, another; it is refused
  with `badRange` unless both are positions and the start is not after the
  stop, as an edit and a trace are.
- A text's *lines* (`TextSource.lineCount`) are its rows, but for the empty
  last row after a last line feed, which is no line: `b`, `c`, `a`, each
  with its line feed, is three lines, and the empty text and a text that is
  one line feed are each one. It is asked of the row count and the last
  row, not a query of its own, of a text and of a snapshot alike.
- A *motion* leads from a position to a position, and is a question of a
  text or a snapshot (`TextQuery.motion`, `Motion`). It is refused with
  `badPosition` from an offset that is not a position, whichever motion it
  is, the text's start and end included. Its answer is a position and is
  never clamped: which key runs which motion, a count as repetition, and
  keeping a cursor on a line and off a line break are the editor's rules.
- A motion moves by the cell. A *cell start* is a position where a cell
  starts: every position but the one between a carriage return and the line
  feed after it. The end of the text is none. A *blank* is a space or a
  tab. For the position `p` in a text of length `n`:

  | Motion | Answers |
  |---|---|
  | `nextCell` | The first cell start after `p`, or `n`. It is where the cell at `p` ends: the stop of what an inclusive cursor at `p` covers |
  | `previousCell` | The last cell start before `p`, or 0 |
  | `lineStart` | Where `p`'s row starts |
  | `lineEnd` | Where the content of `p`'s row ends: where its line break starts, or `n` in the last row |
  | `lineFirstNonBlank` | The first position of the content of `p`'s row whose character is not a blank; `lineEnd` when there is none, so the row's start on an empty line |
  | `textStart` | 0 |
  | `textEnd` | `n` |
  | `rowsUp count column` | In the row `count` rows above `p`'s, or the first row when there is none: the position `column` cells from the row's start, or where its content ends when it has fewer |
  | `rowsDown count column` | The same in the row `count` rows below `p`'s, or the last row when there is none |

  The line break is a cell like any other, so `nextCell` and `previousCell`
  cross lines. The position of a line feed belongs to the row it ends: from
  between a carriage return and its line feed, `lineEnd` is the position
  before.
- A *line break* is the cell that ends a row: a line feed, or a carriage
  return and the line feed after it. It separates words as a blank does. A
  *word character* is an ASCII letter, an ASCII digit, an underscore, or any
  character from U+0080 up. Every other character is *punctuation*: the
  rest of ASCII, its control characters and NUL included, and so a carriage
  return with no line feed after it. An *empty line* is a row with no
  content that has a line break; the empty last row of a text that ends in
  a line feed has no cell and is not one.
- A *word* is a longest run of neighbouring cells that are all word
  characters or all punctuation; or the line break of an empty line, alone.
  A *WORD* is a longest run of cells that are not blank; or the line break
  of an empty line, alone (`WordKind`). A line of blanks only holds no
  word. A word *starts* where its first cell starts and *ends* where its
  last cell starts: the position of a cursor on its last character, not
  the position after it.

  | Motion, for a word or a WORD | Answers |
  |---|---|
  | `nextWordStart kind` | The first start of a word after `p`, or `n` |
  | `nextWordEnd kind` | The first end of a word after `p`, empty lines not counted, or `n` |
  | `previousWordStart kind` | The last start of a word before `p`, or 0 |
  | `previousWordEnd kind` | The last end of a word before `p`, or 0 |

  "After" and "before" are strict, so from a word's start the next start is
  the next word's. `nextWordEnd` passes over empty lines, and the other
  three stop on one. Where there is no such word the answer is the end of
  the text going forward and 0 going back.
- What a word character is is this short so that the model can state the
  rule the library walks by. It is Vim's on ASCII and not beyond it
  (`docs/design/text-and-display.md`, "Character classes for words outside
  ASCII").
- A motion by rows counts its column as `ColumnUnit.cells` does, and never
  answers past a row's content, whatever the column. A count of 0 stays in
  the position's row. The empty last row of a text that ends in a line feed
  is a row like any other. A count or a column that no machine word holds
  means what the largest means: the first or the last row, and the end of
  the content.
- `release` gives up a text or a snapshot. Its id is refused from then on,
  for good: an id is never used again. Releasing a text leaves its snapshots
  readable.
- Every accepted edit *keeps an inverse*: an insert, a delete, a transaction
  and an applied inverse. The store keeps it by the revision the edit
  produced, with the selections the edit carried, until it is dropped. It is
  never handed out: text that was deleted stays in the store.
- The *inverse of a run* of consecutive revisions, from a first to a last,
  is applied as one edit (`TextId.applyInverse`): the text reads again what
  it read before the edit that produced the first. It is an edit like any
  other. It adds one to the revision; it is one entry of the log, with the
  origin it is given, whose changed ranges are those of the run's inverses
  made one; text it puts back is its own in a trace, at its revision and
  with its origin, not whoever first wrote it; and every marker moves
  through its changed ranges as through any edit's, and not back to where
  it was. An anchor inside text that was deleted went to where the range
  was; when the inverse puts the text back, the anchor is before it or
  after it by its bias. Its own inverse is kept, so the inverse of the
  revision it produced takes it back: a redo is the inverse of an undo.
- A *state* is where a text is in its history, not what it holds. An edit
  puts the text in a new state, and the inverse of a run puts it back in
  the state it was in before the run. So a text is in the state a run ended
  in just after the run, and again whenever inverses have brought it back
  there. A text edited by hand until it reads what it read then is in
  another state. Nothing answers which state a text is in: the store only
  accepts an inverse or refuses it.
- The inverse of a run is refused, in this order: with `noSuchText`; with
  `unknownRevision` when the text has not reached the first or the last;
  with `noInverse` when the text keeps no inverse for a revision of the
  run, because the run starts at revision 0, which no edit produced, its
  first is after its last, or one of its inverses was dropped; and with
  `notInState` when the text is not in the state the run ended in.
- Applying an inverse *hands back* the selection in force before the run
  (`Inverted`): the selection before that the run's first transaction
  carried, in the form the store keeps one in, or none when it carried none
  (an insert and a delete carry none). A selection a later edit of the run
  carried is not looked for. It is a selection of the text as the inverse
  left it. A text holds no current selection: placing what is handed back
  is the caller's. The inverse of an inverse hands back the selection after
  that the run's last transaction carried.
- A revision is a number of its own text. It carries no text, so one that
  another text produced, given to this text, names this text's revision of
  that number.
- `dropInverses` drops the inverses a text keeps for a run of revisions.
  From then on the inverse of a run that names one of them is refused with
  `noInverse`. The text, its revision and its log are untouched. A revision
  with nothing kept is passed over, and a run whose first is after its last
  drops nothing. It is refused, in this order, with `noSuchText` and with
  `unknownRevision` for a last the text has not reached. `forget` and
  `dropInverses` are independent: one drops what the log holds and leaves
  every inverse, the other leaves the log, and an inverse of a run the log
  has forgotten still applies.
- Nothing else drops an inverse: the store keeps one for each accepted edit,
  each holding what the edit removed, until `dropInverses`. That is
  unbounded, and when to drop is the editor's to decide: its history knows
  which it still needs.
- **Applying an edit script** (`TextId.applyScript`) is how a reload takes in
  what a line diff of the buffer and its file answered (`Editor/Diff.lean`):
  the script (`Diff.Script`, `Editor/Diff/Script.lean`) walks the text and a
  source, a text or a snapshot, and each insert names a range of the source.
  It is applied as **one** transaction with no selection: one revision, one
  entry of the log with the origin it is given, one kept inverse, every
  marker moved through its changed ranges by the usual bias, and the bytes
  it puts in traced to that revision and origin. A script of one retain
  still makes a revision, as an empty transaction does. The text afterwards
  is what `Diff.Script.run` gives. It is refused, changing nothing, in this
  order: with `noSuchText`; with `moved` when the text's revision is not the
  `base` the script was made for, so a script made of an older state is
  never applied; with the source's own refusal; and with `badChange` when
  the steps do not walk the whole of the text and of the source, or a step
  starts or stops at an offset that is not a position of either. Its cost is
  linear in its steps and in the bytes it puts in, which the library copies
  from rope to rope: it searches nothing.
- A refused request changes nothing.
- A refusal is a `throw` in `TextM`. A command that fails leaves the store
  as it was at the failure: nothing here rolls back the requests it had
  already made. A caller that wants that applies the inverse of the run the
  command made.

### Search

Two questions search a text for a pattern: `search` and `matches`. The
pattern is a string, as the user typed it, in a subset of Vim's syntax under
its default `magic` option (`docs/design/rust-library.md`, "Search, as
built"). The rule of which match is answered is Vim 9.1's under its default
options (`cpoptions` with `c`, `wrapscan`):

- **A search walks the text row by row.** In a row, the first match is
  the leftmost-first match from the row's start; each next one is the
  leftmost-first match from where the one before it stopped, or one
  character further when that one was empty, only while that place is
  before the row's end: a match that reaches the row's end ends the row's
  walk. A match may hold a line feed (`\n` in the pattern) and run past its
  row; it ends its row's walk too, and the next row is walked from its own
  start, so two rows' search matches may overlap (`a\na` in `a\na\na`:
  `0..3` and `2..5`). A text's search matches are its rows', in order.
- **`\<` and `\>`** hold where a word starts and where a word ends, by the
  text's word class (`wordCharacter`): the class `w` goes by.
- **Case** is the pattern's `\c` (fold) or `\C` (keep) if it holds one,
  `\c` winning; else the question's `SearchCase`: folded with
  `ignoreCase`, unless `smartCase` is on too and the pattern holds an
  upper-case letter not right after a backslash (Vim's `ignorecase` and
  `smartcase`). Folded, a letter matches every case of it (the library
  folds by Unicode's simple case folding; the model folds ASCII letters
  alone, and its `smartCase` counts ASCII capitals alone).
- **Forward from a position** (`search` with `forward`): the first search
  match whose start is after the position. A match that starts at or
  before it is passed over, so `abab` in `abababab` from 0 answers 4,
  which is `cpo-c`; and a match that starts at the end of a row that is
  not empty counts as starting on the row's last character, so `n` on `$`
  moves on. With none, the text's first match, marked `wrapped`.
- **Backward**: the last search match whose start is before the position;
  with none, the text's last match, wrapped.
- **By a match's end** (`byEnd`, Vim's `SEARCH_END`, which its `e` offset
  searches with): forward, the first search match on the position's row
  whose last character is after the position, or that runs past the row,
  else the first of the rows below, else the text's first, wrapped; so a
  match under the position counts while its end is ahead (`aa` in
  `aaaaaa` from 1 answers `2..4`). Backward, the last search match whose
  end is at or before the position, each row walked from its start while
  its matches end there, from the position's row upward, else the text's
  last, wrapped.
- **From outside the text** (the offset `none`, where Vim's search starts
  once an offset's subtraction runs off the text): forward, the text's
  first match; backward, its last; neither `wrapped`.
- **No match anywhere**: `notFound`.
- **Matches in a range** (`matches`): the matches of one walk from the
  start of `start`'s row, each from where the one before stopped and
  with no stop at a row's end, whose start is at or after `start` and
  before `stop`, in order. One that starts above `start`'s row is not
  among them, though it may run into the range. A match that starts before
  `stop` and ends after it is one of them.
- **A pattern the syntax refuses is answered `invalid`**, with the sentence
  Vim gives where it has one (`E54: Unmatched \(`), and no refusal: the
  question was asked of a text that is there. The empty pattern is
  invalid. The model (`Editor/Text/Model.lean`) answers literal patterns
  only (`\n`, `\c` and `\C` among their characters), and calls any other
  invalid.
- They are refused with `badPosition` for an offset that is not a position,
  and `matches` with `badRange` for a range that is not two positions in
  order.

### Pairs

Two questions find the pairs Vim's `%` and its block and quote objects are
built on: `unmatched` and `quoted`. Each walks the text from a position, as
a motion does, and answers `none` where there is nothing to find.

- **The bracket a walk leaves unbalanced** (`unmatched bracket opening
  forward escaped skipQuoted offset`): walking strictly after `offset`
  when `forward`, and strictly before it otherwise, the first bracket of
  the kind
  `bracket` (`(` `)`, `[` `]`, `{` `}`, `<` `>`) and of the side `opening` says, an
  opening one or a closing one, met at depth 0. Each bracket of the other
  side the walk meets raises the depth, and each of the side sought met
  above depth 0 lowers it. So from an opening bracket the closing one
  forward is its partner, and from inside a pair the opening one back is
  the pair's.
- **Escapedness is a filter**: a bracket is escaped when an odd number of
  backslashes stands right before it in its row, and only brackets whose
  escapedness is `escaped` are counted; the others are characters like any
  other.
- **The walk crosses rows.** It is Vim 9.1's `findmatchlimit` with
  `cpoptions` not holding `M`. Unless `skipQuoted` it holds `%` too, and
  quotes are characters like any other, which is how Vim's block objects
  walk back to their opening bracket.
- **With `skipQuoted`, brackets Vim guesses are quoted are passed over**,
  as its default `cpoptions` has it, which is how `%` and the walk to a
  block's closing bracket go. The guess is made a row at a time, over the
  row's bytes:
  - The row's double quotes are counted, but not one a backslash escapes
    (a backslash escapes the byte after it) and not one with a single quote
    on each side. With an even count the row's quotes are read; with an
    odd one they are not, unless the row or the one above it ends in a
    backslash, which carries a string across the line break.
  - When they are read, each double quote after an even number of
    backslashes starts or ends a string, from where the walk starts: the
    walk starts outside one, and so takes the first quote it meets as one
    that opens, whatever is before. A row's end with no backslash right
    before it ends any string. A bracket inside a string is passed over.
    With an odd count and a backslash at the end of the row or the one
    above, the walk may start inside a string, by Vim's guess, and then
    brackets inside strings are counted until it meets a quote that
    starts or ends one, or a row's end that ends one.
  - A single quote with one byte and another single quote after it
    (`'x'`), or a backslash, one byte and a single quote (`'\x'`), is
    passed over with what it holds going forward; going back, a single
    quote two bytes before it, or three with a backslash two before, is.
- **The quoted string round a position** (`quoted quote offset`): a pair of
  the quote `quote` (`"`, `'`, `` ` ``) in `offset`'s row, from the opening
  quote's start to the closing quote's end, found by Vim 9.1's
  `current_quote` for a cursor with no Visual area, where a backslash
  escapes the character after it (`quoteescape`). The cursor is `offset`,
  or where the row's content ends when `offset` is past it.
  - On a quote, the row's pairs are walked from its start: an opening
    quote is the next quote, escaped or not, and its closing one the next
    quote after it that is not escaped. The answer is the first pair whose
    span holds the cursor, and none once an opening quote is past it.
  - Elsewhere, the opening quote is the nearest quote before the cursor
    that is not escaped, and with none the row's first quote, escaped or
    not. The closing quote is the next one after it that is not escaped.
  - Nothing outside the row is read, and a missing quote is `none`.
- Both are refused with `badPosition` for an offset that is not a
  position.

### Whole lines

What deleting whole lines takes, and the text a line-wise entry of them
holds, is one rule of any scheme (`TextId.wholeLines`), asked of the rows,
the motions and a slice, not a query of its own. Evil's line-wise
operators and the kill commands' line-shaped region both read it.

- **The lines go from the first line's start through the last line's line
  break** (`WholeLines.start`, `WholeLines.stop`).
- **A deletion leaves the text ending the way it ended.** When the last of
  the lines has no line break (it is the text's last) and a line is before
  the first, the line break before the first goes instead
  (`WholeLines.cut`), a carriage return and line feed whole: deleting the
  last line of `a⏎b` leaves `a`, and of `a⏎b⏎` leaves `a⏎`.
- **Their text is a line-wise entry's**: from the first line's start
  through the last's line break, and then the line ending the caller
  gives, its buffer's (`Buffer.lineEnding`), when the last has none
  (`WholeLines.taken`). So the lines of a CRLF buffer always end in a
  CRLF, and the empty text's one line holds a line ending alone.
- It is refused with `badPosition` for a row the text does not have.

Pinned by `ModelTest.wholeLinesChecks`.

The library keeps a byte of a file that is not valid UTF-8 as one character
in `U+10DC80..U+10DCFF` (`crates/editor-text`). To this port it is a
character like any other: four bytes long, and two UTF-16 code units.

## Excerpt texts

An *excerpt text* is a text made of ranges of other texts, its *sources*
(`createExcerpts`). Each range is an *excerpt* (`Excerpt`).

- **What it holds**: the excerpts' bytes, in list order, joined by one line
  feed, the *separator*: none before the first and none after the last, and
  the empty string for an empty list. When an excerpt ends in a line feed,
  the separator is an empty row of its own. So the end of one excerpt and the
  start of the next are two positions, and every position is in one excerpt,
  both its ends included.
- **It follows its sources.** Each excerpt is held by two anchors its source
  holds as markers: its start with the bias `before` and its end with
  `after`, so text inserted at either end is inside the excerpt. They take
  the next two marker ids of the source, start then end, in list order, and
  any edit of the source moves them. An excerpt whose anchors are given up
  or placed as a selection is kept as it was.
- **It is caught up at every request that names it**: every request whose
  text, or whose source of a question, a snapshot, a copy or an edit script,
  is the excerpt text, before the request is answered or refused, but for
  the requests refused with `excerpted` below. When a source has an edit since the excerpt text last read
  it, what changed in each excerpt of it is applied as one edit: one revision
  more and one entry of its log, however many sources moved and however many
  edits each made, with every marker of the excerpt text moved. What changed
  is the source's patch since the revision last read, each edit cut to the
  excerpt (its old range to where the excerpt was, its new range to where its
  anchors are now, an edit left with both empty passed over); when the cut
  edits do not line up with the excerpt, or the source's log no longer
  reaches that revision, the excerpt is replaced whole. An edit of a source
  outside every excerpt is still one revision, with no edit in the patch.
- **Replacing the list** (`TextId.setExcerpts`) is one more revision, after
  the catch-up. The excerpts the two lists start and end with alike (one
  source and one range) are kept with their anchors; the anchors of the
  others are given up, and new ones are marked for the new excerpts. The
  one edit replaces the bytes from the end of the last excerpt kept at the
  start to the start of the first kept at the end. An identical list is a
  revision with no edit; a new excerpt text is at revision 1.
- **The refusals**: `createExcerpts` is refused with `noSuchText` when a
  source names no text, then with `excerpted` when a source is an excerpt
  text, then with `badRange` when a range is not two positions of its source
  in order, and makes no text. `setExcerpts` is refused with `noSuchText`,
  then with `notExcerpted` for a text that is not an excerpt text, and then
  as `createExcerpts` is, and catches nothing up.
- **What it is to the rest of the port**: a text. Its snapshots, its
  questions, `log .since`, `forget`, `dropInverses`, its markers and `copy`
  work as on any text; a copy is a plain text of its contents.
  `applyInverse`, `applyScript` and `log .trace` of it are refused with
  `excerpted`, first of all, and catch nothing up.
- **Its edits are its sources' edits.** An insert, a delete or an `apply` of
  an excerpt text is, after the catch-up, one transaction on each source it
  changes, with the caller's origin (`unattributed` for an insert or a
  delete, as for any text) and no selection, and then one catch-up of the
  excerpt text. Each range it changes is mapped to the excerpt that holds
  it: an offset in an excerpt is the offset that far into its source range.
  It is refused, changing no text, in this order: as any text refuses it
  (`badRange` for an insert or a delete; for `apply`, `badSelection` for a
  selection that is none, `badChange`, then `badSelection` for the selection
  before and then the one after); then with `outsideExcerpt` when a range it
  changes is not inside one excerpt, both ends included (every edit of a
  separator byte, and every edit of an empty list), or its range in the
  source also meets another excerpt of that source, both ends included,
  since it would then show twice; then with `noSuchText` when it reaches an
  excerpt of a released source.
- **What an accepted edit is**: one revision of each source it changes and
  one of the excerpt text, which then reads exactly what the transaction
  asked for, with its markers moved as the transaction moves them. A
  transaction that changes no range is one revision of the excerpt text and
  of no source. Undo is the sources': each keeps the inverse of the
  transaction it was given.
- **The edges.** An offset at an excerpt's start is its source range's
  start, and one at its end its source range's end; the anchors' biases keep
  text inserted at either inside the excerpt. When an excerpt ends in a line
  feed, the only position on the separator row is the end of that excerpt,
  so text typed there goes to the start of the source row after it, and the
  excerpt grows to hold it. An excerpt whose whole range is deleted stays,
  empty, until the list is replaced, and an insert at it lands in its
  source.
- **Where an offset is** (`TextId.locate`): which excerpt holds a position
  of the excerpt text, both its ends included, its source, and the offset in
  the source as the source is now; `none` for an empty list. It is asked of
  a text, after the catch-up: a plain text and any snapshot refuse it with
  `notExcerpted`, and an offset that is not a position is `badPosition`.
- **Where each excerpt is** (`TextId.excerpts`, `SnapshotId.excerpts`):
  each excerpt's range of the excerpt text and of its source, in list
  order. Asked of a snapshot, it answers the list as it was when the
  snapshot was taken, whatever its sources did since; asked of a text, it
  answers after the catch-up. A plain text and a snapshot of one refuse it
  with `notExcerpted`. It is how the editor places what it draws over an
  excerpt text: a header above each excerpt, and a source's spans at every
  excerpt of it (`Editor/ExcerptView.lean`).
- **A source** is any text of the store that is not an excerpt text, a
  `copy` of a job's snapshot included; never a snapshot. Whether a source
  may be edited through an excerpt text is the editor's buffer policy, not
  the store's: the command dispatcher refuses an edit that reaches a
  read-only buffer's text, or a text no buffer holds, before the edit is
  made (`Editor/Command/Dispatch.lean`, "Read-only buffers and excerpt
  sources"). A source that is released is read by its excerpt texts as it
  was when it was released, and refuses an edit through them. Releasing an
  excerpt text gives up its anchors in its sources.

## Adding to the port

A new question about a text is a constructor of `TextQuery` with its case in
`TextQuery.Answer`, and operations here that ask it of a text and of a
snapshot. It needs a clause in the model (`TextModel.answer`) and in the real
binding (`RealTexts.answer`), and a property in the contract. It is not a
new request: `ask` carries every question.

A new motion is a constructor of `Motion`, with its clause in the model
(`TextModel.motion?`), its case in the real binding's encoder
(`RealTexts.motionOf`, and a tag in the library), and its rows in the
contract's tables (`TextContract.lineAnswers`, `TextContract.wordAnswers`).
It is not a new question: `motion` carries every one. A change to what a
word character is is one function in the model (`TextModel.classOf`) and
one private module in the library, and the contract's tables say whether
the two still agree.

A new kind of bracket or quote is a constructor of `Bracket` or `Quote`,
with its character here, its tag in the real binding's encoder
(`RealTexts.bracketOf`, `RealTexts.quoteOf`, and a tag in the library),
and its rows in the contract's tables (`TextContract.bracketAnswers`,
`TextContract.quoteAnswers`). It is not a new question.

A new question about a text's edit log is a constructor of `LogQuery` with
its case in `LogQuery.Answer`, and an operation here that asks it. It needs
a clause in the model (`TextModel.answerLog`) and in the real binding
(`RealTexts.answerLog`), and a property in the contract. It is not a new
request either: `log` carries every one.

Anything else is a constructor of `TextRequest` with its case in
`TextRequest.Reply`, and an operation here that makes the request. It then
needs a clause in the model (`TextModel.handle`), a clause in the real binding
(`RealTexts.handle`), and a property in the contract (`TextContract.properties`),
which is what pins it for both. Grow the port with requests, not with new
ways to run a program.
-/

namespace Editor

/-- The name of a text held by the text store. It is plain data, so a request
can carry it. -/
structure TextId where
  /-- Which text: the store's index for it. -/
  index : Nat
  deriving DecidableEq, Repr

/-- The name of a snapshot held by the text store: a text as it was at one
moment. It is plain data, so a request can carry it. -/
structure SnapshotId where
  /-- Which snapshot: the store's index for it. -/
  index : Nat
  deriving DecidableEq, Repr

/-- The name of a snapshot a job holds: the text of a file the job loaded
(`Editor/File.lean`). It is not a snapshot of the store, and a `SnapshotId`
of the same number names something else. It is plain data, so a job's result
can carry it to the job's command, which takes the snapshot into the store
with `JobSnapshotId.adopt`. The job runner gives the ids out, and never gives
one out twice. -/
structure JobSnapshotId where
  /-- Which snapshot: the runner's number for it, among everything its jobs
  hold. -/
  number : Nat
  deriving DecidableEq, Repr

/-- Why the text store refused a request. -/
inductive TextError where
  /-- The id names no text: no `createText` returned it, or the text was
  released. -/
  | noSuchText
  /-- An offset is past the end of the text or inside a character, or the
  range ends before it starts. -/
  | badRange
  /-- The id names no snapshot: no `TextId.snapshot` returned it, or the
  snapshot was released. -/
  | noSuchSnapshot
  /-- An offset, or a point, is not a position of the text. -/
  | badPosition
  /-- A transaction's changes do not fit the text: they do not end at its
  length, or a range they change starts or stops inside a character. -/
  | badChange
  /-- A transaction's selection has no range, its primary names none, or an
  end of one of its ranges is not a position of its text. -/
  | badSelection
  /-- The text has not reached the revision. -/
  | unknownRevision
  /-- The revision is before where the text's edit log starts: the log was
  forgotten up to a later one. -/
  | forgotten
  /-- The id names no marker of the text: no `TextId.mark` of that text
  returned it (another text's did, or none), or the marker was given up. -/
  | noSuchMarker
  /-- The text keeps no inverse for a revision of the run: the run starts at
  revision 0, its first revision is after its last, or one of its inverses
  was dropped. -/
  | noInverse
  /-- The text is not in the state the run ended in. -/
  | notInState
  /-- An edit script was made for a revision the text has moved past. -/
  | moved
  /-- The text is an excerpt text, and the request is one of a text's own:
  an inverse, an edit script or a trace. An excerpt text named as the source
  of an excerpt is refused with it too. -/
  | excerpted
  /-- The text is not an excerpt text, and the request is one only an
  excerpt text answers. -/
  | notExcerpted
  /-- An edit of an excerpt text changes bytes outside one excerpt: a
  separator, or the list is empty, or the range it changes in its source also
  meets another excerpt of that source. -/
  | outsideExcerpt
  deriving DecidableEq, Repr

/-- A refusal in a few words, for the user: what the headless host prints
after `refused:`, and what the echo area says of a refused event. -/
def TextError.describe : TextError → String
  | .noSuchText => "no such text"
  | .badRange => "bad range"
  | .noSuchSnapshot => "no such snapshot"
  | .badPosition => "bad position"
  | .badChange => "bad change"
  | .badSelection => "bad selection"
  | .unknownRevision => "unknown revision"
  | .forgotten => "forgotten revision"
  | .noSuchMarker => "no such marker"
  | .noInverse => "no inverse"
  | .notInState => "not in state"
  | .moved => "the text has moved"
  | .excerpted => "an excerpt text"
  | .notExcerpted => "not an excerpt text"
  | .outsideExcerpt => "outside an excerpt"

/-- The unit a point's column is counted in. -/
inductive ColumnUnit where
  /-- Bytes of UTF-8. This is the unit tree-sitter counts in. -/
  | bytes
  /-- UTF-16 code units. This is the unit a language server counts in. -/
  | utf16
  /-- Cells: how many cells of the row start before the position. This is
  the unit a block's columns and a motion to another row count in. -/
  | cells
  deriving DecidableEq, Repr

/-- A row and a column of a text. The column counts from the row's start, in
the unit of the query the point is given to or comes from. -/
structure Point where
  /-- Which row, from 0. -/
  row : Nat
  /-- How far into the row. -/
  column : Nat
  deriving DecidableEq, Repr

/-- What a question is asked of: a text as it is now, or a snapshot. -/
inductive TextSource where
  /-- The text `id`, as it is when the request is made. -/
  | text (id : TextId)
  /-- The snapshot `id`. -/
  | snapshot (id : SnapshotId)
  deriving DecidableEq, Repr

/-- One excerpt of an excerpt text, as it is asked for: the bytes of the text
`source` from `start` up to, not including, `stop`, as the source is now. -/
structure Excerpt where
  /-- The source: a text of the store that is not an excerpt text. -/
  source : TextId
  /-- Where the range starts in the source. -/
  start : Nat
  /-- Where it stops, not included. -/
  stop : Nat
  deriving DecidableEq, Repr

/-- One excerpt of an excerpt text as it is placed (`TextId.excerpts`): its
range of the excerpt text, and its range of its source as the excerpt last
read it. -/
structure Excerpt.Placed where
  /-- Where its bytes start in the excerpt text. -/
  start : Nat
  /-- Where they stop, not included. -/
  stop : Nat
  /-- Where its range starts in its source. -/
  sourceStart : Nat
  /-- Where it stops there, not included. -/
  sourceStop : Nat
  deriving DecidableEq, Repr

/-- Where a position of an excerpt text is (`TextId.locate`). -/
structure Located where
  /-- Which excerpt holds it: its index in the list. -/
  excerpt : Nat
  /-- The excerpt's source. -/
  source : TextId
  /-- The offset in the source, as the source is now. -/
  offset : Nat
  deriving DecidableEq, Repr

/-- One range of a selection: two byte offsets, in either order. -/
structure SelectionRange where
  /-- The end that stays when the selection is extended. -/
  anchor : Nat
  /-- The end that moves. -/
  head : Nat
  deriving DecidableEq, Repr

/-- What the ranges of a selection cover, given their two ends. -/
inductive Shape where
  /-- From the lower end up to, not including, the higher: the ends are
  between characters. A range with equal ends is a bar cursor. -/
  | exclusive
  /-- From the lower end through the character at the higher: both ends are
  on characters. A range with equal ends is a cursor on one. -/
  | inclusive
  /-- The whole rows of both ends and those between them. -/
  | line
  /-- A rectangle of characters whose corners are the two ends. -/
  | block
  deriving DecidableEq, Repr

/-- A selection: ranges, which of them is the primary one, and the shape
they all have. It is one only if it has a range and `primary` names one. The
ranges may be given in any order: the store keeps a selection in one form,
which the rules of the port give. -/
structure Selection where
  /-- The ranges. -/
  ranges : Array SelectionRange
  /-- The index in `ranges` of the primary range. -/
  primary : Nat := 0
  /-- What the ranges cover. -/
  shape : Shape := .exclusive
  deriving DecidableEq, Repr

/-- A range of bytes a selection covers: from `start` up to, not including,
`stop`. It may be empty. -/
structure Extent where
  /-- The offset of the first byte. -/
  start : Nat
  /-- The offset one past the last byte. -/
  stop : Nat
  deriving DecidableEq, Repr

/-- Which words a motion goes by. -/
inductive WordKind where
  /-- Words: a word is a longest run of word characters, or of
  punctuation. -/
  | word
  /-- WORDs: a WORD is a longest run of characters that are not blank. -/
  | bigWord
  deriving DecidableEq, Repr

/-- A motion: a way from one position of a text to another. The rules of the
port say what each answers. A new motion is a constructor here, not a
question. -/
inductive Motion where
  /-- The first cell start after the position, or the end of the text: where
  the cell at the position ends. -/
  | nextCell
  /-- The last cell start before the position, or 0. -/
  | previousCell
  /-- The first start of a word of `kind` after the position, or the end of
  the text. -/
  | nextWordStart (kind : WordKind)
  /-- The first end of a word of `kind` after the position, empty lines not
  counted, or the end of the text. -/
  | nextWordEnd (kind : WordKind)
  /-- The last start of a word of `kind` before the position, or 0. -/
  | previousWordStart (kind : WordKind)
  /-- The last end of a word of `kind` before the position, or 0. -/
  | previousWordEnd (kind : WordKind)
  /-- Where the position's row starts. -/
  | lineStart
  /-- Where the content of the position's row ends: where its line break
  starts, or the end of the text in the last row. -/
  | lineEnd
  /-- The first position of the content of the position's row whose
  character is not a blank, or where that content ends. -/
  | lineFirstNonBlank
  /-- The start of the text: 0. -/
  | textStart
  /-- The end of the text. -/
  | textEnd
  /-- In the row `count` rows above the position's, or the first row: the
  position `column` cells from the row's start, or where its content ends
  when it has fewer. -/
  | rowsUp (count column : Nat)
  /-- The same in the row `count` rows below the position's, or the last
  row. -/
  | rowsDown (count column : Nat)
  deriving DecidableEq, Repr

/-- Whether `char` is a word character, the text's word class: an ASCII
letter, an ASCII digit, `_`, or any character from U+0080 up. The word
motions go by it, and so do a search's `\<` and `\>`. -/
def wordCharacter (char : Char) : Bool :=
  char.isAlphanum || char == '_' || char.val ≥ 0x80

/-- How a search treats case when its pattern holds no `\c` or `\C` ("Search",
in the rules of the port): Vim's `ignorecase` and `smartcase`. The default
keeps case. -/
structure SearchCase where
  /-- Whether case is folded: Vim's `ignorecase`. -/
  ignoreCase : Bool := false
  /-- Whether, with `ignoreCase`, a pattern that holds an upper-case letter
  keeps case: Vim's `smartcase`. Alone it does nothing. -/
  smartCase : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- What a search answers ("Search", in the rules of the port). -/
inductive Searched where
  /-- The match from `start` up to `stop`, and whether the search went past
  the text's end, or its start, to find it. -/
  | found (start stop : Nat) (wrapped : Bool)
  /-- The text has no match. -/
  | notFound
  /-- The pattern is none the syntax takes, for `reason`. -/
  | invalid (reason : String)
  deriving DecidableEq, Repr

/-- What the matches in a range answer. -/
inductive Matched where
  /-- The matches, in order. -/
  | ranges (all : Array Extent)
  /-- The pattern is none the syntax takes, for `reason`. -/
  | invalid (reason : String)
  deriving DecidableEq, Repr

/-- A kind of bracket: a pair of an opening character and a closing one
("Pairs", in the rules of the port). -/
inductive Bracket where
  /-- `(` and `)`. -/
  | round
  /-- `[` and `]`. -/
  | square
  /-- `{` and `}`. -/
  | curly
  /-- `<` and `>`. -/
  | angle
  deriving DecidableEq, Repr

/-- The opening character of `bracket`. -/
def Bracket.opening : Bracket → Char
  | .round => '('
  | .square => '['
  | .curly => '{'
  | .angle => '<'

/-- The closing character of `bracket`. -/
def Bracket.closing : Bracket → Char
  | .round => ')'
  | .square => ']'
  | .curly => '}'
  | .angle => '>'

/-- A kind of quote: the one character that opens a quoted string and closes
it ("Pairs", in the rules of the port). -/
inductive Quote where
  /-- `"`. -/
  | double
  /-- `'`. -/
  | single
  /-- `` ` ``. -/
  | back
  deriving DecidableEq, Repr

/-- The character of `quote`. -/
def Quote.char : Quote → Char
  | .double => '"'
  | .single => '\''
  | .back => '`'

/-- A question about a text or a snapshot. A new question is a constructor
here, not a request. -/
inductive TextQuery where
  /-- Its revision: how many edits the text had accepted. -/
  | revision
  /-- Its length in bytes. -/
  | byteLength
  /-- How many rows it has: one more than its line feeds. -/
  | rowCount
  /-- The whole of it. -/
  | contents
  /-- The point of the byte offset `offset`, with its column in `unit`. -/
  | pointOf (unit : ColumnUnit) (offset : Nat)
  /-- The byte offset of `point`, whose column is in `unit`. -/
  | offsetOf (unit : ColumnUnit) (point : Point)
  /-- What `selection` covers, by its shape. -/
  | extents (selection : Selection)
  /-- The content of the row `row`: the row without its line break. -/
  | rowContent (row : Nat)
  /-- The text from the byte offset `start` up to, not including, `stop`. -/
  | slice (start stop : Nat)
  /-- Where `motion` leads from the byte offset `offset`. -/
  | motion (motion : Motion) (offset : Nat)
  /-- The match of `pattern` a search from the byte offset `offset`, or from
  outside the text when it is `none`, answers, forward when `forward` and
  back otherwise, counting a match by its end when `byEnd`, with `case`. -/
  |
  search (pattern : String) (case : SearchCase) (forward : Bool) (offset : Option Nat)
    (byEnd : Bool)
  /-- The matches of `pattern` that start from the byte offset `start` up to,
  not including, `stop`, with `case`. -/
  | matches (pattern : String) (case : SearchCase) (start stop : Nat)
  /-- The bracket of the kind `bracket` the walk from the byte offset
  `offset` leaves unbalanced: an opening one when `opening`, strictly after
  the offset when `forward` and before it otherwise, counting only the
  brackets whose escapedness is `escaped` and passing over those Vim
  guesses are quoted when `skipQuoted` ("Pairs", in the rules of the
  port). -/
  | unmatched (bracket : Bracket) (opening forward escaped skipQuoted : Bool) (offset : Nat)
  /-- The quoted string of the quote `quote` round the byte offset `offset`,
  in its row, with its two quotes. -/
  | quoted (quote : Quote) (offset : Nat)
  /-- Which excerpt of an excerpt text holds the byte offset `offset`, and
  where in its source ("Excerpt texts", in the rules of the port). Only a
  text answers it, and only an excerpt text. -/
  | locate (offset : Nat)
  /-- Each excerpt of an excerpt text, as it is placed: its range of the
  excerpt text and of its source ("Excerpt texts", in the rules of the
  port). A text and a snapshot of an excerpt text answer it. -/
  | excerpts

/-- The type of the answer to each question. It is an `abbrev` so that an
answer's type unfolds where an instance is looked for: with a `def`,
`(← text.rowCount) == 3` finds no `BEq`. -/
abbrev TextQuery.Answer : TextQuery → Type
  | .revision => Nat
  | .byteLength => Nat
  | .rowCount => Nat
  | .contents => String
  | .pointOf .. => Point
  | .offsetOf .. => Nat
  | .extents _ => Array Extent
  | .rowContent _ => String
  | .slice .. => String
  | .motion .. => Nat
  | .search .. => Searched
  | .matches .. => Matched
  | .unmatched .. => Option Nat
  | .quoted .. => Option Extent
  | .locate _ => Option Located
  | .excerpts => Array Excerpt.Placed

/-- Who made an edit: a number the editor chooses and the text store keeps
with the edit and never reads. What a number stands for is the editor's
table. -/
structure Origin where
  /-- The number. -/
  id : UInt64
  deriving DecidableEq, Repr

/-- The origin of an edit nobody is named for: what `TextId.insert` and
`TextId.delete` are recorded with. That 0 means this is the editor's
convention. -/
def Origin.unattributed : Origin :=
  ⟨0⟩

/-- The origin of the user's own edits: every edit the command loop makes
for an input event, and every move it makes in a buffer's history, carries
it. A command run by name chooses its own. That 1 means this is the
editor's convention, as 0 does for `unattributed`; the rest of the table of
origins is open (`docs/design/text-and-display.md`, "Origin"). -/
def Origin.user : Origin :=
  ⟨1⟩

/-- The origin of a reload from disk: the edit a reload of a buffer from its
file makes, which takes in the text another program wrote
(`Files.reloaded`, `packages/files/Files.lean`). That 2 means this is the editor's
convention, as 0 and 1 do. -/
def Origin.disk : Origin :=
  ⟨2⟩

/-- One step of a transaction's walk over a text, with its length in bytes. -/
inductive Change where
  /-- Keep the next `count` bytes. -/
  | retain (count : Nat)
  /-- Remove the next `count` bytes. -/
  | delete (count : Nat)
  /-- Put `text` in at this point. -/
  | insert (text : String)
  deriving DecidableEq, Repr

/-- Which side of text inserted at an anchor the anchor stays on. -/
inductive Bias where
  /-- The anchor stays before the inserted text. -/
  | before
  /-- The anchor goes after the inserted text. -/
  | after
  deriving DecidableEq, Repr

/-- A position in a text that moves with every edit: an offset and a bias. -/
structure Anchor where
  /-- Where the anchor is: a byte offset. -/
  offset : Nat
  /-- Which side of text inserted at the anchor it stays on. -/
  bias : Bias
  deriving DecidableEq, Repr

/-- Something a text holds and moves with every edit it accepts. -/
inductive Marker where
  /-- One position, moved by its bias. -/
  | anchor (anchor : Anchor)
  /-- A selection. Read back, it is in the form the store keeps one in. -/
  | selection (selection : Selection)
  deriving DecidableEq, Repr

/-- The name of a marker a text holds. It is plain data, and it belongs to
the text that gave it out: it names that text, and every other text refuses
it. -/
structure MarkerId where
  /-- The text that gave the id out, and holds the marker. -/
  text : TextId
  /-- Which marker: the text's number for it. Each text numbers its own
  markers, so the number alone does not say whose it is. -/
  index : Nat
  deriving DecidableEq, Repr

/-- The number `text` knows the marker `id` by; `none` when another text
gave the id out, so that it names no marker of `text`. This is the port's
rule that a marker id belongs to its text, and the model and the real
binding both look a marker up through it. -/
def MarkerId.numberIn? (id : MarkerId) (text : TextId) : Option Nat :=
  if id.text = text then some id.index else none

/-- A transaction: the changes to make to a text, and optionally the
selection before them and the selection after them. It is plain data, built
by a command and applied by one request. -/
structure Transaction where
  /-- The changes, which walk the text from its start to its end. -/
  changes : Array Change
  /-- The selection in the text before the changes. -/
  before : Option Selection := none
  /-- The selection in the text after the changes. -/
  after : Option Selection := none
  deriving DecidableEq, Repr

/-- The transaction for a text of `length` bytes that replaces its bytes from
`start` up to, not including, `stop` with `s` and keeps the rest. It is what
`TextId.insert` and `TextId.delete` do, for a range in order within the
text. -/
def Transaction.replacing (length start stop : Nat) (s : String) : Transaction where
  changes := #[.retain start, .insert s, .delete (stop - start), .retain (length - stop)]

/-- The ranges `changes` change, in the text before them, in order: one range
for each stretch of deletes and inserts between two retains, an insert's
empty. Changes that do nothing are passed over, so they neither start a range
nor end one. It is what an edit of a text reaches, which the command
dispatcher asks of an excerpt text before it makes the edit
(`Editor/Command/Dispatch.lean`). -/
def Change.ranges (changes : Array Change) : Array (Nat × Nat) :=
  (changes.foldl step (#[], 0, false)).1
where
  /-- One change more: the ranges so far, how far into the text before the
  walk is, and whether the last range is still being added to. -/
  step : Array (Nat × Nat) × Nat × Bool → Change → Array (Nat × Nat) × Nat × Bool
    | (ranges, offset, inRun), .retain count => (ranges, offset + count, inRun && count == 0)
    | (ranges, offset, inRun), .delete count => grow ranges offset inRun count (count != 0)
    | (ranges, offset, inRun), .insert text => grow ranges offset inRun 0 !text.isEmpty
  /-- The ranges with `length` more bytes of the text before changed at
  `offset`, when `changes` says the change changes anything. -/
  grow (ranges : Array (Nat × Nat)) (offset : Nat) (inRun : Bool) (length : Nat) (changes : Bool) :
    Array (Nat × Nat) × Nat × Bool :=
    if !changes then (ranges, offset, inRun)
    else
      match inRun, ranges.back? with
      | true, some (start, _) => (ranges.pop.push (start, offset + length), offset + length, true)
      | _, _ => (ranges.push (offset, offset + length), offset + length, true)

/-- What applying the inverse of a run of revisions did
(`TextId.applyInverse`). -/
structure Inverted where
  /-- The revision the inverse produced. -/
  revision : Nat
  /-- The selection in force before the run: the selection before that the
  run's first transaction carried, in the form the store keeps one in. It is
  a selection of the text as the inverse left it. `none` when that
  transaction carried none. -/
  selection : Option Selection
  deriving DecidableEq, Repr

/-- A range of one text: its byte offsets, and their points with the columns
in bytes. -/
structure Span where
  /-- The offset the range starts at. -/
  start : Nat
  /-- The offset the range stops at, not included. -/
  stop : Nat
  /-- The point of `start`. -/
  startPoint : Point
  /-- The point of `stop`. -/
  stopPoint : Point
  deriving DecidableEq, Repr

/-- One changed range: the bytes of `old`, a range of the text before, were
replaced by the bytes of `new`, a range of the text after. An insertion has
an empty `old` and a deletion an empty `new`. It carries no text. -/
structure Edit where
  /-- The range that was replaced, in the text before. -/
  old : Span
  /-- The range that replaced it, in the text after. -/
  new : Span
  deriving DecidableEq, Repr

/-- What changed in a text between two of its revisions, as one set of edits
in order, no two of which overlap or touch. -/
structure Patch where
  /-- The revision the patch starts from: the old spans are ranges of the
  text then. -/
  since : Nat
  /-- The revision the patch reaches, which is the text's when it was asked:
  the new spans are ranges of the text then. -/
  revision : Nat
  /-- What changed. -/
  edits : Array Edit
  deriving DecidableEq, Repr

/-- Who wrote a piece of a text. -/
inductive Author where
  /-- The edit that produced `revision`, made by `origin`, inserted the
  bytes. -/
  | entry (revision : Nat) (origin : Origin)
  /-- The bytes were already in the text at `revision`, which is as far back
  as its log reaches: 0, the text as it was made, until some of the log is
  forgotten. -/
  | earlier (revision : Nat)
  deriving DecidableEq, Repr

/-- One piece of a traced range: the bytes of the text as it is now from
`start` up to, not including, `stop`, and who wrote them. -/
structure Attribution where
  /-- The offset the piece starts at. -/
  start : Nat
  /-- The offset the piece stops at, not included. -/
  stop : Nat
  /-- Who wrote its bytes. -/
  author : Author
  deriving DecidableEq, Repr

/-- A question about a text's edit log. A new question is a constructor here,
not a request. It is not a `TextQuery`: a snapshot answers every one of
those, and a snapshot has no log. -/
inductive LogQuery where
  /-- What changed since `revision`, as one patch. -/
  | since (revision : Nat)
  /-- Who wrote the bytes from `start` up to, not including, `stop`. -/
  | trace (start stop : Nat)

/-- The type of the answer to each question about a log. It is an `abbrev`
for the reason `TextQuery.Answer` is. -/
abbrev LogQuery.Answer : LogQuery → Type
  | .since _ => Patch
  | .trace .. => Array Attribution

/-- What a command may ask of the text store. -/
inductive TextRequest where
  /-- Make a new text holding `initial`. -/
  | create (initial : String)
  /-- Insert `s` into `text` at the byte offset `offset`. -/
  | insert (text : TextId) (offset : Nat) (s : String)
  /-- Delete the bytes of `text` from `start` up to, not including, `stop`. -/
  | delete (text : TextId) (start stop : Nat)
  /-- Read the whole of `text`. -/
  | read (text : TextId)
  /-- Take a snapshot of `text` as it is now. -/
  | snapshot (text : TextId)
  /-- Ask `query` of `source`. -/
  | ask (source : TextSource) (query : TextQuery)
  /-- Give `source` up: its id is refused from then on. -/
  | release (source : TextSource)
  /-- Apply `transaction` to `text`, with `origin` as who made the edit. -/
  | apply (text : TextId) (transaction : Transaction) (origin : Origin)
  /-- Ask `query` of the edit log of `text`. -/
  | log (text : TextId) (query : LogQuery)
  /-- Forget the edit log of `text` up to `revision`. -/
  | forget (text : TextId) (revision : Nat)
  /-- Have `text` hold `marker`. -/
  | mark (text : TextId) (marker : Marker)
  /-- Read the marker `id` of `text`, where it is now. -/
  | marker (text : TextId) (id : MarkerId)
  /-- Put `marker` in place of the marker `id` of `text`. -/
  | place (text : TextId) (id : MarkerId) (marker : Marker)
  /-- Give up the marker `id` of `text`. -/
  | unmark (text : TextId) (id : MarkerId)
  /-- Apply to `text` the inverse of its run of revisions from `first` to
  `last`, with `origin` as who made the edit. -/
  | applyInverse (text : TextId) (first last : Nat) (origin : Origin)
  /-- Drop the inverses `text` keeps for its revisions from `first` to
  `last`. -/
  | dropInverses (text : TextId) (first last : Nat)
  /-- Make a new text holding what `source` holds. -/
  | copy (source : TextSource)
  /-- Take the snapshot `snapshot`, which a job held and this run was
  handed, into the store. -/
  | adopt (snapshot : JobSnapshotId)
  /-- Apply the edit script `script` to `text` as one transaction, taking what
  it puts in from `source`, with `origin` as who made the edit, unless the
  text has moved past the revision `base`. -/
  |
  applyScript (text : TextId) (base : Nat) (source : TextSource) (script : Diff.Script)
    (origin : Origin)
  /-- Make a new excerpt text of `list`. -/
  | excerpts (list : Array Excerpt)
  /-- Replace the list of the excerpt text `text` with `list`. -/
  | setExcerpts (text : TextId) (list : Array Excerpt)

/-- The type of the reply to each request: the new text's id for `create`,
and for the others a refusal or the result. -/
def TextRequest.Reply : TextRequest → Type
  | .create _ => TextId
  | .insert .. => Except TextError Unit
  | .delete .. => Except TextError Unit
  | .read _ => Except TextError String
  | .snapshot _ => Except TextError SnapshotId
  | .ask _ query => Except TextError query.Answer
  | .release _ => Except TextError Unit
  | .apply .. => Except TextError Nat
  | .log _ query => Except TextError query.Answer
  | .forget .. => Except TextError Unit
  | .mark .. => Except TextError MarkerId
  | .marker .. => Except TextError Marker
  | .place .. => Except TextError Unit
  | .unmark .. => Except TextError Unit
  | .applyInverse .. => Except TextError Inverted
  | .dropInverses .. => Except TextError Unit
  | .copy _ => Except TextError TextId
  | .adopt _ => Except TextError SnapshotId
  | .applyScript .. => Except TextError Nat
  | .excerpts _ => Except TextError TextId
  | .setExcerpts .. => Except TextError Unit

/-- The text port: `TextRequest` and the reply to each request. -/
abbrev textPort : Port :=
  { Request := TextRequest, Reply := TextRequest.Reply }

/-- A program over the text port that may be refused with a `TextError`. It
cannot block: it holds no `IO`, and the port has no request that waits. -/
abbrev TextM :=
  ExceptT TextError (Program textPort)

/-- Makes a new text holding `initial` and returns its id. -/
def createText (initial : String) : TextM TextId :=
  ExceptT.lift (Program.request (port := textPort) (.create initial))

/-- Inserts `s` into `text` at the byte offset `offset`. Refused with
`badRange` unless `offset` is a character boundary within the text. -/
def TextId.insert (text : TextId) (offset : Nat) (s : String) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.insert text offset s))

/-- Deletes the bytes of `text` from `start` up to, not including, `stop`.
Refused with `badRange` unless both are character boundaries within the text
and `start ≤ stop`. -/
def TextId.delete (text : TextId) (start stop : Nat) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.delete text start stop))

/-- The whole of `text`. -/
def TextId.read (text : TextId) : TextM String :=
  ExceptT.mk (Program.request (port := textPort) (.read text))

/-- Takes a snapshot of `text` as it is now and returns its id. Later edits
to the text do not change what the snapshot holds. -/
def TextId.snapshot (text : TextId) : TextM SnapshotId :=
  ExceptT.mk (Program.request (port := textPort) (.snapshot text))

/-- The answer of `source` to `query`. The operations below ask each question
by name, of a text or of a snapshot. -/
def TextSource.ask (source : TextSource) (query : TextQuery) : TextM query.Answer :=
  ExceptT.mk (Program.request (port := textPort) (.ask source query))

/-- Gives `source` up. Its id is refused from then on. -/
def TextSource.release (source : TextSource) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.release source))

/-- Applies `transaction` to `text`, with `origin` as who made the edit, and
returns the revision it produced: one more than before, however many changes
it has.

Refused, changing nothing, with `badSelection` when a selection is none,
with `badChange` when the changes do not fit the text, and with
`badSelection` when an end of the selection before is not a position of the
text before, or one of the selection after is not a position of the text
after. That is the order the refusals are looked for in. -/
def TextId.apply (text : TextId) (transaction : Transaction) (origin : Origin := .unattributed) :
    TextM Nat :=
  ExceptT.mk (Program.request (port := textPort) (.apply text transaction origin))

/-- The answer of the edit log of `text` to `query`. The operations below ask
each question by name. -/
def TextId.askLog (text : TextId) (query : LogQuery) : TextM query.Answer :=
  ExceptT.mk (Program.request (port := textPort) (.log text query))

/-- What changed in `text` since `revision`, as one patch, however many edits
were made since. Empty when `revision` is the text's revision now.

Refused with `unknownRevision` for a revision the text has not reached, and
with `forgotten` for one before where its log starts.

A consumer that follows a text keeps the `revision` of the last patch it got
and asks again from there. -/
def TextId.changesSince (text : TextId) (revision : Nat) : TextM Patch :=
  text.askLog (.since revision)

/-- Who wrote the bytes of `text` from `start` up to, not including, `stop`:
the range cut into pieces, in order, each with its author. Empty for an empty
range. Refused with `badRange` unless both offsets are positions and
`start ≤ stop`. -/
def TextId.trace (text : TextId) (start stop : Nat) : TextM (Array Attribution) :=
  text.askLog (.trace start stop)

/-- Forgets the edit log of `text` up to `revision`: the log starts there
from then on. The text and its revision are untouched. A revision at or
before where the log starts already changes nothing. Refused with
`unknownRevision` for a revision the text has not reached. -/
def TextId.forget (text : TextId) (revision : Nat) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.forget text revision))

/-- Has `text` hold `marker`, and returns the id it is read back by. From
then on every edit the text accepts moves it, until it is given up.

Refused, holding nothing, with `badSelection` for a selection that is none
or has an end that is not a position of the text, and with `badPosition`
for an anchor whose offset is not one. -/
def TextId.mark (text : TextId) (marker : Marker) : TextM MarkerId :=
  ExceptT.mk (Program.request (port := textPort) (.mark text marker))

/-- The marker `id` of `text`, where it is in the text as it is now. A
selection comes back in the form the store keeps one in. Refused with
`noSuchMarker` for an id the text holds no marker for. -/
def TextId.marker (text : TextId) (id : MarkerId) : TextM Marker :=
  ExceptT.mk (Program.request (port := textPort) (.marker text id))

/-- Puts `marker` in place of the marker `id` of `text`, which keeps its id:
the marker is somewhere else, or of the other kind.

Refused, changing nothing, with `badSelection` for a selection that is none,
with `noSuchMarker` for an id the text holds no marker for, and then as
`TextId.mark` refuses a marker. That is the order the refusals are looked
for in. -/
def TextId.place (text : TextId) (id : MarkerId) (marker : Marker) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.place text id marker))

/-- Gives up the marker `id` of `text`. The id is refused from then on.
Refused with `noSuchMarker` for an id the text holds no marker for. -/
def TextId.unmark (text : TextId) (id : MarkerId) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.unmark text id))

/-- Applies to `text` the inverse of its run of revisions from `first` to
`last`, both included, as one edit, with `origin` as who made it: the text
reads again what it read before the edit that produced `first`. Returns the
revision the inverse produced, one more than before, and the selection in
force before the run, to place: the selection before that the run's first
transaction carried, or none.

The inverse of the revision this returns takes it back: a redo is the inverse
of an undo.

Refused, changing nothing, with `unknownRevision` for a run that names a
revision the text has not reached, with `noInverse` for a run the text keeps
no inverse for (it starts at revision 0, its first revision is after its
last, or one of its inverses was dropped), and with `notInState` when the
text is not in the state the run ended in. That is the order the refusals
are looked for in. -/
def TextId.applyInverse (text : TextId) (first last : Nat) (origin : Origin := .unattributed) :
    TextM Inverted :=
  ExceptT.mk (Program.request (port := textPort) (.applyInverse text first last origin))

/-- Drops the inverses `text` keeps for its revisions from `first` to `last`,
both included. From then on the inverse of a run that names one of them is
refused with `noInverse`. The text, its revision and its edit log are
untouched. A revision with no inverse kept is passed over, and a run whose
first revision is after its last drops nothing. Refused with
`unknownRevision` for a `last` the text has not reached. -/
def TextId.dropInverses (text : TextId) (first last : Nat) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.dropInverses text first last))

/-- Makes a new text holding what `source` holds and returns its id: a text
of its own, at revision 0, with an empty edit log, no markers and no kept
inverses, whatever the source's revision and whatever its text holds of
those. An edit to either leaves the other as it was, and the new text
outlives the release of its source. Refused, making no text, with
`noSuchText` or `noSuchSnapshot` for a source that names nothing. -/
def TextSource.copy (source : TextSource) : TextM TextId :=
  ExceptT.mk (Program.request (port := textPort) (.copy source))

/-- A new text holding what `text` holds now (`TextSource.copy`). -/
def TextId.copy (text : TextId) : TextM TextId :=
  (TextSource.text text).copy

/-- A new text holding what `snapshot` holds (`TextSource.copy`). -/
def SnapshotId.copy (snapshot : SnapshotId) : TextM TextId :=
  (TextSource.snapshot snapshot).copy

/-- Takes the snapshot `snapshot`, which a job held and this command's run
was handed, into the store, and returns the id it has there: the store's
next, like one `TextId.snapshot` took. From then on it is a snapshot like
any other, and the store's until a command releases it. Adopting does not
use the job's id up: adopted again it gives another id.

Refused with `noSuchSnapshot`, taking nothing in, for an id this run was not
handed: one no job was given, another job's, or any id in a command that is
not a job's. -/
def JobSnapshotId.adopt (snapshot : JobSnapshotId) : TextM SnapshotId :=
  ExceptT.mk (Program.request (port := textPort) (.adopt snapshot))

/-- Applies the edit script `script` to `text` as one transaction with no
selection, taking what it puts in from `source`, with `origin` as who made
the edit, and returns the revision it produced: what applying a transaction
does, the markers moved through its changed ranges by bias and one entry of
the log ("Applying an edit script", in the rules of the port).

Refused, changing nothing, in this order: with `noSuchText`; with `moved`
when the text's revision is not `base`; with the source's own refusal; and
with `badChange` when the steps do not walk the whole of the text and of the
source, at positions of both. -/
def TextId.applyScript (text : TextId) (base : Nat) (source : TextSource) (script : Diff.Script)
    (origin : Origin) : TextM Nat :=
  ExceptT.mk (Program.request (port := textPort) (.applyScript text base source script origin))

/-- Makes a new excerpt text of `list` and returns its id: a text that reads,
as one text, the ranges of `list` joined by one line feed, and follows its
sources ("Excerpt texts", in the rules of the port). It takes the next id, as
`createText` does.

Refused, making no text, in this order: with `noSuchText` when a source names
no text; with `excerpted` when a source is an excerpt text; and with
`badRange` when a range is not two positions of its source in order. -/
def createExcerpts (list : Array Excerpt) : TextM TextId :=
  ExceptT.mk (Program.request (port := textPort) (.excerpts list))

/-- Which excerpt of the excerpt text `text` holds the position `offset`, its
source, and the offset in the source as the source is now; `none` for an
empty list. An excerpt holds both its ends. The excerpt text is caught up
first.

Refused with `noSuchText`; with `notExcerpted` for a plain text; and with
`badPosition` when `offset` is not a position of the text. -/
def TextId.locate (text : TextId) (offset : Nat) : TextM (Option Located) :=
  (TextSource.text text).ask (.locate offset)

/-- Each excerpt of the excerpt text `text`, as it is placed after the
catch-up: its range of the text and of its source, in list order.

Refused with `noSuchText`, and with `notExcerpted` for a plain text. -/
def TextId.excerpts (text : TextId) : TextM (Array Excerpt.Placed) :=
  (TextSource.text text).ask .excerpts

/-- Each excerpt of the excerpt text `snapshot` was taken of, as it was
placed when the snapshot was taken.

Refused with `noSuchSnapshot`, and with `notExcerpted` for a snapshot of a
plain text. -/
def SnapshotId.excerpts (snapshot : SnapshotId) : TextM (Array Excerpt.Placed) :=
  (TextSource.snapshot snapshot).ask .excerpts

/-- Replaces the list of the excerpt text `text` with `list`: one revision
more, after the excerpt text has caught up with its sources, and the text
reads the new ranges joined by one line feed.

Refused, changing nothing, in this order: with `noSuchText`; with
`notExcerpted` when `text` is not an excerpt text; and then as
`createExcerpts` refuses a list. -/
def TextId.setExcerpts (text : TextId) (list : Array Excerpt) : TextM Unit :=
  ExceptT.mk (Program.request (port := textPort) (.setExcerpts text list))

/-- A new text holding what the job's snapshot `snapshot` holds: how a file a
job loaded becomes a text. It adopts the snapshot, copies it, and releases
what it adopted, so the store gains the text and no snapshot. Refused as
`JobSnapshotId.adopt` is. -/
def JobSnapshotId.toText (snapshot : JobSnapshotId) : TextM TextId := do
  let adopted ← snapshot.adopt
  let text ← adopted.copy
  (TextSource.snapshot adopted).release
  return text

/-- The revision of `text`: how many edits it has accepted. -/
def TextId.revision (text : TextId) : TextM Nat :=
  (TextSource.text text).ask .revision

/-- The length of `text` in bytes. -/
def TextId.byteLength (text : TextId) : TextM Nat :=
  (TextSource.text text).ask .byteLength

/-- How many rows `text` has: one more than its line feeds. -/
def TextId.rowCount (text : TextId) : TextM Nat :=
  (TextSource.text text).ask .rowCount

/-- The point of the byte offset `offset` of `text`, with its column in
`unit`. Refused with `badPosition` unless `offset` is a position. -/
def TextId.pointOf (text : TextId) (offset : Nat) (unit : ColumnUnit := .bytes) : TextM Point :=
  (TextSource.text text).ask (.pointOf unit offset)

/-- The byte offset of `point` in `text`, where the point's column is in
`unit`. Refused with `badPosition` unless `point` names a position. -/
def TextId.offsetOf (text : TextId) (point : Point) (unit : ColumnUnit := .bytes) : TextM Nat :=
  (TextSource.text text).ask (.offsetOf unit point)

/-- The ranges of bytes `selection` covers in `text`, by its shape: sorted,
with those that overlap made one. Refused with `badSelection` for a
selection that is none or has an end that is not a position. -/
def TextId.extents (text : TextId) (selection : Selection) : TextM (Array Extent) :=
  (TextSource.text text).ask (.extents selection)

/-- The content of the row `row` of `text`: the row without its line break.
It reads that row and no more of the text. Refused with `badPosition` for a
row the text does not have. -/
def TextId.rowContent (text : TextId) (row : Nat) : TextM String :=
  (TextSource.text text).ask (.rowContent row)

/-- The text of `text` from the byte offset `start` up to, not including,
`stop`. It reads that range and no more of the text. Refused with `badRange`
unless both offsets are positions and `start ≤ stop`. -/
def TextId.slice (text : TextId) (start stop : Nat) : TextM String :=
  (TextSource.text text).ask (.slice start stop)

/-- Where `motion` leads from the byte offset `offset` of `text`: a position
of the text. Refused with `badPosition` unless `offset` is a position,
whichever motion it is. -/
def TextId.motion (text : TextId) (motion : Motion) (offset : Nat) : TextM Nat :=
  (TextSource.text text).ask (.motion motion offset)

/-- Whole lines of a text, as offsets, and the text they hold
(`TextId.wholeLines`; "Whole lines", in the module docs). -/
structure WholeLines where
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
  /-- The lines' text as a line-wise entry holds it: from `start` up to
  `stop`, and then the line ending given when the last line has no line
  break. -/
  taken : String
  deriving Repr

/-- The whole lines of `text` from the row `first` through the row `last`,
`ending` being the line ending its buffer writes ("Whole lines", in the
module docs). Refused with `badPosition` for a row the text does not
have. -/
def TextId.wholeLines (text : TextId) (first last : Nat) (ending : String) : TextM WholeLines := do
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
      taken := (← text.slice start stop) ++ if bare then ending else "" }

/-- The match of `pattern` in `text` a search from `offset` answers, or from
outside the text when it is `none`, forward when `forward` and back
otherwise, by a match's end when `byEnd`, with `case` ("Search", in the
rules of the port). Refused with `badPosition` unless `offset` is none or a
position. -/
def TextId.search (text : TextId) (pattern : String) (forward : Bool) (offset : Option Nat)
    (case : SearchCase := {}) (byEnd := false) : TextM Searched :=
  (TextSource.text text).ask (.search pattern case forward offset byEnd)

/-- The matches of `pattern` in `text` that start from `start` up to, not
including, `stop`, with `case`. Refused with `badRange` unless both are
positions and `start` is not after `stop`. -/
def TextId.matches (text : TextId) (pattern : String) (start stop : Nat) (case : SearchCase := {}) :
    TextM Matched :=
  (TextSource.text text).ask (.matches pattern case start stop)

/-- The bracket of the kind `bracket` that the walk from `offset` of `text`
leaves unbalanced: an opening one when `opening`, strictly after `offset`
when `forward` and before it otherwise, counting only the brackets whose
escapedness is `escaped`, and passing over those Vim guesses are quoted
when `skipQuoted` ("Pairs", in the rules of the port); `none` when there is
no such bracket. Refused with `badPosition` unless `offset` is a
position. -/
def TextId.unmatched (text : TextId) (bracket : Bracket) (opening forward escaped skipQuoted : Bool)
    (offset : Nat) : TextM (Option Nat) :=
  (TextSource.text text).ask (.unmatched bracket opening forward escaped skipQuoted offset)

/-- The quoted string of `quote` round `offset` of `text`, in its row, from
its opening quote's start to its closing quote's end ("Pairs", in the rules
of the port); `none` when a quote is missing. Refused with `badPosition`
unless `offset` is a position. -/
def TextId.quoted (text : TextId) (quote : Quote) (offset : Nat) : TextM (Option Extent) :=
  (TextSource.text text).ask (.quoted quote offset)

/-- Gives `text` up. Its id is refused from then on; its snapshots still
read. -/
def TextId.release (text : TextId) : TextM Unit :=
  (TextSource.text text).release

/-- The whole of the text `snapshot` holds. -/
def SnapshotId.read (snapshot : SnapshotId) : TextM String :=
  (TextSource.snapshot snapshot).ask .contents

/-- The revision its text had when `snapshot` was taken. -/
def SnapshotId.revision (snapshot : SnapshotId) : TextM Nat :=
  (TextSource.snapshot snapshot).ask .revision

/-- The length in bytes of the text `snapshot` holds. -/
def SnapshotId.byteLength (snapshot : SnapshotId) : TextM Nat :=
  (TextSource.snapshot snapshot).ask .byteLength

/-- How many rows the text `snapshot` holds has. -/
def SnapshotId.rowCount (snapshot : SnapshotId) : TextM Nat :=
  (TextSource.snapshot snapshot).ask .rowCount

/-- The point of the byte offset `offset` of the text `snapshot` holds, with
its column in `unit`. Refused with `badPosition` unless `offset` is a
position. -/
def SnapshotId.pointOf (snapshot : SnapshotId) (offset : Nat) (unit : ColumnUnit := .bytes) :
    TextM Point :=
  (TextSource.snapshot snapshot).ask (.pointOf unit offset)

/-- The byte offset of `point` in the text `snapshot` holds, where the
point's column is in `unit`. Refused with `badPosition` unless `point` names
a position. -/
def SnapshotId.offsetOf (snapshot : SnapshotId) (point : Point) (unit : ColumnUnit := .bytes) :
    TextM Nat :=
  (TextSource.snapshot snapshot).ask (.offsetOf unit point)

/-- The ranges of bytes `selection` covers in the text `snapshot` holds, by
its shape: sorted, with those that overlap made one. Refused with
`badSelection` for a selection that is none or has an end that is not a
position. -/
def SnapshotId.extents (snapshot : SnapshotId) (selection : Selection) : TextM (Array Extent) :=
  (TextSource.snapshot snapshot).ask (.extents selection)

/-- The content of the row `row` of the text `snapshot` holds: the row
without its line break. Refused with `badPosition` for a row the text does
not have. -/
def SnapshotId.rowContent (snapshot : SnapshotId) (row : Nat) : TextM String :=
  (TextSource.snapshot snapshot).ask (.rowContent row)

/-- How many lines the text of `source` has: its rows, but for the empty
last row after a last line feed (the rules of the port). The empty text is
one line. -/
def TextSource.lineCount (source : TextSource) : TextM Nat := do
  let rows ← source.ask .rowCount
  if rows > 1 && (← source.ask (.rowContent (rows - 1))).isEmpty then
    return rows - 1
  return rows

/-- How many lines `text` has (`TextSource.lineCount`). -/
def TextId.lineCount (text : TextId) : TextM Nat :=
  (TextSource.text text).lineCount

/-- How many lines the text `snapshot` holds has (`TextSource.lineCount`). -/
def SnapshotId.lineCount (snapshot : SnapshotId) : TextM Nat :=
  (TextSource.snapshot snapshot).lineCount

/-- The text `snapshot` holds from the byte offset `start` up to, not
including, `stop`. Refused with `badRange` unless both offsets are positions
and `start ≤ stop`. -/
def SnapshotId.slice (snapshot : SnapshotId) (start stop : Nat) : TextM String :=
  (TextSource.snapshot snapshot).ask (.slice start stop)

/-- Where `motion` leads from the byte offset `offset` of the text
`snapshot` holds: a position of that text. Refused with `badPosition` unless
`offset` is a position, whichever motion it is. -/
def SnapshotId.motion (snapshot : SnapshotId) (motion : Motion) (offset : Nat) : TextM Nat :=
  (TextSource.snapshot snapshot).ask (.motion motion offset)

/-- The match of `pattern` in the text `snapshot` holds a search from
`offset` answers, as `TextId.search`. -/
def SnapshotId.search (snapshot : SnapshotId) (pattern : String) (forward : Bool)
    (offset : Option Nat) (case : SearchCase := {}) (byEnd := false) : TextM Searched :=
  (TextSource.snapshot snapshot).ask (.search pattern case forward offset byEnd)

/-- The matches of `pattern` in the text `snapshot` holds that start from
`start` up to, not including, `stop`, as `TextId.matches`. -/
def SnapshotId.matches (snapshot : SnapshotId) (pattern : String) (start stop : Nat)
    (case : SearchCase := {}) : TextM Matched :=
  (TextSource.snapshot snapshot).ask (.matches pattern case start stop)

/-- The bracket the walk from `offset` of the text `snapshot` holds leaves
unbalanced, as `TextId.unmatched`. -/
def SnapshotId.unmatched (snapshot : SnapshotId) (bracket : Bracket)
    (opening forward escaped skipQuoted : Bool) (offset : Nat) : TextM (Option Nat) :=
  (TextSource.snapshot snapshot).ask (.unmatched bracket opening forward escaped skipQuoted offset)

/-- The quoted string of `quote` round `offset` of the text `snapshot`
holds, as `TextId.quoted`. -/
def SnapshotId.quoted (snapshot : SnapshotId) (quote : Quote) (offset : Nat) :
    TextM (Option Extent) :=
  (TextSource.snapshot snapshot).ask (.quoted quote offset)

/-- Gives `snapshot` up. Its id is refused from then on. -/
def SnapshotId.release (snapshot : SnapshotId) : TextM Unit :=
  (TextSource.snapshot snapshot).release

end Editor
