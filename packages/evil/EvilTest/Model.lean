import EvilTest.Check
import EvilTest.Evil
import EvilTest.Evil.Boundaries
import EvilTest.Evil.Characters
import EvilTest.Evil.Clipboard
import EvilTest.Evil.Compiled
import EvilTest.Evil.Fill
import EvilTest.Evil.Jumps
import EvilTest.Evil.Marks
import EvilTest.Evil.Motions
import EvilTest.Evil.Numbers
import EvilTest.Evil.Objects
import EvilTest.Evil.Operators
import EvilTest.Evil.Pointer
import EvilTest.Evil.Registers
import EvilTest.Evil.Repeat
import EvilTest.Evil.Replace
import EvilTest.Evil.Scroll
import EvilTest.Evil.SearchCommand
import EvilTest.Evil.SearchHighlight
import EvilTest.Evil.SearchOptions
import EvilTest.Evil.TreeObjects
import EvilTest.Evil.Undo
import EvilTest.Evil.XmlTags
import EvilTest.Vim
import EvilTest.Vim.Contract
import EvilTest.Vim.Default

/-!
# The test driver of the package `evil`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive, so
nothing it needs reaches the core's `rustlib` target, which the task shows
by running it with a `cargo` that fails first on the `PATH`. It only
imports the test modules and runs their checks.

Each test module mirrors the module it tests: the checks of `Evil.lean`
are in `EvilTest/Evil.lean`, those of `Evil/<X>.lean` in
`EvilTest/Evil/<X>.lean`, those of the scheme, `Evil/Vim.lean`, in
`EvilTest/Vim.lean`, and those of its defaults, `Evil/Vim/Default.lean`, in
`EvilTest/Vim/Default.lean`, with the scheme contract's run over both in
`EvilTest/Vim/Contract.lean`. They run on evil's test kit
(`EvilTest/Kit.lean`), the drivers of `EvilTest/Support/` and the core's
kit. They were the core's (`ModelTest.<name>`) while evil and the Vim
scheme were modules of the core, and moved here with their sentences as
they were, in the order the core ran them.

- `evilPackageChecks` (`EvilTest/Evil/Compiled.lean`): the `Package` value
  (`Evil/Compiled.lean`) held to the contract of the interface package
  `evil-api` (`EvilApiTest.contractChecks`): it registers `insert-newline`,
  `insert-tab`, `undo` and `redo`, the names completion at point and the
  Edit menu reach; with a check that the contract bites. It is this
  package's own, written when evil became a package.

The Vim scheme (`Evil/Vim.lean`) is checked as the core checks an input
scheme, with no model:

- `vimEditChecks`: what an edit compiles to, the layout of each kind of
  invocation, a command's with a character first, and what an edit says
  of itself;
- `vimRegistryChecks`: the registry of Vim states: looking a state up by
  its name, and registering one. A record holds keymaps and so has no
  equality: the checks compare records by their fields (`vimSeen`);
- `vimGrammarChecks`: the grammar: which keymaps a key is looked up in,
  and what a key sequence parses to and yields, a command that takes a
  character (`m`) among them, and what the scheme binds a key bound to a
  vocabulary motion to, which a registry's keymap gives the grammar as a
  move, a counted move, an operator's target, a move in visual state, and
  typed text in insert state; that a pointer press and a wheel begin
  afresh, whatever edit was begun; and a key bound to an operator and its
  target (`Bound.composed`), its count, register, last change and state;
- `vimStateChecks`: Vim states: which state a view is in, how one is
  entered, what the scheme reports of a view in a state, what the grammar
  reads of a state's record (typed text, typed text that overwrites, an
  operator over the selection), the last change and whether its replay
  overwrites, and a mode's keys under the Vim scheme: a key a mode
  tunes for it by its name runs the mode's command, over the state's
  binding of the key (`u` over undo), and is typed text in insert state,
  keys tuned for another scheme's name bind nothing, and `Mode.check`
  reads every state's keymaps; a key a mode fills a role on runs the mode's
  command in normal state, and in the visual states is the state's own
  key (`v j`, `V j` move), while a suffix under the localleader still runs
  there; and a command that takes a character
  awaiting it, and never the last change;
- `vimHintChecks`: what the Vim scheme lists as able to follow a keymap
  prefix (`Vim.State.continuations`): keys of both tiers, an active prefix
  over a state's binding, the pending keymaps while an operator waits, and
  nothing after a count, an operator, the register prefix or a command
  that takes a character alone;
