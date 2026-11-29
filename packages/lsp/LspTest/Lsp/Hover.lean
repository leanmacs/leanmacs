import Lsp.Hover
import LspTest.Check
import LspTest.Support.Hover
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Hover.lean`

`hoverChecks`: the float's text of a hover's markdown, its code fences in
`text.code-block` and the rest as written; how an answer is matched to the
hover kept, whichever of the sender's number and the answer comes first;
what a matched answer comes to, dropped when the cursor moved; and the
store read back. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Lsp.Hover

/-- The spans of `floatText markdown`, each as its start and stop. -/
def codeSpans (markdown : String) : Array (Nat × Nat) :=
  (floatText markdown).2.map fun span => (span.start, span.stop)

/-- Whether every span of `floatText markdown` is in `text.code-block`. -/
def allCode (markdown : String) : Bool :=
  (floatText markdown).2.all (·.face == codeFace)

/-- The checks of the hover's pure rules. -/
def hoverChecks : List Check :=
  let pending : Pending :=
    { ticket := 2, key := leanKey, run := 1, view := 0, buffer := 1, offset := 4, revision := 3 }
  let asked : Pending := { pending with request := some 5 }
  let same : Lsp.Float.Source := { buffer := 1, offset := 4, revision := 3 }
  [{  name :=
        "a Lean hover floats its signature in text.code-block, its fence lines dropped, then the rule and the documentation as written"
      run :=
        let (text, spans) := floatText foldlHover
        saw
          (text == s!"{foldlSignature}\n***\nFolds an operation over an array." &&
            spans.map (fun span => (span.start, span.stop, span.face)) ==
              #[(0, foldlSignature.utf8ByteSize, codeFace)])
          s!"{text.quote}; {codeSpans foldlHover}" },
    { name := "a tilde fence is a fence, its info string ignored"
      run :=
        pure <|
          floatText "~~~ lean extra\nx : Nat\n~~~" ==
            ("x : Nat", #[{ start := 0, stop := 7, face := codeFace }]) },
    { name := "a four-backtick fence is not closed by three backticks, and is by four"
      run :=
        pure <|
          floatText "````\na\n```\nb\n````\nc" ==
            ("a\n```\nb\nc",
              #[{ start := 0, stop := 1, face := codeFace },
                { start := 2, stop := 5, face := codeFace },
                { start := 6, stop := 7, face := codeFace }]) },
    { name := "an unclosed fence runs to the end, and up to three spaces may open and close one"
      run :=
        pure <|
          floatText "intro\n```\nx\ny" ==
              ("intro\nx\ny",
                #[{ start := 6, stop := 7, face := codeFace },
                  { start := 8, stop := 9, face := codeFace }]) &&
            floatText "   ```\nx\n   ```  \ndone" ==
              ("x\ndone", #[{ start := 0, stop := 1, face := codeFace }]) &&
            (floatText "    ```\nx").2.isEmpty },
    { name := "two blocks joined by a blank line, as the crate joins an array, give two spans"
      run :=
        pure <|
          floatText "```lean\na : Nat\n```\n\n```lean\nb : Int\n```" ==
            ("a : Nat\n\nb : Int",
              #[{ start := 0, stop := 7, face := codeFace },
                { start := 9, stop := 16, face := codeFace }]) },
    { name := "an empty line inside a fence has no span"
      run :=
        pure <|
          floatText "```\na\n\nb\n```" ==
            ("a\n\nb",
              #[{ start := 0, stop := 1, face := codeFace },
                { start := 3, stop := 4, face := codeFace }]) },
    { name := "blank lines at the start and the end are dropped, and the spans shifted to match"
      run :=
        pure <|
          floatText "\n  \n```\nβ → α\n```\n\n \n" ==
            ("β → α", #[{ start := 0, stop := "β → α".utf8ByteSize, face := codeFace }]) },
    { name := "an empty answer, one of blank lines and an empty fence are all empty"
      run :=
        pure <|
          floatText "" == ("", #[]) && floatText "  \n\n" == ("", #[]) &&
            floatText "```\n```" == ("", #[]) },
    { name := "markdown with no fence is kept verbatim, with no spans"
      run :=
        pure <|
          floatText "**bold** and `code`\n***\n- item" ==
              ("**bold** and `code`\n***\n- item", #[]) &&
            allCode foldlHover },
    { name := "the sender's number, then the answer of that number, takes the answer"
      run :=
        pure <|
          let (now, taken) := pending.asked 2 5
          now == asked && taken.isNone &&
            asked.answered leanKey 1 5 "x : Nat" == (asked, some "x : Nat") },
    { name := "the answer, then the sender's number, takes the answer from those kept early"
      run :=
        pure <|
          let (early, none') := pending.answered leanKey 1 5 "x : Nat"
          let (now, taken) := early.asked 2 5
          early.early == #[(5, "x : Nat")] && none'.isNone && taken == some "x : Nat" &&
            now.early.isEmpty &&
            now.request == some 5 },
    { name := "once asked, an answer of another number is a withdrawn hover's, and is dropped"
      run := pure <| asked.answered leanKey 1 4 "old" == (asked, none) },
    { name := "an answer of another session's key or run changes nothing"
      run :=
        pure <|
          asked.answered { leanKey with root := "/other" } 1 5 "x" == (asked, none) &&
            asked.answered leanKey 2 5 "x" == (asked, none) &&
            pending.answered leanKey 2 5 "x" == (pending, none) },
    { name := "the sender's number of another ticket changes nothing, its hover replaced"
      run := pure <| pending.asked 1 5 == (pending, none) },
    { name := "the early answers keep the last four"
      run :=
        pure <|
          let kept :=
            (List.range 6).foldl (fun held index => (held.answered leanKey 1 index s!"a{index}").1)
              pending
          kept.early == #[(2, "a2"), (3, "a3"), (4, "a4"), (5, "a5")] },
    { name := "the sender's number drops the early answers of other numbers"
      run :=
        pure <|
          let (early, _) := pending.answered leanKey 1 4 "old"
          let (now, taken) := early.asked 2 5
          taken.isNone && now.early.isEmpty && now.request == some 5 },
    { name := "an answer at the same cursor floats; with blank text it says nothing is there"
      run :=
        pure <|
          verdict pending (some same) foldlHover ==
              .float (floatText foldlHover).1 (floatText foldlHover).2 &&
            verdict pending (some same) " \n" == .nothing },
    { name :=
        "an answer after the cursor moved, the text changed, the window shows another buffer or is gone is dropped, even an empty one"
      run :=
        pure <|
          verdict pending (some { same with offset := 5 }) foldlHover == .drop &&
            verdict pending (some { same with revision := 4 }) foldlHover == .drop &&
            verdict pending (some { same with buffer := 9 }) foldlHover == .drop &&
            verdict pending none foldlHover == .drop &&
            verdict pending (some { same with offset := 5 }) "" == .drop },
    { name := "what is kept of the hovers is read back, and a tree not written is none"
      run :=
        pure <|
          let held : Kept :=
            { next := 7, pending := some { asked with early := #[(3, "a\nb"), (4, "")] } }
          store.decode (store.encode held) == some held &&
            store.decode (store.encode {}) == some {} &&
            store.decode (store.encode { next := 2, pending := some pending }) ==
              some { next := 2, pending := some pending } &&
            store.decode (.str "x") == none }]

end LspTest
