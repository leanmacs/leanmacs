import Editor.Test.Views
import Editor.Test.Windows
import EvilTest.Check
import EvilTest.Support.Evil
import WindowCommandsApi

/-!
# Model tests: `Evil/Jumps.lean`

The model tests of `Evil/Jumps.lean`: `evilJumpChecks`. The root module
`EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- The text of the jump list checks scaled from `:help jumplist`: eight
lines, each its own number, the cursor on line 1. -/
def eightLines : String :=
  "|1\n2\n3\n4\n5\n6\n7\n8"

/-- `eightLines` with the cursor at the start of the line `line`, from 1. -/
def onLine (line : Nat) : String :=
  "\n".intercalate
    ((List.range 8).map fun index =>
      if index + 1 == line then s!"|{index + 1}" else s!"{index + 1}")

/-- The lines `a foo`, `b`, `c foo`, `d`, `e foo` of the search jump rows
(Vim 9.1's), with the cursor on line `line` (from 1) before the character
`column` (from 0). -/
def searchJumps (line column : Nat) : String :=
  "\n".intercalate
    ((["a foo", "b", "c foo", "d", "e foo"].zip (List.range 5)).map fun (text, index) =>
      if index + 1 == line then
        String.ofList (text.toList.take column) ++ "|" ++ String.ofList (text.toList.drop column)
      else text)

/-- The rows of the jump checks, as `evilRows` reads them: the keys, the text
before with the cursor as a bar, and the text after. -/
def jumpRows : List (String × String × String) :=
  [ -- G and back to the exact column, and forward again; forward at the end
    -- does nothing.
    ("G C-o", "abc\nd|ef\nghi", "abc\nd|ef\nghi"),
    ("G C-o C-i", "abc\nd|ef\nghi", "abc\ndef\n|ghi"),
    ("G C-o C-i C-i", "abc\nd|ef\nghi", "abc\ndef\n|ghi"),
    ("G C-o TAB", "abc\nd|ef\nghi", "abc\ndef\n|ghi"),
    -- Each jump motion records.
    ("g g C-o", "abc\nd|ef", "abc\nd|ef"), ("/ x RET C-o", "a|b\nx", "a|b\nx"),
    ("? a RET C-o", "a\nb|c", "a\nb|c"), ("/ x RET n C-o", "|ab\nx\nx", "ab\n|x\nx"),
    ("/ x RET n N C-o", "|ab\nx\nx", "ab\nx\n|x"), ("* C-o", "|ab\nx\nab", "|ab\nx\nab"),
    ("# C-o", "ab\nx\n|ab", "ab\nx\n|ab"), ("% C-o", "|(\n)", "|(\n)"),
    ("} C-o", "|a\n\nb", "|a\n\nb"), ("{ C-o", "a\n\n|b", "a\n\n|b"),
    (") C-o", "|A b.  C d.", "|A b.  C d."), ("( C-o", "A b.  C |d.", "A b.  C |d."),
    ("] ] C-o", "|a\n{\nb", "|a\n{\nb"), ("[ [ C-o", "{\na\n|b", "{\na\n|b"),
    ("} } C-o", "|a\n\nb\n\nc", "a\n|\nb\n\nc"), ("L C-o", "|a\nb\nc", "|a\nb\nc"),
    ("H C-o", "a\nb\n|c", "a\nb\n|c"), ("M C-o", "|a\nb\nc", "|a\nb\nc"),
    ("L C-o C-i", "|a\nb\nc", "a\nb\n|c"),
    -- A motion that is no jump records nothing.
    ("j j C-o", "|a\nb\nc", "a\nb\n|c"), ("w f c C-o", "|a b c", "a b |c"),
    ("g j C-o", "|a\nb", "a\n|b"),
    -- A count steps that many.
    ("3 G 5 G 6 G 2 C-o", eightLines, onLine 3),
    -- :help jumplist's example, scaled to eight lines.
    ("3 G 5 G 6 G", eightLines, onLine 6), ("3 G 5 G 6 G C-o", eightLines, onLine 5),
    ("3 G 5 G 6 G C-o G", eightLines, onLine 8), ("3 G 5 G 6 G C-o G C-o", eightLines, onLine 5),
    ("3 G 5 G 6 G C-o G C-o C-o", eightLines, onLine 6),
    ("3 G 5 G 6 G C-o G C-o C-o C-o", eightLines, onLine 3),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o", eightLines, onLine 1),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o", eightLines, onLine 1),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o C-i", eightLines, onLine 3),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o C-i C-i", eightLines, onLine 6),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o C-i C-i C-i", eightLines, onLine 5),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o C-i C-i C-i C-i", eightLines, onLine 8),
    ("3 G 5 G 6 G C-o G C-o C-o C-o C-o C-o C-i C-i C-i C-i C-i", eightLines, onLine 8),
    -- An entry follows a line inserted above it, and one opened right at it.
    ("g g O x <Escape> C-o", "r0\nr1\nr2\nr|3\nr4", "x\nr0\nr1\nr2\nr|3\nr4"),
    ("G k O x <Escape> C-o", "r0\n|r1\nr2", "r0\nx\n|r1\nr2"),
    -- A jump under an operator records.
    ("/ x RET y n C-o", "|ab\nx\nx", "ab\n|x\nx"), ("y H C-o", "a\n|b\nc", "a\n|b\nc"),
    -- After a search, '' and ` ` go back to where it started, and C-o and
    -- C-i step through the places / ? n N * # left (Vim 9.1).
    ("/ f o o RET ' '", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o RET ` `", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o RET C-o", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o RET n C-o", searchJumps 2 0, searchJumps 3 2),
    ("/ f o o RET n C-o C-o", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o RET n C-o C-i", searchJumps 2 0, searchJumps 5 2),
    ("? f o o RET C-o", searchJumps 4 0, searchJumps 4 0),
    ("/ f o o RET N ` `", searchJumps 4 0, searchJumps 5 2),
    ("* ` `", searchJumps 1 2, searchJumps 1 2), ("# ` `", searchJumps 3 2, searchJumps 3 2),
    -- With an offset, and a `;` line, one jump (Vim 9.1).
    ("/ f o o / e RET", searchJumps 2 0, searchJumps 3 4),
    ("/ f o o / e RET ` `", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o / + 1 RET", searchJumps 2 0, searchJumps 4 0),
    ("/ f o o / + 1 RET ` `", searchJumps 2 0, searchJumps 2 0),
    ("/ f o o / ; / f o o RET", searchJumps 1 0, searchJumps 3 2),
    ("/ f o o / ; / f o o RET ` `", searchJumps 1 0, searchJumps 1 0),
    ("/ f o o / ; / f o o RET C-o", searchJumps 1 0, searchJumps 1 0)]

/-- The jump list of the view `view` of `driver`, as the offsets its entries'
markers are at, and its index; `none` when an entry is no held place. -/
def evilJumpOffsets (driver : EvilDriver) (view : ViewId := ⟨0⟩) : Option (List Nat × Nat) := do
  let window ← driver.loop.state.window? view
  let offsets ←
    window.jumps.list.entries.toList.mapM fun place =>
        match place with
        | .held _ marker => ((Marks.offsetOf marker).runModel driver.model.texts).1.toOption
        | .file .. => none
  return (offsets, window.jumps.list.index)

/-- What `evilHanded` hands a step, with a split written over the core's
API (the kit's `Test.Windows.split`, `ViewId.split` and a focus) registered
here under the name the Vim scheme's `C-w s` runs
(`WindowCommandsApi.splitName`), as the window commands' package registers
its own, so that `C-w s` splits and the checks name no module of that
package. -/
def jumpWindowsHanded : Loop.Keys Vim.Default.scheme :=
  evilHanded (commands :=
    [(WindowCommandsApi.splitName, fun call => do
        Test.Windows.split { before := true } call
        return none)])

/-- The checks of `C-o`, `C-i` and the jump motions under the Vim scheme that
ships, on the text model. -/
def evilJumpChecks : List Check :=
  [{  name :=
        "C-o and C-i go back and forth through the jumps the jump motions record, to the exact column, as :help jumplist's example scaled to eight lines, and an entry follows the lines inserted above it"
      run := evilRows jumpRows },
    { name :=
        "a search that fails records no jump, nor does a { that fails at the text's start, nor an H in a frame of no height, which shows no row, and a motion that is no jump records none"
      run :=
        return ((evilDriver "a|b\nc").map fun driver => evilJumpOffsets (evilFed driver "/ z RET")) ==
              some (some ([], 0)) &&
            ((evilDriver "|a\nb").map fun driver => evilJumpOffsets (evilFed driver "{")) ==
              some (some ([], 0)) &&
            ((evilDriver "|a\nb\nc").map fun driver => evilJumpOffsets (evilFed driver "j w")) ==
              some (some ([], 0)) &&
            ((scrollDriver (numbered 20) ⟨10, 0⟩ (head := 9)).map fun driver =>
                evilJumpOffsets (evilFed driver "H")) ==
              some (some ([], 0)) },
    { name :=
        "z j onto a closed fold records no jump, so C-o after it goes nowhere, and the fold stays folded"
      run :=
        return ((foldedEvilDriver (withBar (numbered 10) 0) #[foldLines "C" 3 5 true]).map
              fun driver =>
              let moved := evilFed driver "z j"
              let back := evilFed moved "C-o"
              (evilJumpOffsets moved, evilShown back, evilFolded back)) ==
            some (some ([], 0), withBar (numbered 10) 9, some [true]) },
    { name :=
        "the jumps G records are entries of the list, and so is the one } records under an operator; C-o records the cursor's place first"
      run :=
        return ((evilDriver "a\n|b\nc").map fun driver => evilJumpOffsets (evilFed driver "G")) ==
              some (some ([2], 1)) &&
            ((evilDriver "a\nb|c\n\nd").map fun driver => evilJumpOffsets (evilFed driver "d }")) ==
              some (some ([3], 1)) &&
            ((evilDriver "a\n|b\nc").map fun driver => evilJumpOffsets (evilFed driver "G C-o")) ==
              some (some ([2, 4], 0)) },
    { name :=
        "a search records the one place it started from, as Vim 9.1's / from line 2 leaves the jump list [(2,1)] at index 1"
      run :=
        return ((evilDriver (searchJumps 2 0)).map fun driver =>
              evilJumpOffsets (evilFed driver "/ f o o RET")) ==
            some (some ([6], 1)) },
    { name :=
        "a search line of two parts joined by ; records one jump, the place it started from, as Vim 9.1's /foo/;/foo from line 1 leaves the jump list [(1,1)] at index 1"
      run :=
        return ((evilDriver (searchJumps 1 0)).map fun driver =>
              evilJumpOffsets (evilFed driver "/ f o o / ; / f o o RET")) ==
            some (some ([0], 1)) },
    { name :=
        "a split copies the jump list to the new window, and each window then moves through its own"
      run :=
        return ((evilDriver "|1\n2\n3\n4\n5" jumpWindowsHanded).map fun driver =>
              let split := evilFed driver "3 G 5 G C-w s"
              let moved := evilFed split "C-o"
              let focused := moved.loop.state.frame.focused
              let other := if focused == ⟨0⟩ then (⟨1⟩ : ViewId) else ⟨0⟩
              (evilJumpOffsets split ⟨0⟩ == evilJumpOffsets split ⟨1⟩ &&
                  evilJumpOffsets split ⟨0⟩ == some ([0, 4], 2),
                evilJumpOffsets moved focused, evilJumpOffsets moved other,
                evilShown moved focused)) ==
            some (true, some ([0, 4, 8], 1), some ([0, 4], 2), "1\n2\n|3\n4\n5") }]

end EvilTest
