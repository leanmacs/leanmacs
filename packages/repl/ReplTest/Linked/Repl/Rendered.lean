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
- **Positions after a rendered item**: `fake-agent` plays `viewReply` for
  `show`, then for `again`, after a Markdown item whose rendered length is
  not its source's. The send of `again` lands on the first line of its
  turn's output, the row after its input row, and `C-c T` and `C-c t` from
  the region land on each turn's input row, as `test-cursor-to-text` finds
  it in the buffer: the positions a send's landing and the turn keys read
  (`Repl.positions`, `Redraw.layoutFor`) follow the rendered text. Which
  record they are read from, the record of extents or a fresh render, is
  pinned by the model test's `redrawChecks`.

- **A backend's URL command** (repl-mode phase 6, D8): `fake-guarded`,
  `fake-agent`'s registration under its own name that names
  `fake-open-url` as the command its URLs run (`Registration.urlCommand`),
  plays `viewReply`: the redraw makes the item's `[link](https://example.com)`
  a span running `fake-open-url https://example.com`, where the same item
  of `fake-agent`, which names none, keeps a URL link. The redraw reads the
  record's own backend's command (`Repl.redraw`), which the pure
  `Rendered.guardUrls` checks do not reach.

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

/-- `fake-guarded`: `fake-agent`'s registration under its own name, naming
`fake-open-url` as the command its URLs run. -/
def fakeGuarded : Registration :=
  { fakeAgent with
    name := "fake-guarded", urlCommand := some "fake-open-url" }

/-- The package that registers `fake-guarded` over the fake service. -/
def guardedPackage : Package :=
  { name := "repl-test-guarded"
    setup := Extension.add (Fake.backend fakeGuarded) }

/-- The buffer's parts after `backend`, opened in the workspace, plays
`viewReply`'s turn for `show` on a Markdown stage. -/
def viewedParts (context : HostContext) (backend : String) : IO (Option String) := do
  let seen ← IO.mkRef none
  discard <|
      withRepl context Fake.echo (agent := viewReply) (extra := richPackages.push guardedPackage)
        (markdown := true) (others := #[(fakeGuarded.name, viewReply)]) fun session fake => do
        session.ask [.reload]
        session.ask [.open opened]
        session.step
        unless ← exStepped session s!"{Repl.replName} {backend}" do
          return false
        unless ← sent session "show" do
          return false
        stepTurn session fake (backend := backend)
        seen.set (some (← probed session partsProbe))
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
            s!"{streamedText}; {wholeText}; {streamedParts}; {wholeParts}; {wrote}" },
    { name :=
        "after a rendered Markdown item, a send lands on its turn's output and the turn keys land on each turn's input row, read from the rendered text"
      run :=
        withRepl context Fake.echo (agent := viewReply) (extra := richPackages) (markdown := true)
          fun session fake => do
          unless ← openedRepl session fakeAgent.name do
            return false
          unless ← sent session "show" do
            return false
          stepTurn session fake (backend := fakeAgent.name)
          stepTurn session fake (backend := fakeAgent.name)
          unless ← sent session "again" do
            return false
          let landed ← headOf session
          unless ← exStepped session s!"{cursorToText} > again" do
            return false
          let row ← headOf session
          stepTurn session fake (backend := fakeAgent.name)
          stepTurn session fake (backend := fakeAgent.name)
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          pressLocal session "T"
          let second ← headOf session
          pressLocal session "T"
          let first ← headOf session
          pressLocal session "t"
          let back ← headOf session
          let transcript ← transcriptOf session
          let fromSource := "> show\n".utf8ByteSize + Editor.Test.Markdown.view.source.utf8ByteSize
          saw
              (landed == row.map (· + "> again\n".utf8ByteSize) && second == row &&
                first == some 0 &&
                back == row &&
                row != some fromSource &&
                says transcript "fn view() {}" &&
                !says transcript "```")
              s!"{landed} {row} {second} {first} {back} {fromSource}; {transcript}" },
    { name :=
        "repl-mode phase 6 D8: a backend naming a URL command has its Markdown items' URL links run that command with the URL; under one naming none a URL link stays a URL"
      run := do
        let some guarded ← viewedParts context fakeGuarded.name | return false
        let some plain ← viewedParts context fakeAgent.name | return false
        saw
            (says guarded "\"link\"=command fake-open-url https://example.com" &&
              !says guarded "=url https://example.com" &&
              says plain "\"link\"=url https://example.com")
            s!"guarded {guarded}; plain {plain}" }]

end ReplTest.Linked
