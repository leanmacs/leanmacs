import LspApi.Completion
import LspApiTest.Check

/-!
# Model tests: `LspApi/Completion.lean`

`completionChecks`: the protocol's completion items mapped to candidates.
Every `CompletionItemKind` a kind with a word, distinct and non-empty; the
identifier before the cursor, counted in each encoding; the region an
item replaces, its edit range or that identifier; and the candidate an
item comes to for each shape of range. The test driver's root,
`LspApiTest/Model.lean`, runs them.
-/

namespace LspApiTest

open Editor
open LspApi
open LspApi.Completion

/-- The position `character` of the first line. -/
def firstLineAt (character : Nat) : Position :=
  { line := 0, character }

/-- The span of the first line from `start` to `stop`. -/
def firstLineSpan (start stop : Nat) : LspApi.Range :=
  { start := firstLineAt start, stop := firstLineAt stop }

/-- The line before the cursor of the canonical ask: `def y := Array.fo`. -/
def arrayBefore : String :=
  "def y := Array.fo"

/-- The checks of `LspApi/Completion.lean`. -/
def completionChecks : List Check :=
  [{  name :=
        "every CompletionItemKind, 1 to 25, is a kind whose word is not empty, the 25 words distinct and each kind's number its own; 0 and 26 are no kind"
      run := do
        let kinds := (List.range 25).filterMap fun index => Kind.ofNumber? (index + 1)
        let words := kinds.map Kind.word
        saw
            (kinds.length == 25 && words.all (!·.isEmpty) && words.eraseDups.length == 25 &&
              kinds.zipIdx.all (fun (kind, index) => kind.number == index + 1) &&
              (Kind.ofNumber? 0).isNone &&
              (Kind.ofNumber? 26).isNone &&
              (Kind.ofNumber? 3).map Kind.word == some "function" &&
              (Kind.ofNumber? 2).map Kind.word == some "method" &&
              (Kind.ofNumber? 25).map Kind.word == some "type-parameter")
            s!"{words}" },
    { name :=
        "an item with an edit range answers that range as the region it replaces, and its candidate's text is its own over the region it was asked for, the line's text between the range's start and the region's taken off its front"
      run := do
        let identifier := identifierBefore arrayBefore (firstLineAt 17) .utf16
        let item : Item :=
          { label := "Array.foldl", kind := Kind.ofNumber? 3, text := "Array.foldl"
            edit := some (firstLineSpan 9 17), detail := some "(f : β → α → β)"
            documentation := some (.markdown "Folds.") }
        let candidate := item.candidate identifier arrayBefore .utf16
        saw
            (item.replaces identifier == firstLineSpan 9 17 &&
              candidate ==
                some
                  { text := "foldl", label := some "Array.foldl", kind := some "function"
                    annotation := some "(f : β → α → β)",
                    documentation := some (.markdown "Folds.") })
            s!"{repr (item.replaces identifier)} {repr candidate}" },
    { name :=
        "an item whose edit range is the region gives its text; one whose range starts inside the region keeps the region's text before it; one that runs past the cursor, spans lines, ends before the cursor, or starts before the region with text that does not start with the line's text there gives no candidate"
      run := do
        let identifier := identifierBefore arrayBefore (firstLineAt 17) .utf16
        let edited (start stop : Position) (text : String) : Item :=
          { label := text, text, edit := some { start, stop } }
        let exact :=
          (edited (firstLineAt 15) (firstLineAt 17) "foldl").candidate identifier arrayBefore .utf16
        let inside :=
          (edited (firstLineAt 16) (firstLineAt 17) "oldl").candidate identifier arrayBefore .utf16
        let past :=
          (edited (firstLineAt 15) (firstLineAt 18) "foldl").candidate identifier arrayBefore .utf16
        let early :=
          (edited (firstLineAt 15) (firstLineAt 16) "foldl").candidate identifier arrayBefore .utf16
        let spans :=
          (edited { line := 0, character := 15 } { line := 1, character := 17 } "foldl").candidate
            identifier arrayBefore .utf16
        let unlike :=
          (edited (firstLineAt 9) (firstLineAt 17) "List.foldl").candidate identifier arrayBefore
            .utf16
        saw
            (exact.map (·.text) == some "foldl" && (exact.bind (·.label)).isNone &&
              inside.map (·.text) == some "foldl" &&
              inside.bind (·.label) == some "oldl" &&
              past.isNone &&
              early.isNone &&
              spans.isNone &&
              unlike.isNone)
            s!"{repr exact} {repr inside}" },
    { name :=
        "an item without an edit range replaces the identifier before the cursor: after `Array.fo` that is 0:15–0:17, after `Array.` the empty range at the cursor, its candidate's text the item's own and its label none when it is the text"
      run := do
        let identifier := identifierBefore arrayBefore (firstLineAt 17) .utf16
        let dotted := identifierBefore "def y := Array." (firstLineAt 15) .utf16
        let item : Item := { label := "foldl", kind := Kind.ofNumber? 3, text := "foldl" }
        let candidate := item.candidate identifier arrayBefore .utf16
        let afterDot := item.candidate dotted "def y := Array." .utf16
        saw
            (identifier == firstLineSpan 15 17 && item.replaces identifier == identifier &&
              dotted == firstLineSpan 15 15 &&
              candidate == some { text := "foldl", kind := some "function" } &&
              afterDot == some { text := "foldl", kind := some "function" } &&
              identifierBytes arrayBefore == 2 &&
              identifierBytes "def y := Array." == 0)
            s!"{repr identifier} {repr dotted} {repr candidate}" },
    { name :=
        "the identifier before the cursor holds letters, digits, `_`, `'`, `!`, `?` and non-ASCII characters but never `.` nor a space, and is counted in UTF-16 units under utf16 and in bytes under utf8"
      run := do
        -- `α₁` is two characters of two and three bytes, each one UTF-16 unit;
        -- `𝔽` is four bytes and two UTF-16 units. So the identifier is 15
        -- bytes and 10 units, after the 9 of `x := foo.`.
        let before := "x := foo.bar_α₁'?𝔽"
        let bytes := identifierBytes before
        let units := identifierBefore before (firstLineAt 19) .utf16
        let utf8 := identifierBefore before (firstLineAt 24) .utf8
        saw
            (bytes == 15 && units == firstLineSpan 9 19 && utf8 == firstLineSpan 9 24 &&
              identifierBytes "a b" == 1 &&
              identifierBytes "x!" == 2)
            s!"{bytes} {repr units} {repr utf8}" }]

end LspApiTest
