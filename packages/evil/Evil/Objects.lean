import Evil
import Evil.Motions
import Evil.XmlTags

/-!
# Evil's text objects

Vim's text objects as vocabulary entries (`Editor/Vocabulary.lean`, "Text
objects"), their table (`vimObjects`), and the select command
(`selectObject`), which sets a visual selection to an object
(`docs/design/keymaps-and-modes.md`, "Text objects as built"). The table the
operate command and the select command look names up in, `Evil.objects`, is
these and the syntax tree's (`Evil/TreeObjects.lean`). The names are the ones the Vim scheme's default tables
bind keys to (`Evil/Vim/Default.lean`). Nothing here names a
key. What an operator does with an object is the operate command's
(`Evil/Operators.lean`).

Each entry is Vim 9.1's, ported literally from `textobject.c`, over the
text port: the words from `current_word`, the quotes from `current_quote`
over the port's `quoted` walk, the blocks from `current_block` over its
`unmatched` walk (`Editor/Text.lean`, "Pairs"), and the tags from
`current_tagblock` over the elements `Evil/XmlTags.lean` reads from the
text's bytes.

| Object | Composed origin | Count | Vim 9.1's rule |
|---|---|---|---|
| `inner-word`, `inner-bigword` | Vim's cursor steps over the text port (`inc`, `dec` and the word walks below), with the class of a cell by the text's word class (`wordCharacter`) | Each further count adds one word or one run of blanks | The word or the run of blanks under the cursor |
| `a-word`, `a-bigword` | The same | Each further count adds one word and its blanks | The word under the cursor and the blanks after it, or before it when none are after and they are not an indent; on blanks, the blanks and the word after them |
| `inner-double-quote`, `inner-single-quote`, `inner-backquote` | The text port's `quoted` | 2 or more takes the quotes too, and no blanks | The quoted string round the cursor, in its line, without its quotes |
| `a-double-quote`, `a-single-quote`, `a-backquote` | `quoted`, and the line's cells (`lineCells`) for the blanks | Ignored | The quoted string with its quotes and the blanks after it, or before it when none are after |
| `inner-paren`, `inner-bracket`, `inner-brace` | The text port's `unmatched`, back to the `count`th unmatched opening bracket and forward to its partner | The `count`th enclosing pair | Between the two brackets. When the closing one is at or before its line's first non-blank, up to the start of that line, after a walk back over blank lines, so an operator takes whole lines |
| `a-paren`, `a-bracket`, `a-brace` | The same | The same | The pair with its two brackets |
| `inner-angle`, `an-angle` | `unmatched` of `<` `>`, as the blocks above | The same | As `inner-paren` and `a-paren`, between `<` and `>` |
| `inner-tag` | The elements of `Evil/XmlTags.lean` (`scanTags`, `pairTags`, `enclosingTags`) round the cursor | The `count`th enclosing element; none past them | Between the element's opening and closing tags, exclusive; empty for an empty element |
| `a-tag` | The same | The same | The element with its two tags |
| `inner-sentence` | `current_sent` over `findSent` and the cursor steps (`Evil/Boundaries.lean`) | Each further count adds one sentence or one run of white | The sentence under the cursor; on white between sentences, the white. Under an operator up to the next line's start when the sentence ends its line, so the line break is taken |
| `a-sentence` | The same | Each further count adds a sentence and its white | The sentence and the white after it, or before it when none is after; on white, the white and the sentence after it |
| `inner-paragraph` | `current_par` over `blankRow` (`Evil/Boundaries.lean`), as whole rows (`.lines`) | Each further count adds the next paragraph or run of blank rows. A count the text cannot satisfy is no object | The paragraph's rows, or on blank rows the run of them |
| `a-paragraph` | The same | Each further count adds a paragraph and the blank rows after it | The paragraph and the blank rows after it, or before it when none follow; on blank rows, they and the paragraph after them |

- **A paragraph's span is line-wise**: `start` is its first row's start and
  `stop` its last row's start, with the reach `lines`, which the operate
  command takes as whole rows. In a visual state `ip` and `ap` make the
  selection line-wise and enter `visual-line` from `visual`, as Vim 9.1's
  do (`:help ap`, "When used in Visual mode it is made linewise"); the
  scheme decides that from the binding (`Bound.textObject` with `lines`,
  `StateRecord.lineObjectEnters`). An area of more than one line is
  extended from its head by a paragraph, on or back, as Vim's is, and is
  made line-wise too, entering `visual-line` from `visual`, as evil makes
  it (a recorded departure from Vim): evil's text objects change the
  visual state's type to their own (`evil-text-object-change-visual-type`,
  `t` by default, applied in `evil-define-text-object`), where Vim's
  `current_par` keeps an area it extends charwise, so `v k a p d` takes
  whole lines here and Vim's takes a charwise range. Vim's further case
  for a `V` area of one line (`VIsual_mode == 'V'`), which extends it, is
  not built (a recorded departure): such an area takes the paragraph under
  it, as from `v`.
