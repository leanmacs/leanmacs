import Editor.Markdown.Fenced
import ModelTest.Check

/-!
# Model tests: `Editor/Markdown/Fenced.lean`

The model tests of `Editor/Markdown/Fenced.lean`: `fencedChecks`. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Markdown.Fenced

/-- The checks of a language server's markdown as a float's text
(`Editor/Markdown/Fenced.lean`): its code fences dropped and their lines in
`text.code-block`, the rest as written, blank lines at the ends dropped. -/
def fencedChecks : List Check :=
  [{  name := "a tilde fence is a fence, its info string ignored"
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
    { name := "two blocks joined by a blank line, as a server joins an array, give two spans"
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
    { name := "an empty text, one of blank lines and an empty fence are all empty"
      run :=
        pure <|
          floatText "" == ("", #[]) && floatText "  \n\n" == ("", #[]) &&
            floatText "```\n```" == ("", #[]) },
    { name := "markdown with no fence is kept verbatim, with no spans"
      run :=
        pure <|
          floatText "**bold** and `code`\n***\n- item" ==
            ("**bold** and `code`\n***\n- item", #[]) },
    { name := "the code face is the core's code block"
      run := pure <| codeFace == ⟨"text.code-block"⟩ }]

end ModelTest
