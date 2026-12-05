import Editor.Command
import Editor.Command.Call

/-!
# The vocabulary

The parts of speech of editing, as data that any input scheme can use
(`docs/design/keymaps-and-modes.md`, "Vocabulary"). The grammar belongs to
a scheme; the vocabulary belongs to everyone: the word motion is the same
value whether a scheme composes it as `dw`, as select-then-delete, or as
one command. This module names no scheme and no key. An input scheme names
an entry by its name, a `String`, and the entry is looked up when the
invocation runs.

Three parts of speech are here: the motion, the operator and the text
object.

## Motions

A motion (`Motion`) is a name and a function from where a cursor is
(`From`) to where it goes (`To`).

- **It answers the raw target**: the position the motion leads to, never
  clamped to where a cursor may rest. Which rule a cursor rests by is the
  caller's to choose ("Where a cursor rests", below), and an operator needs
  the raw target: a deletion to the next word's start on the last word
  wants the text's end.
- **It is told the rule its cursor rests by** (`From.rest`), so that a
  motion that chooses among places by where the cursor is can compare
  where the cursor will rest on each: a motion to a diagnostic that starts
  on a line break would otherwise find that start again from the cell the
  cursor rested on. Most motions do not read it.
- **No count is not a count of 1** (`From.count`, optional): a motion to a
  line reads a count as the line's number, so a count of 1 and no count
  differ. A motion that repeats reads none as 1.
- **A motion asks the text, and the display where a column or the rows a
  view shows are the display's, and changes nothing.** That is the entry's
  rule and no longer the type's: a motion's target is a command
  (`EditorM`), so that a motion whose column is the display's can ask the
  display for it, and one that goes to a row of its view (evil's `H`, `M`
  and `L`, `g j` and `g k`) can ask the rows its view (`From.view`) shows
  through the view's area (`Target.onArea`), and the type would let an
  entry edit the editor state or publish. No entry does. An entry that asks
  only the text is written over the text port and lifts.
- **The wanted column goes in and comes out as data** (`From.wanted`,
  `To.wanted`, a `WantedColumn` of the editor state, `Editor/State.lean`,
  "The wanted column"). A motion is not handed the window, so its caller
  hands it the column the view keeps, when that column still holds, and
  keeps for the view what the motion hands back, with the position the
  cursor comes to rest at. A vertical motion aims for the column it is
  handed and hands it back; a motion that hands back none makes the view
  keep none.
- **A motion that could not move may keep what was kept** (`To.unmoved`,
  which is `To.wanted` unless the motion says another): the column the
  view keeps when the cursor comes to rest where it started. It is a field
  of its own because a motion cannot tell that it did not move: its raw
  target may be a position the caller's resting rule brings back.

- **A motion says how an operator takes it** (`Motion.reach`, a `Reach`):
  up to its target (`exclusive`, which is the default), through the cell at
  its target (`inclusive`), or the whole lines of both ends (`lines`). Only
  an operator reads it.
- **Where a motion leads under an operator may be another place than where
  it leads a cursor** (`Motion.taken`, which answers a `Taken`): it is told
  whether the operator puts an insert in place of what it takes, and
  answers the position with the reach. By default it is `target` with the
  motion's `reach`, so a motion that leads an operator where it leads a
  cursor says nothing more.
- **A motion says when it could not be made** (`To.failed`, `Taken.failed`),
  as Vim fails a motion that has nowhere to go, or that has gone as far as
  it can with steps left over. An operator that waits for it is cancelled
  by its caller, which leaves the cursor at the position the motion
  answers (`packages/evil/Evil/Operators.lean`). The move command does not read
  it: the cursor goes to the target the motion answers.
- **A motion is told the window and the buffer it is made in**
  (`From.view`, `From.buffer`): the call's target's, which need not be the
  focused window, nor the only buffer over its text. A motion that reads a
  window's or a buffer's state, a mark, reads theirs.
- **A motion may lead out of its text** (`To.elsewhere`): a global mark in
  another buffer or a closed file. The move command goes there as a jump
  (`Editor/Jumps/Go.lean`, `Jumps.goTo`); under an operator the motion
  fails, as Vim's does.
- **A motion may take an argument** (`From.argument`): the character its
  key's next key named, for `f`, `t`, `F` and `T`. A motion that takes one
  and is given none fails where it is.
