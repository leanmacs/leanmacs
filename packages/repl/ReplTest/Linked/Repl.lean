import BuffersApi
import ReplApi.Open
import ReplTest.Linked.Support.Restart
import ReplTest.Linked.Support.Stage

/-!
# Linked tests: `Repl.lean`

`replChecks`: the REPL buffer on a stepped stage over repl-api's fake
(`ReplTest/Linked/Support/Stage.lean`), each check named by the phase's
criterion it confirms.

- **Open, send, output** (criterion 1): `repl fake-lean` over `echo`, two
  inputs sent and stepped, shows each input row then its output and the
  marker last, the region after it; `repl` with no name asks for a
  backend, and the answer opens its buffer.
- **Streaming and the draft** (criterion 2): over `streams`, a draft typed
  in the region during the turn is unchanged after each append and the
  end, and the output grows above the marker.
- **Interrupt** (criterion 3): over `lines`, `C-c c` mid-turn orders an
  interrupt, the turn ends `-- interrupted`, and a following send is
  accepted.
- **History** (criterion 5): `C-c P` and `C-c N` walk the sent inputs and
  put the draft back, and a second host over the first's files, as after a
  restart, walks the inputs the first sent.
- **Turns** (criterion 6): `C-c T` and `C-c t` land on the turns' input
  rows and say so at the end.
- **Landing and follow** (criterion 7), on a sized frame: a send from the
  region lands on the first line of the turn's output, the turn's input row
  the view's top row, and both hold while the output streams; a short reply
  returns the cursor to the region at its end and a long one leaves it; a
  send from the transcript moves nothing; a second view in the region
  follows while the sending view lands.
- **A selection across writes** (criterion 8): a selection across two
  transcript rows, its head on the transcript's last line, keeps its ends
  and text through each write and the turn's end.
- **The send queue** (phase 3, `queueChecks`): two inputs sent mid-turn
  are drawn queued, recorded in the history and the region emptied, and
  are ordered one a turn as each turn ends (criterion 1); an interrupt with
  inputs queued orders nothing more, the queue drawn paused, checked once
  the stage is at rest (criterion 2); the next send, or an empty one,
  orders the oldest queued input first (criterion 3); `C-c Q` empties the
  queue, so nothing of it is ordered, and says so, or that it is empty
  (criterion 4); on a sized frame, a send that only queues lands no view,
  the cursor staying at the region's start and the top row held, a send
  from the input area that resumes the queue after an interrupt lands on
  the oldest queued input's turn, then its output, and the queue's advance
  at a turn's end moves no view, in the transcript or in the input area
  (Q3, Q5); and a restart clears the queue and says how many inputs were
  not sent.
- **The return key and the refusals**: `C-c i` and `RET` from the
  transcript put the cursor at the region's end, after the draft, sending
  nothing; `RET` in the input area sends; `repl-send` refuses an empty or
  blank region, a session not yet started and one that has ended, keeping
  the region; `repl-interrupt` refuses with no turn in flight; and
  `repl-restart` after the session has ended starts a fresh one at once.
- **Two backends** (criterion 9): `fake-lean` and `fake-agent` each have a
  buffer, in the mode `repl`, with the same keys and layout; a second
  `repl fake-lean` shows the first's buffer again; a send in one leaves the
  other alone.
- **The refusals of `repl`**, **`repl-clear`**, **`repl-restart`** and
  **closing the buffer**, which stops the session and leaves the fake
  holding no request.
- **A backend's minor mode, the open request and a send of a text**
  (repl-mode phase 6, `openChecks`): `fake-agent`'s buffers get its minor
  mode and `fake-lean`'s none, opened by `repl` and by `repl-open`; the
  start the fake records carries the request's context, resume and tag and
  the buffer, and a restart's the same tag and buffer and no resume; with
  `visit` false nothing is shown and the focused view keeps its cursor;
  and `repl-send <text>` mid-turn queues the text, leaves the region's
  draft, records no history and orders it once the turn ends.
- **A refused input across a restart**: an input sent while a restart
  waits for the session's end, refused by the ended session, is closed
  `-- failed: not taken`, and the fresh session's output lands under the
  next input, not under it.

The root, `ReplTest/Linked.lean`, runs them.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- Whether `echo`, what `test-probe-input` said, says the region holds
`text`. -/
def regionHolds (echo text : String) : Bool :=
  says echo s!"text [{rowsText text}], "

/-- The inputs the fake was ordered, oldest first. -/
def inputsOf (fake : Fake) : IO (Array String) := do
  return (← ordersOf fake).filterMap fun
      | .input text => some text
      | _ => none

