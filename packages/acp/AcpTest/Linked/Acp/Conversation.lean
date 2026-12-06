import Acp.ClaudeCode
import Acp.Conversation
import AcpTest.Check
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Stage
import AcpTest.Support.View
import AgentsApiTest.Fake
import AgentsApiTest.Linked.StartContract
import BuffersApiTest.Fake
import Editor.Markdown.Doc
import Editor.Process.Model
import Editor.Test.Linked.Host
import Editor.Test.Markdown
import Editor.Test.Minibuffer
import TransientApiTest.Fake

/-!
# Linked tests: `Acp/Conversation.lean`

A session and its conversation buffer through the headless host stepped on
the check's thread (`Editor.Test.Linked.Stage.stepped`), its service
`agents-api`'s fake (`AgentsApiTest.Fake`, handed the stage as a package's
own fake) and the agent's child the stage's process fake, paused for ever:
so every job's code, every request and every completion runs on a step of
the check's, and the clock moves only when the check advances it. The
stage, its packages and the helpers the checks type and read with are
`AcpTest/Linked/Support/Stage.lean`'s. Each AC check opens
`/work/example/lakefile.lean`, starts a session with `agent-start`, and
types `agent-prompt Read notes.txt.` on the kit's ex line.

- **AC1**: the reply, the tool call and its final diff are shown, the
  call's content in the buffer from the first batch.
- **AC2**: the default registration sends no `setMode`, starts its child
  with no environment of the editor's, and the buffer shows the mode the
  session reports.
- **AC3**: a thousand events the agent sends between two turns, into a
  parked `next` and across a pause, are one batch, one post, one turn and
  one published scene.
- **AC4**: an answer and a cancel, forced in both orders, end the turn
  `cancelled` with no permission request pending.
- **The commands' refusals** (`refusalChecks`): `agent-start` on a buffer
  with no workspace, at a root no workspace of the project is at, in a
  workspace where commands cannot run, and with no `claude-code`
  registered; `agent-prompt` before the session is open, while a prompt is
  on its way and while a turn is in flight; `agent-answer` with malformed
  words, a ticket not pending, an option the request did not offer, and a
  ticket answered already. Each is said in the echo area, and the fake is
  handed no open, prompt or answer for it.
- **Closing the buffer** (`closingCheck`): `buffers-api`'s fake's close
  cancels the session's job, which kills the agent's child and leaves the
  fake holding no request, and drops the conversation from the store.
- **The agent's settings** (`settingsChecks`, agent-model-control phase
  1): over `Fake.modelSwitch`, the conversation keeps the settings the
  session opened with, then the whole list of the agent's settings event,
  in order, and the fake is handed no request but the open, the takes and
  the prompt, so no setting went out (`test-probe-settings`).
- **Setting one, and the mode line** (`setOptionChecks`,
  agent-model-control phase 2), over `Fake.modelSwitch`:
  `agent-set-option` with no words lists `Setting: ` over the settings
  with choices, `fast` left out, then `Model: ` over the model's choices
  (`test-probe-candidates`), and the chosen model goes to the fake as one
  set of the model, and nothing else (AC4); `agent-set-option mode` does
  the same for the mode (AC4); the mode line's segment shows nothing on
  `lakefile.lean` before the session (AC7), `Large` and `High effort` once
  it opens, and `Small` and `Medium effort` after the prompt's settings
  event (`test-probe-mode-line`, AC5); `agent-set-option model
  model-plain` sends at once, with no prompt, and the mode line then shows
  `Plain` alone (AC6); a set the fake refuses is said in the echo area with
  the fake's own words (`Fake.modelSwitchRefusal`), and a prompt still
  goes out; a setting not offered, more than two words, a session not yet
  open and one that offers no settings are refused with nothing sent; a
  blank answer at a setting's prompt of values is refused as no value, and
  an empty answer at `Setting: ` as no setting with no prompt opened
  again, each with nothing sent.
- **The settings transient** (`settingsMenuChecks`, agent-model-control
  phase 3), each on a stage that also holds `transient-api`'s fake
  (`withMenu`), read with `test-probe-transient`: the localleader `o`
  opens `agent-settings` in the conversation with its model, effort and
  mode rows showing `Large`, `High` and `Auto`, and nothing on
  `lakefile.lean` (AC1, AC5); after a switch to `model-plain` it shows the
  model and the mode alone, and over `Fake.conversation`, with no
  settings, the mode alone from the session's modes (AC2); the model
  answered `model-small` leaves the effort row inactive, and `s` sends
  exactly one set of the model, after which the mode line shows `Small`
  and `Medium effort` (AC3); `s` with nothing changed sends nothing, says
  so and closes the menu (AC4); the modes' row cycled to `mode-ask` is
  sent as exactly one `setMode`; an effort the fake refuses is said
  under `agent-settings-apply` with the fake's words; with the mode moved
  by the agent while the menu is open and only the model changed, `s`
  sends exactly the model; and `s` refuses, under `agent-settings-apply`
  and sending nothing, a session not open yet, a session that offers no
  settings and an ended conversation.
- **The buffer written item by item** (`incrementalChecks`,
  agent-chat-interface phase 1): a batch that appends to one message
  rewrites only that message's rows (`test-probe-shown` says it wrote that
  item alone and no header, and `test-probe-changes` one edit at the
  message's first byte); the toggle role (the core's `fold-toggle`) folds
  and unfolds the call from any of its rows and, off every fold, changes
  nothing, the buffer's text revision and acp's extents record as they
  were each time (`test-probe-folds`, phase 3's criterion 1 in the
  buffer); a view on the last line follows the end, and
  one on the title row, on a message above a changed call or on a row after
  a call replaced by one of more rows keeps its row (`test-probe-cursor`);
  and a config view built from the default with the message field replaced
  (`styled`) renders its span, link and fold into the buffer at the
  message's offsets, restated there by a second batch.
- **Messages rendered as Markdown** (`renderedChecks`, agent-chat-interface
  phase 2), on a stage whose syntax tree answers the core's Markdown
  fixtures (`withConversation`'s `markdown`): a recorded reply sent as one
  chunk is drawn as the core renders it at the message's place
  (`test-probe-item-parts`), its table's stops and its link to its
  destination among it; a reply streamed chunk by chunk renders only its
  tail, its document's count of block renders the core's chain's after
  each batch (`test-probe-rendered`) and each batch writing the message
  alone; and on the default stage, where the parse is refused, a message
  is its plain text and keeps no document.
- **Tool calls** (`toolCallChecks`, agent-chat-interface phase 3): an
  unfolded call's output is under the tool-output face and its diff's path,
  removed and added lines under the diff faces (`test-probe-parts`,
  criteria 2 and 5); a call's long output shows ten lines and the hidden
  count, and `RET` on that row (`link-follow`) shows all of it in place,
  writing the call alone, its fold still shown (criteria 3 and 4);
  `agent-show-output` typed with an id that is no tool call of the
  conversation, or with none, says so, writes nothing and keeps nothing
  shown whole (`test-probe`'s `whole`), and typed with the call's id keeps
  it whole; following an unfolded call's location span (`M-n`, `RET`), or `RET` on a
  folded call (`agent-follow-call`), opens `notes.txt` on its line and puts
  the conversation's place on the jump list (`test-probe-place`,
  `test-probe-jumps`, criteria 6 and 7); and `RET` off a call, on one
  that names no file, or on a folded one at a relative path, which it
  names, says so and visits nothing.
- **Moving around a conversation** (`navigationChecks`,
  agent-chat-interface phase 4): over two turns, the next and previous
  item roles (`C-n`, `C-p`) land on each prompt's first byte and at
  either end say so; with `code.md` as the reply, the localleader's `]`
  and `[` land on each fence's first byte, skip the indented block, say
  so at either end and reveal a folded block (`test-probe-folds`); and
  its `y` puts the rust block, without its fence lines, line-wise in the
  unnamed register (`test-probe-register`) and refuses the indented
  block. Every landing is the cursor's byte (`test-probe-head`), and the
  text revision is unchanged throughout (criteria 1 to 5).
- **Following references and links** (`followChecks`,
  agent-chat-interface phase 6), on the Markdown stage, with `view.md` as
  the reply and a call whose output names `notes.txt:3` by its absolute
  path and `src/v.rs:2` by a grep line: the next and previous link roles
  (`M-n`, `M-p`) land on each followable span's first byte in buffer
  order, both ways, pass over the folded call's output, and leave the head
  where it is at either end, the text revision unchanged (criterion 1; the
  core's end-of-list echo is the core's, `ModelTest.linkMoveChecks`);
  `RET` on the message's `src/v.rs:4` and on each output reference opens
  that file on that line (`test-probe-place`, criteria 2 and 3), and the
  jump back (`test-jump-back`, the core call `C-o` makes) returns the
  cursor to the reference's byte in the conversation (criterion 5); `RET`
  on the markdown link shows `Open https://example.com? (y or n) `
  (`test-probe-prompt`), and `y` closes it with no location visited and no
  jump recorded (criterion 4; the URL reaching `url-open` is
  `AcpTest.openUrlChecks`').
- **The input region** (`inputChecks`, agent-chat-interface phase 7): a
  started conversation's buffer ends with the marker and an empty region at
  the text's end, where committed text is inserted (criterion 1); a commit
  on the prompt's row and two `test-edit`s, inside the transcript and
  across the boundary, leave the transcript and the region as they were
  (criterion 2); `RET` in the region, and the localleader's `s` for a
  second turn, send exactly the typed prompt and empty the region
  (criteria 3 and 4); a send while a turn is in flight says what
  `agent-prompt` typed says and keeps the region's text, and so do a send
  before the session is open and a blank region (criterion 5); a draft
  and a cursor two bytes into it are unchanged across an incremental write
  of the message alone and a whole one (criterion 6); a cursor on the
  transcript's last line follows its end, and one in the region or on the
  marker's last byte stays put against the region, across incremental and
  whole writes; typed Markdown is shown byte for byte with no part or
  decoration reaching into the region (criterion 7); and in the region the
  turn moves and the code-block copy find no turn after it, the last turn
  before it and no block at it, writing nothing.
- **The prompt history** (`historyChecks`, agent-chat-interface phase 8):
  from the transcript, the localleader's `P` three times puts the three
  sent prompts in the region newest first, the cursor at the region's end,
  and a fourth is refused with the region kept (criterion 1); `N` walks
  back to the newer ones (criterion 2) and past the newest gives the draft
  back, a fifth refused, nothing sent and the transcript unchanged
  (criterion 3); a prompt sent with `agent-prompt` is in the history, and
  an edit in the region or a send begins the walk again from the newest,
  the edit or the emptied region its draft; and two sessions recall only
  their own prompts (criterion 4).
- **Autoscroll** (`autoscrollChecks`, agent-chat-interface phase 9), on a
  frame resized so the conversation's view shows a few rows and its
  transcript has more (`autoscrollFrame`), read with `test-probe-scroll`:
  a view in the input region shows the transcript's last row after a batch
  that adds rows past it, and after a chunk when its prompt was its first
  row, the region's head unchanged, and a view on the marker's last byte,
  the marker its first row, shows it after such a batch, its cursor still
  on that byte (criterion 1); a view on the transcript's last line shows
  it after two rows are added, the cursor on the new last row, and after a
  chunk wraps that line, when it was the view's last row, over more rows
  (criterion 2); a view elsewhere in the
  transcript keeps its top row and its cursor's row across a chunk and a
  whole write (criterion 3), and follows the next output once back in the
  region or on the last line (criterion 4); and `agent-start` leaves the
  cursor at the region's start, so the first reply is followed.
- **A selection across a write** (`selectionChecks`, the task
  agent-conversation-visual-selection), with a reply of a rust block and a
  paragraph (`codeReply`), a selection set as `v` and a motion leave it
  (`test-select`) and read with what a yank would take
  (`test-probe-selection`): one from a code row into the next keeps both
  ends and its text across a chunk spliced into the message and across a
  whole write; one from a draft in the input region up to a code row
  keeps its head, and its anchor in the draft moved by the bytes written
  above it, across both; one whose head is on the transcript's last line
  is kept, not followed; and a cursor on a kept row keeps its column
  (`test-probe-head`).
- **A start request** (`acpStartChecks`, agents-for-packages phase 2):
  `agents-api`'s start contract (`AgentsApiTest/Linked/StartContract.lean`)
  on acp's `agent-start`, on the contract's own stage handed
  `buffers-api`'s fake and acp's packages (`startImplementation`); and,
  from a package of the check's own that asks with `AgentsApi.start`
  (`starterPackage`), the first prompt shown after the opening, labelled
  with turn 1 by the reply, the agent table's record working, and a typed
  `agent-prompt` refused while that turn is in flight, the one prompt the
  only order sent. A start request naming a session's item (phase 3) shows
  its label in the conversation's header, in the row after the title's,
  and in the session's row of `agent-list`.
- **The agents list's keys** (`listKeyChecks`, agent-launcher-and-list
  phase 4), over `Fake.table` with a working agent 1 and an idle agent 2
  (`workingAndIdle`) unless a check says otherwise, each key pressed under
  the test scheme's localleader (`pressLocal`), `RET` and the refresh by
  their roles (`pressRole`), on a row the check's `test-cursor-to-agent`
  or `test-cursor-to-row` puts the cursor on: `o` and `RET` visit the
  row's conversation (`test-probe-shown`); `n` and `p` move between
  session rows past the group rows and the header, skip the rows of a
  folded group and say so at either end (`test-probe-cursor`); `a` on a
  waiting row asks `Answer 1 (…): ` and sends the option given to that
  session, and on an idle row says it has no pending permission and sends
  nothing (criterion 2); `k` stops the row's session, and says so of one
  not running; `r` asks `Rename 1: ` prefilled with the name
  (`test-probe-prompt-text`), the new name emptied in first with the kit's
  `minibuffer-delete-to-start`, the prefilled name accepted as it is pins
  it, and an empty answer gives the derived name back (`test-facts`); the
  typed `agent-list-answer <option-id>` and `agent-list-rename <name>`
  act on the row straight away with no prompt; `x`
  refuses a running session and hides an ended one, its count going
  (criterion 3); `/` narrows the list by name and, answered empty, shows
  every row again; `N` opens `agent-new` (`test-probe-transient`); `g`
  restarts the list's clock, so an age reads the job clock now; and
  `agent-list-all` shows an archived session under `Archived`, which `x`
  refuses as archived already and `agent-list` hides again (criterion 4).

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- How many scenes the host has published, as `published` prints it. -/
def publishedCount (session : Session) : IO Nat := do
  let before := (← session.output.get).size
  session.send .published
  discard <| session.handled
  let printed := (← session.output.get).extract before
  return ((printed.findSome? fun line => (line.dropPrefix? "published ").map (·.toString)).bind
          String.toNat?).getD
      0

/-- `count` chunks of the message `msg-1`, each `x`, as the agent's own
moves. -/
def chunks (count : Nat) : List Fake.Move :=
  (List.range count).map fun _ => .event (.chunk (some "msg-1") "x")

/-- The commands the stage's process fake was asked to start. -/
def startedCommands (fakes : Stage.Fakes) : IO (Array Process.Command) := do
  return (← fakes.services.processes.started).filterMap fun (_, request) =>
      match request with
      | .start command _ => some command
      | _ => none

/-- A package named as acp's that registers `agent-start` alone, and so no
agent at `AgentsApi.Agent`: the stage of a set where nobody registered
`claude-code`. -/
def startOnly : Package :=
  { name := "acp", setup := commandWith Acp.Conversation.startName Acp.Conversation.startCommand }

/-- The checks of the commands' refusals (the module docs of
`Acp/Conversation.lean`): each refusal is said in the echo area, and
nothing is sent. -/
def refusalChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "agent-start refuses a buffer with no workspace, a root no workspace of the project is at, and a workspace where commands cannot run, and opens no session"
      run :=
        withConversation context packages Fake.conversation fun session fake fakes => do
          session.ask [.reload]
          let bare ← echoAfter session Acp.Conversation.startName
          session.ask [.open opened]
          session.step
          let nowhere ← echoAfter session s!"{Acp.Conversation.startName} /work/nowhere"
          session.ask [.run toReachable]
          let remote ← echoAfter session Acp.Conversation.startName
          let requests := (← fake.log).map (·.1)
          let commands ← startedCommands fakes
          let store ← storeProbe session
          saw
              (says bare (StartRefusal.noWorkspace EditorState.scratchName).describe &&
                says nowhere
                  (StartRefusal.noWorkspaceAt (Workspace.Found.ofMarker root).project.name
                      "/work/nowhere").describe &&
                says remote s!"{Acp.Conversation.startName}: " &&
                says remote " where commands cannot run" &&
                requests.isEmpty &&
                commands.isEmpty &&
                says store "store: []")
              s!"bare {bare}; nowhere {nowhere}; remote {remote}; requests {repr requests}; commands {repr commands}; store {store}" },
    { name :=
        "agent-start refuses when no agent named claude-code is registered, and opens no session"
      run :=
        withConversation context #[startOnly] Fake.conversation fun session fake fakes => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          session.ask [.run Acp.Conversation.startName]
          session.step
          let said ← session.echo
          let requests := (← fake.log).map (·.1)
          let commands ← startedCommands fakes
          saw
              (says said (StartRefusal.noAgent Acp.defaultAgent).describe && requests.isEmpty &&
                commands.isEmpty)
              s!"said {said}; requests {repr requests}; commands {repr commands}" },
    { name := "agent-prompt refuses before the session is open, and sends nothing"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          -- agent-start's command runs, but no fake steps: its session job
          -- waits in the fake scheduler, so the session is not open.
          sendEx session Acp.Conversation.startName
          unless ← session.handled do
            return false
          sendEx session s!"{Acp.Conversation.promptName} {promptText}"
          unless ← session.handled do
            return false
          let early ← session.echo
          session.step
          let orders ← ordersOf fake
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (says early "agent-prompt: the session is not open yet" && orders.isEmpty &&
                !lines.contains s!"> {promptText}")
              s!"early {early}; orders {repr orders}; lines {lines}" },
    { name :=
        "agent-prompt refuses while a prompt is on its way and while a turn is in flight, and sends one prompt"
      run :=
        withConversation context packages Fake.cancellable fun session fake _ => do
          unless ← started session do
            return false
          -- Both lines run before any fake steps: the first prompt's
          -- send waits in the fake scheduler, so its reply has not come.
          sendEx session s!"{Acp.Conversation.promptName} {promptText}"
          sendEx session s!"{Acp.Conversation.promptName} again"
          unless ← session.handled do
            return false
          let onItsWay ← session.echo
          session.step
          let inFlight ← echoAfter session s!"{Acp.Conversation.promptName} third"
          let probed ← probe session
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says onItsWay "agent-prompt: a turn is in flight" &&
                says inFlight "agent-prompt: a turn is in flight" &&
                says probed "turn (some 1)" &&
                orders == #[.prompt promptText])
              s!"on its way {onItsWay}; in flight {inFlight}; probe {probed}; orders {repr orders}" },
    { name :=
        "agent-answer refuses malformed words, a ticket that is not pending and an option the request did not offer, and answers a ticket once"
      run :=
        withConversation context packages Fake.cancellable fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          let answer := Acp.Conversation.answerName
          let noOption ← echoAfter session s!"{answer} 1 nope"
          let notPending ← echoAfter session s!"{answer} 9 {Contract.allow}"
          let alone ← echoAfter session s!"{answer} 1"
          let noTicket ← echoAfter session s!"{answer} one {Contract.allow}"
          let before ← ordersOf fake
          let first ← echoAfter session s!"{answer} 1 {Contract.allow}"
          let twice ← echoAfter session s!"{answer} 1 {Contract.allow}"
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says noOption "agent-answer: the request 1 offers no option nope" &&
                says notPending "agent-answer: no permission request 9 is pending" &&
                says alone "agent-answer: give a ticket and an option's id" &&
                says noTicket "agent-answer: one is no ticket" &&
                !before.any (· matches .answer ..) &&
                !says first "agent-answer: " &&
                says twice "agent-answer: no permission request 1 is pending" &&
                (orders.filter (· matches .answer ..)) == #[.answer 1 Contract.allow])
              s!"no option {noOption}; not pending {notPending}; alone {alone}; no ticket {noTicket}; first {first}; twice {twice}; orders {repr orders}" }]

