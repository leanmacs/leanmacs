import AcpTest.Linked.Acp.Conversation
import AcpTest.Linked.Acp.Launcher
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Stage
import ReplApi.Layout
import ReplApiTest.OpenFake
import TransientApiTest.Fake

/-!
# Linked tests: `Acp/Chat.lean`, the chat on a REPL buffer

An agent's chat in a REPL buffer, on the stepped stage of
`AcpTest/Linked/Support/Stage.lean`, whose REPL is `repl-api`'s open fake
(`ReplApiTest.OpenFake`): it takes `agent-start`'s and resume's open
requests, starts acp's backend's session in the buffer it makes, with the
backend's minor mode `agent-chat`, and draws nothing (repl-mode phase 6).

- **The minor mode's keys** (`chatKeyChecks`, AC2), each pressed under the
  test scheme's localleader in the open fake's buffer: `k` stops the
  session through the backend's own stop (`acp-repl-halt`), the agent's
  child killed and the mirror ended; `o` opens the transient
  `agent-settings`; over a reply's code block and tool calls the check
  writes into the buffer (`chatText`), with folds keyed as the REPL keys
  an item's (`ReplApi.Layout`), `]` and `[` move to the code block and `y`
  copies it, and `RET` on the call's row follows its location. Their
  refusals there: `agent-follow-call` on a prose row says there is no tool
  call on this line, and `RET` on a call at a relative path that the path
  is not absolute, and on one naming no file that it names none, each
  visiting nothing (no jump, the buffer still shown); `]` on and after the
  last block and `[` on and before the first say there is none, the
  cursor left; `y` off every block says so, the register left; and `]`
  onto a folded block unfolds it. The show-output
  span's command, `agent-show-output <id>` typed in the buffer, has the
  service hand back the call drawn whole, which the REPL takes as a replace
  of its item; and a call's hidden-lines span, followed as pressing its row
  follows it (`test-chat-span`, over `spanScript`'s call of 25 lines, its
  turn open), runs its retargeted `agent-show-output <id> <n>`, which
  shows the call whole, one more replace of its item, and, with the span's
  id or session replaced, is refused under `agent-show-output` in the
  service's words for an unknown id (`no tool call <id>`) and a stale
  session (`no session <n>`), nothing replaced.
- **The aliases run the REPL's commands** (`aliasChecks`, D11): in a
  linked REPL buffer, `agent-send-input`, `agent-previous-prompt`,
  `agent-next-prompt`, `agent-next-turn`, `agent-previous-turn` and
  `agent-cancel`, each run by name as a key runs it, run exactly the REPL's
  command D11 names, in that buffer, with no arguments (`repl-send`, `repl-previous-input`,
  `repl-next-input`, `repl-next-turn`, `repl-previous-turn`,
  `repl-interrupt`), as the open fake keeps each run
  (`ReplApiTest.OpenFake.runs`).
