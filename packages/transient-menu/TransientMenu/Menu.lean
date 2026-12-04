import Editor.Key.Notation
import Editor.Scene
import TransientApi

/-!
# The transient's menu, as text and faces

What the float of an open transient shows (`draw`, its text `render` and
its spans `spans`), pure: the title, then each group's title and its rows,
each infix's and then each suffix's (`infixRow`, `suffixRow`), stacked or
side by side ("Two layouts"). A row is indented under its group's title and
reads its key in key notation (`Key.notations`), padded to the widest key
of the transient, then its description; an infix's row then reads its
argument, its description padded to the widest infix description:

- a switch: `--switch`, whether it is on or off;
- an option: `--option=<value>` when it is set, `--option=` when it is
  not;
- an option set to a value it has words for (`Infix.label?`): the words
  alone, in place of `--option=<value>`;
- an unset option with a placeholder (`Infix.placeholder`): the
  placeholder, in place of `--option=`;
- a choice: exactly as an option, `--choice=<value>`, its words or its
  placeholder (`Infix.Kind.valued`), not magit's inline `[a|b|c]`, so the
  rows and their count are those of an option.

## Rows that do not apply

A row whose condition does not hold (`TransientApi.Condition`, "Conditional
rows" in the interface's module docs) is either not drawn or drawn
inactive (`Transient.infixShown`, `Transient.suffixShown`). A group whose
rows are all hidden is not drawn, its title neither (`drawnGroups`); a
group that declares no rows is drawn as its title alone. An inactive row
reads the text it has when it applies, its key, its description and its
argument pieces (argument, value or words, placeholder) each in
`transient.inactive-argument`, which says "not passed", and its padding
unfaced. The widths of the keys and descriptions are those of every row
declared, shown or not, so a row appearing moves no other.

Whether an argument is passed is told by its face, as magit tells it, not
by its text, so a switch's row's text stays the same when it is toggled.
An option's row's text changes with its value, and with words or a
placeholder it reads no `--option=` at all.

## Faces

A row is made of pieces (`pieced`), each with a face of the core's
vocabulary or none, as magit draws a transient:

- a key, of a suffix or an infix, is in `transient.key` (`keyFace`);
- an infix's argument that is passed, a switch that is on or a set
  option's `--option=`, is in `transient.argument` (`argumentFace`);
- one that is not passed, a switch that is off or an unset option's
  `--option=`, is in `transient.inactive-argument`
  (`inactiveArgumentFace`);
- a set option's value is in `transient.value` (`valueFace`), and so are
  the words of a labelled value, which stand for the whole argument;
- an unset option's placeholder is in `transient.inactive-argument`, as
  `--option=` would be.

The title, the groups' titles, the descriptions and the padding have no
face. A span is a range of bytes of the drawn text (`Drawn`), as a buffer's
spans are; none covers padding or a line break, and they come in text
order. Every shipped theme draws the argument's two faces apart; a config
theme that gives them the same colour draws a switch the same on and off.

## Two layouts

- **Stacked** (`render t chosen`): the title, then each group's title and
  its rows, a line each.
- **Side by side** (`render t chosen (columns := true)`), as magit draws a
  transient: the title, then every group's title on one line, then row `i`
  of every group on one line, each group's cell padded to its widest line
  (its title or a row) and two spaces, the last unpadded, a group with
  fewer rows leaving its cell blank, and trailing spaces trimmed. All the
  groups go in one band or none; stacked is the fallback.

With one group the two are the same text. This module does not choose:
it knows no column width, so the command that opens the menu asks the
display whether the side-by-side lines fit the frame's width
(`TransientMenu/Commands.lean`). Either layout writes as many lines as
`rowCount` says, which counts the groups and rows drawn: it changes with
the values chosen only when a value shows or hides a row, and then the
commands lay the menu out again (`drawnRows`); otherwise a redraw keeps the
float's height. A value wider than
the frame can still make a row wrap, and the menu's last row is then hidden
below the float until it is opened again.

## Help lines

With help on (`draw t chosen columns (help := true)`, the help key's mode,
`TransientMenu/Commands.lean`), each drawn row, an infix's or a suffix's,
whose long description (`Infix.help`, `Suffix.help`) is some text is
followed by a line of that text (`helpLine`), indented under the rows'
descriptions: two spaces, the widest key's width and two spaces. It has no
face, an inactive row's too. A hidden row adds no line, and a row with no
long description none. In either layout a help line is a line of its
group's cell like a row, so `rowCount` counts it with no rule of its own.
Help changes no row: which are drawn (`drawnRows`) is the same with it on or
off, and with it off every text, span and count is what it was before help
existed.

Pinned by `TransientMenuTest.menuChecks`.
-/

namespace TransientMenu

open Editor
open TransientApi

/-- The face of a suffix's or an infix's key ("Faces", in the module
docs). -/
def keyFace : FaceName :=
  ⟨"transient.key"⟩

/-- The face of an infix's argument that is passed. -/
def argumentFace : FaceName :=
  ⟨"transient.argument"⟩

/-- The face of an infix's argument that is not passed. -/
def inactiveArgumentFace : FaceName :=
  ⟨"transient.inactive-argument"⟩

/-- The face of a set option's value. -/
def valueFace : FaceName :=
  ⟨"transient.value"⟩

/-- The spaces that pad `text` to `width` characters. -/
def padding (width : Nat) (text : String) : String :=
  String.ofList (List.replicate (width - text.length) ' ')

/-- `text` padded with spaces to `width` characters. -/
def padded (width : Nat) (text : String) : String :=
  text ++ padding width text

/-- `spans` moved `offset` bytes on. -/
def shifted (offset : Nat) (spans : Array Decoration) : Array Decoration :=
  spans.map fun span =>
    { span with
      start := offset + span.start, stop := offset + span.stop }

/-- A row made of `pieces` ("Faces", in the module docs): their texts
joined, and a span of each piece with a face over its bytes, counted from
the row's start. -/
def pieced (pieces : Array (String × Option FaceName)) : String × Array Decoration :=
  pieces.foldl
    (fun (text, spans) (piece, face) =>
      let start := text.utf8ByteSize
      (text ++ piece,
        match face with
        | some face =>
          if piece.isEmpty then spans
          else spans.push { start, stop := start + piece.utf8ByteSize, face }
        | none => spans))
    ("", #[])

/-- The key string `key` as key notation writes it back: `- s` for `- s`,
`<Escape>` for `ESC`. A key string that is not keys is written as given. -/
def keyText (key : String) : String :=
  match Key.parse key with
  | .ok keys => Key.notations keys
  | .error _ => key

/-- The widest key of `t`, in key notation. -/
def keyWidth (t : Transient) : Nat :=
  (t.infixes.map (keyText ·.key) ++ t.suffixes.map (keyText ·.key)).foldl (max · ·.length) 0

/-- The widest description of `t`'s infixes. -/
def descriptionWidth (t : Transient) : Nat :=
  t.infixes.foldl (fun widest declared => max widest declared.description.length) 0

/-- The pieces of the argument of the infix `i` of `t`, `declared`, with
`chosen` (the module docs): the argument in the argument's face when it is
passed and in the inactive face when it is not, then a set option's value
in the value's face. An option set to a value it has words for reads the
words alone, in the value's face, and an unset option with a placeholder
reads the placeholder, in the inactive face. -/
def argumentPieces (t : Transient) (chosen : Chosen) (i : Nat) (declared : Infix) :
    Array (String × Option FaceName) :=
  if declared.kind.valued then
    match chosen.value? t i with
    | some value =>
      match declared.label? value with
      | some text => #[(text, some valueFace)]
      | none => #[(declared.argument, some argumentFace), (value, some valueFace)]
    | none => #[(declared.placeholder.getD declared.argument, some inactiveArgumentFace)]
  else
    match chosen.value? t i with
    | some _ => #[(declared.argument, some argumentFace)]
    | none => #[(declared.argument, some inactiveArgumentFace)]

/-- The pieces that start the row of the key `key` of `t`: the indent, the
key in the key's face, or in the inactive face for a row that is
`inactive`, and its padding. -/
def keyPieces (t : Transient) (key : String) (inactive : Bool := false) :
    Array (String × Option FaceName) :=
  let text := keyText key
  #[("  ", none), (text, some (if inactive then inactiveArgumentFace else keyFace)),
    (padding (keyWidth t) text ++ "  ", none)]

/-- `pieces` of a row that is `inactive` ("Faces", in the module docs): each
in the inactive face; as they are otherwise. -/
def inactivePieces (inactive : Bool) (pieces : Array (String × Option FaceName)) :
    Array (String × Option FaceName) :=
  if inactive then pieces.map fun (text, _) => (text, some inactiveArgumentFace) else pieces

/-- The row of the infix `i` of `t`, `declared`, with `chosen`: its key, its
description and its argument, in columns, with their spans. A row that does
not apply (`Transient.infixApplies`) reads the same, its key, description
and argument in the inactive face. -/
def infixRow (t : Transient) (chosen : Chosen) (i : Nat) (declared : Infix) :
    String × Array Decoration :=
  let inactive := !t.infixApplies chosen i
  pieced <|
    keyPieces t declared.key inactive ++ inactivePieces inactive #[(declared.description, none)] ++
      #[(padding (descriptionWidth t) declared.description ++ "  ", none)] ++
      inactivePieces inactive (argumentPieces t chosen i declared)

/-- The row of `suffix` of `t`: its key and its description, with the key's
span; a row that is `inactive` has its key and description in the inactive
face. -/
def suffixRow (t : Transient) (suffix : Suffix) (inactive : Bool := false) :
    String × Array Decoration :=
  pieced <| keyPieces t suffix.key inactive ++ inactivePieces inactive #[(suffix.description, none)]

/-- The help line of a row of `t` whose long description is `text` ("Help
lines", in the module docs): indented under the rows' descriptions, two
spaces, the widest key's width and two spaces, then `text`, unfaced. -/
def helpLine (t : Transient) (text : String) : String × Array Decoration :=
  (padded (keyWidth t + 4) "" ++ text, #[])

/-- `row`, then its help line when `help` is on and the row has a long
description (`helpLine`). -/
def withHelp (t : Transient) (help : Bool) (described : Option String)
    (row : String × Array Decoration) : Array (String × Array Decoration) :=
  match described with
  | some text => if help then #[row, helpLine t text] else #[row]
  | none => #[row]

/-- The rows of each group of `t` with `chosen` that are drawn
(`Transient.infixShown`, `Transient.suffixShown`), with their spans, in
order: each infix's and then each suffix's, the infixes and the suffixes
indexed across the groups in declaration order, each followed by its help
line when `help` is on and it has a long description. -/
def groupRows (t : Transient) (chosen : Chosen) (help : Bool := false) :
    Array (Array (String × Array Decoration)) :=
  Id.run do
    let mut groups := #[]
    let mut index := 0
    let mut suffixIndex := 0
    for group in t.groups do
      let mut rows := #[]
      for declared in group.infixes do
        if t.infixShown chosen index then
          rows := rows ++ withHelp t help declared.help (infixRow t chosen index declared)
        index := index + 1
      for suffix in group.suffixes do
        if t.suffixShown chosen suffixIndex then
          rows :=
            rows ++
              withHelp t help suffix.help (suffixRow t suffix !(t.suffixApplies chosen suffixIndex))
        suffixIndex := suffixIndex + 1
      groups := groups.push rows
    return groups

/-- The groups of `t` drawn with `chosen`, each its title and its lines drawn
(`groupRows`, with help lines when `help` is on), in order: a group whose
rows are all hidden is not drawn, and one that declares no rows is, its
title alone. -/
def drawnGroups (t : Transient) (chosen : Chosen) (help : Bool := false) :
    Array (String × Array (String × Array Decoration)) :=
  (t.groups.zip (groupRows t chosen help)).filterMap fun (group, rows) =>
    if rows.isEmpty && !(group.infixes.isEmpty && group.suffixes.isEmpty) then none
    else some (group.title, rows)

/-- Which rows of `t` are drawn with `chosen`: each infix's, then each
suffix's, in declaration order. The commands compare it to tell a redraw in
place from a re-layout. -/
def drawnRows (t : Transient) (chosen : Chosen) : Array Bool :=
  (Array.range t.infixes.size).map (t.infixShown chosen ·) ++
    (Array.range t.suffixes.size).map (t.suffixShown chosen ·)

/-- `text` without the spaces it ends with. -/
def trimmedRight (text : String) : String :=
  String.ofList (text.toList.reverse.dropWhile (· == ' ')).reverse

/-- The line `line` without the spaces it ends with, each of its spans
stopped at the trimmed text's end and a span left empty dropped. -/
def trimmedLine (line : String × Array Decoration) : String × Array Decoration :=
  let text := trimmedRight line.1
  let size := text.utf8ByteSize
  (text,
    line.2.filterMap fun span =>
      let stop := min span.stop size
      if span.start < stop then some { span with stop } else none)

/-- The lines of `t`'s menu stacked, with their spans: its title, then each
group's title and rows, with help lines when `help` is on. -/
def stackedLines (t : Transient) (chosen : Chosen) (help : Bool := false) :
    Array (String × Array Decoration) :=
  (drawnGroups t chosen help).foldl (fun lines (title, rows) => lines.push (title, #[]) ++ rows)
    #[(t.title, #[])]

/-- The lines of `t`'s menu with its groups side by side (the module docs,
"Two layouts"), with their spans: its title, the groups' titles on one
line, then row `i` of every group on line `i + 2`, each group's cell padded
to its widest line and two spaces, the last unpadded, a group with fewer
rows leaving its cell blank, and each line's trailing spaces trimmed. A
cell's spans are moved on by the bytes of the cells before it, its padding
counted in characters as its width is. A help line, when `help` is on, is
a line of its group's cell like a row. -/
def columnsLines (t : Transient) (chosen : Chosen) (help : Bool := false) :
    Array (String × Array Decoration) :=
  let cells := (drawnGroups t chosen help).map fun (title, rows) => #[(title, #[])] ++ rows
  let tallest := cells.foldl (fun tallest cell => max tallest cell.size) 0
  let last := cells.size - 1
  let line (row : Nat) : String × Array Decoration :=
    trimmedLine <|
      (cells.mapIdx fun index cell =>
            let (text, spans) := cell[row]?.getD ("", #[])
            if index == last then (text, spans)
            else
              (padded (cell.foldl (fun widest (text, _) => max widest text.length) 0 + 2) text,
                spans)).foldl
        (fun (line, lineSpans) (text, spans) =>
          (line ++ text, lineSpans ++ shifted line.utf8ByteSize spans))
        ("", #[])
  (List.range tallest).foldl (fun lines row => lines.push (line row)) #[(t.title, #[])]

/-- The menu drawn: its text and the spans of its faces. -/
structure Drawn where
  /-- The text, each line ended by a line break. -/
  text : String
  /-- The spans of the faces ("Faces", in the module docs), byte ranges of
  `text`, in text order. -/
  spans : Array Decoration
  deriving DecidableEq, Repr

/-- What the float of `t` shows with `chosen`, drawn: its lines, each ended
by a line break, stacked by default, or with its groups side by side when
`columns` says (the module docs, "Two layouts"), with help lines when `help`
is on ("Help lines"), and their spans, each line's moved on by the bytes of
the lines before it. -/
def draw (t : Transient) (chosen : Chosen) (columns : Bool := false) (help : Bool := false) :
    Drawn :=
  let lines := if columns then columnsLines t chosen help else stackedLines t chosen help
  lines.foldl
    (fun drawn (line, spans) =>
      { text := drawn.text ++ line ++ "\n"
        spans := drawn.spans ++ shifted drawn.text.utf8ByteSize spans })
    { text := "", spans := #[] }

/-- The text of `draw t chosen columns help`. -/
def render (t : Transient) (chosen : Chosen) (columns : Bool := false) (help : Bool := false) :
    String :=
  (draw t chosen columns help).text

/-- The spans of `draw t chosen columns help`. -/
def spans (t : Transient) (chosen : Chosen) (columns : Bool := false) (help : Bool := false) :
    Array Decoration :=
  (draw t chosen columns help).spans

/-- How many lines `render t chosen columns help` writes, counting the groups
and the lines drawn (`drawnGroups`), help lines included: the title and the
groups' titles' line and the tallest group's lines side by side, the title
alone when no group is drawn; the title and each group's title and lines
stacked. With no conditions it does not depend on `chosen`. -/
def rowCount (t : Transient) (chosen : Chosen) (columns : Bool) (help : Bool := false) : Nat :=
  let drawn := drawnGroups t chosen help
  let sizes := drawn.map (·.2.size)
  if columns then if drawn.isEmpty then 1 else 2 + sizes.foldl max 0
  else sizes.foldl (fun count size => count + 1 + size) 1

end TransientMenu