- **A word's cells are classed as Vim's `cls`**: 0 for a blank and for
  where a line's content ends, 2 for a word character, 1 for any other
  character; for a WORD every cell that is not a blank is 1. Word classes
  outside ASCII are the text's word class as it stands.
- **A word's cursor is Vim's**: it may be where a line's content ends, as
  Vim's may be on the line's NUL, and `inc` and `dec` step as Vim's do,
  saying whether they stayed in the line, came to its end, crossed a line
  break or could go no further. The last line is the last a cursor may
  rest in (`lastLine`). The steps live in `Evil/Boundaries.lean`, beside
  the sentences and paragraphs that walk them too.
- **A block is found back from the cursor**, and a cursor on the opening
  bracket is inside it. For `{` a cursor in its line's indent first goes to
  the line's first non-blank. **With no enclosing pair it is the next pair
  forward** (`unmatched` of an opening bracket forward, `count` times):
  Vim 9.1's `ib` ("If the cursor is not inside a () block, then find the
  next `(`") does so for every kind, the installed Vim 9.1.1752 shows.
- **Escaped brackets are passed over**: a block counts only brackets that
  are not escaped, which is Vim's `cpo` without `M`.
- **Quoted brackets are passed over on the way to the closing bracket, and
  not on the way back to the opening one**, as Vim 9.1's `current_block`
  does: it walks back with `cpo` set to `%`, so quotes are characters like
  any other there, and restores the default `cpo` before it walks forward
  to the partner, which passes over brackets Vim guesses are quoted
  (`unmatched` with `skipQuoted`). So in `(a "b|)" c)` the block is the
  outer pair. A visual selection extended to the next block out walks
  both ways with the default `cpo`, as Vim's does.
- **In a visual state** the selection is set charwise, from `Span.start`
  to its head. A selection of one cell is the object under the cursor, as
  under an operator. A wider one is extended from its head: a word object
  by one more object, forward, or backward when the head is before the
  anchor; a block object from the selection's low end, and when the block
  found is no bigger than the selection, by the next enclosing pair. A
  quote object with a selection wider than one cell is not built (a
  recorded departure): there is no object, and the selection is as it was.
  An inner block that is empty is none in a visual state, as in Vim.
  A tag object takes, of the elements round the area's low end, innermost
  first, the `count`th, and for an area wider than one cell the first from
  there out whose closing tag does not start before the area's last cell;
  an inner span no bigger than the area takes the element's tags too, so
  `v i t i t` selects the element and a third `i t` the one round it. An
  empty inner tag span is none, as evil's is.
- **A tag object finds no element forward**: with no element round the
  cursor there is none, as in evil and Vim. A cursor on either of an
  element's tags is in it.
  A sentence object extends a wider area by sentences from its head,
  forward or backward as a word object does.
- **A count is bounded by the text**: each step is a request of the text
  port, which the interrupt guards.

## The select command

`selectObject objects` is the command a text object's key runs in a visual
state (`Vim.selectObjectCommand`): its arguments are the object's name and
the count, 0 for none. It reads the primary range of the selection, asks
the object from its head with its anchor, and sets one range of the shape
the call's report says, both ends rested by its rule, with the window
keeping no wanted column. The head is the span's `stop` when it is
inclusive or line-wise, and the cell before it when it is exclusive. Where there is no object the selection is left
as it was and nothing is said, as Vim only beeps; but where the selection
is of another shape than the report's, which is when the key left
`visual-line` for `visual` (`StateRecord.objectEnters`), or `visual` for
`visual-line` (`StateRecord.lineObjectEnters`), the command gives
up (`noObjectHere`), so the view stays in the state it was in, as Vim's
does. A name no entry has gives up (`noSuchObject`), and so do arguments
that are not the layout (`noObjectNamed`).

Pinned by `EvilTest.evilObjectChecks`, by key, under the Vim scheme that
ships.
-/

namespace Editor.Evil

/-- What the operate and select commands give up with for a name the
vocabulary has no text object of. -/
def noSuchObject (name : String) : String :=
  s!"{name}: no such text object"

/-- What the operate command gives up with when the text object called
`name` is not there, as Vim fails a text object, and what the select
command gives up with where it must keep the view's state. -/
def noObjectHere (name : String) : String :=
  s!"{name}: no object here"

/-- What the select command gives up with when its arguments are not an
object's name and a count. -/
def noObjectNamed : String :=
  "no text object named (expects a text object's name and a count)"

/-- Vim's `cls` at `p`, for words or, when `big`, for WORDs: 0 for a blank
and where the line's content ends, and otherwise 2 for a word character
and 1 for any other, or 1 for every one when `big`. -/
def cls (text : TextId) (big : Bool) (p : Nat) : TextM Nat := do
  if p ≥ (← text.motion .lineEnd p) then
    return 0
  let cell ← text.slice p (← text.motion .nextCell p)
  if isBlankCell cell then
    return 0
  if big then
    return 1
  return if isWordCell cell then 2 else 1

