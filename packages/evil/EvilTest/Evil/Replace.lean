import Editor.Api
import Editor.Layout
import Editor.Loop.Driver
import Editor.Test.Models
import Editor.Test.States
import Editor.Value
import Evil.Replace
import Evil.Vim
import Evil.Vim.Default
import EvilTest.Check
import EvilTest.Kit
import EvilTest.Support.Evil
import WindowCommandsApi

/-!
# Model tests: `Evil/Replace.lean`

The model tests of `Evil/Replace.lean`: `evilReplaceChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
The driver and what a view shows (`evilDriver`, `evilFed`, `evilShown`)
are evil's test kit's (`EvilTest/Kit.lean`); the rows, the scene and the
history (`evilRows`, `evilSeen`, `evilText`) its support's
(`EvilTest/Support/Evil.lean`).
-/

namespace EvilTest

open Editor
open Editor.Test

/-- The name of the Vim state view 0 of `driver` is in. -/
def replaceStateOf (driver : EvilDriver) : String :=
  (driver.loop.input : Vim.State).stateOf Vim.Default.states ⟨0⟩

/-- What view 0 shows after the keys `typed`, pressed from `fixture`, and
the name of the Vim state it is left in. -/
def replaced (fixture typed : String) : Option (String × String) :=
  (evilDriver fixture).map fun driver =>
    let after := evilFed driver typed
    (evilShown after, replaceStateOf after)

/-- The checks of Vim's `R` and replace state (`Evil/Replace.lean`), by
key, on the loop's driver over the editor's models, under the Vim scheme
that ships with evil's commands; and the store of what a session
overwrote, pure. -/
def evilReplaceChecks : List Check :=
  [{  name :=
        "criterion 1: R enters replace state, which the mode line's badge names REPLACE, with an underline cursor, the bar where the cursor was; <Escape> returns to normal state, stepping back one as it does from insert state"
      run :=
        pure <|
          match evilDriver "a|bc" with
          | none => false
          | some driver =>
            let replacing := evilFed driver "R"
            let left := evilFed replacing "<Escape>"
            replaceStateOf replacing == SchemeState.replace.name && evilShown replacing == "a|bc" &&
              ((evilSeen replacing).bind (·.status[0]?)).map (·.text) == some "REPLACE" &&
              (evilSeen replacing).map (·.cursor) == some (evilLooks "R").1 &&
              replaceStateOf left == SchemeState.normal.name &&
              evilShown left == "|abc" },
    { name :=
        "criterion 2: typing in replace state overwrites the character under the bar, a character of several bytes whole, and typing at the line's end appends, never over its line break; the view stays in replace state, and <Escape> steps the cursor back one, as it leaves insert state"
      run :=
        pure <|
          replaced "|abcd" "R x y" == some ("xy|cd", "replace") &&
            replaced "|abcd" "R x y <Escape>" == some ("x|ycd", "normal") &&
            replaced "a|b" "R x y z" == some ("axyz|", "replace") &&
            replaced "a|b" "R x y z <Escape>" == some ("axy|z", "normal") &&
            replaced "a|b\ncd" "R x y z <Escape>" == some ("axy|z\ncd", "normal") &&
            replaced "a|b\r\ncd" "R x y z <Escape>" == some ("axy|z\r\ncd", "normal") &&
            replaced "a|éc" "R x" == some ("ax|c", "replace") &&
            replaced "a|bc" "R é" == some ("aé|c", "replace") &&
            replaced "a|\tc" "R x" == some ("ax|c", "replace") &&
            replaced "|" "R x y" == some ("xy|", "replace") },
    { name :=
        "criterion 3: <Backspace> in replace state moves back one and gives back the character typing overwrote there, a character of several bytes whole, deletes a character typing appended, and only moves before where the session began, across a line break too, which it never deletes; at the text's start it does nothing; the view stays in replace state"
      run :=
        pure <|
          replaced "a|bcd" "R x y <Backspace> <Backspace>" == some ("a|bcd", "replace") &&
            replaced "a|bcd" "R x y <Backspace>" == some ("ax|cd", "replace") &&
            replaced "a|b" "R x y <Backspace>" == some ("ax|", "replace") &&
            replaced "a|b" "R x y <Backspace> <Backspace>" == some ("a|b", "replace") &&
            replaced "ab|c" "R <Backspace> <Backspace>" == some ("|abc", "replace") &&
            replaced "|abc" "R <Backspace>" == some ("|abc", "replace") &&
            replaced "ab\n|cd" "R x <Backspace> <Backspace>" == some ("ab|\ncd", "replace") &&
            replaced "ab\r\n|cd" "R <Backspace>" == some ("ab|\r\ncd", "replace") &&
            replaced "a|éc" "R x y <Backspace> <Backspace>" == some ("a|éc", "replace") &&
            replaced "a|bc" "R é <Backspace>" == some ("a|bc", "replace") },
    { name :=
        "after an arrow key moves back in replace state, typing over a cell the session already overwrote keeps the first original, which <Backspace> gives back; a cell recorded after an edit that changed the text's length keeps its place"
      run :=
        pure <|
          replaced "a|bcd" "R x y <ArrowLeft> z <Backspace>" == some ("ax|cd", "replace") &&
            replaced "a|bcd" "R x y <ArrowLeft> <ArrowLeft> é <ArrowRight> <Backspace>" ==
              some ("aé|cd", "replace") &&
            replaced "a|bcd" "R x y <ArrowLeft> <ArrowLeft> é <Backspace>" ==
              some ("a|byd", "replace") &&
            replaced "|éb" "R x y <ArrowLeft> <ArrowLeft> z <ArrowRight> <Backspace>" ==
              some ("z|b", "replace") },
    { name :=
        "RET in replace state breaks the line at the bar and overwrites nothing, and <Backspace> after it only moves back over the line break"
      run :=
        pure <|
          replaced "a|bc" "R x RET y <Escape>" == some ("ax\n|y", "normal") &&
            replaced "a|bc" "R x RET <Backspace>" == some ("ax|\nc", "replace") },
    { name :=
        "the store follows the edits insert state's keys make in a replace session: <Backspace> after a RET or a TAB put in before cells the session overwrote only moves back over it, never deleting the line break or the spaces TAB put in under the kit's four-space unit, and the cells after it are given back where they moved to"
      run :=
        pure <|
          replaced "|abc" "R x y z <ArrowLeft> <ArrowLeft> RET <Backspace>" ==
              some ("x|\nyz", "replace") &&
            replaced "|abc" "R x y z <ArrowLeft> <ArrowLeft> RET <Backspace> <Backspace>" ==
              some ("|a\nyz", "replace") &&
            replaced "|abc"
                "R x y z <ArrowLeft> <ArrowLeft> RET <ArrowRight> <ArrowRight> <Backspace>" ==
              some ("x\ny|c", "replace") &&
            replaced "|abc" "R x y z <ArrowLeft> <ArrowLeft> TAB <Backspace>" ==
              some ("x  | yz", "replace") &&
            replaced "|abc"
                "R x y z <ArrowLeft> <ArrowLeft> TAB <Backspace> <Backspace> <Backspace>" ==
              some ("x|   yz", "replace") &&
            replaced "|abc"
                "R x y z <ArrowLeft> <ArrowLeft> TAB <Backspace> <Backspace> <Backspace> <Backspace>" ==
              some ("|a   yz", "replace") },
    { name :=
        "a cell C-w deleted in a replace session is not given back: <Backspace> over a character typed where the deleted word was deletes it"
      run :=
        pure <|
          replaced "ab |cd" "R x y C-w z <Backspace>" == some ("ab |", "replace") &&
            replaced "ab |cd" "R x y C-w z" == some ("ab z|", "replace") },
    { name :=
        "one store a buffer: once a second view's R on the same buffer takes the store over, the first view's <Backspace> only moves, and the first view's typing then starts a store of its own, which <Backspace> gives back"
      run :=
        pure <|
          let focusing (name : String) (view : Nat) : Config.Registration :=
            { name, action := .call fun _ => discard <| (⟨view⟩ : ViewId).focus }
          let handed : Loop.Keys Vim.Default.scheme :=
            {
              evilHanded
                #[focusing WindowCommandsApi.rightName 1,
                  focusing WindowCommandsApi.leftName
                    0] with
              layout := some Layout.default
              maps := fun _ _ =>
                [Vim.Default.keymap
                    (Vim.Default.windowKeys.map fun (text, name) => (text, .command { name }))] }
          match
            (Loop.Driver.over handed (fun _ => none) (windowsUnder 2 Layout.default)
                editorModel).toOption with
          | none => false
          | some driver =>
            -- View 0 overwrites `ab` with `xy`; view 1 then overwrites the
            -- `y` with `q` in a session of its own.
            let typed := evilFed driver "i a b c <Escape> 0 R x y"
            let alone := evilFed typed "<Backspace>"
            let taken := evilFed typed "C-w l 0 l R q C-w h <Backspace>"
            let retyped := evilFed taken "z <Backspace>"
            evilShown alone == "x|bc" && evilShown taken == "x|qc" &&
              taken.loop.state.frame.focused == ⟨0⟩ &&
              replaceStateOf taken == "replace" &&
              evilShown retyped == "x|qc" },
    { name :=
        "replace-self-insert run by its name, with no store of a session, starts one and records what it overwrote, which replace-delete-backward gives back; called with no string it writes nothing and says so in the echo area"
      run :=
        pure <|
          match evilDriver "a|bc" with
          | none => false
          | some driver =>
            let invoked (driver : EvilDriver) (command : String) (arguments : List Argument) :
              EvilDriver :=
              (driver.stepped (driver.loop.invoke driver.handed { command, arguments })).1
            let typed := invoked driver Vim.overwriteCommand [.str "xy"]
            let back := invoked typed "replace-delete-backward" []
            let empty := invoked driver Vim.overwriteCommand []
            evilShown typed == "axy|" && evilShown back == "ax|c" &&
              empty.loop.state.echo == Evil.noText &&
              evilShown empty == "a|bc" },
    { name :=
        "R ignores a count before it: the session overwrites what is typed once, as with no count"
      run := pure (replaced "|abcd" "3 R x <Escape>" == some ("|xbcd", "normal")) },
    { name :=
        "the store of what a session overwrote is given back by its decoding as it was encoded, and a value of another shape decodes to none"
      run :=
        let store : Evil.Replaced :=
          { view := ⟨3⟩, revision := 7, cells := [(1, some "b"), (4, none), (5, some "é")] }
        pure
          (Evil.Replaced.decode? store.encode == some store &&
            Evil.Replaced.decode? ({ view := ⟨0⟩ } : Evil.Replaced).encode ==
              some { view := ⟨0⟩ } &&
            Evil.Replaced.decode? (.str "x") == none) },
    { name :=
        "an edit at an offset that changed the text's length moves only the cells recorded after it"
      run :=
        let store : Evil.Replaced :=
          { view := ⟨0⟩, cells := [(1, some "b"), (2, some "c"), (5, none)] }
        pure
          ((store.shifted 1 1 2).cells == [(1, some "b"), (3, some "c"), (6, none)] &&
            (store.shifted 2 2 1).cells == [(1, some "b"), (2, some "c"), (4, none)] &&
            (store.shifted 0 1 1).cells == store.cells &&
            (store.shifted 5 1 3).cells == store.cells) },
    { name :=
        "the store carried through what changed in the text since its revision drops a cell whose typed character was replaced or deleted, moves the others by the edits before them, text inserted where a cell starts going before it, and takes the patch's revision"
      run :=
        let store : Evil.Replaced :=
          { view := ⟨0⟩, revision := 3, cells := [(1, some "b"), (2, some "c"), (5, none)] }
        -- An edit of one row, whose points the store does not read.
        let edit (oldStart oldStop newStart newStop : Nat) : Edit :=
          { old :=
              { start := oldStart, stop := oldStop, startPoint := ⟨0, oldStart⟩,
                stopPoint := ⟨0, oldStop⟩ }
            new :=
              { start := newStart, stop := newStop, startPoint := ⟨0, newStart⟩,
                stopPoint := ⟨0, newStop⟩ } }
        let patch (edits : Array Edit) : Patch := { since := 3, revision := 5, edits }
        pure
          (store.followed (patch #[edit 2 2 2 3]) ==
              { store with
                revision := 5, cells := [(1, some "b"), (3, some "c"), (6, none)] } &&
            (store.followed (patch #[edit 1 3 1 1])).cells == [(3, none)] &&
            (store.followed (patch #[edit 0 0 0 2, edit 3 4 5 7])).cells ==
              [(3, some "b"), (4, some "c"), (8, none)] &&
            (store.followed (patch #[])).cells == store.cells) }]

end EvilTest
