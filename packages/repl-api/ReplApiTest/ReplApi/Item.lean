import ReplApi.Item
import ReplApiTest.Check

/-!
# Model tests: `ReplApi/Item.lean`

`itemChecks`: an item's content, appended to as a stream when it is plain
text or Markdown and never when it is rich text, and an item of rich
content, a fold with a placeholder and a span that runs a command with
arguments, equal only to itself. The test driver's root,
`ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi

/-- A rich-text description of a tool call, `run tests`, folded behind the
placeholder `run tests (folded)`, with its title in a face and a span whose
target runs `fake-run` with `call-1` and `2`. -/
def richCall : Editor.RichText :=
  { text := "run tests\nok\n"
    spans := #[{ start := 0, stop := 9, face := ⟨"repl.title"⟩ }]
    folds :=
      #[{ start := 10, stop := 13, key := "call-1", text := "run tests (folded)", folded := true }]
    links :=
      #[{ start := 0, stop := 9
          target := .command { command := "fake-run", arguments := [.str "call-1", .nat 2] } }] }

/-- The checks of an item and its content. -/
def itemChecks : List Check :=
  [{  name := "appending to plain text extends its text"
      run := do
        let appended := (Content.plain "1 +").append " 1"
        saw (appended == .plain "1 + 1") (repr appended).pretty },
    { name := "appending to Markdown extends its source"
      run := do
        let appended := (Content.markdown "# Res").append "ult"
        saw (appended == .markdown "# Result") (repr appended).pretty },
    { name :=
        "plain text and Markdown are appendable, and rich text is not, so an append leaves it as it was"
      run := do
        let rich := Content.rich richCall
        saw
            ((Content.plain "").appendable && (Content.markdown "").appendable &&
              !rich.appendable &&
              rich.append "more" == rich)
            (repr (rich.append "more")).pretty },
    { name :=
        "an item of rich content, a fold with its placeholder and a span that runs a command with arguments, is equal to itself and not to the same item unfolded or running other arguments"
      run := do
        let item : Item := { id := "call-1", kind := .note, content := .rich richCall }
        let unfolded : Item :=
          { item with
            content :=
              .rich { richCall with folds := richCall.folds.map ({ · with folded := false }) } }
        let otherArguments : Item :=
          { item with
            content :=
              .rich
                { richCall with
                  links :=
                    #[{ start := 0, stop := 9
                        target :=
                          .command
                            { command := "fake-run", arguments := [.str "call-1", .nat 3] } }] } }
        saw (item == item && item != unfolded && item != otherArguments) (repr item).pretty }]

end ReplApiTest