/-- Vim's `back_in_line`: back to the start of the word or of the run of
blanks under `p`, within its line. -/
def backInLine (text : TextId) (big : Bool) (p : Nat) : TextM Nat := do
  let sclass ← cls text big p
  let mut p := p
  while !(← atLineStart text p) do
    let (q, _) ← dec text p
    if (← cls text big q) != sclass then
      break
    p := q
  return p

/-- Vim's `fwd_word` for one word, stopping at a line's end (`eol`), as an
object asks it: whether it did not fail, and where it left the cursor. -/
def fwdWord (text : TextId) (big : Bool) (last p : Nat) : TextM (Bool × Nat) := do
  let sclass ← cls text big p
  let lastRow := (← text.pointOf p .cells).row == last
  let (p, step) ← inc text last p
  if step == .stuck || step != .within && lastRow then
    return (false, p)
  if step != .within then
    return (true, p)
  let mut p := p
  if sclass != 0 then
    while (← cls text big p) == sclass do
      let (q, step) ← inc text last p
      p := q
      if step != .within then
        return (true, p)
  while (← cls text big p) == 0 do
    if ← onEmptyLine text p then
      break
    let (q, step) ← inc text last p
    p := q
    if step != .within then
      return (true, p)
  return (true, p)

/-- Vim's `skip_chars` forward or back: past the cells of class `sclass`;
false when a step could go no further. -/
def skipClass (text : TextId) (big : Bool) (last sclass : Nat) (forward : Bool) (p : Nat) :
    TextM (Bool × Nat) := do
  let mut p := p
  while (← cls text big p) == sclass do
    let (q, step) ←
      if forward then
        inc text last p
      else
        dec text p
    p := q
    if step == .stuck then
      return (false, p)
  return (true, p)

/-- Vim's `end_word` for one word, with `empty`, stopping on an empty line:
whether it did not fail, and where it left the cursor. With `stop`, a
cursor on a word's end moves no further. -/
def endWord (text : TextId) (big : Bool) (last : Nat) (stop : Bool) (p : Nat) :
    TextM (Bool × Nat) := do
  let sclass ← cls text big p
  let (p, step) ← inc text last p
  if step == .stuck then
    return (false, p)
  let mut p := p
  if (← cls text big p) == sclass && sclass != 0 then
    let (ok, q) ← skipClass text big last sclass true p
    if !ok then
      return (false, q)
    p := q
  else if !stop || sclass == 0 then
    while (← cls text big p) == 0 do
      if ← onEmptyLine text p then
        return (true, p)
      let (q, step) ← inc text last p
      p := q
      if step == .stuck then
        return (false, p)
    let (ok, q) ← skipClass text big last (← cls text big p) true p
    if !ok then
      return (false, q)
    p := q
  return (true, (← dec text p).1)

/-- Vim's `bck_word` for one word, with `stop`: whether it did not fail, and
where it left the cursor. -/
def bckWord (text : TextId) (big : Bool) (last p : Nat) : TextM (Bool × Nat) := do
  let sclass ← cls text big p
  let (p, step) ← dec text p
  if step == .stuck then
    return (false, p)
  let mut p := p
  if sclass == (← cls text big p) || sclass == 0 then
    while (← cls text big p) == 0 do
      if ← onEmptyLine text p then
        return (true, p)
      let (q, step) ← dec text p
      p := q
      if step == .stuck then
        return (true, p)
    let (ok, q) ← skipClass text big last (← cls text big p) false p
    if !ok then
      return (true, q)
    p := q
  return (true, (← inc text last p).1)

/-- Vim's `bckend_word` for one word, stopping at a line's start (`eol`):
whether it did not fail, and where it left the cursor. -/
def bckendWord (text : TextId) (big : Bool) (p : Nat) : TextM (Bool × Nat) := do
  let sclass ← cls text big p
  let (p, step) ← dec text p
  if step == .stuck then
    return (false, p)
  if step == .across then
    return (true, p)
  let mut p := p
  if sclass != 0 then
    while (← cls text big p) == sclass do
      let (q, step) ← dec text p
      p := q
      if step != .within then
        return (true, p)
  while (← cls text big p) == 0 do
    if ← onEmptyLine text p then
      break
    let (q, step) ← dec text p
    p := q
    if step != .within then
      return (true, p)
  return (true, p)

