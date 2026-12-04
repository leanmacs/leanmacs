import Editor.Event
import Editor.Invocation
import Editor.Job
import Editor.Language
import Editor.Loop.Driver
import Editor.Scene
import Editor.State
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Text
import Evil.Operators
import Evil.Vim
import Evil.Vim.Default
import EvilTest.Support.Evil

/-!
# Model tests: support: OperatorRows

Rows of the operator tables (`OperatorRow`) and how they are run by key. Shared
by several test modules under `EvilTest/`; it holds no checks of its
own.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- One row of an oracle table of the operators: keys, the text and the
cursor they are pressed from, and what Vim leaves. -/
structure OperatorRow where
  /-- The text before, with the cursor as a bar. -/
  before : String
  /-- The key string. -/
  keys : String
  /-- The text after, with a bar at the cursor: the cell the cursor is on in
  normal state, and where the insert begins in insert state. -/
  after : String
  /-- The unnamed register after; `none` when it is as it was. -/
  register : Option Register
  /-- Whether the view is left in insert state. -/
  insert : Bool := false
  /-- Whether the command gave up or broke off: something is said in the
  echo area, which is no refusal. -/
  gaveUp : Bool := false
  /-- What the echo area says when the command did not give up: nothing,
  unless a motion said something, as a search says its warning. -/
  echo : String := ""
  /-- The text objects source of the test mode of the model's JSON grammar
  the row's buffer is set to (`treeRegistered`), so the syntax tree's text
  objects are there; none for a buffer with no syntax tree. -/
  tree : Option String := none
  /-- Whether the row's buffer is in the indent checks' JSON language
  (`indentDriver`), so its text has indent levels. -/
  indented : Bool := false
  /-- The text the ex line's prompt holds after the keys, open over the
  row's window; `none` when no prompt is open. A row with one runs on the
  driver that has the ex line (`exHanded`), and its `after` is what the
  asking window shows. -/
  prompt : Option String := none

namespace OperatorRow

/-- A row whose keys leave the view in normal state. -/
def rests (before keys after : String) (register : Option Register) : OperatorRow :=
  { before, keys, after, register }

/-- A row whose keys leave the view in insert state, the bar at `after`'s. -/
def inserts (before keys after : String) (register : Option Register) : OperatorRow :=
  { before, keys, after, register, insert := true }

/-- A row whose keys' command gives up: the text, the cursor and the
register are as they were, and the view is in normal state. -/
def givesUp (before keys : String) : OperatorRow :=
  { before, keys, after := before, register := none, gaveUp := true }

/-- A row whose keys re-indent, in the indent checks' JSON language
(`indentDriver`): the view is in normal state and the register as it
was. -/
def indents (before keys after : String) : OperatorRow :=
  { before, keys, after, register := none, indented := true }

/-- A row whose keys' command breaks off: the cursor is at `after`'s bar,
the text and the register are as they were, the view is in normal state,
and the echo area says something that is no refusal. -/
def breaksOff (before keys after : String) : OperatorRow :=
  { before, keys, after, register := none, gaveUp := true }

/-- What is wrong with the row, if anything: what its keys left when that
is not what the row says, and a key string that names no keys. -/
def wrong (row : OperatorRow) : Option String :=
  if (Editor.Test.keys row.keys).isEmpty then some s!"{repr row.keys} names no keys"
  else
    let edited : Option (EvilEdited × Option String) :=
      match row.tree with
      | some textObjects =>
        let handed := if row.prompt.isSome then exHanded else evilHanded
        (treeRegistered row.before textObjects handed).map fun driver =>
          let fed := evilFed driver row.keys
          (evilLeft fed, evilMinibufferText fed)
      | none =>
        if row.indented then (indentEdited row.before row.keys).map (·, none)
        else
          if row.prompt.isSome then
            (evilRegistered row.before (handed := exHanded)).map fun driver =>
              let fed := evilFed driver row.keys
              (evilLeft fed, evilMinibufferText fed)
          else (evilEdited row.before row.keys).map (·, none)
    match edited with
    | none => some s!"no driver for {repr row.before}"
    | some (left, prompt) =>
      let saidSo := !left.echo.isEmpty && (left.echo.splitOn "refused").length == 1
      if
          left.shown == row.after && left.register == row.register && left.insert == row.insert &&
            prompt == row.prompt &&
            (if row.gaveUp then saidSo else left.echo == row.echo) then
        none
      else some s!"{row.keys} from {repr row.before} left {repr left} with the prompt {repr prompt}"

