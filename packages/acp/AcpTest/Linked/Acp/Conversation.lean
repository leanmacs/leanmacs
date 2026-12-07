import Acp.ClaudeCode
import Acp.Conversation
import AcpTest.Check
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Projects
import AcpTest.Linked.Support.Stage
import AgentsApiTest.Fake
import AgentsApiTest.Linked.StartContract
import BuffersApiTest.Fake
import Editor.Process.Model
import Editor.Test.Linked.Host
import Editor.Test.Minibuffer
import ReplApiTest.OpenFake
import TransientApiTest.Fake

/-!
# Linked tests: `Acp/Conversation.lean`

A session and its conversation, a mirror of the chat's REPL buffer
(repl-mode phase 6; the stage's REPL is `repl-api`'s open fake, which
draws nothing, so its rows are read from the mirror with
`test-probe-mirror`), through the headless host stepped on the check's
thread (`Editor.Test.Linked.Stage.stepped`), its service
`agents-api`'s fake (`AgentsApiTest.Fake`, handed the stage as a package's
own fake) and the agent's child the stage's process fake, paused for ever:
so every job's code, every request and every completion runs on a step of
the check's, and the clock moves only when the check advances it. The
stage, its packages and the helpers the checks type and read with are
`AcpTest/Linked/Support/Stage.lean`'s. Each AC check opens
`/work/example/lakefile.lean`, starts a session with `agent-start`, and
types `agent-prompt Read notes.txt.` on the kit's ex line.

- **AC1**: the reply, the tool call and its final diff are in the
  conversation, the call's content from the first batch, and the buffer is
  the one REPL buffer `agent-start` asked the REPL to open, of
  claude-code's backend, tagged with the session's record
  (`test-probe-open-fake`).
- **AC2**: the default registration sends no `setMode`, starts its child
  with no environment of the editor's, and the buffer shows the mode the
  session reports.
- **AC4**: an answer and a cancel, forced in both orders, end the turn
  `cancelled` with no permission request pending.
- **The commands' refusals** (`refusalChecks`): `agent-start` on a buffer
  with no workspace, at a root no workspace of the project is at, in a
  workspace where commands cannot run, and with no `claude-code`
  registered; a prompt while
  another is on its way or a turn is in flight is handed to `repl-send`,
  which queues it, so it is not refused; `agent-answer` with malformed
  words, a ticket not pending, an option the request did not offer, and a
  ticket answered already. Each is said in the echo area, and the fake is
  handed no open, prompt or answer for it. `agent-prompt` before the REPL
  session's open is linked is not refused: it is handed to `repl-send`,
  which queues it, and goes out once the session opens.
- **Closing the buffer** (`closingCheck`): `buffers-api`'s fake's close
  of the chat's REPL buffer stops its session through the backend's stop,
  which kills the agent's child and leaves the fake holding no request,
  and drops the mirror from the store.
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
- **Retired with the old buffer** (repl-mode phase 6, its D16): the
  checks of the old conversation buffer's own drawing and keys, its writes
  item by item, its Markdown, its tool calls, moving around it, following
  its references and links, its input region, its prompt history, its
  autoscroll and a selection across a write, are gone: since the chat is a
  REPL buffer nothing reaches that buffer (`AcpTest.oldBufferUnreachedChecks`).
  The REPL's own checks pin its buffer's drawing, input, history, scroll
  and selection; acp's drawing of an item, its spans and folds,
  `AcpTest.replRenderChecks`; the chat's keys over those folds, with
  their refusals (`agent-follow-call` off a call, at a relative path and
  naming no file, the code keys at either end and off a block) and the
  reveal of a folded block, `AcpTest.chatKeyChecks`.
