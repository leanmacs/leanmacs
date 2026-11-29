import Acp.Conversation.View
import AcpTest.Check
import AgentsApiTest.Contract
import Editor.Face.Vocabulary
import Editor.RichText

/-!
# Model tests: `Acp/Conversation/View.lean`

`defaultViewChecks`: the default view's faces and its Markdown, pure. Each
header field (the agent, the root, the title, the mode and the usage) has
one span of its own named face over exactly its value, before any report
and after, the header's text byte for byte the four rows it was; a turn's
end is one row under the turn-marker face; every face the view draws is in
the core's vocabulary; a message is exactly the rendered description it is
handed (agent-chat-interface phase 2's **criterion 1**, acp's half); and a
prompt is that same description behind `> ` (**criterion 2**, acp's half).
The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Conversation
open Editor (RichText FaceName)

/-- A header with every field set: a title, a mode one offered mode names,
and a usage with its cost. -/
def fullHeader : Header :=
  { agent := "claude-code", root := "/work/example", title := some "Example title"
    mode := some "mode-ask", modes := Contract.modes
    usage := some { used := 1200, size := 200000, cost := some ("0.01", "USD") } }

/-- The header's five faces, in the order of its fields. -/
def headerFaces : Array FaceName :=
  #[agentFace, rootFace, titleFace, modeFace, usageFace]

/-- The byte range of the first place `needle` is in `text`, or `(0, 0)`. -/
def rangeOf (text needle : String) : Nat × Nat :=
  match text.splitOn needle with
  | before :: _ :: _ =>
    let start := before.utf8ByteSize
    (start, start + needle.utf8ByteSize)
  | _ => (0, 0)

/-- The ranges of `rich`'s spans in `face`. -/
def rangesIn (rich : RichText) (face : FaceName) : Array (Nat × Nat) :=
  (rich.spans.filter (·.face == face)).map fun span => (span.start, span.stop)

/-- A rendered description as the core gives a message's: a span of the
prose face and one of the code-block face, an align-to stop, a link and a
fold. -/
def cannedRendered : RichText :=
  { text := "Some prose.\n\nfn x() {}", spans :=
      #[{ start := 0, stop := 11, face := ⟨"text.prose"⟩ },
        { start := 13, stop := 22, face := ⟨"text.code-block"⟩ }]
    stops := #[{ offset := 5, x := 40 }]
    links := #[{ start := 0, stop := 4, target := .url "https://example.invalid/x" }]
    folds := #[{ start := 13, stop := 22, key := "code 1", text := "rust, 1 line" }] }

/-- The checks of the default view's faces and Markdown. -/
def defaultViewChecks : List Check :=
  [{  name :=
        "each header field, the agent, the root, the title, the mode and the usage, has exactly one span of its own face over exactly its value, the five faces distinct and none the prose face"
      run := do
        let rich := defaultView.header fullHeader
        let values :=
          #["claude-code", "/work/example", "Example title", "Ask (mode-ask)",
            "1200 of 200000, 0.01 USD"]
        let exact :=
          (headerFaces.zip values).all fun (face, value) =>
            rangesIn rich face == #[rangeOf rich.text value]
        let distinct :=
          headerFaces.all fun face => (headerFaces.filter (· == face)).size == 1
        saw
            (exact && distinct && !headerFaces.contains ⟨"text.prose"⟩ &&
              rich.spans.size == 5)
            s!"{repr rich}" },
    { name :=
        "before any report the header's title span covers (untitled) and its mode and usage spans each cover -"
      run := do
        let rich := defaultView.header { agent := "claude-code", root := "/work/example" }
        let dash (face : FaceName) (row : String) : Bool :=
          let (start, _) := rangeOf rich.text row
          rangesIn rich face == #[(start + row.utf8ByteSize - 1, start + row.utf8ByteSize)]
        saw
            (rangesIn rich titleFace == #[rangeOf rich.text "(untitled)"] &&
              dash modeFace "mode: -" &&
              dash usageFace "usage: -")
            s!"{repr rich}" },
    { name := "the header's text is its four rows, byte for byte"
      run := do
        let text := (defaultView.header fullHeader).text
        saw
            (text ==
              "claude-code in /work/example\ntitle: Example title\nmode: Ask (mode-ask)\nusage: 1200 of 200000, 0.01 USD\n")
            text },
    { name := "a turn's end is its one row, under one span of the turn-marker face over that row"
      run := do
        let rich := defaultView.turnEnded 1 "end_turn"
        saw
            (rich.text == "-- turn 1: end_turn\n" &&
              rich.spans == #[{ start := 0, stop := 19, face := turnFace }])
            s!"{repr rich}" },
    { name := "every face the default view draws is in the core's face vocabulary"
      run := do
        let drawn :=
          (defaultView.header fullHeader).spans ++
              (defaultView.header { agent := "a", root := "/" }).spans ++
            (defaultView.turnEnded 2 "cancelled").spans
        saw (!drawn.isEmpty && drawn.all (Editor.Face.vocabularyNames.contains ·.face))
            s!"{repr drawn}" },
    { name :=
        "a message is exactly the rendered description it is handed: its prose and code-block spans, its stop, its link and its fold"
      run := do
        let shown := defaultView.message "Some prose.\n\n```rust\nfn x() {}\n```" cannedRendered
        saw (shown == cannedRendered) s!"{repr shown}" },
    { name :=
        "a prompt is the same rendered description a message is handed, behind the marker > : every part moved two bytes on"
      run := do
        let shown := defaultView.prompt "Some prose." cannedRendered
        saw (shown == ({ text := "> " } : RichText).append cannedRendered &&
              shown.text == "> " ++ cannedRendered.text &&
              shown.links == #[{ start := 2, stop := 6, target := .url "https://example.invalid/x" }])
            s!"{repr shown}" }]

end AcpTest