- **A motion says whether it is a jump** (`Motion.jumps`), as Vim's
  `jump-motions` are: the move command and the operate command record the
  place the cursor starts from in the window's jump list
  (`Editor/Jumps.lean`) when it did not fail, so a motion records nothing
  itself.
- **What is remembered between motions goes out as data too**: a find
  hands back the character find it made (`To.find`), and its caller keeps
  it as the last one (`EditorState.lastFind`), which `;` and `,` read from
  the editor state; a search hands back the search it made (`To.search`),
  kept as `EditorState.lastSearch`, which `n` and `N` read. A motion that
  has something for the echo area hands
  it back (`To.said`), and its caller says it. `Taken` carries both, and
  its default copies them from `To`.

## Where a cursor rests

Where the head of a selection may stay after a command is a rule
(`Rest`), applied to a raw target (`rested`). The rule is written once,
here, for every reader: evil's commands rest a head by it, reading which
rule holds off what the input scheme reports of the view
(`packages/evil/Evil.lean`, "Where a cursor rests", `restOf`), and a motion
told the rule (`From.rest`) asks it of the places it chooses among.

| Rule | Where the head may rest |
|---|---|
| `anywhere` | Any position, the text's end included |
| `offLineBreak` | A cell of its line that is not the line break, or the line break of an empty line |
| `onCell` | Any cell, a line break included |

For the two rules that are not `anywhere`, in order:

1. An empty text answers 0.
2. An offset at or past the text's length goes to the start of the last
   cell. So the head is never past the last cell, and never in the empty
   last row of a text that ends in a line feed, which has no cell.
3. An offset past its row's content, which is the position between a
   carriage return and its line feed, goes to where the content ends.
4. For `offLineBreak`, an offset on the line break of a row that has
   content goes back one cell.

The rule never moves an offset forward, and an offset it gives rests
where it is, so a caller that rests a motion's answer again changes
nothing. Pinned by `EvilTest.evilRestChecks`, from every position of a few
small texts, and by `LspTest.navigateChecks` over the places a diagnostic
starts.

## A motion may be contributed

`Motion` is an extension point (`Editor/Extension.lean`): a package's or
config's `setup` registers a motion with `Extension.add`, and binds keys to
it by its name with `bindMotion` (`Editor/Setup.lean`), which the registry
hands the input scheme to bind (`InputScheme.motion`,
`Editor/Config/Registry.lean`, "What a binding is bound to").

