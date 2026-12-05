import Editor.Command.Model
import Editor.File
import Editor.InputScheme
import Editor.Invocation
import Editor.Job
import Editor.Jumps
import Editor.Language
import Editor.Language.IndentUnit
import Editor.Loop.Driver
import Editor.Mode
import Editor.Program
import Editor.Role
import Editor.Scene
import Editor.State
import Editor.SyntaxTree
import Editor.SyntaxTree.Model
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Test.Views
import Editor.Text
import Editor.Vocabulary
import Evil
import Evil.Motions
import Evil.Objects
import Evil.Operators
import Evil.Registers
import Evil.Repeat
import Evil.Vim
import Evil.Vim.Default
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.OperatorRows
import EvilTest.Support.Vim

/-!
# Model tests: `Evil/Operators.lean`

The model tests of `Evil/Operators.lean`: `evilOperatorChecks`,
`evilSelectionChecks`, `evilIndentChecks`, `evilJoinChecks`,
`evilCaseChecks` and `evilShiftChecks`. The root module `EvilTest.Model`
runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- `indentDriver` over `fixture`, its syntax tree model saying the tree of
the text's last edit is not delivered (`SyntaxTreeModel.delivered`): what a
command meets when keys come faster than a reparse. -/
def undeliveredDriver (fixture : String) : Option EvilDriver :=
  (indentDriver fixture).map fun driver =>
    { driver with
      model :=
        { driver.model with syntaxTree := { driver.model.syntaxTree with delivered := false } } }

/-- The keys `typed` pressed from `fixture` on `undeliveredDriver`: what
they left. -/
def undeliveredEdited (fixture typed : String) : Option EvilEdited :=
  (undeliveredDriver fixture).map fun driver => evilLeft (evilFed driver typed)

/-- The command the role-key checks' mode fills `next-item` and
`previous-item` with: it puts the cursor at the byte offset `offset`, as a
listing's item command puts it on the next item. The names are the checks'
own. -/
def rolePlacing (name : String) (offset : Nat) : Config.Registration :=
  { name, action := .call fun _ => Jumps.placeCursor ⟨0⟩ offset }

/-- A mode that fills `next-item` and `previous-item` with
`role-next` and `role-previous`, as a listing buffer's mode does. -/
def roleListing : Mode :=
  { name := "role-listing"
    roles := [(Role.nextItem, "role-next"), (Role.previousItem, "role-previous")] }

/-- A driver of the evil checks over the state the fixture `fixture` says,
its buffer read-only, with `roleListing`'s keymaps under the Vim scheme
that ships active in every view, and its commands putting the cursor at
`offset`; `none` if making the state was refused. -/
def roleListingDriver (fixture : String) (offset : Nat) : Option EvilDriver :=
  let (contents, head) := barred fixture
  let handed : Loop.Keys Vim.Default.scheme :=
    { evilHanded #[rolePlacing "role-next" offset, rolePlacing "role-previous" offset] with
      maps := fun _ _ => roleListing.keymaps Vim.Default.scheme }
  (Loop.Driver.over handed (fun _ => none)
      (do
        let state ← evilState contents head
        return (state.setReadOnly ⟨0⟩ true).2)
      editorModel).toOption

/-- The text and the cursor of the oracle table's first two situations: a
cursor in the middle of a line that has words, punctuation and an indent,
with lines above and below. -/
def plainText : String :=
  "ab\ncd\n  ef |gh.ij kl\nmn\nop\n"

/-- The text and the cursor of the oracle table's third situation: a cursor
on an empty line. -/
def emptyLineText : String :=
  "ab cd\n|\n  ef gh\n"

/-- The text and the cursor of the oracle table's fourth situation: a cursor
on the last character of a buffer that ends in a line feed. -/
def endText : String :=
  "ab cd\n  ef g|h\n"

/-- The text and the cursor of the oracle table's fifth situation: a cursor
on the last character of a buffer with no final line feed. -/
def bareEndText : String :=
  "ab cd\n  ef g|h"

/-- The oracle table's rows for `d` over `h`, `l`, `0` and `^`, in its five
situations: no count, a count of 2, on an empty line, and on the buffer's
last character with and without a final line feed. `0` takes no count of
its own, so its counted row has the count before the operator. -/
def deleteAlongRows : List OperatorRow :=
  [.rests plainText "d h" "ab\ncd\n  ef|gh.ij kl\nmn\nop\n" (charwise " "),
    .rests plainText "d l" "ab\ncd\n  ef |h.ij kl\nmn\nop\n" (charwise "g"),
    .rests plainText "d 0" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "d ^" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "d 2 h" "ab\ncd\n  e|gh.ij kl\nmn\nop\n" (charwise "f "),
    .rests plainText "d 2 l" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "2 d 0" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "d 2 ^" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests emptyLineText "d h" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "d l" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "d 0" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "d ^" "ab cd\n|\n  ef gh\n" asItWas,
    .rests endText "d h" "ab cd\n  ef |h\n" (charwise "g"),
    .rests endText "d l" "ab cd\n  ef |g\n" (charwise "h"),
    .rests endText "d 0" "ab cd\n|h\n" (charwise "  ef g"),
    .rests endText "d ^" "ab cd\n  |h\n" (charwise "ef g"),
    .rests bareEndText "d h" "ab cd\n  ef |h" (charwise "g"),
    .rests bareEndText "d l" "ab cd\n  ef |g" (charwise "h"),
    .rests bareEndText "d 0" "ab cd\n|h" (charwise "  ef g"),
    .rests bareEndText "d ^" "ab cd\n  |h" (charwise "ef g")]

/-- The oracle table's rows for `c` and `y` over `h`, `l`, `0` and `^`, in
its five situations. A yank leaves the cursor at the start of what it took,
and a change leaves the bar there, in insert state. Over no cell `y`
empties the register and `c` leaves it as it was. -/
def yankChangeAlongRows : List OperatorRow :=
  [.inserts plainText "c h" "ab\ncd\n  ef|gh.ij kl\nmn\nop\n" (charwise " "),
    .rests plainText "y h" "ab\ncd\n  ef| gh.ij kl\nmn\nop\n" (charwise " "),
    .inserts plainText "c l" "ab\ncd\n  ef |h.ij kl\nmn\nop\n" (charwise "g"),
    .rests plainText "y l" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "g"),
    .inserts plainText "c 0" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "y 0" "ab\ncd\n|  ef gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .inserts plainText "c ^" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "y ^" "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (charwise "ef "),
    .inserts plainText "c 2 h" "ab\ncd\n  e|gh.ij kl\nmn\nop\n" (charwise "f "),
    .rests plainText "y 2 h" "ab\ncd\n  e|f gh.ij kl\nmn\nop\n" (charwise "f "),
    .inserts plainText "c 2 l" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "y 2 l" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh"),
    .inserts plainText "2 c 0" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "2 y 0" "ab\ncd\n|  ef gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .inserts plainText "c 2 ^" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "y 2 ^" "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (charwise "ef "),
    .inserts emptyLineText "c h" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "y h" "ab cd\n|\n  ef gh\n" (charwise ""),
    .inserts emptyLineText "c l" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "y l" "ab cd\n|\n  ef gh\n" (charwise ""),
    .inserts emptyLineText "c 0" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "y 0" "ab cd\n|\n  ef gh\n" (charwise ""),
    .inserts emptyLineText "c ^" "ab cd\n|\n  ef gh\n" asItWas,
    .rests emptyLineText "y ^" "ab cd\n|\n  ef gh\n" (charwise ""),
    .inserts endText "c h" "ab cd\n  ef |h\n" (charwise "g"),
    .rests endText "y h" "ab cd\n  ef |gh\n" (charwise "g"),
    .inserts endText "c l" "ab cd\n  ef g|\n" (charwise "h"),
    .rests endText "y l" "ab cd\n  ef g|h\n" (charwise "h"),
    .inserts endText "c 0" "ab cd\n|h\n" (charwise "  ef g"),
    .rests endText "y 0" "ab cd\n|  ef gh\n" (charwise "  ef g"),
    .inserts endText "c ^" "ab cd\n  |h\n" (charwise "ef g"),
    .rests endText "y ^" "ab cd\n  |ef gh\n" (charwise "ef g"),
    .inserts bareEndText "c h" "ab cd\n  ef |h" (charwise "g"),
    .rests bareEndText "y h" "ab cd\n  ef |gh" (charwise "g"),
    .inserts bareEndText "c l" "ab cd\n  ef g|" (charwise "h"),
    .rests bareEndText "y l" "ab cd\n  ef g|h" (charwise "h"),
    .inserts bareEndText "c 0" "ab cd\n|h" (charwise "  ef g"),
    .rests bareEndText "y 0" "ab cd\n|  ef gh" (charwise "  ef g"),
    .inserts bareEndText "c ^" "ab cd\n  |h" (charwise "ef g"),
    .rests bareEndText "y ^" "ab cd\n  |ef gh" (charwise "ef g")]

/-- The oracle table's rows for the three operators over `$`, in its five
situations. With a count it reaches the end of a line below, and the line
breaks between are taken. On an empty line `c $` empties the register where
`d $` leaves it. -/
def lineEndRows : List OperatorRow :=
  [.rests plainText "d $" "ab\ncd\n  ef| \nmn\nop\n" (charwise "gh.ij kl"),
    .inserts plainText "c $" "ab\ncd\n  ef |\nmn\nop\n" (charwise "gh.ij kl"),
    .rests plainText "y $" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij kl"),
    .rests plainText "d 2 $" "ab\ncd\n  ef| \nop\n" (charwise "gh.ij kl\nmn"),
    .inserts plainText "c 2 $" "ab\ncd\n  ef |\nop\n" (charwise "gh.ij kl\nmn"),
    .rests plainText "y 2 $" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij kl\nmn"),
    .rests emptyLineText "d $" "ab cd\n|\n  ef gh\n" asItWas,
    .inserts emptyLineText "c $" "ab cd\n|\n  ef gh\n" (charwise ""),
    .rests emptyLineText "y $" "ab cd\n|\n  ef gh\n" (charwise ""),
    .rests endText "d $" "ab cd\n  ef |g\n" (charwise "h"),
    .inserts endText "c $" "ab cd\n  ef g|\n" (charwise "h"),
    .rests endText "y $" "ab cd\n  ef g|h\n" (charwise "h"),
    .rests bareEndText "d $" "ab cd\n  ef |g" (charwise "h"),
    .inserts bareEndText "c $" "ab cd\n  ef g|" (charwise "h"),
    .rests bareEndText "y $" "ab cd\n  ef g|h" (charwise "h")]

/-- The oracle table's rows for the three operators over `e`, `E`, `b` and
`B`, in its five situations. A motion to a word's end takes that end's
cell. A backward motion that stops at a line's start, from another line,
stops where the line before ends. -/
def wordEndBackRows : List OperatorRow :=
  [.rests plainText "d b" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .inserts plainText "c b" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "y b" "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "d e" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .inserts plainText "c e" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "y e" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "d B" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .inserts plainText "c B" "ab\ncd\n  |gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "y B" "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (charwise "ef "),
    .rests plainText "d E" "ab\ncd\n  ef | kl\nmn\nop\n" (charwise "gh.ij"),
    .inserts plainText "c E" "ab\ncd\n  ef | kl\nmn\nop\n" (charwise "gh.ij"),
    .rests plainText "y E" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij"),
    .rests plainText "d 2 b" "ab\n|gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .inserts plainText "c 2 b" "ab\n|gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .rests plainText "y 2 b" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .rests plainText "d 2 e" "ab\ncd\n  ef |ij kl\nmn\nop\n" (charwise "gh."),
    .inserts plainText "c 2 e" "ab\ncd\n  ef |ij kl\nmn\nop\n" (charwise "gh."),
    .rests plainText "y 2 e" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh."),
    .rests plainText "d 2 B" "ab\n|gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .inserts plainText "c 2 B" "ab\n|gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .rests plainText "y 2 B" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (charwise "cd\n  ef "),
    .rests plainText "d 2 E" "ab\ncd\n  ef| \nmn\nop\n" (charwise "gh.ij kl"),
    .inserts plainText "c 2 E" "ab\ncd\n  ef |\nmn\nop\n" (charwise "gh.ij kl"),
    .rests plainText "y 2 E" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij kl"),
    .rests emptyLineText "d b" "ab| \n\n  ef gh\n" (charwise "cd"),
    .inserts emptyLineText "c b" "ab |\n\n  ef gh\n" (charwise "cd"),
    .rests emptyLineText "y b" "ab |cd\n\n  ef gh\n" (charwise "cd"),
    .rests emptyLineText "d e" "ab cd\n| gh\n" (charwise "\n  ef"),
    .inserts emptyLineText "c e" "ab cd\n| gh\n" (charwise "\n  ef"),
    .rests emptyLineText "y e" "ab cd\n|\n  ef gh\n" (charwise "\n  ef"),
    .rests emptyLineText "d B" "ab| \n\n  ef gh\n" (charwise "cd"),
    .inserts emptyLineText "c B" "ab |\n\n  ef gh\n" (charwise "cd"),
    .rests emptyLineText "y B" "ab |cd\n\n  ef gh\n" (charwise "cd"),
    .rests emptyLineText "d E" "ab cd\n| gh\n" (charwise "\n  ef"),
    .inserts emptyLineText "c E" "ab cd\n| gh\n" (charwise "\n  ef"),
    .rests emptyLineText "y E" "ab cd\n|\n  ef gh\n" (charwise "\n  ef"),
    .rests endText "d b" "ab cd\n  ef |h\n" (charwise "g"),
    .inserts endText "c b" "ab cd\n  ef |h\n" (charwise "g"),
    .rests endText "y b" "ab cd\n  ef |gh\n" (charwise "g"),
    .rests endText "d e" "ab cd\n  ef |g\n" (charwise "h"),
    .inserts endText "c e" "ab cd\n  ef g|\n" (charwise "h"),
    .rests endText "y e" "ab cd\n  ef g|h\n" (charwise "h"),
    .rests endText "d B" "ab cd\n  ef |h\n" (charwise "g"),
    .inserts endText "c B" "ab cd\n  ef |h\n" (charwise "g"),
    .rests endText "y B" "ab cd\n  ef |gh\n" (charwise "g"),
    .rests endText "d E" "ab cd\n  ef |g\n" (charwise "h"),
    .inserts endText "c E" "ab cd\n  ef g|\n" (charwise "h"),
    .rests endText "y E" "ab cd\n  ef g|h\n" (charwise "h"),
    .rests bareEndText "d b" "ab cd\n  ef |h" (charwise "g"),
    .inserts bareEndText "c b" "ab cd\n  ef |h" (charwise "g"),
    .rests bareEndText "y b" "ab cd\n  ef |gh" (charwise "g"),
    .rests bareEndText "d e" "ab cd\n  ef |g" (charwise "h"),
    .inserts bareEndText "c e" "ab cd\n  ef g|" (charwise "h"),
    .rests bareEndText "y e" "ab cd\n  ef g|h" (charwise "h"),
    .rests bareEndText "d B" "ab cd\n  ef |h" (charwise "g"),
    .inserts bareEndText "c B" "ab cd\n  ef |h" (charwise "g"),
    .rests bareEndText "y B" "ab cd\n  ef |gh" (charwise "g"),
    .rests bareEndText "d E" "ab cd\n  ef |g" (charwise "h"),
    .inserts bareEndText "c E" "ab cd\n  ef g|" (charwise "h"),
    .rests bareEndText "y E" "ab cd\n  ef g|h" (charwise "h")]

/-- The oracle table's rows for `d` and `y` over `w` and `W`, in its five
situations. Under an operator the last word moved over ends the stretch
where its line's content ends, and from an empty line the stretch is that
line. -/
def wordForwardRows : List OperatorRow :=
  [.rests plainText "d w" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "y w" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh"),
    .rests plainText "d W" "ab\ncd\n  ef |kl\nmn\nop\n" (charwise "gh.ij "),
    .rests plainText "y W" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij "),
    .rests plainText "d 2 w" "ab\ncd\n  ef |ij kl\nmn\nop\n" (charwise "gh."),
    .rests plainText "y 2 w" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh."),
    .rests plainText "d 2 W" "ab\ncd\n  ef| \nmn\nop\n" (charwise "gh.ij kl"),
    .rests plainText "y 2 W" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (charwise "gh.ij kl"),
    .rests emptyLineText "d w" "ab cd\n  |ef gh\n" (linewise "\n"),
    .rests emptyLineText "y w" "ab cd\n|\n  ef gh\n" (linewise "\n"),
    .rests emptyLineText "d W" "ab cd\n  |ef gh\n" (linewise "\n"),
    .rests emptyLineText "y W" "ab cd\n|\n  ef gh\n" (linewise "\n"),
    .rests endText "d w" "ab cd\n  ef |g\n" (charwise "h"),
    .rests endText "y w" "ab cd\n  ef g|h\n" (charwise "h"),
    .rests endText "d W" "ab cd\n  ef |g\n" (charwise "h"),
    .rests endText "y W" "ab cd\n  ef g|h\n" (charwise "h"),
    .rests bareEndText "d w" "ab cd\n  ef |g" (charwise "h"),
    .rests bareEndText "y w" "ab cd\n  ef g|h" (charwise "h"),
    .rests bareEndText "d W" "ab cd\n  ef |g" (charwise "h"),
    .rests bareEndText "y W" "ab cd\n  ef g|h" (charwise "h")]

/-- The oracle table's rows for `c` over `w` and `W`, in its five
situations. On a cell that is not a blank a change goes to the end of the
word and not to the next word's start. -/
def changeWordRows : List OperatorRow :=
  [.inserts plainText "c w" "ab\ncd\n  ef |.ij kl\nmn\nop\n" (charwise "gh"),
    .inserts plainText "c W" "ab\ncd\n  ef | kl\nmn\nop\n" (charwise "gh.ij"),
    .inserts plainText "c 2 w" "ab\ncd\n  ef |ij kl\nmn\nop\n" (charwise "gh."),
    .inserts plainText "c 2 W" "ab\ncd\n  ef |\nmn\nop\n" (charwise "gh.ij kl"),
    .inserts emptyLineText "c w" "ab cd\n|\n  ef gh\n" (linewise "\n"),
    .inserts emptyLineText "c W" "ab cd\n|\n  ef gh\n" (linewise "\n"),
    .inserts endText "c w" "ab cd\n  ef g|\n" (charwise "h"),
    .inserts endText "c W" "ab cd\n  ef g|\n" (charwise "h"),
    .inserts bareEndText "c w" "ab cd\n  ef g|" (charwise "h"),
    .inserts bareEndText "c W" "ab cd\n  ef g|" (charwise "h")]