/-- The checks of the open, send and output path, and of streaming. -/
def pathChecks (context : HostContext) : List Check :=
  [{  name :=
        "criterion 1: repl fake-lean opens a buffer whose transcript shows each sent input followed by its output, with the input region after the marker"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "1 + 1" do
            return false
          stepTurn session fake
          unless ← sent session "2" do
            return false
          stepTurn session fake
          let transcript ← transcriptOf session
          let input ← inputOf session
          let repls ← probed session replsProbe
          saw
              (transcript == "transcript: > 1 + 1 | 1 + 1 | > 2 | 2 | > " &&
                says input "input: from 22, text [], " &&
                repls == "repls: *repl: fake-lean* repl fake-lean" &&
                (← inputsOf fake) == #["1 + 1", "2"])
              s!"{transcript}; {input}; {repls}" },
    { name :=
        "criterion 1: repl with no name asks for a backend over the registered ones, and the answer opens its buffer with the cursor at the region's start"
      run :=
        withRepl context Fake.echo fun session _ => do
          sendEx session Repl.replName
          unless ← session.handled do
            return false
          session.step
          session.commit "fake-agent"
          for key in acceptKeys do
            session.press key
          discard <| session.handled
          session.step
          let refused ← echoed session
          sendEx session Repl.replName
          discard <| session.handled
          session.step
          session.commit "fake-lean"
          for key in acceptKeys do
            session.press key
          discard <| session.handled
          session.step
          let repls ← probed session replsProbe
          let input ← inputOf session
          saw
              (says refused "repl: " && says refused "is in no workspace" &&
                repls == "repls: *repl: fake-lean* repl fake-lean" &&
                says input "head 0")
              s!"{refused}; {repls}; {input}" },
    { name :=
        "criterion 2: output that streams in chunks is written before the marker, and a draft typed in the region during the turn is unchanged after each chunk and when the turn ends"
      run :=
        withRepl context Fake.streams fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          unless ← typed session "next draft" do
            return false
          let mut seen := #[]
          let mut kept := true
          for _ in [0:3] do
            stepTurn session fake
            seen := seen.push (← transcriptOf session)
            kept := kept && regionHolds (← inputOf session) "next draft"
          saw
              (kept &&
                seen ==
                  #["transcript: > go | one  | > ", "transcript: > go | one two  | > ",
                    "transcript: > go | one two three | > "])
              s!"{seen}; {← inputOf session}" }]