end OperatorRow

/-- Whether each row of `rows` holds (`OperatorRow.wrong`). A failure names
each row that does not hold, with what its keys left. -/
def operatorRows (rows : List OperatorRow) : IO Bool := do
  let wrong := rows.filterMap (·.wrong)
  unless wrong.isEmpty do
    throw (IO.userError ("; ".intercalate wrong))
  return true

/-- What an operator whose rows are derived from `y`'s does to the rows its
stretch touches (`OperatorRow.derived`). -/
inductive Derivation where
  /-- Maps the text of its stretch by this rule, the line breaks kept. -/
  | case (map : String → String)
  /-- Moves each row's indent one unit of four spaces right, or left. -/
  | shift (right : Bool)
  /-- Refills the rows at the text width, 79, the cursor going to the last
  row's first non-blank, or with `keep` staying on its character. -/
  | format (keep : Bool)
  /-- Changes no text, rests the cursor at the first row's start and opens
  the ex line holding the rows' range and `!`. -/
  | filter

/-- `text` with the case of each ASCII letter toggled, as the test rule of
`g ~` has it. -/
def toggledCase (text : String) : String :=
  text.map fun char =>
    if char.isUpper then char.toLower else if char.isLower then char.toUpper else char

/-- The operator keys of the default tables whose rows are derived from
`y`'s, and what each does: `g U`, `g u` and `g ~` map ASCII letters as
`Char.toUpper` and `Char.toLower` do, `>` and `<` shift, `g q` and `g w`
refill, and `!` opens the ex line. -/
def derivedOperators : List (String × Derivation) :=
  [("g U", .case (String.map Char.toUpper)), ("g u", .case (String.map Char.toLower)),
    ("g ~", .case toggledCase), (">", .shift true), ("<", .shift false), ("g q", .format false),
    ("g w", .format true), ("!", .filter)]

/-- The number of line feeds in `text`. -/
def breaksIn (text : String) : Nat :=
  (text.toList.filter (· == '\n')).length

/-- Whether `char` is a blank, a space or a tab. -/
def isBlank (char : Char) : Bool :=
  char == ' ' || char == '\t'

/-- `line` shifted one unit of four spaces right or left by the test rule
of `OperatorRow.derived`, which holds for an indent under one unit: a blank
line becomes empty, and any other its text without its leading blanks,
after four spaces when `right`. -/
def shiftedLine (right : Bool) (line : String) : String :=
  let rest := String.ofList (line.toList.dropWhile isBlank)
  if rest.isEmpty then "" else if right then "    " ++ rest else rest

/-- `rows` refilled by the test rule of `OperatorRow.derived`, which holds
for texts whose refilled lines fit in 79 columns, as every text the derived
rows run on does: each run of rows that are not blank becomes its first
row's indent and then its words, one space between two, and a blank row
stays as it is. -/
def refilledRows (rows : List String) : List String :=
  let flush (out : List String) (run : List String) : List String :=
    match run with
    | [] => out
    | head :: _ =>
      let indent := String.ofList (head.toList.takeWhile isBlank)
      let words := run.flatMap fun row => (row.splitOn " ").flatMap (·.splitOn "\t")
      out ++ [indent ++ " ".intercalate (words.filter (!·.isEmpty))]
  let (out, run) :=
    rows.foldl
      (fun (out, run) row =>
        if row.all isBlank then (flush out run ++ [row], []) else (out, run ++ [row]))
      (([] : List String), ([] : List String))
  flush out run

