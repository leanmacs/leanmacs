import Editor.Api
import Editor.Text.Word

/-!
# Vim's sentences, paragraphs and sections

Where Vim's sentences, paragraphs and sections start and end, over the text
port alone (`Editor/Text.lean`), and the cursor steps Vim walks a text with
(`inc`, `dec`, `incl`, `decl`), which the text objects walk too. One module
feeds both readers: the motions `(` `)` `{` `}` `[[` `]]`
(`Evil/Motions.lean`), and the objects `is` `as` `ip` `ap`
(`Evil/Objects.lean`), as Vim's `current_sent` calls `findsent`. The marks
`` `( `` `` `) `` `` `{ `` `` `} `` of rdm:roadmap/vim-marks phase 19 are
its next reader: `` `( `` is `findSent false 1` from one cell on, and so
on, left to that phase.

Each function is Vim 9.1's, ported from `textobject.c` over the text port:

| Function | Vim's | Rule |
|---|---|---|
| `blankRow` | `linewhite` | A row of only spaces and tabs, or of nothing |
| `findPar` | `findpar` | `count` paragraphs or sections on or back: a paragraph ends at a blank row, a section at a row whose first cell is `{` |
| `findSent` | `findsent` | `count` sentence starts on or back: a sentence ends at `.`, `!` or `?`, then any of `) ] " '`, then a space, a tab or the line's end |

