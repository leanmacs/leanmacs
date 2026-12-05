import Acp.Conversation.References
import Acp.Conversation.View
import AcpTest.Check
import AcpTest.Support.View
import AgentsApiTest.Contract
import AgentsApiTest.Fake
import Editor.Face.Vocabulary
import Editor.RichText

/-!
# Model tests: `Acp/Conversation/View.lean`

`defaultViewChecks`: the default view's faces, its Markdown, its tool calls
and its permission requests, pure. Each
header field (the agent, the root, the title, the mode and the usage) has
one span of its own named face over exactly its value, before any report
and after, the header's text byte for byte the four rows it was, and with
a session's item its label's row after the title's, and with a user's
name for the session its row after the title's, before the item's; a
listed session's
row names its item's label after its workspace, and one with no item is
as it was; a turn's
end is one row under the turn-marker face; every face the view draws is in
the core's vocabulary; a message is exactly the rendered description it is
handed (agent-chat-interface phase 2's **criterion 1**, acp's half); and a
prompt is that same description behind `> ` (**criterion 2**, acp's half).

Phase 3's, acp's halves:

- **criterion 1**: a tool call is all its rows under one fold, keyed
  `tool call`, folded, its placeholder the folded summary row, which is
  the unfolded summary row with `[+]` for `[-]`, wherever the call is;
- **criterion 2**: its content is under one span of the tool-output face,
  and text that reads as Markdown is shown verbatim, in no markup face;
- **criterion 3**: a text longer than the limit shows that many lines and a
  row of the hidden count, and with no limit all of them;
- **criterion 4**: that row is a link to `agent-show-output` for the call;
- **criterion 5**: a diff's path, removed and added lines are in the diff
  faces, drawn over the tool-output span, and a diff is never truncated;
- **criterion 6**: the call's location is a `.location` link over its place
  text, on its line, and none for a relative path, never a URL;
- **criterion 8**: a pending request's option names are links that run
  `agent-answer` with the request's ticket and the option's id, and an
  answered, withdrawn or closed one has none.

Phase 6's, acp's half of **criterion 3**: an unfolded call's output text
rows link their `path:line` references, a grep line's among them, resolved
against the root it is handed, and a URL as the guarded open-url command,
while its summary row's relative location, its diff's rows and its
hidden-lines row link nothing new.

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
  { text := "Some prose.\n\nfn x() {}",
    spans :=
      #[{ start := 0, stop := 11, face := ⟨"text.prose"⟩ },
        { start := 13, stop := 22, face := ⟨"text.code-block"⟩ }]
    stops := #[{ offset := 5, x := 40 }]
    links := #[{ start := 0, stop := 4, target := .url "https://example.invalid/x" }]
    folds := #[{ start := 13, stop := 22, key := "code 1", text := "rust, 1 line" }] }

/-- A read whose output reads as Markdown. -/
def markdownRead : ToolCall :=
  { id := "call-read-1", title := "Read", kind := "read", status := "completed"
    content := #[.text "**bold** # x"] }

/-- The edit of the fake's conversation, at line 3 of its file. -/
def placedEdit : ToolCall :=
  { Fake.editCompleted with locations := #[(Fake.notesPath, some 3)] }

/-- The edit at line 3 of a relative path. -/
def relativeEdit : ToolCall :=
  { Fake.editCompleted with locations := #[("notes.txt", some 3)] }

/-- The rows of `rich`'s text after its first, each without its line feed. -/
def contentRows (rich : RichText) : List String :=
  ((rich.text.splitOn "\n").drop 1).dropLast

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
        let distinct := headerFaces.all fun face => (headerFaces.filter (· == face)).size == 1
        saw (exact && distinct && !headerFaces.contains ⟨"text.prose"⟩ && rich.spans.size == 5)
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
    { name :=
        "a header with a session's item shows its label in a row of its own after the title's, byte for byte, in no face"
      run := do
        let rich :=
          defaultView.header
            { fullHeader with
              item := some { reference := "rdm:task/example", label := "Example task" } }
        saw
            (rich.text ==
                "claude-code in /work/example\ntitle: Example title\nitem: Example task\nmode: Ask (mode-ask)\nusage: 1200 of 200000, 0.01 USD\n" &&
              rich.spans.size == 5)
            rich.text },
    { name :=
        "a header with a user's name for the session shows it in a row of its own after the title's and before the item's, byte for byte, in no face"
      run := do
        let named := defaultView.header { fullHeader with name := some "Launcher check" }
        let both :=
          defaultView.header
            { fullHeader with
              name := some "Launcher check"
              item := some { reference := "rdm:task/example", label := "Example task" } }
        saw
            (named.text ==
                "claude-code in /work/example\ntitle: Example title\nname: Launcher check\nmode: Ask (mode-ask)\nusage: 1200 of 200000, 0.01 USD\n" &&
              named.spans.size == 5 &&
              both.text ==
                "claude-code in /work/example\ntitle: Example title\nname: Launcher check\nitem: Example task\nmode: Ask (mode-ask)\nusage: 1200 of 200000, 0.01 USD\n")
            s!"{named.text}; {both.text}" },
    { name :=
        "a listed session's row names its item's label after its workspace, and a session with no item is listed as it was"
      run := do
        let record : AgentRecord :=
          { id := 1, agent := "claude-code", location := .local "/work/example"
            sessionId := some "sess-0001" }
        let withItem :=
          Acp.Conversation.listedRow
            { record with
              item := some { reference := "rdm:task/example", label := "Example task" } }
            true
        let without := Acp.Conversation.listedRow record true
        saw
            (withItem ==
                "1 claude-code 1: idle, nothing in flight — claude-code in /work/example, item Example task, session sess-0001" &&
              without ==
                "1 claude-code 1: idle, nothing in flight — claude-code in /work/example, session sess-0001")
            s!"{withItem}; {without}" },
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
            (defaultView.turnEnded 2 "cancelled").spans ++
            (defaultView.toolCall Fake.editCompleted { limit := some 10 }).spans ++
            (defaultView.toolCall (printed 25) { limit := some 10 }).spans
        let faces := drawn.map (·.face)
        saw
            (!drawn.isEmpty && drawn.all (Editor.Face.vocabularyNames.contains ·.face) &&
              [toolOutputFace, diffHeaderFace, removedFace, addedFace].all faces.contains)
            s!"{repr drawn}" },
    { name :=
        "a tool call is all its rows under exactly one fold from its start to its end, keyed tool call and folded, whose placeholder is its folded summary row"
      run := do
        let rich := defaultView.toolCall Fake.editCompleted { limit := some 10 }
        saw
            (rich.text ==
                "[-] edit: Edit notes.txt (completed) /work/example/notes.txt\n  /work/example/notes.txt\n      alpha\n    - beta\n    + gamma\n" &&
              rich.folds ==
                #[{ start := 0, stop := rich.text.utf8ByteSize, key := toolCallKey
                    text := callRow Fake.editCompleted true, folded := true }] &&
              toolCallKey == "tool call" &&
              callRow Fake.editCompleted true ==
                "[+] edit: Edit notes.txt (completed) /work/example/notes.txt")
            s!"{repr rich}" },
    { name :=
        "a tool call's folded placeholder is its unfolded summary row with [+] for [-], with no location, at an absolute path, on a line and at a relative path"
      run := do
        let calls := [Fake.editCompleted, placedEdit, relativeEdit, printed 25, markdownRead]
        let rows :=
          calls.map fun call =>
            let rich := defaultView.toolCall call { limit := some 10 }
            (((rich.text.splitOn "\n").head?).getD "", ((rich.folds[0]?).map (·.text)).getD "")
        saw
            (rows.all fun (summary, placeholder) =>
              let rest := toString (summary.drop 4)
              summary == "[-] " ++ rest && placeholder == "[+] " ++ rest)
            s!"{rows}" },
    { name :=
        "an unfolded tool call's content is under one span of the tool-output face from its second row to its end, and output that reads as Markdown is shown verbatim in no markup face"
      run := do
        let rich := defaultView.toolCall markdownRead { limit := some 10 }
        let summary := "[-] read: Read (completed)\n"
        let edit := defaultView.toolCall Fake.editCompleted { limit := some 10 }
        let editSummary := "[-] edit: Edit notes.txt (completed) /work/example/notes.txt\n"
        saw
            (rich.text == summary ++ "  **bold** # x\n" &&
              rangesIn rich toolOutputFace == #[(summary.utf8ByteSize, rich.text.utf8ByteSize)] &&
              !rich.spans.any (·.face.name.startsWith "text.") &&
              rangesIn edit toolOutputFace == #[(editSummary.utf8ByteSize, edit.text.utf8ByteSize)])
            s!"{repr rich}" },
    { name :=
        "a text of a tool call's output longer than the limit shows its first lines up to the limit and then a row of the hidden count; with the limit at its length, or no limit, all of it"
      run := do
        let rows (n : Nat) (limit : Option Nat) :=
          contentRows (defaultView.toolCall (printed n) { limit })
        let numbered (n : Nat) := (List.range n).map fun index => s!"  line {index + 1}"
        saw
            (rows 25 (some 10) == numbered 10 ++ ["  (15 more lines)"] &&
              rows 25 (some 25) == numbered 25 &&
              rows 25 none == numbered 25 &&
              rows 26 (some 25) == numbered 25 ++ ["  (1 more line)"] &&
              rows 3 (some 10) == numbered 3)
            s!"{rows 25 (some 10)}" },
    { name :=
        "the hidden-count row is one link over exactly that row's bytes, but for its line feed, to agent-show-output for the call"
      run := do
        let rich := defaultView.toolCall (printed 25) { limit := some 10 }
        saw
            (rich.links ==
                #[{ start := (rangeOf rich.text "  (15 more lines)").1
                    stop := (rangeOf rich.text "  (15 more lines)").2
                    target :=
                      .command
                        { command := showOutputName, arguments := [.str "call-bash-2"] } }] &&
              showOutputName == "agent-show-output" &&
              (defaultView.toolCall (printed 25) { limit := none }).links.isEmpty)
            s!"{repr rich.links}" },
    { name :=
        "a diff's path is in the header face, its removed and added lines in their faces from their marks, its context in none, each drawn over the tool-output span, and a diff is shown whole whatever the limit"
      run := do
        let rich := defaultView.toolCall Fake.editCompleted { limit := some 10 }
        let header :=
          "[-] edit: Edit notes.txt (completed) /work/example/notes.txt\n  ".utf8ByteSize
        let diffFaces := [diffHeaderFace, removedFace, addedFace]
        let context := rangeOf rich.text "      alpha"
        let indexOf (face : FaceName) := rich.spans.findIdx? (·.face == face)
        let old := numberedLines 30
        let new := String.join ((List.range 30).map fun index => s!"changed {index + 1}\n")
        let big : ToolCall :=
          { Fake.editCompleted with content := #[.diff Fake.notesPath (some old) new] }
        let bigRows := contentRows (defaultView.toolCall big { limit := some 10 })
        saw
            (rangesIn rich diffHeaderFace == #[(header, header + Fake.notesPath.utf8ByteSize)] &&
              rangesIn rich removedFace == #[rangeOf rich.text "- beta"] &&
              rangesIn rich addedFace == #[rangeOf rich.text "+ gamma"] &&
              !rich.spans.any
                  (fun span =>
                    diffFaces.contains span.face && span.start < context.2 &&
                      context.1 < span.stop) &&
              diffFaces.all
                (fun face =>
                  match indexOf toolOutputFace, indexOf face with
                  | some output, some drawn => output < drawn
                  | _, _ => false) &&
              bigRows.length == 61 &&
              !bigRows.any (·.endsWith "more lines)"))
            s!"{repr rich.spans}" },
    { name :=
        "a tool call's target is its first location's file on its line, from 1, at row 0 with no line or line 0, and none for a relative path"
      run := do
        saw
            (callTarget placedEdit == some (.location "/work/example/notes.txt" 2 0) &&
              callTarget Fake.editCompleted == some (.location "/work/example/notes.txt" 0 0) &&
              callTarget { placedEdit with locations := #[(Fake.notesPath, some 0)] } ==
                some (.location "/work/example/notes.txt" 0 0) &&
              callTarget relativeEdit == none &&
              callTarget (printed 1) == none)
            s!"{repr (callTarget placedEdit)}" },
    { name :=
        "an unfolded tool call's summary row has one link, over exactly its place text, to that target; a call at a relative path has none, and no call's link is a URL"
      run := do
        let rich := defaultView.toolCall placedEdit { limit := some 10 }
        let place := rangeOf rich.text "/work/example/notes.txt:3"
        let calls := [placedEdit, relativeEdit, Fake.editCompleted, printed 25, markdownRead]
        let urls :=
          calls.any fun call =>
            (defaultView.toolCall call { limit := some 10 }).links.any fun link =>
              match link.target with
              | .url _ => true
              | _ => false
        saw
            (rich.links ==
                #[{ start := place.1, stop := place.2
                    target := .location "/work/example/notes.txt" 2 0 }] &&
              place.1 <
                "[-] edit: Edit notes.txt (completed) /work/example/notes.txt:3".utf8ByteSize &&
              (defaultView.toolCall relativeEdit { limit := some 10 }).links.isEmpty &&
              !urls)
            s!"{repr rich.links}" },
    { name :=
        "an unfolded call's output text rows link their path:line references, resolved against the root, and a URL guarded; its summary row's relative location, diff rows and hidden-lines row link nothing new"
      run := do
        let call : ToolCall :=
          { id := "call-out-1", title := "Search", kind := "search", status := "completed"
            locations := #[("notes.txt", some 3)]
            content :=
              #[.text "notes.txt:3: gamma\nsrc/v.rs:2:fn view() {}\nhttps://x.y/a\n",
                .diff "/work/example/src/v.rs" (some "x src/v.rs:3\n") "y src/v.rs:4\n"] }
        let shown : ToolCallShown := { limit := some 10, root := some "/work/example" }
        let rich := defaultView.toolCall call shown
        let at_ (rowText target : String) (link : Editor.LinkTarget) : Editor.Link :=
          let start := (rangeOf rich.text rowText).1 + 2
          { start, stop := start + target.utf8ByteSize, target := link }
        let expected : Array Editor.Link :=
          #[at_ "  notes.txt:3: gamma" "notes.txt:3" (.location "/work/example/notes.txt" 2 0),
            at_ "  src/v.rs:2:fn" "src/v.rs:2" (.location "/work/example/src/v.rs" 1 0),
            at_ "  https://x.y/a" "https://x.y/a"
              (.command
                { command := Acp.Conversation.References.openUrlName
                  arguments := [.str "https://x.y/a"] })]
        let cut := defaultView.toolCall call { shown with limit := some 1 }
        let cutFirst :=
          let start := (rangeOf cut.text "  notes.txt:3: gamma").1 + 2
          ({  start, stop := start + "notes.txt:3".utf8ByteSize
              target := .location "/work/example/notes.txt" 2 0 } : Editor.Link)
        let hidden := rangeOf cut.text "  (2 more lines)"
        saw
            (rich.links == expected &&
              cut.links ==
                #[cutFirst,
                  { start := hidden.1, stop := hidden.2
                    target :=
                      .command { command := showOutputName, arguments := [.str "call-out-1"] } }])
            s!"{repr rich.links}; {repr cut.links}" },
    { name :=
        "a pending permission request's option names are each one link over exactly the name, running agent-answer with the request's ticket and the option's id as one argument, in option order"
      run := do
        let rich := defaultView.permission 1 Fake.editAsked Fake.adapterOptions .pending
        let opening := "? permission 1: Edit notes.txt ["
        let after (before name : String) : Nat × Nat :=
          (before.utf8ByteSize, before.utf8ByteSize + name.utf8ByteSize)
        let answer (id : String) : Editor.LinkTarget :=
          .command { command := answerName, arguments := [.nat 1, .str id] }
        let expected :=
          #[(after opening "Yes", answer "allow-once"),
            (after (opening ++ "Yes, ") "Yes, for this session", answer "allow-session"),
            (after (opening ++ "Yes, Yes, for this session, ") "No", answer "reject")]
        let spaced :=
          defaultView.permission 2 Fake.editAsked
            #[{ id := "allow once", name := "Allow", kind := "allow_once" }] .pending
        saw
            (rich.text == "? permission 1: Edit notes.txt [Yes, Yes, for this session, No]\n" &&
              rich.links.map (fun link => ((link.start, link.stop), link.target)) == expected &&
              answerName == "agent-answer" &&
              spaced.links.map (·.target) ==
                #[.command { command := answerName, arguments := [.nat 2, .str "allow once"] }])
            s!"{repr rich.links}" },
    { name :=
        "a withdrawn, answered or closed permission request has no links, and its row is as it was"
      run := do
        let states : List PermissionState := [.withdrawn, .answered "allow-once", .closed]
        saw
            (states.all fun state =>
              let rich := defaultView.permission 1 Fake.editAsked Fake.adapterOptions state
              rich.links.isEmpty &&
                rich.text == permissionRow 1 Fake.editAsked Fake.adapterOptions state ++ "\n")
            "" },
    { name :=
        "a message is exactly the rendered description it is handed: its prose and code-block spans, its stop, its link and its fold"
      run := do
        let shown := defaultView.message "Some prose.\n\n```rust\nfn x() {}\n```" cannedRendered
        saw (shown == cannedRendered) s!"{repr shown}" },
    { name :=
        "a prompt is the same rendered description a message is handed, behind the marker > : every part moved two bytes on"
      run := do
        let shown := defaultView.prompt "Some prose." cannedRendered
        saw
            (shown == ({ text := "> " } : RichText).append cannedRendered &&
              shown.text == "> " ++ cannedRendered.text &&
              shown.links ==
                #[{ start := 2, stop := 6, target := .url "https://example.invalid/x" }])
            s!"{repr shown}" }]

end AcpTest
