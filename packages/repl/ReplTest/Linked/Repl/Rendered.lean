import ReplTest.Linked.Support.Rich
import ReplTest.Linked.Support.Stage

/-!
# Linked tests: `Repl/Rendered.lean`

`renderedChecks`: Markdown items rendered in the REPL buffer, on the
stepped stage whose syntax tree answers the core's Markdown fixtures
(`withRepl`'s `markdown`), each check named by phase 4's criterion it
confirms.

- **Criterion 1**: `fake-agent`, in the workspace `/work/example`, plays
  `viewReply`. The fence's code is drawn in `text.code-block`, the
  monospace face, and in no `text.prose`; `src/v.rs:4` is a link to
  `/work/example/src/v.rs` at row 3; and `RET` on it opens that file on row
  3.
- **Criterion 2**: two stages, one after the other, `fake-lean` playing
  `streamedMarkdown` stepped a chunk a beat, and `wholeMarkdown`: the
  buffer's generated text and its parts (spans with their faces, links with
  their targets, folds with their keys and states, stops) are the same, and
  each chunk's redraw wrote the streamed item alone.

The root, `ReplTest/Linked.lean`, runs them.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The generated text and the parts of the REPL buffer after `fake-lean`
plays `script`'s turn for `go` on a Markdown stage, each beat stepped; with
what each step's redraw wrote. -/
def playedMarkdown (context : HostContext) (script : Fake.Script) :
    IO (Option (String × String × Array String)) := do
  let seen ← IO.mkRef none
  discard <|
      withRepl context script (extra := richPackages) (markdown := true) fun session fake => do
        unless ← openedRepl session "fake-lean" do
          return false
        unless ← sent session "go" do
          return false
        let mut wrote := #[]
        for _ in [0:(script.onInput 1 "go").length - 1] do
          stepTurn session fake
          wrote := wrote.push (← probed session shownProbe)
        seen.set (some (← transcriptOf session, ← probed session partsProbe, wrote))
        return true
  seen.get

/-- The checks of Markdown items in the buffer. -/
def renderedChecks (context : HostContext) : List Check :=
  [{  name :=
        "phase 4 criterion 1: a Markdown item is shown rendered, its fenced block in the monospace face and no prose face, and its src/v.rs:4 a link that RET follows to the file's row 3"
      run :=
        withRepl context Fake.echo (agent := viewReply) (extra := richPackages) (markdown := true)
          fun session fake => do
          unless ← openedRepl session fakeAgent.name do
            return false
          unless ← sent session "show" do
            return false
          stepTurn session fake (backend := fakeAgent.name)
          let transcript ← transcriptOf session
          let faces ← echoAfter session s!"{facesOverProbe} fn view() \{}"
          let parts ← probed session partsProbe
          unless ← exStepped session s!"{cursorToText} src/v.rs:4" do
            return false
          pressRole session .activate
          let place ← probed session placeProbe
          saw
              (says faces "text.code-block" && !says faces "text.prose" &&
                says parts "\"src/v.rs:4\"=location /work/example/src/v.rs 3" &&
                place == "place: /work/example/src/v.rs 3" &&
                says transcript "fn view() {}")
              s!"{transcript}; {faces}; {parts}; {place}" },
    { name :=
        "phase 4 criterion 2: a Markdown item streamed in chunks leaves the same buffer text and parts as the same item sent whole, and each chunk's redraw wrote that item alone"
      run := do
        let some (streamedText, streamedParts, wrote) ←
          playedMarkdown context streamedMarkdown | return false
        let some (wholeText, wholeParts, _) ← playedMarkdown context wholeMarkdown | return false
        saw
            (streamedText == wholeText && streamedParts == wholeParts &&
              says wholeText "fn streamed() {}" &&
              says wholeParts "text.code-block" &&
              wrote.pop == Array.replicate 3 "shown: wrote [md-1#0]")
            s!"{streamedText}; {wholeText}; {streamedParts}; {wholeParts}; {wrote}" }]

end ReplTest.Linked