- `vimKeyBindingChecks`: the key bindings the Vim scheme lists
  (`Vim.State.keyBindings`): the commands of the walk's tiers in the view's
  state, an active binding first with its description, and no part of
  speech, no command that takes a character by its key alone, no sequence
  that begins with a count digit, no mode's binding
  where typing is text and no binding an active prefix shadows;
- `vimDefaultChecks`: the default states and bindings
  (`Evil/Vim/Default.lean`), observed through the grammar:
  what each default key parses to, and what the scheme reports of the view
  after it. They restate no table and name no vocabulary or command name.
  The scheme lists the cursor face of each of its states, each is a cursor
  face of the face vocabulary, which every shipped theme is held to, and
  every face it reports, with each state's badge, is in that vocabulary.
  A primary press runs the command evil registers for it in each state but
  the minibuffer's, and an active binding of it runs in its place; the
  wheel's keys run evil's wheel commands in the same states, keeping each,
  and insert state's restart the last change. The scheme, and the one
  evil supplies, are named `EvilApi.schemeName`; beside a mode's tuned
  keys the default `g g`, `z t`, `j` and `k` keep their meaning, a role's
  `g r` and a tuned `g h` both complete, a tuned `?` runs the mode's
  command in place of the search prompt, and in visual-line state a tuned
  key yields what the mode's suffix for the same command yields. `D C Y S
  s X` complete what `d$ c$ yy cc cl dh` complete, with a count and a
  register, and `r` takes the character after it, as `m` does; `R` enters
  a state reported as `REPLACE` with an underline cursor, where typing
  overwrites, `<Backspace>` is its own and every other key insert state's;
  `z a`, `z o`, `z c`, `z R` and `z M` run the core's fold names in normal
  state alone, and reset after an operator's key;
- `vimDefaultFoldChecks`: the fold keys wired to the core's fold commands
  (`Folds.setup`) on a buffer with nested foldable ranges: `z a`, `z c`
  then `z o`, and `z M` then `z R` each change the folds, a count before
  `z c` is taken by the key sequence, and `z a` in visual state folds
  nothing; which range each acts on, the cursor and the messages are the
  core's (`ModelTest.foldOpenCloseChecks`);
- `vimDefaultHintChecks`: over every default state, every key the scheme
  lists after a keymap prefix is what `Vim.parse` and the walk make of it,
  and every chord of the defaults it leaves out walks to nothing;
- `vimContractChecks`: the scheme contract holds of the Vim scheme, over
  the registry written here and over the default states.

The grammar's checks run on a registry and keymaps written here
(`vimStates`), so that none of them names a default binding.

Evil (`Evil.lean`), what the Vim scheme's invocations run, is
checked on the editor's models. This is where Vim keys are pressed against
a text, under the Vim scheme that ships with the commands compiled code
registers for evil (`Evil/Compiled.lean`), on the loop's driver:

- `evilRestChecks`: where a cursor rests under each rule, from every
  position of a few small texts, on the text model alone;
- `evilBoundaryChecks`: Vim's sentence, paragraph and section boundaries
  (`Evil/Boundaries.lean`), which the motions `( ) { } [[ ]]` and the
  objects `is as ip ap` share, on the text model alone: what a blank row
  is, and where `findPar` and `findSent` lead, with counts and past the
  text;
- `evilXmlTagChecks`: the tag scanner of `it` and `at`
  (`Evil/XmlTags.lean`), on strings alone: what is a tag, a self-closing
  tag and no tag, how tags pair into elements, and which elements are
  round a cell;
- `evilMotionChecks`: each motion's key in a text with the cursor written
  into it as a bar (`evilKeys`, `evilRows`), with no count, a count of 1, a
  count inside the text and a count past it; the wanted column, by keys
  and by a command that calls the move command twice with one call; a
  sweep of every motion of the vocabulary from every position a cursor may
  rest at; that every default motion key has a motion of its name; and
  the motions that read their view (`screenMotionChecks`): `H`, `M` and
  `L` and `g j` and `g k` in views of a few rows, scrolled, with the scroll
  margin, over wrapped lines and a fold, and in a frame of no height; and
  `z j` and `z k` over open, nested and closed folds (`foldMotionChecks`),
  with counts, a closed fold one and nothing unfolded;
- `evilStateChecks`: `v`, `V` and `<Escape>`: the selection the scene
  shows, its shape and what it covers, and the scene's cursor and status
  field in each state; and, by the entering command called with a report
  written by hand (`evilEntered`), a state that keeps both ends entered
  from an exclusive selection, which no default key does: where the anchor
  rests, and that the head steps back;
- `evilInsertChecks`: `i a I A`, typed text and `<Escape>`; that an insert
  session is one step of the history, by an undo request; a key typed into
  a prompt; a committed text in normal state and inside a session; and
  the reserved invocation that presses keys, which runs `i` and `x` as
  pressing them does;
- `evilOperatorChecks`: the operators (`Evil/Operators.lean`). An
  operator's keys are pressed with a sentinel in the unnamed register
  (`evilEdited`), so a register left as it was is seen, and a row
  (`OperatorRow`, `operatorRows`) says the text, the cursor, the register
  and whether it is line-wise, whether the view is left in insert state,
  and whether the command gave up. `operatorTable` is every operator over
  every motion that takes no argument in five situations; beside it are the
  special cases, the calls of the operate command that give up, and that an
  operator is one step of the history. The rows of the case, shift and
  format operators, and of `!`, in the table, and in the find, search and object
  tables, are derived from `y`'s (`derivedFromYank`), which takes the same stretch.
  `operatorSweep` presses every default
  operator key with every default motion key from every resting position of
  a few texts, a motion that takes a character with one, and holds the
  unnamed register to the newest kill ring entry after each. `D C Y S s X` are
  held to `d$ c$ yy cc cl dh` by key, with a count and a register, and by
  rows of their own;
- `evilCharacterChecks`: `r` and `~` (`Evil/Characters.lean`), by the same
  rows: `r` and a character with and without a count, giving up on a line
  too short, a digit, `TAB` and a character of more than one byte named,
  `<Escape>` resetting and a register ignored; `~` with and without a
  count, stopped at the line's end, over what is no letter, and giving up
  on an empty line; and `invertCase`, `upcase` and `downcase`, ASCII
  letters only;
- `evilReplaceChecks`: `R` and replace state (`Evil/Replace.lean`), by
  key: the state and its badge, typed text overwriting a cell, one of
  several bytes whole, and appending at the line's end, never over a line
  break; `<Backspace>` giving back what was overwritten, deleting what was
  appended and only moving before the session's start and across a line
  break; the first original kept after an arrow key; `RET` overwriting
  nothing; a count before `R` ignored; and the store of what a session
  overwrote, its encoding and how an edit moves its cells;
- `evilFindChecks`: `f`, `t`, `F`, `T`, `;` and `,` (`Evil/Motions.lean`)
  as moves (`findRows`) and under each operator (`findOperatorRows`, which
  `findOperatorPairs` holds to the default tables), and the last find they
  keep;
- `evilSearchChecks`: the searches, `/`, `?`, `n`, `N`, `*` and `#`, as moves
  and under each operator (`searchOperatorRows`, held to the default
  tables), and how they fold case under `ignorecase` and `smartcase`
  (`searchCaseRows`), with offsets and `;` (`searchOffsetRows`), the text
  model answering the searches of literal patterns;
