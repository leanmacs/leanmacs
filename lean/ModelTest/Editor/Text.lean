import Editor.Program
import Editor.Test.Models
import Editor.Text
import Editor.Text.Model
import ModelTest.Check

/-!
# Model tests: `Editor/Text.lean`

The model tests of `Editor/Text.lean`: `originChecks` and
`wholeLinesChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The checks of the user's origin (`Origin.user`) and of how a refusal is
described to the user (`TextError.describe`). -/
def originChecks : List Check :=
  [{  name :=
        "the user's origin is not the unattributed one, and a transaction applied with it is traced to an entry by the user"
      run := do
        let command : TextM (Array Attribution) := do
          let text ← createText "ab"
          discard <| text.apply (Transaction.replacing 2 1 1 "xyz") Origin.user
          text.trace 0 5
        return Origin.user != Origin.unattributed &&
            resulted (command.runModel {}).1 ==
              .inr
                #[{ start := 0, stop := 1, author := .earlier 0 },
                  { start := 1, stop := 4, author := .entry 1 Origin.user },
                  { start := 4, stop := 5, author := .earlier 0 }] },
    { name := "every refusal of the text port is described in a few words of its own"
      run :=
        pure
          ([TextError.noSuchText, .badRange, .noSuchSnapshot, .badPosition, .badChange,
                  .badSelection, .unknownRevision, .forgotten, .noSuchMarker, .noInverse,
                  .notInState].map
              TextError.describe ==
            ["no such text", "bad range", "no such snapshot", "bad position", "bad change",
              "bad selection", "unknown revision", "forgotten revision", "no such marker",
              "no inverse", "not in state"]) }]

/-- The whole lines of `initial` from the row `first` through the row `last`,
with `ending` as the buffer's line ending, on the text model. -/
private def wholeLinesOf (initial : String) (first last : Nat) (ending : String) :
    TextError ⊕ WholeLines :=
  let command : TextM WholeLines := do
    let text ← createText initial
    text.wholeLines first last ending
  resulted (command.runModel {}).1

/-- Whether `lines` holds the offsets and text given. -/
private def holds (lines : TextError ⊕ WholeLines) (start content stop cut : Nat) (final : Bool)
    (taken : String) : Bool :=
  match lines with
  | .inr lines =>
    lines.start == start && lines.content == content && lines.stop == stop && lines.cut == cut &&
      lines.final == final &&
      lines.taken == taken
  | .inl _ => false

/-- The checks of a text's whole lines (`TextId.wholeLines`): which bytes go
when they are deleted, and the text they hold as a line-wise entry. -/
def wholeLinesChecks : List Check :=
  [{  name :=
        "lines followed by a line run through their last line break, and are deleted from their first line's start"
      run := pure (holds (wholeLinesOf "a\nb\nc" 0 1 "\n") 0 3 4 0 false "a\nb\n") },
    { name :=
        "a text's last line with a final line break keeps the line break before it, and holds its own"
      run := pure (holds (wholeLinesOf "a\nb\n" 1 1 "\r\n") 2 3 4 2 true "b\n") },
    { name :=
        "a text's last line with no line break is deleted with the line break before it, and holds the buffer's line ending"
      run := pure (holds (wholeLinesOf "a\nb" 1 1 "\n") 2 3 3 1 true "b\n") },
    { name :=
        "in a CRLF text the line break before a bare last line goes whole, and the lines hold a CRLF"
      run := pure (holds (wholeLinesOf "a\r\nb\r\nc" 1 2 "\r\n") 3 7 7 1 true "b\r\nc\r\n") },
    { name :=
        "the only line, with no line break, is deleted from the text's start, and holds the buffer's line ending"
      run := pure (holds (wholeLinesOf "ab" 0 0 "\r\n") 0 2 2 0 true "ab\r\n") },
    { name := "the empty text is one line that covers nothing and holds the buffer's line ending"
      run := pure (holds (wholeLinesOf "" 0 0 "\n") 0 0 0 0 true "\n") }]

end ModelTest