/-- The checks of the agent's settings (the module docs). -/
def settingsChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "the conversation keeps the settings its session opened with, then the whole new list of the agent's settings event in order, and sends no setting"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          let opening ← echoAfter session s!"{settingsProbe} 1"
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let switched ← echoAfter session s!"{settingsProbe} 1"
          let requests := (← fake.log).map (·.1)
          let allowed :=
            requests.all fun request =>
              match request with
              | .open .. => true
              | .next _ => true
              | .send _ (.prompt _) => true
              | _ => false
          unless ← stopped session do
            return false
          saw
              (says opening
                  "settings: model=model-large[model] effort=high[effort] mode=auto[mode] fast=false[other]" &&
                says switched
                  "settings: model=model-small[model] effort=medium[effort] mode=auto[mode] fast=false[other]" &&
                says opening (settingsLine Fake.openingSettings) &&
                says switched (settingsLine Fake.switchedSettings) &&
                allowed)
              s!"opening {opening}; switched {switched}; requests {repr requests}" }]

/-- The echo area's text after `test-probe-candidates`. -/
def candidatesOf (session : Session) : IO String := do
  session.ask [.run candidatesProbe]
  session.echo

/-- The echo area's text after `test-probe-mode-line`. -/
def modeLineOf (session : Session) : IO String := do
  session.ask [.run modeLineProbe]
  session.echo

/-- Commits `text` into the open prompt, presses the accept key, and steps
the session to rest. -/
def acceptAnswer (session : Session) (text : String) : IO Bool := do
  session.commit text
  for key in acceptKeys do
    session.press key
  unless ← session.handled do
    return false
  session.step
  return true

/-- The sets of a setting the fake was handed, each with its session. -/
def setsOf (fake : Fake) : IO (Array (Nat × Order)) := do
  return (← fake.log).filterMap fun (request, _, _) =>
      match request with
      | .send number order@(.setConfigOption ..) => some (number, order)
      | _ => none

