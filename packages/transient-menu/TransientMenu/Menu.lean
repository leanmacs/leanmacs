import Editor.Key.Notation
import TransientApi

/-!
# The transient's menu, as text

What the float of an open transient shows (`render`), pure: the title, then
each group's title and its rows, each infix's and then each suffix's
(`infixRow`, `suffixRow`), stacked or side by side ("Two layouts"). A row is indented under its group's title and
reads its key in key notation (`Key.notations`), padded to the widest key
of the transient, then its description; an infix's row then reads its
value, its description padded to the widest infix description:

- a switch: `--switch (on)` or `--switch (off)`;
- an option: `--option=<value>` when it is set, `--option= (unset)` when
  it is not.

The values are text, with no faces of their own: a face is a name of the
core's vocabulary and every theme's, which this package does not grow.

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
`rowCount` says, which depends on the groups and their rows alone, never on
the values chosen, so a redraw keeps the float's height. A value wider than
the frame can still make a row wrap, and the menu's last row is then hidden
below the float until it is opened again.

Pinned by `TransientMenuTest.menuChecks`.
-/

namespace TransientMenu

open Editor
open TransientApi

/-- `text` padded with spaces to `width` characters. -/
def padded (width : Nat) (text : String) : String :=
  text ++ String.ofList (List.replicate (width - text.length) ' ')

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

/-- What the menu says of the value of the infix `i` of `t`, `declared`,
with `chosen` (the module docs). -/
def valueText (t : Transient) (chosen : Chosen) (i : Nat) (declared : Infix) : String :=
  match declared.kind, chosen.value? t i with
  | .switch, some _ => s!"{declared.argument} (on)"
  | .switch, none => s!"{declared.argument} (off)"
  | .option, some value => declared.argument ++ value
  | .option, none => s!"{declared.argument} (unset)"

/-- The row of the infix `i` of `t`, `declared`, with `chosen`: its key, its
description and its value, in columns. -/
def infixRow (t : Transient) (chosen : Chosen) (i : Nat) (declared : Infix) : String :=
  s!"  {padded (keyWidth t) (keyText declared.key)}  " ++
    s!"{padded (descriptionWidth t) declared.description}  {valueText t chosen i declared}"

/-- The row of `suffix` of `t`: its key and its description. -/
def suffixRow (t : Transient) (suffix : Suffix) : String :=
  s!"  {padded (keyWidth t) (keyText suffix.key)}  {suffix.description}"

/-- The rows of each group of `t` with `chosen`, in order: each infix's and
then each suffix's, the infixes indexed across the groups in declaration
order. -/
def groupRows (t : Transient) (chosen : Chosen) : Array (Array String) :=
  Id.run do
    let mut groups := #[]
    let mut index := 0
    for group in t.groups do
      let mut rows := #[]
      for declared in group.infixes do
        rows := rows.push (infixRow t chosen index declared)
        index := index + 1
      for suffix in group.suffixes do
        rows := rows.push (suffixRow t suffix)
      groups := groups.push rows
    return groups

/-- `text` without the spaces it ends with. -/
def trimmedRight (text : String) : String :=
  String.ofList (text.toList.reverse.dropWhile (· == ' ')).reverse

/-- The lines of `t`'s menu stacked: its title, then each group's title and
rows. -/
def stackedLines (t : Transient) (chosen : Chosen) : Array String :=
  (t.groups.zip (groupRows t chosen)).foldl
    (fun lines (group, rows) => lines.push group.title ++ rows) #[t.title]

/-- The lines of `t`'s menu with its groups side by side (the module docs,
"Two layouts"): its title, the groups' titles on one line, then row `i` of
every group on line `i + 2`, each group's cell padded to its widest line
and two spaces, the last unpadded, a group with fewer rows leaving its cell
blank, and each line's trailing spaces trimmed. -/
def columnsLines (t : Transient) (chosen : Chosen) : Array String :=
  let cells := (t.groups.zip (groupRows t chosen)).map fun (group, rows) => #[group.title] ++ rows
  let tallest := cells.foldl (fun tallest cell => max tallest cell.size) 0
  let last := cells.size - 1
  let line (row : Nat) : String :=
    trimmedRight <|
      String.join <|
        (cells.mapIdx fun index cell =>
              let text := cell[row]?.getD ""
              if index == last then text
            else padded (cell.foldl (fun widest text => max widest text.length) 0 + 2) text).toList
  (List.range tallest).foldl (fun lines row => lines.push (line row)) #[t.title]

/-- What the float of `t` shows with `chosen`: its lines, each ended by a
line break, stacked by default, or with its groups side by side when
`columns` says (the module docs, "Two layouts"). -/
def render (t : Transient) (chosen : Chosen) (columns : Bool := false) : String :=
  let lines := if columns then columnsLines t chosen else stackedLines t chosen
  String.join (lines.toList.map (· ++ "\n"))

/-- How many lines `render t chosen columns` writes, whatever `chosen`: the
title and the groups' titles' line and the tallest group's rows side by
side, the title alone for a transient of no group; the title and each
group's title and rows stacked. -/
def rowCount (t : Transient) (columns : Bool) : Nat :=
  let sizes := t.groups.map fun group => group.infixes.size + group.suffixes.size
  if columns then if t.groups.isEmpty then 1 else 2 + sizes.foldl max 0
  else sizes.foldl (fun count size => count + 1 + size) 1

end TransientMenu