/-- Vim 9.1's `current_word`: the word object, a WORD when `big`, the
inner one, or the one with its blanks when `include` ("Text objects as
built"). -/
def currentWord (text : TextId) (big around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  let last ← lastLine text
  let visual := within.anchor.isSome
  let mut cursor := within.head
  let mut anchor := within.anchor.getD within.head
  let mut start := 0
  let mut inclusive := true
  let mut includeWhite := false
  let mut count := within.count.getD 1
  -- With no visual area, or one of one cell: the word or the blanks under
  -- the cursor.
  if anchor == cursor then
    cursor ← backInLine text big cursor
    start := cursor
    if ((← cls text big cursor) == 0) == around then
      let (ok, p) ← endWord text big last true cursor
      if !ok then
        return none
      cursor := p
    else
      let (_, p) ← fwdWord text big last cursor
      cursor := p
      -- Back off the next line's start, or the blank after the word.
      if ← atLineStart text cursor then
        cursor := (← decl text cursor).1
      else
        cursor ← text.motion .previousCell cursor
      if around then
        includeWhite := true
    anchor := start
    count := count - 1
  -- Each further count: one more object.
  while count > 0 do
    inclusive := true
    if visual && cursor < anchor then
      let (p, step) ← decl text cursor
      if step == .stuck then
        return none
      cursor := p
      if around != ((← cls text big cursor) != 0) then
        let (ok, q) ← bckWord text big last cursor
        if !ok then
          return none
        cursor := q
      else
        let (ok, q) ← bckendWord text big cursor
        if !ok then
          return none
        cursor := (← incl text last q).1
    else
      let (p, step) ← incl text last cursor
      if step == .stuck then
        return none
      cursor := p
      if around != ((← cls text big cursor) == 0) then
        let (ok, q) ← fwdWord text big last cursor
        cursor := q
        if !ok && count > 1 then
          return none
        -- An end just past a line break takes nothing of the next line.
        if ← atLineStart text cursor then
          inclusive := false
        else
          cursor ← text.motion .previousCell cursor
      else
        let (ok, q) ← endWord text big last true cursor
        if !ok then
          return none
        cursor := q
    count := count - 1
  -- With no blanks after, the blanks before, but never an indent.
  if
      includeWhite && ((← cls text big cursor) != 0 || (← atLineStart text cursor) && !inclusive) &&
        !(← atLineStart text start) then
    let before ← backInLine text big (← text.motion .previousCell start)
    if (← cls text big before) == 0 && !(← atLineStart text before) then
      if visual then
        anchor := before
      else
        start := before
  if visual then
    return some { start := anchor, stop := cursor, reach := .inclusive }
  return some { start, stop := cursor, reach := if inclusive then .inclusive else .exclusive }

/-- The word object called `name`: a WORD when `big`, with its blanks when
`include`. -/
def wordObject (name : String) (big around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentWord text big around within }

/-- The word under the cursor, Vim's `iw`. -/
def innerWord : Vocabulary.TextObject :=
  wordObject "inner-word" false false

/-- The word under the cursor and its blanks, Vim's `aw`. -/
def aWord : Vocabulary.TextObject :=
  wordObject "a-word" false true

/-- The WORD under the cursor, Vim's `iW`. -/
def innerBigword : Vocabulary.TextObject :=
  wordObject "inner-bigword" true false

/-- The WORD under the cursor and its blanks, Vim's `aW`. -/
def aBigword : Vocabulary.TextObject :=
  wordObject "a-bigword" true true

/-- Vim 9.1's `current_quote` with no visual area, or one of one cell: the
quoted string of `quote` round the cursor (`TextId.quoted`), without its
quotes, or with them and its blanks when `include` ("Text objects as
built"). With a wider selection there is none, a recorded departure. -/
def currentQuote (text : TextId) (quote : Quote) (around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  if within.anchor.any (· != within.head) then
    return none
  let some found ← text.quoted quote within.head | return none
  let opening := found.start
  let closing ← text.motion .previousCell found.stop
  let mut first := opening
  let mut final := closing
  if around then
    let cells ← lineCells text within.head
    let after := (cells.toList.filter (·.1 > closing)).takeWhile (isBlankCell ·.2)
    match after.getLast? with
    | some (offset, _) =>
      final := offset
    | none =>
      let before := ((cells.toList.filter (·.1 < opening)).reverse.takeWhile (isBlankCell ·.2))
      if let some (offset, _) := before.getLast? then
        first := offset
  let count := within.count.getD 1
  let start := if !around && count < 2 then found.start + 1 else first
  let stop ←
    if around || count > 1 then
      text.motion .nextCell final
    else
      pure closing
  return some { start, stop }

/-- The quote object called `name`, of `quote`, with its quotes and blanks
when `include`. -/
def quoteObject (name : String) (quote : Quote) (around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentQuote text quote around within }

/-- The quoted string round the cursor without its quotes, Vim's `i"`. -/
def innerDoubleQuote : Vocabulary.TextObject :=
  quoteObject "inner-double-quote" .double false

/-- The quoted string round the cursor with its quotes and blanks, Vim's
`a"`. -/
def aDoubleQuote : Vocabulary.TextObject :=
  quoteObject "a-double-quote" .double true

/-- Vim's `i'`. -/
def innerSingleQuote : Vocabulary.TextObject :=
  quoteObject "inner-single-quote" .single false

/-- Vim's `a'`. -/
def aSingleQuote : Vocabulary.TextObject :=
  quoteObject "a-single-quote" .single true

/-- Vim's `` i` ``. -/
def innerBackquote : Vocabulary.TextObject :=
  quoteObject "inner-backquote" .back false

/-- Vim's `` a` ``. -/
def aBackquote : Vocabulary.TextObject :=
  quoteObject "a-backquote" .back true

/-- The opening bracket `count` pairs out from `p`, each step from the last
one found: back to an unmatched one, or, when there is none back from `p`,
forward to the next one. `none` when a step finds none. -/
def openingOf (text : TextId) (bracket : Bracket) (count p : Nat) : TextM (Option Nat) := do
  let forward := (← text.unmatched bracket true false false false p).isNone
  let mut reached := p
  for _ in [0:count] do
    let some found ← text.unmatched bracket true forward false false reached | return none
    reached := found
  return some reached

/-- The ends of Vim's inner block between the bracket at `opening` and its
partner at `closing`: from the position after the opening bracket, past a
line break that ends its line, up to the cell before the closing bracket,
passed back over the blanks and blank lines before it when only blanks are
before it in its line; and whether that closing bracket's line was passed
back over, which Vim calls `sol`. `last` is the text's last line
(`lastLine`). The part of `current_block` that `innerBetween` shares. -/
def innerEnds (text : TextId) (last opening closing : Nat) : TextM (Nat × Nat × Bool) := do
  let start := (← incl text last opening).1
  let mut sol ← atLineStart text closing
  let mut stop := (← decl text closing).1
  while stop < (← text.motion .lineFirstNonBlank stop) do
    sol := true
    let (p, step) ← decl text stop
    stop := p
    if step != .within then
      break
  return (start, stop, sol)

/-- The span of Vim's inner block whose ends `innerEnds` found: in a visual
state inclusive, through the closing bracket's line's start when it was
passed back over; under an operator, up to the start of the closing
bracket's line when it was passed back over, so an operator takes whole
lines, and otherwise inclusive, or empty at `start` when there is nothing
between. -/
def innerSpan (text : TextId) (last start stop : Nat) (sol visual : Bool) : TextM Vocabulary.Span :=
  do
  if visual then
    let stop ←
      if sol && stop < (← text.motion .lineEnd stop) then
        pure (← inc text last stop).1
      else
        pure stop
    return { start, stop, reach := .inclusive }
  if sol then
    return { start, stop := (← incl text last stop).1 }
  if start ≤ stop then
    return { start, stop, reach := .inclusive }
  return { start, stop := start }

/-- Vim's inner block between the bracket at `opening` and its partner at
`closing`, as `i{` takes it (`innerEnds`, `innerSpan`): what a syntax
tree's inner object between two brackets covers
(`Evil/TreeObjects.lean`), so it is the same code `i{` runs. -/
def innerBetween (text : TextId) (opening closing : Nat) (visual : Bool) : TextM Vocabulary.Span :=
  do
  let last ← lastLine text
  let (start, stop, sol) ← innerEnds text last opening closing
  innerSpan text last start stop sol visual

/-- Vim 9.1's `current_block`: the block of `bracket` round the cursor, with
its brackets when `include` and without them otherwise ("Text objects as
built"). -/
def currentBlock (text : TextId) (bracket : Bracket) (around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  let last ← lastLine text
  let visual := within.anchor.isSome
  let head := within.head
  let anchor := within.anchor.getD head
  let mut oldStart := head
  let mut oldEnd := head
  let mut origin := head
  if anchor == head then
    -- For `{`, out of the indent first; a cursor on the opening bracket is
    -- inside it.
    if bracket == .curly then
      while origin < (← text.motion .lineFirstNonBlank origin) do
        let (p, step) ← inc text last origin
        origin := p
        if step != .within then
          break
    if
        origin < (← text.motion .lineEnd origin) &&
          (← text.slice origin (← text.motion .nextCell origin)) == bracket.opening.toString then
      origin ← text.motion .nextCell origin
  else if anchor < head then
    oldStart := anchor
    origin := anchor
  else
    oldEnd := anchor
  let some opening ← openingOf text bracket (within.count.getD 1) origin | return none
  let some closing ← text.unmatched bracket false true false true opening | return none
  if around then
    return some { start := opening, stop := closing, reach := .inclusive }
  let mut opening := opening
  let mut closing := closing
  let mut start := 0
  let mut stop := 0
  let mut sol := false
  -- Inside the brackets; a closing bracket that only blanks are before in
  -- its line is passed back over, with the blank lines before it.
  repeat
    (start, stop, sol) ← innerEnds text last opening closing
    -- In a visual state, a block no bigger than the selection is the next
    -- one out.
    if visual && start ≥ oldStart && stop ≤ oldEnd && start != stop then
      let some outer ←
        text.unmatched bracket true false false true (← decl text oldStart).1 | return none
      let some partner ← text.unmatched bracket false true false true outer | return none
      opening := outer
      closing := partner
    else
      break
  return some (← innerSpan text last start stop sol visual)

/-- The block object called `name`, of `bracket`, with its brackets when
`include`. -/
def blockObject (name : String) (bracket : Bracket) (around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentBlock text bracket around within }

/-- Inside the parentheses round the cursor, Vim's `i(`. -/
def innerParen : Vocabulary.TextObject :=
  blockObject "inner-paren" .round false

/-- The parentheses round the cursor, with them, Vim's `a(`. -/
def aParen : Vocabulary.TextObject :=
  blockObject "a-paren" .round true

/-- Vim's `i[`. -/
def innerBracket : Vocabulary.TextObject :=
  blockObject "inner-bracket" .square false

/-- Vim's `a[`. -/
def aBracket : Vocabulary.TextObject :=
  blockObject "a-bracket" .square true

/-- Vim's `i{`. -/
def innerBrace : Vocabulary.TextObject :=
  blockObject "inner-brace" .curly false

/-- Vim's `a{`. -/
def aBrace : Vocabulary.TextObject :=
  blockObject "a-brace" .curly true

/-- Vim's `i<`. -/
def innerAngle : Vocabulary.TextObject :=
  blockObject "inner-angle" .angle false

/-- Vim's `a<`. -/
def anAngle : Vocabulary.TextObject :=
  blockObject "an-angle" .angle true

/-- The element the tag objects take, by Vim 9.1's `current_tagblock`
("Text objects as built"): of `elements` round the cell at `lo`, innermost
first, the `count`th; when `wider` (a visual area wider than one cell,
whose last cell is `last`), the first from that one out whose closing tag
does not start before `last`. The count is taken before the area is
covered, as Vim's backward search runs `count` times before it checks the
closing tag, so a count passes over elements the area would have passed
anyway. `none` when they run out. -/
def taggedElement (elements : Array XmlElement) (lo last : Nat) (wider : Bool) (count : Nat) :
    Option XmlElement :=
  ((enclosingTags elements lo (lo + 1)).drop (count - 1)).find? fun element =>
    !wider || element.closing.start ≥ last

/-- Vim 9.1's `current_tagblock`, as evil's `evil-select-xml-tag`: the
element round the cursor, with its tags when `around` and between them
otherwise ("Text objects as built"; the tags are `Evil/XmlTags.lean`'s). In
a visual state an inner span no bigger than the area is the element with
its tags, and an empty one is none. -/
def currentTag (text : TextId) (around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  let elements := pairTags (scanTags (← text.slice 0 (← text.byteLength)))
  let head := within.head
  let anchor := within.anchor.getD head
  let lo := min anchor head
  let last := max anchor head
  let some element :=
    taggedElement elements lo last (anchor != head) (within.count.getD 1) | return none
  let (outerStart, outerStop) := element.outer
  let (start, stop) := element.inner
  if around then
    return some { start := outerStart, stop := outerStop }
  if within.anchor.isNone then
    return some { start, stop }
  if start == stop then
    return none
  -- In a visual state, an inner span no bigger than the area takes the
  -- tags too.
  if start ≥ lo && (← text.motion .previousCell stop) ≤ last then
    return some { start := outerStart, stop := outerStop }
  return some { start, stop }

/-- The tag object called `name`, with the tags when `around`. -/
def tagObject (name : String) (around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentTag text around within }

/-- The element round the cursor between its tags, Vim's `it`. -/
def innerTag : Vocabulary.TextObject :=
  tagObject "inner-tag" false

/-- The element round the cursor with its tags, Vim's `at`. -/
def aTag : Vocabulary.TextObject :=
  tagObject "a-tag" true

/-- Vim's `find_first_blank` from `p`: back to the first of the white cells
before it (`sentenceCell`), or where it is when the cell before is not
white. `last` is the text's last line (`lastLine`). -/
def findFirstBlank (text : TextId) (last p : Nat) : TextM Nat := do
  let mut p := p
  repeat
    let (q, step) ← decl text p
    p := q
    if step == .stuck then
      break
    if !whiteCell (← sentenceCell text p) then
      p := (← incl text last p).1
      break
  return p

/-- Vim's `findsent_forward` from `cursor`: `count` halves on, a sentence
or the white after it each, starting with a sentence when `atStart`, and
back off the last one's end. -/
def findSentForward (text : TextId) (last count : Nat) (atStart : Bool) (cursor : Nat) :
    TextM Nat := do
  let mut cursor := cursor
  let mut atStart := atStart
  let mut count := count
  while count > 0 do
    count := count - 1
    cursor ← findSent text true 1 cursor
    if atStart then
      cursor ← findFirstBlank text last cursor
    if count == 0 || atStart then
      cursor := (← decl text cursor).1
    atStart := !atStart
  return cursor

/-- The part of Vim 9.1's `current_sent` that extends a visual area wider
than one cell, from its anchor `anchor`: by `count` sentences, and the white
between them for `as`, back when the area's start, `startPos`, is before
its anchor and on otherwise. `pos` and `cursor` are where `current_sent`
left them. -/
def extendSent (text : TextId) (last : Nat) (around : Bool) (count anchor startPos : Nat)
    (pos cursor : Nat) : TextM Vocabulary.Span := do
  let mut pos := pos
  let mut cursor := cursor
  let mut atStart := true
  if startPos < anchor then
    -- The cursor at the area's start: in the white before a sentence, in a
    -- sentence or just after one, or at a sentence's start.
    while pos < cursor do
      if !whiteCell (← sentenceCell text pos) then
        atStart := false
        break
      pos := (← incl text last pos).1
    if !atStart then
      cursor ← findSent text false 1 cursor
      if cursor == startPos then
        atStart := true
      else
        cursor ← findSent text true 1 cursor
    for _ in [0:if around then count * 2 else count] do
      if atStart then
        cursor ← findFirstBlank text last cursor
      if !atStart || !around && !whiteCell (← sentenceCell text cursor) then
        cursor ← findSent text false 1 cursor
      atStart := !atStart
  else
    -- The cursor at the area's end: just before a sentence, in the white
    -- before one, or in one.
    pos := (← incl text last pos).1
    if pos != cursor then
      atStart := false
      while pos < cursor do
        if !whiteCell (← sentenceCell text pos) then
          atStart := true
          break
        pos := (← incl text last pos).1
      if atStart then
        cursor ← findSent text false 1 cursor
      else
        cursor := startPos
    cursor ← findSentForward text last (if around then count * 2 else count) atStart cursor
  return { start := anchor, stop := cursor, reach := .inclusive }

/-- Vim 9.1's `current_sent`: the sentence object, the inner one, or the one
with its white when `around` ("Text objects as built"): the sentence under
the cursor, or on white between sentences the white; `as` adds the white
after it, or before it when none is after, and on white the sentence after
it. Each further count adds a sentence or a run of white, two for `as`. In
a visual state an area wider than one cell is extended from its head
(`extendSent`). Under an operator it takes up to the next line's start
when the sentence ends its line. -/
def currentSent (text : TextId) (around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  let last ← lastLine text
  let count := within.count.getD 1
  let head := within.head
  let anchor := within.anchor.getD head
  let mut startPos := head
  let mut pos := head
  let mut cursor ← findSent text true 1 head
  if within.anchor.isSome && anchor != head then
    return some (← extendSent text last around count anchor startPos pos cursor)
  -- On white: just before the next sentence?
  while whiteCell (← sentenceCell text pos) do
    let (q, step) ← incl text last pos
    pos := q
    if step == .stuck then
      break
  let startBlank := pos == cursor
  if startBlank then
    startPos ← findFirstBlank text last startPos
  else
    cursor ← findSent text false 1 cursor
    startPos := cursor
  let halves := if around then count * 2 else if startBlank then count - 1 else count
  if halves > 0 then
    cursor ← findSentForward text last halves true cursor
  else
    cursor := (← decl text cursor).1
  if around then
    -- With the white before the sentence, none after it; with no white
    -- after it, the white before it.
    if startBlank then
      cursor ← findFirstBlank text last cursor
      if whiteCell (← sentenceCell text cursor) then
        cursor := (← decl text cursor).1
    else if !whiteCell (← sentenceCell text cursor) then
      startPos ← findFirstBlank text last startPos
  if within.anchor.isSome then
    -- One white cell before a sentence is no wider: extend it.
    if startPos == cursor then
      return some (← extendSent text last around count anchor startPos pos cursor)
    return some { start := startPos, stop := cursor, reach := .inclusive }
  -- Through the line break after the sentence, if one is there.
  return some { start := startPos, stop := (← incl text last cursor).1 }

/-- The sentence object called `name`, with its white when `around`. -/
def sentenceObject (name : String) (around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentSent text around within }

/-- The sentence under the cursor, Vim's `is`. -/
def innerSentence : Vocabulary.TextObject :=
  sentenceObject "inner-sentence" false

/-- The sentence under the cursor and its white, Vim's `as`. -/
def aSentence : Vocabulary.TextObject :=
  sentenceObject "a-sentence" true

/-- Vim's `linewhite` of the line `line`, numbered from 1 as Vim's are, of
a text of `lines` lines: `blankRow` of its row, and false for a number
outside the text, which the walks below ask only where they are bounded. -/
def whiteLine (text : TextId) (lines line : Nat) : TextM Bool :=
  if line < 1 || line > lines then pure false else blankRow text (line - 1)

/-- The part of Vim 9.1's `current_par` that extends a visual area of more
than one line, from its anchor `anchor` on the row `anchorRow`: from the
head's row `headRow` by `count` paragraphs, or runs of blank rows, back
when the head is above the anchor and on otherwise, a paragraph and the
blank rows beside it each for `ap`. Rows are Vim's line numbers, from 1,
of a text of `lines` lines. None when it could not move at all. -/
def extendPar (text : TextId) (lines : Nat) (around : Bool) (count anchor anchorRow headRow : Nat) :
    TextM (Option Vocabulary.Span) := do
  let white := whiteLine text lines
  let back := headRow < anchorRow
  let bound := if back then 1 else lines
  let step (line : Nat) : Nat := if back then line - 1 else line + 1
  let unstep (line : Nat) : Nat := if back then line + 1 else line - 1
  let mut line := headRow + 1
  for _ in [0:count] do
    if line == bound then
      break
    let mut before : Option Bool := none
    for _ in [0:2] do
      line := step line
      let isWhite ← white line
      if before == some isWhite then
        line := unstep line
        break
      repeat
        if line == bound || isWhite != (← white (step line)) then
          break
        line := step line
      if !around || line == bound then
        break
      before := some isWhite
  if line == headRow + 1 then
    return none
  return some { start := anchor, stop := ← text.offsetOf ⟨line - 1, 0⟩, reach := .lines }

/-- Vim 9.1's `current_par`: the paragraph object, the inner one, or the one
with its blank rows when `around` ("Text objects as built"), as whole rows
(`.lines`): the paragraph's rows, or on blank rows (`blankRow`) the run of
them; `ap` adds the blank rows after it, or before it when none follow,
and on blank rows the paragraph after them. Each further count adds the
next run. A count the text cannot satisfy is no object. In a visual state
an area of more than one line is extended from its head (`extendPar`). -/
def currentPar (text : TextId) (around : Bool) (within : Vocabulary.Within) :
    TextM (Option Vocabulary.Span) := do
  -- Vim's line numbers, from 1.
  let lines := (← lastLine text) + 1
  let white := whiteLine text lines
  let headRow := min (← rowOf text within.head) (lines - 1)
  let anchorRow := min (← rowOf text (within.anchor.getD within.head)) (lines - 1)
  if within.anchor.isSome && headRow != anchorRow then
    return ←
        extendPar text lines around (within.count.getD 1) (within.anchor.getD within.head) anchorRow
            headRow
  -- Back to the start of the paragraph or of the blank rows.
  let mut start := headRow + 1
  let whiteInFront ← white start
  while start > 1 do
    if whiteInFront != (← white (start - 1)) then
      break
    start := start - 1
  -- Past the blank rows.
  let mut stop := start
  while stop ≤ lines && (← white stop) do
    stop := stop + 1
  stop := stop - 1
  let mut left := within.count.getD 1
  if !around && whiteInFront then
    left := left - 1
  while left > 0 do
    left := left - 1
    if stop == lines then
      return none
    let doWhite ←
      if around then
        pure false
      else
        white (stop + 1)
    if around || !doWhite then
      -- To the paragraph's end.
      stop := stop + 1
      while stop < lines && !(← white (stop + 1)) do
        stop := stop + 1
    if left == 0 && whiteInFront && around then
      break
    if around || doWhite then
      -- To the end of the blank rows after it.
      while stop < lines && (← white (stop + 1)) do
        stop := stop + 1
  -- With no blank rows after it, the blank rows before it.
  if !whiteInFront && around && !(← white stop) then
    while start > 1 && (← white (start - 1)) do
      start := start - 1
  return some
      { start := ← text.offsetOf ⟨start - 1, 0⟩, stop := ← text.offsetOf ⟨stop - 1, 0⟩
        reach := .lines }

/-- The paragraph object called `name`, with its blank rows when
`around`. -/
def paragraphObject (name : String) (around : Bool) : Vocabulary.TextObject :=
  { name, span := fun text within => currentPar text around within }

/-- The paragraph under the cursor, Vim's `ip`. -/
def innerParagraph : Vocabulary.TextObject :=
  paragraphObject "inner-paragraph" false

/-- The paragraph under the cursor and its blank rows, Vim's `ap`. -/
def aParagraph : Vocabulary.TextObject :=
  paragraphObject "a-paragraph" true

/-- Vim's own text objects: an entry for each name of Vim's the Vim scheme's
default tables bind a key to. `Evil.objects`, which the operate and select
commands look a name up in, is these and the syntax tree's
(`Evil/TreeObjects.lean`). -/
def vimObjects : Array Vocabulary.TextObject :=
  #[innerWord, aWord, innerBigword, aBigword, innerDoubleQuote, aDoubleQuote, innerSingleQuote,
    aSingleQuote, innerBackquote, aBackquote, innerParen, aParen, innerBracket, aBracket,
    innerBrace, aBrace, innerAngle, anAngle, innerTag, aTag, innerSentence, aSentence,
    innerParagraph, aParagraph]

/-- The select command over the vocabulary `objects`, as it is called ("The
select command", in the module docs): the selection's primary range is set
to the object its first argument names, asked with the count its second
argument is, 0 for none. -/
def selectObject (objects : Array Vocabulary.TextObject) (call : Call) : EditorM Unit := do
  let (name, count) ←
    match call.arguments with
    | [.str name, .nat count] => pure (name, count)
    | _ => giveUp noObjectNamed
  let some object := objects.find? (·.name == name) | giveUp (noSuchObject name)
  let text := call.target.buffer.text
  let selection ← call.target.selection
  let some range := selection.ranges[selection.primary]? | throw .badSelection
  let within : Vocabulary.Within :=
    { head := range.head, count := if count == 0 then none else some count
      anchor := some range.anchor }
  let some span ← object.span text within |
    if selection.shape == call.report.shape then return else giveUp (noObjectHere name)
  let head ←
    if span.reach == .exclusive then text.motion .previousCell span.stop else pure span.stop
  let rest := restOf call.report
  call.target.select
    { ranges := #[⟨← Vocabulary.rested rest text span.start, ← Vocabulary.rested rest text head⟩]
      shape := call.report.shape }
  discard <| call.target.window.id.setWanted none

end Editor.Evil