/-- The checks of setting one of the session's settings, and of the
mode line's readout (the module docs). -/
def setOptionChecks (context : HostContext) (packages : Array Package) : List Check :=
  let setOption := Acp.Conversation.setOptionName
  [{  name :=
        "AC4: agent-set-option offers the settings with choices, then the model's choices, and sends the chosen model as a set of the model to the session, and no other order"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session setOption do
            return false
          let settings ← candidatesOf session
          unless ← acceptAnswer session "model" do
            return false
          let choices ← candidatesOf session
          unless ← acceptAnswer session "model-small" do
            return false
          let closed ← candidatesOf session
          let sets ← setsOf fake
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says settings "candidates: Setting:  [model=Model, effort=Effort, mode=Mode]" &&
                says choices
                  "candidates: Model:  [model-large=Large, model-small=Small, model-plain=Plain]" &&
                says closed "candidates: none" &&
                sets == #[(1, .setConfigOption "model" "model-small")] &&
                orders == #[.setConfigOption "model" "model-small"])
              s!"settings {settings}; choices {choices}; closed {closed}; orders {repr orders}" },
    { name :=
        "AC4: agent-set-option mode offers the modes as the agent names them and sends the chosen mode as a set of the mode"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{setOption} mode" do
            return false
          let choices ← candidatesOf session
          unless ← acceptAnswer session "default" do
            return false
          let sets ← setsOf fake
          unless ← stopped session do
            return false
          saw
              (says choices "candidates: Mode:  [default=Manual, auto=Auto]" &&
                sets == #[(1, .setConfigOption "mode" "default")])
              s!"choices {choices}; sets {repr sets}" },
    { name :=
        "AC5 and AC7: the mode line shows nothing in a buffer with no session, the model and effort once the session opens, and the new ones after the agent's settings event"
      run :=
        withConversation context packages Fake.modelSwitch fun session _ _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          let before ← modeLineOf session
          unless ← exStepped session Acp.Conversation.startName do
            return false
          let opening ← modeLineOf session
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let switched ← modeLineOf session
          unless ← stopped session do
            return false
          saw
              (says before "mode-line: []" && says opening "mode-line: [Large, High effort]" &&
                says switched "mode-line: [Small, Medium effort]")
              s!"before {before}; opening {opening}; switched {switched}" },
    { name :=
        "AC6: agent-set-option with a setting and a value sends at once with no prompt, and once the agent's list has no effort the mode line shows the model alone"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{setOption} model model-plain" do
            return false
          let asked ← candidatesOf session
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let shown ← modeLineOf session
          let sets ← setsOf fake
          unless ← stopped session do
            return false
          saw
              (says asked "candidates: none" && says shown "mode-line: [Plain]" &&
                sets == #[(1, .setConfigOption "model" "model-plain")])
              s!"asked {asked}; shown {shown}; sets {repr sets}" },
    { name :=
        "a set the agent refuses is said in the echo area with the agent's words and the session goes on; a setting the session does not offer and more than two words are refused with nothing sent"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          let refused ← echoAfter session s!"{setOption} model model-none"
          let unknown ← echoAfter session s!"{setOption} nope"
          let many ← echoAfter session s!"{setOption} model model-small now"
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          let sets ← setsOf fake
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says refused
                  s!"{setOption}: refused: {Fake.modelSwitchRefusal "model" "model-none"}" &&
                says unknown s!"{setOption}: the session offers no setting nope" &&
                says many s!"{setOption}: give a setting and a value" &&
                sets == #[(1, .setConfigOption "model" "model-none")] &&
                orders.contains (.prompt promptText))
              s!"refused {refused}; unknown {unknown}; many {many}; orders {repr orders}" },
    { name :=
        "a blank answer at a setting's prompt of values is refused as no value, and nothing is sent"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{setOption} model" do
            return false
          unless ← acceptAnswer session "  " do
            return false
          let said ← session.echo
          let sets ← setsOf fake
          unless ← stopped session do
            return false
          saw (says said s!"{setOption}: no value for model" && sets.isEmpty)
              s!"said {said}; sets {repr sets}" },
    { name :=
        "an empty answer at the Setting: prompt is refused as no setting, opens no prompt again, and sends nothing"
      run :=
        withConversation context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session setOption do
            return false
          unless ← acceptAnswer session "" do
            return false
          let said ← session.echo
          let asked ← candidatesOf session
          let sets ← setsOf fake
          unless ← stopped session do
            return false
          saw
              (says said s!"{setOption}: no setting" && says asked "candidates: none" &&
                sets.isEmpty)
              s!"said {said}; asked {asked}; sets {repr sets}" },
    { name :=
        "agent-set-option refuses before the session is open, and in a session that offers no settings, and sends nothing"
      run := do
        let early ←
          withConversation context packages Fake.modelSwitch fun session fake _ => do
              session.ask [.reload]
              session.ask [.open opened]
              session.step
              -- agent-start's command runs, but no fake steps: its session
              -- job waits in the fake scheduler, so the session is not open.
              sendEx session Acp.Conversation.startName
              unless ← session.handled do
                return false
              sendEx session s!"{setOption} model model-small"
              unless ← session.handled do
                return false
              let said ← session.echo
              session.step
              let sets ← setsOf fake
              unless ← stopped session do
                return false
              saw (says said s!"{setOption}: the session is not open yet" && sets.isEmpty)
                  s!"said {said}; sets {repr sets}"
        let none ←
          withConversation context packages Fake.conversation fun session fake _ => do
              unless ← started session do
                return false
              let said ← echoAfter session s!"{setOption} model model-small"
              let sets ← setsOf fake
              unless ← stopped session do
                return false
              saw (says said s!"{setOption}: the session offers no settings" && sets.isEmpty)
                  s!"said {said}; sets {repr sets}"
        return early && none }]

/-- The echo area's text after `test-probe-transient`. -/
def transientOf (session : Session) : IO String := do
  session.ask [.run transientProbe]
  session.echo

/-- Presses the keys `keys` names, with no leader, and steps the session to
rest: a transient's keys, once it is open. -/
def pressKeys (session : Session) (keys : String) : IO Unit := do
  for key in (Key.parse keys).toOption.getD [] do
    session.press key
  discard <| session.handled
  session.step

/-- Empties the open prompt, which a transient's option or choice asks
starting at its value (the kit's `minibuffer-delete-to-start`), then
commits `text` into it, presses the accept key, and steps the session to
rest. -/
def answerOver (session : Session) (text : String) : IO Bool := do
  session.ask [.run Editor.Test.Minibuffer.deleteToStartName]
  acceptAnswer session text

/-- Closes the transient open with its first quit key
(`TransientApi.quitKeys`), and steps the session to rest. -/
def quitTransient (session : Session) : IO Unit :=
  pressKeys session (TransientApi.quitKeys.headD "")

/-- Runs `check` over a conversation of `script` whose stage also holds
`transient-api`'s fake, so `agent-settings` opens there. -/
def withMenu (context : HostContext) (packages : Array Package) (script : Fake.Script)
    (check : Session → Fake → Stage.Fakes → IO Bool) : IO Bool :=
  withConversation context packages script check (extra := #[TransientApiTest.fake])

/-- The checks of the transient `agent-settings` (the module docs), over
`transient-api`'s fake. -/
def settingsMenuChecks (context : HostContext) (packages : Array Package) : List Check :=
  let apply := Acp.Conversation.SettingsMenu.applyName
  [{  name :=
        "AC1 and AC5: the conversation mode's localleader o opens agent-settings with its model, effort and mode rows, each showing the session's current value by name; on lakefile.lean it opens nothing"
      run :=
        withMenu context packages Fake.modelSwitch fun session _ _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          pressLocal session "o"
          let elsewhere ← transientOf session
          unless ← exStepped session Acp.Conversation.startName do
            return false
          pressLocal session "o"
          let shown ← transientOf session
          quitTransient session
          unless ← stopped session do
            return false
          saw
              (says elsewhere "transient: none" &&
                says shown "transient: agent-settings [m Model=Large, e Effort=High, M Mode=Auto]")
              s!"elsewhere {elsewhere}; shown {shown}" },
    { name :=
        "AC2: agent-settings shows only the rows of the kinds the session offers: no effort once the agent's list has none, and the mode alone, from the session's own modes, with no settings"
      run := do
        let plain ←
          withMenu context packages Fake.modelSwitch fun session _ _ => do
              unless ← started session do
                return false
              unless ← exStepped session s!"{Acp.Conversation.setOptionName} model model-plain" do
                return false
              session.clock.advance Acp.Conversation.batchPause
              session.step
              pressLocal session "o"
              let shown ← transientOf session
              quitTransient session
              unless ← stopped session do
                return false
              saw (says shown "transient: agent-settings [m Model=Plain, M Mode=Auto]")
                  s!"plain {shown}"
        let modes ←
          withMenu context packages Fake.conversation fun session _ _ => do
              unless ← started session do
                return false
              pressLocal session "o"
              let shown ← transientOf session
              quitTransient session
              unless ← stopped session do
                return false
              saw (says shown "transient: agent-settings [M Mode=Auto]") s!"modes {shown}"
        return plain && modes },
    { name :=
        "AC3: changing only the model and running s sends exactly one order, a set of the model, the effort row inactive meanwhile, and the mode line follows the agent's reply"
      run :=
        withMenu context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          pressKeys session "m"
          unless ← answerOver session "model-small" do
            return false
          let changed ← transientOf session
          pressKeys session "s"
          let sets ← setsOf fake
          let orders ← ordersOf fake
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let shown ← modeLineOf session
          unless ← stopped session do
            return false
          saw
              (says changed
                  "transient: agent-settings [m Model=Small, e Effort=High (inactive), M Mode=Auto]" &&
                sets == #[(1, .setConfigOption "model" "model-small")] &&
                orders == #[.setConfigOption "model" "model-small"] &&
                says shown "mode-line: [Small, Medium effort]")
              s!"changed {changed}; orders {repr orders}; shown {shown}" },
    { name := "AC4: running s with nothing changed sends no order, says so and closes the menu"
      run :=
        withMenu context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          pressKeys session "s"
          let said ← session.echo
          let closed ← transientOf session
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says said s!"{apply}: nothing changed" && says closed "transient: none" &&
                orders.isEmpty)
              s!"said {said}; closed {closed}; orders {repr orders}" },
    { name :=
        "the mode row of the session's own modes is sent with setMode: cycled to mode-ask and run, the fake is handed exactly that order"
      run :=
        withMenu context packages Fake.conversation fun session fake _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          pressKeys session "M"
          pressKeys session "M"
          let chosen ← transientOf session
          pressKeys session "s"
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says chosen "transient: agent-settings [M Mode=Ask]" &&
                orders == #[.setMode "mode-ask"])
              s!"chosen {chosen}; orders {repr orders}" },
    { name :=
        "a set the agent refuses from the menu is said under agent-settings-apply, with the agent's words"
      run :=
        withMenu context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          -- The effort is cycled or asked for as the fake's threshold says;
          -- either way it lands on `max`, the level after `high`.
          let levels :=
            ((Fake.openingSettings.find? (·.kind == .effort)).map fun setting =>
                  setting.choices.map (·.id)).getD
              #[]
          let cycles :=
            (Acp.Conversation.SettingsMenu.transient.infixes.find?
                  (·.argument == Acp.Conversation.SettingsMenu.effortArgument)).any
              fun declared =>
              { declared with candidates := levels }.cycles TransientApiTest.fakeCycleLimit
          pressKeys session "e"
          unless cycles do
            unless ← answerOver session "max" do
              return false
          pressKeys session "s"
          let said ← session.echo
          let sets ← setsOf fake
          unless ← stopped session do
            return false
          saw
              (says said s!"{apply}: refused: {Fake.modelSwitchRefusal "effort" "max"}" &&
                sets == #[(1, .setConfigOption "effort" "max")])
              s!"said {said}; sets {repr sets}" },
    { name :=
        "a row left alone sends nothing though the agent changed its value while the menu was open: the mode changed under the menu and only the model changed, s sends exactly the model"
      run :=
        withMenu context packages Fake.modelSwitch fun session fake _ => do
          unless ← started session do
            return false
          pressLocal session "o"
          -- The agent moves its own mode while the menu is open, as an
          -- agent leaving plan mode mid-turn does.
          fake.agentSends 1
              [.event
                  (.settings
                    (Fake.openingSettings.map fun setting =>
                      if setting.id == "mode" then Fake.modeSetting "default" else setting))]
          session.clock.advance Acp.Conversation.batchPause
          session.step
          pressKeys session "m"
          unless ← answerOver session "model-small" do
            return false
          pressKeys session "s"
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw (orders == #[.setConfigOption "model" "model-small"]) s!"orders {repr orders}" },
    { name :=
        "agent-settings-apply refuses, under its name and sending nothing, a session not open yet, a session that offers no settings and an ended conversation"
      run := do
        let notOpen ←
          withMenu context packages Fake.modelSwitch fun session fake _ => do
              session.ask [.reload]
              session.ask [.open opened]
              session.step
              -- agent-start's command runs, but no fake steps: its session
              -- job waits in the fake scheduler, so the session is not open.
              sendEx session Acp.Conversation.startName
              unless ← session.handled do
                return false
              let keys :=
                Key.expand { leader := TestScheme.leader } TestScheme.localLeader ++
                  (Key.parse "o").toOption.getD [] ++
                  (Key.parse "s").toOption.getD []
              for key in keys do
                session.press key
              unless ← session.handled do
                return false
              let said ← session.echo
              session.step
              let orders ← ordersOf fake
              unless ← stopped session do
                return false
              saw (says said s!"{apply}: the session is not open yet" && orders.isEmpty)
                  s!"not open: said {said}; orders {repr orders}"
        let nothing ←
          withMenu context packages { Fake.conversation with modes := #[] } fun session fake _ => do
              unless ← started session do
                return false
              pressLocal session "o"
              pressKeys session "s"
              let said ← session.echo
              let orders ← ordersOf fake
              unless ← stopped session do
                return false
              saw (says said s!"{apply}: the session offers no settings" && orders.isEmpty)
                  s!"nothing offered: said {said}; orders {repr orders}"
        let ended ←
          withMenu context packages Fake.modelSwitch fun session fake _ => do
              unless ← started session do
                return false
              fake.agentSends 1 [.exit 0]
              session.clock.advance Acp.Conversation.batchPause
              session.step
              pressLocal session "o"
              pressKeys session "s"
              let said ← session.echo
              let orders ← ordersOf fake
              saw (says said s!"{apply}: the session has ended" && orders.isEmpty)
                  s!"ended: said {said}; orders {repr orders}"
        return notOpen && nothing && ended }]

/-- The check of closing a conversation buffer (the module docs of
`Acp/Conversation.lean`): through `buffers-api`'s fake's close, which runs
the hook `BuffersApi.Closing`, the session's job is cancelled, the agent's
child killed, the fake left holding no request, and the conversation
dropped from the store. -/
def closingCheck (context : HostContext) (packages : Array Package) : Check :=
  { name :=
      "closing a conversation buffer cancels its session's job, kills its child and drops the conversation"
    run :=
      withConversation context packages Fake.conversation fun session fake fakes => do
        unless ← started session do
          return false
        let openBefore ← storeProbe session
        let waitingBefore := !(← fake.quiescent)
        let killedBefore := (← fakes.services.processes.model).killed
        session.ask [.run BuffersApi.closeName]
        session.step
        let quiescent ← fake.quiescent
        let killed := (← fakes.services.processes.model).killed
        let store ← storeProbe session
        saw
            (says openBefore "store: [1]" && waitingBefore && killedBefore.isEmpty && quiescent &&
              killed == #[agentChild.command] &&
              says store "store: []")
            s!"store before {openBefore}; waiting before {waitingBefore}; killed before {repr killedBefore}; quiescent {quiescent}; killed {repr killed}; store {store}" }

/-- The natural number the echo area's text `echo` says after `label`, if
it says one. -/
def numberAfter (echo label : String) : Option Nat :=
  match echo.splitOn label with
  | _ :: rest :: _ => String.toNat? (String.ofList (rest.toList.takeWhile Char.isDigit))
  | _ => none

/-- The focused buffer's text revision, as `test-probe-revision` says it. -/
def revisionOf (session : Session) : IO Nat := do
  session.ask [.run revisionProbe]
  return (numberAfter (← session.echo) "revision: ").getD 0

/-- The focused view's cursor row, as `test-probe-cursor` says it. -/
def cursorOf (session : Session) : IO String := do
  session.ask [.run cursorProbe]
  session.echo

/-- The focused buffer's foldable ranges, as `test-probe-folds` says them. -/
def foldsOf (session : Session) : IO String := do
  session.ask [.run foldsProbe]
  session.echo

/-- What the focused view shows and its cursor's row, as `test-probe-place`
says them. -/
def placeOf (session : Session) : IO String := do
  session.ask [.run placeProbe]
  session.echo

/-- The focused window's last jump, as `test-probe-jumps` says it. -/
def jumpsOf (session : Session) : IO String := do
  session.ask [.run jumpsProbe]
  session.echo

/-- Whether the focused buffer's text revision is still `revision` and the
extents record of conversation 1 still says `shown`: nothing was written. -/
def unchanged (session : Session) (revision : Nat) (shown : String) : IO Bool := do
  let now ← revisionOf session
  let record ← echoAfter session s!"{shownProbe} 1"
  return now == revision && record == shown

/-- The agent's moves `moves` sent to session 1, the clock moved by the
session job's pause and the session stepped to rest: one batch applied. -/
def batched (session : Session) (fake : Fake) (moves : List Fake.Move) : IO Unit := do
  fake.agentSends 1 moves
  session.clock.advance Acp.Conversation.batchPause
  session.step

/-- A session started with `Fake.burst 0` and prompted, its first message
batch, the moves `first`, applied: whether each step was handled. -/
def burstStarted (session : Session) (fake : Fake) (first : List Fake.Move) : IO Bool := do
  unless ← started session do
    return false
  unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
    return false
  batched session fake first
  return true

/-- The package that registers `styled` under the default name, after
acp's, so the stage shows the conversation with it. -/
def styledPackage : Package :=
  { name := "acp-styled", setup := Extension.add styled }

/-- `bashRunning` completed, with two rows of output: three rows. -/
def bashDone : ToolCall :=
  { Fake.bashRunning with
    status := "completed", content := #[.text "one\ntwo"] }

/-- The checks that a conversation's buffer is written item by item
(agent-chat-interface phase 1's criteria 1 to 4, in the buffer). -/
def incrementalChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name := "a batch that appends to one message rewrites only that message's rows"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 100) do
            return false
          let before ← conversationLines session
          let revision ← revisionOf session
          batched session fake (chunks 100)
          let shown ← echoAfter session s!"{shownProbe} 1"
          let changes ← echoAfter session s!"{changesProbe} {revision}"
          let after ← conversationLines session
          unless ← stopped session do
            return false
          -- The header's four rows and its empty one, the start's note
          -- and the prompt come before the message.
          let start := bytesOf (before.extract 0 7)
          saw
              (says shown "shown: conversation 1, wrote [2], header false, items 3" &&
                says changes s!"changes: [{start}-{start + 101}>{start}-{start + 201}]" &&
                after[7]? == some (String.ofList (List.replicate 200 'x')) &&
                after.extract 0 7 == before.extract 0 7)
              s!"shown {shown}; changes {changes}; before {before}; after {after}" },
    { name := "the toggle role folds a tool call from any of its rows and never rewrites the buffer"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let lines ← conversationLines session
          let revision ← revisionOf session
          let shown ← echoAfter session s!"{shownProbe} 1"
          let first ← foldsOf session
          -- The call is item 3, rows 8 to 12, after the header, the start's
          -- note, the prompt and the reply.
          let range := s!"{bytesOf (lines.extract 0 8)}-{bytesOf (lines.extract 0 13)}"
          session.ask [.run cursorToCall]
          pressRole session Role.toggle
          let opened ← foldsOf session
          let afterOpen ← unchanged session revision shown
          -- The diff's third row, `    - beta`.
          unless ← exStepped session s!"{cursorToRow} 11" do
            return false
          pressRole session Role.toggle
          let closed ← foldsOf session
          let afterClose ← unchanged session revision shown
          -- The turn's end, off every fold.
          unless ← exStepped session s!"{cursorToRow} 13" do
            return false
          pressRole session Role.toggle
          let off ← foldsOf session
          let afterOff ← unchanged session revision shown
          let after ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (says first s!"folds: [item 3: tool call {range} folded]" &&
                says opened s!"folds: [item 3: tool call {range} shown]" &&
                closed == first &&
                off == first &&
                afterOpen &&
                afterClose &&
                afterOff &&
                lines[11]? == some "    - beta" &&
                lines[13]? == some "-- turn 1: end_turn" &&
                after == lines)
              s!"first {first}; opened {opened}; closed {closed}; off {off}; unchanged {afterOpen} {afterClose} {afterOff}; lines {lines}; after {after}" },
    { name :=
        "a view on the last line follows the end after an incremental rewrite: the cursor is on the new last row"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 1) do
            return false
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let before ← cursorOf session
          batched session fake
              [.event (.chunk (some "msg-1") "x\n"), .event (.chunk (some "msg-1") "x\n")]
          let shown ← echoAfter session s!"{shownProbe} 1"
          let after ← cursorOf session
          unless ← stopped session do
            return false
          -- Before, the message's one row, 7, is the last; after, the
          -- message `xx`, `x` and the empty row its final line feed leaves
          -- are 7 to 9, and 9 is the last.
          saw
              (says before "cursor: 7" && says after "cursor: 9" &&
                says shown "shown: conversation 1, wrote [2], header false")
              s!"before {before}; after {after}; shown {shown}" },
    { name :=
        "a view on the title row keeps its row after an incremental rewrite of the message below it"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 1) do
            return false
          unless ← exStepped session s!"{cursorToRow} 1" do
            return false
          batched session fake
              [.event (.chunk (some "msg-1") "x\n"), .event (.chunk (some "msg-1") "x\n")]
          let shown ← echoAfter session s!"{shownProbe} 1"
          let after ← cursorOf session
          unless ← stopped session do
            return false
          saw
              (says after "cursor: 1" &&
                says shown "shown: conversation 1, wrote [2], header false")
              s!"after {after}; shown {shown}" },
    { name :=
        "a view on the message's row keeps its row after an incremental rewrite of a later tool call"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless
            ←
              burstStarted session fake
                  [.event (.chunk (some "msg-1") "x"), .event (.toolCall Fake.bashRunning)] do
            return false
          unless ← exStepped session s!"{cursorToRow} 7" do
            return false
          batched session fake [.event (.toolCall bashDone)]
          let shown ← echoAfter session s!"{shownProbe} 1"
          let after ← cursorOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (says after "cursor: 7" &&
                says shown "shown: conversation 1, wrote [3], header false" &&
                lines.extract 8 11 == #["[-] execute: Run the tests (completed)", "  one", "  two"])
              s!"after {after}; shown {shown}; lines {lines}" },
    { name :=
        "a view on a row after a tool call keeps its row, clamped, when the call is replaced by one of more rows"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless
            ←
              burstStarted session fake
                  [.event (.chunk (some "msg-1") "x"), .event (.toolCall Fake.bashRunning),
                    .event (.chunk (some "msg-2") "after"),
                    .event (.chunk (some "msg-3") "last")] do
            return false
          -- The call is one row, 8, as it has no content; the message after
          -- it is row 9, which is not the last row: `last` is.
          unless ← exStepped session s!"{cursorToRow} 9" do
            return false
          let before ← cursorOf session
          batched session fake [.event (.toolCall bashDone)]
          let shown ← echoAfter session s!"{shownProbe} 1"
          let after ← cursorOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          -- The call now takes rows 8 to 10, so the message is row 11; the
          -- cursor stays on row 9.
          saw
              (says before "cursor: 9" && says after "cursor: 9" &&
                says shown "shown: conversation 1, wrote [3], header false" &&
                lines.extract 8 13 ==
                  #["[-] execute: Run the tests (completed)", "  one", "  two", "after", "last"])
              s!"before {before}; after {after}; shown {shown}; lines {lines}" },
    { name :=
        "a config view built from the default with the message field replaced renders its span, link and fold into the buffer at the message's offsets, and a second batch restates them there with the header's bytes untouched"
      run :=
        withConversation context packages Fake.conversation (extra := #[styledPackage])
          fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let lines ← conversationLines session
          let start := bytesOf (lines.extract 0 7)
          -- The styled spans alone: the header's fields, the tool call and
          -- the turn's end have the default view's own. The call, row 8 to
          -- 12, has its location's link and its fold after the message's.
          let call (lines : Array String) : String :=
            let first := bytesOf (lines.extract 0 8)
            let place := first + "[-] edit: Edit notes.txt (completed) ".utf8ByteSize
            s!"{place}-{place + Fake.notesPath.utf8ByteSize}"
          let callFold (lines : Array String) : String :=
            s!"{bytesOf (lines.extract 0 8)}-{bytesOf (lines.extract 0 13)}"
          let parts ← echoAfter session s!"{partsProbe} {AcpTest.styledFace.name}"
          let revision ← revisionOf session
          batched session fake [.event (.chunk (some "msg-1") " Again.")]
          let later ← conversationLines session
          let again ← echoAfter session s!"{partsProbe} {AcpTest.styledFace.name}"
          let shown ← echoAfter session s!"{shownProbe} 1"
          let changes ← echoAfter session s!"{changesProbe} {revision}"
          unless ← stopped session do
            return false
          saw
              (says parts
                  s!"parts: spans [{start}-{start + 4}], links [{start}-{start + 4}, {call lines}], folds [{start}-{start + 5}, {callFold lines}]" &&
                says again
                  s!"parts: spans [{start}-{start + 4}], links [{start}-{start + 4}, {call later}], folds [{start}-{start + 12}, {callFold later}]" &&
                says shown "shown: conversation 1, wrote [2], header false" &&
                says changes s!"changes: [{start}-")
              s!"lines {lines}; parts {parts}; again {again}; shown {shown}; changes {changes}" }]

/-- The fake conversation's edit, completed, at line 3 of `notes`. -/
def editAtLine3 : ToolCall :=
  { Fake.editCompleted with locations := #[(notes, some 3)] }

/-- The fake conversation's edit, completed, at line 3 of a relative path. -/
def relativeAtLine3 : ToolCall :=
  { Fake.editCompleted with locations := #[("notes.txt", some 3)] }

/-- The byte range of the row `row` of `lines`, its line feed left out, as a
probe says a range. -/
def rowRange (lines : Array String) (row : Nat) : String :=
  let start := bytesOf (lines.extract 0 row)
  s!"{start}-{start + ((lines[row]?.map (·.utf8ByteSize)).getD 0)}"

/-- The checks of a tool call in the buffer (agent-chat-interface phase 3's
criteria 2 to 7 there). -/
def toolCallChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "an unfolded tool call's output is drawn in the tool-output face and its diff in the header, removed and added faces"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          session.ask [.run cursorToCall]
          pressRole session Role.toggle
          let lines ← conversationLines session
          let folds ← foldsOf session
          let output ← echoAfter session s!"{partsProbe} {Acp.Conversation.toolOutputFace.name}"
          let header ← echoAfter session s!"{partsProbe} {Acp.Conversation.diffHeaderFace.name}"
          let removed ← echoAfter session s!"{partsProbe} {Acp.Conversation.removedFace.name}"
          let added ← echoAfter session s!"{partsProbe} {Acp.Conversation.addedFace.name}"
          unless ← stopped session do
            return false
          -- The call is rows 8 to 12: its summary, its diff's path, the
          -- context `alpha`, `- beta` and `+ gamma`.
          let path := bytesOf (lines.extract 0 9) + 2
          let marked (row : Nat) : String :=
            let start := bytesOf (lines.extract 0 row) + 4
            s!"{start}-{start + ((lines[row]?.map (·.utf8ByteSize)).getD 4) - 4}"
          saw
              (says folds "shown]" &&
                says output
                  s!"parts: spans [{bytesOf (lines.extract 0 9)}-{bytesOf (lines.extract 0 13)}]" &&
                says header s!"parts: spans [{path}-{path + Fake.notesPath.utf8ByteSize}]" &&
                says removed s!"parts: spans [{marked 11}]" &&
                says added s!"parts: spans [{marked 12}]" &&
                lines[11]? == some "    - beta" &&
                lines[12]? == some "    + gamma")
              s!"lines {lines}; folds {folds}; output {output}; header {header}; removed {removed}; added {added}" },
    { name :=
        "a tool call's long output shows its first lines and a row of the hidden count, and following that row shows the whole output in place, writing that call alone"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall (printed 25))] do
            return false
          unless ← exStepped session s!"{cursorToCall} call-bash-2" do
            return false
          pressRole session Role.toggle
          let cut ← conversationLines session
          -- The call is item 2, row 7, its output rows 8 to 17 and the
          -- hidden count row 18.
          unless ← exStepped session s!"{cursorToRow} 18" do
            return false
          pressRole session Role.activate
          let shown ← echoAfter session s!"{shownProbe} 1"
          let whole ← conversationLines session
          let folds ← foldsOf session
          unless ← stopped session do
            return false
          let numbered (n : Nat) := (List.range n).toArray.map fun index => s!"  line {index + 1}"
          saw
              (cut.extract 8 19 == numbered 10 ++ #["  (15 more lines)"] &&
                !cut.contains "  line 11" &&
                whole.extract 8 33 == numbered 25 &&
                !whole.any (·.endsWith "more lines)") &&
                says shown "shown: conversation 1, wrote [2], header false" &&
                says folds "item 2: tool call" &&
                says folds "shown]")
              s!"cut {cut}; whole {whole}; shown {shown}; folds {folds}" },
    { name :=
        "agent-show-output with an id that is no tool call of the conversation, or with none, says so, writes nothing and keeps nothing shown whole; with the call's id it keeps the call whole"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall (printed 25))] do
            return false
          let revision ← revisionOf session
          let shown ← echoAfter session s!"{shownProbe} 1"
          let unknown ← echoAfter session s!"{Acp.Conversation.showOutputName} nobody"
          let afterUnknown ← probe session
          let bare ← echoAfter session Acp.Conversation.showOutputName
          let afterBare ← probe session
          let still ← unchanged session revision shown
          unless ← exStepped session s!"{Acp.Conversation.showOutputName} call-bash-2" do
            return false
          let afterKnown ← probe session
          unless ← stopped session do
            return false
          saw
              (says unknown s!"{Acp.Conversation.showOutputName}: no tool call nobody" &&
                says afterUnknown "whole []" &&
                says bare s!"{Acp.Conversation.showOutputName}: no tool call" &&
                says afterBare "whole []" &&
                still &&
                says afterKnown "whole [call-bash-2]")
              s!"unknown {unknown}; after {afterUnknown}; bare {bare}; after {afterBare}; unchanged {still}; known {afterKnown}" },
    { name :=
        "following an unfolded tool call's location opens its file on its line and records the conversation's place in the jump list"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall editAtLine3)] do
            return false
          session.ask [.run cursorToCall]
          pressRole session Role.toggle
          let before ← placeOf session
          let conversation :=
            ((before.splitOn "place: ").getLast!.splitOn " ").dropLast |> " ".intercalate
          -- The call's row, 7, then onto its location's span.
          pressRole session Role.nextLink
          pressRole session Role.activate
          let place ← placeOf session
          let jumps ← jumpsOf session
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          unless ← stopped session do
            return false
          saw
              (says before "place: *agent: " && says before " 7" &&
                says place s!"place: {notes} 2" &&
                says jumps s!"jumps: {conversation}@7")
              s!"before {before}; place {place}; jumps {jumps}" },
    { name := "RET on a folded tool call's placeholder follows its location as its span does"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall editAtLine3)] do
            return false
          session.ask [.run cursorToCall]
          let folds ← foldsOf session
          let before ← placeOf session
          let conversation :=
            ((before.splitOn "place: ").getLast!.splitOn " ").dropLast |> " ".intercalate
          pressRole session Role.activate
          let place ← placeOf session
          let jumps ← jumpsOf session
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          unless ← stopped session do
            return false
          saw
              (says folds "folded]" && says before " 7" && says place s!"place: {notes} 2" &&
                says jumps s!"jumps: {conversation}@7")
              s!"folds {folds}; before {before}; place {place}; jumps {jumps}" },
    { name :=
        "RET on a folded tool call at a relative path names the path and says it is not absolute, so it cannot be opened, and nothing is visited"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall relativeAtLine3)] do
            return false
          session.ask [.run cursorToCall]
          let folds ← foldsOf session
          let before ← placeOf session
          pressRole session Role.activate
          let refused ← session.echo
          let place ← placeOf session
          let jumps ← jumpsOf session
          unless ← stopped session do
            return false
          saw
              (says folds "folded]" && says before "place: *agent: " && says before " 7" &&
                says refused
                  s!"{Acp.Conversation.followCallName}: notes.txt is not an absolute path, so it cannot be opened" &&
                says place "place: *agent: " &&
                says place " 7" &&
                says jumps "jumps: none")
              s!"folds {folds}; before {before}; refused {refused}; place {place}; jumps {jumps}" },
    { name :=
        "RET off any tool call or link says there is no tool call on this line, and on a call that names no file says so, and nothing is visited"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake [.event (.toolCall Fake.bashRunning)] do
            return false
          let before ← placeOf session
          -- The prompt's row, 6.
          unless ← exStepped session s!"{cursorToRow} 6" do
            return false
          pressRole session Role.activate
          let offCall ← session.echo
          let offPlace ← placeOf session
          unless ← exStepped session s!"{cursorToCall} call-bash-1" do
            return false
          pressRole session Role.activate
          let noFile ← session.echo
          let noFilePlace ← placeOf session
          let jumps ← jumpsOf session
          unless ← stopped session do
            return false
          saw
              (says offCall s!"{Acp.Conversation.followCallName}: no tool call on this line" &&
                says noFile s!"{Acp.Conversation.followCallName}: the tool call names no file" &&
                says before "place: *agent: " &&
                says offPlace "place: *agent: " &&
                says offPlace " 6" &&
                says noFilePlace "place: *agent: " &&
                says noFilePlace " 7" &&
                says jumps "jumps: none")
              s!"before {before}; off call {offCall} at {offPlace}; no file {noFile} at {noFilePlace}; jumps {jumps}" }]