/-- The oracle table's rows for the three operators over `j`, `k`, `g g`
and `G`, in its five situations: each takes whole lines. On the buffer's
last line `j` fails, and the operator gives up. -/
def lineMotionRows : List OperatorRow :=
  [.rests plainText "d j" "ab\ncd\n|op\n" (linewise "  ef gh.ij kl\nmn\n"),
    .inserts plainText "c j" "ab\ncd\n|\nop\n" (linewise "  ef gh.ij kl\nmn\n"),
    .rests plainText "y j" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (linewise "  ef gh.ij kl\nmn\n"),
    .rests plainText "d k" "ab\n|mn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .inserts plainText "c k" "ab\n|\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests plainText "y k" "ab\nc|d\n  ef gh.ij kl\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests plainText "d g g" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .inserts plainText "c g g" "|\nmn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .rests plainText "y g g" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n"
      (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .rests plainText "d G" "ab\n|cd\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .inserts plainText "c G" "ab\ncd\n|\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .rests plainText "y G" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .rests plainText "d 2 j" "ab\n|cd\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .inserts plainText "c 2 j" "ab\ncd\n|\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .rests plainText "y 2 j" "ab\ncd\n  ef |gh.ij kl\nmn\nop\n"
      (linewise "  ef gh.ij kl\nmn\nop\n"),
    .rests plainText "d 2 k" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .inserts plainText "c 2 k" "|\nmn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .rests plainText "y 2 k" "a|b\ncd\n  ef gh.ij kl\nmn\nop\n"
      (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .rests plainText "d 2 g g" "ab\n|mn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .inserts plainText "c 2 g g" "ab\n|\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests plainText "y 2 g g" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests plainText "d 2 G" "ab\n|mn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .inserts plainText "c 2 G" "ab\n|\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests plainText "y 2 G" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
    .rests emptyLineText "d j" "|ab cd\n" (linewise "\n  ef gh\n"),
    .inserts emptyLineText "c j" "ab cd\n|\n" (linewise "\n  ef gh\n"),
    .rests emptyLineText "y j" "ab cd\n|\n  ef gh\n" (linewise "\n  ef gh\n"),
    .rests emptyLineText "d k" "  |ef gh\n" (linewise "ab cd\n\n"),
    .inserts emptyLineText "c k" "|\n  ef gh\n" (linewise "ab cd\n\n"),
    .rests emptyLineText "y k" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n\n"),
    .rests emptyLineText "d g g" "  |ef gh\n" (linewise "ab cd\n\n"),
    .inserts emptyLineText "c g g" "|\n  ef gh\n" (linewise "ab cd\n\n"),
    .rests emptyLineText "y g g" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n\n"),
    .rests emptyLineText "d G" "|ab cd\n" (linewise "\n  ef gh\n"),
    .inserts emptyLineText "c G" "ab cd\n|\n" (linewise "\n  ef gh\n"),
    .rests emptyLineText "y G" "ab cd\n|\n  ef gh\n" (linewise "\n  ef gh\n"),
    .givesUp endText "d j", .givesUp endText "c j", .givesUp endText "y j",
    .rests endText "d k" "|" (linewise "ab cd\n  ef gh\n"),
    .inserts endText "c k" "|\n" (linewise "ab cd\n  ef gh\n"),
    .rests endText "y k" "ab c|d\n  ef gh\n" (linewise "ab cd\n  ef gh\n"),
    .rests endText "d g g" "|" (linewise "ab cd\n  ef gh\n"),
    .inserts endText "c g g" "|\n" (linewise "ab cd\n  ef gh\n"),
    .rests endText "y g g" "|ab cd\n  ef gh\n" (linewise "ab cd\n  ef gh\n"),
    .rests endText "d G" "|ab cd\n" (linewise "  ef gh\n"),
    .inserts endText "c G" "ab cd\n|\n" (linewise "  ef gh\n"),
    .rests endText "y G" "ab cd\n  |ef gh\n" (linewise "  ef gh\n"), .givesUp bareEndText "d j",
    .givesUp bareEndText "c j", .givesUp bareEndText "y j",
    .rests bareEndText "d k" "|" (linewise "ab cd\n  ef gh\n"),
    .inserts bareEndText "c k" "|" (linewise "ab cd\n  ef gh\n"),
    .rests bareEndText "y k" "ab c|d\n  ef gh" (linewise "ab cd\n  ef gh\n"),
    .rests bareEndText "d g g" "|" (linewise "ab cd\n  ef gh\n"),
    .inserts bareEndText "c g g" "|" (linewise "ab cd\n  ef gh\n"),
    .rests bareEndText "y g g" "|ab cd\n  ef gh" (linewise "ab cd\n  ef gh\n"),
    .rests bareEndText "d G" "|ab cd" (linewise "  ef gh\n"),
    .inserts bareEndText "c G" "ab cd\n|" (linewise "  ef gh\n"),
    .rests bareEndText "y G" "ab cd\n  |ef gh" (linewise "  ef gh\n")]

/-- The oracle table's rows for the three operators over `+`, `RET`, `-` and
`_`, in its five situations: each takes whole lines, as `j` and `k` do, so
`d _` deletes the line. On the buffer's last line `+` and `RET` fail and
the operator gives up. -/
def lineFirstNonBlankOperatorRows : List OperatorRow :=
  (["+", "RET"].flatMap fun key =>
      [.rests plainText s!"d {key}" "ab\ncd\n|op\n" (linewise "  ef gh.ij kl\nmn\n"),
        .inserts plainText s!"c {key}" "ab\ncd\n|\nop\n" (linewise "  ef gh.ij kl\nmn\n"),
        .rests plainText s!"y {key}" plainText (linewise "  ef gh.ij kl\nmn\n"),
        .rests plainText s!"d 2 {key}" "ab\n|cd\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
        .inserts plainText s!"c 2 {key}" "ab\ncd\n|\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
        .rests plainText s!"y 2 {key}" plainText (linewise "  ef gh.ij kl\nmn\nop\n"),
        .rests emptyLineText s!"d {key}" "|ab cd\n" (linewise "\n  ef gh\n"),
        .inserts emptyLineText s!"c {key}" "ab cd\n|\n" (linewise "\n  ef gh\n"),
        .rests emptyLineText s!"y {key}" emptyLineText (linewise "\n  ef gh\n"),
        .givesUp endText s!"d {key}", .givesUp endText s!"c {key}", .givesUp endText s!"y {key}",
        .givesUp bareEndText s!"d {key}", .givesUp bareEndText s!"c {key}",
        .givesUp bareEndText s!"y {key}"]) ++
    [.rests plainText "d -" "ab\n|mn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
      .inserts plainText "c -" "ab\n|\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
      .rests plainText "y -" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
      .rests plainText "d 2 -" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .inserts plainText "c 2 -" "|\nmn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .rests plainText "y 2 -" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n"
        (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .rests emptyLineText "d -" "  |ef gh\n" (linewise "ab cd\n\n"),
      .inserts emptyLineText "c -" "|\n  ef gh\n" (linewise "ab cd\n\n"),
      .rests emptyLineText "y -" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n\n"),
      .rests endText "d -" "|" (linewise "ab cd\n  ef gh\n"),
      .inserts endText "c -" "|\n" (linewise "ab cd\n  ef gh\n"),
      .rests endText "y -" "|ab cd\n  ef gh\n" (linewise "ab cd\n  ef gh\n"),
      .rests bareEndText "d -" "|" (linewise "ab cd\n  ef gh\n"),
      .inserts bareEndText "c -" "|" (linewise "ab cd\n  ef gh\n"),
      .rests bareEndText "y -" "|ab cd\n  ef gh" (linewise "ab cd\n  ef gh\n"),
      .rests plainText "d _" "ab\ncd\n|mn\nop\n" (linewise "  ef gh.ij kl\n"),
      .inserts plainText "c _" "ab\ncd\n|\nmn\nop\n" (linewise "  ef gh.ij kl\n"),
      .rests plainText "y _" "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (linewise "  ef gh.ij kl\n"),
      .rests plainText "d 2 _" "ab\ncd\n|op\n" (linewise "  ef gh.ij kl\nmn\n"),
      .inserts plainText "c 2 _" "ab\ncd\n|\nop\n" (linewise "  ef gh.ij kl\nmn\n"),
      .rests plainText "y 2 _" plainText (linewise "  ef gh.ij kl\nmn\n"),
      .rests emptyLineText "d _" "ab cd\n  |ef gh\n" (linewise "\n"),
      .inserts emptyLineText "c _" emptyLineText (linewise "\n"),
      .rests emptyLineText "y _" emptyLineText (linewise "\n"),
      .rests endText "d _" "|ab cd\n" (linewise "  ef gh\n"),
      .inserts endText "c _" "ab cd\n|\n" (linewise "  ef gh\n"),
      .rests endText "y _" "ab cd\n  |ef gh\n" (linewise "  ef gh\n"),
      .rests bareEndText "d _" "|ab cd" (linewise "  ef gh\n"),
      .inserts bareEndText "c _" "ab cd\n|" (linewise "  ef gh\n"),
      .rests bareEndText "y _" "ab cd\n  |ef gh" (linewise "  ef gh\n")]

/-- The oracle table's rows for the three operators over `|`, in its five
situations: up to the column it goes to, which with no count is the line's
first, as `0` is taken, and with a count of 2 the line's second. -/
def columnOperatorRows : List OperatorRow :=
  [.rests plainText "d |" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .inserts plainText "c |" "ab\ncd\n|gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "y |" "ab\ncd\n|  ef gh.ij kl\nmn\nop\n" (charwise "  ef "),
    .rests plainText "d 2 |" "ab\ncd\n |gh.ij kl\nmn\nop\n" (charwise " ef "),
    .inserts plainText "c 2 |" "ab\ncd\n |gh.ij kl\nmn\nop\n" (charwise " ef "),
    .rests plainText "y 2 |" "ab\ncd\n | ef gh.ij kl\nmn\nop\n" (charwise " ef "),
    .rests emptyLineText "d |" emptyLineText asItWas,
    .inserts emptyLineText "c |" emptyLineText asItWas,
    .rests emptyLineText "y |" emptyLineText (charwise ""),
    .rests endText "d |" "ab cd\n|h\n" (charwise "  ef g"),
    .inserts endText "c |" "ab cd\n|h\n" (charwise "  ef g"),
    .rests endText "y |" "ab cd\n|  ef gh\n" (charwise "  ef g"),
    .rests bareEndText "d |" "ab cd\n|h" (charwise "  ef g"),
    .inserts bareEndText "c |" "ab cd\n|h" (charwise "  ef g"),
    .rests bareEndText "y |" "ab cd\n|  ef gh" (charwise "  ef g")]

/-- The oracle table's rows for the three operators over `g _`, in its five
situations: through the line's last character that is not a blank, so the
blanks after it stay; with a count through that of the line below. On an
empty line it takes what `$` takes, nothing. -/
def lastNonBlankOperatorRows : List OperatorRow :=
  [.rests plainText "d g _" "ab\ncd\n  ef| \nmn\nop\n" (charwise "gh.ij kl"),
    .inserts plainText "c g _" "ab\ncd\n  ef |\nmn\nop\n" (charwise "gh.ij kl"),
    .rests plainText "y g _" plainText (charwise "gh.ij kl"),
    .rests plainText "d 2 g _" "ab\ncd\n  ef| \nop\n" (charwise "gh.ij kl\nmn"),
    .inserts plainText "c 2 g _" "ab\ncd\n  ef |\nop\n" (charwise "gh.ij kl\nmn"),
    .rests plainText "y 2 g _" plainText (charwise "gh.ij kl\nmn"),
    .rests emptyLineText "d g _" emptyLineText asItWas,
    .inserts emptyLineText "c g _" emptyLineText (charwise ""),
    .rests emptyLineText "y g _" emptyLineText (charwise ""),
    .rests endText "d g _" "ab cd\n  ef |g\n" (charwise "h"),
    .inserts endText "c g _" "ab cd\n  ef g|\n" (charwise "h"),
    .rests endText "y g _" endText (charwise "h"),
    .rests bareEndText "d g _" "ab cd\n  ef |g" (charwise "h"),
    .inserts bareEndText "c g _" "ab cd\n  ef g|" (charwise "h"),
    .rests bareEndText "y g _" bareEndText (charwise "h")]

/-- The oracle table's rows for the three operators over `g e` and `g E`,
in its five situations: from the end of the word before through the cell
at the cursor, so `d g e` deletes through it; with a count from the end of
the word two before, across the line break. From an empty line the line
break it is on is no cell, so the text joins the line before. -/
def wordEndBackwardOperatorRows : List OperatorRow :=
  ["g e", "g E"].flatMap fun key =>
    [.rests plainText s!"d {key}" "ab\ncd\n  e|h.ij kl\nmn\nop\n" (charwise "f g"),
      .inserts plainText s!"c {key}" "ab\ncd\n  e|h.ij kl\nmn\nop\n" (charwise "f g"),
      .rests plainText s!"y {key}" "ab\ncd\n  e|f gh.ij kl\nmn\nop\n" (charwise "f g"),
      .rests plainText s!"d 2 {key}" "ab\nc|h.ij kl\nmn\nop\n" (charwise "d\n  ef g"),
      .inserts plainText s!"c 2 {key}" "ab\nc|h.ij kl\nmn\nop\n" (charwise "d\n  ef g"),
      .rests plainText s!"y 2 {key}" "ab\nc|d\n  ef gh.ij kl\nmn\nop\n" (charwise "d\n  ef g"),
      .rests emptyLineText s!"d {key}" "ab |c\n  ef gh\n" (charwise "d\n"),
      .inserts emptyLineText s!"c {key}" "ab c|\n  ef gh\n" (charwise "d\n"),
      .rests emptyLineText s!"y {key}" "ab c|d\n\n  ef gh\n" (charwise "d\n"),
      .rests endText s!"d {key}" "ab cd\n  |e\n" (charwise "f gh"),
      .inserts endText s!"c {key}" "ab cd\n  e|\n" (charwise "f gh"),
      .rests endText s!"y {key}" "ab cd\n  e|f gh\n" (charwise "f gh"),
      .rests bareEndText s!"d {key}" "ab cd\n  |e" (charwise "f gh"),
      .inserts bareEndText s!"c {key}" "ab cd\n  e|" (charwise "f gh"),
      .rests bareEndText s!"y {key}" "ab cd\n  e|f gh" (charwise "f gh")]

/-- Rows outside the table's five situations for the motions whose failure
it does not reach: `g e` and `g E` at the text's start, `_` and `g _` with
a count above 1 on the last line, and `-` on the first line, where each
fails and the operator gives up. -/
def lineMotionFailureRows : List OperatorRow :=
  ["d", "c", "y"].flatMap fun operator =>
    [.givesUp "|ab cd" s!"{operator} g e", .givesUp "|ab cd" s!"{operator} g E",
      .givesUp endText s!"{operator} 2 _", .givesUp endText s!"{operator} 2 g _",
      .givesUp "a|b\ncd" s!"{operator} -"]

/-- Rows outside the table's five situations for the motions whose count
may go past the text or the line without failing, so the operator takes
up to where the motion stops: `g e` and `g E` back through the text's
start, `+` and `-` through the last line and the first, and `|` through
the line's last character, as evil's `evil-goto-column` does (a recorded
departure: Vim's stops on the last character and leaves it). -/
def lineMotionCountPastRows : List OperatorRow :=
  [.rests plainText "d 9 g e" "|h.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef g"),
    .rests plainText "d 9 g E" "|h.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef g"),
    .rests plainText "d 9 +" "ab\n|cd\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
    .rests plainText "d 9 -" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
    .rests "a|bc\nde\n" "d 9 |" "|a\nde\n" (charwise "bc")]

/-- Rows outside the table's five situations for the motions by paragraphs,
sentences and sections, each run through Vim 9.1.1752 headless where Vim
and evil agree: the cases the table's texts, which have no boundary, cannot
show; and each failure, at the text's start and on its last character,
where the operator gives up (evil's). -/
def proseOperatorRows : List OperatorRow :=
  [.rests "|a\nb\n\nc" "d }" "|\nc" (linewise "a\nb\n"),
      .inserts "|a\nb\n\nc" "c }" "|\n\nc" (linewise "a\nb\n"),
      .rests "|a\nb\n\nc" "y }" "|a\nb\n\nc" (linewise "a\nb\n"),
      .rests "a|b\ncd\n\nef" "d }" "|a\n\nef" (charwise "b\ncd"),
      .inserts "a|b\ncd\n\nef" "c }" "a|\n\nef" (charwise "b\ncd"),
      .rests "a|b\ncd\n\nef" "y }" "a|b\ncd\n\nef" (charwise "b\ncd"),
      .rests "a\n\n|b\nc" "d {" "a\n|b\nc" (linewise "\n"),
      .rests "|One two.  Three" "d )" "|Three" (charwise "One two.  "),
      .inserts "|One two.  Three" "c )" "|Three" (charwise "One two.  "),
      .rests "|One two.  Three" "y )" "|One two.  Three" (charwise "One two.  "),
      .rests "One two.  Th|ree" "d (" "One two.  |ree" (charwise "Th"),
      .rests "|a\n{\nb" "d ] ]" "|{\nb" (linewise "a\n"),
      .rests "{\na\n|b" "d [ [" "|b" (linewise "{\na\n"),
      .rests "{\na\n|b" "y [ [" "|{\na\nb" (linewise "{\na\n")] ++
    ["d", "c", "y"].flatMap fun operator =>
      [.givesUp "|a\n\nb" (operator ++ " {"), .givesUp "a\n\n|b" (operator ++ " }"),
        .givesUp "|A b. C" s!"{operator} (", .givesUp "A b. |C" s!"{operator} )",
        .givesUp "|{\na" s!"{operator} [ [", .givesUp "{\n|a" s!"{operator} ] ]"]

/-- The five situations of the operator × motion table: the text and the
cursor of each, and whether its rows have a count. -/
def operatorSituations : List (String × Bool) :=
  [(plainText, false), (plainText, true), (emptyLineText, false), (endText, false),
    (bareEndText, false)]

/-- The oracle table's rows for `=` over each motion that takes no argument,
in its five situations, the count before the operator: their buffer has no
language and no syntax tree, so the indent operator gives up in every one,
having changed nothing, as Vim's `=` does nothing with no `indentexpr` that
answers (`Evil.cannotIndent`; a motion that fails gives up first). What
`=` does over a motion in a text with indent levels is
`evilIndentChecks`'s. -/
def indentTableRows : List OperatorRow :=
  operatorSituations.flatMap fun (before, counted) =>
    (Vim.Default.motions.filterMap fun (key, bound) =>
          match bound with
          | .motion _ => some key
          | _ => none).map
      fun motion =>
      .givesUp before (" ".intercalate ((if counted then ["2"] else []) ++ ["=", motion]))

/-- The oracle table's rows for each operator over `;` and `,` in its five
situations. In each nothing was found before the keys, so there is no last
find to repeat: Vim fails the motion and cancels the operator, and the
command gives up in every one. What they take after a find is
`findOperatorRows`. -/
def findAgainTableRows : List OperatorRow :=
  operatorSituations.flatMap fun (before, counted) =>
    ["d", "c", "y"].flatMap fun operator =>
      [";", ","].map fun motion =>
        .givesUp before
          (" ".intercalate ([operator] ++ (if counted then ["2"] else []) ++ [motion]))

/-- The oracle table's rows for each operator over `z j` and `z k` in its
five situations: their texts declare no foldable range, so there is no fold
to go to, Vim fails the motion and cancels the operator, and the command
gives up in every one. What they take over a fold is `evilOperatorChecks`'
fold check. -/
def foldMoveTableRows : List OperatorRow :=
  operatorSituations.flatMap fun (before, counted) =>
    ["d", "c", "y"].flatMap fun operator =>
      ["z j", "z k"].map fun motion =>
        .givesUp before
          (" ".intercalate ([operator] ++ (if counted then ["2"] else []) ++ [motion]))

/-- The oracle table's rows for each operator over `n` and `N` in its five
situations: no search was made before the keys, so there is none to repeat
(`E35`), and the command gives up in every one. -/
def searchAgainTableRows : List OperatorRow :=
  operatorSituations.flatMap fun (before, counted) =>
    ["d", "c", "y"].flatMap fun operator =>
      ["n", "N"].map fun motion =>
        .givesUp before
          (" ".intercalate ([operator] ++ (if counted then ["2"] else []) ++ [motion]))

/-- The oracle table's rows for each operator over `*` and `#` in its five
situations, each written by hand from Vim 9.1. In the first two the word
under the cursor, `gh`, is the only occurrence, at the cursor: the search
wraps back to it, says so, and the operator takes no cell. On the empty
line there is no word (`E348`). On the buffer's last character the word
starts one cell before the cursor, where the search comes back to, and the
operator takes that cell. -/
def starTableRows : List OperatorRow :=
  let warned (row : OperatorRow) (forward : Bool) : OperatorRow :=
    { row with echo := Evil.wrapWarning forward }
  [("*", true), ("#", false)].flatMap fun (motion, forward) =>
    let keys (operator : String) (counted : Bool := false) :=
      " ".intercalate ([operator] ++ (if counted then ["2"] else []) ++ [motion])
    [false, true].flatMap
        (fun counted =>
          [warned (.rests plainText (keys "d" counted) plainText asItWas) forward,
            warned (.inserts plainText (keys "c" counted) plainText asItWas) forward,
            warned (.rests plainText (keys "y" counted) plainText (charwise "")) forward]) ++
      [.givesUp emptyLineText (keys "d"), .givesUp emptyLineText (keys "c"),
        .givesUp emptyLineText (keys "y"),
        warned (.rests endText (keys "d") "ab cd\n  ef |h\n" (charwise "g")) forward,
        warned (.inserts endText (keys "c") "ab cd\n  ef |h\n" (charwise "g")) forward,
        warned (.rests endText (keys "y") "ab cd\n  ef |gh\n" (charwise "g")) forward,
        warned (.rests bareEndText (keys "d") "ab cd\n  ef |h" (charwise "g")) forward,
        warned (.inserts bareEndText (keys "c") "ab cd\n  ef |h" (charwise "g")) forward,
        warned (.rests bareEndText (keys "y") "ab cd\n  ef |gh" (charwise "g")) forward]

/-- The oracle table's rows for each operator over `%` in its five
situations, each run through Vim 9.1.1752 headless. With no count no line
of the situations has a bracket at or after the cursor, so Vim fails the
motion and cancels the operator. With a count of 2, `N%` goes to the line
`(2 * 5 + 99) / 100`, the first, and is taken as whole lines. -/
def percentTableRows : List OperatorRow :=
  [plainText, emptyLineText, endText, bareEndText].flatMap
      (fun before => ["d", "c", "y"].map fun operator => .givesUp before s!"{operator} %") ++
    [.rests plainText "d 2 %" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .inserts plainText "c 2 %" "|\nmn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .rests plainText "y 2 %" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n"
        (linewise "ab\ncd\n  ef gh.ij kl\n")]

/-- The oracle table's rows for `d`, `c` and `y` over the motions by
paragraphs, sentences and sections that go on, `}`, `)` and `] ]`, in its
five situations, each written by hand from Vim 9.1 and evil. The plain
text has no blank row, no sentence end (`gh.ij` is none) and no `{`, so each
goes to where the last line's content ends, also with a count (a count past
the text stops there, evil's; Vim's fails). From the empty line, `}` and
`] ]` go there too, and `d` takes whole lines by Vim's rule for a deletion
over lines, and `)` goes to the next line's first non-blank. On the last
character each fails and the operator gives up (evil's; Vim's takes it). -/
def boundaryForwardTableRows : List OperatorRow :=
  ["}", ")", "] ]"].flatMap fun key =>
    let fromEmpty : List OperatorRow :=
      if key == ")" then
        [.rests emptyLineText s!"d {key}" "ab cd\n|ef gh\n" (charwise "\n  "),
          .inserts emptyLineText s!"c {key}" "ab cd\n|ef gh\n" (charwise "\n  "),
          .rests emptyLineText s!"y {key}" emptyLineText (charwise "\n  ")]
      else
        [.rests emptyLineText s!"d {key}" "|ab cd\n" (linewise "\n  ef gh\n"),
          .inserts emptyLineText s!"c {key}" "ab cd\n|\n" (charwise "\n  ef gh"),
          .rests emptyLineText s!"y {key}" emptyLineText (charwise "\n  ef gh")]
    [.rests plainText s!"d {key}" "ab\ncd\n  ef| \n" (charwise "gh.ij kl\nmn\nop"),
        .inserts plainText s!"c {key}" "ab\ncd\n  ef |\n" (charwise "gh.ij kl\nmn\nop"),
        .rests plainText s!"y {key}" plainText (charwise "gh.ij kl\nmn\nop"),
        .rests plainText s!"d 2 {key}" "ab\ncd\n  ef| \n" (charwise "gh.ij kl\nmn\nop"),
        .inserts plainText s!"c 2 {key}" "ab\ncd\n  ef |\n" (charwise "gh.ij kl\nmn\nop"),
        .rests plainText s!"y 2 {key}" plainText (charwise "gh.ij kl\nmn\nop")] ++
      fromEmpty ++
      [endText, bareEndText].flatMap fun before =>
        ["d", "c", "y"].map fun operator => .givesUp before s!"{operator} {key}"

/-- The oracle table's rows for `d`, `c` and `y` over the motions by
paragraphs, sentences and sections that go back, `{`, `(` and `[ [`, in its
five situations, each written by hand from Vim 9.1: in each text there is
no boundary before the cursor, so each goes to the text's start, also with
a count (evil's; Vim's fails). From the empty line that start is the first
column, so Vim's exclusive rule takes the line above whole. -/
def boundaryBackwardTableRows : List OperatorRow :=
  ["{", "(", "[ ["].flatMap fun key =>
    [.rests plainText s!"d {key}" "|gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .inserts plainText s!"c {key}" "|gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .rests plainText s!"y {key}" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .rests plainText s!"d 2 {key}" "|gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .inserts plainText s!"c 2 {key}" "|gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .rests plainText s!"y 2 {key}" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n" (charwise "ab\ncd\n  ef "),
      .rests emptyLineText s!"d {key}" "|\n  ef gh\n" (linewise "ab cd\n"),
      .inserts emptyLineText s!"c {key}" "|\n\n  ef gh\n" (linewise "ab cd\n"),
      .rests emptyLineText s!"y {key}" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n"),
      .rests endText s!"d {key}" "|h\n" (charwise "ab cd\n  ef g"),
      .inserts endText s!"c {key}" "|h\n" (charwise "ab cd\n  ef g"),
      .rests endText s!"y {key}" "|ab cd\n  ef gh\n" (charwise "ab cd\n  ef g"),
      .rests bareEndText s!"d {key}" "|h" (charwise "ab cd\n  ef g"),
      .inserts bareEndText s!"c {key}" "|h" (charwise "ab cd\n  ef g"),
      .rests bareEndText s!"y {key}" "|ab cd\n  ef gh" (charwise "ab cd\n  ef g")]

/-- The oracle table's rows for `d`, `c` and `y` over `H`, `M` and `L`, and
over `g j` and `g k`, in its five situations, each written by hand from Vim
9.1 and evil. A situation's view shows its whole text from its start,
unwrapped, so the rows `H`, `M` and `L` count are its lines, the empty row
after a final line feed none of them: they go to the first line, the
middle one (the upper of two) and the last, a count of 2 to the second
from the top and from the bottom (`M` ignores it), and are taken as whole
lines, as `g g` and `G` are. `g j` and `g k` go a display row down and up,
which is a line, to the column the cursor is in, and are taken exclusively:
up to the line's end on a shorter line; from the empty line onto the next
line's start, or the line above's, Vim's rule for an exclusive motion that
ends in the first column takes the empty line, or the line above, whole.
On the last line `g j` fails and the operator gives up. -/
def screenOperatorRows : List OperatorRow :=
  let plainH : List OperatorRow :=
    [.rests plainText "d H" "|mn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .inserts plainText "c H" "|\nmn\nop\n" (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .rests plainText "y H" "|ab\ncd\n  ef gh.ij kl\nmn\nop\n"
        (linewise "ab\ncd\n  ef gh.ij kl\n"),
      .rests plainText "d 2 H" "ab\n|mn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
      .inserts plainText "c 2 H" "ab\n|\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n"),
      .rests plainText "y 2 H" "ab\n|cd\n  ef gh.ij kl\nmn\nop\n" (linewise "cd\n  ef gh.ij kl\n")]
  let plainM : List OperatorRow :=
    [false, true].flatMap fun counted =>
      let keys (operator : String) := if counted then s!"{operator} 2 M" else s!"{operator} M"
      [.rests plainText (keys "d") "ab\ncd\n|mn\nop\n" (linewise "  ef gh.ij kl\n"),
        .inserts plainText (keys "c") "ab\ncd\n|\nmn\nop\n" (linewise "  ef gh.ij kl\n"),
        .rests plainText (keys "y") "ab\ncd\n  |ef gh.ij kl\nmn\nop\n" (linewise "  ef gh.ij kl\n")]
  let plainL : List OperatorRow :=
    [.rests plainText "d L" "ab\n|cd\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
      .inserts plainText "c L" "ab\ncd\n|\n" (linewise "  ef gh.ij kl\nmn\nop\n"),
      .rests plainText "y L" plainText (linewise "  ef gh.ij kl\nmn\nop\n"),
      .rests plainText "d 2 L" "ab\ncd\n|op\n" (linewise "  ef gh.ij kl\nmn\n"),
      .inserts plainText "c 2 L" "ab\ncd\n|\nop\n" (linewise "  ef gh.ij kl\nmn\n"),
      .rests plainText "y 2 L" plainText (linewise "  ef gh.ij kl\nmn\n")]
  let plainVisual : List OperatorRow :=
    [.rests plainText "d g j" "ab\ncd\n  ef| \nop\n" (charwise "gh.ij kl\nmn"),
      .inserts plainText "c g j" "ab\ncd\n  ef |\nop\n" (charwise "gh.ij kl\nmn"),
      .rests plainText "y g j" plainText (charwise "gh.ij kl\nmn"),
      .rests plainText "d 2 g j" "ab\ncd\n  ef| \n" (charwise "gh.ij kl\nmn\nop"),
      .inserts plainText "c 2 g j" "ab\ncd\n  ef |\n" (charwise "gh.ij kl\nmn\nop"),
      .rests plainText "y 2 g j" plainText (charwise "gh.ij kl\nmn\nop"),
      .rests plainText "d g k" "ab\ncd|gh.ij kl\nmn\nop\n" (charwise "\n  ef "),
      .inserts plainText "c g k" "ab\ncd|gh.ij kl\nmn\nop\n" (charwise "\n  ef "),
      .rests plainText "y g k" "ab\nc|d\n  ef gh.ij kl\nmn\nop\n" (charwise "\n  ef "),
      .rests plainText "d 2 g k" "ab|gh.ij kl\nmn\nop\n" (charwise "\ncd\n  ef "),
      .inserts plainText "c 2 g k" "ab|gh.ij kl\nmn\nop\n" (charwise "\ncd\n  ef "),
      .rests plainText "y 2 g k" "a|b\ncd\n  ef gh.ij kl\nmn\nop\n" (charwise "\ncd\n  ef ")]
  let empty : List OperatorRow :=
    [.rests emptyLineText "d H" "  |ef gh\n" (linewise "ab cd\n\n"),
      .inserts emptyLineText "c H" "|\n  ef gh\n" (linewise "ab cd\n\n"),
      .rests emptyLineText "y H" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n\n"),
      .rests emptyLineText "d M" "ab cd\n  |ef gh\n" (linewise "\n"),
      .inserts emptyLineText "c M" emptyLineText (linewise "\n"),
      .rests emptyLineText "y M" emptyLineText (linewise "\n"),
      .rests emptyLineText "d L" "|ab cd\n" (linewise "\n  ef gh\n"),
      .inserts emptyLineText "c L" "ab cd\n|\n" (linewise "\n  ef gh\n"),
      .rests emptyLineText "y L" emptyLineText (linewise "\n  ef gh\n"),
      .rests emptyLineText "d g j" "ab cd\n  |ef gh\n" (linewise "\n"),
      .inserts emptyLineText "c g j" emptyLineText (linewise "\n"),
      .rests emptyLineText "y g j" emptyLineText (linewise "\n"),
      .rests emptyLineText "d g k" "|\n  ef gh\n" (linewise "ab cd\n"),
      .inserts emptyLineText "c g k" "|\n\n  ef gh\n" (linewise "ab cd\n"),
      .rests emptyLineText "y g k" "|ab cd\n\n  ef gh\n" (linewise "ab cd\n")]
  let atEnd (before : String) (ending : String) : List OperatorRow :=
    let top (operator : String) : List OperatorRow :=
      [.rests before s!"d {operator}" "|" (linewise "ab cd\n  ef gh\n"),
        .inserts before s!"c {operator}" ("|" ++ ending) (linewise "ab cd\n  ef gh\n"),
        .rests before s!"y {operator}" ("|ab cd\n  ef gh" ++ ending) (linewise "ab cd\n  ef gh\n")]
    top "H" ++ top "M" ++
      [.rests before "d L" ("|ab cd" ++ ending) (linewise "  ef gh\n"),
        .inserts before "c L" ("ab cd\n|" ++ ending) (linewise "  ef gh\n"),
        .rests before "y L" ("ab cd\n  |ef gh" ++ ending) (linewise "  ef gh\n"),
        .givesUp before "d g j", .givesUp before "c g j", .givesUp before "y g j",
        .rests before "d g k" ("ab cd|h" ++ ending) (charwise "\n  ef g"),
        .inserts before "c g k" ("ab cd|h" ++ ending) (charwise "\n  ef g"),
        .rests before "y g k" ("ab c|d\n  ef gh" ++ ending) (charwise "\n  ef g")]
  plainH ++ plainM ++ plainL ++ plainVisual ++ empty ++ atEnd endText "\n" ++ atEnd bareEndText ""

/-- The rows of `d`, `c` and `y` in the operator × motion table, in the
order the motions were built. -/
def handTableRows : List OperatorRow :=
  deleteAlongRows ++ yankChangeAlongRows ++ lineEndRows ++ wordEndBackRows ++ wordForwardRows ++
    changeWordRows ++
    lineMotionRows ++
    findAgainTableRows ++
    searchAgainTableRows ++
    starTableRows ++
    percentTableRows ++
    lineFirstNonBlankOperatorRows ++
    columnOperatorRows ++
    lastNonBlankOperatorRows ++
    wordEndBackwardOperatorRows ++
    boundaryForwardTableRows ++
    boundaryBackwardTableRows ++
    screenOperatorRows ++
    foldMoveTableRows

/-- The rows of the operator × motion table: `d`, `c` and `y`'s, written by
hand; the case, shift, format and filter operators', derived from `y`'s
(`derivedFromYank`); and `=`'s. -/
def operatorTable : List OperatorRow :=
  handTableRows ++ derivedFromYank handTableRows ++ indentTableRows

/-- The pairs of an operator's key and a motion's key that the rows of
`operatorTable` have for the situation of the text `before`, with a count
when `counted`: a row's keys without its count, an operator key of the
default tables first (`splitOperator`) and the rest the motion's. -/
def operatorPairs (before : String) (counted : Bool) : List (String × String) :=
  operatorTable.filterMap fun row =>
    let tokens := row.keys.splitOn " "
    if row.before == before && tokens.contains "2" == counted then
      (splitOperator (tokens.filter (· != "2"))).map fun (operator, motion) =>
        (operator, " ".intercalate motion)
    else none

/-- The motion keys of the default tables that are a motion alone, with no
argument to type after them: those bound to `Bound.motion`. A key bound to a
motion that takes a character (`Bound.charMotion`) is no motion until its
character is typed, so the table of five fixed situations has no row for
it; its rows, each with a character, are `findOperatorRows`, and
`findOperatorPairs` holds them to the default tables. -/
def bareMotionKeys : List String :=
  Vim.Default.motions.filterMap fun (key, bound) =>
    match bound with
    | .motion _ => some key
    | _ => none

/-- Every pair of an operator's key and a motion's key of the default
tables (`Vim.Default.operators`, `Vim.Default.motions`) whose motion is a
motion alone (`bareMotionKeys`). -/
def defaultPairs : List (String × String) :=
  Vim.Default.operators.flatMap fun (operator, _) =>
    bareMotionKeys.map fun motion => (operator, motion)

/-- What is wrong, if anything, with each operator key of the default tables
pressed with each motion key, with no count and with a count of 2, from
every position of a text holding `contents` where a normal-state cursor may
rest. For each: the echo area says no refusal; after an operator that
enters no state the cursor is where normal state lets one rest; an operator
that changes no text leaves the text; and when the text changed, `u`, after
`<Escape>` for an operator that enters a state, gives the text back and
puts the cursor where it was; and the unnamed register holds the same text
as the newest ring entry, line-wise or not, or both hold none. It reads the tables, so it covers a key added
later. A motion key that takes a character (`Bound.charMotion`) is pressed
with `a` after it, a character every text but the empty one holds, so the
sweep runs the find and does not leave the operator waiting; a motion key
that asks (`Bound.promptMotion`, `/` and `?`) is answered with the pattern
`a` and `RET`, through the minibuffer, whose commands the evil checks are
handed (`evilHanded`). -/
def operatorSweep (contents : String) : List String :=
  ((List.range (contents.utf8ByteSize + 1)).filter (restsWell contents)).flatMap fun position =>
    Vim.Default.operators.flatMap fun (operatorKey, bound) =>
      match bound with
      | .operator operator =>
        Vim.Default.motions.flatMap fun (motionKey, motion) =>
          -- A motion that takes a character is given one the sweep's texts
          -- hold, so that it is a motion and not an operator left waiting.
          let motionKey :=
            match motion with
            | .charMotion _ => motionKey ++ " a"
            -- A motion that asks is answered with a pattern the texts hold.
            | .promptMotion .. => motionKey ++ " a RET"
            | _ => motionKey
          [false, true].filterMap fun counted =>
            sweptWrong contents position operator
              ((if counted then "2 " else "") ++ operatorKey ++ " " ++ motionKey)
      | _ => []

/-- The checks of evil's operators (`Evil/Operators.lean`) on the
loop's driver over the editor's models, under the Vim scheme that ships
with evil's commands: an operator's keys are pressed in a text with the
cursor written into it, with a sentinel in the unnamed register, and each
expected text, cursor and register is written by hand from Vim's
documented behaviour, case by case. -/
def evilOperatorChecks : List Check :=
  [{  name :=
        "an operator's key and a motion's run the operate command: d l deletes the cell under the cursor into the unnamed register, and nothing is said in the echo area"
      run := pure (evilEdited "a|bc" "d l" == some ⟨"a|c", charwise "b", false, ""⟩) },
    { name :=
        "D C Y S s X do what d $, c $, y y, c c, c l and d h do, with no count, a count of 2 and a named register, in the five situations of the table and in an indented middle line"
      run :=
        let pairs :=
          [("D", "d $"), ("C", "c $"), ("Y", "y y"), ("S", "c c"), ("s", "c l"), ("X", "d h")]
        let wrong :=
          pairs.flatMap fun (short, long) =>
            ["", "2 ", "\" a "].flatMap fun before =>
              [plainText, emptyLineText, endText, bareEndText, "ab\n  c|d\nef"].filterMap
                fun fixture =>
                let got := evilEdited fixture (before ++ short)
                if got.isSome && got == evilEdited fixture (before ++ long) then none
                else some s!"{before ++ short} from {repr fixture} left {repr got}"
        do
        unless wrong.isEmpty do
          throw (IO.userError ("; ".intercalate wrong))
        return true },
    { name :=
        "D deletes to the line's end and with a count to the end of the lines below, giving up past the last line; C changes to the line's end; Y yanks the line; S changes the line; s changes the cell under the cursor; X deletes the cell before it, and nothing at the line's start"
      run :=
        operatorRows
          [.rests "a|bc\nde" "D" "|a\nde" (charwise "bc"),
            .rests "a|bc\nde\nfg" "2 D" "|a\nfg" (charwise "bc\nde"), .givesUp "ab\n|cd" "2 D",
            .inserts "a|bc" "C" "a|" (charwise "bc"), .rests "a|bc" "Y" "a|bc" (linewise "abc\n"),
            .inserts "ab\nc|d\nef" "S" "ab\n|\nef" (linewise "cd\n"),
            .inserts "a|bc" "s" "a|c" (charwise "b"), .rests "a|bc" "X" "|bc" (charwise "a"),
            .rests "|abc" "X" "|abc" asItWas] },
    { name :=
        "each operator over each motion, in five situations (no count, a count of 2, on an empty line, on the buffer's last character with and without a final line feed), leaves the text, the cursor and the unnamed register Vim leaves"
      run := operatorRows operatorTable },
    { name :=
        "ge and gE at the text's start, _ and g_ with a count above 1 on the last line, and - on the first line fail, and each operator over them gives up"
      run := operatorRows lineMotionFailureRows },
    { name :=
        "a count past the text or the line does not fail ge, gE, +, - or |: d 9 ge and d 9 gE delete back through the text's start, d 9 + and d 9 - through the last line and the first, and d 9 | through the line's last character"
      run := operatorRows lineMotionCountPastRows },
    { name :=
        "over the rows a view shows: in a view of six rows over forty lines d L from the first line deletes the six lines shown, y H from the fourth yanks the four lines from the first and leaves the cursor on it, and c M from the first empties the three lines from it into one and inserts there; with lines 1 to 10 folded d 2 H from line 0 deletes line 0 and the whole fold; and over a line wrapped four cells wide d g j from its second cell takes the four cells up to the same column of its next row"
      run :=
        pure <|
          let forty := numbered 40
          let fifteen := numbered 15
          let fold : Foldable :=
            { start := 3, stop := 32, key := "f", text := "[1-10]", folded := true }
          let register (driver : EvilDriver) : Option Register :=
            driver.loop.state.register? Evil.unnamed
          match scrollDriver forty ⟨10, 6⟩, scrollDriver forty ⟨10, 6⟩ (head := 9),
            foldedEvilDriver ("|" ++ fifteen) #[fold], scrollDriver ragged ⟨4, 3⟩ (head := 1) with
          | some top, some fourth, some folded, some wrapped =>
            let deleted := evilFed top "d L"
            let yanked := evilFed fourth "y H"
            let changed := evilFed top "c M"
            let widened := evilFed folded "d 2 H"
            let taken := evilFed wrapped "d g j"
            evilText deleted == some (forty.drop 18).toString &&
              register deleted == linewise "00\n01\n02\n03\n04\n05\n" &&
              evilText yanked == some forty &&
              (viewSeen yanked).map (·.head) == some 0 &&
              register yanked == linewise "00\n01\n02\n03\n" &&
              evilText changed == some ("\n" ++ (forty.drop 9).toString) &&
              (evilLeft changed).insert &&
              evilText widened == some (fifteen.drop 33).toString &&
              register widened == linewise (fifteen.take 33).toString &&
              evilText taken == some ("a" ++ (ragged.drop 5).toString) &&
              register taken == charwise "bcde"
          | _, _, _, _ => false },
    { name :=
        "the operators over } { ) ( ] ] [ [ take what Vim 9.1 takes where the table's texts have a boundary: d } from a line's start takes whole lines by Vim's exclusive rule, from inside one up to the line before the blank row; d ) up to the next sentence and d ( back to this one's start; d ] ] and d [ [ whole lines; and where the motion fails, at the text's start or on its last character, the operator gives up"
      run := operatorRows proseOperatorRows },
    { name :=
        "the table is complete: in each of its five situations, the pairs of an operator's key and a motion's key its rows have are exactly those of the default tables whose motion takes no argument, each once (the motions that take a character are held to the default tables by findOperatorPairs)"
      run :=
        pure <|
          !defaultPairs.isEmpty &&
            operatorTable.length == operatorSituations.length * defaultPairs.length &&
            operatorSituations.all fun (before, counted) =>
              let pairs := operatorPairs before counted
              pairs.length == defaultPairs.length && defaultPairs.all pairs.contains },
    { name :=
        "a sweep of every default operator key over every default motion key, with no count and with a count of 2, from every position a cursor may rest at in a few texts: nothing is refused, after an operator that enters no state the cursor is where normal state lets one rest, an operator that changes no text leaves the text, u gives back a text that changed, with the cursor where it was, and the unnamed register and the newest ring entry hold the same text"
      run := do
        let wrong := sweepTexts.flatMap operatorSweep
        unless wrong.isEmpty do
          throw
              (IO.userError s!"{wrong.length} cases, the first: {"; ".intercalate (wrong.take 5)}")
        return true },
    { name :=
        "the doubled operator acts on whole lines, and with a count on that many, stopped at the last line: d d leaves the cursor on the first non-blank of the line now there, or of the last line; c c leaves one line break and the bar at the line's start; y y leaves the cursor; and the counts of 2 d 3 d multiply"
      run :=
        operatorRows
          [.rests "ab\n  cd\n|ef\n  gh" "d d" "ab\n  cd\n  |gh" (linewise "ef\n"),
            .rests "a\n|b" "d d" "|a" (linewise "b\n"),
            .rests "a\n|b\n" "d d" "|a\n" (linewise "b\n"),
            .rests "|a\n" "d d" "|" (linewise "a\n"),
            .rests "|ab\ncd\nef" "2 d d" "|ef" (linewise "ab\ncd\n"),
            .rests "ab\n|cd\nef" "3 d d" "|ab" (linewise "cd\nef\n"),
            .inserts "ab\n c|d\nef" "c c" "ab\n|\nef" (linewise " cd\n"),
            .inserts "ab\n c|d\nef" "2 c c" "ab\n|" (linewise " cd\nef\n"),
            .inserts "ab\n|cd" "c c" "ab\n|" (linewise "cd\n"),
            .rests "ab\nc|d\nef" "y y" "ab\nc|d\nef" (linewise "cd\n"),
            .rests "ab\nc|d" "y y" "ab\nc|d" (linewise "cd\n"),
            .rests "ab\nc|d\nef" "2 y y" "ab\nc|d\nef" (linewise "cd\nef\n"),
            .rests "ab\nc|d\nef" "5 y y" "ab\nc|d\nef" (linewise "cd\nef\n"),
            .rests "|a\nb\nc\nd\ne\nf" "2 d 3 d" "|" (linewise "a\nb\nc\nd\ne\nf\n")] },
    { name :=
        "a doubled operator with a count above 1 on the last line is cancelled, as Vim cancels it, there being no line below to go to: 2 d d, 2 c c and 2 y y there, with and without a final line feed, in a text of one line and in the empty text, leave the text, the cursor and the register as they were and the view in normal state, and so do a count inside the operator, counts that multiply, a count past the text and a named register; counts of 1 do not fail, and from a line above a count past the text stops at the last line; the echo area says the sentence the function makes, and the register a cancelled operator named holds nothing"
      run := do
        let held ←
          operatorRows
              [.givesUp "ab\ncd\n|ef" "2 d d", .givesUp "ab\ncd\n|ef" "2 c c",
                .givesUp "ab\ncd\n|ef" "2 y y", .givesUp "ab\ncd\ne|f\n" "2 d d",
                .givesUp "ab\ncd\ne|f\n" "2 c c", .givesUp "ab\ncd\ne|f\n" "2 y y",
                .givesUp "a|b" "2 d d", .givesUp "a|b" "2 c c", .givesUp "a|b" "2 y y",
                .givesUp "a|b\n" "2 d d", .givesUp "a|b\n" "2 c c", .givesUp "a|b\n" "2 y y",
                .givesUp "|" "2 d d", .givesUp "|" "2 c c", .givesUp "|" "2 y y",
                .givesUp "ab\ncd\n  e|f" "d 2 d", .givesUp "ab\ncd\n  e|f" "c 2 c",
                .givesUp "ab\ncd\n  e|f" "y 2 y", .givesUp "ab\ncd\n|ef" "2 d 3 d",
                .givesUp "ab\ncd\n|ef" "2 c 3 c", .givesUp "ab\ncd\n|ef" "2 y 3 y",
                .givesUp "ab\ncd\n|ef" "9 d d", .givesUp "ab\ncd\ne|f\n" "9 c c",
                .givesUp "a|b" "9 y y", .givesUp "ab\ncd\n|ef" "\" a 2 d d",
                .rests "ab\ncd\n|ef" "1 d 1 d" "ab\n|cd" (linewise "ef\n"),
                .rests "ab\ncd\ne|f\n" "1 d 1 d" "ab\n|cd\n" (linewise "ef\n"),
                .rests "ab\n|cd\nef\n" "9 d d" "|ab\n" (linewise "cd\nef\n"),
                .inserts "ab\n|cd\nef" "9 c c" "ab\n|" (linewise "cd\nef\n"),
                .rests "ab\n|cd\nef\n" "9 y y" "ab\n|cd\nef\n" (linewise "cd\nef\n")]
        return held &&
            evilGaveUp (evilEdited "ab\ncd\n|ef" "2 d d") "ab\ncd\n|ef" Evil.noLineBelow &&
            (evilEdited "ab\ncd\n|ef" "2 c c").map (·.echo) ==
              some s!"{Vim.operateCommand}: {Evil.noLineBelow}" &&
            ((evilRegistered "ab\ncd\n|ef").map fun driver =>
                (evilFed driver "\" a 2 d d").loop.state.register? "a") ==
              some none },
    { name :=
        "in the empty text d and c change neither the text nor the register, c still begins an insert, and y y yanks one line break, line-wise; and the counts before and after an operator multiply: 2 d 3 w deletes six words"
      run :=
        operatorRows
          [.rests "|" "d d" "|" asItWas, .inserts "|" "c c" "|" asItWas,
            .rests "|" "d G" "|" asItWas, .inserts "|" "c G" "|" asItWas,
            .rests "|" "d w" "|" asItWas, .inserts "|" "c $" "|" asItWas,
            .rests "|" "y y" "|" (linewise "\n"),
            .rests "|a b c d e f g" "2 d 3 w" "|g" (charwise "a b c d e f ")] },
    { name :=
        "d ^ on a line of blanks only deletes from the cursor up to the line's last blank, and nothing from the last blank; d h at a line's start and d l on an empty line delete nothing and leave the register as it was"
      run :=
        operatorRows
          [.rests "|   " "d ^" "| " (charwise "  "), .rests "  | " "d ^" "  | " asItWas,
            .rests "|abc" "d h" "|abc" asItWas, .rests "ab\n|abc" "d h" "ab\n|abc" asItWas,
            .rests "ab\n|\ncd" "d l" "ab\n|\ncd" asItWas] },
    { name :=
        "over no cell a yank empties the register and leaves the cursor, and a change leaves the register as it was and begins an insert where the cursor is: y h and c h at a line's start, y l and c l on an empty line"
      run :=
        operatorRows
          [.rests "|abc" "y h" "|abc" (charwise ""), .inserts "|abc" "c h" "|abc" asItWas,
            .rests "ab\n|abc" "y h" "ab\n|abc" (charwise ""),
            .inserts "ab\n|abc" "c h" "ab\n|abc" asItWas,
            .rests "ab\n|\ncd" "y l" "ab\n|\ncd" (charwise ""),
            .inserts "ab\n|\ncd" "c l" "ab\n|\ncd" asItWas] },
    { name :=
        "$ under an operator: c 2 $ from a line's start takes the cells through the end of the line below; on an empty line c $ empties the register where d $ leaves it, and in the empty text c $ leaves it too; with a count above 1 on the last line the motion fails and the operator gives up, with and without a final line feed"
      run := do
        let held ←
          operatorRows
              [.inserts "|ab\ncd\nef" "c 2 $" "|\nef" (charwise "ab\ncd"),
                .rests "ab\n|\ncd" "d $" "ab\n|\ncd" asItWas,
                .inserts "ab\n|\ncd" "c $" "ab\n|\ncd" (charwise ""), .inserts "" "c $" "|" asItWas,
                .givesUp "ab\n|cd" "d 2 $", .givesUp "ab\n|cd" "c 2 $", .givesUp "ab\n|cd" "y 2 $",
                .givesUp "ab\n|cd\n" "d 2 $", .rests "ab\n|cd\n" "d 1 $" "ab\n|\n" (charwise "cd")]
        -- The sentence is the one the function makes of the motion's name.
        return held &&
            evilGaveUp (evilEdited "ab\n|cd" "d 2 $") "ab\n|cd"
              (Evil.cannotMove Evil.lineEnd.name) },
    { name :=
        "e and b under an operator: d e on a text's last character takes it, and d 2 e takes through the second word's end; a backward motion that stops at a line's start takes the whole line before when it starts at or before its own line's first non-blank, with d, y and c, and otherwise stops where the line before ends; d 3 b with one word before the cursor takes it; at the text's start b fails and the operator gives up"
      run := do
        let held ←
          operatorRows
              [.rests "ab|c\n" "d e" "a|b\n" (charwise "c"),
                .rests "a|b c" "d 2 e" "|a" (charwise "b c"),
                .rests "foo\n|bar" "d b" "|bar" (linewise "foo\n"),
                .rests "foo\n|bar" "y b" "|foo\nbar" (linewise "foo\n"),
                .inserts "foo\n|bar" "c b" "|\nbar" (linewise "foo\n"),
                .rests "abc foo\n|bar" "d b" "abc| \nbar" (charwise "foo"),
                .rests "foo\n  |bar" "d b" "|bar" (charwise "foo\n  "),
                .rests "ab |cd" "d 3 b" "|cd" (charwise "ab "), .givesUp "|abc" "d b",
                .givesUp "|abc" "c b", .givesUp "|abc" "y B", .givesUp "|" "d b"]
        return held &&
            evilGaveUp (evilEdited "|abc" "d b") "|abc" (Evil.cannotMove Evil.wordBackward.name) },
    { name :=
        "w under d and y: the last word of a line is taken with the blanks after it and not the line break, with a count that ends there too; a count that ends on a later line takes up to that word; from an empty line the stretch is that line, whole; at the text's end the last word is taken, with and without a final line feed, and a count past the text takes what there is"
      run :=
        operatorRows
          [.rests "one |two\nthree" "d w" "one| \nthree" (charwise "two"),
            .rests "|two\nthree" "d w" "|\nthree" (charwise "two"),
            .rests "|foo   \nbar" "d w" "|\nbar" (charwise "foo   "),
            .rests "foo|   \nbar" "d w" "fo|o\nbar" (charwise "   "),
            .rests "|foo\n  bar" "d w" "|\n  bar" (charwise "foo"),
            .rests "|one two\nthree" "d 2 w" "|\nthree" (charwise "one two"),
            .rests "|one\ntwo three" "d 2 w" "|three" (charwise "one\ntwo "),
            .rests "foo |bar\nbaz" "y w" "foo |bar\nbaz" (charwise "bar"),
            .rests "a b |c" "d w" "a b| " (charwise "c"),
            .rests "a b |c\n" "d w" "a b| \n" (charwise "c"),
            .rests "a |b c\nd" "d 9 w" "a| " (charwise "b c\nd"),
            .rests "x |foo.bar\nbaz" "d W" "x| \nbaz" (charwise "foo.bar"),
            .rests "ab\n|\nfoo" "d w" "ab\n|foo" (linewise "\n"),
            .rests "|one\n\nthree" "d 2 w" "|three" (linewise "one\n\n"),
            .rests "x |one\n\nthree" "d 2 w" "x| \nthree" (charwise "one\n")] },
    { name :=
        "Vi's rule for a deletion over lines: cells that start at or before their line's first non-blank, stop on a later line and have only blanks after them on it are whole lines for d, and cells for y; from past the indent they are cells for d too"
      run :=
        operatorRows
          [.rests "|one\ntwo\nthree" "d 3 w" "|" (linewise "one\ntwo\nthree\n"),
            .rests "|one\ntwo\nthree" "y 3 w" "|one\ntwo\nthree" (charwise "one\ntwo\nthree"),
            .rests "|ab\ncd\nef" "d 2 $" "|ef" (linewise "ab\ncd\n"),
            .rests "a|b\ncd\nef" "d 2 $" "|a\nef" (charwise "b\ncd"),
            .rests "|ab\n  cd  \nef" "d 2 e" "|ef" (linewise "ab\n  cd  \n"),
            .rests "ab\n|\ncd" "d e" "|ab" (linewise "\ncd\n"),
            .rests "  |ab\n\tcd \t\nef\n" "d 2 $" "|ef\n" (linewise "  ab\n\tcd \t\n")] },
    { name :=
        "c w on a cell that is not a blank changes to the end of the word, where d w takes the blanks after it too: the word under the cursor counts as the first of a count, also from its last character; a run of punctuation and a WORD are changed whole; on a blank c w is d w; the last word of a line is changed up to the line break; on an empty line the line is changed"
      run :=
        operatorRows
          [.inserts "foo |bar baz" "c w" "foo | baz" (charwise "bar"),
            .rests "foo |bar baz" "d w" "foo |baz" (charwise "bar "),
            .inserts "foo ba|r baz" "c w" "foo ba| baz" (charwise "r"),
            .inserts "foo |bar baz qux" "c 2 w" "foo | qux" (charwise "bar baz"),
            .inserts "foo ba|r baz qux" "c 2 w" "foo ba| qux" (charwise "r baz"),
            .inserts "foo |.,bar" "c w" "foo |bar" (charwise ".,"),
            .inserts "foo |b.r baz" "c W" "foo | baz" (charwise "b.r"),
            .inserts "foo|   bar" "c w" "foo|bar" (charwise "   "),
            .inserts "foo|\t bar" "c w" "foo|bar" (charwise "\t "),
            .inserts "foo |bar\nbaz" "c w" "foo |\nbaz" (charwise "bar"),
            .inserts "ab\n|\ncd" "c w" "ab\n|\ncd" (linewise "\n")] },
    { name :=
        "j and k under an operator take whole lines: on the last line j fails and on the first k does, and the operator gives up; a count past the text stops at the last line and does not fail"
      run := do
        let held ←
          operatorRows
              [.givesUp "ab\n|cd" "d j", .givesUp "ab\n|cd" "c j", .givesUp "|ab\ncd" "d k",
                .givesUp "ab\n|cd\n" "y j",
                .rests "ab\n|cd\nef" "d 5 j" "|ab" (linewise "cd\nef\n"),
                .rests "ab\ncd\n|ef" "y 5 k" "|ab\ncd\nef" (linewise "ab\ncd\nef\n")]
        return held &&
            evilGaveUp (evilEdited "ab\n|cd" "d j") "ab\n|cd" (Evil.cannotMove Evil.down.name) &&
            evilGaveUp (evilEdited "|ab\ncd" "d k") "|ab\ncd" (Evil.cannotMove Evil.up.name) },
    { name :=
        "a line-wise deletion leaves the text ending the way it ended: to a last line that ends in a line feed the lines go with their line breaks, to one that does not the line break before the first goes instead, and deleting every line leaves the empty text; a line-wise register of a last line with no line feed ends in a line feed all the same"
      run :=
        operatorRows
          [.rests "ab\n|cd\n" "d G" "|ab\n" (linewise "cd\n"),
            .rests "ab\n|cd" "d G" "|ab" (linewise "cd\n"),
            .rests "|ab\ncd" "d G" "|" (linewise "ab\ncd\n"),
            .rests "|ab\ncd\n" "d G" "|" (linewise "ab\ncd\n"),
            .rests "ab\nc|d" "y G" "ab\n|cd" (linewise "cd\n"),
            .inserts "ab\nc|d" "c G" "ab\n|" (linewise "cd\n")] },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, a line-wise register of a last line with no line break ends in that, and the deletion takes the whole line break before the line"
      run :=
        pure <|
          let start : TextM EditorState := do
            let state ← evilState "ab\r\ncd" 4
            return { state with
                buffers := state.buffers.map (·.map ({ · with lineEnding := .crlf })) }
          match (Loop.Driver.over evilHanded (fun _ => none) start editorModel).toOption with
          | none => false
          | some driver =>
            let deleted := evilFed driver "d G"
            evilShown deleted == "|ab" &&
              deleted.loop.state.register? Evil.unnamed == linewise "cd\r\n" },
    { name :=
        "a departure from Vim, recorded: a cursor cannot rest in the empty last row. d $ on the only word of the last line of a text with no final line feed leaves the text Vim writes, and the cursor on the line above, where Vim's is on the emptied line"
      run := operatorRows [.rests "ab\n|cd" "d $" "a|b\n" (charwise "cd")] },
    { name :=
        "a motion that fails after it moved cancels the operator and leaves the cursor where it got to, as Vim does: when b or B with a count comes to rest on an empty first line with steps left over, the cursor is on that line, nothing is deleted, changed or yanked, the register is as it was, and the view is in normal state; the echo area says the sentence the function makes of the motion's name"
      run := do
        let held ←
          operatorRows
              [.breaksOff "\nab |cd" "d 3 b" "|\nab cd", .breaksOff "\nab |cd" "c 3 B" "|\nab cd",
                .breaksOff "\nab |cd" "y 3 b" "|\nab cd", .breaksOff "\nab |cd" "d 3 B" "|\nab cd",
                .breaksOff "\nab |cd" "c 3 b" "|\nab cd", .breaksOff "\nab |cd" "y 3 B" "|\nab cd",
                .breaksOff "\n|ab" "d 2 b" "|\nab", .breaksOff "\n\nab |cd" "d 9 b" "|\n\nab cd",
                .breaksOff "\nab |cd\n" "d 3 b" "|\nab cd\n",
                -- With no step left over the motion has not failed.
                .rests "\nab |cd" "d 2 b" "|cd" (charwise "\nab "),
                .rests " a|b" "d 2 b" "|b" (charwise " a"), .givesUp "|\nab" "d b"]
        return held &&
            (evilEdited "\nab |cd" "d 3 b").map (·.echo) ==
              some s!"{Vim.operateCommand}: {Evil.cannotMove Evil.wordBackward.name}" &&
            (evilEdited "\nab |cd" "c 3 B").map (·.echo) ==
              some s!"{Vim.operateCommand}: {Evil.cannotMove Evil.bigwordBackward.name}" &&
            -- The cursor a cancelled c leaves is one range of normal state's
            -- shape, and the window keeps no wanted column: k kept one.
            ((evilDriver "\nab cd\ne|f").map fun driver =>
                let moved := evilFed driver "k"
                let broke := evilFed moved "c 3 b"
                (((moved.loop.state.window? ⟨0⟩).bind (·.wanted)).isSome,
                  (broke.loop.state.window? ⟨0⟩).bind (·.wanted), evilSelection broke)) ==
              some
                (true, none, some { ranges := #[⟨0, 0⟩], shape := (vimDefaultReport "").shape }) },
    { name :=
        "a find or a search under an operator that fails where the cursor is cancels the operator and keeps the find and the pattern, as Vim 9.1 does: after d / nomatch RET, n searches for nomatch; after d f z or d t z on a line with no z, ; finds z on the next line; nothing is deleted, changed or yanked, the register is as it was, the view is in normal state, and the cancelled operator is neither the last change nor a step of the history"
      run := do
        let held ←
          operatorRows
              [.givesUp "|abc" "d f z", .givesUp "|abc" "c f z", .givesUp "|abc" "y t z",
                .givesUp "|abc" "d / z RET", .givesUp "|abc" "c ? z RET",
                .givesUp "|abc" "y / z RET"]
        let shownAfter (fixture typed : String) : Option String :=
          (evilDriver fixture).map fun driver => evilShown (evilFed driver typed)
        let echoAfter (fixture typed : String) : Option String :=
          (evilDriver fixture).map fun driver => (evilFed driver typed).loop.state.echo
        return held &&
            evilGaveUp (evilEdited "|abc" "d f z") "|abc" (Evil.cannotMove Evil.findForward.name) &&
            evilGaveUp (evilEdited "|abc" "c f z") "|abc" (Evil.cannotMove Evil.findForward.name) &&
            evilGaveUp (evilEdited "|abc" "y / z RET") "|abc" (Evil.patternNotFound "z") &&
            -- n searches for the pattern the cancelled operator kept: it
            -- says that pattern is not found, not that there is none.
            (echoAfter "|abc\nxyz" "d / n o m a t c h RET n").map
                (·.endsWith (Evil.patternNotFound "nomatch")) ==
              some true &&
            shownAfter "|abc\nfoo" "d / f o o x RET j A x <Escape> g g n" == some "abc\n|foox" &&
            -- ; finds the character the cancelled operator kept.
            shownAfter "|abc\nxyz" "d f z j 0 ;" == some "abc\nxy|z" &&
            shownAfter "|abc\nxyz" "d t z j 0 ;" == some "abc\nx|yz" &&
            -- Neither the last change nor a step of the history: . repeats
            -- the x before it, and u undoes that x.
            shownAfter "a|bc" "x d f z ." == some "|a" &&
            shownAfter "a|bc" "x d f z u" == some "a|bc" },
    { name :=
        "the other motions under an operator with a count they cannot go the whole way of, as Vim has them: w, W, e and E at the text's end take what there is and do not fail, with and without a final line feed; h and l take the cells there are on the line, and none at a line's start or on an empty line; j and k with a count past the text stop at the last line and at the first, and $ at the last line's end; on the last line j and a counted $ fail, and on the first k does, each where it is, so the operator gives up with nothing moved"
      run :=
        operatorRows
          [.rests "ab |cd" "d 3 w" "ab| " (charwise "cd"),
            .rests "ab c|d" "d 3 w" "ab |c" (charwise "d"),
            .rests "ab |cd\n" "d 3 w" "ab| \n" (charwise "cd"),
            .inserts "ab |cd" "c 3 w" "ab |" (charwise "cd"),
            .rests "ab |cd" "y 3 w" "ab |cd" (charwise "cd"),
            .rests "ab |cd" "d 3 W" "ab| " (charwise "cd"),
            .inserts "ab c|d" "c 3 W" "ab c|" (charwise "d"),
            .rests "ab |cd\n" "y 3 W" "ab |cd\n" (charwise "cd"),
            .rests "ab |cd" "d 3 e" "ab| " (charwise "cd"),
            .rests "ab c|d" "d 3 e" "ab |c" (charwise "d"),
            .rests "ab |cd\n" "d 3 e" "ab| \n" (charwise "cd"),
            .inserts "ab |cd" "c 3 e" "ab |" (charwise "cd"),
            .rests "ab c|d" "y 3 e" "ab c|d" (charwise "d"),
            .rests "ab |cd" "d 3 E" "ab| " (charwise "cd"),
            .inserts "ab c|d" "c 3 E" "ab c|" (charwise "d"),
            .rests "ab |cd\n" "y 3 E" "ab |cd\n" (charwise "cd"),
            .rests "ab c|d\n" "d 2 w" "ab |c\n" (charwise "d"),
            .rests "ab c|d\n" "d 2 e" "ab |c\n" (charwise "d"),
            .rests "a|bcd" "d 3 h" "|bcd" (charwise "a"),
            .rests "ab\n|cd" "d 3 h" "ab\n|cd" asItWas,
            .inserts "ab\n|cd" "c 3 h" "ab\n|cd" asItWas,
            .rests "ab\nc|d" "y 3 h" "ab\n|cd" (charwise "c"),
            .rests "ab|cd\nef" "d 5 l" "a|b\nef" (charwise "cd"),
            .rests "abc|d\nef" "d 3 l" "ab|c\nef" (charwise "d"),
            .inserts "ab|cd\nef" "c 5 l" "ab|\nef" (charwise "cd"),
            .rests "ab|cd\nef" "y 5 l" "ab|cd\nef" (charwise "cd"),
            .rests "ab\n|\ncd" "d 3 l" "ab\n|\ncd" asItWas,
            .rests "ab\n|cd\nef" "d 3 j" "|ab" (linewise "cd\nef\n"),
            .givesUp "ab\ncd\n|ef" "d 3 j", .givesUp "ab\ncd\n|ef" "c 3 j",
            .givesUp "ab\ncd\ne|f" "y 3 j",
            .rests "ab\n|cd\nef" "d 3 k" "|ef" (linewise "ab\ncd\n"),
            .givesUp "|ab\ncd\nef" "d 3 k", .givesUp "a|b\ncd" "c 3 k",
            .rests "ab\nc|d" "y 3 k" "a|b\ncd" (linewise "ab\ncd\n"),
            .rests "a|b\ncd\nef" "d 3 $" "|a" (charwise "b\ncd\nef"),
            .rests "ab\nc|d\nef" "d 3 $" "ab\n|c" (charwise "d\nef"),
            .givesUp "ab\ncd\ne|f" "d 3 $", .givesUp "ab\ncd\n|ef" "c 3 $"] },
    { name :=
        "a change and the text typed after it are one step of the history: c l deletes the cell and leaves its group open, the typed text joins it, <Escape> closes it as one node, and one undo request gives the text from before the change"
      run :=
        pure <|
          match evilDriver "a|bc" with
          | none => false
          | some driver =>
            let changed := evilFed driver "c l"
            let typed := evilFed changed "X Y"
            let ended := evilFed typed "<Escape>"
            evilHistory changed == some (1, true) && evilShown changed == "a|c" &&
              evilHistory typed == some (1, true) &&
              evilShown typed == "aXY|c" &&
              evilHistory ended == some (2, false) &&
              evilShown ended == "aX|Yc" &&
              evilText (evilUndone ended) == some "abc" },
    { name :=
        "a change begins an insert only when a key that enters insert state runs it: operate with the operator change, run by its name in normal state, deletes the cell into the register and leaves the cursor resting there, in normal state"
      run :=
        pure <|
          evilOperated "a|bc"
                [.str Evil.change.name, .str "motion", .str Evil.right.name, .nat 0, .str ""] ==
              some ⟨"a|c", charwise "b", false, ""⟩ &&
            evilOperated "ab|c"
                [.str Evil.change.name, .str "motion", .str Evil.right.name, .nat 0, .str ""] ==
              some ⟨"a|b", charwise "c", false, ""⟩ &&
            evilOperated "a|bc"
                [.str Evil.yank.name, .str "motion", .str Evil.right.name, .nat 2, .str ""] ==
              some ⟨"a|bc", charwise "bc", false, ""⟩ },
    { name :=
        "operate gives up, with the sentence its function makes and nothing changed, when it names an operator no entry has, a motion no entry has, a text object no entry has, a text object that is not there, a kind there is none of, and when its arguments are not an operator's"
      run :=
        pure <|
          let operated (arguments : List Argument) := evilOperated "a|bc" arguments
          evilGaveUp (operated [.str "frob", .str "motion", .str Evil.right.name, .nat 0, .str ""])
              "a|bc" (Evil.noSuchOperator "frob") &&
            evilGaveUp
              (operated [.str Evil.delete.name, .str "motion", .str "nowhere", .nat 0, .str ""])
              "a|bc" (Evil.noSuchMotion "nowhere") &&
            evilGaveUp
              (operated [.str Evil.delete.name, .str "text-object", .str "word", .nat 0, .str ""])
              "a|bc" (Evil.noSuchObject "word") &&
            evilGaveUp
              (operated
                [.str Evil.delete.name, .str "text-object", .str Evil.innerParen.name, .nat 0,
                  .str ""])
              "a|bc" (Evil.noObjectHere Evil.innerParen.name) &&
            evilGaveUp (operated [.str Evil.delete.name, .str "sideways", .str "", .nat 0, .str ""])
              "a|bc" Evil.noOperatorNamed &&
            evilGaveUp (operated []) "a|bc" Evil.noOperatorNamed &&
            evilGaveUp (operated [.str Evil.delete.name, .str "motion"]) "a|bc"
              Evil.noOperatorNamed &&
            operated
                [.str Evil.delete.name, .str "motion", .str Evil.right.name, .nat 2, .str ""] ==
              some ⟨"|a", charwise "bc", false, ""⟩ },
    { name :=
        "an operator leaves the window with no wanted column: after j the window keeps one, and after d l it keeps none"
      run :=
        pure <|
          match evilDriver "ab|cd\nxyz\nabcd" with
          | none => false
          | some driver =>
            let wanted (driver : EvilDriver) := (driver.loop.state.window? ⟨0⟩).bind (·.wanted)
            let moved := evilFed driver "j"
            let deleted := evilFed moved "d l"
            (wanted moved).isSome && (wanted deleted).isNone &&
              evilShown deleted == "abcd\nx|y\nabcd" },
    { name :=
        "a deletion is one step of the history: after d l the buffer's tree has one node more and nothing pending, and one undo request gives the text from before it"
      run :=
        pure <|
          match evilDriver "a|bc" with
          | none => false
          | some driver =>
            let deleted := evilFed driver "d l"
            evilHistory driver == some (1, false) && evilHistory deleted == some (2, false) &&
              evilText deleted == some "ac" &&
              evilText (evilUndone deleted) == some "abc" },
    { name :=
        "a line-wise operator takes a folded range its ends land in whole: d j and y j from the row above rows 2 to 4 folded take rows 1 to 4, d k from the row below takes rows 2 to 5, d d and y y on the placeholder take rows 2 to 4, 2 d d counts the fold as one line from above it and from it, and 2 d d on a fold that reaches the last line gives up"
      run :=
        pure <|
          let middle : Foldable :=
            { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
          let lastRows : Foldable :=
            { start := 12, stop := 23, key := "f", text := "[3-5]", folded := true }
          let fed (fixture typed : String) (fold : Foldable := middle) : Option EvilDriver :=
            (foldedEvilDriver fixture #[fold]).map (evilFed · typed)
          let left (fixture typed : String) : Option EvilEdited := (fed fixture typed).map evilLeft
          let above := "ab0\n|ab1\nab2\nab3\nab4\nab5"
          let on := "ab0\nab1\n|ab2\nab3\nab4\nab5"
          let below := "ab0\nab1\nab2\nab3\nab4\n|ab5"
          let fold := "ab2\nab3\nab4\n"
          left above "d j" == some ⟨"ab0\n|ab5", linewise ("ab1\n" ++ fold), false, ""⟩ &&
            (left above "y j").map (·.register) == some (linewise ("ab1\n" ++ fold)) &&
            left below "d k" == some ⟨"ab0\n|ab1", linewise (fold ++ "ab5\n"), false, ""⟩ &&
            left on "d d" == some ⟨"ab0\nab1\n|ab5", linewise fold, false, ""⟩ &&
            (left on "y y").map (·.register) == some (linewise fold) &&
            left above "2 d d" == some ⟨"ab0\n|ab5", linewise ("ab1\n" ++ fold), false, ""⟩ &&
            left on "2 d d" == some ⟨"ab0\n|ab1", linewise (fold ++ "ab5\n"), false, ""⟩ &&
            ((fed "ab0\nab1\nab2\n|ab3\nab4\nab5" "2 d d" lastRows).map fun driver =>
                (evilText driver, (evilLeft driver).register,
                  (evilLeft driver).echo.endsWith Evil.noLineBelow)) ==
              some (some "ab0\nab1\nab2\nab3\nab4\nab5", none, true) },
    { name :=
        "an operator over z j or z k is exclusive and so takes whole lines from a line's start: with lines 3 to 5 folded, d z j from line 0 deletes lines 0 to 2, d z k from line 7 deletes the fold whole and line 6 (Vim's z k lands on the fold's last line and takes from there, a recorded departure), y z j yanks lines 0 to 2 and leaves the cursor, V z j d takes the fold whole, and with no fold d z j gives up"
      run :=
        pure <|
          let ten := numbered 10
          let fold := foldLines "C" 3 5 true
          let left (head : Nat) (typed : String) (folds : Array Foldable := #[fold]) :
            Option EvilEdited :=
            (foldedEvilDriver (withBar ten head) folds).map fun driver =>
              evilLeft (evilFed driver typed)
          left 0 "d z j" ==
              some ⟨"|03\n04\n05\n06\n07\n08\n09", linewise "00\n01\n02\n", false, ""⟩ &&
            left 21 "d z k" ==
              some ⟨"00\n01\n02\n|07\n08\n09", linewise "03\n04\n05\n06\n", false, ""⟩ &&
            left 0 "y z j" == some ⟨withBar ten 0, linewise "00\n01\n02\n", false, ""⟩ &&
            left 0 "V z j d" ==
              some ⟨"|06\n07\n08\n09", linewise "00\n01\n02\n03\n04\n05\n", false, ""⟩ &&
            ((left 0 "d z j" #[]).map fun left => (left.shown, left.register)) ==
              some (withBar ten 0, none) }]

/-- The oracle table's rows for the operators over a visual selection: a
`v` selection is acted on through the cell under its head, and a `V`
selection as whole lines. -/
def selectionRows : List OperatorRow :=
  [.rests "foo |bar baz" "v w d" "foo |az" (charwise "bar b"),
    .rests "foo |bar baz" "v w y" "foo |bar baz" (charwise "bar b"),
    .inserts "foo |bar baz" "v w c" "foo |az" (charwise "bar b"),
    .rests "foo bar |baz" "v b y" "foo |bar baz" (charwise "bar b"),
    .rests "a|bc\ndef" "v $ d" "a|def" (charwise "bc\n"),
    .rests "a|bc\ndef\nghi" "v j d" "a|f\nghi" (charwise "bc\nde"),
    .rests "ab\n|\ncd" "v d" "ab\n|cd" (charwise "\n"),
    .rests "ab\nc|d\n" "v $ d" "ab\n|c\n" (charwise "d"), .rests "ab\n|\n" "v d" "ab\n|\n" asItWas,
    .rests "abc\nd|ef\nghi" "V d" "abc\n|ghi" (linewise "def\n"),
    .rests "abc\nd|ef\nghi" "V y" "abc\n|def\nghi" (linewise "def\n"),
    .rests "abc\nd|ef\nghi" "V j y" "abc\n|def\nghi" (linewise "def\nghi\n"),
    .rests "abc\nd|ef\nghi" "V k y" "a|bc\ndef\nghi" (linewise "abc\ndef\n"),
    .rests "abc\nd|ef\nghi" "V j d" "|abc" (linewise "def\nghi\n"),
    .rests "abc\n  d|ef\nghi\n  jkl" "V j d" "abc\n  |jkl" (linewise "  def\nghi\n"),
    .inserts "abc\nd|ef\nghi" "V c" "abc\n|\nghi" (linewise "def\n"),
    .inserts "abc\nd|ef\nghi" "V j c" "abc\n|" (linewise "def\nghi\n"),
    -- The case operators' one-key forms and the shift operators: the
    -- register is as it was, and the view leaves the visual state.
    .rests "foo |bar baz" "v e U" "foo |BAR baz" asItWas,
    .rests "foo |BAR baz" "v e u" "foo |bar baz" asItWas,
    .rests "foo |bAr baz" "v e ~" "foo |BaR baz" asItWas,
    .rests "ab\nc|d\nef" "V U" "ab\n|CD\nef" asItWas,
    .rests "ab\nc|d\nef" "V >" "ab\n    |cd\nef" asItWas,
    .rests "ab\n    c|d\n    ef" "V j <" "ab\n|cd\nef" asItWas,
    .rests "a|b\ncd\nef" "v j >" "    |ab\n    cd\nef" asItWas,
    .rests "foo ba|r" "v g e d" "f|o" (charwise "o bar"),
    .rests "a|bc  \ndef" "v g _ d" "a|  \ndef" (charwise "bc"),
    .rests "a|bc\n  def\nghi" "V + d" "|ghi" (linewise "abc\n  def\n"),
    .rests "|abcdefg" "v 5 | d" "|fg" (charwise "abcde"),
    .rests "a|b\ncd\n\nef" "v } d" "a|ef" (charwise "b\ncd\n\n"),
    .rests "a|b\ncd\n\nef" "V } d" "|ef" (linewise "ab\ncd\n\n"),
    .rests "|One two.  Three" "v ) d" "|hree" (charwise "One two.  T"),
    .rests "One two.  Th|ree" "v ( d" "One two.  |ee" (charwise "Thr"),
    .rests "|a\n{\nb" "v ] ] d" "|\nb" (charwise "a\n{"),
    .rests "|a\nb\n  c" "V L d" "|" (linewise "a\nb\n  c\n"),
    .rests "|a\nb\n  cd" "v L d" "|d" (charwise "a\nb\n  c"),
    .rests "a\nb\n|c" "V H y" "|a\nb\nc" (linewise "a\nb\nc\n"),
    .rests "a|bc\ndef" "v g j d" "a|f" (charwise "bc\nde")]

/-- The checks of evil's operators over a visual selection
(`Evil/Operators.lean`), by key, as `evilOperatorChecks` are. -/
def evilSelectionChecks : List Check :=
  [{  name :=
        "d, c and y on a v selection act on the inclusive range, and on a V selection on whole lines: the text, the cursor and the unnamed register are Vim's, and the view is left in normal state, or in insert state for c; U, u and ~ map the case of the selection, the cursor at its start, or at the first line's start for V, and > and < shift every row it touches, the cursor on the first row's first non-blank, the register left as it was"
      run := operatorRows selectionRows },
    { name :=
        "an operator's key leaves the visual state with one cursor: after it the selection is one range with both ends on the cursor, of normal state's shape, and a motion moves the cursor alone"
      run :=
        pure <|
          let normal := (vimDefaultReport "").shape
          let cursor (fixture typed : String) (head : Nat) : Bool :=
            (evilSelected fixture typed).map (fun (ranges, shape, _) => (ranges, shape)) ==
              some ([(head, head)], normal)
          cursor "foo |bar baz qux" "v w d" 4 && cursor "foo |bar baz qux" "v w y" 4 &&
            cursor "abc\nd|ef\nghi" "V j y" 4 &&
            cursor "abc\nd|ef\nghi" "V d" 4 &&
            cursor "foo |bar baz qux" "v w y w" 8 &&
            cursor "foo |bar baz qux" "v w c <Escape>" 3 &&
            cursor "foo |bar baz qux" "v w U" 4 &&
            cursor "abc\nd|ef\nghi" "V >" 8 &&
            cursor "abc\n    d|ef\nghi" "V <" 4 },
    { name :=
        "in a read-only buffer whose mode fills next-item and previous-item, as a listing's does, j runs the mode's command in normal state, while v j y and V j y yank from the cursor down a line, charwise and line-wise, and leave the view in normal state"
      run :=
        pure <|
          let fixture := "a\n    |let x = 1;\n    let y = 2;\n}\n"
          let normal := (vimDefaultReport "").shape
          let after (typed : String) : Option (String × Option Register × Option Shape) :=
            (roleListingDriver fixture 32).map fun driver =>
              let fed := evilFed driver typed
              (evilShown fed, fed.loop.state.register? Evil.unnamed,
                (evilSelection fed).map (·.shape))
          (after "j").map (·.1) == some "a\n    let x = 1;\n    let y = 2;\n|}\n" &&
            after "v j y" ==
              some
                ("a\n    |let x = 1;\n    let y = 2;\n}\n", charwise "let x = 1;\n    l",
                  some normal) &&
            after "V j y" ==
              some
                ("a\n|    let x = 1;\n    let y = 2;\n}\n",
                  linewise "    let x = 1;\n    let y = 2;\n", some normal) },
    { name :=
        "V j y from the row above a folded range yanks that row and every row the range covers, whole"
      run :=
        pure <|
          let fold : Foldable :=
            { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
          (foldedEvilDriver "ab0\n|ab1\nab2\nab3\nab4\nab5" #[fold]).map
              (fun driver => (evilFed driver "V j y").loop.state.register? Evil.unnamed) ==
            some (some { text := "ab1\nab2\nab3\nab4\n", linewise := true }) },
    { name :=
        "v j y from the row above a folded range yanks from the anchor through the end of the range's last row, v k y from the row below it from the range's first row to the anchor, and v j y with the anchor inside the range, past its first byte, from the range's first row"
      run :=
        pure <|
          let fold : Foldable :=
            { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
          let yanked (fixture typed : String) : Option (Option Register) :=
            (foldedEvilDriver fixture #[fold]).map
              (fun driver => (evilFed driver typed).loop.state.register? Evil.unnamed)
          yanked "ab0\na|b1\nab2\nab3\nab4\nab5" "v j y" == some (charwise "b1\nab2\nab3\nab4") &&
            yanked "ab0\nab1\nab2\nab3\nab4\na|b5" "v k y" == some (charwise "ab2\nab3\nab4\nab") &&
            yanked "ab0\nab1\nab2\na|b3\nab4\nab5" "v j y" == some (charwise "ab2\nab3\nab4\nab") },
    { name :=
        "a v selection that ends on the line break of the row above a folded range touches only that row: v y and v d from an empty row, and v $ y and v $ d, leave the range alone"
      run :=
        pure <|
          -- Rows 2 to 4 folded, below an empty row and below `ab1`.
          let belowEmpty : Foldable :=
            { start := 5, stop := 16, key := "f", text := "[2-4]", folded := true }
          let belowFull : Foldable :=
            { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
          let fed (fixture : String) (fold : Foldable) (typed : String) : Option EvilDriver :=
            (foldedEvilDriver fixture #[fold]).map (evilFed · typed)
          let register (driver : Option EvilDriver) : Option (Option Register) :=
            driver.map (·.loop.state.register? Evil.unnamed)
          let empty := "ab0\n|\nab2\nab3\nab4\nab5"
          let full := "ab0\n|ab1\nab2\nab3\nab4\nab5"
          register (fed empty belowEmpty "v y") == some (charwise "\n") &&
            (fed empty belowEmpty "v d").bind evilText == some "ab0\nab2\nab3\nab4\nab5" &&
            register (fed empty belowEmpty "v d") == some (charwise "\n") &&
            register (fed full belowFull "v $ y") == some (charwise "ab1\n") &&
            (fed full belowFull "v $ d").bind evilText == some "ab0\nab2\nab3\nab4\nab5" &&
            register (fed full belowFull "v $ d") == some (charwise "ab1\n") },
    { name :=
        "a count typed before the operator of a visual selection changes nothing: the selection is what is acted on, and v e 3 > shifts once, where Vim and evil shift three times"
      run :=
        operatorRows
          [.rests "foo |bar baz" "v w 3 d" "foo |az" (charwise "bar b"),
            .rests "abc\nd|ef\nghi" "V 2 y" "abc\n|def\nghi" (linewise "def\n"),
            .rests "|ab" "v e 3 >" "    |ab" asItWas] }]

/-- The mangled JSON text of the indent checks' repeats, with the cursor on
its second row. -/
def indentRepeatText : String :=
  "[\n|1,\n      2,\n 3,\n4,\n   5,\n6\n]"

/-- The checks of evil's `=` (`Evil.indent`, `Evil/Operators.lean`),
by key, on the models: in the indent checks' JSON language
(`indentDriver`), where the model's syntax tree answers the indents query,
and on the plain evil driver, whose buffer has no language. -/
def evilIndentChecks : List Check :=
  [{  name :=
        "g g = G over a mangled JSON text gives the two-space text, a blank row of blanks emptied, with the cursor on the first row's first non-blank; = G from a row whose indent changes leaves the cursor on that row's new first non-blank"
      run :=
        let mangled := "{\n\"a\": [\n      1,\n   \n {\n\"b\": null\n    }\n],\n\"c\": {}\n}"
        let pretty :=
          "{\n  \"a\": [\n    1,\n\n    {\n      \"b\": null\n    }\n  ],\n  \"c\": {}\n}"
        operatorRows
          [.indents (withBar mangled 25) "g g = G" (withBar pretty 0),
            .indents (withBar mangled 2) "= G" (withBar pretty 4)] },
    { name :=
        "= a f inside a nested object re-indents exactly that object's rows, and the rows outside it keep their indentation"
      run :=
        operatorRows
          [.indents "[\n{\n\"|x\": 1\n},\n2\n]" "= a f" "[\n  |{\n    \"x\": 1\n  },\n2\n]"] },
    { name :=
        "= = re-indents the cursor's row, a count that many rows, = j two rows, and V j = the selection's rows; a row already right is left, and nothing is put in the register"
      run :=
        operatorRows
          [.indents indentRepeatText "= =" "[\n  |1,\n      2,\n 3,\n4,\n   5,\n6\n]",
            .indents indentRepeatText "3 = =" "[\n  |1,\n  2,\n  3,\n4,\n   5,\n6\n]",
            .indents indentRepeatText "= j" "[\n  |1,\n  2,\n 3,\n4,\n   5,\n6\n]",
            .indents indentRepeatText "V j =" "[\n  |1,\n  2,\n 3,\n4,\n   5,\n6\n]",
            .indents "[\n  |1\n]" "= =" "[\n  |1\n]", .indents "|[\n  1\n]" "= j" "|[\n  1\n]"] },
    { name :=
        "one = is one step of the history: u gives back the mangled text and the cursor from before"
      run :=
        pure <|
          match indentDriver indentRepeatText with
          | none => false
          | some driver =>
            let indented := evilFed driver "= j"
            let nodes (driver : EvilDriver) := (evilHistory driver).map (·.1)
            evilShown indented == "[\n  |1,\n  2,\n 3,\n4,\n   5,\n6\n]" &&
              nodes indented == (nodes driver).map (· + 1) &&
              evilShown (evilFed indented "u") == indentRepeatText },
    { name :=
        ". repeats = over another range: = = then j . re-indents the next row, = j then j j j . the two rows from there, and a count before . replaces the count"
      run :=
        operatorRows
          [.indents indentRepeatText "= = j ." "[\n  1,\n  |2,\n 3,\n4,\n   5,\n6\n]",
            .indents indentRepeatText "= j j j j ." "[\n  1,\n  2,\n 3,\n  |4,\n  5,\n6\n]",
            .indents indentRepeatText "2 = = j j ." "[\n  1,\n  2,\n  |3,\n  4,\n   5,\n6\n]",
            .indents indentRepeatText "2 = = j j 3 ." "[\n  1,\n  2,\n  |3,\n  4,\n  5,\n6\n]"] },
    { name := "= over a visual selection re-indents it and is not repeated by ."
      run :=
        pure <|
          match indentDriver indentRepeatText with
          | none => false
          | some driver =>
            let indented := evilFed driver "V j ="
            let repeated := evilFed indented "j j ."
            evilText repeated == some "[\n  1,\n  2,\n 3,\n4,\n   5,\n6\n]" &&
              repeated.loop.state.echo.endsWith (Evil.notRepeated Evil.overSelection) },
    { name :=
        "in a buffer with no language = = , = j and g g = G leave the text and the cursor and say there is no syntax tree; the give-up is not the last change, so . after it repeats the change before it"
      run :=
        pure <|
          let fixture := "    a|b\n  cd"
          let reason := Evil.cannotIndent .notAttached
          evilGaveUp (evilEdited fixture "= =") fixture reason &&
            evilGaveUp (evilEdited fixture "= j") fixture reason &&
            evilGaveUp (evilEdited fixture "g g = G") "    |ab\n  cd" reason &&
            (evilDriver fixture).bind (fun driver => evilText (evilFed driver "x = = .")) ==
              some "    \n  cd" },
    { name :=
        "while the tree of the text's last edit is not delivered, = = and g g = G leave the text and the cursor and say the tree is not parsed yet, where the tree would re-indent the rows; the give-up is not the last change, so . after it repeats the change before it"
      run :=
        pure <|
          let fixture := "[\n   |1,\n 2\n]"
          let reason := Evil.cannotIndent .notParsed
          (indentEdited fixture "= =").map (·.shown) == some "[\n  |1,\n 2\n]" &&
            evilGaveUp (undeliveredEdited fixture "= =") fixture reason &&
            evilGaveUp (undeliveredEdited fixture "g g = G") "|[\n   1,\n 2\n]" reason &&
            (undeliveredDriver "[\n   |12\n]").bind
                (fun driver => evilText (evilFed driver "x = = .")) ==
              some "[\n   \n]" },
    { name :=
        "while the tree of the text's last edit is not delivered, A RET, o and O start the new row at the cursor row's own leading whitespace, Vim's autoindent, where the tree would give its level, and . replays a RET so"
      run :=
        pure <|
          (indentEdited "[\n   |1\n]" "o").map (·.shown) == some "[\n   1\n  |\n]" &&
            (undeliveredEdited "[\n   |1\n]" "A RET").map (·.shown) == some "[\n   1\n   |\n]" &&
            (undeliveredEdited "[\n   |1\n]" "o").map (·.shown) == some "[\n   1\n   |\n]" &&
            (undeliveredEdited "[\n   |1\n]" "O").map (·.shown) == some "[\n   |\n   1\n]" &&
            (undeliveredDriver "[\n   |1,\n 2\n]").bind
                (fun driver => evilText (evilFed driver "A RET <Escape> j .")) ==
              some "[\n   1,\n   \n 2\n \n]" },
    { name :=
        "in a buffer whose language's tree keeps no indents query = = leaves the text and says so"
      run :=
        pure <|
          let fixture := "[\n|1\n]"
          evilGaveUp
            (indentEdited fixture "= ="
              { modelJsonIndented with
                syntaxTree :=
                  { grammar := "json", highlights := some SyntaxTreeModel.highlights } })
            fixture (Evil.cannotIndent .noQuery) },
    { name :=
        "a config entry of the buffer's language that indents by a tab wins over the compiled one: = = indents with tabs"
      run :=
        pure
          ((indentEdited "[\n[\n|1\n]\n]" "= =" (config :=
                  #[{ modelJsonIndented with indentUnit := some .tab }])).map
              (·.shown) ==
            some "[\n[\n\t\t|1\n]\n]") },
    { name :=
        "RET after an opening bracket starts the new line one level deeper than its row; o inside an object and O on its closing row start at the object's level"
      run :=
        operatorRows
          [{
              OperatorRow.indents "{\n  \"a\": |[\n  ]\n}" "A RET"
                "{\n  \"a\": [\n    |\n  ]\n}" with
              insert := true },
            { OperatorRow.indents "{\n  |\"a\": 1\n}" "o" "{\n  \"a\": 1\n  |\n}" with
              insert := true },
            { OperatorRow.indents "{\n  \"a\": 1\n|}" "O" "{\n  \"a\": 1\n  |\n}" with
              insert := true },
            { OperatorRow.indents "{\n  \"a\": [\n|  ]\n}" "O" "{\n  \"a\": [\n    |\n  ]\n}" with
              insert := true }] },
    { name :=
        "RET before a closing bracket leads the new row out at the bracket's level; RET between blanks replaces the blanks on both sides, so the row left keeps none and the rest starts at its level; RET RET leaves the first new row empty"
      run :=
        operatorRows
          [{ OperatorRow.indents "{\n  \"a\": [|]\n}" "i RET" "{\n  \"a\": [\n  |]\n}" with
              insert := true },
            { OperatorRow.indents "[\n  1,   |   2\n]" "i RET" "[\n  1,\n  |2\n]" with
              insert := true },
            { OperatorRow.indents "[\n  |1\n]" "a RET RET" "[\n  1\n\n  |\n]" with
              insert := true }] },
    { name :=
        ". replays an insert session's RET with its new line indented, and o replayed indents itself"
      run :=
        pure <|
          (indentDriver "[\n  |1,\n  2\n]").bind
                (fun driver => evilText (evilFed driver "o RET <Escape> j .")) ==
              some "[\n  1,\n\n  \n  2\n\n  \n]" &&
            (indentDriver "[\n  |1,\n  2\n]").bind
                (fun driver => evilText (evilFed driver "A RET <Escape> j .")) ==
              some "[\n  1,\n  \n  2\n  \n]" },
    { name := "a config entry's tab unit indents new lines with tabs"
      run :=
        pure
          ((indentEdited "[\n[\n|1\n]\n]" "o" (config :=
                  #[{ modelJsonIndented with indentUnit := some .tab }])).map
              (·.shown) ==
            some "[\n[\n1\n\t\t|\n]\n]") },
    { name :=
        "in a buffer with no language, and in one whose tree keeps no indents query, A RET, o and O insert the bare line break, copying no indent"
      run :=
        pure <|
          let noQuery :=
            { modelJsonIndented with
              syntaxTree := { grammar := "json", highlights := some SyntaxTreeModel.highlights } }
          (evilEdited "    a|b" "A RET").map (·.shown) == some "    ab\n|" &&
            (evilEdited "    a|b" "o").map (·.shown) == some "    ab\n|" &&
            (evilEdited "    a|b" "O").map (·.shown) == some "|\n    ab" &&
            (indentEdited "[\n  |1\n]" "A RET" noQuery).map (·.shown) == some "[\n  1\n|\n]" &&
            (indentEdited "[\n  |1\n]" "o" noQuery).map (·.shown) == some "[\n  1\n|\n]" &&
            (indentEdited "[\n  |1\n]" "O" noQuery).map (·.shown) == some "[\n|\n  1\n]" }]

/-- The checks of evil's `J` and `gJ` (`Evil.join`, `Evil.joinRaw` and
`Evil.joinSeparator`, `Evil/Operators.lean`), by key, on the plain evil
driver, and of the rule for the white space at a join. -/
def evilJoinChecks : List Check :=
  [{  name :=
        "J joins the cursor's line with the next: the next line's indent goes and one space is put between, none when the line ends in a blank, the next line starts with ) or is empty or blank-only, or the line is empty; the cursor is at the join; a register named before it is ignored"
      run :=
        operatorRows
          [.rests "a|b\n  cd" "J" "ab| cd" asItWas, .rests "|a\n\tb" "J" "a| b" asItWas,
            .rests "|a  \nb" "J" "a  |b" asItWas, .rests "|f(\n  )" "J" "f(|)" asItWas,
            .rests "|ab\n\ncd" "J" "a|b\ncd" asItWas, .rests "|ab\n   \ncd" "J" "a|b\ncd" asItWas,
            .rests "|\nab" "J" "|ab" asItWas, .rests "a|b\ncd" "\" + J" "ab| cd" asItWas] },
    { name := "g J joins lines adding and removing no white space, with a count as J's"
      run :=
        operatorRows
          [.rests "a|b\n  cd" "g J" "ab|  cd" asItWas, .rests "|a  \nb" "g J" "a  |b" asItWas,
            .rests "|ab\n\ncd" "g J" "a|b\ncd" asItWas,
            .rests "|a\n b\n c" "3 g J" "a b| c" asItWas] },
    { name :=
        "3 J joins three lines into one and 2 J two, as J does; the space rule reads the line joined so far; a count past the text stops at the last line"
      run :=
        operatorRows
          [.rests "|a\nb\nc\nd" "3 J" "a b| c\nd" asItWas,
            .rests "|a\nb\nc" "2 J" "a| b\nc" asItWas, .rests "|a\n\nb" "3 J" "a| b" asItWas,
            .rests "a\n|b\nc" "5 J" "a\nb| c" asItWas] },
    { name :=
        "J and g J on the last line, in a one-line text and in the empty text give up and leave the text unchanged"
      run :=
        operatorRows
          [.givesUp "a\n|b" "J", .givesUp "|ab" "J", .givesUp "a\n|b\n" "J", .givesUp "|" "J",
            .givesUp "a\n|b" "2 J", .givesUp "a\n|b" "g J"] },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, J and g J take the whole line break"
      run :=
        pure <|
          ((evilCrlfDriver "a\r\n  b" 0).map fun driver => evilShown (evilFed driver "J")) ==
              some "a| b" &&
            ((evilCrlfDriver "a\r\n  b" 0).map fun driver => evilShown (evilFed driver "g J")) ==
              some "a|  b" },
    { name :=
        "the white space at a join is one space, and none after an empty line or a blank, before an empty rest or before )"
      run :=
        pure <|
          Evil.joinSeparator (some 'a') "b" == " " && Evil.joinSeparator none "b" == "" &&
            Evil.joinSeparator (some ' ') "b" == "" &&
            Evil.joinSeparator (some '\t') "b" == "" &&
            Evil.joinSeparator (some 'a') "" == "" &&
            Evil.joinSeparator (some 'a') ")x" == "" },
    { name := "every operator a default key binds composed in normal state is in evil's operators"
      run :=
        pure <|
          Vim.Default.normalCommands.all fun (_, bound) =>
            match bound with
            | .composed operator _ => Evil.operators.any (·.name == operator.name)
            | _ => true }]

/-- The keys `typed` pressed from `contents` with the cursor at the byte
offset `head`, in a buffer whose lines end in a carriage return and line
feed: the text they leave. -/
def crlfEdited (contents : String) (head : Nat) (typed : String) : Option String :=
  (evilCrlfDriver contents head).bind fun driver => evilText (evilFed driver typed)

/-- The keys `typed` pressed from `contents` with the cursor at the byte
offset `head`, in a buffer whose lines end in a carriage return and line
feed: what the window shows after them, the text with a bar at the
cursor. -/
def crlfShown (contents : String) (head : Nat) (typed : String) : Option String :=
  (evilCrlfDriver contents head).map fun driver => evilShown (evilFed driver typed)

/-- Whether typing `typed` over `fixture` on the plain evil driver leaves the
buffer's history and modified flag exactly as they were: no node more,
nothing pending and the buffer not modified, the text shown as `fixture`. -/
def leavesHistory (fixture typed : String) : Bool :=
  match evilDriver fixture with
  | none => false
  | some driver =>
    let typedOver := evilFed driver typed
    let seen (driver : EvilDriver) : Option (Nat × Bool × Bool) :=
      (driver.loop.state.buffer? ⟨0⟩).map fun buffer =>
        (buffer.history.nodes.size, buffer.history.pending, buffer.isModified)
    evilShown typedOver == fixture && seen typedOver == seen driver &&
      (seen typedOver).map (·.2) == some (false, false)

/-- The checks of evil's case operators, `gU`, `gu` and `g~`
(`Evil.upcaseOperator`, `Evil.downcaseOperator` and
`Evil.invertCaseOperator`, `Evil/Operators.lean`), by key, on the plain evil
driver. Over a visual selection they are `evilSelectionChecks`'. -/
def evilCaseChecks : List Check :=
  [{  name :=
        "g U i w upper-cases the word under the cursor, g u i w lower-cases it and g ~ i w toggles it, the cursor going to the word's start and the register left as it was"
      run :=
        operatorRows
          [.rests "foo b|Ar baz" "g U i w" "foo |BAR baz" asItWas,
            .rests "foo b|Ar baz" "g u i w" "foo |bar baz" asItWas,
            .rests "foo b|Ar baz" "g ~ i w" "foo |BaR baz" asItWas] },
    { name :=
        "the case operators over a motion map what the motion takes: g U w up to the next word, g u $ to the line's end, g U j the two lines whole with the cursor at the first's start"
      run :=
        operatorRows
          [.rests "foo |bar baz" "g U w" "foo |BAR baz" asItWas,
            .rests "AB |CD EF" "g u $" "AB |cd ef" asItWas,
            .rests "a|b\ncd\nef" "g U j" "|AB\nCD\nef" asItWas] },
    { name :=
        "g U U, g u u and g ~ ~ map the cursor's line whole and leave the others, the cursor going to its start; g U g U, g u g u and g ~ g ~ do the same; with a count they map that many lines"
      run :=
        operatorRows
          [.rests "ab\nc|d e\nfg" "g U U" "ab\n|CD E\nfg" asItWas,
            .rests "AB\nC|D E\nFG" "g u u" "AB\n|cd e\nFG" asItWas,
            .rests "ab\nc|D e\nfg" "g ~ ~" "ab\n|Cd E\nfg" asItWas,
            .rests "ab\nc|d e\nfg" "g U g U" "ab\n|CD E\nfg" asItWas,
            .rests "AB\nC|D E\nFG" "g u g u" "AB\n|cd e\nFG" asItWas,
            .rests "ab\nc|D e\nfg" "g ~ g ~" "ab\n|Cd E\nfg" asItWas,
            .rests "a|b\ncd\nef" "2 g U U" "|AB\nCD\nef" asItWas,
            .rests "a|B\ncD\nef" "2 g ~ ~" "|Ab\nCd\nef" asItWas] },
    { name :=
        "a register named before a case operator is ignored; a letter outside ASCII is left as it is; in the empty text g U U changes nothing; on the last line 2 g U U gives up"
      run :=
        operatorRows
          [.rests "foo b|ar" "\" + g U i w" "foo |BAR" asItWas,
            .rests "|aéb" "g U $" "|AéB" asItWas, .rests "|" "g U U" "|" asItWas,
            .givesUp "a\n|b" "2 g U U"] },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, g U j and g U U keep each line break whole"
      run :=
        pure <|
          crlfEdited "ab\r\ncd\r\nef" 0 "g U j" == some "AB\r\nCD\r\nef" &&
            crlfEdited "ab\r\ncd" 0 "g U U" == some "AB\r\ncd" },
    { name :=
        "a case operator that changes no text is no step of the history: g U i w on a word already upper case and g U U in the empty text leave the tree with no node more, nothing pending and the buffer not modified, and a u after a no-op g U i w undoes the g U i w before it"
      run :=
        pure <|
          leavesHistory "foo |BAR" "g U i w" && leavesHistory "|" "g U U" &&
            (evilDriver "foo |bar").any fun driver =>
              let again := evilFed driver "g U i w g U i w"
              evilShown again == "foo |BAR" && evilText (evilFed again "u") == some "foo bar" }]

/-- The checks of evil's shift operators, `>` and `<` (`Evil.shiftRight`,
`Evil.shiftLeft` and `Evil.shiftedIndent`, `Evil/Operators.lean`), by key,
on the plain evil driver, whose buffer has no language and so the unit of
four spaces, and on the indent checks' driver with a tab unit; and of the
pure rule for a row's new indent. Over a visual selection they are
`evilSelectionChecks`'. -/
def evilShiftChecks : List Check :=
  [{  name :=
        "> > indents the cursor's line by one unit and < < removes one, the cursor going to its first non-blank; the other lines are left"
      run :=
        operatorRows
          [.rests "a\n|bc\nd" "> >" "a\n    |bc\nd" asItWas,
            .rests "a\n    b|c\nd" "< <" "a\n|bc\nd" asItWas] },
    { name :=
        "3 > > indents three lines and 3 < < takes one unit from three; over an empty and a blank-only line the empty line stays empty and the blank-only line is emptied"
      run :=
        operatorRows
          [.rests "|a\nb\nc\nd" "3 > >" "    |a\n    b\n    c\nd" asItWas,
            .rests "|a\n\n  \nb" "3 > >" "    |a\n\n\nb" asItWas,
            .rests "    |a\n    b\n    c\n    d" "3 < <" "|a\nb\nc\n    d" asItWas] },
    { name :=
        "an indent is rounded to the unit, as evil's shift-round has it: < < on two spaces leaves none and on six leaves four, > > on two gives four; < < on a line with no indent changes nothing; < < on a tab, eight columns, leaves one unit of spaces"
      run :=
        operatorRows
          [.rests "  |b" "< <" "|b" asItWas, .rests "      |b" "< <" "    |b" asItWas,
            .rests "  |b" "> >" "    |b" asItWas, .rests "|b" "< <" "|b" asItWas,
            .rests "\t|b" "< <" "    |b" asItWas] },
    { name :=
        "the shift operators over motions and text objects shift every row they touch: > j two lines, > G to the last, < 2 j three, > i { the lines inside a block and > a { the block's lines with its brackets'"
      run :=
        operatorRows
          [.rests "|a\nb\nc" "> j" "    |a\n    b\nc" asItWas,
            .rests "a\n|b\nc" "> G" "a\n    |b\n    c" asItWas,
            .rests "    |a\n    b\n    c\nd" "< 2 j" "|a\nb\nc\nd" asItWas,
            .rests "if x {\n    a|b\n}\n" "> i {" "if x {\n        |ab\n}\n" asItWas,
            .rests "if x {\n    a|b\n}\n" "> a {" "    |if x {\n        ab\n    }\n" asItWas] },
    { name :=
        "a register named before a shift operator is ignored; 2 > > and 2 < < on the last line give up; in the empty text > > changes nothing"
      run :=
        operatorRows
          [.rests "|ab" "\" + > >" "    |ab" asItWas, .givesUp "a\n|b" "2 > >",
            .givesUp "a\n|b\n" "2 < <", .rests "|" "> >" "|" asItWas] },
    { name :=
        "a shift operator that changes no text is no step of the history: < < on a line with no indent and > > in the empty text leave the tree with no node more, nothing pending and the buffer not modified, and a u after a no-op < < undoes the change before it"
      run :=
        pure <|
          leavesHistory "|b" "< <" && leavesHistory "|" "> >" &&
            (evilDriver "|ab").any fun driver =>
              let deleted := evilFed driver "x < <"
              evilShown deleted == "|b" && evilText (evilFed deleted "u") == some "ab" },
    { name := "with a tab unit > > indents by one tab and < < removes one"
      run :=
        let tabbed := #[{ modelJsonIndented with indentUnit := some .tab }]
        pure <|
          (indentEdited "[\n|1\n]" "> >" (config := tabbed)).map (·.shown) == some "[\n\t|1\n]" &&
            (indentEdited "[\n\t\t|1\n]" "< <" (config := tabbed)).map (·.shown) ==
              some "[\n\t|1\n]" },
    { name :=
        "a row's new indent is its width in columns, a tab to the next multiple of eight, rounded to the unit and moved one unit, written in the unit"
      run :=
        pure <|
          Evil.shiftedIndent (.spaces 4) 8 "" true == "    " &&
            Evil.shiftedIndent (.spaces 4) 8 "" false == "" &&
            Evil.shiftedIndent (.spaces 4) 8 "  " true == "    " &&
            Evil.shiftedIndent (.spaces 4) 8 "  " false == "" &&
            Evil.shiftedIndent (.spaces 4) 8 "      " false == "    " &&
            Evil.shiftedIndent (.spaces 2) 8 "\t" true == "          " &&
            Evil.shiftedIndent .tab 8 "  \t" true == "\t\t" &&
            Evil.shiftedIndent .tab 8 "\t  " false == "\t" &&
            Evil.shiftedIndent .tab 8 "    " true == "\t" },
    { name :=
        "a row's new indent counts a tab at the buffer's tab width: at 4 a tab is four columns, so one more level of two spaces after a tab is six spaces, and a tab unit is a level of four columns"
      run :=
        pure <|
          Evil.shiftedIndent (.spaces 2) 4 "\t" true == "      " &&
            Evil.shiftedIndent .tab 4 "    " true == "\t\t" &&
            Evil.shiftedIndent .tab 4 "  " false == "" &&
            Evil.shiftedIndent .tab 4 "  " true == "\t" &&
            Evil.shiftedIndent .tab 4 "\t  " true == "\t\t" },
    { name :=
        "> > reads the buffer's tab width: with a unit of two spaces and a tab width of 4 a leading tab is four columns, so the row's new indent is six spaces"
      run :=
        let widened := #[{ modelJsonIndented with tabWidth := some 4 }]
        pure <|
          (indentEdited "[\n\t|1\n]" "> >" (config := widened)).map (·.shown) ==
            some "[\n      |1\n]" }]

/-- The three lines of the format checks' paragraph, about 240 characters,
each wider than the text width or close to it. -/
def longParagraph : List String :=
  ["alpha bravo charlie delta echo foxtrot golf hotel india juliett kilo lima mike november oscar",
    "papa quebec romeo sierra tango uniform victor whiskey xray yankee zulu alpha bravo charlie",
    "delta echo foxtrot golf hotel india juliett kilo lima mike"]

/-- The paragraph of `longParagraph` filled at 79, written out by hand: its
words in order, packed one space apart, no line wider than 79. -/
def filledParagraph : List String :=
  ["alpha bravo charlie delta echo foxtrot golf hotel india juliett kilo lima mike",
    "november oscar papa quebec romeo sierra tango uniform victor whiskey xray",
    "yankee zulu alpha bravo charlie delta echo foxtrot golf hotel india juliett", "kilo lima mike"]

/-- The format checks' text: a line, the paragraph, an empty line and a
last line, with the cursor at the paragraph's first character. -/
def formatText : String :=
  "top\n|" ++ "\n".intercalate longParagraph ++ "\n\nend\n"

/-- `formatText` once `gq` has refilled its paragraph, written out by hand:
the cursor on the first non-blank of the last row the refilled lines
take. -/
def formattedText : String :=
  "top\n" ++ "\n".intercalate (filledParagraph.take 3) ++ "\n|kilo lima mike\n\nend\n"

/-- `formatText` once `gw` has refilled its paragraph: the cursor where it
was, on the paragraph's first character. -/
def formattedKeptText : String :=
  "top\n|" ++ "\n".intercalate filledParagraph ++ "\n\nend\n"

/-- What `g q q` leaves of `fixture` on `fillDriver` with `columns`. -/
def filledWith (columns : Option Nat) (fixture : String) : Option String :=
  (fillDriver fixture columns).map fun driver => evilShown (evilFed driver "g q q")

/-- The format checks' paragraph with a blank row before it as well as
after it, so that `a p` takes the paragraph's rows and the blank row after
them and leaves the line above alone: the cursor at the paragraph's first
character. -/
def paragraphFormatText : String :=
  "top\n\n|" ++ "\n".intercalate longParagraph ++ "\n\nend\n"

/-- The checks of evil's format operators, `gq` and `gw` (`Evil.format`,
`Evil.formatKeep`, `Evil/Operators.lean`), by key, on the plain evil driver
and, for the text width config gives, on `fillDriver`. A paragraph is taken
by the paragraph object, `a p`, and also as a run of whole rows, by `2 j`, a
doubled form with a count and `V j j`. -/
def evilFormatChecks : List Check :=
  [{  name :=
        "criterion 1: g q 2 j refills a paragraph of three long lines to lines no wider than the text width, 79, its words in the same order, the rows outside it untouched and the cursor on the first non-blank of the last refilled row; V j j g q, 3 g q q and 3 g q g q do the same; and g q over the refilled rows changes nothing"
      run := do
        let rows ←
          operatorRows
              [.rests formatText "g q 2 j" formattedText asItWas,
                .rests formatText "V j j g q" formattedText asItWas,
                .rests formatText "3 g q q" formattedText asItWas,
                .rests formatText "3 g q g q" formattedText asItWas]
        let again :=
          (evilDriver formatText).any fun driver =>
            let once := evilFed driver "g q 2 j"
            evilText (evilFed once "g g j g q 3 j") == evilText once
        pure
            (rows && again && filledParagraph.all (·.length ≤ 79) &&
              filledParagraph.flatMap (·.splitOn " ") == longParagraph.flatMap (·.splitOn " ")) },
    { name :=
        "criterion 2: g w 2 j refills the paragraph as g q 2 j does and leaves the cursor on the cell it started on; from a character in the middle of the paragraph's second line g w k leaves it on that same character in the new text; 3 g w g w does as g w 2 j, and V j j g w leaves the cursor on the character the selection's head was on"
      run :=
        operatorRows
          [.rests formatText "g w 2 j" formattedKeptText asItWas,
            .rests formatText "3 g w g w" formattedKeptText asItWas,
            .rests formatText "V j j g w"
              ("top\n" ++ "\n".intercalate (filledParagraph.take 2) ++
                "\nyankee zulu alpha bravo charlie |delta echo foxtrot golf hotel india juliett\nkilo lima mike\n\nend\n")
              asItWas,
            .rests
              ("top\n" ++ longParagraph.headD "" ++
                "\npapa quebec romeo sierra tango uniform victor |whiskey xray yankee zulu alpha bravo charlie\n" ++
                longParagraph.getD 2 "" ++
                "\n\nend\n")
              "g w k"
              ("top\n" ++ filledParagraph.headD "" ++
                "\nnovember oscar papa quebec romeo sierra tango uniform victor |whiskey xray\nyankee zulu alpha bravo charlie\n" ++
                longParagraph.getD 2 "" ++
                "\n\nend\n")
              asItWas] },
    { name :=
        "criterion 1 over ap: g q a p refills the paragraph the cursor is in, its words in the same order, keeps the blank row after it that the object takes, leaves the line above the blank row before it untouched, and leaves the cursor on that blank row, the last row the refilled rows take"
      run :=
        operatorRows
          [.rests paragraphFormatText "g q a p"
              ("top\n\n" ++ "\n".intercalate filledParagraph ++ "\n|\nend\n") asItWas] },
    { name :=
        "criterion 2 over ap: g w a p refills the paragraph as g q a p does and leaves the cursor on the cell it started on, the paragraph's first character"
      run :=
        operatorRows
          [.rests paragraphFormatText "g w a p"
              ("top\n\n|" ++ "\n".intercalate filledParagraph ++ "\n\nend\n") asItWas] },
    { name :=
        "recorded departure: g w w is not gww, since w is the word motion while an operator waits: it is g w over the word motion, which refills the one row the word is on"
      run :=
        operatorRows
          [.rests formatText "g w w"
              ("top\n|" ++ filledParagraph.headD "" ++ "\nnovember oscar\n" ++
                "\n".intercalate (longParagraph.drop 1) ++
                "\n\nend\n")
              asItWas] },
    { name :=
        "the text width is evil-api's setting: g q q refills at 20 where config gave 20, at 79 where it gave nothing, and at 79 where it gave 0"
      run :=
        let line := "alpha bravo charlie delta echo foxtrot golf hotel"
        let long := longParagraph.headD ""
        let atDefault := some ((filledParagraph.headD "") ++ "\n|november oscar")
        pure
          (filledWith (some 20) ("|" ++ line) ==
              some "alpha bravo charlie\ndelta echo foxtrot\n|golf hotel" &&
            filledWith none ("|" ++ long) == atDefault &&
            filledWith (some 0) ("|" ++ long) == atDefault &&
            filledWith none ("|" ++ line) == some ("|" ++ line)) },
    { name :=
        "g q a p reads the buffer's tab width: a paragraph indented by a tab, 77 characters after it, fills one line of 79 columns under a language whose tab is two columns wide, and breaks before lima under one whose tab is eight"
      run :=
        let words := "alpha bravo charlie delta echo foxtrot golf hotel india juliett kilo"
        let fixture := "|\t" ++ words ++ "\nlima zed\n"
        let filled (tabWidth : Nat) :=
          (indentEdited fixture "g q a p" { modelJsonIndented with tabWidth := some tabWidth }).map
            (·.shown)
        pure <|
          filled 2 == some ("\t|" ++ words ++ " lima zed\n") &&
            filled 8 == some ("\t" ++ words ++ "\n\t|lima zed\n") },
    { name :=
        "g q j joins two short lines into one; a last line with no line feed keeps none; in the empty text g q q changes nothing; a register named before g q is ignored; on the last line 2 g q q gives up"
      run :=
        operatorRows
          [.rests "|ab\ncd\nef\n" "g q j" "|ab cd\nef\n" asItWas,
            .rests "|ab\ncd" "g q j" "|ab cd" asItWas, .rests "|" "g q q" "|" asItWas,
            .rests "|a\nb" "\" + g q j" "|a b" asItWas, .givesUp "a\n|b" "2 g q q"] },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, g q j joins two lines and keeps the line break after them whole"
      run := pure (crlfEdited "ab\r\ncd\r\nef" 0 "g q j" == some "ab cd\r\nef") },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, g w k from the second of two short lines leaves the cursor on the character it was on, and g q 2 j over three lines refilled into two leaves it on the first non-blank of the second"
      run :=
        pure
          (crlfShown "ab\r\ncd\r\nef" 4 "g w k" == some "ab |cd\r\nef" &&
            crlfShown
                "alpha bravo charlie delta echo\r\nfoxtrot golf hotel india juliet\r\nkilo lima mike november oscar\r\nend"
                0 "g q 2 j" ==
              some
                "alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima mike\r\n|november oscar\r\nend") },
    { name :=
        "g w leaves a cursor on a blank row where it was, as evil-fill's save-excursion does with text the fill does not change: on an empty row before two paragraphs that g w 5 j refills, on a row of blanks after a paragraph that g w 2 k refills, in a CRLF buffer too, and on rows of blanks that g w j leaves as they are"
      run := do
        let rows ←
          operatorRows
              [.rests "|\nab\ncd\n\nef\ngh" "g w 5 j" "|\nab cd\n\nef gh" asItWas,
                .rests "ab\ncd\n  |  \nef" "g w 2 k" "ab cd\n  |  \nef" asItWas,
                .rests "  |  \n    \nx" "g w j" "  |  \n    \nx" asItWas]
        pure (rows && crlfShown "ab\r\ncd\r\n  \r\nef" 8 "g w 2 k" == some "ab cd\r\n|  \r\nef") },
    { name :=
        "g w leaves a cursor on a blank of a row with words on that row, as evil-fill's save-excursion keeps point by the text the fill does not change: on trailing blanks the fill deletes, on the last character before them; on a space between words the fill keeps, or on blanks it turns into the space between two words, on that space; on the indent of a paragraph's first row, which the fill keeps, where it was"
      run :=
        operatorRows
          [.rests "ab|  \n\n\nx" "g w 2 j" "a|b\n\n\nx" asItWas,
            .rests "ab| cd\nef" "g w j" "ab| cd ef" asItWas,
            .rests "ab| \ncd" "g w j" "ab| cd" asItWas, .rests "ab\n|  cd" "g w k" "ab| cd" asItWas,
            .rests "  |  ab\ncd" "g w j" "  |  ab cd" asItWas] },
    { name :=
        "g w leaves a cursor in the indent of a later paragraph's first row where it was, on that row, after a paragraph before it is refilled into fewer rows: by key, on spaces and on a tab, and by keptHead on the row after a blank row with the paragraph refilled too; and each other head position lands as the module docs say: in the indent of a paragraph's non-first row, which the fill removes, on the space after the word before it or on that word's last character when it ends its line; on a blank row between two refilled paragraphs, on the same column of that blank row; on trailing blanks of a later paragraph's row, on the last character before them; between words of a later paragraph, on the space the fill keeps; on a row's line break after a word, on the space the join leaves"
      run := do
        let rows ←
          operatorRows
              [.rests "ab\ncd\n\n  |  ef" "g w 3 k" "ab cd\n\n  |  ef" asItWas,
                .rests "ab\ncd\n\n|\tef" "g w 3 k" "ab cd\n\n|\tef" asItWas,
                .rests "ab\n\ncd\n  |  ef" "g w 3 k" "ab\n\ncd| ef" asItWas,
                .rests "ab\ncd\n\nef|  \ngh" "g w 3 k" "ab cd\n\ne|f\ngh" asItWas,
                .rests "ab\ncd\n\nef |  gh" "g w 3 k" "ab cd\n\nef| gh" asItWas,
                .rests "ab|\ncd" "g w j" "ab| cd" asItWas]
        pure
            (rows && Evil.keptHead 6 0 "ab\n\n    cd\nef" "ab\n\n    cd ef" == 6 &&
              Evil.fill 8 5 ["abc", "  de", "f"] == ["abc", "de f"] &&
              Evil.keptHead 5 0 "abc\n  de\nf" "abc\nde f" == 2 &&
              Evil.keptHead 8 0 "ab\ncd\n  \nef\ngh" "ab cd\n  \nef gh" == 8) },
    { name :=
        "with mixed line endings each row ends at its own line break, a line feed with or without a carriage return before it: in a buffer that is mostly line feeds, g q 2 j over a paragraph, a CRLF blank row and a paragraph keeps the blank row between them and changes nothing, and g q 4 j and g w 4 k refill the two paragraphs, the refilled rows joined by the buffer's line ending; in a buffer that is mostly CRLF, g q 2 j and g w 2 k over a line feed row refill three rows into one"
      run := do
        let rows ←
          operatorRows
              [.rests "|aaa\r\n\r\nbbb\nccc" "g q 2 j" "aaa\r\n\r\n|bbb\nccc" asItWas,
                .rests "|aa\r\nbb\r\n\r\ncc\ndd\nx" "g q 4 j" "aa bb\n\n|cc dd\nx" asItWas,
                .rests "aa\r\nbb\r\n\r\ncc\nd|d\nx" "g w 4 k" "aa bb\n\ncc d|d\nx" asItWas]
        pure
            (rows && crlfShown "aa\r\nbb\ncc\r\nx" 0 "g q 2 j" == some "|aa bb cc\r\nx" &&
              crlfShown "aa\r\nbb\ncc\r\nx" 7 "g w 2 k" == some "aa bb |cc\r\nx") },
    { name :=
        "a format operator that changes no text is no step of the history: g q q on a short line and g q q in the empty text leave the tree with no node more, nothing pending and the buffer not modified"
      run := pure (leavesHistory "|ab cd" "g q q" && leavesHistory "|" "g q q") }]

/-- The filter checks' text: six lines, the fourth to the sixth `c`, `a`
and `b`, with the cursor at the fourth's start. -/
def filterText : String :=
  "x\ny\nz\n|c\na\nb"

/-- What the keys `typed`, pressed from `fixture` on the driver with the
kit's ex line and the fake shell (`exHanded`), leave: what the window
shows, the open prompt's label and text, and the echo area. -/
def filterSeen (fixture typed : String) :
    Option (String × Option String × Option String × String) :=
  (evilDriver fixture exHanded).map fun driver =>
    let after := evilFed driver typed
    (evilShown after, after.loop.state.prompt.map (·.label), evilMinibufferText after,
      after.loop.state.echo)

/-- The text the ex line's prompt holds after the keys `typed`, pressed
from `fixture` on `exHanded`; `none` when no prompt is open. -/
def filterPrompt (fixture typed : String) : Option String :=
  (filterSeen fixture typed).bind (·.2.2.1)

/-- The checks of evil's filter operator, `!` (`Evil.filter`,
`Evil/Operators.lean`), by key, on the driver with the kit's ex line and
`shell-api`'s fake (`exHanded`). The paragraph's rows are taken by the
paragraph object, `i p`, and by `2 j`. That `shell-filter` replaces
the lines with the command's output is the shell's
(`ShellTest.shellChecks`, `ShellTest.Linked.shellChecks`), and that the ex
package hands a ranged bang line to `shell-filter` is ex's
(`ExTest.exChecks`). -/
def evilFilterChecks : List Check :=
  [{  name :=
        "criterion 3: ! 2 j on the fourth of six lines opens the ex line, labelled :, holding 4,6!, the text unchanged and the cursor at the fourth line's start; sort and RET there hand shell-filter lines 4 to 6 and sort, which the fake shell says"
      run :=
        pure
          (filterSeen filterText "! 2 j" == some (filterText, some ":", some "4,6!", "") &&
            ((filterSeen filterText "! 2 j s o r t RET").map fun (shown, label, text, echo) =>
                (shown, label, text, echo)) ==
              some (filterText, none, none, ShellApiTest.filteredText 4 6 "sort")) },
    { name :=
        "criterion 3 over ip: ! i p on the second row of a paragraph of three rows between blank rows opens the ex line, labelled :, holding 3,5!, the text unchanged and the cursor at the paragraph's first row's start; sort and RET there hand shell-filter lines 3 to 5 and sort, which the fake shell says"
      run :=
        let text := "x\n\nc\n|a\nb\n\ny"
        let atStart := "x\n\n|c\na\nb\n\ny"
        pure
          (filterSeen text "! i p" == some (atStart, some ":", some "3,5!", "") &&
            filterSeen text "! i p s o r t RET" ==
              some (atStart, none, none, ShellApiTest.filteredText 3 5 "sort")) },
    { name :=
        "the range is the stretch's rows as absolute line numbers: ! ! is 4!, 3 ! ! is 4,6!, V j ! is 4,5!, and ! k from the fourth line is 3,4!, the cursor going to the first row's start"
      run :=
        pure
          (filterPrompt filterText "! !" == some "4!" &&
            filterPrompt filterText "3 ! !" == some "4,6!" &&
            filterPrompt filterText "V j !" == some "4,5!" &&
            filterSeen filterText "! k" == some ("x\ny\n|z\nc\na\nb", some ":", some "3,4!", "")) },
    { name := "<Escape> in the prompt ! opened leaves the text as it was, with no prompt open"
      run :=
        pure <|
          ((filterSeen filterText "! 2 j <Escape>").map fun (shown, label, _, _) =>
              (shown, label)) ==
            some (filterText, none) },
    { name :=
        "recorded departure: ! changes no text and is not the last change, so . after it repeats the change before it, here x, and opens no prompt"
      run :=
        pure <|
          ((filterSeen "|cd\na" "x ! ! <Escape> .").map fun (shown, label, _, _) =>
              (shown, label)) ==
            some ("|\na", none) },
    { name := "filterRange writes one row as one number and more as the first and last, from 1"
      run :=
        pure
          (Evil.filterRange 0 0 == "1!" && Evil.filterRange 3 5 == "4,6!" &&
            Evil.filterRange 2 3 == "3,4!") }]

end EvilTest
