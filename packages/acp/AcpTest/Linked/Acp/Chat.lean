import AcpTest.Linked.Acp.Conversation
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
  `agent-settings`; over a reply's code block and a tool call the check
  writes into the buffer, with folds keyed as the REPL keys an item's
  (`ReplApi.Layout`), `]` and `[` move to the code block and `y` copies it,
  and `RET` on the call's row follows its location; and the show-output
  span's command, `agent-show-output <id>` typed in the buffer, has the
  service hand back the call drawn whole, which the REPL takes as a replace
  of its item.
- **The aliases run the REPL's commands** (`aliasChecks`, D11): in a
  linked REPL buffer, `agent-send-input`, `agent-previous-prompt`,
  `agent-next-prompt`, `agent-next-turn`, `agent-previous-turn` and
  `agent-cancel`, each run by name as a key runs it, run exactly the REPL's
  command D11 names, in that buffer, with no arguments (`repl-send`, `repl-previous-input`,
  `repl-next-input`, `repl-next-turn`, `repl-previous-turn`,
  `repl-interrupt`), as the open fake keeps each run
  (`ReplApiTest.OpenFake.runs`).
- **Every opener reaches the REPL** (`openerChecks`, AC8): a typed
  `agent-start`, a package's `AgentsApi.start`, `agent-new`'s `RET` and
  `s`, and `agent-visit`'s resume each make exactly one open request of the
  open fake, and no buffer is in the old major mode `agent-conversation`;
  `agent-list`'s `o` shows the REPL buffer.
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

/-- The text the chat key checks write into the REPL buffer: a prompt, a
reply holding a fenced code block of two rows, and an edit's call naming
`notes.txt`. -/
def chatText : String :=
  "> Read notes.txt.\n```rust\nlet a = 1;\nlet b = 2;\n```\nDone.\n[-] edit: Edit notes.txt\n  /work/example/notes.txt\n"

/-- The byte each row of `chatText` starts at. -/
def chatRow (row : Nat) : Nat :=
  bytesOf (((chatText.splitOn "\n").toArray).extract 0 row)

/-- The folds the chat key checks declare over `chatText`, keyed as the REPL
keys an item's: the reply's code block's rows, and the edit call's two
rows. -/
def chatFolds : Array Foldable :=
  #[{ start := chatRow 2, stop := chatRow 4 - 1
      key := ReplApi.Layout.foldKey (ReplApi.Layout.itemKey "1/message/m" 0) (Markdown.codeKey 1)
      text := "code", folded := false },
    { start := chatRow 6, stop := chatRow 8 - 1
      key := ReplApi.Layout.foldKey (ReplApi.Layout.itemKey "call/call-edit-1" 0) "call-edit-1"
      text := "call", folded := false }]

/-- The check's command that writes `chatText` and `chatFolds` into the
focused buffer, as the REPL would draw them. -/
def chatWriteName : String :=
  "test-chat-write"

/-- The chat checks' own package: `test-chat-write`. -/
def chatPackage : Package :=
  { name := "test-chat"
    setup := do
      commandWith chatWriteName fun call => do
          let id := call.target.window.buffer
          let .ok held ← id.text | return
          held.replaceRange 0 (← held.byteLength) chatText
          discard <| id.setFolds chatFolds }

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

/-- The index of the REPL buffer the open fake made for the first request,
as the store's mirror of record 1 says it. -/
def chatBufferName : String :=
  "test-chat-buffer"

/-- The package of `test-chat-buffer`. -/
def chatBufferPackage : Package :=
  { name := "test-chat-buffer"
    setup := do
      commandWith chatBufferName fun _ => do
          let buffer := (← Acp.Conversation.conversation? 1).bind (·.buffer)
          message s!"chat buffer: {buffer}" }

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
              s!"before {before}; after {after}; unknown {unknown}" }]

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