/-- How many block renders the core's own chain over the stream has had
after its head and after each later chunk: `stream-head.md` rendered from
its canned layers, then each chunk appended with its tail's
(`Markdown.Doc.extend`). -/
def streamCounts : Array Nat :=
  let head :=
    Markdown.render {} Editor.Test.Markdown.streamHead.source Editor.Test.Markdown.streamHead.layers
  let tails :=
    #[Editor.Test.Markdown.streamTail1, Editor.Test.Markdown.streamTail2,
      Editor.Test.Markdown.streamTail3]
  (((Editor.Test.Markdown.streamChunks.extract 1 4).zip tails).foldl
        (fun docs (chunk, tail) => docs.push (docs.back!.extend chunk tail.layers)) #[head]).map
    (·.rendered)

/-- The index of the message in a session started by `burstStarted`: after
the start's note and the prompt. -/
def messageIndex : Nat :=
  2

/-- The checks that a conversation's messages are rendered as Markdown in
its buffer (agent-chat-interface phase 2's criteria 1, 3, 4 and 5 there). -/
def renderedChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a recorded reply sent as one chunk is drawn as the core renders it, at the message's place, with its table's stops and its link to its destination"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          let reply := Editor.Test.Markdown.agentReply.source
          unless ← burstStarted session fake [.event (.chunk (some "msg-1") reply)] do
            return false
          let parts ← echoAfter session s!"{itemPartsProbe} 1 {messageIndex}"
          let rendered ← echoAfter session s!"{renderedProbe} 1 {messageIndex}"
          unless ← stopped session do
            return false
          let stops := (numberAfter parts "stops ").getD 0
          saw
              (says parts "item-parts: true" &&
                says parts "command agent-open-url https://agentclientprotocol.com" &&
                stops ≥ 1 &&
                says rendered "rendered: 3")
              s!"parts {parts}; rendered {rendered}" },
    { name := "a reply streamed chunk by chunk re-renders only its tail"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          let chunks := Editor.Test.Markdown.streamChunks
          let some head := chunks[0]? | return false
          unless ← burstStarted session fake [.event (.chunk (some "msg-1") head)] do
            return false
          let first ← echoAfter session s!"{renderedProbe} 1 {messageIndex}"
          let mut counts := #[numberAfter first "rendered: "]
          let mut wroteAlone := true
          for chunk in chunks.extract 1 4 do
            batched session fake [.event (.chunk (some "msg-1") chunk)]
            let rendered ← echoAfter session s!"{renderedProbe} 1 {messageIndex}"
            counts := counts.push (numberAfter rendered "rendered: ")
            let shown ← echoAfter session s!"{shownProbe} 1"
            wroteAlone := wroteAlone && says shown s!"wrote [{messageIndex}], header false"
          let parts ← echoAfter session s!"{itemPartsProbe} 1 {messageIndex}"
          unless ← stopped session do
            return false
          saw (counts == streamCounts.map some && wroteAlone && says parts "item-parts: true")
              s!"counts {counts}, chain {streamCounts}, wrote alone {wroteAlone}, parts {parts}" },
    { name :=
        "on a stage whose parse is refused a message is shown as its plain text and keeps no document"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 100) do
            return false
          let lines ← conversationLines session
          let rendered ← echoAfter session s!"{renderedProbe} 1 {messageIndex}"
          unless ← stopped session do
            return false
          saw
              (lines[7]? == some (String.ofList (List.replicate 100 'x')) &&
                says rendered "rendered: none")
              s!"lines {lines}; rendered {rendered}" }]

/-- The byte the focused view's cursor's head is at, as `test-probe-head`
says it. -/
def headOf (session : Session) : IO (Option Nat) := do
  session.ask [.run headProbe]
  return numberAfter (← session.echo) "head: "

/-- The first row of `lines` that `pick` holds of. -/
def rowWhere (lines : Array String) (pick : String → Bool) : Option Nat :=
  lines.findIdx? pick

/-- The byte where `needle` starts in the row `row` of `lines`: the row's
first byte and how far into it the needle is. -/
def startIn (lines : Array String) (row : Nat) (needle : String) : Nat :=
  let text := (lines[row]?).getD ""
  bytesOf (lines.extract 0 row) + ((text.splitOn needle).headD "").utf8ByteSize

/-- The unnamed register, as `test-probe-register` says it. -/
def registerOf (session : Session) : IO String := do
  session.ask [.run registerProbe]
  session.echo

/-- One step of a walk: the keys `press` pressed, then where the cursor's
head is and what the echo area says. -/
def walked (session : Session) (press : IO Unit) : IO (Option Nat × String) := do
  press
  let echo ← session.echo
  return (← headOf session, echo)

/-- A session prompted twice over `Fake.conversation`, each turn's batch
applied: whether each step was handled. -/
def twoTurns (session : Session) : IO Bool := do
  unless ← started session do
    return false
  unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
    return false
  session.clock.advance Acp.Conversation.batchPause
  session.step
  unless ← exStepped session s!"{Acp.Conversation.promptName} Again." do
    return false
  session.clock.advance Acp.Conversation.batchPause
  session.step
  return true

/-- The checks of moving around a conversation and copying a code block
(agent-chat-interface phase 4's criteria 1 to 5). Every landing is read as
the byte of the cursor's head (`test-probe-head`), and each expected byte
from the rows the scene shows. -/
def navigationChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "the next and previous item roles move the cursor to the first byte of the next and previous turn, and at either end say so and stay, writing nothing"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← twoTurns session do
            return false
          let lines ← conversationLines session
          let revision ← revisionOf session
          let some first := rowWhere lines (· == s!"> {promptText}") | return false
          let some second := rowWhere lines (· == "> Again.") | return false
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          let forward ← [0, 1, 2].mapM fun _ => walked session (pressRole session Role.nextItem)
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let back ← [0, 1, 2].mapM fun _ => walked session (pressRole session Role.previousItem)
          let after ← revisionOf session
          unless ← stopped session do
            return false
          let rowStart (row : Nat) := some (bytesOf (lines.extract 0 row))
          saw
              (forward.map (·.1) == [rowStart first, rowStart second, rowStart second] &&
                says (forward[2]?.map (·.2) |>.getD "")
                  s!"{Acp.Conversation.nextTurnName}: no turn after the cursor" &&
                back.map (·.1) == [rowStart second, rowStart first, rowStart first] &&
                says (back[2]?.map (·.2) |>.getD "")
                  s!"{Acp.Conversation.previousTurnName}: no turn before the cursor" &&
                after == revision)
              s!"lines {lines}; forward {forward}; back {back}; revision {revision} {after}" },
    { name :=
        "the localleader's ] and [ move the cursor to the first byte of the next and previous code block, an indented block none, and at either end say so; a folded block is shown where the cursor lands"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          let reply := Editor.Test.Markdown.code.source
          unless ← burstStarted session fake [.event (.chunk (some "msg-1") reply)] do
            return false
          let lines ← conversationLines session
          let revision ← revisionOf session
          let some prompt := rowWhere lines (· == s!"> {promptText}") | return false
          let needles := ["fn main() {", "{\"a\": 1}", "plain text", "fn f() {}"]
          let some rows := needles.mapM fun needle => rowWhere lines (·.endsWith needle)
            | return false
          let starts := (rows.zip needles).map fun (row, needle) => some (startIn lines row needle)
          unless ← exStepped session s!"{cursorToRow} {prompt}" do
            return false
          let forward ← (List.range 5).mapM fun _ => walked session (pressLocal session "]")
          let back ← (List.range 4).mapM fun _ => walked session (pressLocal session "[")
          let some rust := rows[0]? | return false
          unless ← exStepped session s!"{cursorToRow} {rust}" do
            return false
          pressRole session Role.toggle
          let folded ← foldsOf session
          unless ← exStepped session s!"{cursorToRow} {rust - 1}" do
            return false
          let landed ← walked session (pressLocal session "]")
          let shown ← foldsOf session
          let after ← revisionOf session
          unless ← stopped session do
            return false
          let backward := (starts.extract 0 3).reverse ++ [starts[0]!]
          saw
              (forward.map (·.1) == starts ++ [starts[3]!] &&
                says (forward[4]?.map (·.2) |>.getD "")
                  s!"{Acp.Conversation.nextCodeName}: no code block after the cursor" &&
                back.map (·.1) == backward &&
                says (back[3]?.map (·.2) |>.getD "")
                  s!"{Acp.Conversation.previousCodeName}: no code block before the cursor" &&
                says folded s!"item {messageIndex}: code 1" &&
                says folded "folded" &&
                landed.1 == starts[0]! &&
                !says shown "folded" &&
                after == revision)
              s!"lines {lines}; starts {starts}; forward {forward}; back {back}; folded {folded}; landed {landed}; shown {shown}" },
    { name :=
        "the localleader's y puts the code block on the cursor's row, its placeholder too when folded, without its fence lines, line-wise into the unnamed register, writing nothing, and off every block says so and leaves the register"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          let reply := Editor.Test.Markdown.code.source
          unless ← burstStarted session fake [.event (.chunk (some "msg-1") reply)] do
            return false
          let lines ← conversationLines session
          let revision ← revisionOf session
          let some inside := rowWhere lines (· == "    let x = 1;") | return false
          let some indented := rowWhere lines (·.endsWith "indented code") | return false
          unless ← exStepped session s!"{cursorToRow} {inside}" do
            return false
          pressLocal session "y"
          let copied ← session.echo
          let register ← registerOf session
          unless ← exStepped session s!"{cursorToRow} {indented}" do
            return false
          pressLocal session "y"
          let refused ← session.echo
          let kept ← registerOf session
          -- Another block in the register, then the rust block folded and
          -- copied from its placeholder row.
          let some json := rowWhere lines (·.endsWith "{\"a\": 1}") | return false
          let some rust := rowWhere lines (·.endsWith "fn main() {") | return false
          unless ← exStepped session s!"{cursorToRow} {json}" do
            return false
          pressLocal session "y"
          let other ← registerOf session
          unless ← exStepped session s!"{cursorToRow} {rust}" do
            return false
          pressRole session Role.toggle
          let folded ← foldsOf session
          pressLocal session "y"
          let fromFold ← session.echo
          let foldRegister ← registerOf session
          let after ← revisionOf session
          unless ← stopped session do
            return false
          -- The probe writes each line feed ` | `.
          let expected := "register: linewise fn main() { |     let x = 1; | } | "
          saw
              (says copied s!"{Acp.Conversation.copyCodeName}: copied 3 lines" &&
                says register expected &&
                says refused s!"{Acp.Conversation.copyCodeName}: no code block at the cursor" &&
                says kept expected &&
                !says other expected &&
                says folded s!"item {messageIndex}: code 1" &&
                says folded "folded" &&
                says fromFold s!"{Acp.Conversation.copyCodeName}: copied 3 lines" &&
                says foldRegister expected &&
                after == revision)
              s!"lines {lines}; copied {copied}; register {register}; refused {refused}; kept {kept}; other {other}; folded {folded}; from fold {fromFold}; fold register {foldRegister}; revision {revision} {after}" }]