- `evilSearchHighlightChecks`: `:nohlsearch` and its spellings, `:hlsearch`,
  `:hlsearch!` and `search-highlight-mode`, and which searches show the
  matches again (`Evil/SearchHighlight.lean`);
- `evilSearchCommandChecks`: a search line read as Vim 9.1 reads it, its
  pattern to the closing separator past escapes and collections, its
  offset, junk after it, the parts after `;` and E386
  (`Evil/SearchCommand.lean`);
- `evilSearchOptionsChecks`: `:ignorecase`, `:smartcase` and their
  spellings and commands, chosen and toggled, and a search reading them
  when it runs (`Evil/SearchOptions.lean`);
- `evilContributedChecks`: motions a package written there contributes at
  the vocabulary's point and binds with `bindMotion`, typed under the Vim
  scheme that ships: alone, counted, wrapping with what it says in the
  echo area and failing with why, under operators by their reach, in
  visual state, as a jump that `C-o` comes back from, giving an operator
  up, repeated by `.`, one of a compiled name in place of evil's, and the
  order `withContributed` puts them in;
- `evilSelectionChecks`: the operators over a `v` and a `V` selection, by
  the same rows, the case operators' one-key forms `U`, `u` and `~` and the
  shift operators `>` and `<` among them, a count before one ignored,
  that the operator's key leaves one cursor, and that `v j y` and `V j y`
  yank in a read-only buffer whose mode fills `next-item` and
  `previous-item`, where `j` alone runs the mode's command;
