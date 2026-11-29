import AgentsApi.View
import AgentsApiTest.Check
import Editor.Config.Packages

/-!
# Model tests: `AgentsApi/View.lean`

`viewChecks`: the extension point `ConversationView` is a choice by name,
the latest of a name chosen, and none for a name nobody registered, read
from what packages register (`Package.registered`); and the reader's row
rule: `lines` builds a plain description a line feed a line, `terminated`
ends a text that does not end in a line feed with one, keeping every part,
and `rowCount` counts a terminated text's rows. The test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open Editor
open AgentsApi
open Editor (RichText Decoration)

/-- A view named `name` whose every field gives the one line `line`. -/
def lineView (name line : String) : ConversationView :=
  let shown := ConversationView.lines #[line]
  { name, header := fun _ => shown, prompt := fun _ => shown, message := fun _ => shown
    toolCall := fun _ _ => shown, permission := fun _ _ _ _ => shown
    turnEnded := fun _ _ => shown, note := fun _ => shown, queued := fun _ _ => shown
    listed := fun _ _ => shown }

/-- The views `packages` register, in registration order. -/
def registeredViews (packages : Array Package) : Array ConversationView :=
  packages.flatMap fun package =>
    package.registered.extensions.filterMap fun (key, value) =>
      if key == TypeName.typeName ConversationView then value.get? ConversationView else none

/-- The checks of `AgentsApi/View.lean`. -/
def viewChecks : List Check :=
  [{  name :=
        "the conversation view is a choice by name: the latest view of the default name is chosen, a later view of another name is not, and a name nobody registered has none"
      run := do
        let package (name : String) (views : List ConversationView) : Package :=
          { name, setup := views.forM Extension.add }
        let views :=
          registeredViews
            #[package "a" [lineView ConversationView.defaultName "first"],
              package "b"
                [lineView ConversationView.defaultName "second", lineView "other" "other"]]
        let chosen := (ConversationView.choose views).map fun view => (view.note "").text
        saw
            (views.size == 3 && chosen == some "second\n" &&
              ((ConversationView.choose views "other").map fun view => (view.note "").text) ==
                some "other\n" &&
              (ConversationView.choose views "nobody").isNone)
            s!"registered {views.size}, chosen {chosen}" },
    { name := "lines builds a plain description: each line ended by a line feed, and no parts"
      run := do
        let built := ConversationView.lines #["a", "b"]
        saw (built == { text := "a\nb\n" } && ConversationView.lines #[] == {}) s!"{repr built}" },
    { name :=
        "terminated ends a text that does not end in a line feed with one, leaves one that does and the empty text as they are, and keeps every part"
      run := do
        let span : Decoration := { start := 0, stop := 1, face := ⟨"face"⟩ }
        let parted : RichText :=
          { text := "a", spans := #[span], links := #[{ start := 0, stop := 1, target := .url "u" }]
            folds := #[{ start := 0, stop := 1, key := "k", text := "…" }]
            stops := #[{ offset := 1, x := 2 }],
            indents := #[{ start := 0, stop := 1, first := 2 }] }
        let ended := ConversationView.terminated parted
        saw
            (ended == { parted with text := "a\n" } &&
              ConversationView.terminated { text := "a\n" } == { text := "a\n" } &&
              ConversationView.terminated {} == {})
            s!"{repr ended}" },
    { name :=
        "rowCount is the rows a terminated text shows: 2 for a\nb\n and for a\nb, 0 for the empty text"
      run := do
        let counts :=
          #[ConversationView.rowCount { text := "a\nb\n" },
            ConversationView.rowCount { text := "a\nb" }, ConversationView.rowCount {}]
        saw (counts == #[2, 2, 0]) s!"{counts}" }]

end AgentsApiTest