/-- A finished tool call whose output names two places: `notes.txt`'s line 3
by its absolute path, as a compiler's `path:line:` does, and `src/v.rs`'s
line 2 by a relative grep line (agent-chat-interface phase 6). -/
def outputCall : ToolCall :=
  { id := "call-out-1", title := "Search", kind := "execute", status := "completed"
    content := #[.text "/work/example/notes.txt:3: gamma\nsrc/v.rs:2:fn view() {}\n"] }

/-- A session started with `Fake.burst 0` and prompted, its first batch the
reply `view.md` in one chunk, a link to `https://example.com` and the
reference `src/v.rs:4` in its prose, and then `outputCall`: whether each
step was handled. -/
def referencesStarted (session : Session) (fake : Fake) : IO Bool :=
  burstStarted session fake
    [.event (.chunk (some "msg-1") Editor.Test.Markdown.view.source), .event (.toolCall outputCall)]

/-- The starts of the focused buffer's links, as `test-probe-parts` says
their ranges. -/
def linkStarts (session : Session) : IO (Array Nat) := do
  return (linkRanges (← echoAfter session partsProbe)).map (·.1)

/-- The buffer `test-probe-place` names in `place`, without its row. -/
def placeName (place : String) : String :=
  " ".intercalate ((place.splitOn "place: ").getLast!.splitOn " ").dropLast

/-- The open prompt's label, as `test-probe-prompt` says it. -/
def promptOf (session : Session) : IO String := do
  session.ask [.run promptProbe]
  session.echo

/-- Moves the focused view back through its jump list (`test-jump-back`, the
core call `C-o` makes) and steps to rest. -/
def jumpedBack (session : Session) : IO Bool := do
  session.ask [.run jumpBackName]
  session.step
  return true

/-- The rows of the conversation the reference checks read, from the scene
with the call unfolded: the message's prose, the output's absolute
reference and its grep line. -/
def referenceRows (lines : Array String) : Option (Nat × Nat × Nat) := do
  let prose ← rowWhere lines (·.startsWith "Some text")
  let absolute ← rowWhere lines (· == "  /work/example/notes.txt:3: gamma")
  let grep ← rowWhere lines (· == "  src/v.rs:2:fn view() {}")
  return (prose, absolute, grep)

/-- The checks of following references and links in a conversation
(agent-chat-interface phase 6's criteria 1 to 5), on a stage whose syntax
tree answers the core's Markdown fixtures, over `referencesStarted`'s
message and call. Every landing is the cursor's byte (`test-probe-head`),
each expected byte read from the rows the scene shows. -/
def followChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "criterion 1: the next and previous link roles move the cursor to the first byte of each followable span of the conversation in order, both ways, passing over a folded call's output, the head unchanged at either end, writing nothing"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          unless ← referencesStarted session fake do
            return false
          let revision ← revisionOf session
          let starts ← linkStarts session
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          let folded ← (List.range 3).mapM fun _ => walked session (pressRole session Role.nextLink)
          unless ← exStepped session s!"{cursorToCall} {outputCall.id}" do
            return false
          pressRole session Role.toggle
          let lines ← conversationLines session
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          let forward ←
            (List.range 5).mapM fun _ => walked session (pressRole session Role.nextLink)
          let back ←
            (List.range 4).mapM fun _ => walked session (pressRole session Role.previousLink)
          let after ← revisionOf session
          unless ← stopped session do
            return false
          let some (prose, absolute, grep) := referenceRows lines | return false
          let expected :=
            #[startIn lines prose "link", startIn lines prose "src/v.rs:4",
              startIn lines absolute "/work/example/notes.txt:3", startIn lines grep "src/v.rs:2"]
          let heads := starts.toList.map some
          saw
              (starts == expected && folded.map (·.1) == heads.take 2 ++ [heads[1]!] &&
                forward.map (·.1) == heads ++ [heads[3]!] &&
                back.map (·.1) == (heads.take 3).reverse ++ [heads[0]!] &&
                after == revision)
              s!"lines {lines}; starts {starts}; expected {expected}; folded {folded}; forward {forward}; back {back}; revision {revision} {after}" },
    { name :=
        "criteria 2 and 5: following a path:line reference in a message opens its file on its line, and the jump back returns the cursor to the reference in the conversation"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          unless ← referencesStarted session fake do
            return false
          let lines ← conversationLines session
          let some prose := rowWhere lines (·.startsWith "Some text") | return false
          unless ← exStepped session s!"{cursorToRow} {prose}" do
            return false
          let conversation := placeName (← placeOf session)
          -- Past the link to the URL, onto `src/v.rs:4`.
          pressRole session Role.nextLink
          pressRole session Role.nextLink
          let onReference ← headOf session
          pressRole session Role.activate
          let place ← placeOf session
          let jumps ← jumpsOf session
          unless ← jumpedBack session do
            return false
          let back ← placeOf session
          let head ← headOf session
          unless ← stopped session do
            return false
          let start := startIn lines prose "src/v.rs:4"
          saw
              (onReference == some start && says place s!"place: {sourcePath} 3" &&
                says jumps s!"jumps: {conversation}@{prose}" &&
                says back s!"place: {conversation} {prose}" &&
                head == some start)
              s!"lines {lines}; on {onReference}; place {place}; jumps {jumps}; back {back}; head {head}" },
    { name :=
        "criteria 3 and 5: following a path:line reference in a tool call's unfolded output, absolute or a relative grep line, opens its file on its line, and each jump back returns the cursor to that reference"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          unless ← referencesStarted session fake do
            return false
          unless ← exStepped session s!"{cursorToCall} {outputCall.id}" do
            return false
          let conversation := placeName (← placeOf session)
          pressRole session Role.toggle
          let lines ← conversationLines session
          let some (_, absolute, grep) := referenceRows lines | return false
          -- From the call's summary row, the next link is the output's first.
          pressRole session Role.nextLink
          pressRole session Role.activate
          let first ← placeOf session
          unless ← jumpedBack session do
            return false
          let firstBack ← placeOf session
          let firstHead ← headOf session
          pressRole session Role.nextLink
          pressRole session Role.activate
          let second ← placeOf session
          unless ← jumpedBack session do
            return false
          let secondBack ← placeOf session
          let secondHead ← headOf session
          unless ← stopped session do
            return false
          saw
              (says first s!"place: {notes} 2" &&
                says firstBack s!"place: {conversation} {absolute}" &&
                firstHead == some (startIn lines absolute "/work/example/notes.txt:3") &&
                says second s!"place: {sourcePath} 1" &&
                says secondBack s!"place: {conversation} {grep}" &&
                secondHead == some (startIn lines grep "src/v.rs:2"))
              s!"lines {lines}; first {first}; back {firstBack} {firstHead}; second {second}; back {secondBack} {secondHead}" },
    { name :=
        "criterion 4: following a markdown link in a message shows its whole destination in acp's prompt, and y closes it, visiting no location and recording no jump"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          unless ← referencesStarted session fake do
            return false
          let lines ← conversationLines session
          let some prose := rowWhere lines (·.startsWith "Some text") | return false
          unless ← exStepped session s!"{cursorToRow} {prose}" do
            return false
          let before ← placeOf session
          let jumpsBefore ← jumpsOf session
          pressRole session Role.nextLink
          pressRole session Role.activate
          let asked ← promptOf session
          session.commit "y"
          for key in acceptKeys do
            session.press key
          discard <| session.handled
          session.step
          let answered ← promptOf session
          let after ← placeOf session
          let jumpsAfter ← jumpsOf session
          unless ← stopped session do
            return false
          saw
              (says asked
                  s!"prompt: {Acp.Conversation.References.openLabel "https://example.com"}" &&
                says answered "prompt: none" &&
                after == before &&
                jumpsAfter == jumpsBefore)
              s!"asked {asked}; answered {answered}; before {before}; after {after}; jumps {jumpsBefore} {jumpsAfter}" }]

/-- The focused buffer's input region, as `test-probe-input` says it. -/
def inputOf (session : Session) : IO String := do
  session.ask [.run inputProbe]
  session.echo

/-- Whether `echo`, what `test-probe-input` said, says the region holds
`text`. -/
def regionHolds (echo text : String) : Bool :=
  says echo s!"text {regionText text}, "

/-- Puts the cursor at the end of the input region and types `text` there,
stepping to rest: whether each step was handled. -/
def typedInput (session : Session) (text : String) : IO Bool := do
  unless ← exStepped session s!"{cursorToRow} input" do
    return false
  session.commit text
  discard <| session.handled
  session.step
  return true

/-- The stops of the ranges the scene's `decorations` line says for the view
of the conversation buffer, the first view whose text starts as a
conversation's header does. -/
def decorationStops (session : Session) : IO (Array Nat) := do
  let lines ← session.sceneLines
  let header := s!": \"{Acp.defaultAgent} in "
  let some view := lines.find? fun line => line.startsWith "view " && says line header
    | return #[]
  let some id := (view.splitOn " ")[1]? | return #[]
  let some decorations := lines.find? (·.startsWith s!"decorations {id}: ") | return #[]
  return ((decorations.splitOn " ").filterMap fun word =>
        match word.splitOn ".." with
        | [_, stop] => stop.toNat?
        | _ => none).toArray