/-- The words of `chars`, the rows a refill is handed or gives back joined
by line feeds, by the test rule of `OperatorRow.derived`: each run of
characters that are neither blanks nor line feeds, as the index of its
first character and its length, in order. -/
def wordSpans (chars : List Char) : List (Nat × Nat) :=
  let (spans, current, _) :=
    chars.foldl
      (fun (spans, current, index) char =>
        if isBlank char || char == '\n' then
          ((match current with
            | some span => spans ++ [span]
            | none => spans),
            none, index + 1)
        else
          (spans,
            some
              (match current with
              | some (first, length) => (first, length + 1)
              | none => (index, 1)),
            index + 1))
      (([] : List (Nat × Nat)), (none : Option (Nat × Nat)), 0)
  match current with
  | some span => spans ++ [span]
  | none => spans

/-- The row of the operator `key` whose rule is `derivation`, derived from
the `y` row `row`, if `row`'s keys have a `y`: the same keys with their
first `y` replaced by `key`. The case and shift operators take exactly the
stretch `y` takes, none of them setting `linesOverBlanks` or `replaces`,
so what they leave follows from what `y` left:

- **A `y` row that gives up or breaks off** gives a row that does the same,
  with the cursor where `y`'s was.
- **The case operators.** From a character-wise `y` row with the register
  text `R` and the cursor `p`, the text from `p` on starts with `R`, which
  is mapped, and the cursor stays at `p`; when `R` starts with a line break
  that is not at `p`, a stretch that starts at a line's end, where normal
  state rests the cursor on the cell before it (`g k` to a shorter line),
  `R` is mapped from the cell after `p`. From a line-wise one, the rows
  from `p`'s, as many as `R` has line breaks, are mapped, their line
  breaks kept, and the cursor goes to the first row's start.
- **The shift operators** shift the rows the stretch touches by the rule of
  `shiftedLine`, which holds only for an indent under one unit, as every
  text the derived rows run on has: from a character-wise row the rows
  from `p`'s through that of `R`'s last character, or `p`'s alone for an
  empty `R`; from a line-wise row as for the case operators. The cursor
  goes to the first row's first non-blank.
- **The format operators** refill the rows the shift operators take by the
  rule of `refilledRows`, which holds only for texts whose refilled lines
  fit in 79 columns, as every text the derived rows run on does. `g q`'s
  cursor goes to the first non-blank of the last row the refilled rows
  take; `g w`'s stays on the character it was on before the keys, the
  `before` row's bar: where it was when the refill changes nothing or the
  bar is before the rows; after them, moved by the change in length; on a
  blank row among them, on the same column of the same blank row, the
  refill keeping each blank row and making none. Elsewhere inside them it
  goes by words (`wordSpans`), which a refill keeps in order: on a word's
  character, on the same character of the same word; on a blank or line
  feed after a word, on the space after that word in the refilled rows when
  one follows it on its line, else on the word's last character; in the
  indent of a paragraph's first row (the stretch's first, or one after a
  blank row), which the refill keeps, as far before that paragraph's first
  word as it was, whatever words come before it.
- **The filter operator** changes no text: the cursor goes to the first
  row's start, and the ex line's prompt holds the rows' range and `!`
  (`Evil.filterRange`). The echo area says nothing: the ex line opened
  over what the motion said, as a search's wrap warning.

