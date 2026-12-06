import AgentsApi.View
import AgentsApiTest.Check
import Editor.Config.Packages

/-!
# Model tests: `AgentsApi/View.lean`

`viewChecks`: the extension point `ConversationView` is a choice by name,
the latest of a name chosen, and none for a name nobody registered, read
from what packages register (`Package.registered`); a view that names no
line count shows ten lines of a tool call's output (`outputLines`,
agent-chat-interface phase 3's **criterion 3**, the count named on the
view), and one built with another keeps every other field; a view whose
`listed` is replaced keeps every other field, is handed what to show as
data (`ListedShown`) and gives a row's cells; and the reader's row
rule: `lines` builds a plain description a line feed a line, `terminated`
ends a text that does not end in a line feed with one, keeping every part,
and `rowCount` counts a terminated text's rows; and the fold-key scope
(`scope`), which prefixes each fold's key and changes nothing else; and a
header names no session's name unless it is given one. The
test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open Editor
open AgentsApi
open Editor (RichText Decoration)

/-- A view named `name` whose every field gives the one line `line`. -/
def lineView (name line : String) : ConversationView :=
  let shown := ConversationView.lines #[line]
  { name, header := fun _ => shown, prompt := fun _ _ => shown, message := fun _ _ => shown
    toolCall := fun _ _ => shown, permission := fun _ _ _ _ => shown
    turnEnded := fun _ _ => shown, note := fun _ => shown, queued := fun _ _ => shown
    listed := fun _ _ => #[{ text := line }] }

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
    { name :=
        "a view that names no line count shows ten lines of each text of a tool call's output, and one built from it with another count keeps every other field"
      run := do
        let view := lineView "a" "x"
        let three := { view with outputLines := 3 }
        let call : ToolCall := { id := "call-1" }
        saw
            (view.outputLines == 10 && three.outputLines == 3 && three.name == "a" &&
              (three.toolCall call { limit := some 3 }).text == "x\n" &&
              (three.toolCall call { limit := none }).text == "x\n" &&
              (three.note "").text == "x\n")
            s!"{view.outputLines}, {three.outputLines}" },
    { name :=
        "a view built from another with listed replaced keeps every other field, and its listed is handed what to show as data and gives a row's cells"
      run := do
        let view := lineView "a" "x"
        let record : AgentRecord := { id := 1, agent := "claude-code", location := .local "/w" }
        let cells :=
          { view with
            listed := fun record shown =>
              #[{ text := s!"{record.id}" },
                { text := (shown.permission.getD "-"), face := some ⟨"face"⟩ },
                { text := s!"{shown.running} {shown.age} {shown.branch.isSome}" }] }
        let shown : ListedShown :=
          { running := true, age := some 3, branch := some (.named "b")
            permission := some "Edit" }
        let listed := cells.listed record shown
        let plain := cells.listed record { running := false }
        saw
            (listed.map (·.text) == #["1", "Edit", "true (some 3) true"] &&
              listed.map (·.face) == #[none, some ⟨"face"⟩, none] &&
              plain.map (·.text) == #["1", "-", "false none false"] &&
              (view.listed record { running := true }).map (·.text) == #["x"] &&
              cells.name == "a" &&
              (cells.note "").text == "x\n")
            s!"{listed.map (·.text)}; {plain.map (·.text)}" },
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
        saw (counts == #[2, 2, 0]) s!"{counts}" },
    { name :=
        "scope makes each fold key <scope>: <key> and leaves the text, the spans, the stops, the links, the indents and each fold's range, placeholder and state as they were"
      run := do
        let span : Decoration := { start := 0, stop := 1, face := ⟨"face"⟩ }
        let rich : RichText :=
          { text := "ab\ncd\n", spans := #[span]
            links := #[{ start := 0, stop := 1, target := .url "u" }]
            folds :=
              #[{ start := 0, stop := 2, key := "code 1", text := "…", folded := true },
                { start := 3, stop := 5, key := "heading 1", text := "cd" }]
            stops := #[{ offset := 1, x := 2 }]
            indents := #[{ start := 0, stop := 1, first := 2 }] }
        let inItem := ConversationView.scope "item 3" rich
        saw
            (inItem ==
                { rich with
                  folds :=
                    #[{ start := 0, stop := 2, key := "item 3: code 1", text := "…",
                        folded := true },
                      { start := 3, stop := 5, key := "item 3: heading 1", text := "cd" }] } &&
              ConversationView.scope "header" {} == {})
            s!"{repr inItem}" },
    { name := "a header names no session's name unless it is given one"
      run := do
        let header : Header := { agent := "claude-code", root := "/work/example" }
        let named := { header with name := some "Launcher check" }
        saw (header.name.isNone && named.name == some "Launcher check") s!"{repr named}" }]

end AgentsApiTest