/-- The checks of the conversation buffer's input region
(agent-chat-interface phase 7's criteria). They assert what acp decides:
where the boundary is, what is sent, what is cleared and what is kept; the
core's guard and its wording are `ModelTest.editableTailChecks`'. -/
def inputChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a conversation buffer ends with an editable input region after the marker: the region starts at the text's end, the buffer is read-only, and text committed there is inserted with the transcript unchanged"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← started session do
            return false
          let empty ← inputOf session
          let area ← inputLines session
          let probed ← probe session
          let before ← conversationLines session
          unless ← typedInput session "hello" do
            return false
          let typed ← inputOf session
          let after ← conversationLines session
          let typedArea ← inputLines session
          unless ← stopped session do
            return false
          let start := numberAfter empty "from "
          saw
              (start.isSome && start == numberAfter empty "length " && regionHolds empty "" &&
                area == #["-- prompt: "] &&
                says probed "read-only true" &&
                regionHolds typed "hello" &&
                after == before &&
                typedArea == #["-- prompt: hello"])
              s!"empty {empty}; area {area}; probe {probed}; typed {typed}; before {before}; after {after}; typed area {typedArea}" },
    { name :=
        "an edit on the transcript, typed on the prompt's row, inside it or across the boundary, leaves the transcript and the region as they were"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          unless ← typedInput session "ab" do
            return false
          let before ← conversationLines session
          let start := (numberAfter (← inputOf session) "from ").getD 0
          let some row := rowWhere before (· == s!"> {promptText}") | return false
          unless ← exStepped session s!"{cursorToRow} {row}" do
            return false
          session.commit "z"
          discard <| session.handled
          session.step
          let typed ← conversationLines session
          let typedRegion ← inputOf session
          unless ← exStepped session s!"{editName} 3 5 zz" do
            return false
          let inside ← conversationLines session
          let insideRegion ← inputOf session
          unless ← exStepped session s!"{editName} {start - 1} {start + 1} XY" do
            return false
          let across ← conversationLines session
          let acrossRegion ← inputOf session
          unless ← stopped session do
            return false
          saw
              (before.contains s!"> {promptText}" && typed == before && inside == before &&
                across == before &&
                regionHolds typedRegion "ab" &&
                regionHolds insideRegion "ab" &&
                regionHolds acrossRegion "ab")
              s!"before {before}; typed {typed} {typedRegion}; inside {inside} {insideRegion}; across {across} {acrossRegion}" },
    { name :=
        "RET in the input region sends its text as a prompt and empties the region, as the localleader's s does for a second turn"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          unless ← started session do
            return false
          unless ← typedInput session promptText do
            return false
          pressRole session Role.activate
          let orders ← ordersOf fake
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let lines ← conversationLines session
          let emptied ← inputOf session
          unless ← typedInput session "Again." do
            return false
          pressLocal session "s"
          let second ← ordersOf fake
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let later ← conversationLines session
          let emptiedAgain ← inputOf session
          let area ← inputLines session
          unless ← stopped session do
            return false
          saw
              (orders == #[.prompt promptText] && lines.contains s!"> {promptText}" &&
                lines.contains "Done." &&
                regionHolds emptied "" &&
                says emptied "head 0," &&
                second == #[.prompt promptText, .prompt "Again."] &&
                later.contains "> Again." &&
                regionHolds emptiedAgain "" &&
                says emptiedAgain "head 0," &&
                area == #["-- prompt: "])
              s!"orders {repr orders}; lines {lines}; emptied {emptied}; second {repr second}; later {later}; emptied again {emptiedAgain}; area {area}" },
    { name :=
        "RET on the marker's row, its last byte before the region, sends the region's text as a prompt and empties the region, following no tool call"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          unless ← started session do
            return false
          unless ← typedInput session promptText do
            return false
          unless ← exStepped session s!"{cursorToRow} marker" do
            return false
          let onMarker ← inputOf session
          pressRole session Role.activate
          let echoed ← session.echo
          let orders ← ordersOf fake
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let lines ← conversationLines session
          let emptied ← inputOf session
          unless ← stopped session do
            return false
          saw
              (says onMarker "head before 1," && orders == #[.prompt promptText] &&
                !says echoed s!"{Acp.Conversation.followCallName}:" &&
                lines.contains s!"> {promptText}" &&
                regionHolds emptied "")
              s!"on marker {onMarker}; echoed {echoed}; orders {repr orders}; lines {lines}; emptied {emptied}" },
    { name :=
        "a send from the input region while a turn is in flight is refused with agent-prompt's message, sends nothing and keeps the region's text"
      run :=
        withConversation context packages Fake.cancellable fun session fake _ => do
          unless ← started session do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          unless ← typedInput session "again" do
            return false
          pressRole session Role.activate
          let fromRegion ← session.echo
          let kept ← inputOf session
          let typed ← echoAfter session s!"{Acp.Conversation.promptName} again"
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (fromRegion == typed && says fromRegion "agent-prompt: a turn is in flight" &&
                orders == #[.prompt promptText] &&
                regionHolds kept "again")
              s!"from the region {fromRegion}; typed {typed}; orders {repr orders}; kept {kept}" },
    { name :=
        "a send from the input region before the session is open says agent-prompt's not open yet, and a blank region says there is no prompt; neither sends, and the region keeps its text"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          -- agent-start's command runs, but no fake steps: its session job
          -- waits in the fake scheduler, so the session is not open.
          sendEx session Acp.Conversation.startName
          unless ← session.handled do
            return false
          sendEx session s!"{cursorToRow} input"
          unless ← session.handled do
            return false
          session.commit "hi"
          unless ← session.handled do
            return false
          for key in (TestScheme.scheme.roleKey Role.activate).getD [] do
            session.press key
          unless ← session.handled do
            return false
          let early ← session.echo
          let earlyRegion ← inputOf session
          session.step
          let earlyOrders ← ordersOf fake
          -- The opened session rewrote the header, so the region moved.
          let opened ← inputOf session
          let start := (numberAfter opened "from ").getD 0
          let length := (numberAfter opened "length ").getD 0
          unless ← exStepped session s!"{editName} {start} {length}" do
            return false
          unless ← typedInput session "  \n" do
            return false
          pressRole session Role.activate
          let blank ← session.echo
          let blankRegion ← inputOf session
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          saw
              (says early "agent-prompt: the session is not open yet" && earlyOrders.isEmpty &&
                regionHolds earlyRegion "hi" &&
                says blank "agent-prompt: no prompt" &&
                regionHolds blankRegion "  \n" &&
                orders.isEmpty)
              s!"early {early} {earlyRegion}; early orders {repr earlyOrders}; blank {blank} {blankRegion}; orders {repr orders}" },
    { name :=
        "unsent text in the input region, and a cursor in it, are unchanged after new output is written item by item and after it is written whole"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 1) do
            return false
          unless ← typedInput session "draft\nmore" do
            return false
          unless ← exStepped session s!"{cursorToRow} input 2" do
            return false
          batched session fake (chunks 3)
          let incremental ← inputOf session
          let shown ← echoAfter session s!"{shownProbe} 1"
          session.ask [.run dropShownName]
          batched session fake (chunks 3)
          let whole ← inputOf session
          let wholeShown ← echoAfter session s!"{shownProbe} 1"
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (regionHolds incremental "draft\nmore" && says incremental "head 2," &&
                says shown "shown: conversation 1, wrote [2], header false" &&
                regionHolds whole "draft\nmore" &&
                says whole "head 2," &&
                says wholeShown "header true" &&
                lines.contains (String.ofList (List.replicate 7 'x')))
              s!"incremental {incremental}; shown {shown}; whole {whole}; whole shown {wholeShown}; lines {lines}" },
    { name :=
        "a view on the transcript's last line follows the transcript's end, and one in the input region, or on the marker's last byte, stays where it was against the region"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← burstStarted session fake (chunks 1) do
            return false
          let grow : List Fake.Move :=
            [.event (.chunk (some "msg-1") "x\n"), .event (.chunk (some "msg-1") "x\n")]
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let atEnd ← cursorOf session
          batched session fake grow
          let followed ← cursorOf session
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          batched session fake grow
          let inRegion ← inputOf session
          unless ← exStepped session s!"{cursorToRow} marker" do
            return false
          let onMarker ← inputOf session
          batched session fake grow
          let stillOnMarker ← inputOf session
          session.ask [.run dropShownName]
          batched session fake grow
          let wholeOnMarker ← inputOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          -- Before, the message's one row, 7, is the transcript's last; after,
          -- `xx`, `x` and the empty row its final line feed leaves are 7 to
          -- 9, and 9 is the last.
          saw
              (says atEnd "cursor: 7" && says followed "cursor: 9" && says inRegion "head 0," &&
                says onMarker "head before 1," &&
                says stillOnMarker "head before 1," &&
                says wholeOnMarker "head before 1," &&
                lines.size > 10)
              s!"at end {atEnd}; followed {followed}; in region {inRegion}; on marker {onMarker} {stillOnMarker} {wholeOnMarker}; lines {lines}" },
    { name :=
        "text in the input region is drawn in the buffer's default face, Markdown syntax included: no part reaches into it, no decoration is drawn there, and it is shown byte for byte"
      run :=
        withConversation context packages (Fake.burst 0) (markdown := true) fun session fake _ => do
          unless ← burstStarted session fake (chunks 1) do
            return false
          unless ← typedInput session "**bold** and `code`\n# heading\n- item" do
            return false
          batched session fake [.event (.chunk (some "msg-1") " **more**")]
          let probed ← inputOf session
          let stops ← decorationStops session
          let area ← inputLines session
          unless ← stopped session do
            return false
          let start := (numberAfter probed "from ").getD 0
          saw
              (says probed "parts 0" && start > 0 && stops.all (· ≤ start) &&
                area == #["-- prompt: **bold** and `code`", "# heading", "- item"])
              s!"probe {probed}; stops {stops}; area {area}" },
    { name :=
        "in the input region the turn moves and the code-block copy treat it as no transcript: no turn after it, the previous turn the last one's first byte, no code block at it, and nothing written"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← twoTurns session do
            return false
          let lines ← conversationLines session
          let revision ← revisionOf session
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          let before ← headOf session
          let (afterNext, next) ← walked session (pressRole session Role.nextItem)
          let (afterPrevious, _) ← walked session (pressRole session Role.previousItem)
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          pressLocal session "y"
          let copied ← session.echo
          let now ← revisionOf session
          unless ← stopped session do
            return false
          let lastTurn :=
            (rowWhere lines (· == "> Again.")).map fun row => bytesOf (lines.extract 0 row)
          saw
              (says next "agent-next-turn: no turn after the cursor" && afterNext == before &&
                lastTurn.isSome &&
                afterPrevious == lastTurn &&
                says copied "agent-copy-code: no code block at the cursor" &&
                now == revision)
              s!"next {next} {afterNext}; previous {afterPrevious}; last turn {lastTurn}; copied {copied}; revision {revision} {now}" }]

/-- Sends `text` from the focused conversation's input region with the
localleader's `s`, and lets the turn's batch post: whether it was typed. -/
def sentFromRegion (session : Session) (text : String) : IO Bool := do
  unless ← typedInput session text do
    return false
  pressLocal session "s"
  session.clock.advance Acp.Conversation.batchPause
  session.step
  return true

/-- Presses the localleader's `suffix` and returns what `test-probe-input`
then says, and the echo the press left. -/
def walkedInput (session : Session) (suffix : String) : IO (String × String) := do
  pressLocal session suffix
  let echoed ← session.echo
  return (← inputOf session, echoed)

/-- The checks of the prompt history walked from the input region
(agent-chat-interface phase 8's criteria). They assert what acp decides:
the region's text, the head in it, what is sent and what is said. -/
def historyChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "the localleader's P walks the region back through the sent prompts and N forward to the draft, sending nothing"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          unless ← started session do
            return false
          for text in ["First.", "Second.", "Third."] do
            unless ← sentFromRegion session text do
              return false
          unless ← typedInput session "draft" do
            return false
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let before ← conversationLines session
          let back ← [0, 1, 2, 3].mapM fun _ => walkedInput session "P"
          let forward ← [0, 1, 2, 3].mapM fun _ => walkedInput session "N"
          let after ← conversationLines session
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          let holds (walked : List (String × String)) (texts : List String) : Bool :=
            walked.length == texts.length &&
              (walked.zip texts).all fun ((input, _), text) => regionHolds input text
          let lastEcho (walked : List (String × String)) : String :=
            (walked.getLast?.map (·.2)).getD ""
          saw
              (holds back ["Third.", "Second.", "First.", "First."] &&
                (back.head?.any fun (input, _) => says input "head 6,") &&
                says (lastEcho back) s!"{Acp.Conversation.previousPromptName}: no earlier prompt" &&
                holds forward ["Second.", "Third.", "draft", "draft"] &&
                says (lastEcho forward) s!"{Acp.Conversation.nextPromptName}: no newer prompt" &&
                orders == #[.prompt "First.", .prompt "Second.", .prompt "Third."] &&
                after == before)
              s!"back {back}; forward {forward}; orders {repr orders}; before {before}; after {after}" },
    { name :=
        "a prompt sent with agent-prompt is in the history, an edit in the region begins the walk again from the newest with the edit as its draft, and a send begins it again"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          unless ← started session do
            return false
          unless ← sentFromRegion session "Region." do
            return false
          unless ← exStepped session s!"{Acp.Conversation.promptName} Typed." do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let first ← [0, 1].mapM fun _ => walkedInput session "P"
          unless ← typedInput session " more" do
            return false
          let edited ← inputOf session
          let again ← walkedInput session "P"
          let draft ← walkedInput session "N"
          let resend ← walkedInput session "P"
          pressLocal session "s"
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let afterSend ← [0, 1].mapM fun _ => walkedInput session "P"
          let toDraft ← [0, 1].mapM fun _ => walkedInput session "N"
          let orders ← ordersOf fake
          unless ← stopped session do
            return false
          let holds (walked : List (String × String)) (texts : List String) : Bool :=
            walked.length == texts.length &&
              (walked.zip texts).all fun ((input, _), text) => regionHolds input text
          saw
              (holds first ["Typed.", "Region."] && regionHolds edited "Region. more" &&
                regionHolds again.1 "Typed." &&
                regionHolds draft.1 "Region. more" &&
                regionHolds resend.1 "Typed." &&
                holds afterSend ["Typed.", "Region."] &&
                holds toDraft ["Typed.", ""] &&
                orders == #[.prompt "Region.", .prompt "Typed.", .prompt "Typed."])
              s!"first {first}; edited {edited}; again {again}; draft {draft}; resend {resend}; after send {afterSend}; to draft {toDraft}; orders {repr orders}" },
    { name :=
        "two sessions keep separate histories: a prompt sent in one does not appear in the other's"
      run :=
        withConversation context packages Fake.conversation fun session _ _ => do
          unless ← started session do
            return false
          unless ← sentFromRegion session "One." do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.startName do
            return false
          let empty ← walkedInput session "P"
          unless ← sentFromRegion session "Two." do
            return false
          let two ← [0, 1].mapM fun _ => walkedInput session "P"
          unless ← stopped session do
            return false
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          let one ← [0, 1].mapM fun _ => walkedInput session "P"
          unless ← stopped session do
            return false
          let refused (walked : String × String) : Bool :=
            says walked.2 s!"{Acp.Conversation.previousPromptName}: no earlier prompt"
          let pair (walked : List (String × String)) (text : String) : Bool :=
            match walked with
            | [shown, last] => regionHolds shown.1 text && regionHolds last.1 text && refused last
            | _ => false
          saw (refused empty && regionHolds empty.1 "" && pair two "Two." && pair one "One.")
              s!"empty {empty}; two {two}; one {one}" }]

/-- The frame the autoscroll checks size the stage to, in pixels: forty of
the recorder's cells across and twelve rows down, so the conversation's
view shows a few rows and its transcript has more. -/
def autoscrollFrame : Nat × Nat :=
  (320, 192)

/-- The focused view's scroll, as `test-probe-scroll` says it. -/
def scrollOf (session : Session) : IO String := do
  session.ask [.run scrollProbe]
  session.echo

/-- The rows `test-probe-scroll` said the view shows, in `echo`. -/
def rowsIn (echo : String) : Nat :=
  (numberAfter echo "rows ").getD 0

/-- The top row and column `test-probe-scroll` said, in `echo`. -/
def topIn (echo : String) : String :=
  match echo.splitOn "top " with
  | _ :: rest :: _ => (rest.splitOn ",").headD ""
  | _ => ""

/-- The cursor's row `test-probe-scroll` said, in `echo`. -/
def scrollCursorIn (echo : String) : Option Nat :=
  numberAfter echo "cursor "

/-- Whether `test-probe-scroll` said, in `echo`, that the transcript's last
row is shown. -/
def endShown (echo : String) : Bool :=
  says echo "end shown true"

/-- The stage's frame resized to `autoscrollFrame`, and the host stepped to
rest. -/
def sized (session : Session) : IO Unit := do
  session.resize autoscrollFrame.1 autoscrollFrame.2
  discard <| session.handled
  session.step

/-- `rows` lines `<word><i>`, each ended by a line feed. -/
def manyLines (word : String) (rows : Nat) : String :=
  String.join ((List.range rows).map fun row => s!"{word}{row}\n")

/-- A session started with `Fake.burst 0` on a sized frame (`sized`) and
prompted, its first message batch, a message of `rows` lines then `tail`,
applied: whether each step was handled. -/
def sizedStarted (session : Session) (fake : Fake) (rows : Nat) (tail : String := "") : IO Bool :=
  do
  unless ← started session do
    return false
  sized session
  unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
    return false
  batched session fake [.event (.chunk (some "msg-1") (manyLines "m" rows ++ tail))]
  return true

/-- Whether `echo`, what `test-probe-scroll` said, shows a view of at least
three rows whose text has more rows than it shows: one the checks can see
scroll in. -/
def scrolls (echo : String) (lines : Array String) : Bool :=
  3 ≤ rowsIn echo && rowsIn echo < lines.size

/-- The checks that the conversation view follows new output from the input
region and the transcript's last line, and keeps its place elsewhere
(agent-chat-interface phase 9's criteria), on a sized frame. -/
def autoscrollChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "criterion 1: a view whose cursor is in the input region shows the transcript's newest output after a batch adds rows past the view"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 2 do
            return false
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          let before ← scrollOf session
          batched session fake [.event (.chunk (some "msg-1") (manyLines "n" 12))]
          let after ← scrollOf session
          let input ← inputOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw (scrolls after lines && endShown after && says input "head 0,")
              s!"before {before}; after {after}; input {input}; lines {lines}" },
    { name :=
        "criterion 1: a view whose cursor is in the input region, its prompt the view's first row, shows the transcript's newest output after a chunk"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 12 do
            return false
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          unless ← exStepped session s!"{scrollTo} marker" do
            return false
          let before ← scrollOf session
          let lines ← conversationLines session
          batched session fake [.event (.chunk (some "msg-1") "more")]
          let after ← scrollOf session
          let input ← inputOf session
          unless ← stopped session do
            return false
          -- The marker's row is the transcript's row count.
          let markerTop := s!"{lines.size}:0"
          saw
              (topIn before == markerTop && !endShown before && endShown after &&
                topIn after != markerTop &&
                says input "head 0,")
              s!"before {before}; after {after}; input {input}; lines {lines}" },
    { name :=
        "criterion 1: a view whose cursor is on the marker's last byte, the marker the view's first row, shows the transcript's newest output after a batch adds rows past the view, its cursor still on that byte"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 12 do
            return false
          unless ← exStepped session s!"{cursorToRow} marker" do
            return false
          unless ← exStepped session s!"{scrollTo} marker" do
            return false
          let before ← scrollOf session
          let lines ← conversationLines session
          batched session fake [.event (.chunk (some "msg-1") (manyLines "n" 12))]
          let after ← scrollOf session
          let onMarker ← inputOf session
          let later ← conversationLines session
          unless ← stopped session do
            return false
          -- The marker's row is the transcript's row count.
          let markerTop := s!"{lines.size}:0"
          saw
              (topIn before == markerTop && !endShown before && scrolls after later &&
                endShown after &&
                says onMarker "head before 1,")
              s!"before {before}; after {after}; on marker {onMarker}; lines {lines}; later {later}" },
    { name :=
        "criterion 2: a view whose cursor is on the transcript's last line shows the newest output after two rows are added"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 12 "x" do
            return false
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let before ← scrollOf session
          batched session fake
              [.event (.chunk (some "msg-1") "x\n"), .event (.chunk (some "msg-1") "x\n")]
          let after ← scrollOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (scrolls after lines && endShown after &&
                scrollCursorIn after == some (lines.size - 1) &&
                scrollCursorIn before == some (lines.size - 3))
              s!"before {before}; after {after}; lines {lines}" },
    { name :=
        "criterion 2: a view whose cursor is on the transcript's last line, that line the view's last row, shows the newest output after a chunk wraps it over more rows"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 12 "x" do
            return false
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          let shown ← scrollOf session
          let lines ← conversationLines session
          -- The last line as the view's last row: the view's rows less one
          -- above it.
          unless ← exStepped session s!"{scrollTo} {lines.size - rowsIn shown}" do
            return false
          let before ← scrollOf session
          let wide := String.ofList (List.replicate (autoscrollFrame.1 / 8 * 3) 'w')
          batched session fake [.event (.chunk (some "msg-1") wide)]
          let after ← scrollOf session
          let later ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (scrolls before lines && endShown before && endShown after &&
                scrollCursorIn before == some (lines.size - 1) &&
                scrollCursorIn after == some (lines.size - 1) &&
                later.size == lines.size)
              s!"shown {shown}; before {before}; after {after}; lines {lines}; later {later}" },
    { name :=
        "criterion 3 and 4: a view whose cursor is elsewhere in the transcript keeps its cursor row and scroll position across a chunk and a whole write, and follows the next output once back in the input region or on the last line"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← sizedStarted session fake 24 do
            return false
          let lines ← conversationLines session
          -- Near the message's end, so the view scrolls into it, then two
          -- rows up, so the cursor is at neither edge.
          unless ← exStepped session s!"{cursorToRow} {lines.size - 3}" do
            return false
          unless ← exStepped session s!"{cursorToRow} {lines.size - 5}" do
            return false
          let before ← scrollOf session
          batched session fake [.event (.chunk (some "msg-1") "more")]
          let chunked ← scrollOf session
          session.ask [.run dropShownName]
          batched session fake [.event (.chunk (some "msg-1") " again")]
          let whole ← scrollOf session
          -- Criterion 4: back in the input region, then on the last line.
          unless ← exStepped session s!"{cursorToRow} input" do
            return false
          batched session fake [.event (.chunk (some "msg-1") ("\n" ++ manyLines "n" 12))]
          let inRegion ← scrollOf session
          let input ← inputOf session
          unless ← exStepped session s!"{cursorToRow} end" do
            return false
          batched session fake [.event (.chunk (some "msg-1") (manyLines "p" 3))]
          let atEnd ← scrollOf session
          let later ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (scrolls before lines && topIn before != "0:0" &&
                scrollCursorIn before == some (lines.size - 5) &&
                topIn chunked == topIn before &&
                scrollCursorIn chunked == scrollCursorIn before &&
                topIn whole == topIn before &&
                scrollCursorIn whole == scrollCursorIn before &&
                endShown inRegion &&
                says input "head 0," &&
                endShown atEnd &&
                scrollCursorIn atEnd == some (later.size - 1))
              s!"before {before}; chunked {chunked}; whole {whole}; in region {inRegion}; input {input}; at end {atEnd}; lines {lines}; later {later}" },
    { name :=
        "agent-start puts the conversation view's cursor at the start of the input region, and the first reply is followed"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          unless ← started session do
            return false
          sized session
          let input ← inputOf session
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          batched session fake [.event (.chunk (some "msg-1") (manyLines "m" 24))]
          let after ← scrollOf session
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw (says input "head 0," && scrolls after lines && endShown after)
              s!"input {input}; after {after}; lines {lines}" }]

