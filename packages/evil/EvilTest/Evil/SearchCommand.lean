import Evil.SearchCommand
import EvilTest.Check

/-!
# Model tests: `Evil/SearchCommand.lean`

The model tests of `Evil/SearchCommand.lean`: `evilSearchCommandChecks`.
The root module `EvilTest.Model` runs them; its module doc says what each
shows.
-/

namespace EvilTest

open Editor
open Editor.Evil

/-- A part of a search line typed after `/`, with `pattern` and `offset`. -/
def slashPart (pattern : Option String) (offset : Option SearchOffset) : SearchPart :=
  { pattern, offset, forward := true }

/-- A part typed after `?`. -/
def questionPart (pattern : Option String) (offset : Option SearchOffset) : SearchPart :=
  { pattern, offset, forward := false }

/-- An offset of `kind` and `count`. -/
def offsetOf (kind : SearchOffset.Kind) (count : Int := 0) : Option SearchOffset :=
  some { kind, count }

/-- The rows of the search line's parse, Vim 9.1's `do_search` and
`skip_regexp` under `magic` (Table O of the vim-search roadmap's phase 5):
the line typed, the separator typed before it, and the line it is read as. -/
def searchLineRows : List (String × Char × SearchLine) :=
  let one (pattern : String) (offset : Option SearchOffset) : SearchLine :=
    { parts := #[slashPart (some pattern) offset] }
  [ -- A typed pattern with no offset sets none; an offset after a closing `/`.
    ("foo", '/', one "foo" (some {})), ("foo/", '/', one "foo" (some {})),
    ("foo/e", '/', one "foo" (offsetOf .last)), ("foo/e+1", '/', one "foo" (offsetOf .last 1)),
    ("foo/e-", '/', one "foo" (offsetOf .last (-1))), ("foo/e2", '/', one "foo" (offsetOf .last 2)),
    ("foo/s", '/', one "foo" (offsetOf .start)), ("foo/s2", '/', one "foo" (offsetOf .start 2)),
    ("foo/b-", '/', one "foo" (offsetOf .start (-1))),
    ("foo/b+2", '/', one "foo" (offsetOf .start 2)), ("foo/+", '/', one "foo" (offsetOf .line 1)),
    ("foo/-", '/', one "foo" (offsetOf .line (-1))), ("foo/3", '/', one "foo" (offsetOf .line 3)),
    ("foo/+0", '/', one "foo" (offsetOf .line 0)), ("foo/-9", '/', one "foo" (offsetOf .line (-9))),
    -- Anything after the offset that is not `;` is ignored.
    ("foo/x", '/', one "foo" (some {})), ("foo/ex", '/', one "foo" (offsetOf .last)),
    ("foo/e+1x", '/', one "foo" (offsetOf .last 1)),
    ("foo/e ;/bar", '/', one "foo" (offsetOf .last)),
    -- `;` counts only after a closing separator: then `/bar` is the offset
    -- `b` with junk after it.
    ("foo;/bar", '/', one "foo;" (offsetOf .start)),
    -- The empty line keeps the last pattern and its offset; `/` alone, the
    -- last pattern with no offset; `/e`, with a new one.
    ("", '/', { parts := #[slashPart none none] }),
    ("/", '/', { parts := #[slashPart none (some {})] }),
    ("/e", '/', { parts := #[slashPart none (offsetOf .last)] }),
    ("", '?', { parts := #[questionPart none none] }),
    -- `;` and a separator start another part, in that separator's direction.
    ("foo/;/bar", '/',
      { parts := #[slashPart (some "foo") (some {}), slashPart (some "bar") (some {})] }),
    ("bar/;?xx", '/',
      { parts := #[slashPart (some "bar") (some {}), questionPart (some "xx") (some {})] }),
    ("foo/e;/o", '/',
      { parts := #[slashPart (some "foo") (offsetOf .last), slashPart (some "o") (some {})] }),
    ("foo/+1;/baz", '/',
      { parts := #[slashPart (some "foo") (offsetOf .line 1), slashPart (some "baz") (some {})] }),
    ("foo/;/", '/', { parts := #[slashPart (some "foo") (some {}), slashPart none none] }),
    ("foo/;//e", '/',
      { parts := #[slashPart (some "foo") (some {}), slashPart none (offsetOf .last)] }),
    -- Anything but a separator after `;` ends the line with E386.
    ("foo/;x", '/',
      { parts := #[slashPart (some "foo") (some {})], error := some noSeparatorAfterSemicolon }),
    ("foo/;", '/',
      { parts := #[slashPart (some "foo") (some {})], error := some noSeparatorAfterSemicolon }),
    -- A backslash escapes the next character, and a collection holds the
    -- separator; an unclosed `[` takes the rest of the line.
    ("a\\/b/e", '/', one "a\\/b" (offsetOf .last)), ("[/]/e", '/', one "[/]" (offsetOf .last)),
    ("[/e", '/', one "[/e" (some {})), ("[]/]/e", '/', one "[]/]" (offsetOf .last)),
    ("[^]/]/e", '/', one "[^]/]" (offsetOf .last)),
    ("[[:alpha:]/]/e", '/', one "[[:alpha:]/]" (offsetOf .last)),
    ("[[=a=]/]/e", '/', one "[[=a=]/]" (offsetOf .last)),
    ("[a\\]/]/e", '/', one "[a\\]/]" (offsetOf .last)),
    ("[a-/]/e", '/', one "[a-/]" (offsetOf .last)),
    -- In a `?` line `\?` is a literal `?`, and `/` is no separator; in a
    -- `/` line `\?` stays.
    ("a\\?b?e", '?', { parts := #[questionPart (some "a?b") (offsetOf .last)] }),
    ("a/b?e", '?', { parts := #[questionPart (some "a/b") (offsetOf .last)] }),
    ("a\\?b/e", '/', one "a\\?b" (offsetOf .last)), ("a?b/e", '/', one "a?b" (offsetOf .last))]

/-- The checks of the search line's parse (`Evil/SearchCommand.lean`), pure. -/
def evilSearchCommandChecks : List Check :=
  [{  name :=
        "a search line is read as Vim 9.1 reads it: the pattern to its closing separator past escapes and collections, an offset of a line, a start or an end with its count, junk ignored, and further parts after ; and a separator, E386 after ; and anything else"
      run :=
        let wrong :=
          searchLineRows.filterMap fun (typed, separator, line) =>
            let got := SearchCommand.parse typed separator
            if got == line then none else some s!"{repr typed} read {repr got}"
        if wrong.isEmpty then pure true else throw (IO.userError ("; ".intercalate wrong)) },
    { name := "E386 is Vim's sentence, with its two spaces"
      run := pure <| noSeparatorAfterSemicolon == "E386: Expected '?' or '/'  after ';'" }]

end EvilTest