- **Before the link** (`unlinkedChecks`): `agent-start` handled and
  nothing stepped, so the open fake's session job has not run and the
  backend's start has not posted `acp-repl-open`: the aliases and `RET`
  each run the REPL's command D11 names; `agent-stop` ends the
  conversation `session stopped` at once, and the open, once handled,
  stops that session instead of running it, so the agents fake holds no
  request; and a close asked before the session job runs, so the open it
  posts is handled after the close, leaves no mirror in the store (the
  core drops a cancelled job's posts, so that open never comes); and an
  `acp-repl-open` of record 1's tag naming the closed buffer, run by name
  as a start in that buffer posts it, links no mirror and starts no pump.
- **An untagged restart** (`untaggedRestartChecks`): a REPL buffer of
  claude-code's backend opened with no tag, as `:repl claude-code` opens
  one, mints record 1; its session stopped and the backend started again
  in the same buffer, untagged, as the REPL's restart starts it, relinks
  that one conversation: the store still holds only record 1, the new
  session's permission request is answered by `agent-answer`, and
  `agent-stop` stops the new session, leaving the agents fake holding no
  request.
- **Every opener reaches the REPL** (`openerChecks`, AC8): a typed
  `agent-start`, a package's `AgentsApi.start`, `agent-new`'s `RET` and
  `s` (on the launcher's stage, `withLauncher`) and `agent-visit`'s resume
  (after a restart, `withStateHost`) each make exactly one open request of
  the open fake, for its opener, and leave no buffer in the old major mode
  `agent-conversation` (`test-old-mode`); `agent-list`'s `o` shows the
  REPL buffer.
- **The old buffer is not reached** (`oldBufferUnreachedChecks`, AC8): one
  REPL session driven end to end (start, a prompt whose reply streams, a
  tool call shown whole, `agent-set-option` and the settings transient, a
  permission's `agent-answer`, `agent-stop`, then the close) never starts
  the job `agent-session`, the only poster of `agent-opened` and
  `agent-events`, as the host's job lines say, and leaves no buffer in the
  mode `agent-conversation`.

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- The text the chat key checks write into the REPL buffer: a prompt
(row 0), a reply holding a fenced code block of two rows (rows 1 to 4) and
the line `Done.` (row 5), an edit's call naming `/work/example/notes.txt`
(rows 6 and 7), an edit's call naming the relative `notes.txt` (rows 8 and
9) and a shell command's call naming no file (row 10). -/
def chatText : String :=
  "> Read notes.txt.\n```rust\nlet a = 1;\nlet b = 2;\n```\nDone.\n[-] edit: Edit notes.txt\n  /work/example/notes.txt\n[-] edit: Edit notes.txt\n  notes.txt\n[-] execute: Run the tests\n"

/-- The byte each row of `chatText` starts at. -/
def chatRow (row : Nat) : Nat :=
  bytesOf (((chatText.splitOn "\n").toArray).extract 0 row)

/-- The fold the chat key checks declare over the rows `first` to `last` of
`chatText` for the item `item`, with the inner key `key`, keyed as the REPL
keys an item's (`ReplApi.Layout`). -/
def chatFold (first last : Nat) (item key text : String) : Foldable :=
  { start := chatRow first, stop := chatRow (last + 1) - 1
    key := ReplApi.Layout.foldKey (ReplApi.Layout.itemKey item 0) key, text, folded := false }

/-- The id of the call whose location is the relative `notes.txt`. -/
def relativeCallId : String :=
  "call-relative-1"

/-- The fold of the reply's code block's rows of `chatText`. -/
def codeFold : Foldable :=
  chatFold 2 3 "1/message/m" (Markdown.codeKey 1) "code"

/-- The folds the chat key checks declare over `chatText`, keyed as the REPL
keys an item's, each shown: the reply's code block's rows, and each call's
rows. -/
def chatFolds : Array Foldable :=
  #[codeFold, chatFold 6 7 (Acp.Repl.callItemId false "call-edit-1") "call-edit-1" "call",
    chatFold 8 9 (Acp.Repl.callItemId false relativeCallId) relativeCallId "call",
    chatFold 10 10 (Acp.Repl.callItemId false "call-bash-1") "call-bash-1" "call"]

/-- The check's command that writes `chatText` and `chatFolds` into the
focused buffer, as the REPL would draw them. -/
def chatWriteName : String :=
  "test-chat-write"

/-- The check's command that writes `chatText` and `chatFolds`, then folds
the code block (`codeFold`). -/
def chatWriteFoldedName : String :=
  "test-chat-write-folded"

/-- Writes `chatText` and `chatFolds` into `call`'s buffer, the code block
folded when `folded`. -/
def writeChat (folded : Bool) (call : Call) : EditorM Unit := do
  let id := call.target.window.buffer
  let .ok held ← id.text | return
  held.replaceRange 0 (← held.byteLength) chatText
  discard <| id.setFolds chatFolds
  if folded then
    discard <| id.setFolded codeFold.key true

/-- The chat checks' own package: `test-chat-write` and
`test-chat-write-folded`. -/
def chatPackage : Package :=
  { name := "test-chat"
    setup := do
      commandWith chatWriteName (writeChat false)
      commandWith chatWriteFoldedName (writeChat true) }

/-- The prompt of `chatScript` whose turn gives the calls the refusals of
`agent-follow-call` are checked on. -/
def callsPrompt : String :=
  "calls"

/-- The edit `editPending` at the relative path `notes.txt`. -/
def relativeCall : ToolCall :=
  { Fake.editPending with
    id := relativeCallId, locations := #[("notes.txt", none)] }

/-- `Fake.fixture`, but the prompt `calls` gives the edit `editPending`, the
edit at the relative `notes.txt` (`relativeCall`) and the shell command
`bashRunning`, which names no file, then the turn's end. -/
def chatScript : Fake.Script :=
  { Fake.fixture with
    onPrompt := fun turn text =>
      if text == callsPrompt then
        [.event (.toolCall Fake.editPending), .event (.toolCall relativeCall),
          .event (.toolCall Fake.bashRunning), .endTurn "end_turn"]
      else Fake.fixture.onPrompt turn text }

/-- What the check's command `name` says, run on the focused view. -/
def ranProbe (session : Session) (name : String) : IO String := do
  session.ask [.run name]
  session.echo

/-- What the open fake says it took (`test-probe-open-fake`). -/
def openFakeOf (session : Session) : IO String := do
  session.ask [.run openFakeProbe]
  session.echo

/-- The number of open requests the open fake took, as `openFakeOf` says. -/
def requestCount (said : String) : Nat :=
  match said.splitOn "requests [" with
  | _ :: rest :: _ =>
    let inside := (rest.splitOn "] orders").headD ""
    if inside.isEmpty then 0 else (inside.splitOn "; ").length
  | _ => 0

/-- The check's command that says how many replaces of the item its words
name the open fake's sessions sent. -/
def chatReplacesName : String :=
  "test-chat-replaces"

/-- How many replaces of the item `id` the open fake's sessions sent. -/
def replacesOf (session : Session) (id : String) : IO Nat := do
  return (numberAfter (← echoAfter session s!"{chatReplacesName} {id}") s!"replaces {id}: ").getD 0

/-- The package of `test-chat-replaces`. -/
def replacesPackage : Package :=
  { name := "test-chat-replaces"
    setup := do
      commandWith chatReplacesName fun call => do
          let id := (wordsOf call).headD ""
          let count :=
            ((← ReplApiTest.OpenFake.events).filter fun (_, event) =>
                match event with
                | .replace item => item.id == id
                | _ => false).size
          message s!"replaces {id}: {count}"
      exCommand chatReplacesName chatReplacesName (takes := .text) }

/-- The name of the check's command that says, in the echo area, each run
of a REPL command the open fake kept, with its buffer and arguments. -/
def chatRunsName : String :=
  "test-chat-runs"

/-- A run the open fake kept as `test-chat-runs` says it:
`<buffer>:<name> <arguments>`. -/
def runLine (run : Nat × String × List Argument) : String :=
  let (buffer, name, arguments) := run
  s!"{buffer}:{name} {repr arguments}"

/-- The package of `test-chat-runs`. -/
def runsPackage : Package :=
  { name := "test-chat-runs"
    setup := do
      commandWith chatRunsName fun _ => do
          message
              s!"runs: [{"; ".intercalate ((← ReplApiTest.OpenFake.runs).toList.map runLine)}]" }

/-- What `test-chat-runs` says. -/
def runsOf (session : Session) : IO String := do
  session.ask [.run chatRunsName]
  session.echo

/-- The runs `test-chat-runs` says for the buffer `buffer`: each command's
name, then its arguments, in the order run. -/
def expectedRuns (buffer : Nat) (runs : List (String × List Argument)) : String :=
  s!"runs: [{"; ".intercalate (runs.map fun (name, arguments) => runLine (buffer, name, arguments))}]"

/-- The aliases of D11 that take no text and the REPL's command each runs. -/
def plainAliases : List (String × String) :=
  [(Acp.Conversation.sendInputName, ReplApi.sendName),
    (Acp.Conversation.previousPromptName, ReplApi.previousInputName),
    (Acp.Conversation.nextPromptName, ReplApi.nextInputName),
    (Acp.Conversation.nextTurnName, ReplApi.nextTurnName),
    (Acp.Conversation.previousTurnName, ReplApi.previousTurnName),
    (Acp.Conversation.cancelName, ReplApi.interruptName)]

/-- The name of the check's command that says, in the echo area, the REPL
buffer and the REPL session of record 1's mirror:
`chat buffer: <buffer> repl <session>`. -/
def chatBufferName : String :=
  "test-chat-buffer"

/-- The package of `test-chat-buffer`. -/
def chatBufferPackage : Package :=
  { name := "test-chat-buffer"
    setup := do
      commandWith chatBufferName fun _ => do
          let mirror ← Acp.Conversation.conversation? 1
          message s!"chat buffer: {mirror.bind (·.buffer)} repl {mirror.bind (·.repl)}" }

/-- What `test-chat-buffer` says. -/
def chatOf (session : Session) : IO String := do
  session.ask [.run chatBufferName]
  session.echo

/-- The REPL buffer of record 1's mirror, as `test-chat-buffer` says it. -/
def chatBufferOf (session : Session) : IO (Option Nat) := do
  session.ask [.run chatBufferName]
  let said ← session.echo
  return numberAfter said "chat buffer: (some "

/-- Whether any buffer is in the old major mode `agent-conversation`. -/
def oldModeName : String :=
  "test-old-mode"

/-- The package of `test-old-mode`. -/
def oldModePackage : Package :=
  { name := "test-old-mode"
    setup := do
      commandWith oldModeName fun _ => do
          let old :=
            (← editorState).buffers.any fun buffer =>
              buffer.any (·.major == some Acp.Conversation.modeName)
          message s!"old mode: {old}" }

/-- What `test-old-mode` says. -/
def oldModeOf (session : Session) : IO String := do
  session.ask [.run oldModeName]
  session.echo

/-- The prompt of `spanScript` whose turn gives a call with more output than
the view shows. -/
def printedPrompt : String :=
  "printed"

/-- The call `spanScript`'s prompt `printed` gives: 25 lines of output, more
than the view's line count, so its drawing has a hidden-lines span. -/
def printedCall : ToolCall :=
  printed 25

/-- `Fake.fixture`, but the prompt `printed` gives `printedCall`, its turn
left open: an item's change between turns waits for the next turn
(docs/design/agent-hosting.md, "Turns"), so the call is shown whole within
the turn. -/
def spanScript : Fake.Script :=
  { Fake.fixture with
    onPrompt := fun turn text =>
      if text == printedPrompt then [.event (.toolCall printedCall)]
      else Fake.fixture.onPrompt turn text }

/-- The command of the hidden-lines span of the latest drawing of the item
`item` among `events` that has one: its link's, which runs
`agent-show-output`. -/
def spanInvocation? (events : Array (Nat × ReplApi.Event)) (item : String) : Option Invocation :=
  events.toList.reverse.findSome? fun (_, event) =>
    let drawn :=
      match event with
      | .add drawn | .replace drawn => if drawn.id == item then some drawn.content else none
      | _ => none
    match drawn with
    | some (.rich rich) =>
      rich.links.findSome? fun link =>
        match link.target with
        | .command invocation =>
          if invocation.command == Acp.Conversation.showOutputName then some invocation else none
        | _ => none
    | _ => none

/-- The name of the check's command that follows the hidden-lines span of
the item its first word names (`spanInvocation?`), as pressing the span's
row does: with a second word, its call's id replaced by that word, and with
a third, its session's number by that number, as a span drawn for another
call or a stale session would hold. -/
def chatSpanName : String :=
  "test-chat-span"

/-- The package of `test-chat-span`. -/
def spanPackage : Package :=
  { name := "test-chat-span"
    setup := do
      commandWith chatSpanName fun call => do
          let item :: rest := wordsOf call | return
          let some invocation := spanInvocation? (← ReplApiTest.OpenFake.events) item
            | message "span: none"
          let arguments :=
            match rest, invocation.arguments with
            | [id], [_, session] => [.str id, session]
            | [id, session], [_, held] => [.str id, (session.toNat?.map .nat).getD held]
            | _, arguments => arguments
          Links.followTarget call (.command { invocation with arguments })
      exCommand chatSpanName chatSpanName (takes := .text) }

/-- Puts the cursor at the start of the row `row`, presses the localleader
and `suffix`, and returns what the echo area then says and where the
cursor's head then is, as `test-probe-head` says it. -/
def pressedAt (session : Session) (row : Nat) (suffix : String) : IO (String × String) := do
  discard <| exStepped session s!"{cursorToRow} {row}"
  pressLocal session suffix
  let said ← session.echo
  return (said, ← ranProbe session headProbe)

/-- How `test-probe-folds` says the code block's fold of `chatFolds`, shown
or folded. -/
def codeFoldSaid (folded : Bool) : String :=
  s!"{codeFold.key} {codeFold.start}-{codeFold.stop} {if folded then "folded" else "shown"}"

/-- The checks of the minor mode `agent-chat`'s keys (the module docs). -/
def chatKeyChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 AC2: the localleader's k in an agent REPL buffer stops the session through the backend's stop"
      run :=
        withConversation context packages Fake.fixture fun session _ fakes => do
          unless ← started session do
            return false
          pressLocal session "k"
          let killed := (← fakes.services.processes.model).killed
          let lines ← conversationLines session
          saw
              (killed == #[agentChild.command] &&
                lines.contains "-- session ended: session stopped")
              s!"killed {repr killed}; lines {lines}" },
    { name :=
        "phase 6 AC2: the localleader's o in an agent REPL buffer opens the transient agent-settings"
      run :=
        withConversation context packages Fake.modelSwitch (extra := #[TransientApiTest.fake])
          fun session _ _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          session.ask [.run transientProbe]
          let said ← session.echo
          unless ← stopped session do
            return false
          saw (says said s!"transient: {Acp.Conversation.SettingsMenu.name} [") said },
    { name :=
        "phase 6 AC2: ] and [ move to a code block of the REPL buffer's folds, y copies it, and RET on a tool call's row follows its location"
      run :=
        withConversation context packages Fake.fixture (extra := #[chatPackage]) fun session _ _ =>
          do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.ask [.run chatWriteName]
          session.step
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          pressLocal session "]"
          let next ← ranProbe session headProbe
          unless ← exStepped session s!"{cursorToRow} 7" do
            return false
          pressLocal session "["
          let previous ← ranProbe session headProbe
          unless ← exStepped session s!"{cursorToRow} 2" do
            return false
          pressLocal session "y"
          let register ← ranProbe session registerProbe
          unless ← exStepped session s!"{cursorToRow} 6" do
            return false
          pressRole session .activate
          let place ← ranProbe session placeProbe
          saw
              (says next s!"head: {chatRow 2}" && says previous s!"head: {chatRow 2}" &&
                says register "register: linewise let a = 1; | let b = 2; | " &&
                says place "place: /work/example/notes.txt")
              s!"next {next}; previous {previous}; register {register}; place {place}" },
    { name :=
        "phase 6 review: in a REPL buffer agent-follow-call off every call says there is no tool call on this line, RET on a call at a relative path says it is not absolute and on one naming no file says so, and nothing is visited"
      run :=
        withConversation context packages chatScript (extra := #[chatPackage]) fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {callsPrompt}" do
            return false
          session.ask [.run chatWriteName]
          session.step
          -- `Done.`'s row, prose: run by name, as `RET` there sends.
          unless ← exStepped session s!"{cursorToRow} 5" do
            return false
          session.ask [.run Acp.Conversation.followCallName]
          session.step
          let offCall ← session.echo
          let offPlace ← ranProbe session placeProbe
          unless ← exStepped session s!"{cursorToRow} 8" do
            return false
          pressRole session .activate
          let relative ← session.echo
          unless ← exStepped session s!"{cursorToRow} 10" do
            return false
          pressRole session .activate
          let noFile ← session.echo
          let place ← ranProbe session placeProbe
          let jumps ← ranProbe session jumpsProbe
          unless ← stopped session do
            return false
          let name := Acp.Conversation.followCallName
          saw
              (says offCall s!"{name}: no tool call on this line" &&
                says relative
                  s!"{name}: notes.txt is not an absolute path, so it cannot be opened" &&
                says noFile s!"{name}: the tool call names no file" &&
                says offPlace "place: *agent: claude-code example@example* 5" &&
                says place "place: *agent: claude-code example@example* 10" &&
                says jumps "jumps: none")
              s!"off call {offCall} at {offPlace}; relative {relative}; no file {noFile} at {place}; {jumps}" },
    { name :=
        "phase 6 review: in a REPL buffer ] on and after the last code block and [ on and before the first say so and leave the cursor, y off every block says so and leaves the register, and ] onto a folded block shows it"
      run :=
        withConversation context packages Fake.fixture (extra := #[chatPackage]) fun session _ _ =>
          do
          unless ← started session do
            return false
          session.ask [.run chatWriteName]
          session.step
          let onLast ← pressedAt session 2 "]"
          let pastLast ← pressedAt session 10 "]"
          let onFirst ← pressedAt session 2 "["
          let beforeFirst ← pressedAt session 0 "["
          discard <| pressedAt session 2 "y"
          let (offBlock, _) ← pressedAt session 5 "y"
          let register ← ranProbe session registerProbe
          session.ask [.run chatWriteFoldedName]
          session.step
          let folded ← ranProbe session foldsProbe
          let (_, landed) ← pressedAt session 0 "]"
          let shown ← ranProbe session foldsProbe
          unless ← stopped session do
            return false
          let after := s!"{Acp.Conversation.nextCodeName}: no code block after the cursor"
          let before := s!"{Acp.Conversation.previousCodeName}: no code block before the cursor"
          let stayed (pressed : String × String) (row : Nat) (words : String) : Bool :=
            says pressed.1 words && says pressed.2 s!"head: {chatRow row}\""
          saw
              (stayed onLast 2 after && stayed pastLast 10 after && stayed onFirst 2 before &&
                stayed beforeFirst 0 before &&
                says offBlock s!"{Acp.Conversation.copyCodeName}: no code block at the cursor" &&
                says register "register: linewise let a = 1; | let b = 2; | " &&
                says folded (codeFoldSaid true) &&
                says landed s!"head: {chatRow 2}\"" &&
                says shown (codeFoldSaid false))
              s!"on last {onLast}; past last {pastLast}; on first {onFirst}; before first {beforeFirst}; off block {offBlock}; {register}; folded {folded}; landed {landed}; shown {shown}" },
    { name :=
        "phase 6 AC2: agent-show-output typed in the REPL buffer has the service hand back the call drawn whole, a replace of its item"
      run :=
        withConversation context packages Fake.fixture (extra := #[replacesPackage])
          fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} work" do
            return false
          let before ← replacesOf session "call/call-bash-1"
          unless ← exStepped session s!"{Acp.Conversation.showOutputName} call-bash-1" do
            return false
          let after ← replacesOf session "call/call-bash-1"
          let unknown ← echoAfter session s!"{Acp.Conversation.showOutputName} call-none"
          unless ← stopped session do
            return false
          saw
              (after == before + 1 &&
                says unknown s!"{Acp.Conversation.showOutputName}: no tool call call-none")
              s!"before {before}; after {after}; unknown {unknown}" },
    { name :=
        "phase 6 AC2: a call's hidden-lines span, followed as its row is, runs agent-show-output <id> <n>, which has the service hand back the call drawn whole, a replace of its item; for an unknown id or a stale session it is refused under agent-show-output with the service's words, and nothing is replaced"
      run :=
        withConversation context packages spanScript (extra := #[replacesPackage, spanPackage])
          fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {printedPrompt}" do
            return false
          let item := Acp.Repl.callItemId false printedCall.id
          let before ← replacesOf session item
          unless ← exStepped session s!"{chatSpanName} {item}" do
            return false
          let shown ← replacesOf session item
          let unknown ← echoAfter session s!"{chatSpanName} {item} call-none"
          let stale ← echoAfter session s!"{chatSpanName} {item} {printedCall.id} 99"
          let after ← replacesOf session item
          unless ← stopped session do
            return false
          let name := Acp.Conversation.showOutputName
          saw
              (shown == before + 1 && after == shown &&
                says unknown s!"{name}: no tool call call-none" &&
                says stale s!"{name}: no session 99")
              s!"before {before}; shown {shown}; unknown {unknown}; stale {stale}; after {after}" }]

/-- The check that the aliases run the REPL's commands (the module docs). -/
def aliasChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 D11: in a linked REPL buffer agent-send-input, agent-previous-prompt, agent-next-prompt, agent-next-turn, agent-previous-turn and agent-cancel each run exactly the REPL's command D11 names"
      run :=
        withConversation context packages Fake.fixture (extra := #[runsPackage, chatBufferPackage])
          fun session _ _ => do
          unless ← started session do
            return false
          let some buffer ← chatBufferOf session | saw false "no chat buffer"
          -- Run by name, as a key would run it: the turn commands have no
          -- ex name.
          for (alias, _) in plainAliases do
            session.ask [.run alias]
            session.step
          let runs ← runsOf session
          unless ← stopped session do
            return false
          let expected := expectedRuns buffer (plainAliases.map fun (_, name) => (name, []))
          saw (says runs expected) s!"runs {runs}; expected {expected}" }]

/-- The name of the check's command that runs `acp-repl-open` for a session
`99` of record 1's tag in the REPL buffer record 1's mirror was shown in,
as the start of a session in that buffer posts it. -/
def lateOpenName : String :=
  "test-chat-late-open"

/-- The package of `test-chat-late-open`: the buffer is read from the open
fake's first request's buffer, the one `agent-start` made. -/
def lateOpenPackage : Package :=
  { name := "test-chat-late-open"
    setup := do
      commandWith lateOpenName fun call => do
          let some (buffer, _) := (← ReplApiTest.OpenFake.events).toList.head? | return
          let start : ReplApi.Start :=
            { context := .workspace root, tag := some "1 claude-code", buffer := some buffer }
          discard <|
              runCommand Acp.Repl.openName
                { target := call.target
                  arguments := Acp.Repl.openArguments 99 Acp.defaultAgent root start } }

/-- The name of the check's command that asks the REPL for a buffer of
claude-code's backend in the workspace with no tag, as a typed `:repl
claude-code` opens one. -/
def openUntaggedName : String :=
  "test-chat-open-untagged"

/-- The name of the check's command, and its job, that start claude-code's
backend again in the REPL buffer of the first mirror, untagged and with no
resume, as the REPL's restart starts a buffer's fresh session after
stopping its old one (`ReplApi.Start`: the same tag, none, and buffer),
then hand that session the input `ask`. -/
def restartName : String :=
  "test-chat-restart"

/-- The job of `test-chat-restart` (`restartName`): the backend's start in
the buffer its argument names, then the input `ask`. -/
def restartWork (backends : Array ReplApi.Backend) (arguments : List Argument) : Work := fun _ => do
  let [.nat buffer] := arguments | throw s!"{restartName}: no buffer"
  let some backend := ReplApi.Backend.choose backends Acp.defaultAgent
    | throw s!"{restartName}: no backend {Acp.defaultAgent}"
  match ← backend.start { context := .workspace root, buffer := some buffer } with
  | .error refusal =>
    return message s!"{restartName}: {refusal.describe}"
  | .ok started =>
    discard <| backend.order started.session (.input "ask")
    return pure ()

/-- The package of `test-chat-open-untagged` and `test-chat-restart`. -/
def restartPackage : Package :=
  { name := "test-chat-restart"
    setup := do
      commandWith openUntaggedName fun call => do
          discard <|
              ReplApi.open call.target
                { backend := Acp.defaultAgent, context := .workspace root
                  opener := openUntaggedName }
      commandWith restartName fun _ => do
          let some buffer := (← Acp.Conversation.conversations).findSome? (·.buffer) | return
          discard <| startJob restartName [.nat buffer]
      Extension.workJob ReplApi.Backend restartName restartWork }

/-- The checks of a REPL session started with no tag, then restarted (the
module docs). -/
def untaggedRestartChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 review: an untagged REPL session restarted in its buffer relinks the buffer's one conversation, so agent-answer and agent-stop act on the new session"
      run :=
        withConversation context packages Fake.fixture (extra := #[restartPackage])
          fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          session.ask [.run openUntaggedName]
          session.step
          let first ← storeProbe session
          -- The restart's stop of the old session, then its fresh start in
          -- the same buffer, which is handed `ask`, whose permission
          -- request parks.
          unless ← stopped session do
            return false
          session.ask [.run restartName]
          session.step
          let restarted ← storeProbe session
          let pending := !(← fake.quiescent)
          let answered ← echoAfter session s!"{Acp.Conversation.answerName} 1 allow-once"
          let answers := (← ordersOf fake).filter (· == .answer 1 "allow-once")
          unless ← stopped session do
            return false
          let quiescent ← fake.quiescent
          let store ← storeProbe session
          saw
              (says first "store: [1], " && says restarted "store: [1], " && pending &&
                !says answered s!"{Acp.Conversation.answerName}: " &&
                answers.size == 1 &&
                quiescent &&
                says store "store: [1], ")
              s!"first {first}; restarted {restarted}; pending {pending}; answered {answered}; answers {answers.size}; quiescent {quiescent}; store {store}" }]

/-- Opens the marker file and runs `agent-start` with nothing stepped after
it: the open fake has made the REPL buffer and queued its session job,
which has not run, so the backend's start has not posted `acp-repl-open`
and the mirror is not linked. Whether the host handled it. -/
def openedUnlinked (session : Session) : IO Bool := do
  session.ask [.reload]
  session.ask [.open opened]
  session.step
  sendEx session Acp.Conversation.startName
  session.handled

/-- Presses the keys the test scheme puts `role` on and has the host handle
them, stepping no fake. -/
def pressHandled (session : Session) (role : Role) : IO Bool := do
  for key in (TestScheme.scheme.roleKey role).getD [] do
    session.press key
  session.handled

/-- The checks of a REPL buffer before its session's open is linked (the
module docs). -/
def unlinkedChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 review: in a REPL buffer before its session's open is linked, every alias and RET run the REPL's command D11 names"
      run :=
        withConversation context packages Fake.fixture (extra := #[runsPackage, chatBufferPackage])
          fun session _ _ => do
          unless ← openedUnlinked session do
            return false
          let early ← chatOf session
          let some buffer ← chatBufferOf session | saw false s!"no chat buffer: {early}"
          for (alias, _) in plainAliases do
            session.ask [.run alias]
          unless ← pressHandled session .activate do
            return false
          let runs ← runsOf session
          session.step
          unless ← stopped session do
            return false
          let expected :=
            expectedRuns buffer
              (plainAliases.map (fun (_, name) => (name, [])) ++ [(ReplApi.activateName, [])])
          saw (says early "repl none" && says runs expected)
              s!"early {early}; runs {runs}; expected {expected}" },
    { name :=
        "phase 6 review: agent-stop in a REPL buffer before its session's open is linked ends the conversation stopped, and the open then stops that session instead of running it"
      run :=
        withConversation context packages Fake.fixture (extra := #[chatBufferPackage])
          fun session fake _ => do
          unless ← openedUnlinked session do
            return false
          let early ← chatOf session
          session.ask [.run Acp.Conversation.stopName]
          session.step
          let lines ← conversationLines session
          let quiescent ← fake.quiescent
          let table ← tableText session
          saw
              (says early "repl none" && lines.contains "-- session ended: session stopped" &&
                quiescent &&
                table.endsWith "|session stopped")
              s!"early {early}; lines {lines}; quiescent {quiescent}; table {table}" },
    { name :=
        "phase 6 review: closing a REPL buffer before its session's open is linked leaves no conversation behind once that open is handled"
      run :=
        withConversation context packages Fake.fixture fun session fake fakes => do
          unless ← openedUnlinked session do
            return false
          -- The close is asked before any fake steps, so the open the
          -- session job then posts is handled after the close.
          session.send (.run BuffersApi.closeName)
          let ran ← stepFakes fakes
          session.step
          let store ← storeProbe session
          let quiescent ← fake.quiescent
          let table ← tableText session
          saw (ran && says store "store: []" && quiescent && table.endsWith "|buffer closed")
              s!"ran {ran}; store {store}; quiescent {quiescent}; table {table}" },
    { name :=
        "phase 6 review: an acp-repl-open of record 1's tag naming a buffer that has closed links no mirror and runs no session"
      run :=
        withConversation context packages Fake.fixture (extra := #[lateOpenPackage])
          fun session fake _ => do
          unless ← started session do
            return false
          session.ask [.run BuffersApi.closeName]
          session.step
          let closed ← storeProbe session
          session.ask [.run lateOpenName]
          session.step
          let store ← storeProbe session
          let quiescent ← fake.quiescent
          let pumps :=
            (← session.output.get).filter fun line =>
              line.startsWith "job " && says line s!" {Acp.Repl.pumpJob}: started"
          saw (says closed "store: []" && says store "store: []" && quiescent && pumps.size == 1)
              s!"closed {closed}; store {store}; quiescent {quiescent}; pumps {pumps}" }]

/-- The checks that every opener reaches the REPL (the module docs). -/
def openerChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 AC8: a typed agent-start and a package's start each make one open request of claude-code's backend in the workspace, tagged with its record, and no old conversation buffer"
      run :=
        withConversation context packages workingAgent (extra := #[starterPackage, oldModePackage])
          fun session _ _ => do
          unless ← started session do
            return false
          let typed ← openFakeOf session
          session.ask [.run startRequestName]
          session.step
          let both ← openFakeOf session
          let old ← oldModeOf session
          saw
              (requestCount typed == 1 &&
                says typed
                  s!"claude-code {root} none (some (1 claude-code)) (some (*agent: claude-code example@example*)) none true agent-start" &&
                requestCount both == 2 &&
                says both "(some (2 claude-code))" &&
                says both s!"(some ({promptText}))" &&
                says old "old mode: false")
              s!"typed {typed}; both {both}; {old}" },
    { name :=
        "phase 6 AC8: agent-new's RET makes one open request of the REPL, shown, and no old conversation buffer"
      run :=
        withLauncher context packages (extra := #[oldModePackage]) fun session _ _ => do
          inBothCheckouts session
          unless ← openLauncher session do
            return false
          toWorktree session
          pressKeys session "RET"
          let asked ← openFakeOf session
          let old ← oldModeOf session
          unless ← stopped session do
            return false
          saw
              (requestCount asked == 1 && says asked " true agent-start]" &&
                says old "old mode: false")
              s!"open fake {asked}; {old}" },
    { name :=
        "phase 6 AC8: agent-new's s makes one open request of the REPL, unshown, and no old conversation buffer"
      run :=
        withLauncher context packages (extra := #[oldModePackage]) fun session _ _ => do
          inBothCheckouts session
          unless ← openLauncher session do
            return false
          toWorktree session
          pressKeys session "s"
          let asked ← openFakeOf session
          let old ← oldModeOf session
          saw
              (requestCount asked == 1 && says asked " false agent-start]" &&
                says old "old mode: false")
              s!"open fake {asked}; {old}" },
    { name :=
        "phase 6 AC8: agent-visit's resume after a restart makes one open request of the REPL, resuming, and no old conversation buffer"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model (extra := #[oldModePackage])
            fun session _ _ => do
            restored session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let asked ← openFakeOf session
            let old ← oldModeOf session
            saw
                (requestCount asked == 1 && says asked "(some sess-0001)" &&
                  says asked " true agent-visit]" &&
                  says old "old mode: false")
                s!"open fake {asked}; {old}" },
    { name := "phase 6 AC8: agent-list's o shows the agent's REPL buffer"
      run :=
        withConversation context packages workingAgent (extra := #[oldModePackage])
          fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session Acp.Conversation.listName do
            return false
          unless ← exStepped session s!"{cursorToAgent} 1" do
            return false
          pressLocal session "o"
          let place ← ranProbe session placeProbe
          let old ← oldModeOf session
          saw
              (says place "place: *agent: claude-code example@example*" &&
                says old "old mode: false")
              s!"{place}; {old}" }]

/-- The check that no agent command reaches the old buffer (the module
docs). -/
def oldBufferUnreachedChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6 AC8: a REPL session driven end to end, its session run by acp's REPL pump, never starts agent-session, draws nothing of the old buffer and leaves no buffer in the mode agent-conversation"
      run :=
        withConversation context packages Fake.fixture (extra := #[oldModePackage])
          fun session _ _ => do
          let before := (← session.output.get).size
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          unless ← exStepped session s!"{Acp.Conversation.showOutputName} call-edit-1" do
            return false
          unless ← exStepped session s!"{Acp.Conversation.setOptionName} mode mode-ask" do
            return false
          pressLocal session "o"
          unless ← exStepped session s!"{Acp.Conversation.promptName} ask" do
            return false
          unless ← exStepped session s!"{Acp.Conversation.answerName} 1 {Contract.allow}" do
            return false
          -- The old buffer's `agent-opened` and `agent-events` keep what
          -- they drew in acp's extents record; the mirror keeps none.
          let shown ← echoAfter session s!"{shownProbe} 1"
          unless ← stopped session do
            return false
          session.ask [.run BuffersApi.closeName]
          session.step
          let lines := (← session.output.get).extract before (← session.output.get).size
          let jobsNamed (name : String) :=
            lines.filter fun line => line.startsWith "job " && says line s!" {name}:"
          let old ← oldModeOf session
          saw
              ((jobsNamed Acp.Conversation.sessionJob).isEmpty &&
                !(jobsNamed Acp.Repl.pumpJob).isEmpty &&
                !says shown "wrote [" &&
                says old "old mode: false")
              s!"jobs {jobsNamed Acp.Conversation.sessionJob}; pumps {(jobsNamed Acp.Repl.pumpJob).size}; {shown}; {old}" }]

end AcpTest.Linked