/-- The name of the check's command that asks, with `AgentsApi.start`, for a
session of the default agent in `root` whose first prompt is `promptText`. -/
def startRequestName : String :=
  "test-start-request"

/-- The name of the check's command that says the sessions
`AgentsApi.sessionsWithItem` finds for the reference it is given:
`sessions: [<id> <label>, …]`. -/
def itemSessionsName : String :=
  "test-item-sessions"

/-- The item a check's start request names. -/
def startedItem : SessionItem :=
  { reference := "rdm:task/example", label := "Example task" }

/-- A package of the check's own that registers `startRequestName`, which
asks for `request`: a package asking for a session as any consumer of
`agents-api` does; and `itemSessionsName`, an ex command that takes the
reference as its text, which finds sessions as one does. -/
def starterPackage (request : Start := { root, prompt := some promptText }) : Package :=
  { name := "test-starter"
    setup := do
      commandWith startRequestName fun call => discard <| AgentsApi.start call.target request
      commandWith itemSessionsName fun call => do
          let reference :=
            match call.arguments with
            | .str text :: _ => text.trimAscii.toString
            | _ => ""
          let found ← AgentsApi.sessionsWithItem reference
          let said :=
            found.toList.map fun record => s!"{record.id} {(record.item.map (·.label)).getD "?"}"
          message s!"sessions: {said}"
      exCommand itemSessionsName itemSessionsName (takes := .text) }

/-- An agent whose prompt gives a chunk and leaves its turn in flight, with
no permission request, so the agent works on it. -/
def workingAgent : Fake.Script :=
  { Fake.cancellable with onPrompt := fun _ _ => [.event Contract.chunk] }

/-- What acp's `agent-start` needs beside acp's packages on the start
contract's stage, which holds `files-api`'s fake and the attach stand-in
itself: `buffers-api`'s fake, whose closing hook acp registers at; then
`packages`, their services dropped, as a stepped stage's package services
are its fakes. -/
def startImplementation (packages : Array Package) : Array Package :=
  #[BuffersApiTest.fake] ++ packages.map fun package => { package with services := #[] }

/-- The checks of a start request (agents-for-packages phase 2): the start
contract (`AgentsApiTest/Linked/StartContract.lean`) on acp's `agent-start`,
and acp's own: the first prompt shown and sent through `agent-prompt`'s
path once the session opened. -/
def acpStartChecks (context : HostContext) (packages : Array Package) : List Check :=
  (AgentsApiTest.Linked.startContractChecks context (startImplementation packages)).map
      (fun check => { name := check.name, run := check.run }) ++
    [{  name :=
          "a start request's first prompt is shown after the opening, labelled with turn 1 by the reply, recorded in the agent table, and a second prompt is refused while that turn is in flight"
        run :=
          withConversation context packages workingAgent (extra := #[starterPackage])
            fun session fake _ => do
            session.ask [.reload]
            session.ask [.open opened]
            session.step
            -- The start request's command runs, but no fake steps: the
            -- session job waits in the fake scheduler, so the session has
            -- not opened, and its first prompt must not be shown yet.
            session.ask [.run startRequestName]
            unless ← session.handled do
              return false
            let early ← conversationLines session
            session.step
            let lines ← conversationLines session
            let probed ← probe session
            session.ask [.run tableName]
            let table ← session.echo
            let second ← echoAfter session s!"{Acp.Conversation.promptName} again"
            let orders ← ordersOf fake
            unless ← stopped session do
              return false
            let shown (lines : Array String) := lines.contains s!"> {promptText}"
            let after := early.any (·.startsWith "-- starting ") && !shown early && shown lines
            saw
                (after && says probed "turn (some 1)" && says table "working" &&
                  says second "agent-prompt: a turn is in flight" &&
                  orders == #[.prompt promptText])
                s!"early {early}; lines {lines}; probe {probed}; table {table}; second {second}; orders {repr orders}" },
      { name :=
          "a start request naming a session's item shows its label in the conversation's header, after the title's row, and in the session's row of agent-list"
        run :=
          withConversation context packages workingAgent (extra :=
            #[starterPackage { root, prompt := some promptText, item := some startedItem }])
            fun session _ _ => do
            session.ask [.reload]
            session.ask [.open opened]
            session.step
            session.ask [.run startRequestName]
            session.step
            let lines ← conversationLines session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let rows ← bufferLines session "agents · "
            unless ← stopped session do
              return false
            saw
                (lines[1]? == some "title: (untitled)" && lines[2]? == some "item: Example task" &&
                  rows.any fun row => says row " · Example task claude-code example ")
                s!"lines {lines}; rows {rows}" }]

/-- The reply the selection checks' first chunk sends: a fenced rust block
and a paragraph after it, the paragraph the transcript's last line. -/
def codeReply : String :=
  "```rust\nfn main() {\n    let x = 1;\n}\n```\n\nSome prose."

/-- The focused view's selection, as `test-probe-selection` says it. -/
def selectionOf (session : Session) : IO String := do
  session.ask [.run selectionProbe]
  session.echo

/-- A session started with `Fake.burst 0` and prompted, its first message
batch `codeReply`: the transcript's lines then, if each step was handled. -/
def codeStarted (session : Session) (fake : Fake) : IO (Option (Array String)) := do
  unless ← burstStarted session fake [.event (.chunk (some "msg-1") codeReply)] do
    return none
  return some (← conversationLines session)

/-- The checks that a write keeps each view's selection (the task
agent-conversation-visual-selection, the streaming case): what `v` and a
motion leave, set with `test-select`, and what a yank of it would take,
read with `test-probe-selection`, are unchanged across a chunk spliced
into the message and across a whole write, but for an anchor in the input
region's draft, which moves with the draft. -/
def selectionChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a selection from a code block's row into the next, kept, keeps both ends and the text between them across a chunk spliced into the message and across a whole write"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          let some lines ← codeStarted session fake | return false
          let some row := rowWhere lines (· == "    let x = 1;") | return false
          let anchor := startIn lines row "let"
          let head := bytesOf (lines.extract 0 (row + 1))
          unless ← exStepped session s!"{selectName} {anchor} {head}" do
            return false
          let before ← selectionOf session
          batched session fake [.event (.chunk (some "msg-1") " More.")]
          let spliced ← selectionOf session
          let shown ← echoAfter session s!"{shownProbe} 1"
          session.ask [.run dropShownName]
          batched session fake [.event (.chunk (some "msg-1") " Again.")]
          let whole ← selectionOf session
          unless ← stopped session do
            return false
          saw
              (says before s!"selection: {anchor}-{head} [let x = 1; | }]" && spliced == before &&
                says shown "header false" &&
                whole == before)
              s!"lines {lines}; before {before}; spliced {spliced}; shown {shown}; whole {whole}" },
    { name :=
        "a selection whose head is on the transcript's last line is kept, not followed: its ends and its text are unchanged across a chunk"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          let some lines ← codeStarted session fake | return false
          let last := lines.size - 1
          let anchor := bytesOf (lines.extract 0 (last - 1))
          let head := bytesOf (lines.extract 0 last) + 3
          unless ← exStepped session s!"{selectName} {anchor} {head}" do
            return false
          let before ← selectionOf session
          batched session fake [.event (.chunk (some "msg-1") " More.")]
          let after ← selectionOf session
          unless ← stopped session do
            return false
          saw
              (lines[last]? == some "Some prose." &&
                says before s!"selection: {anchor}-{head} [ | Some]" &&
                after == before)
              s!"lines {lines}; before {before}; after {after}" },
    { name :=
        "a selection from a draft in the input region up to a code block's row, kept, keeps its head's row and column and its anchor in the draft, moved by the bytes written above it, across a chunk spliced into the message and across a whole write"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          let some lines ← codeStarted session fake | return false
          let some row := rowWhere lines (· == "    let x = 1;") | return false
          unless ← typedInput session "draft" do
            return false
          let marker := Acp.Conversation.Input.marker.text
          -- The region starts after the transcript and the marker, on the
          -- marker's row; the anchor is on the draft's `a`, as `v` there and
          -- `k` up to the code row would leave it.
          let region := bytesOf lines + marker.utf8ByteSize
          let anchor := region + 2
          let head := startIn lines row "let"
          unless ← exStepped session s!"{selectName} {anchor} {head}" do
            return false
          let before ← selectionOf session
          batched session fake [.event (.chunk (some "msg-1") " More.")]
          let spliced ← selectionOf session
          let shown ← echoAfter session s!"{shownProbe} 1"
          session.ask [.run dropShownName]
          batched session fake [.event (.chunk (some "msg-1") " Again.")]
          let whole ← selectionOf session
          let input ← inputOf session
          unless ← stopped session do
            return false
          let covered (prose : String) := s!"[let x = 1; | } | ``` |  | {prose} | {marker}dra]"
          saw
              (says before s!"selection: {anchor}-{head} {covered "Some prose."}" &&
                says spliced s!"selection: {anchor + 6}-{head} {covered "Some prose. More."}" &&
                says shown "header false" &&
                says whole
                  s!"selection: {anchor + 13}-{head} {covered "Some prose. More. Again."}" &&
                regionHolds input "draft")
              s!"lines {lines}; before {before}; spliced {spliced}; shown {shown}; whole {whole}; input {input}" },
    { name := "a cursor on a kept row keeps its column, not only its row, across a chunk"
      run :=
        withConversation context packages (Fake.burst 0) fun session fake _ => do
          let some lines ← codeStarted session fake | return false
          let some row := rowWhere lines (· == "    let x = 1;") | return false
          let cursor := bytesOf (lines.extract 0 row) + 4
          unless ← exStepped session s!"{selectName} {cursor} {cursor}" do
            return false
          let before ← headOf session
          batched session fake [.event (.chunk (some "msg-1") " More.")]
          let after ← headOf session
          unless ← stopped session do
            return false
          saw (before == some cursor && after == some cursor)
              s!"lines {lines}; before {before}; after {after}" }]

/-- The echo area's text after `test-probe-prompt-text`. -/
def promptTextOf (session : Session) : IO String := do
  session.ask [.run promptTextProbe]
  session.echo

/-- Puts the cursor on agent `id`'s row of the focused agents list. -/
def onAgent (session : Session) (id : Nat) : IO Bool :=
  exStepped session s!"{cursorToAgent} {id}"

/-- The row of a working agent 1 in the list, as `workingAndIdle` leaves it. -/
def workingRow (name : String) : String :=
  listRow 1 name "now" "1 in flight (Run the tests)"