The register is as it was, and the echo area says what `y`'s did. A rule
whose premise misstates where the stretch starts, as the cursor resting
on the cell before a line break does, is corrected here; a derived row the
editor fails is a real difference, written by hand in its place. -/
def OperatorRow.derived (key : String) (derivation : Derivation) (row : OperatorRow) :
    Option OperatorRow := do
  let tokens := row.keys.splitOn " "
  let at_ ← tokens.findIdx? (· == "y")
  let keys := " ".intercalate (tokens.take at_ ++ [key] ++ tokens.drop (at_ + 1))
  if row.gaveUp then
    return { row with keys }
  let register ← row.register
  let (before, after) ←
    match row.after.splitOn "|" with
    | [before, after] =>
      some (before, after)
    | _ =>
      none
  let first := breaksIn before
  let lines := (before ++ after).splitOn "\n"
  -- The last row the stretch touches.
  let last :=
    if register.linewise then first + breaksIn register.text - 1
    else first + breaksIn (String.ofList register.text.toList.dropLast)
  let rewritten (each : String → String) : List String :=
    lines.mapIdx fun index line => if first ≤ index && index ≤ last then each line else line
  -- The text with the bar written into the row `first`, at the column
  -- `column` gives for that row.
  let shown (lines : List String) (column : String → Nat) : String :=
    "\n".intercalate
      (lines.mapIdx fun index line =>
        if index == first then
          String.ofList (line.toList.take (column line)) ++ "|" ++
            String.ofList (line.toList.drop (column line))
        else line)
  let blanks (line : String) : Nat := (line.toList.takeWhile isBlank).length
  -- The text of `lines` with the bar at the character `index`.
  let barred (lines : List String) (index : Nat) : String :=
    let chars := ("\n".intercalate lines).toList
    String.ofList (chars.take index) ++ "|" ++ String.ofList (chars.drop index)
  -- Where the row `row` of `lines` starts, in characters.
  let rowStart (lines : List String) (row : Nat) : Nat :=
    (lines.take row).foldl (fun count line => count + line.length + 1) 0
  let after :=
    match derivation with
    | .case map =>
      if register.linewise then shown (rewritten map) fun _ => 0
      else
        -- A stretch that starts on a line break begins one cell after the
        -- cursor, which rests on the cell before it.
        let skip :=
          if !after.startsWith register.text && register.text.startsWith "\n" then 1 else 0
        before ++ "|" ++ String.ofList (after.toList.take skip) ++ map register.text ++
          String.ofList (after.toList.drop (skip + register.text.length))
    | .shift right => shown (rewritten (shiftedLine right)) blanks
    | .filter => shown lines fun _ => 0
    | .format keep =>
      let rows := refilledRows ((lines.drop first).take (last + 1 - first))
      let filled := lines.take first ++ rows ++ lines.drop (last + 1)
      if keep then
        let bar := (row.before.toList.findIdx? (· == '|')).getD 0
        let start := rowStart lines first
        let oldRows := (lines.drop first).take (last + 1 - first)
        let old := ("\n".intercalate oldRows).toList
        let new := ("\n".intercalate rows).toList
        let blankRow (line : String) : Bool := line.all isBlank
        let index :=
          if rows == oldRows || bar < start then bar
          else
            if bar ≥ start + old.length then bar + new.length - old.length
            else
              -- The row of the stretch the bar is on, and its column there.
              let barRow := ((old.take (bar - start)).filter (· == '\n')).length
              let column := bar - start - rowStart oldRows barRow
              let nth := ((oldRows.take barRow).filter blankRow).length
              let newRow := ((List.range rows.length).filter (blankRow <| rows.getD · ""))[nth]?
              let offset := bar - start
              let oldWords := wordSpans old
              let newWords := wordSpans new
              let wordsBefore := (oldWords.filter (·.1 < offset)).length
              match blankRow (oldRows.getD barRow ""), newRow with
              | true, some newRow => start + rowStart rows newRow + column
              | _, _ =>
                match
                  oldWords.findIdx? fun (first, length) =>
                    first ≤ offset && offset < first + length with
                | some word =>
                  -- On a word: the same character of the same word.
                  start + (newWords.getD word (0, 0)).1 + (offset - (oldWords.getD word (0, 0)).1)
                | none =>
                  -- In the indent of a paragraph's first row, the
                  -- stretch's first or one after a blank row: as far
                  -- before the paragraph's first word as it was.
                  let opens := barRow == 0 || blankRow (oldRows.getD (barRow - 1) "")
                  if opens && column < blanks (oldRows.getD barRow "") then
                    start + (newWords.getD wordsBefore (0, 0)).1 -
                      ((oldWords.getD wordsBefore (0, 0)).1 - offset)
                  else
                    let (first, length) := newWords.getD (wordsBefore - 1) (0, 0)
                    if new.getD (first + length) '\n' == ' ' then start + first + length
                    else start + first + length - 1
        barred filled index
      else
        let lastRow := first + rows.length - 1
        barred filled (rowStart filled lastRow + blanks (filled.getD lastRow ""))
  let prompt :=
    match derivation with
    | .filter => some (Evil.filterRange first last)
    | _ => none
  return { row with
      keys, after, register := none, prompt
      echo := if prompt.isSome then "" else row.echo }