/-- The checks of interrupt, the mid-turn refusal and history. -/
def turnChecks (context : HostContext) : List Check :=
  [{  name :=
        "criterion 3: an interrupt while the fake is mid-turn ends the turn, the transcript records it was interrupted, and a following send is accepted"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          stepTurn session fake
          pressLocal session "c"
          paused session
          let transcript ← transcriptOf session
          unless ← sent session "again" do
            return false
          let orders ← ordersOf fake
          saw
              (transcript == "transcript: > go | line 1 | line 2 | -- interrupted | > " &&
                orders == #[.input "go", .interrupt, .input "again"])
              s!"{transcript}; {repr orders}" },
    { name :=
        "criterion 5: the history walk puts earlier inputs in the region, newest first, refuses past the oldest, and puts the draft back after the newest"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          for text in ["first", "second", "third"] do
            unless ← sent session text do
              return false
            stepTurn session fake
          unless ← typed session "draft" do
            return false
          let mut back := #[]
          let mut refused := ""
          for _ in [0:4] do
            pressLocal session "P"
            refused ← echoed session
            back := back.push (← inputOf session)
          let mut forward := #[]
          for _ in [0:3] do
            pressLocal session "N"
            forward := forward.push (← inputOf session)
          saw
              (regionHolds (back[0]?.getD "") "third" && regionHolds (back[1]?.getD "") "second" &&
                regionHolds (back[2]?.getD "") "first" &&
                regionHolds (back[3]?.getD "") "first" &&
                says refused "repl-previous-input: no earlier input" &&
                regionHolds (forward[0]?.getD "") "second" &&
                regionHolds (forward[1]?.getD "") "third" &&
                regionHolds (forward[2]?.getD "") "draft")
              s!"{back}; {refused}; {forward}" },
    { name :=
        "criterion 5: the history survives a restart of the editor: a second host over the first's files walks the inputs the first sent"
      run := do
        let model ← IO.mkRef (stateModel files)
        let first ←
          withStateHost context Fake.echo model fun session fake => do
              session.send (.restore none)
              session.step
              unless ← openedRepl session "fake-lean" do
                return false
              for text in ["a", "b"] do
                unless ← sent session text do
                  return false
                stepTurn session fake
              stepIndexed session
        unless first do
          return false
        withStateHost context Fake.echo model fun session _ => do
            session.send (.restore none)
            session.step
            unless ← openedRepl session "fake-lean" do
              return false
            pressLocal session "P"
            let newest ← inputOf session
            pressLocal session "P"
            let older ← inputOf session
            saw (regionHolds newest "b" && regionHolds older "a") s!"{newest}; {older}" },
    { name :=
        "criterion 6: the turn keys move the cursor to the previous and the next turn's input row, and say so past the last"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          for text in ["a", "b", "c"] do
            unless ← sent session text do
              return false
            stepTurn session fake
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          pressLocal session "T"
          let third ← headOf session
          pressLocal session "T"
          let second ← headOf session
          pressLocal session "t"
          let back ← headOf session
          pressLocal session "t"
          let past ← echoed session
          let stayed ← headOf session
          saw
              (third == some 12 && second == some 6 && back == some 12 &&
                past == "repl-next-turn: no turn after the cursor" &&
                stayed == some 12)
              s!"{third} {second} {back} {past} {stayed}" }]

/-- `first` sent over `lines` and run to its end, on a sized frame: the
transcript then holds four rows, and the cursor is back in the region. -/
def firstTurn (session : Session) (fake : Fake) : IO Bool := do
  unless ← openedRepl session "fake-lean" do
    return false
  sized session
  unless ← sent session "first" do
    return false
  for _ in [0:3] do
    stepTurn session fake
  return true

/-- The byte the row `row` of the focused buffer starts at, as
`test-cursor-to-row` and `test-probe-head` read it. -/
def rowStart (session : Session) (row : Nat) : IO (Option Nat) := do
  unless ← exStepped session s!"{cursorToRow} {row}" do
    return none
  headOf session

/-- The checks of the landing and follow rules, on a sized frame. -/
def landingChecks (context : HostContext) : List Check :=
  [{  name :=
        "criterion 7: after a send from the input region the cursor is on the first line of the turn's output, the turn's input row is the view's top row, and neither changes while the fake streams more output"
      run :=
        withRepl context lines fun session fake => do
          unless ← firstTurn session fake do
            return false
          let before ← inputOf session
          unless ← sent session "go" do
            return false
          paused session
          let landed ← headOf session
          let top ← probed session scrollProbe
          let mut held := true
          for _ in [0:2] do
            stepTurn session fake
            held :=
              held && (← headOf session) == landed &&
                topIn (← probed session scrollProbe) == topIn top
          let output := "> first\nline 1\nline 2\nline 3\n> go\n".utf8ByteSize
          saw (says before "head 0" && landed == some output && topIn top == "4:0" && held)
              s!"{before}; {landed}; {top}" },
    { name :=
        "criterion 7: a short reply that fits returns the cursor to the input region at the turn's end, and a long one leaves it on the output's first line"
      run := do
        let short ←
          withRepl context lines fun session fake => do
              unless ← firstTurn session fake do
                return false
              saw (says (← inputOf session) "head 0") (← inputOf session)
        let longKept ←
          withRepl context long fun session fake => do
              unless ← openedRepl session "fake-lean" do
                return false
              sized session
              unless ← sent session "go" do
                return false
              paused session
              let landed ← headOf session
              let top ← probed session scrollProbe
              stepTurn session fake
              let after ← headOf session
              let topAfter ← probed session scrollProbe
              saw (landed == some 5 && after == landed && topIn topAfter == topIn top)
                  s!"{landed} {after}; {top}; {topAfter}"
        return short && longKept },
    { name := "criterion 7: a send from the transcript moves neither the cursor nor the top row"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "a" do
            return false
          stepTurn session fake
          unless ← typed session "b" do
            return false
          unless ← exStepped session s!"{cursorToRow} 1" do
            return false
          let before ← headOf session
          let top ← probed session scrollProbe
          pressLocal session "s"
          let after ← headOf session
          let topAfter ← probed session scrollProbe
          let transcript ← transcriptOf session
          saw
              (before == some 4 && after == before && topIn topAfter == topIn top &&
                transcript == "transcript: > a | a | > b | > ")
              s!"{before} {after}; {top}; {topAfter}; {transcript}" },
    { name :=
        "criterion 7: a second view of the buffer, its cursor in the input region, follows the newest output while the sending view lands"
      run :=
        withRepl context lines fun session fake => do
          unless ← firstTurn session fake do
            return false
          session.ask [.run splitName]
          session.step
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          session.ask [.run otherName]
          session.step
          unless ← sent session "go" do
            return false
          paused session
          let landed ← headOf session
          session.ask [.run otherName]
          session.step
          let other ← inputOf session
          let scroll ← probed session scrollProbe
          let output := "> first\nline 1\nline 2\nline 3\n> go\n".utf8ByteSize
          saw (landed == some output && says other "head 0" && says scroll "end shown true")
              s!"{landed}; {other}; {scroll}" },
    { name :=
        "criterion 8: a selection across two transcript rows, its head on the transcript's last line, keeps its ends and its text through each write and after the turn ends"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "first" do
            return false
          unless ← exStepped session s!"{selectName} 2 10" do
            return false
          let before ← probed session selectionProbe
          let mut kept := true
          for _ in [0:3] do
            stepTurn session fake
            kept := kept && (← probed session selectionProbe) == before
          let transcript ← transcriptOf session
          saw
              (before == "selection: 2-10 [first | lin]" && kept &&
                transcript == "transcript: > first | line 1 | line 2 | line 3 | > ")
              s!"{before}; {transcript}" }]

/-- The checks of the return key, `RET`, and the refusals of `repl-send`,
`repl-interrupt` and `repl-restart`. -/
def keyChecks (context : HostContext) : List Check :=
  [{  name :=
        "C-c i and RET with the cursor on a transcript row put it at the region's end, after the draft, sending nothing and recording nothing"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "a" do
            return false
          stepTurn session fake
          unless ← typed session "draft" do
            return false
          unless ← exStepped session s!"{cursorToRow} 1" do
            return false
          let away ← inputOf session
          pressLocal session "i"
          let back ← inputOf session
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          pressRole session .activate
          let activated ← inputOf session
          let history ← echoAfter session s!"{historyProbe} fake-lean"
          saw
              (says away "head before " && regionHolds back "draft" && says back "head 5" &&
                regionHolds activated "draft" &&
                says activated "head 5" &&
                (← inputsOf fake) == #["a"] &&
                history == "history: a")
              s!"{away}; {back}; {activated}; {history}" },
    { name := "RET in the input area sends the region as C-c s does"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← typed session "1 + 1" do
            return false
          pressRole session .activate
          stepTurn session fake
          let transcript ← transcriptOf session
          let input ← inputOf session
          let history ← echoAfter session s!"{historyProbe} fake-lean"
          saw
              (transcript == "transcript: > 1 + 1 | 1 + 1 | > " && regionHolds input "" &&
                (← inputsOf fake) == #["1 + 1"] &&
                history == "history: 1 + 1")
              s!"{transcript}; {input}; {history}" },
    { name :=
        "repl-send refuses an empty and a blank region with no input, keeping the region, and repl-interrupt with no turn in flight"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          pressLocal session "s"
          let empty ← echoed session
          unless ← typed session "   " do
            return false
          pressLocal session "s"
          let blank ← echoed session
          let input ← inputOf session
          pressLocal session "c"
          let idle ← echoed session
          saw
              (empty == "repl-send: no input" && blank == "repl-send: no input" &&
                regionHolds input "   " &&
                idle == "repl-interrupt: no turn in flight" &&
                (← ordersOf fake).isEmpty)
              s!"{empty}; {blank}; {input}; {idle}" },
    { name :=
        "repl-send and repl-restart before the session has started are refused, the region kept, and the send is taken once it has"
      run :=
        withRepl context Fake.echo fun session fake => do
          sendEx session s!"{Repl.replName} fake-lean"
          unless ← session.handled do
            return false
          session.commit "early"
          unless ← pressLocalUnstepped session "s" do
            return false
          let send ← echoed session
          unless ← pressLocalUnstepped session "r" do
            return false
          let restart ← echoed session
          session.step
          let input ← inputOf session
          let ordered ← ordersOf fake
          pressLocal session "s"
          stepTurn session fake
          let transcript ← transcriptOf session
          saw
              (send == "repl-send: the session is not started yet" &&
                restart == "repl-restart: the session is not started yet" &&
                regionHolds input "early" &&
                ordered.isEmpty &&
                transcript == "transcript: > early | early | > ")
              s!"{send}; {restart}; {input}; {transcript}" },
    { name :=
        "a send after the session has ended is refused, the region kept; repl-restart then starts a fresh session at once, which takes it"
      run :=
        withRepl context exits fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "a" do
            return false
          stepTurn session fake
          let ended ← transcriptOf session
          unless ← typed session "b" do
            return false
          pressLocal session "s"
          let refused ← echoed session
          let input ← inputOf session
          pressLocal session "r"
          let restarted ← transcriptOf session
          let starts := (← fake.log).filter (· matches .start ..)
          pressLocal session "s"
          stepTurn session fake (number := 2)
          let after ← transcriptOf session
          saw
              (ended == "transcript: > a | a | -- session ended: exited 1 | > " &&
                refused == "repl-send: the session has ended" &&
                regionHolds input "b" &&
                restarted ==
                  "transcript: > a | a | -- session ended: exited 1 | -- session restarted | > " &&
                starts.size == 2 &&
                after ==
                  "transcript: > a | a | -- session ended: exited 1 | -- session restarted | > b | b | -- session ended: exited 1 | > " &&
                (← inputsOf fake) == #["a", "b"])
              s!"{ended}; {refused}; {input}; {restarted}; {starts.size}; {after}" }]

/-- The checks of two backends at once, the refusals, clear, restart and
closing. -/
def bufferChecks (context : HostContext) : List Check :=
  [{  name :=
        "criterion 9: two fake backends opened at once each have a buffer of their own, in the mode repl, with the same keys and the same layout, and a second repl fake-lean shows the first again"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "x" do
            return false
          stepTurn session fake
          let leanKeys ← probed session keysProbe
          let leanText ← transcriptOf session
          unless ← openedRepl session "fake-agent" do
            return false
          let agentEmpty ← transcriptOf session
          unless ← sent session "x" do
            return false
          stepTurn session fake "fake-agent"
          let agentKeys ← probed session keysProbe
          let agentText ← transcriptOf session
          unless ← exStepped session s!"{Repl.replName} fake-lean" do
            return false
          let again ← transcriptOf session
          let repls ← probed session replsProbe
          saw
              (repls ==
                  "repls: *repl: fake-lean* repl fake-lean; *repl: fake-agent example* repl fake-agent" &&
                leanKeys == agentKeys &&
                says leanKeys "C-c s repl-send" &&
                leanText == agentText &&
                leanText == "transcript: > x | x | > " &&
                agentEmpty == "transcript: > " &&
                again == leanText)
              s!"{repls}; {leanKeys}; {agentKeys}; {leanText}; {agentText}; {again}" },
    { name :=
        "repl is refused for a name nobody registered and, from a buffer in no workspace, for a workspace backend"
      run :=
        withRepl context Fake.echo fun session _ => do
          let unknown ← echoAfter session s!"{Repl.replName} fake-python"
          let noWorkspace ← echoAfter session s!"{Repl.replName} fake-agent"
          let repls ← probed session replsProbe
          saw
              (unknown == "repl: no backend named fake-python" && says noWorkspace "repl: " &&
                says noWorkspace " is in no workspace" &&
                repls == "repls: ")
              s!"{unknown}; {noWorkspace}; {repls}" },
    { name := "repl is refused when no REPL backend is registered"
      run :=
        withRepl context Fake.echo (withBackends := false) fun session _ => do
          let said ← echoAfter session Repl.replName
          saw (said == "repl: no REPL backend is registered") said },
    { name :=
        "repl-clear empties the transcript and keeps the region and the session, and is refused mid-turn"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "go" do
            return false
          pressLocal session "l"
          let refused ← echoed session
          for _ in [0:3] do
            stepTurn session fake
          unless ← typed session "kept" do
            return false
          pressLocal session "l"
          let cleared ← transcriptOf session
          let input ← inputOf session
          unless ← sent session "after" do
            return false
          saw
              (refused == "repl-clear: a turn is in flight" && cleared == "transcript: > " &&
                regionHolds input "kept" &&
                (← inputsOf fake) == #["go", "keptafter"])
              s!"{refused}; {cleared}; {input}; {← inputsOf fake}" },
    { name :=
        "repl-restart stops the session and starts a fresh one in the same buffer, which takes an input"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "a" do
            return false
          stepTurn session fake
          pressLocal session "r"
          paused session
          let restarted ← transcriptOf session
          unless ← sent session "b" do
            return false
          stepTurn session fake (number := 2)
          let after ← transcriptOf session
          let starts := (← fake.log).filter (· matches .start ..)
          saw
              (restarted ==
                  "transcript: > a | a | -- session ended: stopped | -- session restarted | > " &&
                after ==
                  "transcript: > a | a | -- session ended: stopped | -- session restarted | > b | b | > " &&
                starts.size == 2)
              s!"{restarted}; {after}" },
    { name :=
        "an input the ended session refused while a restart waits for its end is closed not taken, and the fresh session's output lands under the next input"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "a" do
            return false
          stepTurn session fake
          pressLocal session "r"
          unless ← sent session "y" do
            return false
          paused session
          unless ← sent session "z" do
            return false
          stepTurn session fake (number := 2)
          let after ← transcriptOf session
          saw
              (after ==
                "transcript: > a | a | > y | -- failed: not taken | -- repl-send: the session has ended | -- session ended: stopped | -- session restarted | > z | z | > ")
              after },
    { name := "closing a REPL buffer stops its session and leaves the fake holding no request"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← sent session "a" do
            return false
          stepTurn session fake
          session.ask [.run BuffersApi.closeName]
          session.step
          paused session
          let repls ← probed session replsProbe
          saw ((← ordersOf fake).contains .stop && (← fake.quiescent) && repls == "repls: ")
              s!"{repls}; {repr (← ordersOf fake)}" }]

/-- Opens `fake-lean` and sends `a`, whose turn's first beat the fake sends
as it takes the input, so it is in flight, then sends `b` and `c`, which are
queued. -/
def queuedTwo (session : Session) : IO Bool := do
  unless ← openedRepl session "fake-lean" do
    return false
  unless ← sent session "a" do
    return false
  unless ← sent session "b" do
    return false
  sent session "c"

/-- Presses `C-c s` with the region empty, and steps to rest. -/
def sentEmpty (session : Session) : IO Bool := do
  unless ← exStepped session s!"{cursorToRow} input" do
    return false
  pressLocal session "s"
  return true

/-- The checks of the send queue (phase 3). -/
def queueChecks (context : HostContext) : List Check :=
  [{  name :=
        "phase 3 criterion 1: two inputs sent while the fake is mid-turn are shown as queued, and are sent one after another, in order, as each turn ends"
      run :=
        withRepl context Fake.echo fun session fake => do
          unless ← queuedTwo session do
            return false
          let queued ← transcriptOf session
          let input ← inputOf session
          let ordersQueued ← ordersOf fake
          let history ← echoAfter session s!"{historyProbe} fake-lean"
          stepTurn session fake
          paused session
          let second ← transcriptOf session
          let ordersSecond ← ordersOf fake
          stepTurn session fake
          paused session
          let third ← transcriptOf session
          let ordersThird ← ordersOf fake
          stepTurn session fake
          paused session
          let final ← transcriptOf session
          saw
              (queued == "transcript: > a | a | -- queued | > b | > c | > " &&
                says input "text [], " &&
                ordersQueued == #[.input "a"] &&
                history == "history: a | b | c" &&
                second == "transcript: > a | a | > b | b | -- queued | > c | > " &&
                ordersSecond == #[.input "a", .input "b"] &&
                third == "transcript: > a | a | > b | b | > c | c | > " &&
                ordersThird == #[.input "a", .input "b", .input "c"] &&
                final == "transcript: > a | a | > b | b | > c | c | > ")
              s!"{queued}; {input}; {repr ordersQueued}; {history}; {second}; {repr ordersSecond}; {third}; {repr ordersThird}; {final}" },
    { name :=
        "phase 3 criterion 2: interrupting while inputs are queued ends the turn in flight and sends nothing else, the queued inputs shown as queued and paused"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "c"
          paused session
          paused session
          let transcript ← transcriptOf session
          let orders ← ordersOf fake
          saw
              (orders == #[.input "a", .interrupt] &&
                transcript ==
                  "transcript: > a | line 1 | -- interrupted | -- queued (paused) | > b | > c | > ")
              s!"{transcript}; {repr orders}" },
    { name :=
        "phase 3 criterion 3: after such an interrupt, the next send sends the oldest queued input first, and queues the new one after the rest"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "c"
          paused session
          unless ← sent session "d" do
            return false
          let transcript ← transcriptOf session
          let orders ← ordersOf fake
          saw
              (orders == #[.input "a", .interrupt, .input "b"] &&
                transcript ==
                  "transcript: > a | line 1 | -- interrupted | > b | -- queued | > c | > d | > ")
              s!"{transcript}; {repr orders}" },
    { name :=
        "phase 3 criterion 3: after such an interrupt, an empty send sends the oldest queued input and keeps the rest queued"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "c"
          paused session
          unless ← sentEmpty session do
            return false
          let transcript ← transcriptOf session
          let orders ← ordersOf fake
          saw
              (orders == #[.input "a", .interrupt, .input "b"] &&
                transcript ==
                  "transcript: > a | line 1 | -- interrupted | > b | -- queued | > c | > ")
              s!"{transcript}; {repr orders}" },
    { name :=
        "phase 3 criterion 4: the clear command empties the queue, nothing queued is sent afterwards, and a second clear says the queue is empty"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "Q"
          let cleared ← echoed session
          let transcript ← transcriptOf session
          for _ in [0:3] do
            stepTurn session fake
          paused session
          let orders ← ordersOf fake
          pressLocal session "Q"
          let again ← echoed session
          saw
              (cleared == "repl-clear-queue: cleared 2 queued inputs" &&
                transcript == "transcript: > a | line 1 | > " &&
                orders == #[.input "a"] &&
                again == "repl-clear-queue: the queue is empty")
              s!"{cleared}; {transcript}; {repr orders}; {again}" },
    { name :=
        "phase 3 criterion 4: a paused queue cleared sends nothing of it, and the next send sends only its own input"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "c"
          paused session
          pressLocal session "Q"
          unless ← sent session "d" do
            return false
          let orders ← ordersOf fake
          let transcript ← transcriptOf session
          saw
              (orders == #[.input "a", .interrupt, .input "d"] &&
                transcript == "transcript: > a | line 1 | -- interrupted | > d | > ")
              s!"{transcript}; {repr orders}" },
    { name :=
        "phase 3 Q3: a send mid-turn from the input area queues its input and lands no view: the cursor stays at the region's start and the top row holds"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "a" do
            return false
          unless ← typed session "b" do
            return false
          let top ← probed session scrollProbe
          pressLocal session "s"
          let input ← inputOf session
          let topAfter ← probed session scrollProbe
          let transcript ← transcriptOf session
          saw
              (transcript == "transcript: > a | line 1 | -- queued | > b | > " &&
                says input "text [], head 0" &&
                topIn topAfter == topIn top &&
                (← ordersOf fake) == #[.input "a"])
              s!"{transcript}; {input}; {top}; {topAfter}" },
    { name :=
        "phase 3 Q5: after an interrupt, a send from the input area that resumes the queue lands the view on the turn it orders now, the oldest queued input's, and then on that turn's output"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "a" do
            return false
          unless ← sent session "b" do
            return false
          unless ← sent session "c" do
            return false
          pressLocal session "c"
          paused session
          unless ← sent session "d" do
            return false
          let landed ← headOf session
          let top ← probed session scrollProbe
          let transcript ← transcriptOf session
          stepTurn session fake
          let output ← headOf session
          let topOutput ← probed session scrollProbe
          let turnRow := "> a\nline 1\n-- interrupted\n".utf8ByteSize
          let outputRow := "> a\nline 1\n-- interrupted\n> b\n".utf8ByteSize
          saw
              (transcript ==
                  "transcript: > a | line 1 | -- interrupted | > b | -- queued | > c | > d | > " &&
                landed == some turnRow &&
                topIn top == "3:0" &&
                output == some outputRow &&
                topIn topOutput == "3:0")
              s!"{transcript}; {landed}; {top}; {output}; {topOutput}" },
    { name :=
        "phase 3 Q3: the queue's advance at a turn's end moves no view: a reader in the transcript keeps the cursor and the top row while the next queued input is sent and its output streams"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "a" do
            return false
          unless ← sent session "b" do
            return false
          unless ← exStepped session s!"{cursorToRow} 1" do
            return false
          let before ← headOf session
          let top ← probed session scrollProbe
          let mut held := true
          for _ in [0:6] do
            stepTurn session fake
            held :=
              held && (← headOf session) == before &&
                topIn (← probed session scrollProbe) == topIn top
          let transcript ← transcriptOf session
          let orders ← ordersOf fake
          saw
              (held && before == some 4 && orders == #[.input "a", .input "b"] &&
                transcript ==
                  "transcript: > a | line 1 | line 2 | line 3 | > b | line 1 | line 2 | line 3 | > ")
              s!"{before}; {top}; {transcript}; {repr orders}" },
    { name :=
        "phase 3 Q3: the queue's advance at a turn's end lands no view whose cursor is in the input area: it stays at the region's start"
      run :=
        withRepl context lines fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          sized session
          unless ← sent session "a" do
            return false
          unless ← sent session "b" do
            return false
          let mut inRegion := true
          for _ in [0:4] do
            stepTurn session fake
            inRegion := inRegion && says (← inputOf session) "text [], head 0"
          let orders ← ordersOf fake
          saw (inRegion && orders == #[.input "a", .input "b"]) s!"{repr orders}" },
    { name :=
        "restarting with inputs queued clears the queue and says so, and the fresh session is sent none of them"
      run :=
        withRepl context lines fun session fake => do
          unless ← queuedTwo session do
            return false
          pressLocal session "r"
          paused session
          paused session
          let transcript ← transcriptOf session
          let orders ← ordersOf fake
          let starts := (← fake.log).filter (· matches .start ..)
          saw
              (says transcript "-- queue cleared: 2 inputs not sent | -- session restarted | > " &&
                !says transcript "-- queued" &&
                orders == #[.input "a", .stop] &&
                starts.size == 2)
              s!"{transcript}; {repr orders}" }]

/-- The open request the open checks ask for: a buffer of `fake-agent` in
the workspace, resuming `fake-session-1`, tagged `t1`, named `*opened*`,
shown when `visit`, for the opener `test-open`. -/
def openRequestOf (visit : Bool) : Open :=
  { backend := fakeAgent.name, context := .workspace root, resume := some Fake.resumableId
    tag := some "t1", name := some "*opened*", visit, opener := "test-open" }

/-- The check's command that asks for `openRequestOf true`. -/
def openShown : String :=
  "test-open-shown"

/-- The check's command that asks for `openRequestOf false`. -/
def openHidden : String :=
  "test-open-hidden"

/-- The check's command that runs `repl-send again` on its own target. -/
def sendText : String :=
  "test-send-text"

/-- The check's command that says the buffer `*opened*`'s number and
whether a window shows it, the focused buffer's name, and each REPL's
buffer's name and minor modes, in the order they were opened: `opened:
<n>; shown <bool>; focused <name>; minors <name> [<modes>]; …`. -/
def openedProbe : String :=
  "test-probe-opened"

/-- The open checks' package: their commands and probe. -/
def openPackage : Package :=
  { name := "repl-test-open"
    setup := do
      commandWith openShown fun call => discard <| ReplApi.open call.target (openRequestOf true)
      commandWith openHidden fun call => discard <| ReplApi.open call.target (openRequestOf false)
      commandWith sendText fun call => do
          discard <|
              runCommand ReplApi.sendName { target := call.target, arguments := [.str "again"] }
      commandWith openedProbe fun call => do
          let state ← editorState
          let minors :=
            (← Repl.records).map fun record =>
              let buffer := state.buffer? ⟨record.buffer⟩
              s!"{(buffer.map (·.name)).getD "none"} {(buffer.map (·.minors.toList)).getD []}"
          let opened := state.findBuffer "*opened*"
          let shown := opened.any fun id => state.windows.any (·.buffer == id)
          message
              s!"opened: {(opened.map (·.index)).getD 0}; shown {shown}; focused {call.target.buffer.name}; minors {"; ".intercalate minors.toList}" }

/-- The number `test-probe-opened` said the buffer `*opened*` is. -/
def openedIndex (echo : String) : Option Nat :=
  numberAfter echo "opened: "

/-- The checks of a backend's minor mode, the open request and a send of a
text (repl-mode phase 6). -/
def openChecks (context : HostContext) : List Check :=
  [{  name :=
        "phase 6: fake-agent's buffers get its minor mode fake-agent-keys and fake-lean's none, opened by repl and by repl-open"
      run :=
        withRepl context Fake.echo (agent := Fake.resumable) (extra := #[openPackage])
          fun session _ => do
          unless ← openedRepl session fakeAgent.name do
            return false
          unless ← exStepped session s!"{Repl.replName} {fakeLean.name}" do
            return false
          session.ask [.run openShown]
          session.step
          let said ← probed session openedProbe
          saw
              (says said
                "minors *repl: fake-agent example* [fake-agent-keys]; *repl: fake-lean* []; *opened* [fake-agent-keys]")
              said },
    { name :=
        "phase 6: repl-open starts its session with the request's context, resume and tag and its buffer, shows it for the opener, and a restart starts afresh with the same tag and buffer and no resume"
      run :=
        withRepl context Fake.echo (agent := Fake.resumable) (extra := #[openPackage])
          fun session fake => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          session.ask [.run openShown]
          session.step
          let said ← probed session openedProbe
          let index := openedIndex said
          pressLocal session "r"
          paused session
          let starts ← fake.starts
          let first : Start :=
            { context := .workspace root, resume := some Fake.resumableId, tag := some "t1"
              buffer := index }
          saw
              (index.isSome && says said "shown true; focused *opened*" &&
                starts ==
                  #[(fakeAgent.name, first), (fakeAgent.name, { first with resume := none })])
              s!"{said}; {repr starts}" },
    { name :=
        "phase 6: repl-open with visit false makes its buffer and starts its session, shows it nowhere, and keeps the focused view and its cursor"
      run :=
        withRepl context Fake.echo (agent := Fake.resumable) (extra := #[openPackage])
          fun session fake => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          let before ← headOf session
          session.ask [.run openHidden]
          session.step
          let said ← probed session openedProbe
          let after ← headOf session
          let starts ← fake.starts
          saw
              (says said "shown false; focused lakefile.lean" && (openedIndex said).isSome &&
                before == after &&
                starts.size == 1)
              s!"{said}; {before} {after}" },
    { name :=
        "phase 6: repl-send with a text mid-turn queues that text, leaves the region's draft, records no history, and orders the text once the turn ends"
      run :=
        withRepl context Fake.echo (extra := #[openPackage]) fun session fake => do
          unless ← openedRepl session fakeLean.name do
            return false
          unless ← sent session "1" do
            return false
          unless ← typed session "draft" do
            return false
          session.ask [.run sendText]
          session.step
          let echo ← echoed session
          let during ← inputsOf fake
          let transcript ← transcriptOf session
          let input ← inputOf session
          stepTurn session fake
          let after ← inputsOf fake
          let history ← echoAfter session s!"{historyProbe} {fakeLean.name}"
          saw
              (during == #["1"] && says transcript "-- queued | > again" &&
                regionHolds input "draft" &&
                after == #["1", "again"] &&
                history == "history: 1")
              s!"{echo}; {during} {transcript}; {input}; {after}; {history}" }]

/-- Every check of the REPL buffer, over `context`. -/
def replChecks (context : HostContext) : List Check :=
  pathChecks context ++ turnChecks context ++ queueChecks context ++ landingChecks context ++
    keyChecks context ++
    bufferChecks context ++
    openChecks context

end ReplTest.Linked