/-- The checks of the agents list's keys (agent-launcher-and-list phase 4,
the module docs). -/
def listKeyChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name := "phase 4's criterion 1, visit: o and RET on agent 2's row show conversation 2"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 2 do
            return false
          pressLocal session "o"
          let byO ← echoAfter session shownProbe
          unless ← exStepped session Acp.Conversation.listName do
            return false
          unless ← onAgent session 2 do
            return false
          pressRole session Role.activate
          let byReturn ← echoAfter session shownProbe
          saw (says byO "shown: conversation 2" && says byReturn "shown: conversation 2")
              s!"o {byO}; RET {byReturn}" },
    { name :=
        "phase 4's criterion 1, next and previous: from the header n lands on agent 1's row, then past the Idle group's row on agent 2's, says so at the end and stays; p goes back; with Idle folded n skips its rows"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          -- Rows: the header's three, `Working`, agent 1, `Idle`, agent 2.
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          pressLocal session "n"
          let first ← cursorOf session
          pressLocal session "n"
          let second ← cursorOf session
          pressLocal session "n"
          let atEnd ← session.echo
          let stayed ← cursorOf session
          pressLocal session "p"
          let back ← cursorOf session
          pressLocal session "p"
          let atStart ← session.echo
          let stayedFirst ← cursorOf session
          unless ← exStepped session s!"{cursorToRow} 5" do
            return false
          pressRole session Role.toggle
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          pressLocal session "n"
          pressLocal session "n"
          let folded ← session.echo
          let foldedAt ← cursorOf session
          saw
              (says first "cursor: 4" && says second "cursor: 6" &&
                says atEnd "agent-list-next: no next session" &&
                says stayed "cursor: 6" &&
                says back "cursor: 4" &&
                says atStart "agent-list-previous: no previous session" &&
                says stayedFirst "cursor: 4" &&
                says folded "agent-list-next: no next session" &&
                says foldedAt "cursor: 4")
              s!"first {first}; second {second}; end {atEnd} {stayed}; back {back}; start {atStart} {stayedFirst}; folded {folded} {foldedAt}" },
    { name :=
        "phase 4's criterion 1, answer: a on a waiting row asks Answer 1 with the request's options, and the option given is sent to that session"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          unless ← startedWith session "ask" do
            return false
          settledAfter session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          unless ← onAgent session 1 do
            return false
          pressLocal session "a"
          let asked ← promptTextOf session
          unless ← acceptAnswer session "allow-once" do
            return false
          settledAfter session
          let orders ← ordersOf fake
          let table ← tableText session
          saw
              (says asked "prompt-text: Answer 1 (allow-once, allow-session, reject): []" &&
                orders == #[.prompt "ask", .answer 1 "allow-once"] &&
                !says table "|waiting|")
              s!"asked {asked}; orders {repr orders}; table {table}" },
    { name :=
        "phase 4's criterion 2: a on a row with no pending permission says so in the echo area, leaves the session's record as it was and sends no answer"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← workingAndIdle session do
            return false
          let before ← tableText session
          unless ← onAgent session 2 do
            return false
          pressLocal session "a"
          let said ← session.echo
          let prompt ← promptTextOf session
          let after ← tableText session
          let answers := (← ordersOf fake).filter (· matches .answer ..)
          saw
              (says said "agent-list-answer: claude-code 2 has no pending permission" &&
                says prompt "prompt-text: none" &&
                after == before &&
                answers.isEmpty)
              s!"said {said}; prompt {prompt}; before {before}; after {after}; answers {repr answers}" },
    { name :=
        "phase 4's criterion 1, stop: k on the working row stops its session, its record ending session stopped; k again says it is not running"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 1 do
            return false
          pressLocal session "k"
          let table ← tableText session
          unless ← onAgent session 1 do
            return false
          pressLocal session "k"
          let again ← session.echo
          saw
              (table.startsWith "1|sess-0001|claude-code 1|" &&
                says ((table.splitOn " ; ").headD "") "|session stopped" &&
                says again "agent-list-stop: claude-code 1 is not running")
              s!"table {table}; again {again}" },
    { name :=
        "phase 4's criterion 1, rename: r asks Rename 1 prefilled with the name; the new name answered renames the row; the prefilled name accepted pins it; an empty answer gives the derived name back"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 1 do
            return false
          pressLocal session "r"
          let asked ← promptTextOf session
          unless ← answerOver session "Fix flake" do
            return false
          let renamed ← listLines session
          let renamedFacts ← factsText session
          unless ← onAgent session 1 do
            return false
          pressLocal session "r"
          let prefilled ← promptTextOf session
          unless ← answerOver session "" do
            return false
          let derived ← listLines session
          let derivedFacts ← factsText session
          unless ← onAgent session 1 do
            return false
          pressLocal session "r"
          unless ← acceptAnswer session "" do
            return false
          let pinned ← factsText session
          saw
              (says asked "prompt-text: Rename 1: [claude-code 1]" &&
                renamed[4]? == some (workingRow "Fix flake") &&
                says renamedFacts "1|Fix flake|Fix flake|" &&
                says prefilled "prompt-text: Rename 1: [Fix flake]" &&
                derived[4]? == some (workingRow "claude-code 1") &&
                says derivedFacts "1|claude-code 1|-|" &&
                says pinned "1|claude-code 1|claude-code 1|")
              s!"asked {asked}; renamed {renamed} {renamedFacts}; prefilled {prefilled}; derived {derived} {derivedFacts}; pinned {pinned}" },
    { name :=
        "phase 4's criterion 1, typed answer: agent-list-answer allow-once on a waiting row sends that option to its session's pending request with no prompt"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          unless ← startedWith session "ask" do
            return false
          settledAfter session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          unless ← onAgent session 1 do
            return false
          unless ← exStepped session s!"{Acp.Conversation.listAnswerName} allow-once" do
            return false
          let prompt ← promptTextOf session
          settledAfter session
          let orders ← ordersOf fake
          saw
              (says prompt "prompt-text: none" &&
                orders == #[.prompt "ask", .answer 1 "allow-once"])
              s!"prompt {prompt}; orders {repr orders}" },
    { name :=
        "phase 4's criterion 1, typed rename: agent-list-rename with a name renames the row and its record with no prompt"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 1 do
            return false
          unless ← exStepped session s!"{Acp.Conversation.listRenameName} Fix flake" do
            return false
          let prompt ← promptTextOf session
          let renamed ← listLines session
          let renamedFacts ← factsText session
          saw
              (says prompt "prompt-text: none" && renamed[4]? == some (workingRow "Fix flake") &&
                says renamedFacts "1|Fix flake|Fix flake|")
              s!"prompt {prompt}; renamed {renamed} {renamedFacts}" },
    { name :=
        "phase 4's criterion 3: x on a running session is refused with a message, the row and the record unchanged; once k stopped it, x hides its row and its count goes"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          let rows ← listLines session
          let facts ← factsText session
          unless ← onAgent session 1 do
            return false
          pressLocal session "x"
          let refused ← session.echo
          let keptRows ← listLines session
          let keptFacts ← factsText session
          unless ← onAgent session 2 do
            return false
          pressLocal session "k"
          let stopped ← listLines session
          unless ← onAgent session 2 do
            return false
          pressLocal session "x"
          let archived ← listLines session
          let archivedFacts ← factsText session
          saw
              (says refused "agent-list-archive: claude-code 1 is running; stop it first (k)" &&
                keptRows == rows &&
                keptFacts == facts &&
                stopped[1]? == some "0 waiting · 1 working · 1 idle" &&
                (stopped.any (·.startsWith "  2 ")) &&
                archived ==
                  #["agents · example", "0 waiting · 1 working · 0 idle", "", "Working",
                    workingRow "claude-code 1"] &&
                says archivedFacts "2|claude-code 2|-|archived true")
              s!"refused {refused}; rows {rows}; kept {keptRows}; facts {facts} {keptFacts}; stopped {stopped}; archived {archived} {archivedFacts}" },
    { name :=
        "phase 4's criterion 4: agent-list-all shows an archived session under the trailing Archived group, the header ending · all, x refusing it as archived already; agent-list hides it again"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 2 do
            return false
          pressLocal session "k"
          unless ← onAgent session 2 do
            return false
          pressLocal session "x"
          unless ← exStepped session Acp.Conversation.listAllName do
            return false
          let all ← listLines session
          unless ← onAgent session 2 do
            return false
          pressLocal session "x"
          let again ← session.echo
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let hidden ← listLines session
          saw
              (all.extract 0 5 ==
                  #["agents · example · all", "0 waiting · 1 working · 0 idle", "", "Working",
                    workingRow "claude-code 1"] &&
                all[5]? == some "Archived" &&
                (all[6]?.any (·.startsWith "  2 claude-code 2 claude-code example ")) &&
                all.size == 7 &&
                says again "agent-list-archive: claude-code 2 is archived already" &&
                hidden.size == 5 &&
                hidden[0]? == some "agents · example")
              s!"all {all}; again {again}; hidden {hidden}" },
    { name :=
        "phase 4's criterion 1, narrow: / asks with an empty prompt; code 2 leaves agent 2's row alone, the header saying the narrowing; / again is prefilled with it, and answered empty brings every row back"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          let rows ← listLines session
          pressLocal session "/"
          let asked ← promptTextOf session
          unless ← acceptAnswer session "code 2" do
            return false
          let narrowed ← listLines session
          pressLocal session "/"
          let prefilled ← promptTextOf session
          unless ← answerOver session "" do
            return false
          let cleared ← listLines session
          saw
              (says asked "prompt-text: Narrow to names containing: []" &&
                narrowed ==
                  #["agents · example · names with \"code 2\"", "0 waiting · 0 working · 1 idle",
                    "", "Idle", listRow 2 "claude-code 2" "-" ""] &&
                says prefilled "prompt-text: Narrow to names containing: [code 2]" &&
                cleared == rows)
              s!"asked {asked}; narrowed {narrowed}; prefilled {prefilled}; cleared {cleared}; rows {rows}" },
    { name := "phase 4's criterion 1, new: N in the list opens the transient agent-new"
      run :=
        withMenu context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← onAgent session 1 do
            return false
          pressLocal session "N"
          let opened ← transientOf session
          saw (says opened s!"transient: {Acp.Launcher.name}") s!"opened {opened}" },
    { name :=
        "phase 4's criterion 1, refresh: with the list shown and an activity 30 s later, the row still reads now at 119 s from the last tick, and after g it reads 1m; the refresh role reads the clock again too"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← workingAndIdle session do
            return false
          -- Shown at 50 ms, the list's clock ticking a minute later; each
          -- advance stops at a tick, so the tick reads its own time.
          advanced session 30000
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          session.step
          advanced session 30000
          advanced session 59000
          let before ← listLines session
          pressLocal session "g"
          let refreshed ← listLines session
          -- `g` restarted the clock, its next tick a minute on. Past the
          -- stall timeout from the activity, the row is written again with
          -- the time `g` read, then refreshed by the role.
          advanced session 40000
          let stale ← listLines session
          pressRole session Role.refresh
          let byRole ← listLines session
          saw
              (before[4]? == some (workingRow "claude-code 1") &&
                refreshed[4]? ==
                  some (listRow 1 "claude-code 1" "1m" "1 in flight (Run the tests)") &&
                stale[4]? == some (listRow 1 "claude-code 1" "1m" "activity unknown") &&
                byRole[4]? == some (listRow 1 "claude-code 1" "2m" "activity unknown"))
              s!"before {before}; refreshed {refreshed}; stale {stale}; role {byRole}" },
    { name :=
        "the list's commands that act on a session say there is no agent on a group's row, and those that act on the list say they are not in one elsewhere"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          unless ← exStepped session s!"{cursorToRow} 3" do
            return false
          pressLocal session "k"
          let onGroup ← session.echo
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          let elsewhere ← echoAfter session Acp.Conversation.listNextName
          saw
              (says onGroup "agent-list-stop: no agent on this line" &&
                says elsewhere "agent-list-next: not in an agents list")
              s!"group {onGroup}; elsewhere {elsewhere}" }]

/-- The checks of a conversation through the stepped host, over `packages`,
the packages the root hands in (`Acp.packages`). -/
def conversationChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{    name :=
          "AC1: a scripted session's prompt shows its reply, its tool calls and their final diffs in the conversation buffer, over agents-api's fake"
        run :=
          withConversation context packages Fake.conversation fun session fake _ => do
            unless ← started session do
              return false
            unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
              return false
            session.clock.advance Acp.Conversation.batchPause
            session.step
            let lines ← conversationLines session
            let readOnly ← probe session
            let thread ← onThread fake
            let replayed ← replays fake
            unless ← stopped session do
              return false
            saw
                (lines ==
                    #["claude-code in /work/example", "title: Example title",
                      "mode: Ask (mode-ask)", "usage: 1200 of 200000, 0.01 USD", "",
                      "-- starting claude-code in /work/example", "> Read notes.txt.", "Done.",
                      "[-] edit: Edit notes.txt (completed) /work/example/notes.txt",
                      "  /work/example/notes.txt", "      alpha", "    - beta", "    + gamma",
                      "-- turn 1: end_turn"] &&
                  (lines.filter (· == "    - beta")).size == 1 &&
                  (readOnly.splitOn "read-only true").length > 1 &&
                  thread &&
                  replayed)
                s!"lines {lines}; probe {readOnly}; thread {thread}; replayed {replayed}" },
      { name :=
          "AC2: a session started with the default registration sends no setMode, its child gets no CLAUDE_CONFIG_DIR, and the buffer shows the reported mode"
        run :=
          withConversation context packages Fake.conversation fun session fake fakes => do
            unless ← started session do
              return false
            let before ← conversationLines session
            unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
              return false
            session.clock.advance Acp.Conversation.batchPause
            session.step
            let after ← conversationLines session
            let requests := (← fake.log).map (·.1)
            let allowed :=
              requests.all fun request =>
                match request with
                | .open .. => true
                | .next _ => true
                | .send _ (.prompt _) => true
                | _ => false
            let commands :=
              (← fakes.services.processes.started).filterMap fun (_, request) =>
                match request with
                | .start command _ => some command
                | _ => none
            unless ← stopped session do
              return false
            let command := commands[0]?
            saw
                (allowed && requests.any (· matches .send _ (.prompt _)) && commands.size == 1 &&
                  command == some (Acp.claudeCode.command root) &&
                  (command.map (·.program)) == some "claude-agent-acp" &&
                  (command.map (·.arguments.isEmpty)) == some true &&
                  (command.map (·.environment)) ==
                    some { clear := false, set := #[], unset := #[] } &&
                  before[2]? == some "mode: Auto (mode-auto)" &&
                  after[2]? == some "mode: Ask (mode-ask)")
                s!"requests {repr requests}; commands {repr commands}; before {before}; after {after}" },
      { name :=
          "AC3: a thousand events queued between two turns are handled in one turn and publish one scene, into a parked next and across the pause"
        run :=
          withConversation context packages (Fake.burst 0) fun session fake fakes => do
            unless ← started session do
              return false
            unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
              return false
            -- The baseline: what two reads of the count cost by themselves.
            let first ← publishedCount session
            let second ← publishedCount session
            let cost := second - first
            -- The burst, in ten pieces, into the session job's parked next.
            for _ in [0:10] do
              fake.agentSends 1 (chunks 100)
            discard <| stepFakes fakes
            let queuedOne ← fakes.memory.size
            let drained := ((← fake.session?).map (·.queue.isEmpty)) == some true
            discard <| session.handled
            let afterOne ← publishedCount session
            let oneRow :=
              (← conversationLines session).contains (String.ofList (List.replicate 1000 'x'))
            -- A second burst while the job sleeps its pause: nothing reaches the
            -- editor before the clock moves. The scene read above cost scenes
            -- of its own, so the count is read again first.
            let baseTwo ← publishedCount session
            for _ in [0:10] do
              fake.agentSends 1 (chunks 100)
            let movedAsleep ← stepFakes fakes
            let queuedAsleep ← fakes.memory.size
            session.clock.advance Acp.Conversation.batchPause
            discard <| stepFakes fakes
            let queuedTwo ← fakes.memory.size
            discard <| session.handled
            let afterTwo ← publishedCount session
            let twoRow :=
              (← conversationLines session).contains (String.ofList (List.replicate 2000 'x'))
            unless ← stopped session do
              return false
            saw
                (queuedOne == 1 && drained && afterOne - second == cost + 1 && oneRow &&
                  !movedAsleep &&
                  queuedAsleep == 0 &&
                  queuedTwo == 1 &&
                  afterTwo - baseTwo == cost + 1 &&
                  twoRow)
                s!"cost {cost}; queued {queuedOne}, drained {drained}, after one {afterOne} from {second}, one row {oneRow}; asleep moved {movedAsleep} queued {queuedAsleep}; queued two {queuedTwo}, after two {afterTwo} from {baseTwo}; two row {twoRow}" }] ++
    ([true, false].map fun answerFirst =>
      { name :=
          s!"AC4: a cancel ends the turn cancelled with no permission request pending: {if answerFirst then "answer then cancel" else "cancel then answer"}"
        run :=
          withConversation context packages Fake.cancellable fun session fake _ => do
            unless ← started session do
              return false
            unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
              return false
            let parkedFirst := ((← fake.session?).map (·.protocol.parked)) == some [(1, some 1)]
            -- The forced interleaving: both lines are typed and their
            -- commands run before any fake steps, so both jobs wait in the
            -- fake scheduler in the order chosen, and the scheduler runs
            -- the older first.
            let answer := s!"{Acp.Conversation.answerName} 1 {Contract.allow}"
            let cancel := Acp.Conversation.cancelName
            for line in if answerFirst then [answer, cancel] else [cancel, answer] do
              sendEx session line
            unless ← session.handled do
              return false
            session.step
            session.clock.advance Acp.Conversation.batchPause
            session.step
            let orders ← ordersOf fake
            let sentOrder :=
              orders.filter fun order => order matches .answer .. || order matches .cancel
            let model ← fake.session?
            let trace ← fake.trace
            let replayed ← replays fake
            let lines ← conversationLines session
            let probed ← probe session
            unless ← exStepped session s!"{Acp.Conversation.promptName} again" do
              return false
            let later := (← ordersOf fake).contains (.prompt "again")
            let laterLines ← conversationLines session
            unless ← stopped session do
              return false
            let expectedOrder : Array Order :=
              if answerFirst then #[.answer 1 Contract.allow, .cancel]
              else #[.cancel, .answer 1 Contract.allow]
            let rows :=
              if answerFirst then
                lines.contains "? permission 1: Edit notes.txt [Allow, Reject] (answered Allow)" &&
                  lines.contains
                    "? permission 2: Edit notes.txt again [Allow, Reject] (withdrawn)" &&
                  trace.contains (.answer 1)
              else
                lines.contains "? permission 1: Edit notes.txt [Allow, Reject] (withdrawn)" &&
                  lines.contains "-- agent-answer: refused: the ticket 1 is not parked" &&
                  !trace.contains (.answer 1)
            saw
                (parkedFirst && sentOrder == expectedOrder &&
                  (model.map (·.protocol.parked)) == some [] &&
                  (model.map (·.protocol.outstanding)) == some [] &&
                  replayed &&
                  (probed.splitOn "pending [], turn none").length > 1 &&
                  lines.contains "-- turn 1: cancelled" &&
                  rows &&
                  later &&
                  laterLines.contains "> again")
                s!"parked first {parkedFirst}; orders {repr sentOrder}; model {repr (model.map (·.protocol))}; probe {probed}; lines {lines}; later {later}" }) ++
    refusalChecks context packages ++ settingsChecks context packages ++
    setOptionChecks context packages ++ settingsMenuChecks context packages ++
    [closingCheck context packages] ++ incrementalChecks context packages ++
    renderedChecks context packages ++ toolCallChecks context packages ++
    navigationChecks context packages ++ followChecks context packages ++
    inputChecks context packages ++ historyChecks context packages ++
    autoscrollChecks context packages ++ selectionChecks context packages ++
    acpStartChecks context packages ++ listKeyChecks context packages

end AcpTest.Linked
