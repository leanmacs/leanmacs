import Editor.Key.Notation
import TransientApi

/-!
# The transient's menu, as text

What the float of an open transient shows (`render`), pure: the title, then
each group's title, then its rows, each infix's and then each suffix's
(`infixRow`, `suffixRow`). A row is indented under its group's title and
reads its key in key notation (`Key.notations`), padded to the widest key
of the transient, then its description; an infix's row then reads its
value, its description padded to the widest infix description:

- a switch: `--switch (on)` or `--switch (off)`;
- an option: `--option=<value>` when it is set, `--option= (unset)` when
  it is not.

The values are text, with no faces of their own: a face is a name of the
core's vocabulary and every theme's, which this package does not grow.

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

/-- What the float of `t` shows with `chosen`: its title, then each group's
title and rows, a line each, every line ended. -/
def render (t : Transient) (chosen : Chosen) : String :=
  Id.run do
    let mut lines := #[t.title]
    let mut index := 0
    for group in t.groups do
      lines := lines.push group.title
      for declared in group.infixes do
        lines := lines.push (infixRow t chosen index declared)
        index := index + 1
      for suffix in group.suffixes do
        lines := lines.push (suffixRow t suffix)
    return String.join (lines.toList.map (· ++ "\n"))

end TransientMenu