- **The one boundary rule: a paragraph ends at a blank row**, for `{ }` and
  for `ip ap` alike, and a blank row bounds a sentence. Vim's `{ }` stop
  only at an empty row, and its `ip ap` at a blank one; evil's `{ }` stop
  at a blank one (Emacs's `paragraph-start`). Where Vim's `findsent` reads
  an empty line (a character that is its line's end, `LINEEMPTY`,
  `startPS`), the port reads a blank row (`sentenceCell` reads each cell of
  a blank row as a line's end).
- **The text's end and start bound every walk, and none fails part-way**:
  a count past the text stops at its end going on and at offset 0 going
  back, as evil's do, where Vim's `findpar` and `findsent` fail when the
  count runs out before the text does. Going on, the text's end is where
  the last line's content ends (`lineEnd` of `lastLine`), the raw target
  from which a cursor rests on the last character and an operator takes
  through it, as Vim's inclusive last-line case does.
- **Not built**: nroff macros (`sections`, `paragraphs`), a form feed as a
  boundary, `cpo-J`, and folds (rdm:task/evil-text-object-lines-over-folds).
  The recorded differences are in `docs/design/keymaps-and-modes.md`
  ("Motions as built", "Text objects as built").

Pinned by `EvilTest.evilBoundaryChecks`, and through the keys by
`EvilTest.evilMotionChecks` and `EvilTest.evilObjectChecks`.
-/

namespace Editor.Evil

/-- The last line of `text`, as a row: the last row a cursor may rest in
outside insert state, the row of its last line (`TextId.lineCount`). A text
that ends in a line feed has an empty last row with no cell, which is no
line: the last line is then the row before it. It is row 0 for the empty
text and for a text that is one line feed. -/
def lastLine (text : TextId) : TextM Nat :=
  return (← text.lineCount) - 1

/-- How one of Vim's cursor steps went (`inc`, `dec`): Vim's 0, 2, 1 and
-1. -/
inductive Step where
  /-- Within the line, onto a character. -/
  | within
  /-- Onto the line's end: where its content ends. -/
  | ontoEnd
  /-- Across a line break. -/
  | across
  /-- Nowhere: at the text's start, or at the last line's end. -/
  | stuck
  deriving DecidableEq, Repr

/-- Vim's `inc` from `p`: onto the next cell of the line, or onto the line's
end, or from the line's end to the next line's start; stuck at the end of
the last line, `last` (`lastLine`). -/
def inc (text : TextId) (last p : Nat) : TextM (Nat × Step) := do
  let stop ← text.motion .lineEnd p
  if p < stop then
    let next ← text.motion .nextCell p
    return (next, if next < stop then .within else .ontoEnd)
  if (← text.pointOf p .cells).row < last then
    return (← text.motion .nextCell p, .across)
  return (p, .stuck)

/-- Vim's `dec` from `p`: onto the cell before it in the line, or from the
line's start to the end of the line before; stuck at the text's start. -/
def dec (text : TextId) (p : Nat) : TextM (Nat × Step) := do
  if p > (← text.motion .lineStart p) then
    return (← text.motion .previousCell p, .within)
  if p > 0 then
    return (← text.motion .previousCell p, .across)
  return (p, .stuck)

/-- Vim's `incl`: `inc`, and once more when it came to the line's end, so
the line's end is passed over. -/
def incl (text : TextId) (last p : Nat) : TextM (Nat × Step) := do
  let (q, step) ← inc text last p
  if step == .ontoEnd then
    inc text last q
  else
    return (q, step)

/-- Vim's `decl`: `dec`, and once more when it crossed to the end of a line
that has content, so a line's end is passed over. -/
def decl (text : TextId) (p : Nat) : TextM (Nat × Step) := do
  let (q, step) ← dec text p
  if step == .across && q > (← text.motion .lineStart q) then
    dec text q
  else
    return (q, step)

/-- Whether `p` is at its line's start: Vim's column 0. -/
def atLineStart (text : TextId) (p : Nat) : TextM Bool :=
  return (← text.motion .lineStart p) == p

/-- Whether `p` is at the start of an empty line. -/
def onEmptyLine (text : TextId) (p : Nat) : TextM Bool :=
  return (← text.motion .lineStart p) == p && (← text.motion .lineEnd p) == p

/-- The row of `text` the position `offset` is in. Rows are asked in cells,
so a carriage return and line feed is one line break. -/
def rowOf (text : TextId) (offset : Nat) : TextM Nat :=
  return (← text.pointOf offset .cells).row

/-- Whether row `row` of `text` holds only spaces and tabs, or nothing:
Vim's `linewhite`, and the one rule of where a paragraph ends. -/
def blankRow (text : TextId) (row : Nat) : TextM Bool := do
  let start ← text.offsetOf ⟨row, 0⟩
  let line ← text.slice start (← text.motion .lineEnd start)
  return line.all fun char => char == ' ' || char == '\t'

/-- Whether row `row` of `text` starts a section: its first cell is `{`. -/
def sectionRow (text : TextId) (row : Nat) : TextM Bool := do
  let start ← text.offsetOf ⟨row, 0⟩
  if start ≥ (← text.motion .lineEnd start) then
    return false
  return (← text.slice start (← text.motion .nextCell start)) == "{"

/-- Vim 9.1's `findpar` from `head`: `count` paragraphs on when `forward`,
and back otherwise, or sections when `sections`. Each step goes row by row
and stops at a boundary row (`blankRow`, or `sectionRow` for a section)
once it has passed a row that is not blank. It answers the start of the row
it stops on; going on, on the last line (`lastLine`), where that line's
content ends. A count past the text stops at its end, or at 0 going back. -/
def findPar (text : TextId) (forward : Bool) (count : Nat) (sections : Bool) (head : Nat) :
    TextM Nat := do
  let last ← lastLine text
  let mut row ← rowOf text head
  let mut ranOut := false
  for _ in [0:count] do
    let mut skipped := false
    let mut first := true
    repeat
      if !(← blankRow text row) then
        skipped := true
      let boundary ←
        if sections then
          sectionRow text row
        else
          blankRow text row
      if !first && skipped && boundary then
        break
      first := false
      if forward && row < last then
        row := row + 1
      else if !forward && row > 0 then
        row := row - 1
      else
        ranOut := true
        break
    if ranOut then
      break
  let start ← text.offsetOf ⟨row, 0⟩
  if forward && row ≥ last then
    return ← text.motion .lineEnd start
  return start

/-- The characters after which a sentence's end may close. -/
def sentenceEnders : List String :=
  [".", "!", "?"]

/-- The characters that may close a sentence after its end. -/
def sentenceClosers : List String :=
  [")", "]", "\"", "'"]

/-- Whether `cell` is white: a space or a tab. -/
def whiteCell (cell : String) : Bool :=
  cell == " " || cell == "\t"

/-- The cell at `p` as Vim's `findsent` reads it: `""`, Vim's NUL, where
the line's content ends and on every cell of a blank row (`blankRow`), so a
blank row reads as an empty line does; otherwise its character. -/
def sentenceCell (text : TextId) (p : Nat) : TextM String := do
  if p ≥ (← text.motion .lineEnd p) || (← blankRow text (← rowOf text p)) then
    return ""
  text.slice p (← text.motion .nextCell p)

/-- Vim 9.1's `findsent` from `head`: the start of the `count`th sentence on
when `forward`, and back otherwise (the module docs). Running out of text
answers the text's end going on (`lineEnd` of `lastLine`) and 0 going back,
never a failure. -/
def findSent (text : TextId) (forward : Bool) (count : Nat) (head : Nat) : TextM Nat := do
  let last ← lastLine text
  let step (p : Nat) : TextM (Nat × Step) := if forward then incl text last p else decl text p
  let mut pos := head
  let mut count := count
  while count > 0 do
    count := count - 1
    let previous := pos
    let mut noskip := false
    let mut ranOut := false
    let mut found := false
    -- On an empty line: on to a line that is not one.
    if (← sentenceCell text pos) == "" then
      repeat
        let (q, moved) ← step pos
        pos := q
        if moved == .stuck || (← sentenceCell text pos) != "" then
          break
      found := forward
    else if !forward then
      pos := (← decl text pos).1
    if !found then
      -- Back over white and the end of a sentence.
      let mut foundDot := false
      repeat
        let cell ← sentenceCell text pos
        unless whiteCell cell || sentenceEnders.contains cell || sentenceClosers.contains cell do
          break
        let (before, moved) ← decl text pos
        if moved == .stuck || forward && (← blankRow text (← rowOf text before)) then
          break
        if foundDot then
          break
        if sentenceEnders.contains cell then
          foundDot := true
        if
            sentenceClosers.contains cell &&
              !(sentenceEnders ++ sentenceClosers).contains (← sentenceCell text before) then
          break
        pos := before
      -- On to the sentence's end.
      let startRow ← rowOf text pos
      repeat
        let cell ← sentenceCell text pos
        if cell == "" then
          let row ← rowOf text pos
          if !forward && row != startRow then
            pos ← text.offsetOf ⟨row + 1, 0⟩
          else if ← blankRow text row then
            pos ← text.motion .lineStart pos
          break
        if sentenceEnders.contains cell then
          let mut after := pos
          let mut stuck := false
          let mut next := ""
          repeat
            let (q, moved) ← inc text last after
            after := q
            if moved == .stuck then
              stuck := true
              break
            next ← sentenceCell text after
            if !sentenceClosers.contains next then
              break
          if stuck || whiteCell next || next == "" then
            pos := after
            -- Past the line's end.
            if after ≥ (← text.motion .lineEnd after) then
              pos := (← inc text last after).1
            break
        let (q, moved) ← step pos
        pos := q
        if moved == .stuck then
          noskip := true
          ranOut := true
          break
    -- Over white.
    if !noskip then
      while whiteCell (← sentenceCell text pos) do
        let (q, moved) ← incl text last pos
        pos := q
        if moved == .stuck then
          break
    -- Not moved: once more.
    if pos == previous then
      let (q, moved) ← step pos
      pos := q
      if moved == .stuck then
        break
      count := count + 1
    if ranOut then
      break
  return pos

end Editor.Evil