- **A start request** (`acpStartChecks`, agents-for-packages phase 2):
  `agents-api`'s start contract (`AgentsApiTest/Linked/StartContract.lean`)
  on acp's `agent-start`, on the contract's own stage handed
  `buffers-api`'s fake and acp's packages (`startImplementation`); and,
  from a package of the check's own that asks with `AgentsApi.start`
  (`starterPackage`), the first prompt shown after the opening, labelled
  with turn 1 by the reply, the agent table's record working, and a typed
  `agent-prompt` queued while that turn is in flight, not refused, the one
  prompt the only order sent. A start request naming a session's item (phase 3) shows
  its label in the conversation's header, in the row after the title's,
  and in the session's row of `agent-list`. With no REPL in the set
  (repl-mode phase 6's review), a typed `agent-start` and a package's start
  each say under `agent-start` the open's refusal, `repl-open: no such
  command`, and keep no record, no mirror and no session.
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
- **Reaching any session from anywhere** (`switchChecks`,
  agent-launcher-and-list phase 5), over `Fake.table` in two projects
  (`withTwoProjects`, `twoProjectSessions`,
  `AcpTest/Linked/Support/Projects.lean`): waiting 1 and idle 2 in
  `/work/example`, then, a minute later, waiting 3 and working 4 in
  `/work/other`, ordered 1, 3, 4, 2. `agent-switch` from a file offers the
  four in that order, each annotated with its group, project and age
  (`test-probe-annotated`, criterion 1); choosing the second candidate
  with the kit minibuffer's next and accept keys visits session 3's REPL
  buffer in the asking window, with no new open, and `agent-switch 9`
  says there is no such session (criterion 2); in session 1's buffer `}`
  visits 3, 4 and 2 in the same window, says there is no next session at
  the end, `{` goes back to 4, and `agent-next-session` from a file says it
  is not in a conversation (criterion 4); once 3's permission is answered,
  so 3 is finished, `}` from 1 visits 3, which the visit marks seen, then
  4 and 2, and `{` walks back 4, 3 and 1 (the review's run of steps); `w`
  goes from 1 to 3 and back,
  `agent-next-waiting` from a file visits 1, and once 3's permission is
  answered `w` says no other session is waiting (criterion 6); and the
  focused view's status line, as the host prints it from the registered
  segments in the core's default listing (`focusedStatus`), counts `1
  waiting` in 1's buffer and `2 waiting` in 2's and 4's, then none in 1's
  and `1 waiting` in 2's once 3 is answered, and none in a file's
  (criterion 5).

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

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
    { name :=
        "agent-prompt before the REPL session's open is linked is handed to repl-send, not refused, and the prompt goes out once the session opens"
      run :=
        withConversation context packages Fake.conversation fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          -- agent-start's command runs, but no fake steps: the open fake's
          -- session job waits in the fake scheduler, so the backend's start
          -- has not posted its open and the mirror is not linked.
          sendEx session Acp.Conversation.startName
          unless ← session.handled do
            return false
          sendEx session s!"{Acp.Conversation.promptName} {promptText}"
          unless ← session.handled do
            return false
          let early ← session.echo
          let earlyOrders ← ordersOf fake
          session.step
          let orders ← ordersOf fake
          let lines ← conversationLines session
          unless ← stopped session do
            return false
          saw
              (!says early "agent-prompt: " && earlyOrders.isEmpty &&
                orders == #[.prompt promptText] &&
                lines.contains s!"> {promptText}")
              s!"early {early}; orders {repr orders}; lines {lines}" },
    { name :=
        "agent-prompt while a prompt is on its way and while a turn is in flight is handed to repl-send and queued, never refused, and one prompt is sent"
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
              (!says onItsWay "agent-prompt: " && !says inFlight "agent-prompt: " &&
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

/-- The check of closing a chat's REPL buffer (the module docs of
`Acp/Conversation.lean`): through `buffers-api`'s fake's close, which runs
the hook `BuffersApi.Closing`, the open fake stops the buffer's session
through acp's backend, the agent's child is killed, the fake left holding
no request, and acp's closing hook drops the mirror from the store and
records the session stopped, `buffer closed`, in the agent table. -/
def closingCheck (context : HostContext) (packages : Array Package) : Check :=
  { name :=
      "closing a chat's REPL buffer stops its session, kills its child, drops the conversation and records it stopped, buffer closed"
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
        let table ← tableText session
        saw
            (says openBefore "store: [1]" && waitingBefore && killedBefore.isEmpty && quiescent &&
              killed == #[agentChild.command] &&
              says store "store: []" &&
              table.endsWith "|buffer closed")
            s!"store before {openBefore}; waiting before {waitingBefore}; killed before {repr killedBefore}; quiescent {quiescent}; killed {repr killed}; store {store}; table {table}" }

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

/-- Whether the focused buffer's text revision is still `revision` and the
extents record of conversation 1 still says `shown`: nothing was written. -/
def unchanged (session : Session) (revision : Nat) (shown : String) : IO Bool := do
  let now ← revisionOf session
  let record ← echoAfter session s!"{shownProbe} 1"
  return now == revision && record == shown

/-- The byte the focused view's cursor's head is at, as `test-probe-head`
says it. -/
def headOf (session : Session) : IO (Option Nat) := do
  session.ask [.run headProbe]
  return numberAfter (← session.echo) "head: "

/-- One step of a walk: the keys `press` pressed, then where the cursor's
head is and what the echo area says. -/
def walked (session : Session) (press : IO Unit) : IO (Option Nat × String) := do
  press
  let echo ← session.echo
  return (← headOf session, echo)

/-- The focused buffer's input region, as `test-probe-input` says it. -/
def inputOf (session : Session) : IO String := do
  session.ask [.run inputProbe]
  session.echo

/-- The frame the autoscroll checks size the stage to, in pixels: forty of
the recorder's cells across and twelve rows down, so the conversation's
view shows a few rows and its transcript has more. -/
def autoscrollFrame : Nat × Nat :=
  (320, 192)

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
  #[BuffersApiTest.fake] ++ packages.map (fun package => { package with services := #[] }) ++
    #[ReplApiTest.OpenFake.package]

/-- The checks of a start request (agents-for-packages phase 2): the start
contract (`AgentsApiTest/Linked/StartContract.lean`) on acp's `agent-start`,
and acp's own: the first prompt shown and sent through `agent-prompt`'s
path once the session opened. -/
def acpStartChecks (context : HostContext) (packages : Array Package) : List Check :=
  (AgentsApiTest.Linked.startContractChecks context (startImplementation packages)).map
      (fun check => { name := check.name, run := check.run }) ++
    [{  name :=
          "phase 6 review: with no REPL in the set, a typed agent-start and a package's start each say under agent-start that repl-open has no such command, and keep no record, no mirror and no session"
        run :=
          withConversation context packages Fake.conversation (extra := #[starterPackage]) (repl :=
            #[]) fun session fake fakes => do
            session.ask [.reload]
            session.ask [.open opened]
            session.step
            let typed ← echoAfter session Acp.Conversation.startName
            session.ask [.run startRequestName]
            session.step
            let asked ← session.echo
            let store ← storeProbe session
            let table ← tableText session
            let requests := (← fake.log).map (·.1)
            let commands ← startedCommands fakes
            let said := s!"{Acp.Conversation.startName}: {ReplApi.OpenRefusal.noRepl.describe}"
            saw
                (says typed said && says asked said && says store "store: []" && table.isEmpty &&
                  requests.isEmpty &&
                  commands.isEmpty)
                s!"typed {typed}; asked {asked}; store {store}; table {table}; requests {repr requests}; commands {repr commands}" },
      { name :=
          "a start request's first prompt is shown after the opening, labelled with turn 1 by the reply, recorded in the agent table, and a second prompt while that turn is in flight is queued, not sent and not refused"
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
                  !says second "agent-prompt: " &&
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

/-- The echo area's text after `test-probe-shown`, of the focused
buffer. -/
def shownNow (session : Session) : IO String := do
  session.ask [.run shownProbe]
  session.echo

/-- The echo area's text after `test-probe-annotated`. -/
def annotatedOf (session : Session) : IO String := do
  session.ask [.run annotatedProbe]
  session.echo

/-- The status line the host prints for the focused view in a scene it is
asked for now: the fields of the mode line the host resolves over the
registered segments in the core's default listing, as the window draws
them; empty when there is no focused view. -/
def focusedStatus (session : Session) : IO String := do
  let lines ← session.sceneLines
  let some scene := lines[0]? | return ""
  let focused := String.ofList (((scene.splitOn "focused ").getD 1 "").toList.takeWhile (· != ','))
  return (lines.find? fun line =>
          line.startsWith s!"status {focused}:" || line.startsWith s!"status {focused} ").getD
      ""

/-- Whether the status line `status` shows the field `<count> waiting`
of the segment `agent-waiting` in `mode-line.secondary`. -/
def showsWaiting (status : String) (count : Nat) : Bool :=
  says status s!"mode-line.secondary {s!"{count} waiting".quote}"

/-- Whether the status line `status` shows no count of waiting sessions. -/
def showsNoWaiting (status : String) : Bool :=
  !says status " waiting\""

/-- How many views the scene shows now. -/
def viewCount (session : Session) : IO Nat := do
  return ((← session.sceneLines).filter (·.startsWith "view ")).size

/-- Shows conversation `number`'s buffer in the focused view and steps to
rest. -/
def showingConversation (session : Session) (number : Nat) : IO Bool :=
  exStepped session s!"{showConversation} {number}"

/-- The checks of reaching any session from anywhere (agent-launcher-and-list
phase 5, the module docs), each over `twoProjectSessions`: sessions 1
(waiting) and 2 (idle) in `/work/example`, 3 (waiting) and 4 (working) in
`/work/other`, ordered 1, 3, 4, 2. -/
def switchChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 5's criterion 1: agent-switch offers every project's sessions in the list's order, waiting first, each annotated with its attention, its project and its age"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.switchName do
            return false
          let offered ← annotatedOf session
          saw
              (says offered
                "candidates: Switch to agent:  [1 claude-code 1 (Waiting · example · 1m), 3 claude-code 3 (Waiting · other · now), 4 claude-code 4 (Working · other · now), 2 claude-code 2 (Idle · example · -)]")
              offered },
    { name :=
        "phase 5's criterion 2: choosing a candidate of agent-switch visits that session's REPL buffer in the asking window, of the other project, with no new open; agent-switch with an id no session has says so"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          let views ← viewCount session
          session.ask [.run openFakeProbe]
          let opens ← session.echo
          unless ← exStepped session Acp.Conversation.switchName do
            return false
          -- The candidates are 1, 3, 4 and 2: the second is 3.
          pressRole session Role.nextItem
          pressRole session Role.nextItem
          for key in acceptKeys do
            session.press key
          discard <| session.handled
          session.step
          let shown ← shownNow session
          let after ← viewCount session
          session.ask [.run openFakeProbe]
          let opensAfter ← session.echo
          let none_ ← echoAfter session s!"{Acp.Conversation.switchName} 9"
          saw
              (says shown "shown: conversation 3, its REPL buffer" && after == views &&
                opensAfter == opens &&
                says none_ "agent-switch: no session 9")
              s!"shown {shown}; views {views} {after}; opens {opens} / {opensAfter}; none {none_}" },
    { name :=
        "phase 5's criterion 4: in a conversation } and { visit the next and previous session in the list's order, in the same window; at the end } says there is no next session; outside a conversation agent-next-session says so"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          unless ← showingConversation session 1 do
            return false
          let views ← viewCount session
          let mut visited := #[]
          for _ in [0:3] do
            pressLocal session "}"
            visited := visited.push (← shownNow session)
          pressLocal session "}"
          let atEnd ← session.echo
          let stayed ← shownNow session
          pressLocal session "{"
          let back ← shownNow session
          let after ← viewCount session
          session.ask [.open opened]
          session.step
          let outside ← echoAfter session Acp.Conversation.nextSessionName
          saw
              (visited.size == 3 && says (visited[0]?.getD "") "shown: conversation 3," &&
                says (visited[1]?.getD "") "shown: conversation 4," &&
                says (visited[2]?.getD "") "shown: conversation 2," &&
                says atEnd "agent-next-session: no next session" &&
                says stayed "shown: conversation 2," &&
                says back "shown: conversation 4," &&
                after == views &&
                says outside "agent-next-session: not in an agent conversation")
              s!"visited {visited}; end {atEnd} {stayed}; back {back}; views {views} {after}; outside {outside}" },
    { name :=
        "phase 5 review: } steps through a finished session, which its visit marks seen, on to every session after it, 3, 4 and 2, then says there is no next one; { walks back 4, 3 and 1"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          -- Answering 3's permission ends its turn: 3 is finished, unread,
          -- and the order is 1, 3, 4, 2.
          unless ← showingConversation session 3 do
            return false
          unless ← exStepped session s!"{Acp.Conversation.answerName} 1 allow-once" do
            return false
          settledAfter session
          unless ← showingConversation session 1 do
            return false
          let mut forward := #[]
          for _ in [0:3] do
            pressLocal session "}"
            forward := forward.push (← shownNow session)
          pressLocal session "}"
          let atEnd ← session.echo
          let mut back := #[]
          for _ in [0:3] do
            pressLocal session "{"
            back := back.push (← shownNow session)
          let shown (all : Array String) (index number : Nat) :=
            says (all[index]?.getD "") s!"shown: conversation {number},"
          saw
              (forward.size == 3 && shown forward 0 3 && shown forward 1 4 && shown forward 2 2 &&
                says atEnd "agent-next-session: no next session" &&
                back.size == 3 &&
                shown back 0 4 &&
                shown back 1 3 &&
                shown back 2 1)
              s!"forward {forward}; end {atEnd}; back {back}" },
    { name :=
        "phase 5's criterion 6: w visits the first other waiting session in the list's order, from 1 to 3 and back; agent-next-waiting from a file visits 1; with no other session waiting w says so and stays"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          unless ← showingConversation session 1 do
            return false
          pressLocal session "w"
          let fromFirst ← shownNow session
          pressLocal session "w"
          let fromThird ← shownNow session
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.nextWaitingName do
            return false
          let fromFile ← shownNow session
          unless ← showingConversation session 3 do
            return false
          unless ← exStepped session s!"{Acp.Conversation.answerName} 1 allow-once" do
            return false
          settledAfter session
          unless ← showingConversation session 1 do
            return false
          pressLocal session "w"
          let none_ ← session.echo
          let stayed ← shownNow session
          saw
              (says fromFirst "shown: conversation 3," && says fromThird "shown: conversation 1," &&
                says fromFile "shown: conversation 1," &&
                says none_ "agent-next-waiting: no other session is waiting" &&
                says stayed "shown: conversation 1,")
              s!"first {fromFirst}; third {fromThird}; file {fromFile}; none {none_}; stayed {stayed}" },
    { name :=
        "phase 5's criterion 5: a conversation's status line counts the other waiting sessions of every project, through the registered segment agent-waiting in the default listing; once 3 is answered the count drops; a file's status line counts nothing"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          let mut before := #[]
          for number in [1, 2, 4] do
            unless ← showingConversation session number do
              return false
            before := before.push (← focusedStatus session)
          unless ← showingConversation session 3 do
            return false
          unless ← exStepped session s!"{Acp.Conversation.answerName} 1 allow-once" do
            return false
          settledAfter session
          let mut after := #[]
          for number in [1, 2] do
            unless ← showingConversation session number do
              return false
            after := after.push (← focusedStatus session)
          session.ask [.open opened]
          session.step
          let file ← focusedStatus session
          saw
              (showsWaiting (before[0]?.getD "") 1 && showsWaiting (before[1]?.getD "") 2 &&
                showsWaiting (before[2]?.getD "") 2 &&
                showsNoWaiting (after[0]?.getD "waiting\"") &&
                showsWaiting (after[1]?.getD "") 1 &&
                showsNoWaiting file &&
                says file "mode-line.buffer")
              s!"before {before}; after {after}; file {file}" }]

/-- How many scenes the host has published, as `published` prints it. -/
def publishedCount (session : Session) : IO Nat := do
  let before := (← session.output.get).size
  session.send .published
  discard <| session.handled
  let printed := (← session.output.get).extract before
  return ((printed.findSome? fun line => (line.dropPrefix? "published ").map (·.toString)).bind
          String.toNat?).getD
      0

/-- The checks of a conversation through the stepped host, over `packages`,
the packages the root hands in (`Acp.packages`). -/
def conversationChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{    name :=
          "AC1: a scripted session's prompt shows its reply, its tool calls and their final diffs in its conversation, its buffer the REPL's, opened by one request of claude-code's backend tagged with its record, over agents-api's fake"
        run :=
          withConversation context packages Fake.conversation fun session fake _ => do
            unless ← started session do
              return false
            unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
              return false
            session.clock.advance Acp.Conversation.batchPause
            session.step
            let lines ← conversationLines session
            session.ask [.run openFakeProbe]
            let opened ← session.echo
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
                  says opened
                    s!"requests [claude-code {root} none (some (1 claude-code)) (some (*agent: claude-code example@example*)) none true agent-start]" &&
                  thread &&
                  replayed)
                s!"lines {lines}; open fake {opened}; thread {thread}; replayed {replayed}" },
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
                s!"requests {repr requests}; commands {repr commands}; before {before}; after {after}" }] ++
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
    [closingCheck context packages] ++ acpStartChecks context packages ++
    listKeyChecks context packages ++ switchChecks context packages

end AcpTest.Linked
