import Editor.Extension
import EvilApi

/-!
# Filling lines

The rule the format operators, Vim's `gq` and `gw` (`Evil/Operators.lean`,
"Filling lines"), refill lines by (`fill`), and the text width they fill to
(`Fill.width`). `fill` is pure: it is handed whole lines, without their
line breaks, and gives back the lines they are filled into.

- **Paragraphs are runs of lines that are not blank.** A blank line is
  empty or holds only spaces and tabs (`blanksOnly`), and is kept exactly
  as it is, between the paragraphs filled on either side of it.
- **A paragraph's indent is its first line's leading blanks**, and every
  line it is filled into starts with that indent. Emacs's adaptive fill,
  which can take the prefix from a paragraph's second line, is not
  followed, a recorded departure.
- **Words are the paragraph's runs of characters that are not blank**,
  split at spaces, tabs and the line breaks between its lines. They are
  packed greedily, one space between two, so that no line is wider than the
  width: a line's width is its indent's columns (`indentColumns`, a tab to
  the next multiple of `tabWidth`) and then one column for each character.
  A wide character is not measured as two, a recorded departure. A word
  that does not fit even at a line's start goes on a line of its own and is
  never broken.
- **Blanks are not kept**: trailing blanks go, and so do runs of several
  between words. Two spaces after a sentence's end (Emacs's
  `sentence-end-double-space`, Vim's `joinspaces`) are not built: one space
  always, a recorded departure.
- **Comment leaders are not recognised**: a comment is filled as text, as
  the phase defers comment-aware filling.

**The text width** (`Fill.width`) is the one value of `evil-api`'s setting
`EvilApi.textWidth`, which config gives at most once, at the extension
point `EvilApi.TextWidth`; with no value it is `EvilApi.defaultTextWidth`,
79, and a value of 0 reads as that default, as Vim reads `textwidth=0`.

Pinned by `EvilTest.evilFillChecks`.
-/

namespace Editor.Evil

/-- Whether `char` is a blank: a space or a tab, the two characters Vim's
rule for a deletion over lines names. -/
def isBlankChar (char : Char) : Bool :=
  char == ' ' || char == '\t'

/-- Whether `text` holds only blanks, a blank being a space or a tab, which
are the two characters Vim's rule for a deletion over lines names. -/
def blanksOnly (text : String) : Bool :=
  text.all isBlankChar

/-- The columns between tab stops a shift and a fill measure a tab by:
Vim's default `tabstop`, and the display's tab stop
(`Editor/Display/Model.lean`, `tabStop`). -/
def tabWidth : Nat :=
  8

/-- The width of the leading blanks `leading` in columns: a space is one,
and a tab goes to the next multiple of `tabWidth`. -/
def indentColumns (leading : String) : Nat :=
  leading.foldl
    (fun column char =>
      if char == '\t' then column + (tabWidth - column % tabWidth) else column + 1)
    0

/-- The words of `line`: its runs of characters that are not blank, in
order. -/
def wordsOf (line : String) : List String :=
  let (words, current) :=
    line.foldl
      (fun (words, current) char =>
        if isBlankChar char then (if current.isEmpty then words else words.push current, "")
        else (words, current.push char))
      ((#[] : Array String), "")
  (if current.isEmpty then words else words.push current).toList

/-- The lines one paragraph, the lines `paragraph`, none of them blank, is
filled into at `width` (the module docs): its first line's indent, then its
words packed greedily, one space between two. -/
def fillParagraph (width : Nat) (paragraph : List String) : List String :=
  let indent := String.ofList ((paragraph.headD "").toList.takeWhile isBlankChar)
  let start := indentColumns indent
  let (lines, current, _) :=
    (paragraph.flatMap wordsOf).foldl
      (fun (lines, current, column) word =>
        match current with
        | none => (lines, some (indent ++ word), start + word.length)
        | some line =>
          if column + 1 + word.length ≤ width then
            (lines, some (line ++ " " ++ word), column + 1 + word.length)
          else (lines.push line, some (indent ++ word), start + word.length))
      ((#[] : Array String), (none : Option String), 0)
  (match current with
    | some line => lines.push line
    | none => lines).toList

/-- The lines `lines`, given without their line breaks, refilled at
`width` (the module docs): each run of lines that are not blank is filled
as one paragraph (`fillParagraph`), and each blank line is kept as it
is. -/
def fill (width : Nat) (lines : List String) : List String :=
  let flush (out : Array String) (paragraph : Array String) : Array String :=
    if paragraph.isEmpty then out else out ++ (fillParagraph width paragraph.toList).toArray
  let (out, paragraph) :=
    lines.foldl
      (fun (out, paragraph) line =>
        if blanksOnly line then ((flush out paragraph).push line, #[])
        else (out, paragraph.push line))
      ((#[] : Array String), (#[] : Array String))
  (flush out paragraph).toList

namespace Fill

/-- The text width the format operators fill to (the module docs): the one
value config gave `EvilApi.textWidth`, a setting registered at most once,
or `EvilApi.defaultTextWidth` when there is none or it is 0. -/
def width : EditorM Nat := do
  match (← Extension.values EvilApi.TextWidth).back? with
  | some { columns } =>
    return if columns == 0 then EvilApi.defaultTextWidth else columns
  | none =>
    return EvilApi.defaultTextWidth

end Fill

end Editor.Evil
