import Evil.XmlTags
import EvilTest.Check

/-!
# Model tests: `Evil/XmlTags.lean`

The model tests of `Evil/XmlTags.lean`: `evilXmlTagChecks`. The root module
`EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor.Evil

/-- A tag as its rows write it: where it starts and stops in bytes, its
name, and whether it is a closing tag. -/
def tagRow (tag : XmlTag) : Nat × Nat × String × Bool :=
  (tag.start, tag.stop, tag.name, tag.closing)

/-- The tags `scanTags` reads in `contents`, as rows. -/
def scannedRows (contents : String) : List (Nat × Nat × String × Bool) :=
  (scanTags contents).toList.map tagRow

/-- The elements `pairTags` pairs in `contents`, each as its outer range
and its name. -/
def pairedRows (contents : String) : List (Nat × Nat × String) :=
  (pairTags (scanTags contents)).toList.map fun element =>
    (element.opening.start, element.closing.stop, element.opening.name)

/-- The outer ranges of the elements round the cell at byte `at` of
`contents`, innermost first. -/
def enclosingRows (contents : String) (at_ : Nat) : List (Nat × Nat) :=
  (enclosingTags (pairTags (scanTags contents)) at_ (at_ + 1)).map (·.outer)

/-- Whether each pair of `rows` holds, a text and what `read` makes of it;
a failure names each row that does not, with what it made. -/
def tagRows {α : Type} [BEq α] [Repr α] (read : String → α) (rows : List (String × α)) : IO Bool :=
  do
  let wrong :=
    rows.filterMap fun (contents, expected) =>
      let got := read contents
      if got == expected then none else some s!"{repr contents} read as {repr got}"
  unless wrong.isEmpty do
    throw (IO.userError ("; ".intercalate wrong))
  return true

/-- The checks of the tag scanner (`Evil/XmlTags.lean`), on strings alone,
each row written by hand from the rules in its module doc. -/
def evilXmlTagChecks : List Check :=
  [{  name :=
        "a tag is read from its < to its >: an opening tag, a closing tag with blanks before its >, attributes, a > inside a double- or single-quoted value, attributes across lines, a < inside a value, and offsets in bytes"
      run :=
        tagRows scannedRows
          [("<a>", [(0, 3, "a", false)]), ("</a>", [(0, 4, "a", true)]),
            ("</a >", [(0, 5, "a", true)]), ("<a b=\"c\">", [(0, 9, "a", false)]),
            ("<a t=\"1>2\">", [(0, 11, "a", false)]), ("<a t='1>2'>", [(0, 11, "a", false)]),
            ("<a\n  b=\"c\">", [(0, 11, "a", false)]), ("<a t=\"<b>\">", [(0, 11, "a", false)]),
            ("é<a>", [(2, 5, "a", false)]),
            ("x<a>y</a>", [(1, 4, "a", false), (5, 9, "a", true)])] },
    { name :=
        "what is not a tag is passed over: a < between blanks, a < at the end, <>, </>, a comment, a declaration, a processing instruction, and an opening tag whose quoted value never closes"
      run :=
        tagRows scannedRows
          [("a < b", []), ("a <", []), ("<>", []), ("</>", []), ("<!-- c -->", []),
            ("<!DOCTYPE html>", []), ("<?xml v?>", []), ("<a b=\"open>", []),
            ("a < <b>", [(4, 7, "b", false)]), ("<a<b>", [(2, 5, "b", false)])] },
    { name :=
        "a self-closing tag, its last non-blank before > a /, is read and skipped: <br/>, <br />, a / inside a quoted value before it; and an unquoted / inside an opening tag does not make it self-closing"
      run :=
        tagRows scannedRows
          [("<br/>", []), ("<br />", []), ("<img src=\"a/b\" />", []),
            ("<a href=x/y>", [(0, 12, "a", false)]),
            ("<a>x<br/>y</a>", [(0, 3, "a", false), (10, 14, "a", true)])] },
    { name :=
        "tags pair by one walk with a stack: nested elements, the same name nested, a free opener dropped, a free closer passed over, names compared ASCII case-insensitively, and a self-closing tag inside an element"
      run :=
        tagRows pairedRows
          [("<a><b></b></a>", [(3, 10, "b"), (0, 14, "a")]),
            ("<a><a></a></a>", [(3, 10, "a"), (0, 14, "a")]), ("<a><b></a>", [(0, 10, "a")]),
            ("<a></b></a>", [(0, 11, "a")]), ("<A></a>", [(0, 7, "A")]), ("<a></b>", []),
            ("<a>x<br/>y</a>", [(0, 14, "a")])] },
    { name :=
        "the elements round a cell are those whose outer range holds it, innermost first: on an opening tag's <, inside the inner element, on a closing tag's / and >, between the closing tags, on the outer closing tag's >, and none after the text's last element"
      run :=
        let text := "<a><b>xy</b></a>"
        tagRows (enclosingRows text ·.toNat!)
          [("0", [(0, 16)]), ("4", [(3, 12), (0, 16)]), ("6", [(3, 12), (0, 16)]),
            ("9", [(3, 12), (0, 16)]), ("11", [(3, 12), (0, 16)]), ("13", [(0, 16)]),
            ("15", [(0, 16)]), ("16", [])] },
    { name :=
        "an element's inner range is between its two tags and its outer range from the opening tag's < to after the closing tag's >"
      run :=
        pure <|
          (pairTags (scanTags "x<b>yz</b>")).toList.map
              (fun element => (element.outer, element.inner)) ==
            [((1, 10), (4, 6))] }]

end EvilTest
