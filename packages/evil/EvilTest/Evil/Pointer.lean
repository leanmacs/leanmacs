import Editor.Event
import Editor.Fold
import Evil.Pointer
import EvilTest.Check
import EvilTest.Evil.Jumps
import EvilTest.Support.Evil

/-!
# Model tests: `Evil/Pointer.lean`

The model tests of `Evil/Pointer.lean`: `evilPointerChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- `driver` with a scene published, so that the last scene names the text
its views show: a parse delivered, which changes no state and steps no
scheme. -/
def evilPublished (driver : EvilDriver) : EvilDriver :=
  (driver.feed { event := .parsed, stamp := 0 }).1

/-- `driver` fed a press of the primary button over the cell at `row` and
`column` of the text of view `view`, as the last scene drew it: the pixel
of that cell's top left, from the view's rectangle, its padding and the
display model's cells, once a scene is published (`evilPublished`). As
it was when no scene shows the view. -/
def evilPressed (driver : EvilDriver) (row column : Nat) (view : ViewId := ⟨0⟩) : EvilDriver :=
  let published := evilPublished driver
  let cells := published.model.display.cells
  match published.model.display.scenes.back?.bind (·.views.find? (·.id == view)) with
  | some shown =>
    let x := shown.rect.x + shown.padding.across + shown.padding.gutter + column * cells.advance
    let y := shown.rect.y + shown.padding.down + shown.padding.top + row * cells.lineHeight
    let pointer : Pointer :=
      { action := .press, x := Float.ofNat x, y := Float.ofNat y, button := some .primary }
    (published.feed { event := .pointer pointer, stamp := 0 }).1
  | none => published

/-- The name of the Vim state view 0 of `driver` is in, as the scheme reports
it in its badge. -/
def stateBadge (driver : EvilDriver) : Option String :=
  ((Vim.Default.scheme.report driver.loop.input ⟨0⟩).status[0]?).map (·.text)

/-- The checks of a primary press under the Vim scheme that ships
(`Evil/Pointer.lean`), pressed at a cell of the published scene on the
editor's models. -/
def evilPointerChecks : List Check :=
  [{  name :=
        "in normal state a press past a line's end rests on its last character, one on an empty line at its start, and one past the end of a text's last line, with no final line feed, on its last character"
      run :=
        return ((evilDriver "|ab\ncd").map fun driver => evilShown (evilPressed driver 0 9)) ==
              some "a|b\ncd" &&
            ((evilDriver "|ab\n\ncd").map fun driver => evilShown (evilPressed driver 1 3)) ==
              some "ab\n|\ncd" &&
            ((evilDriver "|ab\ncd").map fun driver =>
                let pressed := evilPressed driver 1 9
                (evilShown pressed, stateBadge pressed)) ==
              some ("ab\nc|d", some "NORMAL") },
    { name :=
        "in insert state a press past a line's end stays after its last character, still in insert state, and x typed there goes after it"
      run :=
        return ((evilDriver "|ab\ncd").map fun driver =>
              let typed := evilFed (evilPressed (evilFed driver "i") 0 9) "x"
              (evilShown typed, stateBadge typed)) ==
            some ("abx|\ncd", some "INSERT") },
    { name :=
        "a press in insert state restarts the last change as i: after Escape, dot replays only what was typed after the press"
      run :=
        return ((evilDriver "|ab\ncd").map fun driver =>
              let typed := evilFed (evilPressed (evilFed driver "i q") 1 9) "x <Escape>"
              evilText (evilFed typed "g g .")) ==
            some (some "xqab\ncdx") },
    { name :=
        "a press in visual state, and in visual-line state, ends it in normal state with one cell selected at the press, as a cursor normal state places there"
      run :=
        let pressedFrom (keys : String) : Option (Option Selection × Option String) :=
          (evilDriver "|hello").map fun driver =>
            let pressed := evilPressed (evilFed driver keys) 0 3
            (evilSelection pressed, stateBadge pressed)
        let placed := (evilDriver "hel|lo").map evilSelection
        return placed.isSome && pressedFrom "v l" == placed.map (·, some "NORMAL") &&
            pressedFrom "V" == placed.map (·, some "NORMAL") },
    { name :=
        "a press after d places the cursor at the press with the text unchanged and no operator waiting, so x then deletes one character; after a count, x deletes one"
      run :=
        return ((evilDriver "|hello").map fun driver =>
              let pressed := evilPressed (evilFed driver "d") 0 3
              (evilShown pressed, evilText (evilFed pressed "x"),
                evilText (evilFed (evilPressed (evilFed driver "3") 0 1) "x"))) ==
            some ("hel|lo", some "helo", some "hllo") },
    { name :=
        "a press is no jump: the jump list is as it was before it, and C-o after G and a press goes back to where G started"
      run :=
        return ((evilDriver "|1\n2\n3\n4").map fun driver =>
              let jumped := evilFed driver "G"
              let pressed := evilPressed jumped 1 0
              (evilJumpOffsets pressed == evilJumpOffsets jumped,
                evilShown (evilFed pressed "C-o"))) ==
            some (true, "|1\n2\n3\n4") },
    { name := "a press is no change: x, a press elsewhere, and dot deletes the character at the press"
      run :=
        return ((evilDriver "|abcd").map fun driver =>
              evilText (evilFed (evilPressed (evilFed driver "x") 0 2) ".")) ==
            some (some "bc") },
    { name :=
        "a press keeps no wanted column: after $ and a press at column 3, j lands at column 3 of a longer line"
      run :=
        return ((evilDriver "|abcdef\nabcdefgh").map fun driver =>
              evilShown (evilFed (evilPressed (evilFed driver "$") 0 3) "j")) ==
            some "abcdef\nabc|defgh" },
    { name :=
        "a press on a fold's placeholder puts the cursor at the fold's start and leaves it folded"
      run :=
        let rows := "ab0\nab1\nab2\nab3\nab4\nab5\nab6"
        let fold : Foldable := { start := 8, stop := 19, key := "f", text := "[2-4]", folded := true }
        return ((foldedEvilDriver (withBar rows 0) #[fold]).map fun driver =>
              let pressed := evilPressed driver 2 1
              (evilShown pressed, evilFolded pressed)) ==
            some (withBar rows 8, some [true]) },
    { name :=
        "pointer-set-cursor run with no press gives up and says so, and nothing changes"
      run :=
        return ((evilDriver "a|bc").map fun driver =>
              let (ran, _) :=
                driver.stepped (driver.loop.runNamed driver.handed Evil.pointerSetCursorName)
              (evilShown ran, ran.model.display.scenes.back?.map (·.echo))) ==
            some ("a|bc", some s!"{Evil.pointerSetCursorName}: {Evil.noPress}") }]

end EvilTest