- **It is a choice by name** (`docs/design/extension-points.md`, "A hook,
  or a choice"): of the motions registered under one name, the latest is
  the one used, so config's motion of a package's name replaces the
  package's, and a reload that drops config's gives the package's back.
- **Its readers put the contributed motions over their own**: evil's move
  and operate commands look a name up among the motions registered here,
  latest first, before evil's compiled table
  (`packages/evil/Evil/Motions.lean`, `withContributed`), so a contributed
  motion of a compiled name runs in its place. The table is read when the
  command runs, so a reload's motions hold from the next key.
- **What one can be is whatever a `Motion` says**: its reach, its `taken`,
  whether it is a jump, what it says and whether it failed, a count from
  `From.count`, and a place elsewhere. A key bound to it by `bindMotion` is
  a plain motion's key to the scheme: under the Vim scheme it takes a
  count, waits for no argument, is an operator's target and moves in the
  visual states. A motion that takes a character or a prompt cannot be
  bound from `setup`, and no operator or text object can be contributed.

Pinned by `ModelTest.vocabularyChecks` (the point), `ModelTest.setupChecks`
and `ModelTest.registryChecks` (the binding), and
`EvilTest.evilContributedChecks` (what evil makes of one).

## Operators

An operator (`Operator`) is a name and what it does with what it is handed
(`act`, a command's body: a function of the call and of an `Operand`).

- **What an operator acts on is worked out by its caller** and handed to it
  as a stretch (`Stretch`): cells, as one extent of the text with the reach
  they were taken by, or whole lines, as the rows of the first and the
  last. What a motion, a doubled key or a selection amounts to is the
  caller's rule (`packages/evil/Evil/Operators.lean`), so an operator is written
  once for all three.
- **An operand also carries** the head the operator was called at, where a
  cursor that is left alone is to rest (`rest`), the register the call
  named, the selection from before the command (`before`), which an
  operator's edit carries so that an undo hands it back, and the name of
  the motion it was taken by (`motion`), none for a doubled operator, a
  selection and a text object.
- **Two flags say how the caller works the stretch out**, so that no caller
  matches on an operator's name: `replaces`, for an operator that puts an
  insert in place of what it takes, which a motion's `taken` is told; and
  `linesOverBlanks`, for one that takes whole lines where its cells run
  from a line's indent to the blanks at the end of a later line.

An operator's `act` is a command's body, so this module imports the
editor's port (`Editor/Command.lean`) and the call
(`Editor/Command/Call.lean`); it still names no scheme and no key.

## Text objects

A text object (`TextObject`) is a name and a function from where it is asked
from (`Within`) to what it covers (`Span`), or `none` where there is no
object, as Vim fails a text object.

- **It is asked from the head**, with the count, and in a visual state with
  the selection's other end (`Within.anchor`), since a visual state extends
  a selection that is wider than one cell where an operator takes the
  object afresh. Under an operator the anchor is none.
- **What it covers is a start and a stop with a reach** (`Span`): under an
  operator, from `start` up to `stop` when the reach is `exclusive`, and
  through the cell at `stop` when it is `inclusive`, which is Vim's own
  pair of an object's end and whether it is inclusive. An operator takes a
  span as it takes a motion's target from `start`, so Vim's rules for an
  exclusive end at a line's start and for a deletion over lines apply to
  it, as Vim applies them (`packages/evil/Evil/Operators.lean`, "What an operator
  takes"). In a visual state `start` is the selection's new anchor and
  `stop` its new head, or the cell before `stop` when the reach is
  `exclusive`; the two may be in either order.
- **Its function is a command** (`EditorM`), as a motion's target is, so
  that an object that asks more than the text has the same shape: the
  syntax tree's objects ask the text's kept text objects query
  (`packages/evil/Evil/TreeObjects.lean`). It changes nothing: the entry's rule, which its type does
  not enforce.

## Where an addition goes

| Addition | Where |
|---|---|
| A new motion | An entry, a `Motion` value, in the table its command looks names up in (`packages/evil/Evil/Motions.lean`); or, from a `setup`, a value at the point `Vocabulary.Motion` with its keys bound by `bindMotion` ("A motion may be contributed") |
| Something every motion is told of where it starts | A field of `From` |
| Something every motion says of where it leads | A field of `To`, with a default |
| How an operator takes a motion | The motion's `reach`, or its `taken` when the position differs too |
| Something every command that makes a motion does with it (record a jump) | A field of `Motion`, with a default, read by the move and the operate commands |
| A new operator | An entry, an `Operator` value, in the table its command looks names up in (`packages/evil/Evil/Operators.lean`) |
| Something every operator is told of what it acts on | A field of `Operand` |
| A new text object | An entry, a `TextObject` value, in the table its commands look names up in (`packages/evil/Evil/Objects.lean`) |
| Something every text object is told of where it is asked from | A field of `Within` |
| A new part of speech | A record here, beside `Motion`, `Operator` and `TextObject` |

Pinned through the motions that are entries, by
`EvilTest.evilMotionChecks`, through the operators that are, by
`EvilTest.evilOperatorChecks`, and through the text objects that are, by
`EvilTest.evilObjectChecks`.
-/

namespace Editor.Vocabulary

/-- Where the head of a selection may stay after a command ("Where a cursor
rests", in the module docs). -/
inductive Rest where
  /-- Any position, the text's end included. -/
  | anywhere
  /-- Any cell, a line break included. -/
  | onCell
  /-- A cell of its line that is not the line break, or the line break of an
  empty line. -/
  | offLineBreak
  deriving DecidableEq, Repr

/-- Where a head at `offset` of `text` rests under `rest` (the rule in the
module docs, "Where a cursor rests"). Refused with `badPosition` for an
offset below the text's length that is not a position. -/
def rested (rest : Rest) (text : TextId) (offset : Nat) : TextM Nat := do
  if rest == .anywhere then
    return offset
  let length ← text.byteLength
  if length == 0 then
    return 0
  let cell ←
    if offset ≥ length then
      text.motion .previousCell length
    else
      pure offset
  let content ← text.motion .lineEnd cell
  let cell := min cell content
  -- On the line break: of a row with content when the row starts before it.
  if rest == .offLineBreak && cell == content && (← text.motion .lineStart cell) < cell then
    text.motion .previousCell cell
  else
    return cell

/-- Where a motion starts, and how it was asked for. -/
structure From where
  /-- The position the cursor is at. -/
  head : Nat
  /-- The window the motion is made in: the call's target's, which need not
  be the focused window. A motion that reads a window's state reads this
  window's (`''` its previous-context mark). -/
  view : ViewId
  /-- The buffer that window shows: the call's target's. A motion that
  reads a buffer's state reads this buffer's (`'a` its marks), and does not
  find it by its text, which several buffers can share. -/
  buffer : BufferId
  /-- The count typed, if one was. None is not a count of 1. -/
  count : Option Nat := none
  /-- The wanted column the view keeps, when it still holds: when the cursor
  is where it was left when the column was kept. -/
  wanted : Option WantedColumn := none
  /-- The argument its key gave the motion, if it takes one: a character for
  `f`, a pattern for `/`. -/
  argument : Option String := none
  /-- The rule the caller rests the cursor by ("Where a cursor rests", in
  the module docs): where a cursor that goes where the motion leads comes
  to rest, which the motion may ask of the places it chooses among. Any
  position, by default, as an exclusive cursor rests. -/
  rest : Rest := .anywhere
  deriving DecidableEq, Repr

/-- A place outside the motion's text that a motion leads to
(`To.elsewhere`). -/
structure Elsewhere where
  /-- The place: held in another buffer, or in a closed file. -/
  place : Place
  /-- Whether the cursor goes to the first non-blank of its line, as `'`
  goes, or to the place itself, as `` ` `` goes. -/
  line : Bool
  deriving DecidableEq, Repr

/-- Where a motion leads. -/
structure To where
  /-- The raw target: the position the motion leads to, not clamped to where
  a cursor may rest. -/
  head : Nat
  /-- The wanted column the view is to keep with the cursor where it comes
  to rest; `none` to keep none. -/
  wanted : Option WantedColumn := none
  /-- The wanted column the view is to keep when the cursor comes to rest
  where it started: `wanted`, unless the motion says another. A motion
  that could not move may keep what was kept, and cannot tell by itself
  that it could not: where a cursor rests is its caller's rule. -/
  unmoved : Option WantedColumn := wanted
  /-- Whether the motion could not be made, as Vim fails a motion: an
  operator that waits for it is cancelled. A cursor is moved to `head` all
  the same. -/
  failed : Bool := false
  /-- What the echo area is to say of the motion, if anything: a warning,
  or why it failed. Its caller says it. -/
  said : Option String := none
  /-- The character find the motion made, for its caller to keep as the
  last one (`EditorState.lastFind`), which `;` and `,` repeat; `none` to
  keep the one there was. -/
  find : Option Find := none
  /-- The search the motion made, for its caller to keep as the last one
  (`EditorState.lastSearch`), which `n` and `N` repeat, and which shows its
  matches again after `:nohlsearch` (`Editor/State.lean`, "The search
  highlight"); `none` to keep the one there was. `n` and `N` hand back the
  last search as it was. -/
  search : Option Search := none
  /-- A line for its caller to add to the searches' history
  (`Prompt.searchHistory`, `Editor/State.lean`, "Histories"), as Vim's `*`
  and `#` add their pattern; `none` to add nothing. A search typed in the
  minibuffer is added by its prompt. -/
  history : Option HistoryEntry := none
  /-- A place in another buffer or in a closed file the motion leads to,
  which no head of this text is: a global mark's (`'A`). Its caller goes
  there as a jump; `none` for a motion that stays in its text. -/
  elsewhere : Option Elsewhere := none
  deriving DecidableEq, Repr

/-- How an operator takes the cells between the head and a motion's
target. -/
inductive Reach where
  /-- From the lower of the two up to, not including, the higher. -/
  | exclusive
  /-- From the lower of the two through the cell at the higher. -/
  | inclusive
  /-- The whole lines of both, and those between. -/
  | lines
  deriving DecidableEq, Repr

/-- Where a motion leads when an operator waits for it. -/
structure Taken where
  /-- The position the motion leads to, not clamped. -/
  head : Nat
  /-- How the operator takes what lies between. -/
  reach : Reach
  /-- Whether the motion could not be made: the operator is cancelled, and
  the cursor is left at `head`. -/
  failed : Bool := false
  /-- What the echo area is to say, as `To.said`. -/
  said : Option String := none
  /-- The character find the motion made, as `To.find`. -/
  find : Option Find := none
  /-- The search the motion made, as `To.search`. -/
  search : Option Search := none
  /-- The line to add to the searches' history, as `To.history`. -/
  history : Option HistoryEntry := none
  deriving DecidableEq, Repr

/-- A motion: its name, by which an input scheme's binding names it, and
where it leads from a position of a text. -/
structure Motion where
  /-- The motion's vocabulary name. -/
  name : String
  /-- Where the motion leads in `text` from where the cursor is. It asks the
  text, and the display where a column or the rows a view shows are the
  display's, and changes nothing: the entry's rule, which its type does not
  enforce. -/
  target : TextId → From → EditorM To
  /-- How an operator takes the motion. -/
  reach : Reach := .exclusive
  /-- Where the motion leads in `text` when an operator waits for it, told
  whether the operator puts an insert in place of what it takes: `target`
  with `reach`, unless the motion says another. It changes nothing, as
  `target` changes nothing. -/
  taken : Bool → TextId → From → EditorM Taken := fun _ text origin => do
    let to ← target text origin
    return {
        head := to.head, reach, failed := to.failed, said := to.said, find := to.find
        search := to.search, history := to.history }
  /-- Whether the motion is a jump (Vim's `jump-motions`): the command that
  makes it records the place it starts from in the window's jump list,
  unless it failed, with an operator or without. -/
  jumps : Bool := false
  deriving TypeName

/-- What an operator acts on. -/
inductive Stretch where
  /-- The cells of `extent`, taken by `reach`: an extent that is empty is no
  cell. -/
  | cells (extent : Extent) (reach : Reach)
  /-- The whole lines from the row `first` through the row `last`. -/
  | lines (first last : Nat)
  deriving DecidableEq, Repr

/-- What an operator is handed. -/
structure Operand where
  /-- What it acts on. -/
  stretch : Stretch
  /-- The head of the selection it was called at. -/
  head : Nat
  /-- Where an operator that changes no text leaves the cursor, before it is
  rested. -/
  rest : Nat
  /-- The register the call named; the empty name when it named none. -/
  register : String
  /-- The selection from before the command, which the operator's edit
  carries. -/
  before : Selection
  /-- The name of the motion the operand was taken by; none for a doubled
  operator, a selection and a text object. Plain data: what it means to an
  operator is the operator's rule. -/
  motion : Option String := none
  deriving DecidableEq, Repr

/-- An operator: its name, by which an input scheme's binding names it, and
what it does with what it is handed. -/
structure Operator where
  /-- The operator's vocabulary name. -/
  name : String
  /-- Whether it puts an insert in place of what it takes, which a motion's
  `taken` is told. -/
  replaces : Bool := false
  /-- Whether cells that run from a line's indent to the blanks at the end
  of a later line are whole lines for it. -/
  linesOverBlanks : Bool := false
  /-- What it does, as a command's body: a function of its call and of what
  it acts on. -/
  act : Call → Operand → EditorM Unit

/-- Where a text object is asked from. -/
structure Within where
  /-- The position the cursor is at: the selection's head. -/
  head : Nat
  /-- The count typed, if one was. None is not a count of 1. -/
  count : Option Nat := none
  /-- The selection's other end, in a visual state; none under an
  operator. -/
  anchor : Option Nat := none
  deriving DecidableEq, Repr

/-- What a text object covers ("Text objects", in the module docs). -/
structure Span where
  /-- Where it starts; in a visual state, the selection's new anchor. -/
  start : Nat
  /-- Where it stops: the position after it when the reach is `exclusive`,
  and its last cell when it is `inclusive`; in a visual state, the
  selection's new head, or the cell before it when exclusive. -/
  stop : Nat
  /-- How `stop` is read: `exclusive` or `inclusive`. -/
  reach : Reach := .exclusive
  deriving DecidableEq, Repr

/-- A text object: its name, by which an input scheme's binding names it,
and what it covers in a text. -/
structure TextObject where
  /-- The object's vocabulary name. -/
  name : String
  /-- What the object covers in `text`, asked from `within`; `none` where
  there is no object. It changes nothing: the entry's rule, which its type
  does not enforce. -/
  span : TextId → Within → EditorM (Option Span)

end Editor.Vocabulary