/-- The rows of each operator of `derivedOperators` derived from the `y`
rows of `rows` (`OperatorRow.derived`), in the operators' order. -/
def derivedFromYank (rows : List OperatorRow) : List OperatorRow :=
  derivedOperators.flatMap fun (key, derivation) => rows.filterMap (·.derived key derivation)

/-- The operator keys of the default tables (`Vim.Default.operators`), each
as its tokens, the longest first. -/
def operatorKeyTokens : List (List String) :=
  (Vim.Default.operators.map fun (key, _) => key.splitOn " ").mergeSort fun a b =>
    a.length ≥ b.length

/-- The operator key of the default tables that `tokens` start with, the
longest that fits, and the tokens after it. -/
def splitOperator (tokens : List String) : Option (String × List String) :=
  operatorKeyTokens.findSome? fun key =>
    if tokens.take key.length == key then some (" ".intercalate key, tokens.drop key.length)
    else none

/-- The operator key of the default tables that `tokens` end with, the
longest that fits. -/
def operatorEnding (tokens : List String) : Option String :=
  operatorKeyTokens.findSome? fun key =>
    if key.length ≤ tokens.length && tokens.drop (tokens.length - key.length) == key then
      some (" ".intercalate key)
    else none

/-- What is wrong, if anything, with the keys `typed`, which end with the
operator `operator` acting, pressed from the byte offset `position` of a
text holding `contents` (the rules `operatorSweep` lists): a refusal said, a
cursor where normal state lets none rest after an operator that enters no
state, a text an operator that changes none changed, a change `u` does
not give back with the cursor where it was, and an unnamed register that
does not hold the same text, line-wise or not, as the newest entry of the
kill ring (both none for an operator that stored nothing), since every
yank and deletion pushes what it stores (`Evil.store`). -/
def sweptWrong (contents : String) (position : Nat) (operator : Vim.Operator) (typed : String) :
    Option String :=
  let what := s!"{typed} at {position} of {repr contents}"
  match
    (Loop.Driver.over evilHanded (fun _ => none) (evilState contents position)
        editorModel).toOption with
  | none => some s!"{what}: no driver"
  | some driver =>
    let after := evilFed driver typed
    let text := evilText after
    let head :=
      (evilSelection after).bind fun selection => selection.ranges[selection.primary]?.map (·.head)
    let refused := (after.loop.state.echo.splitOn "refused").length != 1
    let rests :=
      operator.enters.isSome ||
        match text, head with
        | some text, some head => restsWell text head
        | _, _ => false
    let kept := operator.changes || text == some contents
    let ended := if operator.enters.isSome then evilFed after "<Escape>" else after
    let undone :=
      text == some contents || evilShown (evilFed ended "u") == withBar contents position
    -- The unnamed register and the newest ring entry, as a text and whether
    -- it is line-wise.
    let unnamed := (after.loop.state.register? Evil.unnamed).map fun r => (r.text, r.linewise)
    let newest := (after.loop.state.kills.entry? 0).map fun e => (e.text, e.linewise)
    let ringed := unnamed == newest
    if !refused && rests && kept && undone && ringed then none
    else
      some
        s!"{what}: left {repr (evilShown after)}, echo {repr after.loop.state.echo}, undone to {repr (evilShown (evilFed ended "u"))}, unnamed register {repr unnamed}, newest ring entry {repr newest}"

end EvilTest