- `evilObjectChecks`: the text objects (`Evil/Objects.lean`), by key: what
  each operator takes over each object and what each object selects in a
  visual state, against Vim 9.1's rows, `%` under an operator, the tables'
  completeness, and two sweeps;
- `evilRegisterChecks`: `x`, the registers a yank and a deletion set, the
  clipboard register on the clipboard model (`evilClipped`), and `p` and
  `P`, by the same rows; the ring labels (`Evil.Made`), Vim's numbering
  rule (`Evil.deletionMade`), and the numbered registers `"0`, `"1` to
  `"9` and `"-` read off the kill ring, pure and by key, the named
  registers `"a` to `"z` with `"A` to `"Z` appending (`Evil.appendRegister`,
  the labels `Evil.Made.forLetter` gives, Vim's E353 for an unset one),
  pure and by key, and a deletion that names no clipboard leaving the
  clipboard model as it was;
- `evilOpenChecks`: `o` and `O`, by the same rows, and their insert
  session;
- `evilIndentChecks`: `=` by key in a JSON language whose model tree
  answers the indents query (`indentDriver`): `gg=G` over a mangled text,
  `=af`, counts, `=j`, a visual selection, one undo step, `.` over another
  range, a config entry's tab unit, and the give-up with no syntax tree, no
  indents query, or a tree not delivered yet (`undeliveredDriver`); and the
  new lines `RET`, `o` and `O` start at their level, at the row's own indent
  while the tree is not delivered, and as before this phase with neither;
- `evilJoinChecks`: `J` and `gJ` by key (`operatorRows`): the space at the
  join and the indent dropped, `gJ` adding and removing no white space,
  counts, the give-up on the last line, a CRLF line break taken whole, the
  pure rule `Evil.joinSeparator`, and that every operator a normal-state key
  binds composed is in `Evil.operators`;
- `evilCaseChecks`: `gU`, `gu` and `g~` by key: over `iw`, motions and
  lines, the doubled forms `gUU`, `guu`, `g~~` and `gUgU`, `gugu`, `g~g~`,
  counts, a register ignored, a letter outside ASCII left, the empty text,
  the give-up on the last line, and CRLF line breaks kept;
- `evilShiftChecks`: `>` and `<` by key: `>>`, `<<` and `3>>` over three
  non-blank lines, a blank-only line emptied, evil's rounding to the unit,
  a tab measured to the next multiple of eight, motions and the brace
  objects, a register ignored, the give-up on the last line, a tab unit,
  and the pure rule `Evil.shiftedIndent` (a tab's columns are the core's
  `Indent.columnsOf`, pinned by `ModelTest`'s `indentEditChecks`);
- `evilFillChecks`: the pure rule the format operators refill lines by
  (`Evil.fill`, `Evil/Fill.lean`): lines filled greedily to the width, a
  paragraph's indent kept on every line with a tab measured to the next
  multiple of eight, paragraphs filled each on its own with the blank lines
  between them kept, a word wider than the width alone on its line, blanks
  collapsed, lines already filled, the empty list and blank lines unchanged;
- `evilFormatChecks`: `gq` and `gw` by key: a paragraph of long lines
  refilled to 79 columns over `2j`, `V j j` and the doubled forms with a
  count, `gq`'s cursor on the last refilled row's first non-blank and
  `gw`'s on the character it was on, on a blank row, on a blank of a row
  with words on that row, in the indent of a later paragraph's first row
  where it was, and in each other class of head position, `g w w` as `gw` over a word, the text
  width config gives through `EvilApi.textWidth` (`fillDriver`), a tab
  indent counted at the buffer's tab width (`gqap` under a language's), a join of
  short lines, a last line with no line feed, the empty text, a register
  ignored, the give-up on the last line, CRLF line breaks, mixed LF and CRLF
  rows each split at their own line break, and no step of
  the history when nothing changed;
- `evilFilterChecks`: `!` by key, on a driver with the kit's ex line and
  `shell-api`'s fake (`exHanded`): `!2j` opens the ex line holding `4,6!`
  with the text unchanged and the cursor at the first row's start, and
  `sort` accepted there hands the fake `shell-filter` lines 4 to 6 and
  `sort`; the ranges of `!!`, `3!!`, `Vj!` and `!k`; `<Escape>` leaving the
  text; `.` after it not repeating it; and `Evil.filterRange`;
- `evilNumberChecks`: `C-a` and `C-x` (`Evil/Numbers.lean`): the pure rule
  `Evil.addToNumber` over hand-written rows, one per class of head position
  (before, inside and at the end of a number, on its `-`, on the `x` of
  `0x`, after the only number), the sign, the width a leading zero keeps,
  hex's case, width and 64-bit wrap, and no number found; and that both
  leave the window with no wanted column, so a `j` after them starts from
  the column they left the cursor on;
- `evilUndoChecks`: `u` and `C-r` after one change of each kind
  (`undoRows`, `D C S s X`, `r`, `~`, `J`, `gJ`, `gU`, `g~~`, `>>`, `<<`,
  a visual `>`, `gq2j`, `gwgw` and a visual `gq` among them, and a replace session): the text and the
  cursor from before the change, and those the change left; that a replace
  session is one step; `u` at the root of a buffer a restore made, which
  says its history starts there; and, in an excerpt buffer
  (`evilExcerptDriver`, on the kit's `excerptRegistrations`), what `u` and
  `C-r` say of a step refused because a source moved or was removed
  (`Evil.sourceMovedSays`, `sourceRemovedSays`), and of nothing left to
  undo or redo after it. They are the phase's rule and are not compared with
  Vim, which leaves the cursor at the start of the changed text;
- `evilRepeatChecks`: `.` after a change of each kind (`repeatRows`, `D C
  S s X`, `r`, `~`, `gUiw`, `guu`, `>>`, `3>>`, `gqq` and `gwgw` among them, and `Y`, a yank, not repeated), a
  count before it, a change with an insert session and its typed and
  committed text, the editing keys of insert state in a session
  (`insertKeysRepeatRows`), a replace session replayed over the text, and
  what is not repeated;
- `evilJumpChecks`: `C-o`, `C-i` and `TAB` through the jumps that `gg`,
  `G`, the searches, `%` and `H`, `M` and `L` record (`Evil/Jumps.lean`), to the
  exact column, with a count, under an operator, as `:help jumplist`'s
  example scaled to eight lines, an entry following lines inserted above
  it, a failed search and the motions that are no jump recording nothing,
  `''`, `` ` ` ``, `C-o` and `C-i` after `/ ? n N * #` and the one place a
  search records, as Vim 9.1's, and a split's copy of the list moved
  through on its own;
- `evilMarkChecks`: `m`, `` ` `` and `'` (`Evil/Marks.lean`): a
  mark set and gone to, exactly and at its line's first non-blank, as a
  jump, under an operator, after an insert above it, the marks not set or
  not named, `''` back and forth, a jump that leaves the cursor in place
  keeping `''`, `m '` and ``m` ``, a mark motion run in a window
  that is not focused, and across buffers on the file model: a buffer's
  own marks, a global mark in another buffer, under an operator, in a
  closed buffer's file, reopened with one jump recorded, attached again to
  the reopened buffer's text so that an edit above it carries it, and
  dropped with a closed buffer that held no file; a mark erased when its
  line is deleted, on the last line too, a global mark kept on the line
  that takes its place, kept by a
  deletion of part of its line, kept on the first line of `3cc` and of a
  charwise delete across lines, kept on the first line of `cj` and `2cc`
  above an empty line, erased by `3dd` on every line, by `dd` on
  a text's only line and by `3cc` on the lines after the first, kept by
  `cc` on the only line and by a redo of its `dd`, put back by undo at its line and column,
  erased again by redo and put back again by undo, and put back step by
  step by a counted undo and redo (`markUndoRows`); and
  the recorded departures, one check each named for its task: a line's
  marks erased by the edit's shape, text typed at a mark, a
  global mark's column on a deleted line, the numbered marks, the change
  marks, the visual marks, the marks of the last change and insert, the
  mark of the last exit, the sentence and paragraph marks, `m` in the
  visual states, `:marks` and `:delmarks` on the ex line, `g'` and
  ``g` ``, `]'`, `['`, ``]` `` and ``[` ``, `:mark` and `:k`,
  `:lockmarks` and `:keepmarks` on the ex line, global marks
  kept in the session alone, a lowercase mark with its buffer closed, and
  `` ` ` `` after a jump into another buffer;
- `evilPointerChecks`: a primary press (`Evil/Pointer.lean`), fed as a
  window reports one at a cell of the published scene: where the cursor
  rests in normal state past a line's end, on an empty line and on the
  last line, that insert state keeps it after the line's last character
  and that dot after it replays only what was typed after the press, that
  it ends a visual and a visual-line selection in normal state, that it
  cancels an operator and a count, that it is no jump, no change and
  keeps no wanted column, that a press on a fold's placeholder lands on
  the fold's start and leaves it folded, and that the command run with no
  press gives up;
- `clipboardCommandChecks`: the Edit menu's Cut, Copy, Paste and Select
  All (`Evil/Clipboard.lean`), each by its chord and by its menu
  item (`clipRan`), in each Vim state, on the clipboard model; and evil
  registers the four under the core's names (`Editor/Clipboard.lean`);
- `evilScrollChecks`: the scroll commands (`Evil/Scroll.lean`) by key, in
  frames a few rows tall, and the scroll margin after every motion of the
  vocabulary: keys are pressed, and what the next scene shows of a view is
  asked of the driver's models (the core kit's `viewSeen`,
  `Editor/Test/Views.lean`); the scroll commands over the header blocks
  of an excerpt buffer; and the wheel's commands, fed as a window reports
  a wheel (`evilWheeled`): the anchor by three rows a notch, the cursor
  pulled inside the margin and rested by the state's rule, nothing at the
  text's start and end, giving up when run by name, the restart in insert
  state, the wanted column, and the interrupt's rollback; `C-e` and `C-y`,
  which share the wheel's rule; and `z RET`, `z .` and `z -`, which put
  the cursor on its line's first non-blank first;
- `treeObjectRuleChecks`: the syntax tree's text-object rule
  (`Evil.TreeObjects.choose`, `Evil/TreeObjects.lean`), pure, over
  hand-built rows;
- `atPointRepeatChecks`: what a repeat replays after completion at point:
  what a command typed in place of typed text reaches the last change's
  recording, only when the command ran to its end, and `.` after an insert
  that accepted a preview inserts what that insert left.

Each expected text of a row is written by hand from Vim's documented
behaviour (`docs/design/keymaps-and-modes.md`, "Motions as built"). No
check runs Vim. The word rule outside ASCII is the text port's and is not
restated here: the word motions' rows are ASCII, and one text with letters
Vim and the editor agree on.
-/

/-- Every check of the test driver, in the order they run. -/
def EvilTest.checks : List EvilTest.Check :=
  EvilTest.evilPackageChecks ++ EvilTest.vimEditChecks ++ EvilTest.vimRegistryChecks ++
    EvilTest.vimGrammarChecks ++
    EvilTest.vimStateChecks ++
    EvilTest.vimHintChecks ++
    EvilTest.vimKeyBindingChecks ++
    EvilTest.vimDefaultChecks ++
    EvilTest.vimDefaultFoldChecks ++
    EvilTest.vimDefaultHintChecks ++
    EvilTest.vimContractChecks ++
    EvilTest.treeObjectRuleChecks ++
    EvilTest.atPointRepeatChecks ++
    EvilTest.evilRestChecks ++
    EvilTest.evilBoundaryChecks ++
    EvilTest.evilXmlTagChecks ++
    EvilTest.evilMotionChecks ++
    EvilTest.evilStateChecks ++
    EvilTest.evilInsertChecks ++
    EvilTest.evilOperatorChecks ++
    EvilTest.evilCharacterChecks ++
    EvilTest.evilReplaceChecks ++
    EvilTest.evilFindChecks ++
    EvilTest.evilSearchChecks ++
    EvilTest.evilSearchHighlightChecks ++
    EvilTest.evilSearchCommandChecks ++
    EvilTest.evilSearchOptionsChecks ++
    EvilTest.evilContributedChecks ++
    EvilTest.evilSelectionChecks ++
    EvilTest.evilObjectChecks ++
    EvilTest.evilRegisterChecks ++
    EvilTest.evilOpenChecks ++
    EvilTest.evilIndentChecks ++
    EvilTest.evilJoinChecks ++
    EvilTest.evilCaseChecks ++
    EvilTest.evilShiftChecks ++
    EvilTest.evilFillChecks ++
    EvilTest.evilFormatChecks ++
    EvilTest.evilFilterChecks ++
    EvilTest.evilNumberChecks ++
    EvilTest.evilUndoChecks ++
    EvilTest.evilRepeatChecks ++
    EvilTest.evilJumpChecks ++
    EvilTest.evilMarkChecks ++
    EvilTest.evilPointerChecks ++
    EvilTest.evilScrollChecks ++
    EvilTest.clipboardCommandChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← EvilTest.failures EvilTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"evil-test: {EvilTest.checks.length} checks passed"
    return 0
  else
    return 1
