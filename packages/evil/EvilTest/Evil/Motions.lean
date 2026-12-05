import Editor.Api
import Editor.Command
import Editor.Command.Call
import Editor.Command.Model
import Editor.Display
import Editor.Display.Model
import Editor.Extension
import Editor.InputScheme
import Editor.Invocation
import Editor.Job
import Editor.Loop.Driver
import Editor.Menu
import Editor.Package
import Editor.Program
import Editor.Scene
import Editor.Setup
import Editor.State
import Editor.Test.Hosted
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Test.Views
import Editor.Text
import Editor.Text.Model
import Editor.UndoTree
import Editor.Vocabulary
import Editor.Watch
import Editor.Watch.Model
import Evil
import Evil.Motions
import Evil.Vim
import Evil.Vim.Default
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.OperatorRows

/-!
# Model tests: `Evil/Motions.lean`

The model tests of `Evil/Motions.lean`: `evilMotionChecks`,
`evilFindChecks`, `evilSearchChecks` and `evilContributedChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- The counts every motion is swept with, as a move's invocation carries
one: 0, which is no count, a count of 1, a count inside most of the texts,
and one past every text. -/
def sweepCounts : List Nat :=
  [0, 1, 2, 99]

/-- Every motion of the vocabulary run by the move command, in normal
state, with each count of `sweepCounts`, from every position of a text
holding `contents` where a normal-state cursor may rest: for each, the
motion's name, the count, the position, and the selection the move left.
`none` when a move was refused. -/
def swept (contents : String) : Option (List (String × Nat × Nat × Selection)) :=
  let program : EditorM (List (String × Nat × Nat × Selection)) := do
    let mut moved := []
    for position in (List.range (contents.utf8ByteSize + 1)).filter (restsWell contents) do
      for motion in Evil.motions do
        for count in sweepCounts do
          let loop : EvilLoop := { state := ← evilState contents position }
          let stepped ←
            loop.invoke evilHanded
                { command := Vim.moveCommand, arguments := [.str motion.name, .nat count] }
          let some target := stepped.loop.state.focusedTarget? | throw .noSuchText
          moved := (motion.name, count, position, ← target.selection) :: moved
    return moved
  (program.runModel editorModel).1.toOption

/-- The rows of the oracle table for `h` and `l`
(`docs/design/keymaps-and-modes.md`, "Motions as built"): the keys, the
text before with the cursor as a bar, and the text after. -/
def leftRightRows : List (String × String × String) :=
  [("l", "a|bc", "ab|c"), ("l", "ab|c", "ab|c"), ("l", "ab|c\ndef", "ab|c\ndef"),
    ("1 l", "a|bc", "ab|c"), ("2 l", "|abcd", "ab|cd"), ("3 l", "|abcd", "abc|d"),
    ("5 l", "|abc", "ab|c"), ("l", "|\nabc", "|\nabc"), ("l", "a|b\r\ncd", "a|b\r\ncd"),
    ("h", "ab|c", "a|bc"), ("h", "|abc", "|abc"), ("h", "abc\n|def", "abc\n|def"),
    ("1 h", "ab|c", "a|bc"), ("2 h", "abc|d", "a|bcd"), ("2 h", "abc\nde|fg", "abc\n|defg"),
    ("5 h", "abc\nde|f", "abc\n|def"), ("l", "|", "|"), ("h", "|", "|"), ("l", "|\n", "|\n"),
    ("h", "|\n", "|\n")]

/-- The rows of the oracle table for `w`, `b` and `e`: a word beside a run
of punctuation, runs of blanks, an empty line, which stops `w` and `b` and
not `e`, a line of blanks only, leading blanks on the next line, the last
word with and without a final line feed, trailing blanks at the end, a
carriage return and line feed as the line break, counts inside and past the
text, the empty text and the text of one line feed, and one text with
letters outside ASCII that Vim and the editor both take for word
characters. -/
def wordRows : List (String × String × String) :=
  [("w", "foo |bar baz", "foo bar |baz"), ("1 w", "foo |bar baz", "foo bar |baz"),
    ("2 w", "|foo bar baz", "foo bar |baz"), ("w", "foo |bar", "foo ba|r"),
    ("w", "foo b|ar", "foo ba|r"), ("w", "foo ba|r", "foo ba|r"), ("w", "foo |bar\n", "foo ba|r\n"),
    ("w", "foo ba|r\n", "foo ba|r\n"), ("w", "|foo.bar  x", "foo|.bar  x"),
    ("3 w", "|foo.bar  x", "foo.bar  |x"), ("9 w", "|foo.bar  x", "foo.bar  |x"),
    ("9 w", "|ab cd ef", "ab cd e|f"), ("w", "|foo(bar)", "foo|(bar)"),
    ("w", "foo|(bar)", "foo(|bar)"), ("w", "foo(|bar)", "foo(bar|)"),
    ("3 w", "|foo(bar)", "foo(bar|)"), ("w", "|foo\n\nbar", "foo\n|\nbar"),
    ("w", "foo\n|\nbar", "foo\n\n|bar"), ("w", "|foo\n   \nbar", "foo\n   \n|bar"),
    ("w", "foo\n | \nbar", "foo\n  \n|bar"), ("2 w", "|ab cd\n  ef", "ab cd\n  |ef"),
    ("w", "a\n|\n", "a\n|\n"), ("w", "foo |bar\r\nbaz", "foo bar\r\n|baz"),
    ("w", "|héllo wörld", "héllo |wörld"), ("w", "|", "|"), ("w", "|\n", "|\n"),
    ("b", "foo b|ar", "foo |bar"), ("1 b", "foo b|ar", "foo |bar"), ("b", "foo |bar", "|foo bar"),
    ("b", "|foo bar", "|foo bar"), ("b", "foo\n\n|bar", "foo\n|\nbar"),
    ("b", "foo\n|\nbar", "|foo\n\nbar"), ("b", "foo\n   \n|bar", "|foo\n   \nbar"),
    ("b", "ab\n  |cd", "|ab\n  cd"), ("2 b", "foo.bar  |x", "foo|.bar  x"),
    ("9 b", "foo.bar  |x", "|foo.bar  x"), ("b", "foo(bar|)", "foo(|bar)"),
    ("b", "foo(|bar)", "foo|(bar)"), ("3 b", "foo(bar|)", "|foo(bar)"), ("b", "a\n|\n", "|a\n\n"),
    ("b", "foo\r\n|bar", "|foo\r\nbar"), ("b", "héllo w|örld", "héllo |wörld"), ("b", "|", "|"),
    ("b", "|\n", "|\n"), ("e", "|foo bar", "fo|o bar"), ("1 e", "|a b c d e", "a |b c d e"),
    ("e", "fo|o bar", "foo ba|r"), ("e", "foo ba|r", "foo ba|r"), ("e", "foo |bar\n", "foo ba|r\n"),
    ("e", "foo ba|r\n", "foo ba|r\n"), ("e", "fo|o\n\nbar", "foo\n\nba|r"),
    ("e", "fo|o\n   \nbar", "foo\n   \nba|r"), ("e", "a|b\n  cd", "ab\n  c|d"),
    ("e", "fo|o  ", "foo | "), ("e", "fo|o  \n", "foo | \n"),
    ("2 e", "|foo bar baz", "foo ba|r baz"), ("2 e", "|ab cd ef", "ab c|d ef"),
    ("3 e", "|a b c d e", "a b c |d e"), ("9 e", "|a b c d e", "a b c d |e"),
    ("9 e", "|ab cd ef", "ab cd e|f"), ("e", "|foo(bar)", "fo|o(bar)"),
    ("e", "fo|o(bar)", "foo|(bar)"), ("e", "foo|(bar)", "foo(ba|r)"), ("e", "a\n|\n", "a\n|\n"),
    ("e", "|héllo wörld", "héll|o wörld"), ("e", "|", "|"), ("e", "|\n", "|\n")]

/-- The rows of the oracle table for `W`, `B` and `E`, which go by runs of
characters that are not blank: with no count, with a count of 1, with a
count inside the text and with one past it, and on an empty line, which
stops `W` and `B` and not `E`. -/
def bigWordRows : List (String × String × String) :=
  [("W", "|foo.bar  x", "foo.bar  |x"), ("W", "|foo(bar) x", "foo(bar) |x"),
    ("W", "|a.b c.d e.f gh", "a.b |c.d e.f gh"), ("1 W", "|a.b c.d e.f gh", "a.b |c.d e.f gh"),
    ("2 W", "|a.b c.d e.f gh", "a.b c.d |e.f gh"), ("3 W", "|a.b c.d e.f gh", "a.b c.d e.f |gh"),
    ("9 W", "|a.b c.d e.f gh", "a.b c.d e.f g|h"),
    ("2 W", "|a.b c.d\n  e.f gh", "a.b c.d\n  |e.f gh"), ("W", "|foo\n\nbar", "foo\n|\nbar"),
    ("W", "|", "|"), ("W", "|\n", "|\n"), ("B", "foo.bar  |x", "|foo.bar  x"),
    ("B", "foo(bar) |x", "|foo(bar) x"), ("B", "a.b c.d e.f |gh", "a.b c.d |e.f gh"),
    ("1 B", "a.b c.d e.f |gh", "a.b c.d |e.f gh"), ("2 B", "a.b c.d e.f |gh", "a.b |c.d e.f gh"),
    ("2 B", "a.b c.d e.f g|h", "a.b c.d |e.f gh"), ("9 B", "a.b c.d e.f |gh", "|a.b c.d e.f gh"),
    ("B", "foo\n\n|bar", "foo\n|\nbar"), ("B", "|", "|"), ("B", "|\n", "|\n"),
    ("E", "|foo.bar  x", "foo.ba|r  x"), ("E", "|foo(bar) x", "foo(bar|) x"),
    ("E", "|a.b c.d e.f gh", "a.|b c.d e.f gh"), ("1 E", "|a.b c.d e.f gh", "a.|b c.d e.f gh"),
    ("2 E", "|a.b c.d e.f gh", "a.b c.|d e.f gh"), ("9 E", "|a.b c.d e.f gh", "a.b c.d e.f g|h"),
    ("9 E", "|a.b c.d e.f gh\n", "a.b c.d e.f g|h\n"), ("E", "fo|o\n\nbar", "foo\n\nba|r"),
    ("E", "|", "|"), ("E", "|\n", "|\n")]

/-- The rows of the oracle table for `0`, `^` and `$`: leading blanks, a
line of blanks only, an empty line, a count before `^`, which is ignored,
a `0` after a digit, which is part of a count, and for `$` a count, a count
past the last line, a count above 1 on the last line, which does not move,
an empty line as the start and as the target, a text that ends in a line
feed, and a carriage return and line feed as the line break. -/
def lineRows : List (String × String × String) :=
  [("0", "  a|bc", "|  abc"), ("0", "|abc", "|abc"), ("0", "abc\n  d|ef", "abc\n|  def"),
    ("0", "a\n|\nb", "a\n|\nb"), ("0", "ab\r\nc|d", "ab\r\n|cd"), ("0", "|", "|"),
    ("0", "|\n", "|\n"), ("1 0 l", "|abcdefghijklmno", "abcdefghij|klmno"),
    ("^", "  ab|c", "  |abc"), ("^", "|  abc", "  |abc"), ("3 ^", "  ab|c", "  |abc"),
    ("^", "|abc", "|abc"), ("^", "abc\n  de|f", "abc\n  |def"), ("^", "| \t ", " \t| "),
    ("^", "| \t \nx", " \t| \nx"), ("^", "a\n|\nb", "a\n|\nb"), ("^", "|", "|"),
    ("^", "|\n", "|\n"), ("$", "|abc\ndef", "ab|c\ndef"), ("$", "a|bc", "ab|c"),
    ("$", "ab|c", "ab|c"), ("1 $", "|abc\ndef\nghi", "ab|c\ndef\nghi"),
    ("2 $", "|abc\ndef\nghi", "abc\nde|f\nghi"), ("3 $", "|abc\ndef\nghi", "abc\ndef\ngh|i"),
    ("2 $", "|abc\ndef", "abc\nde|f"), ("5 $", "|abc\ndef\n", "abc\nde|f\n"),
    ("2 $", "abc\n|def", "abc\n|def"), ("2 $", "abc\nde|f\n", "abc\nde|f\n"),
    ("$", "|\nabc", "|\nabc"), ("2 $", "|abc\n\nghi", "abc\n|\nghi"),
    ("$", "a|b\r\ncd", "a|b\r\ncd"), ("2 $", "|ab\r\ncd", "ab\r\nc|d"), ("$", "|", "|"),
    ("$", "|\n", "|\n")]

/-- The rows of the oracle table for `j` and `k` with one key: one line,
a count of 1, a count inside the text, a count past the last line and the
first, the last line and the first line, a shorter line and an empty line
as the target, the last line of a text that ends in a line feed, a
carriage return and line feed as the line break, and characters of two
bytes before the cursor, where the column aimed for is the cursor's in
cells and its column in bytes is another. Those characters are one display
column wide, so Vim's column is the same. -/
def verticalRows : List (String × String × String) :=
  [("j", "abc|d\nx\nabcd", "abcd\n|x\nabcd"), ("k", "abcd\nx\nabc|d", "abcd\n|x\nabcd"),
    ("j", "hé|llo\nworld", "héllo\nwo|rld"), ("k", "abcdef\néö|x", "ab|cdef\néöx"),
    ("2 j", "é|bc\ndef\nghi", "ébc\ndef\ng|hi"),
    ("1 j", "a|b\ncd\nef\ngh\nij", "ab\nc|d\nef\ngh\nij"),
    ("2 j", "a|b\ncd\nef\ngh\nij", "ab\ncd\ne|f\ngh\nij"),
    ("3 j", "a|b\ncd\nef\ngh\nij", "ab\ncd\nef\ng|h\nij"),
    ("2 j", "a|b\ncd\nef\ngh\nij\n", "ab\ncd\ne|f\ngh\nij\n"),
    ("5 j", "abc|d\nx\nabcd", "abcd\nx\nabc|d"),
    ("1 k", "ab\ncd\nef\ng|h\nij", "ab\ncd\ne|f\ngh\nij"),
    ("2 k", "ab\ncd\nef\ng|h\nij", "ab\nc|d\nef\ngh\nij"),
    ("3 k", "ab\ncd\nef\ngh\ni|j", "ab\nc|d\nef\ngh\nij"),
    ("5 k", "abcd\nx\nabc|d", "abc|d\nx\nabcd"), ("j", "abcd\nx\nab|cd", "abcd\nx\nab|cd"),
    ("k", "ab|cd\nx", "ab|cd\nx"), ("j", "ab|cd\nxyz\n", "abcd\nxy|z\n"),
    ("j", "abcd\nxy|z\n", "abcd\nxy|z\n"), ("j", "ab|cd\n\nabcd", "abcd\n|\nabcd"),
    ("j", "abcd\n|\nabcd", "abcd\n\n|abcd"), ("k", "ab\r\n|cd", "|ab\r\ncd"),
    ("j", "a|b\r\ncd", "ab\r\nc|d"), ("j", "|", "|"), ("k", "|", "|"), ("j", "|\n", "|\n"),
    ("k", "|\n", "|\n")]

/-- The rows of the oracle table for the wanted column, each a sequence of
keys: `j` and `k` return to the column they started in across a shorter
line and across an empty one; a count aims for the same column; an `h`, an
`l`, a `j` or a `k` that cannot move keeps the column; a horizontal motion
that moves, and `0`, `^`, `w` and `e` whether they move or not, keep none,
so the next vertical motion aims for the cursor's own column; `$` keeps
the line's end, also when it does not move; and the column kept from a
cursor with a character of two bytes before it is its column in cells. -/
def wantedRows : List (String × String × String) :=
  [("j k", "abc|d\nx\nabcd", "abc|d\nx\nabcd"), ("j j", "abc|d\nx\nabcd", "abcd\nx\nabc|d"),
    ("j k", "hé|llo\nx\nhéllo", "hé|llo\nx\nhéllo"),
    ("j j", "hé|llo\nx\nworld", "héllo\nx\nwo|rld"), ("j j", "abc|d\n\nabcd", "abcd\n\nabc|d"),
    ("j j", "ab|cd\nxyz\n", "abcd\nxy|z\n"),
    ("2 j 2 j", "ab|cd\nx\nabcd\ny\nabcd", "abcd\nx\nabcd\ny\nab|cd"),
    ("j 2 j", "ab|cd\nx\nabcd\ny\nabcd", "abcd\nx\nabcd\n|y\nabcd"),
    ("j 3 j", "ab|cd\nx\nabcd\ny\nabcd", "abcd\nx\nabcd\ny\nab|cd"),
    ("k 2 k", "abcd\nx\nabcd\ny\nab|cd", "abcd\n|x\nabcd\ny\nabcd"),
    ("k 3 k", "abcd\nx\nabcd\ny\nab|cd", "ab|cd\nx\nabcd\ny\nabcd"),
    ("j h j", "abc|d\nx\nabcd", "abcd\nx\nabc|d"), ("j l j", "abc|d\nx\nabcd", "abcd\nx\nabc|d"),
    ("k j", "abc|d\nx\nabcd", "abcd\n|x\nabcd"), ("j h j", "abc|d\nxy\nabcd", "abcd\nxy\n|abcd"),
    ("j 0 j", "abc|d\n\nabcd", "abcd\n\n|abcd"), ("j ^ k", "abc|d\nx\nabcd", "|abcd\nx\nabcd"),
    ("j w j", "abc|d\nx\nabcd\nabcd", "abcd\nx\nabcd\n|abcd"),
    ("j e k", "abc|d\nx\nabcd", "abcd\n|x\nabcd"),
    ("$ j j", "|abc\nde\nabcdef", "abc\nde\nabcde|f"),
    ("$ j j k", "|abc\nde\nabcdef", "abc\nd|e\nabcdef"), ("2 $ k", "abc\n|def", "ab|c\ndef")]

/-- The rows of the oracle table for the display column `j` and `k` aim
for, each Vim 9.1's result with a tab stop of 8: the cursor after a tab and
after one and two wide characters, going down and going up; a column that
falls inside a tab and inside a wide character, and one just past each;
`j` then `k` across a line with a tab, and across a shorter line with a tab
and with a wide character before the cursor; a count; the head of a visual
selection; and `$` before, onto a line with a tab. -/
def displayColumnRows : List (String × String × String) :=
  [("j", "a\t|b\n0123456789", "a\tb\n01234567|89"), ("k", "0123456789\na\t|b", "01234567|89\na\tb"),
    ("j", "世|b\n0123456789", "世b\n01|23456789"), ("k", "0123456789\n世|b", "01|23456789\n世b"),
    ("j", "世界|b\n0123456789", "世界b\n0123|456789"), ("k", "0123456789\n世界|b", "0123|456789\n世界b"),
    ("j", "0123|456789\na\tb", "0123456789\na|\tb"),
    ("j", "01234567|89\na\tb", "0123456789\na\t|b"), ("j", "0|123456789\na世b", "0123456789\na|世b"),
    ("j", "01|23456789\na世b", "0123456789\na|世b"), ("j", "012|3456789\na世b", "0123456789\na世|b"),
    ("j k", "0123|456789\na\tb", "0123|456789\na\tb"),
    ("j k", "a\t|b\nxy\n0123456789", "a\t|b\nxy\n0123456789"),
    ("j j", "a\t|b\nxy\n0123456789", "a\tb\nxy\n01234567|89"),
    ("j j k k", "a\t|b\nxy\n0123456789", "a\t|b\nxy\n0123456789"),
    ("j k", "a世|b\nx\n0123456789", "a世|b\nx\n0123456789"),
    ("j j", "a世|b\nx\n0123456789", "a世b\nx\n012|3456789"),
    ("j j k k", "a世|b\nx\n0123456789", "a世|b\nx\n0123456789"),
    ("2 j", "a\t|b\nxy\n0123456789", "a\tb\nxy\n01234567|89"),
    ("v j", "a\t|b\n0123456789", "a\tb\n01234567|89"),
    ("$ j j", "|abc\nde\nc\td", "abc\nde\nc\t|d")]

/-- The rows of the oracle table for `g g` and `G`: no count, a count as
the line's number, from 1, a number past the last line, a text that ends
in a line feed, whose last line is the line before its end, leading
blanks, an empty line and a line of blanks only as the target, a text of
one line, and that neither keeps a wanted column. -/
def toLineRows : List (String × String × String) :=
  [("G", "a|bcd\n  xyz\n", "abcd\n  |xyz\n"), ("G", "a\nb\n  c|c\nd\n", "a\nb\n  cc\n|d\n"),
    ("G", "ab|c", "|abc"), ("1 G", "a\nb\n  c|c\nd", "|a\nb\n  cc\nd"),
    ("2 G", "a\nb\n  c|c\nd", "a\n|b\n  cc\nd"), ("9 9 G", "a\nb\n  c|c\nd", "a\nb\n  cc\n|d"),
    ("4 G", "a|b\ncd", "ab\n|cd"), ("2 G", "ab\n\n|cd", "ab\n|\ncd"),
    ("2 G", "ab\n   \n|cd", "ab\n  | \ncd"), ("G", "a|b\r\n  cd", "ab\r\n  |cd"), ("G", "|", "|"),
    ("G", "|\n", "|\n"), ("g g", "abcd\n  x|yz", "|abcd\n  xyz"), ("g g", "  a|b\ncd", "  |ab\ncd"),
    ("g g", "ab|c", "|abc"), ("1 g g", "a\nb\n  c|c\nd", "|a\nb\n  cc\nd"),
    ("3 g g", "a\nb\n  c|c\nd", "a\nb\n  |cc\nd"), ("9 9 g g", "a\nb\n  c|c\nd", "a\nb\n  cc\n|d"),
    ("9 9 g g", "a\nb\n  c|c\nd\n", "a\nb\n  cc\n|d\n"), ("g g", "|", "|"), ("g g", "|\n", "|\n"),
    ("j G k k", "abc|d\nx\nabcd", "|abcd\nx\nabcd")]

/-- The rows of the oracle table for `g e` and `g E`: back to the end of
the word, or the WORD, before, from inside a word and from its start, with
a count of 1, a count inside the text and one past it, which goes to the
text's start; punctuation as a word of its own and inside a WORD; an empty
line, which stops them, and a line of blanks only, which does not; the
text's start, where they do not move; a carriage return and line feed as
the line break; the empty text and the text of one line feed; and letters
outside ASCII that Vim and the editor both take for word characters. -/
def wordEndBackwardRows : List (String × String × String) :=
  [("g e", "foo ba|r", "fo|o bar"), ("g e", "foo |bar", "fo|o bar"),
    ("1 g e", "foo ba|r", "fo|o bar"), ("2 g e", "foo bar ba|z", "fo|o bar baz"),
    ("9 g e", "foo bar ba|z", "|foo bar baz"), ("g e", "foo.ba|r", "foo|.bar"),
    ("g E", "foo.ba|r", "|foo.bar"), ("g E", "a.b c.|d", "a.|b c.d"),
    ("2 g E", "a.b c.d e.|f", "a.|b c.d e.f"), ("g e", "foo\n\n|bar", "foo\n|\nbar"),
    ("g e", "foo\n|\nbar", "fo|o\n\nbar"), ("g e", "foo\n   \nb|ar", "fo|o\n   \nbar"),
    ("g e", "|foo", "|foo"), ("g E", "|foo", "|foo"), ("g e", "ab\r\n|cd", "a|b\r\ncd"),
    ("g e", "héllo w|örld", "héll|o wörld"), ("g e", "|", "|"), ("g e", "|\n", "|\n"),
    ("g E", "|", "|"), ("g E", "|\n", "|\n")]

/-- The rows of the oracle table for `g _`: the line's last character that
is not a blank, with trailing blanks and with none, from before it and on
it; a line of blanks only, where it goes to the line's start; with a count
the line that many lines less one below, the last line when the text has
fewer, and from the last line with a count above 1 no move; an empty line;
a carriage return and line feed as the line break; the empty text and the
text of one line feed; and that it keeps no wanted column, so a `j` after
it aims for the column it rests in and not for the line's end. -/
def lastNonBlankRows : List (String × String × String) :=
  [("g _", "a|bc  ", "ab|c  "), ("g _", "|abc", "ab|c"), ("g _", "  ab|c \t", "  ab|c \t"),
    ("g _", "|  ", "|  "), ("1 g _", "|abc ", "ab|c "), ("2 g _", "|ab\ncd  \nef", "ab\nc|d  \nef"),
    ("9 g _", "|ab\ncd  \n", "ab\nc|d  \n"), ("2 g _", "ab\nc|d", "ab\nc|d"),
    ("g _", "a\n|\nb", "a\n|\nb"), ("g _", "a|b \r\ncd", "a|b \r\ncd"), ("g _", "|", "|"),
    ("g _", "|\n", "|\n"), ("g _ j", "a|bc  \nabcdefgh", "abc  \nab|cdefgh")]

/-- The rows of the oracle table for `+`, `RET`, `-` and `_`: to the first
character that is not a blank of the line below, the line above, and with
`_` this line, or with a count that many lines (that many less one for
`_`), stopped at the last line and at the first; on the last line `+`
does not move, nor `_` with a count above 1, and on the first `-` does not;
an empty line and a line of blanks only as the target, where the cursor
rests on its last blank; the last line of a text that ends in a line feed;
a carriage return and line feed as the line break; the empty text and the
text of one line feed; and that none keeps a wanted column. -/
def lineFirstNonBlankRows : List (String × String × String) :=
  let forward (key : String) : List (String × String × String) :=
    [(key, "a|b\n  cd\nef", "ab\n  |cd\nef"), ("1 " ++ key, "a|b\n  cd\nef", "ab\n  |cd\nef"),
      ("2 " ++ key, "|ab\ncd\n  ef", "ab\ncd\n  |ef"),
      ("9 " ++ key, "|ab\ncd\n  ef", "ab\ncd\n  |ef"), (key, "ab\nc|d", "ab\nc|d"),
      (key, "|ab\n\ncd", "ab\n|\ncd"), (key, "|ab\n   \ncd", "ab\n  | \ncd"),
      (key, "|ab\ncd\n", "ab\n|cd\n"), (key, "ab\n|cd\n", "ab\n|cd\n"),
      (key, "a|b\r\n  cd", "ab\r\n  |cd"), (key, "|", "|"), (key, "|\n", "|\n"),
      (key ++ " j", "abc|d\n  xy\nabcd", "abcd\n  xy\nab|cd")]
  forward "+" ++ forward "RET" ++
    [("-", "  ab\nc|d", "  |ab\ncd"), ("1 -", "  ab\nc|d", "  |ab\ncd"),
      ("2 -", "  ab\ncd\ne|f", "  |ab\ncd\nef"), ("9 -", "  ab\ncd\ne|f", "  |ab\ncd\nef"),
      ("-", "a|b\ncd", "a|b\ncd"), ("-", "ab\n\n|cd", "ab\n|\ncd"),
      ("-", "  ab\r\nc|d", "  |ab\r\ncd"), ("-", "|", "|"), ("-", "|\n", "|\n"),
      ("- k", "abcd\n  xy\nabc|d", "ab|cd\n  xy\nabcd"), ("_", "  ab|c", "  |abc"),
      ("1 _", "  ab|c", "  |abc"), ("_", "|  abc", "  |abc"), ("2 _", "|ab\n  cd", "ab\n  |cd"),
      ("9 _", "|ab\n  cd", "ab\n  |cd"), ("2 _", "ab\nc|d", "ab\nc|d"), ("_", "| \t ", " \t| "),
      ("_", "a\n|\nb", "a\n|\nb"), ("_", "ab\r\n  c|d", "ab\r\n  |cd"), ("_", "|", "|"),
      ("_", "|\n", "|\n"), ("_ j", "  ab|c\nabcde", "  abc\nab|cde")]

/-- The rows of the oracle table for `|`: the line's start with no count
and with a count of 1, the column a count names, from 1, before the cursor
and after it, where the line's content ends when it is shorter, an empty
line, the last line, cells and not bytes, so a character of several bytes
is one column, and a tab one column (a recorded departure: Vim counts
screen columns), the empty text and the text of one line feed, and the
column `j` aims for after it, the one the cursor rests in rather than the
count's (a recorded departure: Vim keeps the count's). -/
def columnRows : List (String × String × String) :=
  [("|", "abc|def", "|abcdef"), ("1 |", "abc|def", "|abcdef"), ("5 |", "|abcdefg", "abcd|efg"),
    ("5 |", "abcdef|g", "abcd|efg"), ("9 |", "|abc", "ab|c"), ("2 |", "ab\n|\ncd", "ab\n|\ncd"),
    ("3 |", "ab\nc|d", "ab\nc|d"), ("2 |", "ab\n|cd\nef", "ab\nc|d\nef"), ("2 |", "|é😀x", "é|😀x"),
    ("3 |", "|é😀x", "é😀|x"), ("2 |", "|\tx", "\t|x"), ("2 |", "a|b\r\ncd", "a|b\r\ncd"),
    ("|", "|", "|"), ("|", "|\n", "|\n"), ("9 | j", "|abc\nabcdefghij", "abc\nab|cdefghij")]

/-- Rows for every motion key from an empty line between two lines: where
Vim's motion puts the cursor, which for the motions along the line is
where it is. -/
def emptyLineRows : List (String × String × String) :=
  let here := "ab\n|\ncd"
  [("h", here, here), ("2 h", here, here), ("l", here, here), ("2 l", here, here),
    ("j", here, "ab\n\n|cd"), ("2 j", here, "ab\n\n|cd"), ("k", here, "|ab\n\ncd"),
    ("2 k", here, "|ab\n\ncd"), ("w", here, "ab\n\n|cd"), ("b", here, "|ab\n\ncd"),
    ("e", here, "ab\n\nc|d"), ("W", here, "ab\n\n|cd"), ("B", here, "|ab\n\ncd"),
    ("E", here, "ab\n\nc|d"), ("0", here, here), ("^", here, here), ("$", here, here),
    ("2 $", here, "ab\n\nc|d"), ("g g", here, "|ab\n\ncd"), ("G", here, "ab\n\n|cd"),
    ("g e", here, "a|b\n\ncd"), ("g E", here, "a|b\n\ncd"), ("g _", here, here),
    ("2 g _", here, "ab\n\nc|d"), ("+", here, "ab\n\n|cd"), ("RET", here, "ab\n\n|cd"),
    ("-", here, "|ab\n\ncd"), ("_", here, here), ("2 _", here, "ab\n\n|cd"), ("|", here, here),
    ("5 |", here, here), ("}", here, "ab\n\nc|d"), ("{", here, "|ab\n\ncd"),
    (")", here, "ab\n\n|cd"), ("(", here, "|ab\n\ncd"), ("] ]", here, "ab\n\n|cd"),
    ("[ [", here, "|ab\n\ncd")]

/-- Rows for every motion key from the last character of a text that ends
`ending`, which is nothing or a line feed: a motion that would leave the
text does not move, with a count as with none, and the cursor is never past
the last character. -/
def lastCharacterRows (ending : String) : List (String × String × String) :=
  let here := "ab\nc|d" ++ ending
  let lineStart := "ab\n|cd" ++ ending
  [("h", here, lineStart), ("l", here, here), ("3 l", here, here), ("j", here, here),
    ("3 j", here, here), ("k", here, "a|b\ncd" ++ ending), ("w", here, here), ("3 w", here, here),
    ("b", here, lineStart), ("e", here, here), ("3 e", here, here), ("W", here, here),
    ("3 W", here, here), ("B", here, lineStart), ("E", here, here), ("3 E", here, here),
    ("0", here, lineStart), ("^", here, lineStart), ("$", here, here), ("3 $", here, here),
    ("g g", here, "|ab\ncd" ++ ending), ("G", here, lineStart), ("g e", here, "a|b\ncd" ++ ending),
    ("g E", here, "a|b\ncd" ++ ending), ("g _", here, here), ("3 g _", here, here),
    ("+", here, here), ("3 +", here, here), ("RET", here, here), ("-", here, "|ab\ncd" ++ ending),
    ("_", here, lineStart), ("3 _", here, here), ("|", here, lineStart), ("9 |", here, here),
    ("}", here, here), ("3 }", here, here), ("{", here, "|ab\ncd" ++ ending), (")", here, here),
    ("3 )", here, here), ("(", here, "|ab\ncd" ++ ending), ("] ]", here, here),
    ("3 ] ]", here, here), ("[ [", here, "|ab\ncd" ++ ending)]

/-- The text of `paragraphRows`: two paragraphs of two rows, one empty row
between them, two after the second, and a last paragraph of one row. -/
def paragraphMotionText : String :=
  "a\nb\n\nc\nd\n\n\ne\n"

/-- The rows of `}` and `{`: to the blank row after the paragraph and the
one before it, with counts, past the text to its last character or its
start without failing (evil's, a recorded difference: Vim fails), from a
blank row past the next paragraph, a row of only blanks as a boundary (a
recorded difference: Vim's stops only at an empty row), on the last
character and at the text's start, where it fails and does not move, a
carriage return and line feed, the empty text, one line feed, and that
neither keeps a wanted column. -/
def paragraphRows : List (String × String × String) :=
  let at_ := withBar paragraphMotionText
  [("}", at_ 0, at_ 4), ("1 }", at_ 0, at_ 4), ("2 }", at_ 0, at_ 9), ("3 }", at_ 0, at_ 11),
    ("9 }", at_ 0, at_ 11), ("}", "a\n|\nb\nc\n\nd", "a\n\nb\nc\n|\nd"),
    ("}", "|a\n  \nb", "a\n|  \nb"), ("}", "a\n\n|e", "a\n\n|e"), ("}", "a\n\n|ef", "a\n\ne|f"),
    ("{", at_ 11, at_ 10), ("2 {", at_ 11, at_ 4), ("9 {", at_ 11, at_ 0), ("{", "a\n|b", "|a\nb"),
    ("{", "|a", "|a"), ("{", "a\n\t\n|b", "a\n|\t\nb"),
    ("}", "|a\r\nb\r\n\r\nc", "a\r\nb\r\n|\r\nc"), ("{", "a\r\n\r\n|c", "a\r\n|\r\nc"),
    ("}", "|", "|"), ("{", "|", "|"), ("}", "|\n", "|\n"),
    ("} j", "ab|cd\n\nabcd", "abcd\n\n|abcd")]

/-- The text of `sentenceRows`: three sentences on a line, ended by `.`, `!`
and `?`, two on the next, an empty row, and one more. -/
def sentenceMotionText : String :=
  "One two.  Three four!  Five?\nSix seven.\n\nEight."

/-- The rows of `)` and `(`: to the start of the next sentence and of this
one or the one before, from a sentence's start and from inside one, with
counts, across a line break and an empty row, past the text to its last
character or its start without failing; a `.` with no white after it is no
end, closing quotes after the end, one space or a tab enough, a row of only
blanks bounding a sentence; failing at the text's start and on its last
character; a carriage return and line feed, the empty text and one line
feed. -/
def sentenceRows : List (String × String × String) :=
  let at_ := withBar sentenceMotionText
  [(")", at_ 0, at_ 10), (")", at_ 5, at_ 10), ("2 )", at_ 0, at_ 23), (")", at_ 23, at_ 29),
    (")", at_ 29, at_ 40), (")", at_ 40, at_ 41), ("9 )", at_ 0, at_ 46), ("(", at_ 12, at_ 10),
    ("(", at_ 10, at_ 0), ("(", at_ 41, at_ 40), ("(", at_ 40, at_ 29), ("(", at_ 29, at_ 23),
    ("9 (", at_ 41, at_ 0), ("(", at_ 0, at_ 0), (")", at_ 46, at_ 46),
    (")", "|ab gh.ij kl", "ab gh.ij k|l"),
    (")", "|He said \"no.\"  Then", "He said \"no.\"  |Then"), (")", "|A b! C? D", "A b! |C? D"),
    ("2 )", "|A b! C? D", "A b! C? |D"), (")", "|A b.\tC", "A b.\t|C"),
    (")", "|A b\n  \nC d", "A b\n|  \nC d"), ("(", "A b\n  \n|C d", "A b\n|  \nC d"),
    (")", "|A b.\r\nC d.", "A b.\r\n|C d."), ("(", "A b.\r\n|C d.", "|A b.\r\nC d."),
    (")", "|", "|"), ("(", "|", "|"), (")", "|\n", "|\n")]

/-- The text of `sectionRows`: rows whose first cell is `{` at the offsets
2 and 8. -/
def sectionMotionText : String :=
  "a\n{\nb\n}\n{\nc\n}\n"

/-- The rows of `] ]` and `[ [`: to the next row whose first cell is `{` and
to the one before, with counts, past the text to its last line's first
non-blank or its start without failing; a `{` not in the first column and
a `}` are no section; failing on the last character and at the text's
start. -/
def sectionRows : List (String × String × String) :=
  let at_ := withBar sectionMotionText
  [("] ]", at_ 0, at_ 2), ("2 ] ]", at_ 0, at_ 8), ("9 ] ]", at_ 0, at_ 12), ("[ [", at_ 10, at_ 8),
    ("2 [ [", at_ 10, at_ 2), ("9 [ [", at_ 10, at_ 0), ("] ]", "|a\n  {\nb", "a\n  {\n|b"),
    ("] ]", "|a\n}\nb", "a\n}\n|b"), ("9 ] ]", "|a\n  b", "a\n  |b"), ("] ]", "a\n|b", "a\n|b"),
    ("[ [", "|a\nb", "|a\nb"), ("] ]", "|", "|"), ("[ [", "|", "|")]

/-- The move command called with `arguments`, as an invocation no key
yielded, under the Vim scheme that ships with evil's commands, from the
text and the cursor `fixture` says: the text after it with a bar at the
cursor, and what the echo area says. `none` if there is no driver. -/
def evilMoved (fixture : String) (arguments : List Argument) : Option (String × String) :=
  (evilDriver fixture).map fun driver =>
    let (moved, _) :=
      driver.stepped (driver.loop.invoke driver.handed { command := Vim.moveCommand, arguments })
    (evilShown moved, moved.loop.state.echo)

/-- What a window keeps after `j` or `k` from the cursor `fixture` says,
with the cursor come to rest at `head`: the goal the display model of the
evil checks passes back for the cursor's start, asked here of the text laid
out unwrapped, so that a check of what is kept restates no number of the
display's. `none` if the display refused. -/
def keptFrom (fixture : String) (head : Nat) : Option Window.Wanted :=
  let (contents, start) := barred fixture
  let display : DisplayModel := { cells := editorModel.display.cells, texts := #[(⟨0⟩, contents)] }
  match
    ((Display.linesFrom
            { snapshot := ⟨0⟩, width := Evil.unwrapped, position := start, lines := 0
              goal := none }).runModel
        display).1 with
  | .ok moved => some { column := .goal moved.goal, head }
  | .error _ => none

/-- The rows of the oracle table for `%` as a move, each run through Vim
9.1.1752 headless: the keys, the text before with the cursor as a bar, and
the text after. The rows after the counts pass over brackets Vim guesses
are quoted: inside a pair of double quotes, from outside and from inside,
in a line with an odd number of quotes, past escaped quotes, across lines
and in single quotes, and a first bracket inside quotes that has no
partner. `<` and `>` are no pair of `%`, as Vim's default `matchpairs` has
none. The last row is the recorded departure, which shows the editor's
behaviour: `/* */` is not matched. -/
def percentRows : List (String × String × String) :=
  [("%", "|(a [b] c)", "(a [b] c|)"), ("%", "(a [b] c|)", "|(a [b] c)"),
    ("%", "(a |[b] c)", "(a [b|] c)"), ("%", "a\n|{\n b\n}", "a\n{\n b\n|}"),
    ("%", "a\n{\n b\n|}", "a\n|{\n b\n}"), ("%", "|x (a)", "x (a|)"), ("%", "|x\n(a)", "|x\n(a)"),
    ("%", "|(a", "|(a"), ("%", "|\\(a\\)", "\\(a\\|)"), ("%", "|(a \\) b)", "(a \\) b|)"),
    ("%", "(a \\|) b)", "(a \\|) b)"), ("%", "|\\\\(a)", "\\\\(a|)"),
    ("5 0 %", "|a\nb\nc\nd\n  e\nf\ng\nh\ni\nj\n", "a\nb\nc\nd\n  |e\nf\ng\nh\ni\nj\n"),
    ("1 %", "a\nb\nc\nd\ne\nf\ng\nh\ni\n|j\n", "|a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n"),
    ("1 0 0 %", "|a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n", "a\nb\nc\nd\ne\nf\ng\nh\ni\n|j\n"),
    ("1 0 1 %", "|a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n", "|a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n"),
    ("9 9 %", "|a\nb\nc\nd\ne\nf\ng\nh\ni\n  j\n", "a\nb\nc\nd\ne\nf\ng\nh\ni\n  |j\n"),
    ("%", "|(a \")\" b)", "(a \")\" b|)"), ("%", "(a \")\" b|)", "|(a \")\" b)"),
    ("%", "(a \"|)\" b)", "(a \"|)\" b)"), ("%", "\"(a|)\"", "\"|(a)\""),
    ("%", "x \" |(a \"b)\" c)", "x \" (a \"b|)\" c)"),
    ("%", "|(a \\\"b) \\\" c)", "(a \\\"b|) \\\" c)"),
    ("%", "(a \\\"b) \\\" c|)", "(a \\\"b) \\\" c|)"), ("%", "|{\n  \"}\"\n}", "{\n  \"}\"\n|}"),
    ("%", "{\n  \"|}\"\n}", "|{\n  \"}\"\n}"), ("%", "|(a ')' b)", "(a ')' b|)"),
    ("%", "|x \"(\" (a)", "|x \"(\" (a)"), ("%", "|<a>", "|<a>"), ("%", "|/* x */", "|/* x */")]

/-- The rows of the oracle table for `H`, `M` and `L` in a view that shows
its whole text from its start, unwrapped: to the first non-blank of the
first, the middle (the upper of two) and the last line shown; a count from
the top for `H` and from the bottom for `L`, one past the rows shown
stopping at the last and the first; the empty row after a final line feed,
which is no line; a carriage return and line feed as the line break; a tab
among the blanks; and that none keeps a wanted column, so `j` after `H`
aims for the column it rests in. -/
def screenRows : List (String × String × String) :=
  [("H", "a\nb\n  |c", "|a\nb\n  c"), ("H", "  a\nb\n|c", "  |a\nb\nc"),
    ("L", "|a\nb\n  c", "a\nb\n  |c"), ("M", "|a\nb\nc\nd", "a\n|b\nc\nd"),
    ("M", "|a\nb\nc", "a\n|b\nc"), ("M", "a\nb\n|c", "a\n|b\nc"), ("2 H", "a\nb\n|c", "a\n|b\nc"),
    ("2 L", "|a\nb\nc", "a\n|b\nc"), ("9 H", "|a\nb\nc", "a\nb\n|c"),
    ("9 L", "a\nb\n|c", "|a\nb\nc"), ("9 M", "|a\nb\nc", "a\n|b\nc"), ("L", "|a\nb\n", "a\n|b\n"),
    ("M", "|a\nb\nc\n", "a\n|b\nc\n"), ("L", "|", "|"), ("H", "|", "|"), ("M", "|", "|"),
    ("L", "|\n", "|\n"), ("L", "|a\r\n  b", "a\r\n  |b"), ("H", "  a\r\n|b", "  |a\r\nb"),
    ("L", "|a\n    \tb", "a\n    \t|b"), ("L", "|a\n\n", "a\n|\n"),
    ("k H j", "  ab\nabcdef\nabcd|ef", "  ab\nab|cdef\nabcdef")]

/-- The rows of the oracle table for `g j` and `g k` in a view that shows
its whole text from its start, unwrapped, where a display row is a line and
they go where `j` and `k` go: a row down and up, a count, a count past the
text, which stops at its last and first row and does not fail, also in a
text that ends in a line feed, whose empty last row is no row for them; the
last row and the first, where they stay; a shorter line, the column kept
across it, and `$` before, after which they aim for the cursor's own x
where `j` keeps to the line's end. -/
def visualLineRows : List (String × String × String) :=
  [("g j", "a|bc\ndef", "abc\nd|ef"), ("g k", "abc\nd|ef", "a|bc\ndef"),
    ("2 g j", "a|b\ncd\nef", "ab\ncd\ne|f"), ("9 g j", "a|b\ncd\nef", "ab\ncd\ne|f"),
    ("9 g j", "a|b\ncd\nef\n", "ab\ncd\ne|f\n"), ("9 g k", "ab\ncd\ne|f", "a|b\ncd\nef"),
    ("g j", "abc\n|d", "abc\n|d"), ("g j", "abc\n|d\n", "abc\n|d\n"), ("g k", "|abc", "|abc"),
    ("g j", "a|b\n", "a|b\n"), ("g j", "|\n", "|\n"), ("g j", "|", "|"), ("g k", "|", "|"),
    ("g j", "abcd|e\nx\n", "abcde\n|x\n"), ("g j g j", "abc|d\nx\nabcd", "abcd\nx\nabc|d"),
    ("$ g j", "|abc\nabcdef", "abc\nab|cdef"), ("$ j", "|abc\nabcdef", "abc\nabcde|f")]

/-- The checks of `H`, `M` and `L`, the motions to a row of the view
(`Evil/Motions.lean`, "The rows of the view"): by rows, in a view that
shows its whole text, and on the loop's driver in views of a few rows,
scrolled, with the scroll margin, over wrapped lines and over a fold, and
in a frame of no height. -/
def screenMotionChecks : List Check :=
  [{  name :=
        "H, M and L go to the first non-blank of the first, the middle and the last line a view shows its whole text in, a count counting from the top for H and from the bottom for L and stopping at the rows shown, the empty row after a final line feed no line, and none keeps a wanted column"
      run := evilRows screenRows },
    { name :=
        "in a view of six rows over forty lines scrolled to line 10, H, M and L go to lines 10, 12 and 15, 3 H to line 12 and 3 L to line 13, 9 H to line 15 and 9 L to line 10, and none moves the anchor"
      run :=
        pure <|
          match scrollDriver (numbered 40) ⟨10, 6⟩ (head := 42) (anchor := 30) with
          | none => false
          | some driver =>
            [("H", 30), ("M", 36), ("L", 45), ("3 H", 36), ("3 L", 39), ("9 H", 45),
                  ("9 L", 30)].all
              fun (typed, head) =>
              headAnchor driver typed == some (head, 30) &&
                (evilFed driver typed).loop.state.echo == "" },
    { name :=
        "with the scroll margin set to two, H and L stop two rows from the edges of a view scrolled to line 10 and the anchor stays; at the text's start H goes to the first line, and at its end L to the last, where the margin gives way, also where the empty row after a final line feed is shown, for L and for 9 H"
      run :=
        pure <|
          let forty := numbered 40
          match scrollDriver forty ⟨10, 6⟩ (margin := 2) (head := 39) (anchor := 30),
            scrollDriver forty ⟨10, 6⟩ (margin := 2) (head := 36) (anchor := 30),
            scrollDriver forty ⟨10, 6⟩ (margin := 2) (head := 9),
            scrollDriver (numbered 40 "\n") ⟨10, 6⟩ (margin := 2) (head := 111) (anchor := 105) with
          | some low, some high, some start, some ended =>
            headAnchor low "H" == some (36, 30) && headAnchor low "3 H" == some (36, 30) &&
              headAnchor high "L" == some (39, 30) &&
              headAnchor start "H" == some (0, 0) &&
              (headAnchor start "G k k k L").map (·.1) == some 117 &&
              headAnchor ended "L" == some (117, 105) &&
              headAnchor ended "9 H" == some (117, 105)
          | _, _, _, _ => false },
    { name :=
        "with the scroll margin set to two, in a view of seven rows four cells wide whose first five rows are one wrapped line, H and M, whose rows continue that line, go to the next line that starts below the margin, q, and the anchor stays"
      run :=
        pure <|
          match scrollDriver ragged ⟨4, 7⟩ (margin := 2) (head := 47) (anchor := 29) with
          | none => false
          | some driver =>
            ["H", "M", "L", "2 H"].all fun typed => headAnchor driver typed == some (47, 29) },
    { name :=
        "with the scroll margin set to one, in a view of three rows four cells wide that shows only rows of one wrapped line, H and L go to the start of the row the margin leaves them, as no line starts below it, and the anchor stays"
      run :=
        pure <|
          match scrollDriver ragged ⟨4, 3⟩ (margin := 1) (head := 33) (anchor := 29) with
          | none => false
          | some driver =>
            ["H", "M", "L"].all fun typed => headAnchor driver typed == some (33, 29) },
    { name :=
        "over wrapped lines H, M and L count visual rows: in a view of three rows four cells wide that starts on the second row of a line, H goes to that row's start and not above the view, M to the same where the middle row is that line's third, and L to the next line's first non-blank; and M from the text's start goes to the first non-blank of the line whose third row is the middle one"
      run :=
        pure <|
          match scrollDriver ragged ⟨4, 3⟩ (head := 5) (anchor := 4),
            scrollDriver ragged ⟨4, 5⟩ (head := 11) with
          | some scrolled, some whole =>
            headAnchor scrolled "H" == some (4, 4) && headAnchor scrolled "M" == some (4, 4) &&
              headAnchor scrolled "L" == some (11, 4) &&
              headAnchor whole "M" == some (0, 0)
          | _, _ => false },
    { name :=
        "in a buffer whose lines 1 to 10 are folded H, M and L count the fold as one row: 2 H goes to the fold's start and, a jump that lands in a folded range, unfolds it; 3 H goes to the line after the fold, M to that line too, and L to the last line, and those leave it folded"
      run :=
        pure <|
          let fifteen := numbered 15
          let fold : Foldable :=
            { start := 3, stop := 32, key := "f", text := "[1-10]", folded := true }
          let after (typed : String) : Option (String × List Bool) :=
            (foldedEvilDriver ("|" ++ fifteen) #[fold]).bind fun driver =>
              let fed := evilFed driver typed
              (evilFolded fed).map (evilShown fed, ·)
          after "2 H" == some (withBar fifteen 3, [false]) &&
            after "3 H" == some (withBar fifteen 33, [true]) &&
            after "M" == some (withBar fifteen 33, [true]) &&
            after "L" == some (withBar fifteen 42, [true]) },
    { name :=
        "in a frame of no height, which shows no row, H, M and L leave the cursor where it is and say nothing, and d L gives up and leaves the text"
      run :=
        pure <|
          match scrollDriver (numbered 20) ⟨10, 0⟩ (head := 9) with
          | none => false
          | some driver =>
            (["H", "M", "L"].all fun typed =>
                headAnchor driver typed == some (9, 0) &&
                  (evilFed driver typed).loop.state.echo == "") &&
              evilText (evilFed driver "d L") == some (numbered 20) &&
              (evilFed driver "d L").loop.state.echo != "" },
    { name :=
        "g j and g k go down and up by display rows where a row is a line, as j and k do, a count past the text stopping at its last and first row, the empty row after a final line feed no row for them, and the column kept across a shorter line"
      run := evilRows visualLineRows },
    { name :=
        "on a wrapped line g j goes to the next display row within the same line, where j goes to the next line: from the second cell of a line wrapped over three rows four cells wide, g j goes to the second row's second cell, again to the third row's last, again to the next line's second cell; g k comes back up, a count goes that many rows, and the x is kept as the wanted column"
      run :=
        pure <|
          match scrollDriver ragged ⟨4, 7⟩ (head := 1) with
          | none => false
          | some driver =>
            [("g j", 5), ("g j g j", 9), ("g j g j g j", 12), ("g j g k", 1), ("3 g j", 12),
                  ("j", 12), ("g j g j g k", 5)].all
              fun (typed, head) =>
              (headAnchor driver typed).map (·.1) == some head &&
                (evilFed driver typed).loop.state.echo == "" },
    { name :=
        "in a buffer whose lines 1 to 10 are folded g j counts the fold as one row: from line 0 it goes to the fold's start, and again to line 11, and leaves the fold folded"
      run :=
        pure <|
          let fifteen := numbered 15
          let fold : Foldable :=
            { start := 3, stop := 32, key := "f", text := "[1-10]", folded := true }
          let after (typed : String) : Option (String × List Bool) :=
            (foldedEvilDriver ("|" ++ fifteen) #[fold]).bind fun driver =>
              let fed := evilFed driver typed
              (evilFolded fed).map (evilShown fed, ·)
          after "g j" == some (withBar fifteen 3, [true]) &&
            after "g j g j" == some (withBar fifteen 33, [true]) &&
            after "g j g j g k" == some (withBar fifteen 3, [true]) },
    { name :=
        "in a frame of no height, where the display shows no row, g j and g k go where j and k go"
      run :=
        pure <|
          match scrollDriver (numbered 20) ⟨10, 0⟩ (head := 9) with
          | none => false
          | some driver =>
            ["g j", "g k", "2 g j", "9 g k"].all fun typed =>
              (headAnchor driver typed).map (·.1) ==
                  (headAnchor driver (typed.replace "g " "")).map (·.1) &&
                (headAnchor driver typed).map (·.1) != some 9 }]

/-- The ranges of the fold motion checks over `numbered 15`: `A` over lines
2 to 4 and `B` over line 3, open; `C` over lines 7 to 9, closed, and `D`
over line 8 inside it, closed; `E` over lines 11 to 12, open. -/
def foldMotionRanges : Array Foldable :=
  #[foldLines "A" 2 4 false, foldLines "B" 3 3 false, foldLines "C" 7 9 true,
    foldLines "D" 8 8 true, foldLines "E" 11 12 false]

/-- The checks of `z j` and `z k` (`fold-next`, `fold-previous`), each
written by hand from Vim 9.1's `:help zj` and `:help zk`: a closed fold
counts as one, the ranges inside it skipped. -/
def foldMotionChecks : List Check :=
  let fifteen := numbered 15
  let after (head : Nat) (typed : String) (folds : Array Foldable := foldMotionRanges) :
    Option (String × List Bool × String) :=
    (foldedEvilDriver (withBar fifteen head) folds).bind fun driver =>
      let fed := evilFed driver typed
      (evilFolded fed).map (evilShown fed, ·, fed.loop.state.echo)
  let unchanged := foldMotionRanges.toList.map (·.folded)
  let at_ (head : Nat) : Option (String × List Bool × String) :=
    some (withBar fifteen head, unchanged, "")
  [{  name :=
        "z j goes to the start of the next fold: into an open fold's nested one, onto a closed fold's placeholder, past the ranges inside a closed fold, and at the last fold it stays and says nothing; a count repeats it, stopping at the last fold found; none unfolds"
      run :=
        pure <|
          after 0 "z j" == at_ 6 && after 0 "z j z j" == at_ 9 && after 0 "z j z j z j" == at_ 21 &&
            after 0 "z j z j z j z j" == at_ 33 &&
            after 0 "z j z j z j z j z j" == at_ 33 &&
            after 0 "3 z j" == at_ 21 &&
            after 0 "9 z j" == at_ 33 &&
            after 1 "z j" == at_ 6 },
    { name :=
        "z k goes to the end of the previous fold, a closed fold's end shown on its placeholder; from inside a closed fold it counts from its start; at the first fold it stays; a count repeats it"
      run :=
        pure <|
          after 39 "z k" == at_ 36 && after 33 "z k" == at_ 21 && after 24 "z k" == at_ 12 &&
            after 12 "z k" == at_ 9 &&
            after 6 "z k" == at_ 6 &&
            after 30 "2 z k" == at_ 12 },
    { name := "in a buffer with no foldable range z j and z k stay where they are and say nothing"
      run :=
        pure <|
          after 9 "z j" #[] == some (withBar fifteen 9, [], "") &&
            after 9 "z k" #[] == some (withBar fifteen 9, [], "") },
    { name := "z j keeps no wanted column: z j j from a line's second cell goes to the first column"
      run := pure (after 1 "z j j" == at_ 9) }]

/-- The checks of evil's motions (`Evil.lean`, `Evil/Motions.lean`)
on the loop's driver over the editor's models, under the Vim scheme that
ships with the commands compiled code registers for evil: a motion's key
is pressed in a text with the cursor written into it, and each expected
text is written by hand from Vim's documented behaviour, case by case. -/
def evilMotionChecks : List Check :=
  [{      name :=
            "j keeps the column a tab reaches to at the buffer's tab width: from the character after a leading tab it lands two cells in at a tab width of 2 and four at 4"
          run :=
            let widened (tabWidth : Nat) := #[{ modelJsonIndented with tabWidth := some tabWidth }]
            pure <|
              (indentEdited "\t|b\n0123456789" "j" (config := widened 2)).map (·.shown) ==
                  some "\tb\n01|23456789" &&
                (indentEdited "\t|b\n0123456789" "j" (config := widened 4)).map (·.shown) ==
                  some "\tb\n0123|456789" },
        { name :=
            "in a buffer whose rows 2 to 4 are a folded range, j from row 1 lands on the fold's start in one step and a second j on row 5 at the column it aimed for, k mirrors this, 3 j counts the fold as one line, j on a fold that reaches the last line fails, and none of them unfolds it"
          run :=
            pure <|
              let rows := "ab0\nab1\nab2\nab3\nab4\nab5\nab6"
              let middle : Foldable :=
                { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
              let last : Foldable :=
                { start := 16, stop := 27, key := "f", text := "[4-6]", folded := true }
              let after (fixture keys : String) (fold : Foldable := middle) :
                Option (String × List Bool) :=
                (foldedEvilDriver fixture #[fold]).bind fun driver =>
                  let fed := evilFed driver keys
                  (evilFolded fed).map (evilShown fed, ·)
              let at_ (head : Nat) : String := withBar rows head
              after (at_ 5) "j" == some (at_ 8, [true]) &&
                after (at_ 5) "j j" == some (at_ 21, [true]) &&
                after (at_ 21) "k" == some (at_ 8, [true]) &&
                after (at_ 21) "k k" == some (at_ 5, [true]) &&
                after (at_ 5) "3 j" == some (at_ 25, [true]) &&
                after (at_ 13) "j" last == some (at_ 16, [true]) &&
                after (at_ 13) "j j" last == some (at_ 16, [true]) },
        { name :=
            "% goes from the first bracket of the line at or after the cursor to its partner, across lines, both ways, counting only brackets of its escapedness, and does not move with no bracket on the line or no partner; N% goes to the first non-blank of the line N percent into the text, and above 100 does not move; brackets Vim guesses are quoted are passed over, as its default cpoptions has it; /* */ is not matched, a recorded departure"
          run := evilRows percentRows },
        { name :=
            "h and l move by cells and stay on the line: with no count one cell, with a count that many, as far as the line allows; neither leaves an empty line, the empty text or the line of a text that is one line feed, and l does not go onto the line break"
          run := evilRows leftRightRows },
        { name :=
            "w goes to the start of the next word, b to the start of the word before and e to the end of the next, a word being a run of word characters or a run of punctuation: each with a count repeats, and one past the text goes as far as there is a word; an empty line stops w and b and not e; where there is no word further on, w and e rest on the last character"
          run := evilRows wordRows },
        { name :=
            "W, B and E go as w, b and e do, by runs of characters that are not blank: with no count, with a count of 1, with a count inside the text, and with one past it, which goes as far as there is such a run"
          run := evilRows bigWordRows },
        { name :=
            "0 goes to the line's start and ^ to its first character that is not a blank, each whatever count was typed, and on a line of blanks only ^ rests on the last blank; $ goes to the last character of the line, or with a count of the line that many lines less one below, of the last line when the text has fewer, and does not move from the last line with a count above 1; none leaves an empty line"
          run := evilRows lineRows },
        { name :=
            "j and k go one line down and up by lines of the text, or with a count that many, and stop at the last line and at the first; on a shorter line the cursor is on its last character, and on an empty line on its line break; the last line of a text that ends in a line feed is the line before its end; the column they aim for is the cursor's counted in cells, not in bytes, so a character of two bytes before the cursor is one column"
          run := evilRows verticalRows },
        { name :=
            "j and k keep the column they aim for: j then k across a shorter line returns to the column it started in, and so does j twice across an empty line; an h or an l that cannot move keeps it, a motion along the line that moves keeps none, and after $ they stay at line ends; the column kept is counted in cells, not in bytes, so with a character of two bytes before the cursor j then k still returns to it"
          run := evilRows wantedRows },
        { name :=
            "gg goes to the first line and G to the last, or with a count each to the line of that number, the last line when the text has fewer, and to that line's first character that is not a blank; the last line of a text that ends in a line feed is the line before its end; neither keeps a wanted column"
          run := evilRows toLineRows },
        { name :=
            "ge goes back to the end of the word before and gE to the end of the WORD before, with a count repeating, and one past the text going to its start; an empty line stops them and a line of blanks only does not; at the text's start they do not move"
          run := evilRows wordEndBackwardRows },
        { name :=
            "g_ goes to the line's last character that is not a blank, or with a count of the line that many lines less one below, of the last line when the text has fewer, and to the line's start on a line of blanks only; it does not move from the last line with a count above 1, and keeps no wanted column"
          run := evilRows lastNonBlankRows },
        { name :=
            "+ and RET go to the first character that is not a blank of the line below, - of the line above and _ of this line, with a count that many lines (that many less one for _), stopped at the last line and the first; + and - do not move with no line to go to, nor _ with a count above 1 on the last line; none keeps a wanted column"
          run := evilRows lineFirstNonBlankRows },
        { name :=
            "| goes to the column a count names, from 1, of the line, its first with no count, and where the line's content ends when it is shorter; a column is a cell, so a character of several bytes and a tab are one column each"
          run := evilRows columnRows },
        { name :=
            "in a buffer whose rows 2 to 4 are a folded range, + from row 1 lands on the fold's start and a second + on row 5's first non-blank, - mirrors this, 2 + counts the fold as one line, 2 _ lands on the fold's start, and none of them unfolds it"
          run :=
            pure <|
              let rows := "ab0\nab1\nab2\nab3\nab4\n  ab5\nab6"
              let middle : Foldable :=
                { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
              let after (fixture keys : String) : Option (String × List Bool) :=
                (foldedEvilDriver fixture #[middle]).bind fun driver =>
                  let fed := evilFed driver keys
                  (evilFolded fed).map (evilShown fed, ·)
              let at_ (head : Nat) : String := withBar rows head
              after (at_ 5) "+" == some (at_ 8, [true]) &&
                after (at_ 5) "+ +" == some (at_ 22, [true]) &&
                after (at_ 5) "RET RET" == some (at_ 22, [true]) &&
                after (at_ 23) "-" == some (at_ 8, [true]) &&
                after (at_ 23) "- -" == some (at_ 4, [true]) &&
                after (at_ 5) "2 +" == some (at_ 22, [true]) &&
                after (at_ 23) "2 -" == some (at_ 4, [true]) &&
                after (at_ 5) "2 _" == some (at_ 8, [true]) },
        { name :=
            "} and { go to the blank row after and before the paragraph, a count that many, past the text to its last character or start without failing, a row of only blanks a boundary; on the last character and at the start they fail and stay; neither keeps a wanted column"
          run := evilRows paragraphRows },
        { name :=
            ") and ( go to the start of the next sentence and of this one or the one before: after . ! or ? with any closing ) ] \" ' and white or the line's end, or at an empty or blank row, a count that many, past the text without failing; at the start and on the last character they fail and stay"
          run := evilRows sentenceRows },
        { name :=
            "] ] and [ [ go to the first non-blank of the next and previous row whose first cell is {, a count that many, past the text to the last line or the start without failing; on the last character and at the start they fail and stay"
          run := evilRows sectionRows },
        { name :=
            "from an empty line every motion key leaves the cursor where Vim's does: h, l, 0, ^, $, g_, _ and | where it is, the others on the line they lead to"
          run := evilRows emptyLineRows },
        { name :=
            "from the last character of the text, with a final line feed and with none, every motion key leaves the cursor where Vim's does, with a count as with none: a motion that would leave the text does not move, and the cursor is never past the last character"
          run := evilRows (lastCharacterRows "" ++ lastCharacterRows "\n") },
        { name :=
            "every key the default tables bind to a motion has a motion of its name in the vocabulary: pressed in a text of three lines, a motion that takes a character with one, none says it has no such motion, and none but the searches and the marks says anything in the echo area (a search says its warning or its error: n and N with no last search, and * on the one occurrence of its word; a mark that is not set says so)"
          run := do
            let said :=
              Vim.Default.motions.filterMap fun (typed, bound) =>
                let typed :=
                  match bound with
                  | .charMotion _ => typed ++ " a"
                  | .promptMotion .. => typed ++ " e f RET"
                  | _ => typed
                let name :=
                  match bound with
                  | .motion name | .charMotion name | .promptMotion name _ => name
                  | _ => ""
                let searches := name.startsWith "search" || name.startsWith "word-search"
                let marks := name == Evil.markExact.name || name == Evil.markLine.name
                match evilDriver "ab cd\ne|f gh\nij kl" with
                | none => some s!"{typed}: no driver"
                | some driver =>
                  let echo := (evilFed driver typed).loop.state.echo
                  if
                      echo.isEmpty || searches && echo != Evil.noSuchMotion name ||
                        marks && echo == Evil.markNotSet then
                    none
                  else some s!"{typed} said {repr echo}"
            unless said.isEmpty do
              throw (IO.userError ("; ".intercalate said))
            return !Vim.Default.motions.isEmpty },
        { name :=
            "after j the window keeps the column the cursor started in, with the offset the cursor rests at; after $ it keeps the line's end; after w it keeps none"
          run :=
            pure <|
              match evilDriver "abc|d\nx\nabcd" with
              | none => false
              | some driver =>
                let wanted (driver : EvilDriver) : Option (Option Window.Wanted) :=
                  (driver.loop.state.window? ⟨0⟩).map (·.wanted)
                let down := evilFed driver "j"
                let ended := evilFed down "j $"
                wanted driver == some none &&
                  wanted down == (keptFrom "abc|d\nx\nabcd" 5).map some &&
                  evilShown down == "abcd\n|x\nabcd" &&
                  wanted ended == some (some { column := .lineEnd, head := 10 }) &&
                  evilShown ended == "abcd\nx\nabc|d" &&
                  wanted (evilFed down "w") == some none },
        { name :=
            "a kept column holds only while the cursor is where it was kept: once a command written here has placed the cursor elsewhere, the next j aims for the cursor's own column"
          run :=
            pure <|
              let place : Dispatched := fun call => do
                call.target.select { ranges := #[⟨5, 5⟩], shape := .inclusive }
                return none
              match evilDriver "abc|d\nxyz\nabcd" (evilHanded (commands := [("place", place)])) with
              | none => false
              | some driver =>
                let down := evilFed driver "j"
                let (placed, _) := down.stepped (down.loop.runNamed down.handed "place")
                evilShown down == "abcd\nxy|z\nabcd" &&
                  evilShown (evilFed down "j") == "abcd\nxyz\nabc|d" &&
                  evilShown placed == "abcd\n|xyz\nabcd" &&
                  (placed.loop.state.window? ⟨0⟩).map (·.wanted) ==
                    (keptFrom "abc|d\nxyz\nabcd" 7).map some &&
                  evilShown (evilFed placed "j") == "abcd\nxyz\n|abcd" },
        { name :=
            "the move command reads the column the window keeps when it is called, not the one the window kept when its command was called, so a command written here that calls it twice with one call moves as two keys do: down and then down across a shorter line lands in the column it started in, and the window then keeps what it keeps after j and j; down and then up returns to where it started; and neither says anything"
          run := do
            let fixture := "abc|d\nx\nabcd"
            let moving (names : List String) : Dispatched := fun call => do
              for name in names do
                Evil.move Evil.motions { call with arguments := [.str name] }
              return none
            let handed :=
              evilHanded (commands :=
                [("down-down", moving [Evil.down.name, Evil.down.name]),
                  ("down-up", moving [Evil.down.name, Evil.up.name])])
            let some driver := evilDriver fixture handed | throw (IO.userError "no driver")
            let ran (name : String) : EvilDriver :=
              (driver.stepped (driver.loop.runNamed driver.handed name)).1
            let wanted (driver : EvilDriver) : Option (Option Window.Wanted) :=
              (driver.loop.state.window? ⟨0⟩).map (·.wanted)
            let twice := ran "down-down"
            let back := ran "down-up"
            let keyed := evilFed driver "j j"
            unless evilShown twice == "abcd\nx\nabc|d" && evilShown back == fixture do
              throw
                  (IO.userError
                    s!"down and down left {repr (evilShown twice)}, down and up {repr (evilShown back)}")
            return evilShown keyed == evilShown twice && wanted twice == wanted keyed &&
                wanted twice == (keptFrom fixture 10).map some &&
                twice.loop.state.echo.isEmpty &&
                back.loop.state.echo.isEmpty },
        { name :=
            "j and k aim for a display column, where Vim's do: from the character after a tab they land at the tab stop's column, and from the character after a wide character two columns further in; where the column is inside a tab or a wide character they land on that character; j then k returns across a shorter line and across a line with a tab, a count aims for the same column, the head of a visual selection goes there, and after $ they rest on a line's last character past a tab"
          run := evilRows displayColumnRows },
        { name :=
            "a departure from Vim, recorded in keymaps-and-modes.md under The wanted column: a cursor on a tab counts at the tab's first display column, and Vim's at its last, so from the tab j lands one column in, where Vim's lands seven in"
          run := evilRows [("j", "a|\tb\n0123456789", "a\tb\n0|123456789")] },
        { name :=
            "j aims for the display column in a frame of no width and no height, where no view is laid out: from the character after a tab it lands at the tab stop's column"
          run := do
            let (contents, head) := barred "a\t|b\n0123456789"
            let unsized : TextM EditorState := do
              let state ← evilState contents head
              return { state with frame := { state.frame with size := ⟨0, 0⟩ } }
            let .ok driver :=
              Loop.Driver.over evilHanded (fun _ => none) unsized
                editorModel | throw (IO.userError "no driver")
            let down := evilFed driver "j"
            unless evilShown down == "a\tb\n01234567|89" do
              throw (IO.userError s!"j left {repr (evilShown down)}")
            return down.loop.state.frame.size == ⟨0, 0⟩ },
        { name :=
            "what j asks: handed a goal it makes one request fewer than handed no column, since it does not ask the display for the cursor's own x; where it cannot move, handed a goal, it asks the display nothing and makes no more requests than handed the line's end; and j and k leave no snapshot held"
          run := do
            let asked (fixture : String) (wanted : Option WantedColumn) : Option Nat :=
              let (contents, head) := barred fixture
              let program : EditorM Nat := do
                let text ← createText contents
                let before ← Watch.now
                discard <| Evil.down.target text { head, view := ⟨0⟩, buffer := ⟨0⟩, wanted }
                return (← Watch.now) - before
              (program.runModel countingModel).1.toOption
            -- How many snapshots the motion took: a released one keeps its slot.
            let taken (fixture : String) (wanted : Option WantedColumn) : Option Nat :=
              let (contents, head) := barred fixture
              let program : EditorM Unit := do
                discard <|
                    Evil.down.target (← createText contents)
                      { head, view := ⟨0⟩, buffer := ⟨0⟩, wanted }
              let (ended, model) := program.runModel editorModel
              ended.toOption.map fun _ => model.texts.snapshots.size
            let some driver := evilDriver "a\t|b\nxy\n0123456789" | throw (IO.userError "no driver")
            let moving := "a|b\ncd"
            let stuck := "ab\nc|d"
            let (some kept, some bare) :=
              (asked moving (some (.goal 1)),
                asked moving none) | throw (IO.userError "a motion was refused")
            let (some stopped, some ended) :=
              (asked stuck (some (.goal 1)),
                asked stuck
                  (some .lineEnd)) | throw (IO.userError "a motion that cannot move was refused")
            unless kept + 1 == bare && stopped ≤ ended do
              throw
                  (IO.userError
                    s!"{kept} requests with a goal, {bare} with none; {stopped} stuck with a goal, {ended} with the line's end")
            -- The snapshots still held: the loop holds those of the scene it
            -- published, as it does after a motion that asks the display nothing.
            let held (typed : String) : Nat :=
              ((evilFed driver typed).model.texts.snapshots.filterMap id).size
            return taken stuck (some (.goal 1)) == some 0 &&
                taken moving (some (.goal 1)) == some 1 &&
                held "j j k" == held "0 0 0" },
        { name :=
            "a motion may ask the display: one written here, whose target is where the display puts the head one row down, moves the cursor there when the move command runs it over the vocabulary with it added, and says nothing"
          run := do
            let rowDown : Vocabulary.Motion :=
              { name := "row-down"
                target := fun text origin => do
                  let moved ←
                    text.withSnapshot fun snapshot =>
                        Display.linesFrom
                          { snapshot, width := 640, position := origin.head, lines := 1,
                            goal := none }
                  return { head := moved.position } }
            let moving : Dispatched := fun call => do
              Evil.move (Evil.motions.push rowDown) { call with arguments := [.str rowDown.name] }
              return none
            let some driver :=
              evilDriver "ab|cd\nwxyz"
                (evilHanded (commands := [("row-down", moving)])) | throw (IO.userError "no driver")
            let (ran, _) := driver.stepped (driver.loop.runNamed driver.handed "row-down")
            unless evilShown ran == "abcd\nwx|yz" do
              throw (IO.userError s!"the motion left {repr (evilShown ran)}")
            return ran.loop.state.echo.isEmpty },
        { name :=
            "a move by a name the vocabulary has no motion of says so in the echo area, the name and then no such motion, and leaves the cursor where it was"
          run :=
            pure <|
              match evilDriver "a|bc" with
              | none => false
              | some driver =>
                let (driver, _) :=
                  driver.stepped
                    (driver.loop.invoke driver.handed
                      { command := Vim.moveCommand, arguments := [.str "nowhere", .nat 0] })
                driver.loop.state.echo == "nowhere: no such motion" && evilShown driver == "a|bc" },
        { name :=
            "the move command run by its name, which hands it no argument, says that no motion was named and what it expects, which is not what it says of a name the vocabulary has no motion of, and leaves the cursor where it was"
          run := do
            let some driver := evilDriver "a|bc" | throw (IO.userError "no driver")
            let (ran, _) := driver.stepped (driver.loop.runNamed driver.handed Vim.moveCommand)
            let echo := ran.loop.state.echo
            unless
              echo == "move: no motion named (expects a motion's name, then an optional count)" do
              throw (IO.userError s!"the echo area says {repr echo}")
            return echo != Evil.noSuchMotion "" && evilShown ran == "a|bc" },
        { name :=
            "the move command called with a motion's name and no count after it moves with no count: every motion of the vocabulary, from the middle of a text of three lines, leaves the cursor where it leaves it when the count is 0, which is how a key with no count calls it, and says the same, which is nothing but for the searches and the marks, which with no mark named say so; by the name of the motion one cell on it goes where l does"
          run := do
            let here := "ab cd\ne|f gh\nij kl"
            let wrong :=
              Evil.motions.toList.filterMap fun motion =>
                let alone := evilMoved here [.str motion.name]
                let counted := evilMoved here [.str motion.name, .nat 0]
                -- A search says its warning or its error, the same with no count
                -- and with the count 0; every other motion says nothing.
                let searches :=
                  motion.name.startsWith "search" || motion.name.startsWith "word-search"
                let marks := motion.name == Evil.markExact.name || motion.name == Evil.markLine.name
                if
                    alone.isSome && alone == counted &&
                      (searches || marks && alone.map (·.2) == some Evil.unknownMark ||
                        alone.map (·.2) == some "") then
                  none
                else
                  some
                    s!"{motion.name} alone left {repr alone}, and with the count 0 {repr counted}"
            unless wrong.isEmpty do
              throw (IO.userError ("; ".intercalate wrong))
            return !Evil.motions.isEmpty &&
                evilMoved "a|bc" [.str Evil.right.name] == some ("ab|c", "") &&
                evilKeys "a|bc" "l" == "ab|c" },
        { name :=
            "the move command called with a first argument that is not a string says that no motion was named, as it does handed no argument, and leaves the cursor where it was: a number alone, and a number before a motion's name, which is not read as the name"
          run :=
            pure <|
              !Evil.noMotionNamed.isEmpty &&
                evilMoved "a|bc" [.nat 1] == some ("a|bc", Evil.noMotionNamed) &&
                evilMoved "a|bc" [.nat 1, .str Evil.right.name] ==
                  some ("a|bc", Evil.noMotionNamed) &&
                evilMoved "a|bc" [] == some ("a|bc", Evil.noMotionNamed) },
        { name :=
            "a motion is no step of the history: after it the buffer's tree has no node more and nothing pending, and the buffer is not modified"
          run :=
            pure <|
              match evilDriver "a|bc" with
              | none => false
              | some driver =>
                let moved := evilFed driver "l"
                let seen (driver : EvilDriver) : Option (Nat × Bool × Bool) :=
                  (driver.loop.state.buffer? ⟨0⟩).map fun buffer =>
                    (buffer.history.nodes.size, buffer.history.pending, buffer.isModified)
                evilShown moved == "ab|c" && seen moved == some (1, false, false) &&
                  seen driver == some (1, false, false) },
        { name :=
            "after every motion of the vocabulary, in normal state, from every position a cursor may rest at in each sample text, with no count and with counts of 1, 2 and 99, the selection is one cursor of normal state's shape, on a cell inside the text, or at 0 in the empty text, and never on the line break of a line that has content"
          run := do
            let mut wrong := #[]
            for contents in sweepTexts do
              let some moved :=
                swept contents | throw (IO.userError s!"a move was refused in {repr contents}")
              if moved.isEmpty then
                throw (IO.userError s!"nothing was swept in {repr contents}")
              for (name, count, position, selection) in moved do
                let rests : Bool :=
                  match selection.ranges with
                  | #[range] =>
                    range.anchor == range.head && selection.shape == .inclusive &&
                      restsWell contents range.head
                  | _ => false
                unless rests do
                  wrong :=
                    wrong.push
                      s!"{name} with {count} from {position} of {repr contents}: {repr selection}"
            unless wrong.isEmpty do
              throw (IO.userError ("; ".intercalate wrong.toList))
            return !Evil.motions.isEmpty }] ++
      screenMotionChecks ++ foldMotionChecks

/-- The motion keys of the default tables that take the character the next
key names (`Bound.charMotion`) as a find does: all but the two that go to a
mark, whose rows are `evilMarkChecks`' (`EvilTest/Evil/Marks.lean`). -/
def charMotionKeys : List String :=
  Vim.Default.motions.filterMap fun (key, bound) =>
    match bound with
    | .charMotion name =>
      if name == Evil.markExact.name || name == Evil.markLine.name then none else some key
    | _ => none

/-- The rows of the oracle table for `f`, `t`, `F`, `T`, `;` and `,` under an
operator, each written by hand from Vim 9.1's `:help f` and `:help ;`: `f`
and `t` are inclusive and `F` and `T` exclusive, `;` and `,` take the reach
of the motion they run, a till with a count of 1 repeated by `;` or `,`
passes over the character beside the cursor, and a find with nowhere to go
cancels the operator. The case and shift operators' rows are derived from
`y`'s (`derivedFromYank`). -/
def findOperatorRows : List OperatorRow :=
  let hand : List OperatorRow :=
    [.rests "|abcabc" "d f c" "|abc" (charwise "abc"),
      .rests "|abcabc" "d t c" "|cabc" (charwise "ab"),
      .rests "abcab|c" "d F a" "abc|c" (charwise "ab"),
      .rests "abcab|c" "d T a" "abca|c" (charwise "b"),
      .rests "|abcabc" "d 2 f c" "|" (charwise "abcabc"),
      .rests "|abcabc" "2 d t c" "|c" (charwise "abcab"),
      .rests "|abcabcabc" "f c d ;" "ab|abc" (charwise "cabc"),
      .rests "|abcabc" "f c ; d ," "ab|c" (charwise "cab"),
      .rests "|abcabc" "t c d ;" "a|c" (charwise "bcab"),
      .rests "|abcabc" "t c ; d ," "abc|bc" (charwise "a"),
      .rests "abcab|c" "F a d ;" "|abc" (charwise "abc"),
      .rests "a|bcabc" "F a d ," "|bc" (charwise "abca"),
      .rests "abcab|c" "T a d ;" "a|bc" (charwise "bca"),
      .rests "abcab|ca" "T a d ," "abca|a" (charwise "bc"),
      .inserts "|abcabc" "c f c" "|abc" (charwise "abc"),
      .inserts "abcab|c" "c F a" "abc|c" (charwise "ab"),
      .rests "|abcabc" "y t c" "|abcabc" (charwise "ab"),
      .rests "ab|cabc" "y T a" "a|bcabc" (charwise "b"), .rests "|ax" "d t x" "|x" (charwise "a"),
      .inserts "|ax" "c t x" "|x" (charwise "a"),
      .rests "|abcabc" "y f c" "|abcabc" (charwise "abc"),
      .rests "abcab|c" "y F a" "abc|abc" (charwise "ab"),
      .inserts "abcab|c" "c T a" "abca|c" (charwise "b"), .givesUp "|abc" "d f z",
      .givesUp "|abc" "d F a", .givesUp "|ab\nz" "d t z", .givesUp "|abc" "d ;",
      .givesUp "|abc" "y ,", .givesUp "|abcabc" "d 3 f c",
      -- `=` re-indents the one row a find stays on, in a text with indent
      -- levels.
      .indents "[\n|\"abc\",\n      \"cba\"\n]" "= f c" "[\n  |\"abc\",\n      \"cba\"\n]",
      .indents "[\n|\"abc\",\n      \"cba\"\n]" "= t c" "[\n  |\"abc\",\n      \"cba\"\n]",
      .indents "[\n\"abc\"|,\n      \"cba\"\n]" "= F a" "[\n  |\"abc\",\n      \"cba\"\n]",
      .indents "[\n\"abc\"|,\n      \"cba\"\n]" "= T a" "[\n  |\"abc\",\n      \"cba\"\n]"]
  hand ++ derivedFromYank hand

/-- The pairs of an operator's key and a motion's key that take a character
the rows of `findOperatorRows` have, with the keys typed before the
operator left out: the operator key of the default tables the keys before
the motion end with (`operatorEnding`), and the motion's key, the last but
one. -/
def findOperatorPairs : List (String × String) :=
  findOperatorRows.filterMap fun row =>
    let tokens := (row.keys.splitOn " ").filter (· != "2")
    match tokens.reverse with
    | _ :: motion :: _ =>
      if charMotionKeys.contains motion then
        (operatorEnding (tokens.take (tokens.length - 2))).map (·, motion)
      else none
    | _ => none

/-- The rows of the oracle table for `f`, `t`, `F`, `T`, `;` and `,` as
moves, each written by hand from Vim 9.1's `:help f`, `:help t` and
`:help ;`: the keys, the text before with the cursor as a bar, and the text
after. -/
def findRows : List (String × String × String) :=
  [("f c", "|abcabc", "ab|cabc"), ("1 f c", "|abcabc", "ab|cabc"), ("2 f c", "|abcabc", "abcab|c"),
    ("f c", "ab|cabc", "abcab|c"), ("3 f c", "|abcabc", "|abcabc"), ("f z", "|abc", "|abc"),
    ("f x", "|ab\nx", "|ab\nx"), ("f x", "|ab\r\nx", "|ab\r\nx"), ("F a", "abca|bc", "abc|abc"),
    ("2 F a", "abcab|c", "|abcabc"), ("F a", "|abc", "|abc"), ("F x", "x\na|b", "x\na|b"),
    ("t c", "|abcabc", "a|bcabc"), ("2 t c", "|abcabc", "abca|bc"), ("t x", "|ax", "|ax"),
    ("t z", "|abc", "|abc"), ("t x", "|ab\nx", "|ab\nx"), ("T a", "abcab|c", "abca|bc"),
    ("2 T a", "abcab|c", "a|bcabc"), ("T x", "x|a", "x|a"), ("T x", "x\na|b", "x\na|b"),
    ("f c ;", "|abcabc", "abcab|c"), ("f c ; ,", "|abcabc", "ab|cabc"),
    ("f c 2 ;", "|abcabcabc", "abcabcab|c"), ("F a ;", "abcab|c", "|abcabc"),
    ("F a ,", "a|bcabc", "abc|abc"), ("t c ;", "|abcabc", "abca|bc"),
    ("t x ;", "|axbxcx", "ax|bxcx"), ("t x 2 ;", "|axbxcx", "ax|bxcx"),
    ("t x 3 ;", "|axbxcx", "axbx|cx"), ("T x ,", "x|axbx", "xax|bx"), ("T x ;", "xaxb|x", "x|axbx"),
    ("f c ; ; ,", "|abcabcabc", "abcab|cabc"), (";", "|abc", "|abc"), (",", "|abc", "|abc"),
    ("f z ;", "|abz", "ab|z"), ("2 f é", "|aébé", "aéb|é"), ("f é", "|aébé", "a|ébé"),
    ("f 1", "|a1b1", "a|1b1"), ("2 f 1", "|a1b1", "a1b|1"), ("f TAB", "|a\tb", "a|\tb"),
    ("f <Escape> l", "|abc", "a|bc"), ("v f c d", "|abcabc", "|abc"),
    ("v t c d", "|abcabc", "|cabc"), ("v F a d", "abcab|c", "ab|c")]

/-- The checks of evil's character finds (`Evil/Motions.lean`), on the
loop's driver over the editor's models, under the Vim scheme that ships
with evil's commands. -/
def evilFindChecks : List Check :=
  [{  name :=
        "f, t, F and T move within the line to the character their next key names, with and without a count, and not when the line has fewer; t and T stop one cell short and do not move with the character beside the cursor; ; and , repeat the last find, , in the other direction, and a till repeated with a count of 1 passes over the character beside the cursor; a character of several bytes, a digit and TAB are characters; f then <Escape> does nothing; and in a visual state a find extends the selection"
      run := evilRows findRows },
    { name :=
        "an operator over f, t, F, T, ; and , takes the range Vim 9.1 documents: f and t through the cell they lead to, F and T up to it, ; and , as the motion they run, and a find with nowhere to go gives the operator up"
      run := operatorRows findOperatorRows },
    { name :=
        "every operator key of the default tables with every motion key that takes a character has a row of findOperatorRows"
      run :=
        pure <|
          !charMotionKeys.isEmpty &&
            Vim.Default.operators.all fun (operator, _) =>
              charMotionKeys.all fun motion => findOperatorPairs.contains (operator, motion) },
    { name :=
        "a find is kept as the last find, also when it fails, and ; and , keep it as it was, its direction included; a find under an operator that fails is kept too, as Vim keeps the character"
      run :=
        let lastFind (fixture typed : String) : Option (Option Find) :=
          (evilDriver fixture).map fun driver => (evilFed driver typed).loop.state.lastFind
        pure
          (lastFind "|abc" "" == some none &&
            lastFind "|abc" "f c" == some (some { char := "c", forward := true, till := false }) &&
            lastFind "|abc" "T z" == some (some { char := "z", forward := false, till := true }) &&
            lastFind "|abcabc" "f c ; ," ==
              some (some { char := "c", forward := true, till := false }) &&
            lastFind "|abc" "d f z" ==
              some (some { char := "z", forward := true, till := false }) &&
            lastFind "|abc" "f b d T z" ==
              some (some { char := "z", forward := false, till := true }) &&
            lastFind "|abc" "d f c" ==
              some (some { char := "c", forward := true, till := false })) },
    { name :=
        "the move command runs a find with its argument after the motion's name, before the count"
      run :=
        pure <|
          match evilDriver "|abcabc" with
          | none => false
          | some driver =>
            let ran (arguments : List Argument) : String :=
              evilShown
                (driver.stepped
                    (driver.loop.invoke driver.handed { command := Vim.moveCommand, arguments })).1
            ran [.str "find-forward", .str "c", .nat 2] == "abcab|c" &&
              ran [.str "find-forward", .str "c"] == "ab|cabc" &&
              ran [.str "find-forward", .nat 1] == "|abcabc" &&
              ran [.str "find-again", .nat 0] == "|abcabc" },
    { name :=
        "the operate command takes a motion's argument after the motion's name, before the count and the register"
      run :=
        pure
          ((evilOperated "|abcabc"
                    [.str "delete", .str "motion", .str "find-forward", .str "c", .nat 2,
                      .str ""]).map
                (·.shown) ==
              some "|" &&
            (evilOperated "|abcabc"
                    [.str "delete", .str "motion", .str "till-forward", .str "c", .nat 0,
                      .str ""]).map
                (·.shown) ==
              some "|cabc") }]

/-- `driver` with the move command run by the motion `name` with `pattern`
as its argument and the count `count`, as an invocation no key yielded. -/
def evilSearchedBy (driver : EvilDriver) (name pattern : String) (count : Nat := 0) : EvilDriver :=
  (driver.stepped
      (driver.loop.invoke driver.handed
        { command := Vim.moveCommand, arguments := [.str name, .str pattern, .nat count] })).1

/-- One row of the search checks: the text before with the cursor as a bar,
the keys pressed first, the searches run then by invocation (a motion's
name, its pattern and a count), the keys pressed after them, and what is
left: the text with a bar at the cursor, and what the echo area says; with
config's case settings `case`, none by default. -/
structure SearchRow where
  /-- Config's case settings (`Loop.Registered.searchCase`). -/
  case : SearchCase := {}
  /-- The text before, with the cursor as a bar. -/
  before : String
  /-- The keys pressed first. -/
  first : String := ""
  /-- The searches run by invocation, in order. -/
  searches : List (String × String × Nat) := []
  /-- The keys pressed after them. -/
  keys : String := ""
  /-- The text after, with a bar at the cursor. -/
  after : String
  /-- What the echo area says after. -/
  echo : String := ""

/-- What is wrong with each of `rows`, if anything. -/
def searchRows (rows : List SearchRow) : IO Bool := do
  let wrong :=
    rows.filterMap fun row =>
      let handed : Loop.Keys Vim.Default.scheme :=
        { evilHanded with registered := { evilHanded.registered with searchCase := row.case } }
      match evilDriver row.before handed with
      | none => some s!"no driver for {repr row.before}"
      | some driver =>
        let driver := evilFed driver row.first
        let driver :=
          row.searches.foldl
            (fun driver (name, pattern, count) => evilSearchedBy driver name pattern count) driver
        let driver := evilFed driver row.keys
        let left := (evilShown driver, driver.loop.state.echo)
        if left == (row.after, row.echo) then none
        else
          some
            s!"{row.first} {repr row.searches} {row.keys} from {repr row.before} left {repr left}"
  unless wrong.isEmpty do
    throw (IO.userError ("; ".intercalate wrong))
  return true

/-- The search motions' rows as moves, each written by hand from Vim 9.1's
`:help /`, `:help n` and `:help star` under its default options: `/` and
`?` by invocation, with their patterns, and `n`, `N`, `*` and `#` by key. -/
def searchMoveRows : List SearchRow :=
  let forward (pattern : String) (count : Nat := 0) := ("search-forward", pattern, count)
  let backward (pattern : String) (count : Nat := 0) := ("search-backward", pattern, count)
  let bottom := Evil.wrapWarning true
  let top := Evil.wrapWarning false
  [ -- From before a match, at its start and inside it.
    { before := "|x foo foo", searches := [forward "foo"], after := "x |foo foo" },
    { before := "x |foo foo", searches := [forward "foo"], after := "x foo |foo" },
    { before := "x f|oo foo", searches := [forward "foo"], after := "x foo |foo" },
    -- `cpo-c`, across lines, and a count.
    { before := "|abababab", searches := [forward "abab"], after := "abab|abab" },
    { before := "a|b\nfoo", searches := [forward "foo"], after := "ab\n|foo" },
    { before := "|foo foo foo foo", searches := [forward "foo" 3], after := "foo foo foo |foo" },
    -- Wrapping, the only match at the cursor, and no match.
    { before := "foo |foo", searches := [forward "foo"], after := "|foo foo", echo := bottom },
    { before := "|foo", searches := [forward "foo"], after := "|foo", echo := bottom },
    { before := "|abc", searches := [forward "x"], after := "|abc",
      echo := Evil.patternNotFound "x" },
    -- Backward, strictly before the cursor, and wrapping.
    { before := "foo foo |foo", searches := [backward "foo"], after := "foo |foo foo" },
    { before := "foo f|oo", searches := [backward "foo"], after := "foo |foo" },
    { before := "|foo foo", searches := [backward "foo"], after := "foo |foo", echo := top },
    -- `n` and `N` after `/` and after `?`, with counts.
    { before := "|x foo foo foo", searches := [forward "foo"], keys := "n",
      after := "x foo |foo foo" },
    { before := "|x foo foo foo", searches := [forward "foo"], keys := "2 n",
      after := "x foo foo |foo" },
    { before := "|x foo foo foo", searches := [forward "foo"], keys := "N",
      after := "x foo foo |foo", echo := top },
    { before := "foo foo fo|o", searches := [backward "foo"], keys := "n",
      after := "foo |foo foo" },
    { before := "foo foo foo fo|o", searches := [backward "foo"], keys := "2 N",
      after := "foo |foo foo foo", echo := bottom },
    -- `N` does not change the direction kept.
    { before := "foo foo fo|o", searches := [backward "foo"], keys := "N n",
      after := "foo foo |foo", echo := top },
    -- The empty pattern is the last search's, in the new direction.
    { before := "|x foo foo", searches := [forward "foo", forward ""], after := "x foo |foo" },
    { before := "|x foo foo", searches := [forward "foo", forward "foo", backward ""],
      after := "x |foo foo" },
    { before := "|abc", searches := [forward ""], after := "|abc", echo := Evil.noPreviousPattern },
    { before := "|abc", keys := "n", after := "|abc", echo := Evil.noPreviousPattern },
    { before := "|abc", keys := "N", after := "|abc", echo := Evil.noPreviousPattern },
    -- An escaped special, a pattern of several bytes, and a carriage return.
    { before := "|axb a.b", searches := [forward "a\\.b"], after := "axb |a.b" },
    { before := "|é x é", searches := [forward "é"], after := "é x |é" },
    { before := "|a\r\nfoo", searches := [forward "foo"], after := "a\r\n|foo" },
    -- A pattern with `\n` matches across lines, as in Vim 9.1: the cursor
    -- lands on the match's first cell, and rests on its line's last
    -- character when the match starts on the line break; `n` never sticks
    -- there.
    { before := "|foo\nbar\nfoo\nbar", searches := [forward "foo\\nbar"],
      after := "foo\nbar\n|foo\nbar" },
    { before := "|a\n\n\nb\n\nc", searches := [forward "\\n\\n"], after := "a\n|\n\nb\n\nc" },
    { before := "|a\n\n\nb\n\nc", searches := [forward "\\n\\n"], keys := "n",
      after := "a\n\n\n|b\n\nc" },
    { before := "|a\n\n\nb\n\nc", searches := [forward "\\n\\n"], keys := "n n",
      after := "|a\n\n\nb\n\nc", echo := bottom },
    { before := "a\n\n\n|b\n\nc", searches := [backward "\\n\\n"], after := "a\n|\n\nb\n\nc" },
    { before := "|a\na\na", searches := [forward "a\\na"], after := "a\n|a\na" },
    { before := "|a\na\na", searches := [forward "a\\na"], keys := "n", after := "|a\na\na",
      echo := bottom },
    { before := "|a\nb\nc\n", searches := [forward "\\n"], after := "a\n|b\nc\n" },
    { before := "|a\nb\nc\n", searches := [forward "\\n"], keys := "n", after := "a\nb\n|c\n" },
    -- In a visual state a search extends the selection.
    { before := "|abcxdef", first := "v", searches := [forward "x"], keys := "d", after := "|def" },
    -- `*` on a word's start, inside it and on its last character.
    { before := "|foo bar foo", keys := "*", after := "foo bar |foo" },
    { before := "f|oo bar foo", keys := "*", after := "foo bar |foo" },
    { before := "fo|o bar foo", keys := "*", after := "foo bar |foo" },
    -- On a blank before a word: the first keyword after the cursor.
    { before := "foo| bar x bar", keys := "*", after := "foo bar x |bar" },
    -- Whole words only, and a word outside ASCII.
    { before := "|foo food foo_bar foo", keys := "*", after := "foo food foo_bar |foo" },
    { before := "|héllo x héllo", keys := "*", after := "héllo x |héllo" },
    -- Punctuation with no keyword after it: a literal, with no boundaries.
    { before := "|+= +=", keys := "*", after := "+= |+=" },
    { before := "| += +=", keys := "*", after := " += |+=" },
    -- No word in the line.
    { before := "a\n|  \nb", keys := "*", after := "a\n|  \nb", echo := Evil.noStringUnderCursor },
    { before := "a\n|\nb", keys := "#", after := "a\n|\nb", echo := Evil.noStringUnderCursor },
    -- The only occurrence: the cursor goes to the word's start, with the
    -- warning.
    { before := "x f|oo y", keys := "*", after := "x |foo y", echo := bottom },
    { before := "x f|oo y", keys := "#", after := "x |foo y", echo := top },
    { before := "|foo foo foo", keys := "2 *", after := "foo foo |foo" },
    -- `#` mirrored.
    { before := "foo bar |foo", keys := "#", after := "|foo bar foo" },
    { before := "foo bar f|oo", keys := "#", after := "|foo bar foo" },
    { before := "foo foo |foo", keys := "2 #", after := "|foo foo foo" },
    -- `n` after `*` keeps the whole word, `n` after `#` goes back, and `N`.
    { before := "|foo x foo food foo", keys := "* n", after := "foo x foo food |foo" },
    { before := "foo x foo x f|oo", keys := "# n", after := "|foo x foo x foo" },
    { before := "|foo x foo x foo", keys := "* N", after := "|foo x foo x foo" },
    -- `/` and `?` by key, through the minibuffer.
    { before := "|x foo foo", keys := "/ f o o RET", after := "x |foo foo" },
    { before := "x |foo foo", keys := "/ f o o RET", after := "x foo |foo" },
    { before := "x f|oo foo", keys := "/ f o o RET", after := "x foo |foo" },
    { before := "|abababab", keys := "/ a b a b RET", after := "abab|abab" },
    { before := "a|b\nfoo", keys := "/ f o o RET", after := "ab\n|foo" },
    { before := "|foo foo foo foo", keys := "3 / f o o RET", after := "foo foo foo |foo" },
    { before := "foo |foo", keys := "/ f o o RET", after := "|foo foo", echo := bottom },
    { before := "|foo", keys := "/ f o o RET", after := "|foo", echo := bottom },
    { before := "|abc", keys := "/ x RET", after := "|abc", echo := Evil.patternNotFound "x" },
    -- The failed search is kept, so `n` repeats it, and says E486, not E35.
    { before := "|abc", keys := "/ z RET n", after := "|abc", echo := Evil.patternNotFound "z" },
    { before := "foo foo |foo", keys := "? f o o RET", after := "foo |foo foo" },
    { before := "|foo foo", keys := "? f o o RET", after := "foo |foo", echo := top },
    { before := "|x foo foo foo", keys := "/ f o o RET n", after := "x foo |foo foo" },
    { before := "|x foo foo foo", keys := "/ f o o RET 2 n", after := "x foo foo |foo" },
    { before := "foo foo fo|o", keys := "? f o o RET n", after := "foo |foo foo" },
    { before := "x|ax", keys := "? x RET N n", after := "|xax" },
    { before := "|x foo foo", keys := "/ f o o RET / RET", after := "x foo |foo" },
    { before := "|x foo foo", keys := "/ f o o RET / RET ? RET", after := "x |foo foo" },
    { before := "|abc", keys := "/ RET", after := "|abc", echo := Evil.noPreviousPattern },
    { before := "|axb a.b", keys := "/ a \\ . b RET", after := "axb |a.b" },
    { before := "|é x é", keys := "/ é RET", after := "é x |é" },
    { before := "|a\r\nfoo", keys := "/ f o o RET", after := "a\r\n|foo" },
    { before := "|abcxdef", keys := "v / x RET d", after := "|def" },
    -- A cancelled prompt leaves nothing waiting: the next key is a key.
    { before := "|abc abc", keys := "/ b <Escape> l", after := "a|bc abc" },
    { before := "|abc abc", keys := "d / b <Escape> l", after := "a|bc abc" }]

/-- The rows of the oracle table for the operators over `n`, `N`, `*` and
`#`, each written by hand from Vim 9.1: each is exclusive, an operator
takes what lies from the cursor where the key was typed to where the search
leads, also when it wrapped and so leads back, and `*` takes from the
cursor, not from the word's start, which is where its search begins. The
two rules for an exclusive motion that ends in column 1 apply. The case and
shift operators' rows are derived from `y`'s (`derivedFromYank`). -/
def searchOperatorRows : List OperatorRow :=
  let offsetText := "|xx foo bar foo\n  foo baz\nend foo"
  let hand : List OperatorRow :=
    [.rests "|foo x foo y foo" "* 0 d n" "|foo y foo" (charwise "foo x "),
      .rests "|foo x foo y foo" "* * d N" "foo x |foo" (charwise "foo y "),
      { (OperatorRow.rests "|foo x foo y foo" "# d N" "|foo" (charwise "foo x foo y ")) with
        echo := Evil.wrapWarning true },
      .rests "f|oo x foo" "d *" "f|foo" (charwise "oo x "),
      .rests "foo x f|oo" "d #" "|oo" (charwise "foo x f"),
      .rests "|foo x foo x foo" "* 0 y n" "|foo x foo x foo" (charwise "foo x "),
      .inserts "|foo x foo" "c *" "|foo" (charwise "foo x "),
      .rests "|foo x foo x foo" "* 0 d 2 n" "|foo" (charwise "foo x foo x "),
      -- The column-1 rules: from the line's first non-blank, whole lines;
      -- from after it, up to the line before's end.
      .rests "|foo\nfoo" "d *" "|foo" (linewise "foo\n"),
      .rests "x |foo\nfoo" "d *" "x| \nfoo" (charwise "foo"), .givesUp "|abc" "d n",
      .givesUp "|abc" "c N", .givesUp "a\n|  \nb" "d *",
      -- `/` and `?` through the minibuffer.
      .rests "|foo bar" "d / b a r RET" "|bar" (charwise "foo "),
      .rests "foo bar f|oo" "d ? b a r RET" "foo |oo" (charwise "bar f"),
      .rests "|foo bar" "y / b a r RET" "|foo bar" (charwise "foo "),
      .inserts "|abcxdef" "c / x RET" "|xdef" (charwise "abc"),
      .rests "|foo bar foo bar" "d 2 / b a r RET" "|bar" (charwise "foo bar foo "),
      .rests "|foo\nbar" "d / b a r RET" "|bar" (linewise "foo\n"),
      .rests "x|foo\nbar" "d / b a r RET" "|x\nbar" (charwise "foo"),
      .rests "foo\n|bar" "d ? f o o RET" "|bar" (linewise "foo\n"),
      .rests "foo bar f|oo" "y ? b a r RET" "foo |bar foo" (charwise "bar f"),
      .givesUp "|abc" "d / z RET", .givesUp "|abc" "c ? z RET", .givesUp "|abc" "d / RET",
      -- `=` re-indents the rows from the cursor to where the search leads, in
      -- a text with indent levels.
      .indents "[\n|1,\n      2,\n 3\n]" "= / 3 RET" "[\n  |1,\n  2,\n  3\n]",
      .indents "[\n1,\n      2,\n |3\n]" "= ? 1 RET" "[\n  |1,\n  2,\n  3\n]",
      -- An offset decides the reach (Vim 9.1): `e` inclusive, in any part of
      -- a `;` line; a line offset, of the last part, whole lines; otherwise
      -- exclusive; `n` by the offset kept.
      .rests offsetText "d / f o o RET" "|foo bar foo\n  foo baz\nend foo" (charwise "xx "),
      .rests offsetText "d / f o o / e RET" "| bar foo\n  foo baz\nend foo" (charwise "xx foo"),
      .rests offsetText "d / f o o / e - 1 RET" "|o bar foo\n  foo baz\nend foo" (charwise "xx fo"),
      .rests offsetText "d / f o o / e + 1 RET" "|bar foo\n  foo baz\nend foo" (charwise "xx foo "),
      .rests offsetText "d / f o o / s + 1 RET" "|oo bar foo\n  foo baz\nend foo" (charwise "xx f"),
      .rests offsetText "d / f o o / s - 1 RET" "| foo bar foo\n  foo baz\nend foo" (charwise "xx"),
      .rests offsetText "d / f o o / + 0 RET" "  |foo baz\nend foo" (linewise "xx foo bar foo\n"),
      .rests offsetText "d / f o o / + 1 RET" "|end foo" (linewise "xx foo bar foo\n  foo baz\n"),
      .rests "xx f|oo bar foo\n  foo baz\nend foo" "d / b a z / - 1 RET" "  |foo baz\nend foo"
        (linewise "xx foo bar foo\n"),
      .rests offsetText "d / f o o / e ; / b a r RET" "|ar foo\n  foo baz\nend foo"
        (charwise "xx foo b"),
      .rests offsetText "d / f o o / + 1 ; / b a z RET" "|baz\nend foo"
        (charwise "xx foo bar foo\n  foo "),
      .rests offsetText "d / f o o / ; / b a z / + 0 RET" "|end foo"
        (linewise "xx foo bar foo\n  foo baz\n"),
      .rests offsetText "/ f o o / e RET 0 d n" "| bar foo\n  foo baz\nend foo" (charwise "xx foo"),
      .rests offsetText "/ f o o / + 1 RET g g d n" "|end foo"
        (linewise "xx foo bar foo\n  foo baz\n"),
      .rests "xx foo bar foo\n  foo baz\nend fo|o" "d ? f o o ? e RET" "xx foo bar foo\n  f|o"
        (charwise "o baz\nend foo"),
      .rests "xx foo bar foo\n  foo baz\n|end foo" "d ? f o o ? e RET" "xx foo bar foo\n  fo|nd foo"
        (charwise "o baz\ne"),
      .rests "|ab\nfoo" "d / f o o / e RET" "|" (linewise "ab\nfoo\n"),
      .rests "|ab\ncd" "d / c / s RET" "|cd" (linewise "ab\n"),
      .rests offsetText "y / f o o / e RET" offsetText (charwise "xx foo"),
      .rests offsetText "v / f o o / e RET d" "| bar foo\n  foo baz\nend foo" (charwise "xx foo"),
      .rests "xx |foo bar foo\n  foo baz\nend foo" "v / f o o / + 1 RET d" "xx | foo baz\nend foo"
        (charwise "foo bar foo\n ")]
  hand ++ derivedFromYank hand

/-- The pairs of an operator's key and a motion's key that asks that the
rows of `searchOperatorRows` have, with the keys typed before the operator
left out: an operator key of the default tables first (`splitOperator`),
and the motion's key after it. -/
def searchOperatorPairs : List (String × String) :=
  let asking : List String :=
    Vim.Default.motions.filterMap fun (key, bound) =>
      match bound with
      | .promptMotion .. => some key
      | _ => none
  searchOperatorRows.filterMap fun row =>
    match splitOperator ((row.keys.splitOn " ").filter (· != "2")) with
    | some (operator, motion :: _) =>
      if asking.contains motion then some (operator, motion) else none
    | _ => none

/-- `lines` joined with line feeds, with a bar at Vim's `(line, col)`: the
line from 1 and the column a byte from 1. -/
def vimAt (lines : List String) (line col : Nat) : String :=
  "\n".intercalate <|
    (lines.zip (List.range lines.length)).map fun (text, index) =>
      if index + 1 == line then
        let bytes := text.toUTF8
        String.fromUTF8! (bytes.extract 0 (col - 1)) ++ "|" ++
          String.fromUTF8! (bytes.extract (col - 1) bytes.size)
      else text

/-- The rows of Table O of the vim-search roadmap's phase 5, as moves: `/`
and `?` with an offset (`:help search-offset`), `n` and `N` reusing it, the
empty pattern, counts and `;` (`:help //;`), the separators, and steps
across lines and over characters of several bytes, each written from Vim
9.1's answer. `L` is the three lines `xx foo bar foo`, `  foo baz`, `end
foo`, and a row starts at its first character unless it says. -/
def searchOffsetRows : List SearchRow :=
  let forward (line : String) (count : Nat := 0) := ("search-forward", line, count)
  let backward (line : String) (count : Nat := 0) := ("search-backward", line, count)
  let lText := ["xx foo bar foo", "  foo baz", "end foo"]
  let l (line col : Nat) := vimAt lText line col
  let bottom := Evil.wrapWarning true
  let top := Evil.wrapWarning false
  let moves (before : String) (line : String) (after : String) (keys : String := "")
    (echo : String := "") : SearchRow := { before, searches := [forward line], keys, after, echo }
  [ -- A character offset from the match's last character or its start; a
    -- bare sign is 1, and a number after `e` or `s` is `+N`.
    moves (l 1 1) "foo/e" (l 1 6), moves (l 1 1) "foo/e+1" (l 1 7), moves (l 1 1) "foo/e-1" (l 1 5),
    moves (l 1 1) "foo/e2" (l 1 8), moves (l 1 1) "foo/e+" (l 1 7), moves (l 1 1) "foo/e-" (l 1 5),
    moves (l 1 1) "foo/s" (l 1 4), moves (l 1 1) "foo/s+1" (l 1 5), moves (l 1 1) "foo/s-1" (l 1 3),
    moves (l 1 1) "foo/b+2" (l 1 6), moves (l 1 1) "foo/b-" (l 1 3), moves (l 1 1) "foo/s2" (l 1 6),
    -- A line offset: the line's first column, clamped to the first and the
    -- last line.
    moves (l 1 1) "foo/+1" (l 2 1), moves (l 1 1) "foo/1" (l 2 1), moves (l 1 1) "foo/+" (l 2 1),
    moves (l 2 1) "foo/-" (l 1 1), moves (l 2 1) "foo/-1" (l 1 1), moves (l 1 1) "foo/+0" (l 1 1),
    moves (l 1 1) "baz/+0" (l 2 1), moves (l 1 1) "foo/+9" (l 3 1), moves (l 2 1) "foo/-9" (l 1 1),
    -- No offset after a closing `/`; junk after the offset is ignored.
    moves (l 1 1) "foo/" (l 1 4), moves (l 1 1) "foo/x" (l 1 4), moves (l 1 1) "foo/ex" (l 1 6),
    moves (l 1 1) "foo/e+1x" (l 1 7),
    -- A step past a line's last character goes to the next line's start,
    -- rests on an empty line, and stops at the text's last character; back
    -- over a line's start to the line above's last character, and stops at
    -- the text's start, where the search, run off its end, wrapped.
    moves (vimAt ["foo", "bar"] 1 3) "foo/e+1" (vimAt ["foo", "bar"] 2 1),
    moves (vimAt ["xbar", "zz"] 1 1) "bar/e+1" (vimAt ["xbar", "zz"] 2 1),
    moves (vimAt ["xbar", "zz"] 1 1) "bar/e+2" (vimAt ["xbar", "zz"] 2 2),
    moves (vimAt ["xbar", "zz"] 1 1) "bar/e+5" (vimAt ["xbar", "zz"] 2 2),
    moves (vimAt ["ab", "", "c"] 1 1) "b/e+1" (vimAt ["ab", "", "c"] 2 1),
    moves (vimAt ["ab", "xc"] 1 1) "x/s-1" (vimAt ["ab", "xc"] 1 2),
    moves (vimAt ["ab", "xc"] 1 2) "x/s-3" (vimAt ["ab", "xc"] 1 1) (echo := bottom),
    -- Steps are characters, not bytes.
    moves (vimAt ["xaé aé"] 1 1) "a/s+1" (vimAt ["xaé aé"] 1 3),
    moves (vimAt ["xaé aé"] 1 1) "a/e+1" (vimAt ["xaé aé"] 1 7) (keys := "n"),
    -- The end of a match across lines, and of one that ends on the line
    -- feed, which rests on the line's last character.
    moves (vimAt ["ab", "cd"] 1 1) "b\\nc/e" (vimAt ["ab", "cd"] 2 1),
    moves (vimAt ["ab", "cd", "ab", "cd"] 1 1) "b\\nc/e" (vimAt ["ab", "cd", "ab", "cd"] 4 1)
      (keys := "n"),
    moves (vimAt ["ab", "cd"] 1 1) "b\\n/e" (vimAt ["ab", "cd"] 1 2),
    moves (vimAt ["ab", "cd"] 1 1) "\\n/e" (vimAt ["ab", "cd"] 1 2),
    -- Backward, the match whose end is before the cursor.
    { before := l 3 7, searches := [backward "foo?e"], after := l 2 5 },
    { before := l 3 7, searches := [backward "foo?+1"], after := l 3 1 },
    { before := l 3 7, searches := [backward "foo?b-1"], after := l 3 4 },
    -- `n` and `N` reuse the offset, the character offset taken from the
    -- cursor first.
    moves (l 1 1) "foo/e" (l 1 14) (keys := "n"), moves (l 1 1) "foo/e" (l 2 5) (keys := "n n"),
    moves (l 1 1) "foo/e" (l 3 7) (keys := "N") (echo := top),
    moves (l 1 1) "foo/e" (l 1 6) (keys := "n N"), moves (l 1 1) "foo/e-1" (l 1 13) (keys := "n"),
    moves (l 1 1) "foo/e+1" (l 2 1) (keys := "n"), moves (l 1 1) "foo/s+1" (l 1 13) (keys := "n"),
    moves (l 1 1) "foo/s-1" (l 1 11) (keys := "n"), moves (l 1 1) "foo/s+2" (l 2 5) (keys := "n n"),
    moves (l 1 1) "foo/+1" (l 3 1) (keys := "n"), moves (l 2 1) "foo/-1" (l 1 1) (keys := "n"),
    { before := l 3 7, searches := [backward "foo?e"], keys := "n", after := l 1 14 },
    { before := l 1 1, searches := [backward "foo?e"], keys := "N", after := l 1 6,
      echo := bottom },
    moves (l 3 1) "foo/e+1" (l 2 6) (keys := "N"),
    moves (vimAt ["aaaaaa"] 1 1) "aa/e" (vimAt ["aaaaaa"] 1 4) (keys := "n"),
    moves (vimAt ["aaaaaa"] 1 1) "aa/e" (vimAt ["aaaaaa"] 1 6) (keys := "n n"),
    moves (vimAt ["aaaaaa"] 1 1) "aa" (vimAt ["aaaaaa"] 1 5) (keys := "n"),
    -- With `e` a match under the cursor counts, its end being after it; a
    -- subtraction that runs off the text's start searches from outside it,
    -- taking the text's first match, and one off its end, backward, the
    -- last.
    moves (vimAt ["foo bar foo"] 1 1) "foo/e" (vimAt ["foo bar foo"] 1 3),
    moves (vimAt ["foo bar foo"] 1 1) "foo/s+1" (vimAt ["foo bar foo"] 1 2),
    moves (vimAt ["foo bar foo"] 1 1) "foo/s" (vimAt ["foo bar foo"] 1 9),
    moves (vimAt ["foo bar foo"] 1 1) "foo/e-1" (vimAt ["foo bar foo"] 1 2),
    moves (vimAt ["foo bar foo"] 1 2) "foo/e+1" (vimAt ["foo bar foo"] 1 4),
    moves (vimAt ["xfoo bar foo"] 1 2) "foo/s+1" (vimAt ["xfoo bar foo"] 1 3),
    moves (vimAt ["xfoo bar foo"] 1 3) "foo/s+1" (vimAt ["xfoo bar foo"] 1 11),
    moves (vimAt ["xfoo bar foo"] 1 1) "foo/b-1" (vimAt ["xfoo bar foo"] 1 9),
    { before := vimAt ["foo bar foo"] 1 11, searches := [backward "foo?s-1"],
      after := vimAt ["foo bar foo"] 1 8 },
    { before := vimAt ["foo bar foo x"] 1 13, searches := [backward "foo?e+1"],
      after := vimAt ["foo bar foo x"] 1 12 },
    moves (vimAt ["foo bar foo"] 1 1) "foo/e+1" (vimAt ["foo bar foo"] 1 11) (keys := "n"),
    moves (vimAt ["foo bar foo", "z"] 1 1) "foo/e+1" (vimAt ["foo bar foo", "z"] 1 4) (keys :=
      "n n") (echo := bottom),
    -- The empty line is the last pattern and its offset; `//` the last
    -- pattern with the offset typed, none when none is; a typed pattern and
    -- `*` set none.
    { before := l 1 1, searches := [forward "foo/e", forward ""], after := l 1 14 },
    { before := l 1 1, searches := [forward "foo/e", forward "/"], after := l 1 12 },
    { before := l 1 1, searches := [forward "foo/e", forward "/s"], after := l 1 12 },
    { before := l 3 7, searches := [forward "foo/e", backward ""], after := l 3 7, echo := top },
    { before := l 1 1, searches := [forward "foo/e", forward "bar"], keys := "n", after := l 1 8,
      echo := bottom },
    moves (vimAt ["foo bar foo bar foo"] 1 1) "foo/e" (vimAt ["foo bar foo bar foo"] 1 5) (keys :=
      "w * n") (echo := bottom),
    -- A count, to each part.
    { before := l 1 1, searches := [forward "foo/e" 2], after := l 1 14 },
    { before := l 1 1, searches := [forward "foo/+1" 2], after := l 2 1 },
    moves (l 1 1) "foo/e" (l 2 5) (keys := "2 n"),
    { before := l 1 1, searches := [forward "foo/;/foo" 2], after := l 3 5 },
    -- `;` runs another search from where the one before led; `n` repeats
    -- the last part, with its offset, and an empty part is the pattern just
    -- set.
    moves (l 1 1) "foo/;/bar" (l 1 8), moves (l 1 1) "bar/;?xx" (l 1 1),
    moves (l 1 1) "foo/e;/o" (l 1 13), moves (l 1 1) "foo/+1;/baz" (l 2 7),
    moves (l 1 1) "foo/;/foo" (l 1 12), moves (l 1 1) "foo/;/foo" (l 2 3) (keys := "n"),
    moves (l 1 1) "bar/e;/foo/" (l 2 3) (keys := "n"), moves (l 1 1) "foo/;/" (l 1 12),
    moves (l 1 1) "foo/;//e" (l 1 6), moves (l 1 1) "foo/e ;/bar" (l 1 6),
    -- A part that fails leaves the cursor where it was, its pattern kept;
    -- `;` and no separator is E386, the part before it kept; `;` before a
    -- closing separator is part of the pattern.
    moves (l 1 1) "zzz/;/foo" (l 1 1) (echo := Evil.patternNotFound "zzz"),
    moves (l 1 1) "foo/;/zzz" (l 1 1) (echo := Evil.patternNotFound "zzz"),
    moves (l 1 1) "foo/;/zzz" (l 1 1) (keys := "n") (echo := Evil.patternNotFound "zzz"),
    moves (l 1 1) "foo/;x" (l 1 1) (echo := Evil.noSeparatorAfterSemicolon),
    moves (l 1 1) "foo/;x" (l 1 4) (keys := "n"),
    moves (l 1 1) "foo;/bar" (l 1 1) (echo := Evil.patternNotFound "foo;"),
    -- Separators: escaped, and `\?` a literal `?` after `?`.
    moves (vimAt ["xx a/b"] 1 1) "a\\/b/e" (vimAt ["xx a/b"] 1 6),
    moves (vimAt ["xx a?b"] 1 1) "a?b/e" (vimAt ["xx a?b"] 1 6),
    { before := vimAt ["a?b xx"] 1 6, searches := [backward "a\\?b?e"],
      after := vimAt ["a?b xx"] 1 3 },
    { before := vimAt ["a/b xx"] 1 6, searches := [backward "a/b?e"],
      after := vimAt ["a/b xx"] 1 3 },
    -- By key, through the minibuffer, and a line recalled after the other
    -- separator, its separators turned.
    { before := l 1 1, keys := "/ f o o / e RET", after := l 1 6 },
    { before := l 1 1, keys := "/ f o o / e - 1 RET", after := l 1 5 },
    { before := l 1 1, keys := "/ f o o / + 1 RET", after := l 2 1 },
    { before := l 3 7, keys := "? f o o ? e RET", after := l 2 5 },
    { before := l 1 1, keys := "/ f o o / ; / b a r RET", after := l 1 8 },
    { before := vimAt ["a q b q"] 1 1, keys := "? q ? e RET / <ArrowUp> RET",
      after := vimAt ["a q b q"] 1 3, echo := bottom }]

/-- The rows of Table C of the vim-search roadmap's phase 5, as moves: how
`/`, `?`, `n`, `*` and `#` fold case under config's `ignorecase` and
`smartcase` and a pattern's `\c` and `\C`, each written from Vim 9.1's
answer on literal patterns. In `x Foo foo FOO` from the start, folding
lands on `Foo` and keeping case on `foo`. -/
def searchCaseRows : List SearchRow :=
  let forward (pattern : String) := ("search-forward", pattern, 0)
  let text := "|x Foo foo FOO"
  let folded := "x |Foo foo FOO"
  let kept := "x Foo |foo FOO"
  let ic : SearchCase := { ignoreCase := true }
  let icScs : SearchCase := { ignoreCase := true, smartCase := true }
  [{ before := text, searches := [forward "foo"], after := kept },
    -- `\c` anywhere folds, and wins over `\C`.
    { before := text, searches := [forward "foo\\c"], after := folded },
    { before := text, searches := [forward "\\cfoo"], after := folded },
    { before := text, searches := [forward "f\\coo"], after := folded },
    { before := text, searches := [forward "FOO\\c"], after := folded },
    { before := text, searches := [forward "\\c\\CFOO"], after := folded },
    { before := text, searches := [forward "\\C\\cFOO"], after := folded },
    -- ignorecase folds, unless `\C` keeps case.
    { case := ic, before := text, searches := [forward "foo"], after := folded },
    { case := ic, before := text, searches := [forward "foo\\C"], after := kept },
    { case := ic, before := text, searches := [forward "\\Cfoo"], after := kept },
    { case := ic, before := text, searches := [forward "FOO"], after := folded },
    -- smartcase keeps case for a pattern with a capital, and does nothing
    -- without ignorecase.
    { case := icScs, before := text, searches := [forward "foo"], after := folded },
    { case := icScs, before := "x |Foo foo FOO", searches := [forward "FOO"],
      after := "x Foo foo |FOO" },
    { case := icScs, before := text, searches := [forward "Foo"], after := folded },
    { case := icScs, before := text, searches := [forward "fOo\\c"], after := folded },
    { case := { smartCase := true }, before := text, searches := [forward "fOO"], after := text,
      echo := Evil.patternNotFound "fOO" },
    -- By key, through the minibuffer.
    { case := ic, before := text, keys := "/ f o o RET", after := folded },
    { case := ic, before := "x Foo foo |FOO", keys := "? f o o RET", after := kept },
    { case := icScs, before := text, keys := "/ F o o RET n", after := folded,
      echo := Evil.wrapWarning true },
    -- * and # fold by ignorecase and leave smartcase aside, as do n and an
    -- empty pattern after them.
    { case := icScs, before := "|Foo foo FOO", keys := "*", after := "Foo |foo FOO" },
    { case := icScs, before := "|Foo foo FOO", keys := "* n", after := "Foo foo |FOO" },
    { case := icScs, before := "Foo foo |FOO", keys := "#", after := "Foo |foo FOO" },
    { case := icScs, before := "|Foo foo FOO", keys := "* / RET", after := "Foo foo |FOO" },
    { case := icScs, before := "|Foo foo FOO", keys := "* / / RET", after := "Foo foo |FOO" },
    -- smartcase is each part's of a `;` line.
    { case := icScs, before := "a |x b B", searches := [forward "a/;/B"], after := "a x b |B",
      echo := Evil.wrapWarning true },
    { case := icScs, before := "A |x B b", searches := [forward "A/;/b"], after := "A x |B b",
      echo := Evil.wrapWarning true },
    { before := "|Foo foo Foo", keys := "*", after := "Foo foo |Foo" }]

/-- The rows of the search history (Table H of the vim-search roadmap's
phase 5, from Vim 9.1), as `evilRows` reads them: the searches typed share
one history, which `<ArrowUp>` recalls from with the text before the bar as
a prefix and `S-<ArrowUp>`, `<PageUp>` and `C-p` without; a line cancelled
with `<Escape>` is added, and so are the patterns of `*` and `#`; under an
operator the line typed and their patterns are added too. -/
def searchHistoryRows : List (String × String × String) :=
  let text := "|x fab far fob"
  let typed := "/ f a b RET / f a r RET g g"
  [(s!"{typed} / <ArrowUp> RET", text, "x fab |far fob"),
    (s!"{typed} / <ArrowUp> <ArrowUp> RET", text, "x |fab far fob"),
    (s!"{typed} / f a <ArrowUp> <ArrowUp> <ArrowDown> RET", text, "x fab |far fob"),
    -- With the prefix `fab` only `fab` counts; without, `far` is newer.
    (s!"{typed} / f a b <ArrowUp> RET", text, "x |fab far fob"),
    (s!"{typed} / f a b S-<ArrowUp> RET", text, "x fab |far fob"),
    (s!"{typed} / f a b <PageUp> RET", text, "x fab |far fob"),
    (s!"{typed} / f a b C-p RET", text, "x fab |far fob"),
    (s!"{typed} / f a b C-p C-p C-n RET", text, "x fab |far fob"),
    -- `<Escape>` adds the line, and `?` and `/` share the history.
    ("/ f o b <Escape> / <ArrowUp> RET", text, "x fab far |fob"),
    ("? f o b RET g g / <ArrowUp> RET", text, "x fab far |fob"),
    -- `*` adds its pattern: two steps back is `\<fab\>`, the whole word.
    ("* / f a b RET g g / <ArrowUp> <ArrowUp> RET", "|fab x fab_y fab", "fab x fab_y |fab"),
    -- Under an operator the line typed, `*`'s pattern and `#`'s are added
    -- too: two steps back is the operator's search, where `fab` alone would
    -- stop at `fab_`.
    ("w d / f a b RET / f o b RET g g / <ArrowUp> <ArrowUp> RET", "|x fob fab fob", "x |fab fob"),
    ("d * / f a b RET g g / <ArrowUp> <ArrowUp> RET", "x fab_z |fab y fab fab", "x fab_z |fab fab"),
    ("y # / f a b RET g g / <ArrowUp> <ArrowUp> RET", "x fab_y fab |fab", "x fab_y |fab fab")]

/-- The checks of evil's searches (`Evil/Motions.lean`), on the loop's
driver over the editor's models, under the Vim scheme that ships with
evil's commands, the text model answering the searches of literal
patterns. -/
def evilSearchChecks : List Check :=
  [{  name :=
        "an accepted search whose match lies inside a folded range unfolds that range and puts the cursor on the match's first byte, n does the same for a second folded range, and a search that fails unfolds nothing"
      run :=
        pure <|
          -- Rows 1 to 3 and rows 4 to 5 folded, each holding a `baz`.
          let text := "|x0\nfoo\nbaz 1\nqux\nmid\nbaz 2\nend"
          let folds : Array Foldable :=
            #[{ start := 3, stop := 16, key := "one", text := "[one]", folded := true },
              { start := 17, stop := 26, key := "two", text := "[two]", folded := true }]
          let plain := (barred text).1
          match foldedEvilDriver text folds with
          | none => false
          | some driver =>
            let found := evilFed driver "/ b a z RET"
            let next := evilFed found "n"
            let missed := evilFed driver "/ z z z RET"
            evilFolded found == some [false, true] && evilShown found == withBar plain 7 &&
              evilSceneFolds found == some ["[two]"] &&
              evilFolded next == some [false, false] &&
              evilShown next == withBar plain 21 &&
              evilSceneFolds next == some [] &&
              evilFolded missed == some [true, true] &&
              evilShown missed == withBar plain 0 },
    { name :=
        "an accepted search whose match lies inside two nested folded ranges unfolds both, the outer and the inner, and puts the cursor on the match's first byte"
      run :=
        pure <|
          -- Rows 1 to 4 folded, and rows 2 to 3 inside them, the `baz` on row 3.
          let text := "|x0\nfoo\nbar\nbaz 1\nqux\nend"
          let folds : Array Foldable :=
            #[{ start := 3, stop := 20, key := "outer", text := "[outer]", folded := true },
              { start := 7, stop := 16, key := "inner", text := "[inner]", folded := true }]
          let found := (foldedEvilDriver text folds).map (evilFed · "/ b a z RET")
          found.bind evilFolded == some [false, false] &&
            found.map evilShown == some (withBar (barred text).1 11) &&
            found.bind evilSceneFolds == some [] },
    { name :=
        "/ and ? (by invocation and by key, through the minibuffer), n, N, * and # move as Vim 9.1 documents for a literal pattern: from before, at and inside a match, cpo-c, across lines, with counts, wrapping with Vim's warning, not found with E486, n with no last search with E35, N keeping the direction, the empty pattern the last one, whole words for * and #, from the word's start, and a visual selection extended"
      run := searchRows searchMoveRows },
    { name :=
        "/, ?, n, * and # fold case as Vim 9.1 does under ignorecase and smartcase and a pattern's \\c and \\C: \\c anywhere folds and wins over \\C, smartcase keeps case for a capital and does nothing alone, and * and # leave smartcase aside, as n and an empty pattern after them do"
      run := searchRows searchCaseRows },
    { name :=
        "/ and ? with an offset, and n and N after them, land as Vim 9.1's do: from the match's last character or its start, or a line's start, the offset first taken from the cursor and from outside the text where that runs off it; the empty pattern keeps the offset and // sets its own; a count and ; run each part from where the one before led, a part that fails or an E386 leaving the cursor where it was"
      run := searchRows searchOffsetRows },
    { name :=
        "/ and ? share one history of the lines typed, as Vim 9.1's: <ArrowUp> and <ArrowDown> recall with the text before the bar as a prefix, S-<ArrowUp>, <PageUp> and C-p without, a line cancelled with <Escape> is added, and * and # add their pattern, also under an operator"
      run := evilRows searchHistoryRows },
    { name :=
        "the searches' history holds each line typed once, newest last, with the separator it was typed after, and * and # add their pattern with none, as Vim 9.1's nv_ident does, # with its ? escaped, so * then # leave one entry and a line typed after / or ? is another; under an operator the entry they add alone; an empty line and n add nothing; a line typed after ? is recalled after / with its separators turned, and one * or # added with / or ? escaped where it is not already"
      run :=
        let entriesIn (text typed : String) : Option (List (String × Option Char)) :=
          (evilDriver text).map fun driver =>
            ((evilFed driver typed).loop.state.history Prompt.searchHistory).entries.toList.map
              fun entry => (entry.text, entry.separator)
        let entries := entriesIn "|x fab far fob"
        -- A whole word `fab` after the cursor and before it, for `*` and `#`
        -- to reach under an operator.
        let words := "x fab_z |fab y fab fab"
        pure <|
          entriesIn words "d *" == entriesIn words "*" &&
            (entriesIn words "*").map (·.map (·.1)) == some ["\\<fab\\>"] &&
            entriesIn words "y #" == entriesIn words "#" &&
            (entriesIn words "#").map (·.map (·.1)) == some ["\\<fab\\>"] &&
            entries "/ f a b RET / f a r RET / f a b RET n / RET" ==
              some [("far", some '/'), ("fab", some '/')] &&
            entries "w * #" == some [("\\<fab\\>", none)] &&
            entries "w * *" == some [("\\<fab\\>", none)] &&
            entriesIn words "y #" == some [("\\<fab\\>", none)] &&
            entries "w * / \\ < f a b \\ > RET" ==
              some [("\\<fab\\>", none), ("\\<fab\\>", some '/')] &&
            entries "w # ? \\ < f a b \\ > RET" ==
              some [("\\<fab\\>", none), ("\\<fab\\>", some '?')] &&
            -- `#` escapes `?` in the line it adds, not in its search;
            -- recalled after `/` it is as added, `*`'s after `?` has the
            -- `?` escaped.
            entriesIn "x ?/ ?/ ?/" "w #" == some [("\\?\\/", none)] &&
            ((evilDriver "x ?/ ?/ ?/").map fun driver =>
                evilMinibufferText (evilFed driver "w # / <ArrowUp>")) ==
              some (some "\\?\\/") &&
            ((evilDriver "x ?/ ?/ ?/").map fun driver =>
                evilMinibufferText (evilFed driver "w * ? <ArrowUp>")) ==
              some (some "\\?\\/") &&
            ((evilDriver "x ?/ ?/ ?/").map fun driver =>
                evilMinibufferText (evilFed driver "w * / <ArrowUp>")) ==
              some (some "?\\/") &&
            ((evilDriver "|x q?e").map fun driver =>
                evilMinibufferText (evilFed driver "? q ? e RET / <ArrowUp>")) ==
              some (some "q/e") },
    { name :=
        "an operator over /, ?, n, N, * and # takes the range Vim 9.1 documents: exclusive, from the cursor to where the search leads, also back over a wrap, with the rules for an exclusive motion that ends in column 1, and a search with nowhere to go gives the operator up with E486, E35 or E348"
      run := do
        let rows ← operatorRows searchOperatorRows
        return rows &&
            evilGaveUp (evilEdited "|abc" "d / z RET") "|abc" (Evil.patternNotFound "z") &&
            evilGaveUp (evilEdited "|abc" "d n") "|abc" Evil.noPreviousPattern &&
            evilGaveUp (evilEdited "a\n|  \nb" "d *") "a\n|  \nb" Evil.noStringUnderCursor },
    { name :=
        "every operator key of the default tables with / and ?, the motion keys that ask, has a row of searchOperatorRows"
      run :=
        pure <|
          Vim.Default.operators.all fun (operator, _) =>
            ["/", "?"].all fun motion => searchOperatorPairs.contains (operator, motion) },
    { name :=
        "an answer for the input scheme is handed to the scheme and no command of the reserved name is looked up: with nothing asked, a command registered under it does not run; after / it completes the search"
      run :=
        let reserved : Dispatched := fun _ => do
          message "the reserved name ran"
          return none
        pure <|
          match evilDriver "|x foo" (evilHanded #[] [(InputScheme.answerName, reserved)]) with
          | none => false
          | some driver =>
            let answer (driver : EvilDriver) : EvilDriver :=
              (driver.stepped
                  (driver.loop.invoke driver.handed
                    { command := InputScheme.answerName, arguments := [.str "foo"] })).1
            let unasked := answer driver
            -- The prompt was closed without an answer, and no key came
            -- since: an answer that comes now completes the edit.
            let asked := answer (evilFed driver "/ <Escape>")
            unasked.loop.state.echo.isEmpty && evilShown unasked == "|x foo" &&
              asked.loop.state.echo.isEmpty &&
              evilShown asked == "x |foo" },
    { name :=
        "a search is kept as the last search, pattern and direction: * keeps the whole word, escaped, and # keeps it going back; n and N keep it as it was; a search that fails as a move is kept, as Vim keeps the pattern; a search under an operator that fails is kept, as Vim keeps the pattern"
      run :=
        let last (fixture typed : String) : Option (Option Search) :=
          (evilDriver fixture).map fun driver => (evilFed driver typed).loop.state.lastSearch
        pure
          (last "|foo" "" == some none &&
            last "|foo foo" "*" ==
              some (some { pattern := "\\<foo\\>", forward := true, smartCase := false }) &&
            last "|foo foo" "#" ==
              some (some { pattern := "\\<foo\\>", forward := false, smartCase := false }) &&
            last "|foo foo" "* N" ==
              some (some { pattern := "\\<foo\\>", forward := true, smartCase := false }) &&
            last "|.* .*" "*" ==
              some (some { pattern := "\\.\\*", forward := true, smartCase := false }) &&
            last "|a.b" "*" ==
              some (some { pattern := "\\<a\\>", forward := true, smartCase := false }) &&
            last "|$^ $^" "*" ==
              some (some { pattern := "\\$\\^", forward := true, smartCase := false }) &&
            -- An empty pattern after * keeps smartcase off for it.
            last "|foo foo" "* / RET" ==
              some (some { pattern := "\\<foo\\>", forward := true, smartCase := false }) &&
            last "a\n|  \nb" "d *" == some none &&
            -- A failed move keeps its pattern: the motion hands it back.
            last "|abc" "/ z RET" == some (some { pattern := "z", forward := true }) &&
            last "|abc" "? z RET" == some (some { pattern := "z", forward := false }) &&
            -- A search under an operator that fails is kept too, in place
            -- of none and of the one kept before it.
            last "|abc" "d / z RET" == some (some { pattern := "z", forward := true }) &&
            last "|foo foo" "* d / z RET" == some (some { pattern := "z", forward := true }) &&
            last "|foo foo" "/ f RET d ? z RET" ==
              some (some { pattern := "z", forward := false }) &&
            (evilDriver "|x foo").map
                (fun driver =>
                  (evilSearchedBy driver "search-backward" "foo").loop.state.lastSearch) ==
              some (some { pattern := "foo", forward := false })) }]

/-- The offsets of the `x`s of `text`, in order. -/
def contributedXs (text : TextId) : EditorM (Array Nat) := do
  let bytes := (← text.read).toUTF8
  return ((List.range bytes.size).filter fun index => bytes[index]! == 120).toArray

/-- The target of the contributed checks' motion to the next `x`: the
count's `x` after the head, going on from the text's first `x` past its
last and saying `wrapped` when it did; with no `x` in the text it fails
where it is, saying `no x`. -/
def toNextX (text : TextId) (origin : Vocabulary.From) : EditorM Vocabulary.To := do
  let xs ← contributedXs text
  let some first := xs[0]? | return { head := origin.head, failed := true, said := some "no x" }
  let step (at_ : Nat × Bool) : Nat × Bool :=
    match xs.find? (· > at_.1) with
    | some offset => (offset, at_.2)
    | none => (first, true)
  let (head, wrapped) :=
    (List.range (origin.count.getD 1)).foldl (fun at_ _ => step at_) (origin.head, false)
  return { head, said := if wrapped then some "wrapped" else none }

/-- The target of the contributed checks' line-wise motion: the start of
the next line; with none it fails where it is. -/
def toNextLine (text : TextId) (origin : Vocabulary.From) : EditorM Vocabulary.To := do
  let bytes := (← text.read).toUTF8
  match (List.range bytes.size).find? fun index => index ≥ origin.head && bytes[index]! == 10 with
  | some index =>
    return { head := index + 1 }
  | none =>
    return { head := origin.head, failed := true }

/-- A package written as one that contributes motions would be: it
registers three motions at the vocabulary's point and binds keys to them
with `bindMotion`. `test-next-x` is to the next `x` (`toNextX`), exclusive
and a jump, on `] x`; `test-next-x-inclusive` the same, inclusive and no
jump, on `] X`; and `test-next-line` to the next line's start
(`toNextLine`), line-wise, on `] l`. -/
def contributedPackage : Package :=
  { name := "contributed"
    setup := do
      Extension.add
          ({ name := "test-next-x", target := toNextX, jumps := true } : Vocabulary.Motion)
      Extension.add
          ({ name := "test-next-x-inclusive", target := toNextX, reach := .inclusive } :
            Vocabulary.Motion)
      Extension.add
          ({ name := "test-next-line", target := toNextLine, reach := .lines } : Vocabulary.Motion)
      bindMotion "] x" "test-next-x"
      bindMotion "] X" "test-next-x-inclusive"
      bindMotion "] l" "test-next-line" }

/-- A package that contributes a motion of the compiled name `word-forward`,
`w`'s, which goes to the text's last byte. -/
def contributedWord : Package :=
  { name := "contributed-word"
    setup :=
      Extension.add
        ({  name := Evil.wordForward.name
            target := fun text _ => do
              return { head := (← text.byteLength) - 1 } } :
          Vocabulary.Motion) }

/-- What a step of the contributed checks is handed: evil's commands, with
the extension points answered and the active keymaps made as a host
installs `packages`. -/
def contributedHanded (packages : Array Package) : Loop.Keys Vim.Default.scheme :=
  { withExtensionsOf evilHanded packages with
    maps := (hostedRegistry packages).activeMaps Vim.Default.scheme }

/-- The driver of the contributed checks over the fixture `fixture`, with
`packages` installed, after the keys `typed`. -/
def contributedFed (fixture typed : String) (packages : Array Package := #[contributedPackage]) :
    Option EvilDriver :=
  (evilDriver fixture (contributedHanded packages)).map (evilFed · typed)

/-- What the keys `typed`, pressed from `fixture` with `packages`
installed, leave: what view 0 shows and what the echo area says. -/
def contributedLeft (fixture typed : String) (packages : Array Package := #[contributedPackage]) :
    Option (String × String) :=
  (contributedFed fixture typed packages).map fun driver =>
    (evilShown driver, driver.loop.state.echo)

/-- The checks of motions a package contributes (`Editor/Vocabulary.lean`,
"A motion may be contributed"): registered at the point and bound with
`bindMotion` by a package written here, typed under the Vim scheme that
ships, with evil's move and operate commands reading the point when they
run (`Evil/Compiled.lean`, `withContributed`). -/
def evilContributedChecks : List Check :=
  [{  name := "a contributed motion's key, typed alone, moves to its target, and with a count"
      run :=
        pure
          (contributedLeft "|ab x cd" "] x" == some ("ab |x cd", "") &&
            contributedLeft "|a x b x" "2 ] x" == some ("a x b |x", "")) },
    { name :=
        "a contributed motion typed alone that succeeds and hands back what to say has evil's move say it in the echo area; one that fails says why and moves nothing"
      run :=
        pure
          (contributedLeft "ab x c|d" "] x" == some ("ab |x cd", "wrapped") &&
            contributedLeft "ab c|d" "] x" == some ("ab c|d", "no x")) },
    { name :=
        "an operator takes a contributed motion by its reach: exclusive up to the target, inclusive through it, line-wise both lines"
      run :=
        pure
          ((contributedLeft "|ab x cd" "d ] x").map (·.1) == some "|x cd" &&
            (contributedLeft "|ab x cd" "d ] X").map (·.1) == some "| cd" &&
            (contributedLeft "a|b\ncd\nef" "d ] l").map (·.1) == some "|ef") },
    { name := "in visual state a contributed motion's key extends the selection to its target"
      run :=
        pure <|
          ((contributedFed "|ab x cd" "v ] x").bind evilSeen).map
              (fun seen => (seen.selection.ranges.map fun range => (range.anchor, range.head))) ==
            some #[(0, 3)] },
    { name :=
        "a contributed motion that is a jump records where it started, so C-o comes back; one that is no jump records nothing"
      run :=
        pure
          ((contributedLeft "|ab x cd" "] x C-o").map (·.1) == some "|ab x cd" &&
            (contributedLeft "|ab x cd" "] X C-o").map (·.1) == some "ab |x cd") },
    { name :=
        "an operator over a contributed motion that fails gives up: the text is as it was and the echo area says the motion's reason"
      run :=
        pure
          (contributedLeft "|ab cd" "d ] x" == some ("|ab cd", s!"{Vim.operateCommand}: no x")) },
    { name := ". after an operator over a contributed motion repeats it"
      run := pure ((contributedLeft "|ab x cd x ef" "d ] x .").map (·.1) == some "|x ef") },
    { name :=
        "a contributed motion of a compiled motion's name runs in its place: w goes where the package's motion leads"
      run :=
        pure
          ((contributedLeft "|ab cd ef" "w" #[contributedWord]).map (·.1) == some "ab cd e|f" &&
            (contributedLeft "|ab cd ef" "w" #[]).map (·.1) == some "ab |cd ef") },
    { name :=
        "withContributed puts the contributed motions first, the latest of a name first, and the compiled table last"
      run :=
        pure <|
          let held (name : String) (reach : Vocabulary.Reach) : Vocabulary.Motion :=
            { name, reach, target := fun _ origin => pure { head := origin.head } }
          let table :=
            Evil.withContributed #[held "m" .exclusive, held "n" .inclusive, held "m" .lines]
          (table.map (·.name)).toList == ["m", "n", "m"] ++ (Evil.motions.map (·.name)).toList &&
            (table.find? (·.name == "m")).map (·.reach) == some .lines }]

end EvilTest
