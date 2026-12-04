import Editor.Clipboard.Model
import Editor.Command.Model
import Editor.InputScheme
import Editor.Invocation
import Editor.Job
import Editor.Keymap
import Editor.Loop.Driver
import Editor.Program
import Editor.Scene
import Editor.State
import Editor.Test.Loop
import Editor.Test.Models
import Editor.Text
import Editor.Vocabulary
import Evil.Motions
import Evil.Operators
import Evil.Registers
import Evil.Vim
import Evil.Vim.Default
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.OperatorRows

/-!
# Model tests: `Evil/Registers.lean`

The model tests of `Evil/Registers.lean`: `evilRegisterChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- What a step of the replace checks is handed: evil's commands, with
`<F5>` bound in an active keymap to the operator `replace`, which no
default key binds, so that a visual state's selection is replaced by key. -/
def replaceHanded : Loop.Keys Vim.Default.scheme :=
  { evilHanded with
    maps := fun _ _ => [Vim.Default.keymap [("<F5>", .operator { name := Evil.replace.name })]] }

/-- A driver of the replace checks over the text and cursor `fixture` says,
with the unnamed register holding `evilSentinel`, on the editor's models
with the clipboard model `clipboard`. -/
def replaceDriver (fixture : String) (clipboard : ClipboardModel := {}) : Option EvilDriver :=
  let (contents, head) := barred fixture
  (Loop.Driver.over replaceHanded (fun _ => none)
      (do
        return (← evilState contents head).setRegister Evil.unnamed evilSentinel)
      { editorModel with clipboard }).toOption

/-- The keys `typed` pressed on `replaceDriver`: what they left, and the
text the clipboard model then holds. -/
def evilReplaced (fixture typed : String) (clipboard : ClipboardModel := {}) :
    Option (EvilEdited × Option String) :=
  (replaceDriver fixture clipboard).map fun driver =>
    let after := evilFed driver typed
    (evilLeft after, after.model.clipboard.held)

/-- The keys `typed` pressed as `evilEdited` presses them: the text they
left, with a bar at the cursor, as a put shows it. -/
def evilPutsAfter (fixture typed : String) : Option String :=
  (evilEdited fixture typed).map (·.shown)

/-- A ring entry of `text` with the label `made`, as the ring checks build
one by hand. -/
def ringEntry (text : String) (made : String) (linewise : Bool := false) : KillRing.Entry :=
  { text, linewise, made }

/-- The checks of evil's registers and of the commands that read and set
them without an operator's key (`Evil/Registers.lean`,
`Evil/Operators.lean`), by key, as `evilOperatorChecks` are. -/
def evilRegisterChecks : List Check :=
  [{  name :=
        "x deletes the cell under the cursor into the unnamed register and leaves the cursor on the cell that follows, or on the line's last cell when it deleted the last one; with a count it deletes that many cells and no further than the line's end; on an empty line it does nothing"
      run :=
        operatorRows
          [.rests "a|bc" "x" "a|c" (charwise "b"), .rests "ab|c" "x" "a|b" (charwise "c"),
            .rests "ab|c\ndef" "x" "a|b\ndef" (charwise "c"),
            .rests "a|bcde" "3 x" "a|e" (charwise "bcd"),
            .rests "a|bcde" "9 x" "|a" (charwise "bcde"),
            .rests "ab\n|\ncd" "x" "ab\n|\ncd" asItWas] },
    { name :=
        "x is d l: from the same text and cursor the two leave the same text, cursor and register, with no count and with one, and each is one step of the history"
      run :=
        pure <|
          ["a|bc", "ab|c", "ab|c\ndef", "ab\n|\ncd", "|", "a|é😀b\r\nc"].all
              (fun fixture =>
                (evilEdited fixture "x").isSome &&
                  evilEdited fixture "x" == evilEdited fixture "d l" &&
                  evilEdited fixture "3 x" == evilEdited fixture "d 3 l") &&
            ((evilDriver "a|bc").map fun driver => evilHistory (evilFed driver "x")) ==
              some (some (2, false)) },
    { name :=
        "a yank or a deletion that names the clipboard register writes the clipboard and sets the unnamed register too: \" + y w leaves the clipboard model holding the word, \" + d d the line with its line break, and \" + x the cell"
      run :=
        pure <|
          evilClipped "foo |bar baz" "\" + y w" ==
              some (⟨"foo |bar baz", charwise "bar ", false, ""⟩, some "bar ") &&
            evilClipped "ab\n|cd\nef" "\" + d d" ==
              some (⟨"ab\n|ef", linewise "cd\n", false, ""⟩, some "cd\n") &&
            evilClipped "a|bc" "\" + x" == some (⟨"a|c", charwise "b", false, ""⟩, some "b") },
    { name :=
        "naming the unnamed register is naming none: \" \" y w and y w leave the same, and the clipboard model holds what it held"
      run :=
        pure <|
          evilClipped "foo |bar baz" "\" \" y w" { held := some "before" } ==
              some (⟨"foo |bar baz", charwise "bar ", false, ""⟩, some "before") &&
            evilClipped "foo |bar baz" "y w" { held := some "before" } ==
              some (⟨"foo |bar baz", charwise "bar ", false, ""⟩, some "before") },
    { name :=
        "a register evil has none of gives the command up, with the sentence its function makes: nothing is yanked or deleted, a change begins no insert, and nothing is written to the clipboard"
      run :=
        pure <|
          !(Evil.noRegister "!").isEmpty &&
            evilGaveUp (evilEdited "foo |bar baz" "\" ! y w") "foo |bar baz"
              (Evil.noRegister "!") &&
            evilGaveUp (evilEdited "foo |bar baz" "\" ! c w") "foo |bar baz"
              (Evil.noRegister "!") &&
            evilGaveUp (evilEdited "foo |bar baz" "\" ! d d") "foo |bar baz"
              (Evil.noRegister "!") &&
            evilGaveUp (evilEdited "foo |bar baz" "\" ! x") "foo |bar baz" (Evil.noRegister "!") &&
            evilGaveUp (evilEdited "foo |bar baz" "\" ! p") "foo |bar baz" (Evil.noRegister "!") &&
            (evilClipped "foo |bar baz" "\" ! y w").map (·.2) == some none },
    { name :=
        "with a clipboard that is not available, a yank that names it says so in the echo area, with the sentence its function makes, and the unnamed register holds the word"
      run :=
        pure <|
          !Evil.clipboardUnavailable.isEmpty &&
            evilClipped "foo |bar baz" "\" + y w" { available := false } ==
              some (⟨"foo |bar baz", charwise "bar ", false, Evil.clipboardUnavailable⟩, none) },
    { name :=
        "a write of the clipboard register is noted in the editor state: after \" + y w the note holds the word and is not refused, and with a clipboard that is not available it holds nothing and is refused, the echo area still saying so"
      run :=
        pure <|
          let noted (clipboard : ClipboardModel) :=
            (evilRegistered "foo |bar baz" { editorModel with clipboard }).map fun driver =>
              let after := evilFed driver "\" + y w"
              (after.loop.state.clipboardNote, evilLeft after |>.echo)
          noted {} == some ({ held := some "bar " }, "") &&
            noted { available := false } == some ({ refused := true }, Evil.clipboardUnavailable) },
    { name :=
        "a put from the clipboard register notes its read as answered and leaves the held text noted as it was: after a refused \" + y w, \" + P with the clipboard answering clears the refusal and notes nothing held, since a read is not a write"
      run :=
        pure <|
          ((evilRegistered "a|b" { editorModel with clipboard := { available := false } }).map
              fun driver =>
              let refused := evilFed driver "\" + y w"
              let answered :=
                { refused with model := { refused.model with clipboard := { held := some "t" } } }
              (refused.loop.state.clipboardNote,
                (evilFed answered "\" + P").loop.state.clipboardNote)) ==
            some ({ refused := true }, { refused := false, held := none }) },
    { name :=
        "a yank that names the clipboard and takes no cell empties the unnamed register and writes nothing: the clipboard model holds what it held"
      run :=
        pure <|
          evilClipped "|abc" "\" + y h" { held := some "before" } ==
            some (⟨"|abc", charwise "", false, ""⟩, some "before") },
    { name :=
        "p and P put a character-wise register after and before the cursor's cell, count times, and leave the cursor on the last cell put, or on the first when the text holds a line break; on an empty line p puts at the cursor"
      run :=
        operatorRows
          [.rests "foo |bar baz" "y w p" "foo bbar| ar baz" (charwise "bar "),
            .rests "foo |bar baz" "y w P" "foo bar| bar baz" (charwise "bar "),
            .rests "|ab cd" "y w 2 p" "aab ab| b cd" (charwise "ab "),
            .rests "|ab cd\n\nef" "y w j p" "ab cd\nab| \nef" (charwise "ab "),
            .rests "|ab" "x p" "b|a" (charwise "a"),
            .rests "a|bc\ndef\nghi" "v j y p" "ab|bc\ndec\ndef\nghi" (charwise "bc\nde"),
            .rests "a|bc\ndef\nghi" "v j y P" "a|bc\ndebc\ndef\nghi" (charwise "bc\nde")] },
    { name :=
        "p and P put a line-wise register below and above the cursor's line, count times, and leave the cursor on the first non-blank of the first line put; below a last line with no line break the line break goes before the lines and their last one is left out"
      run :=
        operatorRows
          [.rests "ab\nc|d\nef" "y y p" "ab\ncd\n|cd\nef" (linewise "cd\n"),
            .rests "ab\nc|d\nef" "y y P" "ab\n|cd\ncd\nef" (linewise "cd\n"),
            .rests "ab\nc|d\nef" "y y 2 p" "ab\ncd\n|cd\ncd\nef" (linewise "cd\n"),
            .rests "ab\n  c|d\nef" "y y j p" "ab\n  cd\nef\n  |cd" (linewise "  cd\n"),
            .rests "ab\nc|d" "y y p" "ab\ncd\n|cd" (linewise "cd\n"),
            .rests "a|b\n" "y y p" "ab\n|ab\n" (linewise "ab\n"),
            .rests "|ab\ncd" "d d p" "cd\n|ab" (linewise "ab\n"),
            .rests "ab\n|cd" "d d P" "|cd\nab" (linewise "cd\n"),
            .rests "a|b" "y y 2 p" "ab\n|ab\nab" (linewise "ab\n")] },
    { name := "p puts a line-wise register another command set under the core's unnamed name"
      run :=
        pure <|
          let (contents, head) := barred "|a\n"
          let driver :=
            (Loop.Driver.over evilHanded (fun _ => none)
                (do
                  return (← evilState contents head).setRegister Register.unnamedName
                      { text := "x\ny\n", linewise := true })
                editorModel).toOption
          (driver.map fun driver => evilShown (evilFed driver "p")) == some "a\n|x\ny\n" },
    { name :=
        "a put from the clipboard register inserts what the clipboard model holds, character-wise for a text with no final line feed and line-wise for one that ends in one, and leaves the unnamed register as it was"
      run :=
        pure <|
          evilClipped "a|b" "\" + p" { held := some "XY" } ==
              some (⟨"abX|Y", asItWas, false, ""⟩, some "XY") &&
            evilClipped "a|b" "\" + P" { held := some "XY" } ==
              some (⟨"aX|Yb", asItWas, false, ""⟩, some "XY") &&
            evilClipped "a|b" "\" + p" { held := some "cd\n" } ==
              some (⟨"ab\n|cd", asItWas, false, ""⟩, some "cd\n") &&
            evilClipped "a|b\n" "\" + P" { held := some "  cd\n" } ==
              some (⟨"  |cd\nab\n", asItWas, false, ""⟩, some "  cd\n") },
    { name :=
        "a put with nothing to put gives up, with the sentence its function makes, and changes nothing: an unnamed register nothing was set in, one that holds the empty text, a clipboard that holds no text, and one that is not available; and a register evil has none of, \"!"
      run :=
        pure <|
          let unset :=
            (evilDriver "a|b").map fun driver =>
              let put := evilFed driver "p"
              (evilShown put, put.loop.state.echo.endsWith Evil.nothingToPut, evilHistory put)
          let emptied :=
            (evilEdited "|ab" "y h p").map fun left =>
              (left.shown, left.echo.endsWith Evil.nothingToPut)
          !Evil.nothingToPut.isEmpty && unset == some ("a|b", true, some (1, false)) &&
            emptied == some ("|ab", true) &&
            evilGaveUp ((evilClipped "a|b" "\" + p").map (·.1)) "a|b" Evil.nothingToPut &&
            evilGaveUp ((evilClipped "a|b" "\" + P" { available := false }).map (·.1)) "a|b"
              Evil.clipboardUnavailable &&
            evilGaveUp (evilEdited "a|b" "\" ! p") "a|b" (Evil.noRegister "!") },
    { name :=
        "a put is one step of the history: after y w p the buffer's tree has one node more and nothing pending, and one undo request gives the text from before the put"
      run :=
        pure <|
          match evilDriver "|ab cd" with
          | none => false
          | some driver =>
            let put := evilFed driver "y w p"
            evilHistory put == some (2, false) && evilText put == some "aab b cd" &&
              evilText (evilUndone put) == some "ab cd" },
    { name :=
        "the name a command names the clipboard by when it will write it itself: a yank under that name sets the unnamed register and keeps the same text under the name, and writes nothing to the clipboard; a put under it puts what the clipboard holds; and it is no name a key types, being longer than one character"
      run :=
        pure <|
          let ran (fixture : String) (invocation : Invocation) (clipboard : ClipboardModel) :
            Option (EvilEdited × Option String × Option Register) :=
            (evilRegistered fixture { editorModel with clipboard }).map fun driver =>
              let after := (driver.stepped (driver.loop.invoke driver.handed invocation)).1
              (evilLeft after, after.model.clipboard.held,
                after.loop.state.register? Evil.clipboardLater)
          Evil.clipboardLater.length > 1 &&
            ran "foo |bar baz"
                { command := Vim.operateCommand
                  arguments :=
                    [.str Evil.yank.name, .str "motion", .str Evil.wordForward.name, .nat 0,
                      .str Evil.clipboardLater] }
                { held := some "before" } ==
              some (⟨"foo |bar baz", charwise "bar ", false, ""⟩, some "before", charwise "bar ") &&
            ran "a|b" { command := "put-after", arguments := [.nat 0, .str Evil.clipboardLater] }
                { held := some "XY" } ==
              some (⟨"abX|Y", asItWas, false, ""⟩, some "XY", none) },
    { name :=
        "in a buffer whose lines end in a carriage return and line feed, a line-wise put keeps that line break: y y p on a middle line puts the line below it, y y P above it, and below a last line with no line break the buffer's line break goes before the lines and their last one is left out whole, with a count too"
      run :=
        pure <|
          let put (contents : String) (head : Nat) (typed : String) :
            Option (String × Option Register) :=
            (evilCrlfDriver contents head).map fun driver =>
              let after := evilFed driver typed
              (evilShown after, after.loop.state.register? Evil.unnamed)
          put "ab\r\ncd" 5 "y y p" == some ("ab\r\ncd\r\n|cd", linewise "cd\r\n") &&
            put "ab\r\ncd\r\nef" 5 "y y p" == some ("ab\r\ncd\r\n|cd\r\nef", linewise "cd\r\n") &&
            put "ab\r\ncd" 5 "y y P" == some ("ab\r\n|cd\r\ncd", linewise "cd\r\n") &&
            put "ab\r\ncd" 5 "y y 2 p" == some ("ab\r\ncd\r\n|cd\r\ncd", linewise "cd\r\n") &&
            put "ab\r\n  cd" 6 "y y p" == some ("ab\r\n  cd\r\n  |cd", linewise "  cd\r\n") },
    { name :=
        "in such a buffer a put from the clipboard register of a text that ends in a carriage return and line feed is line-wise: below a middle line and above a line the text goes in as it is, and below a last line with no line break the buffer's line break goes first and the text's own is left out whole; a text that ends in a line feed alone is put below the last line after the buffer's line break"
      run :=
        pure <|
          let put (contents : String) (head : Nat) (typed held : String) : Option String :=
            (evilCrlfDriver contents head
                  { editorModel with clipboard := { held := some held } }).map
              fun driver => evilShown (evilFed driver typed)
          put "ab\r\ncd" 5 "\" + p" "xy\r\n" == some "ab\r\ncd\r\n|xy" &&
            put "ab\r\ncd" 0 "\" + p" "xy\r\n" == some "ab\r\n|xy\r\ncd" &&
            put "ab\r\ncd" 5 "\" + P" "xy\r\n" == some "ab\r\n|xy\r\ncd" &&
            put "ab\r\ncd" 5 "\" + p" "xy\n" == some "ab\r\ncd\r\n|xy" },
    { name :=
        "the operator replace over a character-wise selection puts the clipboard's text in place of it, the cursor on the last cell put, or on the first when the text holds a line break, which goes in as it is; the unnamed register holds the replaced text and the clipboard model what it held; the view is in normal state"
      run :=
        pure <|
          evilReplaced "a|bcd" "v l \" + <F5>" { held := some "XY" } ==
              some (⟨"aX|Yd", charwise "bc", false, ""⟩, some "XY") &&
            evilReplaced "a|bcd" "v l \" + <F5>" { held := some "XY\n" } ==
              some (⟨"a|XY\nd", charwise "bc", false, ""⟩, some "XY\n") &&
            ((replaceDriver "a|bcd" { held := some "XY" }).map fun driver =>
                (evilSeen (evilFed driver "v l \" + <F5>")).bind (·.status[0]?)) ==
              some (evilLooks "").2[0]? },
    { name :=
        "the operator replace over a line-wise selection puts the clipboard's text in place of the lines, a character-wise text with the buffer's line ending added, and the cursor on the first non-blank of the first line put; below a last line with no line break the text's last line break is left out; the unnamed register holds the lines, line-wise"
      run :=
        pure <|
          evilReplaced "ab\nc|d\nef" "V \" + <F5>" { held := some "XY" } ==
              some (⟨"ab\n|XY\nef", linewise "cd\n", false, ""⟩, some "XY") &&
            evilReplaced "ab\nc|d\nef" "V \" + <F5>" { held := some "  XY\n" } ==
              some (⟨"ab\n  |XY\nef", linewise "cd\n", false, ""⟩, some "  XY\n") &&
            evilReplaced "ab\nc|d" "V \" + <F5>" { held := some "XY\n" } ==
              some (⟨"ab\n|XY", linewise "cd\n", false, ""⟩, some "XY\n") &&
            evilReplaced "a|b\ncd\nef" "V j \" + <F5>" { held := some "XY" } ==
              some (⟨"|XY\nef", linewise "ab\ncd\n", false, ""⟩, some "XY") },
    { name :=
        "the operator replace with a clipboard model holding no text gives up with nothingToPut, and with one not available with clipboardUnavailable, and the buffer is as it was"
      run :=
        pure <|
          evilGaveUp ((evilReplaced "a|bcd" "v l \" + <F5>").map (·.1)) "ab|cd" Evil.nothingToPut &&
            evilGaveUp ((evilReplaced "a|bcd" "v l \" + <F5>" { available := false }).map (·.1))
              "ab|cd" Evil.clipboardUnavailable &&
            evilGaveUp ((evilReplaced "ab\nc|d\nef" "V \" + <F5>").map (·.1)) "ab\nc|d\nef"
              Evil.nothingToPut },
    { name :=
        "the operator replace is one step of the history: one undo request gives the text from before it"
      run :=
        pure <|
          match replaceDriver "a|bcd" { held := some "XY" } with
          | none => false
          | some driver =>
            let replaced := evilFed driver "v l \" + <F5>"
            evilText replaced == some "aXYd" && evilHistory replaced == some (2, false) &&
              evilText (evilUndone replaced) == some "abcd" },
    { name :=
        "each of evil's ring labels reads back as what made the entry, and a label none of evil's commands gives, the empty one or a kill's, reads as none"
      run :=
        pure <|
          [Evil.Made.yank, .numbered, .small, .numberedSmall, .named].all
              (fun made => Evil.Made.ofTag? made.tag == some made) &&
            Evil.Made.ofTag? "" == none &&
            Evil.Made.ofTag? "kill" == none },
    { name :=
        "a store under a letter keeps Vim's rule for what reads it: a named yank and a named small deletion are read by none of \"0, \"1 to \"9 and \"-, and a named numbered deletion is still numbered, though not small"
      run :=
        pure <|
          Evil.Made.yank.forLetter == .named && Evil.Made.small.forLetter == .named &&
            Evil.Made.numbered.forLetter == .numbered &&
            Evil.Made.numberedSmall.forLetter == .numbered &&
            Evil.Made.named.forLetter == .named &&
            !Evil.Made.named.isNumbered &&
            !Evil.Made.named.isSmall },
    { name :=
        "appending to a letter register: two character-wise texts join with nothing between, and when either is line-wise the result is the old lines then the new, each side whole lines, a character-wise side ending in the line break of a line-wise side that ends in a carriage return and line feed"
      run :=
        pure <|
          let char (text : String) : Register := { text }
          let line (text : String) : Register := { text, linewise := true }
          Evil.appendRegister (char "foo") (char "bar") == char "foobar" &&
            Evil.appendRegister (char "a\nb") (char "c\nd") == char "a\nbc\nd" &&
            Evil.appendRegister (line "a\n") (line "b\n") == line "a\nb\n" &&
            Evil.appendRegister (char "word") (line "line\n") == line "word\nline\n" &&
            Evil.appendRegister (line "line\n") (char "word") == line "line\nword\n" &&
            Evil.appendRegister (char "ab\n") (line "c\n") == line "ab\n\nc\n" &&
            Evil.appendRegister (char "") (line "c\n") == line "\nc\n" &&
            Evil.appendRegister (line "a\r\n") (char "w") == line "a\r\nw\r\n" &&
            Evil.appendRegister (char "w") (line "a\r\n") == line "w\r\na\r\n" &&
            Evil.appendRegister (line "a") (line "b\n") == line "a\nb\n" },
    { name :=
        "Vim's numbering rule: a deletion is numbered when it is line-wise, holds a line feed or was made with one of the motions Vim lists, and small when it is within one line; a one-line deletion with a listed motion is both"
      run :=
        pure <|
          Evil.deletionMade { text := "ab\n", linewise := true } none == .numbered &&
            Evil.deletionMade { text := "a\nb" } (some "word-forward") == .numbered &&
            Evil.deletionMade { text := "ab" } (some "word-forward") == .small &&
            Evil.deletionMade { text := "ab" } (some "right") == .small &&
            Evil.deletionMade { text := "ab" } none == .small &&
            Evil.deletionMade { text := "ab" } (some "search-forward") == .numberedSmall &&
            Evil.deletionMade { text := "ab" } (some "matching-bracket") == .numberedSmall },
    { name :=
        "the names evil knows include \"0, \"1 to \"9, \"-, the letters \"a to \"z and \"A to \"Z, an uppercase one naming its lowercase letter to append to, and not \"10, a letter outside ASCII, two letters or \"!"
      run :=
        pure <|
          Evil.named? "0" == some .lastYank && Evil.named? "1" == some (.numbered 1) &&
            Evil.named? "9" == some (.numbered 9) &&
            Evil.named? "-" == some .smallDelete &&
            Evil.named? "a" == some (.letter 'a' false) &&
            Evil.named? "z" == some (.letter 'z' false) &&
            Evil.named? "A" == some (.letter 'a' true) &&
            Evil.named? "Z" == some (.letter 'z' true) &&
            Evil.named? "10" == none &&
            Evil.named? "é" == none &&
            Evil.named? "ab" == none &&
            Evil.named? "!" == none },
    { name :=
        "the registers read off the ring: \"1 to \"9 count only numbered deletions, newest first, skipping yanks, small deletions, named stores and labels that are not evil's; \"0 is the newest yank and \"- the newest small deletion, a named store being neither"
      run :=
        pure <|
          let ring : KillRing :=
            {
              entries :=
                #[ringEntry "nm" Evil.Made.named.tag, ringEntry "y2" Evil.Made.yank.tag,
                  ringEntry "k" "kill", ringEntry "n2\n" Evil.Made.numbered.tag true,
                  ringEntry "s" Evil.Made.small.tag, ringEntry "ns" Evil.Made.numberedSmall.tag,
                  ringEntry "y1" Evil.Made.yank.tag, ringEntry "e" "",
                  ringEntry "n1\n" Evil.Made.numbered.tag true] }
          Evil.numberedEntry? 1 ring == some { text := "n2\n", linewise := true } &&
            Evil.numberedEntry? 2 ring == some { text := "ns" } &&
            Evil.numberedEntry? 3 ring == some { text := "n1\n", linewise := true } &&
            Evil.numberedEntry? 4 ring == none &&
            Evil.numberedEntry? 0 ring == none &&
            Evil.lastYank? ring == some { text := "y2" } &&
            Evil.smallDelete? ring == some { text := "s" } &&
            Evil.lastYank? {} == none &&
            Evil.smallDelete? {} == none },
    { name :=
        "after three d d in a row, \"1 p, \"2 p and \"3 p put the third, second and first deleted lines"
      run :=
        pure <|
          evilPutsAfter "|one\ntwo\nthree\nend" "d d d d d d \" 1 p \" 2 p \" 3 p" ==
            some "end\nthree\ntwo\n|one" },
    { name := "after y w and then d d, \"0 p puts the yanked word and \"1 p the deleted line"
      run :=
        pure <|
          evilPutsAfter "|one two\nline" "y w j d d \" 0 p" == some "oone| ne two" &&
            evilPutsAfter "|one two\nline" "y w j d d \" 0 p \" 1 p" == some "oone ne two\n|line" },
    { name :=
        "after x on one character, \" - p puts that character, and \"1 still holds the line deleted before"
      run :=
        pure <|
          evilPutsAfter "|abc\nline" "j d d x \" - p" == some "b|ac" &&
            evilPutsAfter "|abc\nline" "j d d x \" - p \" 1 p" == some "bac\n|line" },
    { name :=
        "a deletion within one line by a search is both numbered and small: \"1 and \"- put the same text"
      run :=
        pure <|
          evilPutsAfter "|abcd" "d / c RET \" 1 p" == some "ca|bd" &&
            evilPutsAfter "|abcd" "d / c RET \" - p" == some "ca|bd" },
    { name :=
        "a deletion within one line by a word is small and not numbered: \"- p puts it and \"1 p has nothing to put"
      run :=
        pure <|
          evilPutsAfter "|ab cd" "d w \" - p" == some "cab| d" &&
            ((evilEdited "|ab cd" "d w \" 1 p").map fun left =>
                (left.shown, left.echo.endsWith Evil.nothingToPut)) ==
              some ("|cd", true) },
    { name := "after c c then <Escape>, \"1 p puts the changed line, as a numbered deletion"
      run := pure <| evilPutsAfter "ab\nc|d\nef" "c c <Escape> \" 1 p" == some "ab\n\n|cd\nef" },
    { name :=
        "a change within one line by a word is small and not numbered: after c w then <Escape>, \" - p puts the word and \"1 p has nothing to put"
      run :=
        pure <|
          evilPutsAfter "x |ab cd" "c w <Escape> \" - p" == some "x a|b cd" &&
            ((evilEdited "x |ab cd" "c w <Escape> \" 1 p").map fun left =>
                (left.shown, left.echo.endsWith Evil.nothingToPut)) ==
              some ("x|  cd", true) },
    { name :=
        "a line-wise yank is a yank and not numbered: after y y, \"0 p puts the line and \"1 p has nothing to put"
      run :=
        pure <|
          evilPutsAfter "ab\nc|d\nef" "y y \" 0 p" == some "ab\ncd\n|cd\nef" &&
            ((evilEdited "ab\nc|d\nef" "y y \" 1 p").map fun left =>
                (left.shown, left.echo.endsWith Evil.nothingToPut)) ==
              some ("ab\nc|d\nef", true) },
    { name :=
        "a yank naming \"1 acts as one naming no register: it sets the unnamed register and \"0 p puts it; a deletion naming \"1 is not refused"
      run :=
        pure <|
          evilPutsAfter "|ab cd" "\" 1 y w \" 0 p" == some "aab| b cd" &&
            evilEdited "|ab\ncd" "\" 1 d d" == some ⟨"|cd", linewise "ab\n", false, ""⟩ },
    { name := "with nothing on the ring, \"0 p, \"1 p and \"- p give up with nothingToPut"
      run :=
        pure <|
          evilGaveUp (evilEdited "a|b" "\" 0 p") "a|b" Evil.nothingToPut &&
            evilGaveUp (evilEdited "a|b" "\" 1 p") "a|b" Evil.nothingToPut &&
            evilGaveUp (evilEdited "a|b" "\" - p") "a|b" Evil.nothingToPut },
    { name :=
        "a deletion or a yank that does not name the clipboard leaves the clipboard model holding what it held: d d, x, d w, c w then <Escape>, y y, \" 1 d d, \" a y y, \" a d d and \" A y w"
      run :=
        pure <|
          ["d d", "x", "d w", "c w <Escape>", "y y", "\" 1 d d", "\" a y y", "\" a d d",
                "\" A y w"].all
            fun typed =>
            (evilClipped "ab |cd\nef" typed { held := some "held" }).map (·.2) ==
              some (some "held") },
    { name := "after \" a y w, \" a p puts the yanked word"
      run := pure <| evilPutsAfter "|one two" "\" a y w \" a p" == some "oone| ne two" },
    { name :=
        "\" a y w leaves the word in register a, in the unnamed register, and as the newest ring entry, labelled a named store"
      run :=
        pure <|
          ((evilDriver "|one two").map fun driver =>
              let state := (evilFed driver "\" a y w").loop.state
              (state.register? Evil.unnamed, state.register? "a", state.kills.entries[0]?)) ==
            some
              (some { text := "one " }, some { text := "one " },
                some (ringEntry "one " Evil.Made.named.tag)) },
    { name :=
        "\" A appends to register a: after \" a y y, j and \" A y y, \" a p and p put both lines, line-wise; the unnamed register holds both and the newest ring entry the line \" A y y took"
      run :=
        pure <|
          evilPutsAfter "|ab\ncd\nef" "\" a y y j \" A y y \" a p" == some "ab\ncd\n|ab\ncd\nef" &&
            evilPutsAfter "|ab\ncd\nef" "\" a y y j \" A y y p" == some "ab\ncd\n|ab\ncd\nef" &&
            ((evilDriver "|ab\ncd\nef").map fun driver =>
                let state := (evilFed driver "\" a y y j \" A y y").loop.state
                (state.register? Evil.unnamed, state.register? "a", state.kills.entries[0]?)) ==
              some
                (some { text := "ab\ncd\n", linewise := true },
                  some { text := "ab\ncd\n", linewise := true },
                  some (ringEntry "cd\n" Evil.Made.named.tag true)) },
    { name :=
        "\" A appends a line to a word, a word to a line and a word to a word, as Vim does: a line-wise side makes the result line-wise, and two words join with nothing between"
      run :=
        pure <|
          evilPutsAfter "|ab cd\nef" "\" a y w j \" A y y \" a p" == some "ab cd\nef\n|ab \nef" &&
            evilPutsAfter "|ab cd\nef" "\" a y y w \" A y w \" a p" ==
              some "ab cd\n|ab cd\ncd\nef" &&
            evilPutsAfter "|ab cd ef" "\" a y w w \" A y w \" a p" == some "ab cab cd| d ef" },
    { name :=
        "a lowercase letter replaces what its register held, and an uppercase one onto a register never set sets it"
      run :=
        pure <|
          evilPutsAfter "|ab cd ef" "\" a y w w \" a y w \" a p" == some "ab ccd| d ef" &&
            evilPutsAfter "|one two" "\" A y w \" a p" == some "oone| ne two" },
    { name :=
        "a put from a letter register nothing was set in, or one holding the empty text, gives up with Vim's E353 sentence, naming the register as the call named it, and changes nothing"
      run :=
        pure <|
          let gaveUp (fixture typed shown name : String) : Bool :=
            (evilEdited fixture typed).any fun left =>
              left.shown == shown && !left.insert &&
                left.echo.endsWith (Evil.nothingInRegister name)
          !(Evil.nothingInRegister "a").isEmpty &&
            (Evil.nothingInRegister "a").startsWith "E353: " &&
            evilGaveUp (evilEdited "a|b" "\" a p") "a|b" (Evil.nothingInRegister "a") &&
            evilGaveUp (evilEdited "a|b" "\" A p") "a|b" (Evil.nothingInRegister "A") &&
            evilGaveUp (evilEdited "a|b" "\" a P") "a|b" (Evil.nothingInRegister "a") &&
            gaveUp "|ab" "\" a y h \" a p" "|ab" "a" },
    { name :=
        "a store under a letter keeps Vim's rule by key: a named yank is not \"0, a named line deletion is \"1, and a named one-character deletion is not \"- but is register a"
      run :=
        pure <|
          let gaveUp (fixture typed shown : String) : Bool :=
            (evilEdited fixture typed).any fun left =>
              left.shown == shown && left.echo.endsWith Evil.nothingToPut
          gaveUp "|ab cd" "\" a y w \" 0 p" "|ab cd" &&
            evilPutsAfter "|ab\ncd" "\" a d d \" 1 p" == some "cd\n|ab" &&
            gaveUp "|abc" "\" a x \" - p" "|bc" &&
            evilPutsAfter "|abc" "\" a x \" a p" == some "b|ac" },
    { name :=
        "an append that gives up leaves the letter register as it was: after \" a y y on the last line, \" A 2 d d, with no line below, is cancelled"
      run :=
        pure <|
          ((evilRegistered "ab\ncd\n|ef").map fun driver =>
              (evilFed driver "\" a y y \" A 2 d d").loop.state.register? "a") ==
            some (some { text := "ef\n", linewise := true }) }]

end EvilTest
