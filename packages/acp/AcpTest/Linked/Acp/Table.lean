import AcpTest.Linked.Acp.Conversation
import AcpTest.Linked.Acp.Permissions
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Projects
import AcpTest.Linked.Support.Restart

/-!
# Linked tests: `Acp/Table.lean`, the agents list and resume

The agent table, the stall watchdog, the agents list and resume, through
the headless host stepped on the check's thread over `agents-api`'s fake
(`AcpTest/Linked/Support/Stage.lean`), the agent `Fake.table`, whose
prompts' texts say what they give, or `Fake.resumable`, whose store holds
`sess-0001`'s history. A record is read through the check's `test-table`
(`recordLine`), and the list from the scene, with the readers this module
shares with the list's key checks (`AcpTest/Linked/Support/List.lean`).
Time moves only by the check's own advances of the stage's fake clock;
every wait is a step to rest.

- **AC2**: a working agent silent past `AgentRecord.stallTimeout` is of
  unknown activity, and not one millisecond before; a batch makes it known
  again; a batch before the deadline moves it to that batch's timeout; an
  agent not working never stalls, nor does one whose prompt the agent
  refused (`Fake.table`'s `refuse`), which is idle with no watchdog armed.
- **AC3**: a project's agents list orders its sessions by attention, each
  saying what it has in flight, and a visit reorders it.
- **AC4**: after a restart over the journal's recording fake
  (`AcpTest/Linked/Support/Restart.lean`), the table's records are read
  back from the project's store, every session's identity and workspace,
  and nothing is resumed; an agent started then is minted an id past the
  kept records', so none is overwritten. A session started by a request
  naming an item (agents-for-packages phase 3) keeps it across the
  restart: the list shows its label, and `AgentsApi.sessionsWithItem`
  finds it by its reference alone.
- **AC6 (agent-launcher-and-list phase 2)**: a session renamed and, once
  stopped, archived through `Acp.Table.change` (the check's `test-rename`
  and `test-archive`, as the list's commands will) keeps its name and
  stays archived across a restart (`test-facts`), absent from the list;
  archiving it while it ran changed nothing.
- **AC5**: a session from before a restart is resumed by `session/load`
  when it is first visited, with its history shown; a second visit loads
  nothing, and the resumed session is live: working while its new
  process's turn 1 is in flight, though turn 1 ended before the restart,
  and stalled at the stall timeout. A session resumed into a new buffer
  ends with an empty editable input region after its marker, as a started
  one does (agent-chat-interface phase 7's criterion 1, on resume), the
  view's cursor at the region's start (phase 9, `agent-start`'s placement
  on resume). A session started on an item shows the item's label in its
  header once resumed. A resumed session prompted again, whose agent reuses
  the replayed reply's message id, shows the new reply once, after its
  prompt, and the replayed one unchanged (repl-mode phase 5's AC7, the
  turn-scoped message id).
- **Agent-launcher-and-list phase 3**: the list's rows sit under their
  attention's group row, each with its age and what it wants; an archived
  session has no row and no count until a visit unarchives it (criterion
  5, in the AC6 check); a group's row folds and unfolds its rows with the
  fold toggle, the text unchanged, and stays folded across a table change
  (criterion 3); `agent-visit` on a group's row finds no agent; and an age
  moves with the list's clock (`Acp.Table.listTick`).
- **Agent-launcher-and-list phase 4** (`filterChecks`): a list narrowed
  with `agent-list-narrow` keeps its narrowing across a table change,
  `agent-list-refresh` and `agent-list` run again, and across
  `agent-list-all` and `agent-list`, which switch whether archived
  sessions show; closing it drops its filter from the filter store
  (`test-store`), and opened again it is not narrowed. The keys
  themselves are checked beside the commands
  (`AcpTest/Linked/Acp/Conversation.lean`, `listKeyChecks`).
- **Agent-launcher-and-list phase 5** (`everyListChecks`), over
  `twoProjectSessions` (`AcpTest/Linked/Support/Projects.lean`):
  `agent-list!` shows `*agents: every project*`, both projects' sessions
  under `Waiting`, `Working` and `Idle`, each grouped by project in the
  editor's order (criterion 3); `agent-list` with no prefix from the other
  project's file still lists that project alone; `o` on the other
  project's row of the every-project list visits its session; the list
  buffer's life: a second `agent-list!` while it is open makes no other
  list buffer, closing it drops it from the list store, and `agent-list!`
  then makes a fresh `*agents: every project*` with the same rows; and
  answering session 3's permission from the open list (`a`) moves row 3
  from `Waiting` to `Finished, unread`, the list written again over every
  project (`ListScope.every`).
- **Agent-launcher-and-list phase 6** (`previewChecks`), each from one
  window, the list's (the check's `test-close-others`), read with the
  check's `test-probe-windows` (`windowsIn`): with `agent-list-preview`
  on, `n` and a plain cursor move show the row's REPL buffer in a second
  window, the focus kept in the list, the next row's in that same window
  (criterion 1); a finished, unread session previewed stays under
  `Finished, unread`, its record unchanged, and is idle once `o` visits it
  (criterion 2); after a restart, preview is off until `v` turns it on,
  which shows the row's record in `*agent preview*`, and
  `agent-list-preview` turns it off, leaving the windows and that buffer as
  they were (criterion 3); a session not open is previewed read-only from
  its record, nothing sent to its agent (`requestsBeyondNext`) and nothing
  asked of the REPL (`test-probe-open-fake`), and `o` then resumes it by
  the one `session/load` (criterion 4); the every-project list
  previews another project's session as a project's list does; and under
  a config's display rule that sends the preview's buffer to a window it
  focuses (`focusingRule`), the focus goes back to the list. Closing:
  a list whose preview is on is dropped from the preview store
  (`test-store`, `previewsOf`); closing `*agent preview*` while it shows a
  record forgets what the preview showed, so the list's next scene writes
  the record into a fresh `*agent preview*` in the same window, and
  closing it with the preview off leaves no buffer held.
- **Supporting**: a load the agent refuses is recorded and tried again by
  the next visit; a resume the REPL refuses (a set with no REPL) is said
  under `agent-visit` and keeps no mirror, the record left as it was; closing a list buffer drops it; `agent-list` refuses a
  buffer with no workspace; a stop with a request pending leaves the record
  not waiting; `agent-visit` on the row of a session a view lists with an
  extra cell visits that session, after its conversation was rewritten
  incrementally.

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- The requests the fake was handed, but each `next`. -/
def requestsBeyondNext (fake : Fake) : IO (Array Request) := do
  return (← fake.log).filterMap fun (request, _, _) =>
      match request with
      | .next _ => none
      | other => some other

/-- The checks of the stall watchdog (AC2). -/
def stallChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC2: a silent working agent's activity is unknown once the fake clock passes the stall timeout, and not one millisecond before; its attention stays working; a batch makes it known again"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "work" do
            return false
          let first ← tableText session
          advanced session (AgentRecord.stallTimeout - 1)
          let before ← tableText session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let beforeRows ← listLines session
          advanced session 1
          let stalled ← tableText session
          let stalledRows ← listLines session
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          session.step
          let known ← tableText session
          let knownRows ← listLines session
          saw
              (first == workingLine "Run the tests" && before == first &&
                beforeRows[4]? ==
                  some (listRow 1 "claude-code 1" "1m" "1 in flight (Run the tests)") &&
                stalled == workingLine "unknown" &&
                stalledRows[4]? == some (listRow 1 "claude-code 1" "1m" "activity unknown") &&
                known == first &&
                knownRows[4]? ==
                  some (listRow 1 "claude-code 1" "now" "1 in flight (Run the tests)"))
              s!"first {first}; before {before} {beforeRows}; stalled {stalled} {stalledRows}; known {known} {knownRows}" },
    { name :=
        "AC2: a batch heard before the deadline moves the stall to that batch's timeout: not unknown at the first deadline, nor one millisecond before the second, and unknown at it"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "work" do
            return false
          advanced session (AgentRecord.stallTimeout - 1)
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          session.step
          advanced session 1
          let atFirst ← tableText session
          advanced session (AgentRecord.stallTimeout - 2)
          let underSecond ← tableText session
          advanced session 1
          let atSecond ← tableText session
          saw
              (atFirst == workingLine "Run the tests" && underSecond == atFirst &&
                atSecond == workingLine "unknown")
              s!"at first {atFirst}; under second {underSecond}; at second {atSecond}" },
    { name := "AC2: an agent whose turn has ended never stalls, however far the clock moves"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "done" do
            return false
          advanced session Acp.Conversation.batchPause
          advanced session (10 * AgentRecord.stallTimeout)
          let line ← tableText session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let rows ← listLines session
          saw
              (line == "1|sess-0001|Example title|claude-code|/work/example|finished|nothing|-" &&
                rows[3]? == some "Finished, unread" &&
                rows[4]? == some (listRow 1 "Example title" "20m" doneLine))
              s!"{line}; {rows}" },
    { name :=
        "an agent whose prompt the agent refused is idle, with no stall watchdog armed, and its activity is not unknown once the fake clock passes the stall timeout"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "refuse" do
            return false
          let refused ← tableText session
          let store ← storeProbe session
          let lines ← conversationLines session
          advanced session AgentRecord.stallTimeout
          let later ← tableText session
          let orders ← ordersOf fake
          let idle := "1|sess-0001|claude-code 1|claude-code|/work/example|idle|nothing|-"
          saw
              (lines.contains s!"-- refused: {Fake.promptRefusal}" &&
                orders == #[.prompt "refuse"] &&
                refused == idle &&
                says store "armed []" &&
                later == idle)
              s!"lines {lines}; orders {repr orders}; refused {refused}; store {store}; later {later}" }]

/-- The check of the agents list's order (AC3). -/
def orderChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC3: a project's agents list orders its sessions by attention, waiting, finished and unread, working and idle, each saying what it has in flight; a visit marks one seen and reorders it; the list is read-only, and neither it nor the visit sends the agent anything"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          for text in ["work", "ask", "bg", ""] do
            unless ← startedWith session text do
              return false
          settledAfter session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let rows ← listLines session
          session.ask [.run readOnlyProbe]
          let readOnly ← session.echo
          unless ← exStepped session s!"{cursorToAgent} 3" do
            return false
          unless ← exStepped session Acp.Conversation.visitName do
            return false
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let after ← listLines session
          let requests ← requestsBeyondNext fake
          let header (idle : Nat) :=
            #["agents · example", s!"1 waiting · 1 working · {idle} idle", ""]
          let b := listRow 2 "claude-code 2" "now" "? Edit notes.txt"
          let c := listRow 3 "claude-code 3" "now" bgLine
          let a := listRow 1 "claude-code 1" "now" "1 in flight (Run the tests)"
          -- Agent 4 was never prompted, so it has no last activity.
          let d := listRow 4 "claude-code 4" "-" ""
          let seen := listRow 3 "claude-code 3" "now" ""
          saw
              (rows ==
                  header 1 ++ #["Waiting", b, "Finished, unread", c, "Working", a, "Idle", d] &&
                after == header 2 ++ #["Waiting", b, "Working", a, "Idle", seen, d] &&
                says readOnly "read-only true" &&
                requests.size == 7 &&
                (requests.filter (· matches .open ..)).size == 4 &&
                (requests.filter (· matches .send _ (.prompt _))).size == 3)
              s!"rows {rows}; after {after}; read-only {readOnly}; requests {repr requests}" }]

/-- Host 1 of a restart: restores nothing, opens the lakefile, starts a
session and prompts it `done`, which ends its turn with the title
`Example title`, and, with `second`, starts a second session left idle;
then writes the session index. -/
def beforeRestart (context : HostContext) (packages : Array Package) (model : IO.Ref FileModel)
    (second : Bool) : IO Bool :=
  withStateHost context packages Fake.table model fun session _ _ => do
    session.send (.restore none)
    session.step
    session.ask [.reload]
    session.ask [.open opened]
    session.step
    unless ← startedWith session "done" do
      return false
    settledAfter session
    if second then
      unless ← startedWith session "" do
        return false
    stepIndexed session

/-- Host 1 of a restart whose session a start request asked for, naming
`startedItem`: restores nothing, opens the lakefile, asks for a session
prompted `done` (whose turn ends with the title `Example title`), and writes
the session index. -/
def beforeItemRestart (context : HostContext) (packages : Array Package)
    (model : IO.Ref FileModel) : IO Bool :=
  withStateHost context packages Fake.table model (extra :=
    #[starterPackage { root, prompt := some "done", item := some startedItem }]) fun session _ _ =>
    do
    session.send (.restore none)
    session.step
    session.ask [.reload]
    session.ask [.open opened]
    session.step
    session.ask [.run startRequestName]
    session.step
    settledAfter session
    stepIndexed session

/-- Host 1 of a restart whose session the user renamed and archived:
restores nothing, opens the lakefile, starts a session prompted `done`
(whose turn ends with the title `Example title`), renames it `Renamed
session`, tries to archive it while it runs, stops it, archives it, and
writes the session index. `running` is set to what `test-facts` said after
the archive tried while the session ran. -/
def beforeRenamedRestart (context : HostContext) (packages : Array Package)
    (model : IO.Ref FileModel) (running : IO.Ref String) : IO Bool :=
  withStateHost context packages Fake.table model fun session _ _ => do
    session.send (.restore none)
    session.step
    session.ask [.reload]
    session.ask [.open opened]
    session.step
    unless ← startedWith session "done" do
      return false
    settledAfter session
    unless ← exStepped session s!"{renameName} 1 Renamed session" do
      return false
    unless ← exStepped session s!"{archiveName} 1" do
      return false
    running.set (← factsText session)
    unless ← stopped session do
      return false
    unless ← exStepped session s!"{archiveName} 1" do
      return false
    stepIndexed session

/-- Host 2 of a restart: restores the index, steps to rest and opens the
lakefile. -/
def restored (session : Session) : IO Unit := do
  session.send (.restore none)
  session.step
  session.ask [.open opened]
  session.step

/-- Agent 1 as kept across the restart. -/
def keptFirst : String :=
  "1|sess-0001|Example title|claude-code|/work/example|finished|nothing|the editor restarted"

/-- The checks of the table across a restart (AC4). -/
def restartChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC4: after a restart over the journal's recording fake, the table's records are read back from the project's store with every session's identity and workspace, listed not running, and nothing is resumed"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model true do
          return false
        withStateHost context packages Fake.table model fun session fake fakes => do
            restored session
            let table ← tableText session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let rows ← listLines session
            let log ← fake.log
            let started ← startedCommands fakes
            saw
                (table ==
                    " ; ".intercalate
                      [keptFirst,
                        "2|sess-0002|claude-code 2|claude-code|/work/example|idle|nothing|the editor restarted"] &&
                  rows ==
                    #["agents · example", "0 waiting · 0 working · 1 idle", "", "Finished, unread",
                      listRow 1 "Example title" "-" doneLine, "Idle",
                      listRow 2 "claude-code 2" "-" "ended: the editor restarted"] &&
                  log.isEmpty &&
                  started.isEmpty)
                s!"table {table}; rows {rows}; log {log.size}; started {started.size}" },
    { name :=
        "an agent started after a restart is minted an id past every kept record's, so the kept record stays as it was kept, and its conversation takes that number"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.table model fun session _ _ => do
            restored session
            unless ← startedWith session "" do
              return false
            let table ← tableText session
            let store ← storeProbe session
            -- The second host's fake numbers its sessions afresh, so the
            -- new session is its `sess-0001` too.
            saw
                (table ==
                    " ; ".intercalate
                      [keptFirst,
                        "2|sess-0001|claude-code 2|claude-code|/work/example|idle|nothing|-"] &&
                  says store "store: [2]")
                s!"table {table}; store {store}" },
    { name :=
        "a session started on an item keeps it across a restart: the list shows its label, and the sessions of its reference, and of no other, are found"
      run := do
        let model ← IO.mkRef files
        unless ← beforeItemRestart context packages model do
          return false
        withStateHost context packages Fake.table model (extra := #[starterPackage])
            fun session _ _ => do
            restored session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let rows ← listLines session
            let found ← echoAfter session s!"{itemSessionsName} {startedItem.reference}"
            let other ← echoAfter session s!"{itemSessionsName} rdm:task/other"
            saw
                (rows.contains (listRow 1 "Example title · Example task" "-" doneLine) &&
                  says found "sessions: [1 Example task]" &&
                  says other "sessions: []")
                s!"rows {rows}; found {found}; other {other}" },
    { name :=
        "AC6 (agent-launcher-and-list phase 2): a renamed session is not archived while it runs, and once stopped and archived keeps its name and stays archived after a restart, the title the agent set not replacing the name; archived, it has no row and no count in agent-list (phase 3's criterion 5), and once a visit unarchives it, it has both"
      run := do
        let model ← IO.mkRef files
        let running ← IO.mkRef ""
        unless ← beforeRenamedRestart context packages model running do
          return false
        let running ← running.get
        withStateHost context packages Fake.table model fun session _ _ => do
            restored session
            let facts ← factsText session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let rows ← listLines session
            -- A visit resumes it, which unarchives it; the fake refuses the
            -- load, so it ends again, idle, and is listed.
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let unarchived ← listLines session
            saw
                (says running "facts: 1|Renamed session|Renamed session|archived false" &&
                  says facts "facts: 1|Renamed session|Renamed session|archived true" &&
                  rows == #["agents · example", "no sessions"] &&
                  unarchived[1]? == some "0 waiting · 0 working · 1 idle" &&
                  (unarchived[4]?.any (·.startsWith "  1 Renamed session claude-code example -")))
                s!"running {running}; facts {facts}; rows {rows}; unarchived {unarchived}" }]

/-- The conversation's lines of the resumed session: its note and its
replayed history, in order. -/
def resumedLines : Array String :=
  #["-- resuming claude-code session sess-0001 in /work/example", "> Read notes.txt.", "Done.",
    "[-] edit: Edit notes.txt (completed) /work/example/notes.txt", "  /work/example/notes.txt",
    "      alpha", "    - beta", "    + gamma"]

/-- The checks of resume (AC5) and its refusal. -/
def resumeChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "a session started on an item, resumed after a restart, shows the item's label in its header after its title's row"
      run := do
        let model ← IO.mkRef files
        unless ← beforeItemRestart context packages model do
          return false
        withStateHost context packages Fake.resumable model fun session _ _ => do
            restored session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let lines ← conversationLines session
            saw (lines[1]? == some "title: Example title" && lines[2]? == some "item: Example task")
                s!"lines {lines}" },
    { name :=
        "AC5: a session from before a restart is resumed by session/load when it is first visited, through one open request of the REPL with the session's id and its record's tag, with its history shown, over agents-api's fake; a second visit loads nothing, and the resumed session is live"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model fun session fake fakes => do
            restored session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            let before ← listLines session
            let quiet := (← fake.log).isEmpty
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let lines ← conversationLines session
            let store ← storeProbe session
            let table ← tableText session
            let requests ← requestsBeyondNext fake
            let started ← startedCommands fakes
            session.ask [.run openFakeProbe]
            let asked ← session.echo
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let again ← requestsBeyondNext fake
            unless ← promptedWith session "Again." do
              return false
            settledAfter session
            let turned ← conversationLines session
            let orders ← ordersOf fake
            saw
                (before[4]? == some (listRow 1 "Example title" "-" doneLine) && quiet &&
                  lines.extract 5 13 == resumedLines &&
                  lines[1]? == some "title: Example title" &&
                  says store "store: [1]" &&
                  table == "1|sess-0001|Example title|claude-code|/work/example|idle|nothing|-" &&
                  (match requests with
                  | #[.load _ "/work/example" #[] "sess-0001"] => true
                  | _ => false) &&
                  started == #[Acp.claudeCode.command "/work/example"] &&
                  says asked
                    "requests [claude-code /work/example (some sess-0001) (some (1 claude-code)) (some (*agent: claude-code example@example*)) none true agent-visit]" &&
                  again == requests &&
                  orders == #[.prompt "Again."] &&
                  turned.contains "-- turn 1: end_turn" &&
                  (← replays fake) &&
                  (← onThread fake))
                s!"before {before}; lines {lines}; store {store}; table {table}; requests {repr requests}; started {started.size}; open fake {asked}; again {repr again}; orders {repr orders}; turned {turned}" },
    { name :=
        "repl-mode phase 5 AC7: a session resumed then prompted shows the new turn's reply once, after its prompt, and the replayed reply unchanged"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model fun session _ _ => do
            restored session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            unless ← promptedWith session "Again." do
              return false
            settledAfter session
            let lines ← conversationLines session
            let replies := lines.filter (· == "Done.")
            let prompt := lines.findIdx? (· == "> Again.")
            let reply := lines.findIdx? fun line => line == "Done."
            let lastReply :=
              ((List.range lines.size).reverse.find? fun index => lines[index]? == some "Done.")
            saw
                (replies.size == 2 && !lines.any (·.contains "Done.Done.") &&
                  (match prompt, reply, lastReply with
                  | some prompt, some reply, some lastReply => reply < prompt && prompt < lastReply
                  | _, _, _ => false))
                s!"lines {lines}" },
    { name :=
        "a session resumed after a restart, whose turn 1 ended before it, is working while its new process's turn 1 is in flight, and its activity is unknown at the stall timeout and not one millisecond before"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model fun session _ _ => do
            restored session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            unless ← promptedWith session "work" do
              return false
            let working ← tableText session
            advanced session (AgentRecord.stallTimeout - 1)
            let before ← tableText session
            advanced session 1
            let stalled ← tableText session
            let line := fun activity =>
              s!"1|sess-0001|Example title|claude-code|/work/example|working|{activity}|-"
            saw (working == line "Run the tests" && before == working && stalled == line "unknown")
                s!"working {working}; before {before}; stalled {stalled}" },
    { name :=
        "a load the agent refuses is noted and recorded as the session's end, and the next visit tries it again, in a new REPL buffer"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.table model fun session fake _ => do
            restored session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let lines ← conversationLines session
            let table ← tableText session
            unless ← exStepped session s!"{Acp.Conversation.visitName} 1" do
              return false
            settledAfter session
            let store ← storeProbe session
            let loads := (← requestsBeyondNext fake).filter (· matches .load ..)
            let words := "the session did not resume: refused: the agent has no session sess-0001"
            saw
                (lines.contains s!"-- session ended: {words}" &&
                  table ==
                    s!"1|sess-0001|Example title|claude-code|/work/example|idle|nothing|{words}" &&
                  loads.size == 2 &&
                  says store "store: [1]")
                s!"lines {lines}; table {table}; loads {loads.size}; store {store}" },
    { name :=
        "phase 6 review: a resume with no REPL in the set says under agent-visit that repl-open has no such command, keeps no mirror, loads nothing and leaves the record as it was"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model (repl := #[]) fun session fake _ => do
            restored session
            let said ← echoAfter session s!"{Acp.Conversation.visitName} 1"
            let store ← storeProbe session
            let table ← tableText session
            let requests ← requestsBeyondNext fake
            saw
                (says said
                    s!"{Acp.Conversation.visitName}: {ReplApi.OpenRefusal.noRepl.describe}" &&
                  says store "store: []" &&
                  table == keptFirst &&
                  requests.isEmpty)
                s!"said {said}; store {store}; table {table}; requests {repr requests}" }]

/-- A package that registers, under the default name and after acp's, the
default view with `listed` replaced by the default's cells and then a cell
`more`. -/
def extraCellListed : Package :=
  { name := "acp-extra-cell-listed"
    setup :=
      Extension.add
        { Acp.Conversation.defaultView with
          listed := fun record shown =>
            (Acp.Conversation.defaultView.listed record shown).push { text := "more" } } }

/-- The checks of the list buffer's refusal and close, of a stop's effect
on the record, and of a visit from a two-row session's second row. -/
def listBufferChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "closing an agents list drops it from acp's list store, and a later change writes into no closed buffer"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← started session do
            return false
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let before ← listLines session
          let held ← storeProbe session
          session.ask [.run BuffersApi.closeName]
          session.step
          let dropped ← storeProbe session
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          unless ← promptedWith session "work" do
            return false
          let after ← listLines session
          saw
              (before[1]? == some "0 waiting · 0 working · 1 idle" && !says held "lists []" &&
                says dropped "lists []" &&
                after.isEmpty)
              s!"before {before}; held {held}; dropped {dropped}; after {after}" },
    { name := "agent-list in a buffer with no workspace says so and makes no list"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          session.ask [.reload]
          session.step
          let said ← echoAfter session Acp.Conversation.listName
          let store ← storeProbe session
          saw (says said "agent-list: " && says said " has no workspace" && says store "lists []")
              s!"said {said}; store {store}" },
    { name :=
        "agent-stop with a request pending closes it, so the record has none pending and is not waiting"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "ask" do
            return false
          settledAfter session
          let asked ← tableText session
          unless ← stopped session do
            return false
          let after ← tableText session
          saw
              (asked ==
                  "1|sess-0001|claude-code 1|claude-code|/work/example|waiting|Edit notes.txt|-" &&
                after ==
                  "1|sess-0001|claude-code 1|claude-code|/work/example|idle|nothing|session stopped")
              s!"asked {asked}; after {after}" },
    { name :=
        "agent-visit on the row of a session a view lists with an extra cell visits that agent after its conversation grew"
      run :=
        withConversation context packages Fake.table (extra := #[extraCellListed])
          fun session fake _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          for text in ["work", ""] do
            unless ← startedWith session text do
              return false
          settledAfter session
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          settledAfter session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let rows ← listLines session
          -- Agent 1 is working, on row 4 under its group's row; agent 2,
          -- idle, on row 6.
          unless ← exStepped session s!"{cursorToRow} 6" do
            return false
          unless ← exStepped session Acp.Conversation.visitName do
            return false
          let visited ← echoAfter session shownProbe
          saw
              (rows.extract 3 7 ==
                  #["Working", listRow 1 "claude-code 1" "now" "1 in flight (Run the tests) more",
                    "Idle", listRow 2 "claude-code 2" "-" " more"] &&
                says visited "shown: conversation 2")
              s!"rows {rows}; visited {visited}" }]

/-- The checks of the list's groups as folds and of its clock
(agent-launcher-and-list phase 3). -/
def dashboardChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "criterion 3: a group's row folds and unfolds its rows with the fold toggle, the text unchanged; a table change keeps it folded; agent-visit on a group's row finds no agent"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← workingAndIdle session do
            return false
          let rows ← listLines session
          let first ← foldsOf session
          let revision ← revisionOf session
          -- Rows: the header's three, `Working`, agent 1, `Idle`, agent 2.
          let idle := s!"group idle {bytesOf (rows.extract 0 5)}-{bytesOf rows}"
          let working := s!"group working {bytesOf (rows.extract 0 3)}-{bytesOf (rows.extract 0 5)}"
          unless ← exStepped session s!"{cursorToRow} 5" do
            return false
          pressRole session Role.toggle
          let folded ← foldsOf session
          let foldedRevision ← revisionOf session
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          settledAfter session
          let kept ← foldsOf session
          pressRole session Role.toggle
          let unfolded ← foldsOf session
          let after ← listLines session
          unless ← exStepped session s!"{cursorToRow} 3" do
            return false
          let visited ← echoAfter session Acp.Conversation.visitName
          saw
              (rows.extract 3 7 ==
                  #["Working", listRow 1 "claude-code 1" "now" "1 in flight (Run the tests)",
                    "Idle", listRow 2 "claude-code 2" "-" ""] &&
                says first s!"folds: [{working} shown, {idle} shown]" &&
                says folded s!"folds: [{working} shown, {idle} folded]" &&
                foldedRevision == revision &&
                says kept s!"{idle} folded" &&
                says unfolded s!"folds: [{working} shown, {idle} shown]" &&
                after == rows &&
                says visited "agent-visit: no agent on this line")
              s!"rows {rows}; first {first}; folded {folded}; revisions {revision} {foldedRevision}; kept {kept}; unfolded {unfolded}; after {after}; visited {visited}" },
    { name :=
        "with a list open, a session's age moves with the list's clock: now when shown, 2m once the job clock moved two ticks"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← started session do
            return false
          unless ← promptedWith session "done" do
            return false
          advanced session Acp.Conversation.batchPause
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let shown ← listLines session
          advanced session (2 * Acp.Table.listTick)
          let later ← listLines session
          saw
              (shown[4]? == some (listRow 1 "Example title" "now" doneLine) &&
                later[4]? == some (listRow 1 "Example title" "2m" doneLine))
              s!"shown {shown}; later {later}" }]

/-- The header of the agents list of `example` narrowed to `code 2`, with
` · all` when it shows archived sessions. -/
def narrowedHeader (all : Bool) : String :=
  s!"agents · example{if all then " · all" else ""} · names with \"code 2\""

/-- The checks of a list's filter across its life (agent-launcher-and-list
phase 4). -/
def filterChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 4: a narrowed list keeps its narrowing across a table change, agent-list-refresh and agent-list run again; agent-list-all and agent-list switch whether archived sessions show and keep it; closed and opened again, the list is not narrowed"
      run :=
        withConversation context packages Fake.table fun session fake _ => do
          unless ← workingAndIdle session do
            return false
          let rows ← listLines session
          unless ← exStepped session s!"{Acp.Conversation.listNarrowName} code 2" do
            return false
          let narrowed ← listLines session
          let held ← storeProbe session
          fake.agentSends 1 [.event (.chunk (some "msg-w") " More.")]
          settledAfter session
          let changed ← listLines session
          unless ← exStepped session Acp.Conversation.listRefreshName do
            return false
          let refreshed ← listLines session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let again ← listLines session
          unless ← exStepped session Acp.Conversation.listAllName do
            return false
          let all ← listLines session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let notAll ← listLines session
          session.ask [.run BuffersApi.closeName]
          session.step
          let store ← storeProbe session
          unless ← exStepped session s!"{showConversation} 1" do
            return false
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let reopened ← listLines session
          let only :=
            #["0 waiting · 0 working · 1 idle", "", "Idle", listRow 2 "claude-code 2" "-" ""]
          saw
              (narrowed == #[narrowedHeader false] ++ only && changed == narrowed &&
                refreshed == narrowed &&
                again == narrowed &&
                all == #[narrowedHeader true] ++ only &&
                notAll == narrowed &&
                !says held "filters []" &&
                says store "lists []" &&
                says store "filters []" &&
                reopened == rows)
              s!"rows {rows}; narrowed {narrowed}; held {held}; changed {changed}; refreshed {refreshed}; again {again}; all {all}; not all {notAll}; store {store}; reopened {reopened}" }]

/-- The list buffers' numbers `test-store` says in `said`, as it writes
them. -/
def listsOf (said : String) : Array String :=
  let inside := (((said.splitOn "lists [").getD 1 "").splitOn "]").headD ""
  if inside.isEmpty then #[] else (inside.splitOn ", ").toArray

/-- The checks of the every-project list (agent-launcher-and-list phase 5,
the module docs), each over `twoProjectSessions`. -/
def everyListChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 5's criterion 3: agent-list! lists both projects' sessions under the attention groups, each grouped by project in the editor's order, in one buffer of no workspace"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          let lines ← bufferLines session "agents · every project"
          session.ask [.run placeProbe]
          let place ← session.echo
          -- Each row's workspace cell is the branch its checkout reports,
          -- `main` in either project.
          saw
              (lines ==
                  #["agents · every project", "2 waiting · 1 working · 1 idle", "", "Waiting",
                    "  example", "    1 claude-code 1 claude-code main 1m ? Edit notes.txt",
                    "  other", "    3 claude-code 3 claude-code main now ? Edit notes.txt",
                    "Working", "  other",
                    "    4 claude-code 4 claude-code main now 1 in flight (Run the tests)", "Idle",
                    "  example", "    2 claude-code 2 claude-code main -"] &&
                says place "place: *agents: every project* ")
              s!"lines {lines}; place {place}" },
    { name :=
        "phase 5: agent-list without its prefix, from the other project's file, still lists only that project's sessions"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open otherMarker]
          session.step
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let lines ← bufferLines session "agents · "
          saw
              (lines.extract 0 4 ==
                  #["agents · other", "1 waiting · 1 working · 0 idle", "", "Waiting"] &&
                lines.size == 7 &&
                (lines[4]?.getD "").startsWith "  3 claude-code 3 " &&
                (lines[6]?.getD "").startsWith "  4 claude-code 4 ")
              s!"{lines}" },
    { name :=
        "phase 5: o on the other project's row of the every-project list visits that session, so the list's keys reach any project's session"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          unless ← exStepped session s!"{cursorToAgent} 3" do
            return false
          pressLocal session "o"
          let shown ← echoAfter session shownProbe
          saw (says shown "shown: conversation 3, its REPL buffer") shown },
    { name :=
        "phase 5 review: a second agent-list! while the every-project list is open makes no other list buffer; closing it drops it from the list store, and agent-list! then makes a fresh *agents: every project* buffer with both projects' rows"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          let first ← bufferLines session "agents · every project"
          let held ← storeProbe session
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          let again ← storeProbe session
          session.ask [.run BuffersApi.closeName]
          session.step
          let dropped ← storeProbe session
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          let lines ← bufferLines session "agents · every project"
          let reopened ← storeProbe session
          session.ask [.run placeProbe]
          let place ← session.echo
          saw
              ((listsOf held).size == 1 && listsOf again == listsOf held &&
                (listsOf dropped).isEmpty &&
                (listsOf reopened).size == 1 &&
                !first.isEmpty &&
                lines == first &&
                says place "place: *agents: every project* ")
              s!"first {first}; held {held}; again {again}; dropped {dropped}; lines {lines}; reopened {reopened}; place {place}" },
    { name :=
        "phase 5 review: answering session 3's permission from the open every-project list moves its row out of Waiting into Finished, unread, the list written again over every project"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          unless ← exStepped session s!"{cursorToAgent} 3" do
            return false
          unless ← exStepped session s!"{Acp.Conversation.listAnswerName} allow-once" do
            return false
          settledAfter session
          let lines ← bufferLines session "agents · every project"
          saw
              (lines.extract 0 6 ==
                  #["agents · every project", "1 waiting · 1 working · 1 idle", "", "Waiting",
                    "  example", "    1 claude-code 1 claude-code main 1m ? Edit notes.txt"] &&
                lines.extract 6 9 ==
                  #["Finished, unread", "  other", "    3 claude-code 3 claude-code main now"] &&
                lines.extract 9 lines.size ==
                  #["Working", "  other",
                    "    4 claude-code 4 claude-code main now 1 in flight (Run the tests)", "Idle",
                    "  example", "    2 claude-code 2 claude-code main -"])
              s!"{lines}" }]

/-- The windows `test-probe-windows` says in `said`: each the name of the
buffer it shows and whether it is focused, in the frame's order. -/
def windowsIn (said : String) : Array (String × Bool) :=
  let inside := ((said.splitOn "windows: ").getD 1 "").dropEndWhile (· == '"')
  (inside.toString.splitOn ", ").toArray.map fun name =>
    match name.dropSuffix? "[focused]" with
    | some shown => (shown.toString, true)
    | none => (name, false)

/-- Whether `said`, what `test-probe-windows` says, has the focus on the
window of the buffer `focused` and shows the buffer `shown` in another. -/
def previewedIn (said focused shown : String) : Bool :=
  let windows := windowsIn said
  windows.contains (focused, true) && windows.contains (shown, false)

/-- The record of agent 2 after a restart, as a preview writes it into
`*agent preview*`, line by line. -/
def secondRecord : Array String :=
  #["2  claude-code 2", "", "agent      claude-code", "workspace  local /work/example",
    "session    sess-0002", "last       -", "",
    "Not open here: visit it (o) to resume the session."]

/-- The numbers of the agents lists with their preview on, as `test-store`
says them in `said`. -/
def previewsOf (said : String) : Array String :=
  let inside := (((said.splitOn "previews [").getD 1 "").splitOn "]").headD ""
  if inside.isEmpty then #[] else (inside.splitOn ", ").toArray

/-- A config whose one display rule sends what `agent-list-preview` shows
to a new window at the end of the stack and focuses it, as the preview
asks no rule to. -/
def focusingRule : String :=
  s!"def setup : SetupM Unit := do\n  displayRule \{ opener := some \"{Acp.Table.previewName}\", target := .stack, focus := true }\n"

/-- The checks of the agents list's preview (agent-launcher-and-list phase
6, the module docs). -/
def previewChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "phase 6's criterion 1: with agent-list-preview on, n and a plain cursor move show the row's conversation's REPL buffer in another window, the focus still in the list, the second row's in the same window"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          session.ask [.run closeOthers]
          session.step
          let before ← windowsOf session
          let said ← echoAfter session Acp.Table.previewName
          pressLocal session "n"
          let first ← windowsOf session
          let firstCount ← viewCount session
          unless ← exStepped session s!"{cursorToAgent} 2" do
            return false
          let second ← windowsOf session
          let secondCount ← viewCount session
          saw
              (says said s!"{Acp.Table.previewName}: on" &&
                windowsIn before == #[("*agents: example*", true)] &&
                previewedIn first "*agents: example*" "*agent: claude-code example@example*" &&
                previewedIn second "*agents: example*" "*agent: claude-code example@example*<2>" &&
                firstCount == 2 &&
                secondCount == 2)
              s!"before {before}; said {said}; first {first} ({firstCount}); second {second} ({secondCount})" },
    { name :=
        "phase 6's criterion 2: a finished, unread session previewed stays under Finished, unread, and is idle once visited with o"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          session.ask [.reload]
          session.ask [.open opened]
          session.step
          unless ← startedWith session "done" do
            return false
          settledAfter session
          unless ← startedWith session "" do
            return false
          unless ← exStepped session Acp.Conversation.listName do
            return false
          session.ask [.run closeOthers]
          session.step
          let table ← tableText session
          let said ← echoAfter session Acp.Table.previewName
          unless ← exStepped session s!"{cursorToAgent} 1" do
            return false
          let previewed ← windowsOf session
          let rows ← listLines session
          let unread ← tableText session
          pressLocal session "o"
          let visited ← listLines session
          saw
              (says said s!"{Acp.Table.previewName}: on" &&
                previewedIn previewed "*agents: example*" "*agent: claude-code example@example*" &&
                rows.extract 3 rows.size ==
                  #["Finished, unread", listRow 1 "Example title" "now" doneLine, "Idle",
                    listRow 2 "claude-code 2" "-" ""] &&
                unread == table &&
                visited.extract 3 visited.size ==
                  #["Idle", listRow 1 "Example title" "now" "", listRow 2 "claude-code 2" "-" ""])
              s!"said {said}; previewed {previewed}; rows {rows}; table {table}; unread {unread}; visited {visited}" },
    { name :=
        "phase 6's criterion 3: preview is off by default, v turns it on and agent-list-preview turns it off"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model true do
          return false
        withStateHost context packages Fake.table model fun session _ _ => do
            restored session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            session.ask [.run closeOthers]
            session.step
            let before ← windowsOf session
            for id in [1, 2] do
              unless ← exStepped session s!"{cursorToAgent} {id}" do
                return false
            let off ← windowsOf session
            pressLocal session "v"
            let on ← session.echo
            let shown ← windowsOf session
            let record ← bufferLines session "2  "
            let said ← echoAfter session Acp.Table.previewName
            unless ← exStepped session s!"{cursorToAgent} 1" do
              return false
            let after ← windowsOf session
            let kept ← bufferLines session "2  "
            saw
                (windowsIn before == #[("*agents: example*", true)] && off == before &&
                  says on s!"{Acp.Table.previewName}: on" &&
                  previewedIn shown "*agents: example*" "*agent preview*" &&
                  record == secondRecord &&
                  says said s!"{Acp.Table.previewName}: off" &&
                  after == shown &&
                  kept == secondRecord)
                s!"before {before}; off {off}; on {on}; shown {shown}; record {record}; said {said}; after {after}; kept {kept}" },
    { name :=
        "phase 6's criterion 4: previewing a session not open after a restart shows its record read-only, sends its agent nothing and asks the REPL for no buffer; o then resumes it"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model false do
          return false
        withStateHost context packages Fake.resumable model fun session fake _ => do
            restored session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            session.ask [.run closeOthers]
            session.step
            let said ← echoAfter session Acp.Table.previewName
            unless ← exStepped session s!"{cursorToAgent} 1" do
              return false
            let shown ← windowsOf session
            let record ← bufferLines session "1  "
            let readOnly ← echoAfter session s!"{readOnlyProbe} *agent preview*"
            let requests ← requestsBeyondNext fake
            session.ask [.run openFakeProbe]
            let asked ← session.echo
            pressLocal session "o"
            settledAfter session
            let resumed ← requestsBeyondNext fake
            saw
                (says said s!"{Acp.Table.previewName}: on" &&
                  previewedIn shown "*agents: example*" "*agent preview*" &&
                  record ==
                    #["1  Example title", "", "agent      claude-code",
                      "workspace  local /work/example", "session    sess-0001",
                      s!"last       {doneLine}", "",
                      "Not open here: visit it (o) to resume the session."] &&
                  says readOnly "read-only true" &&
                  requests.isEmpty &&
                  says asked "requests [] orders []" &&
                  (match resumed with
                  | #[.load _ "/work/example" #[] "sess-0001"] => true
                  | _ => false))
                s!"said {said}; shown {shown}; record {record}; read-only {readOnly}; requests {repr requests}; open fake {asked}; resumed {repr resumed}" },
    { name := "phase 6: the every-project list previews as a project's list does"
      run :=
        withTwoProjects context packages fun session _ _ => do
          unless ← twoProjectSessions session do
            return false
          session.ask [.open opened]
          session.step
          unless ← exStepped session Acp.Conversation.listEveryExName do
            return false
          session.ask [.run closeOthers]
          session.step
          let said ← echoAfter session Acp.Table.previewName
          unless ← exStepped session s!"{cursorToAgent} 3" do
            return false
          let shown ← windowsOf session
          saw
              (says said s!"{Acp.Table.previewName}: on" &&
                previewedIn shown "*agents: every project*" "*agent: claude-code other@main*")
              s!"said {said}; shown {shown}" },
    { name :=
        "phase 6 review: under a display rule that sends agent-list-preview's buffers to a new window of the stack and focuses it, n shows the row's REPL buffer in that window and the focus goes back to the list"
      run :=
        withConversation context packages Fake.table (config := [("init", focusingRule)])
          fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          session.ask [.run closeOthers]
          session.step
          let said ← echoAfter session Acp.Table.previewName
          pressLocal session "n"
          let shown ← windowsOf session
          saw
              (says said s!"{Acp.Table.previewName}: on" &&
                windowsIn shown ==
                  #[("*agents: example*", true), ("*agent: claude-code example@example*", false)])
              s!"said {said}; shown {shown}" },
    { name :=
        "phase 6 review: closing an agents list whose preview is on drops it from the preview store"
      run :=
        withConversation context packages Fake.table fun session _ _ => do
          unless ← workingAndIdle session do
            return false
          session.ask [.run closeOthers]
          session.step
          let said ← echoAfter session Acp.Table.previewName
          let held ← storeProbe session
          session.ask [.run BuffersApi.closeName]
          session.step
          let dropped ← storeProbe session
          saw
              (says said s!"{Acp.Table.previewName}: on" && previewsOf held == listsOf held &&
                (previewsOf held).size == 1 &&
                (listsOf dropped).isEmpty &&
                (previewsOf dropped).isEmpty)
              s!"said {said}; held {held}; dropped {dropped}" },
    { name :=
        "phase 6 review: closing *agent preview* while it shows a record forgets it, so the list's next scene writes the record into a fresh *agent preview* in the same window; closed with the preview off, no buffer is held"
      run := do
        let model ← IO.mkRef files
        unless ← beforeRestart context packages model true do
          return false
        withStateHost context packages Fake.table model fun session _ _ => do
            restored session
            unless ← exStepped session Acp.Conversation.listName do
              return false
            session.ask [.run closeOthers]
            session.step
            unless ← exStepped session s!"{cursorToAgent} 2" do
              return false
            pressLocal session "v"
            let shown ← windowsOf session
            let first ← storeProbe session
            unless ← exStepped session "bd *agent preview*" do
              return false
            let again ← windowsOf session
            let record ← bufferLines session "2  "
            let second ← storeProbe session
            let said ← echoAfter session Acp.Table.previewName
            unless ← exStepped session "bd *agent preview*" do
              return false
            let closed ← storeProbe session
            saw
                (previewedIn shown "*agents: example*" "*agent preview*" &&
                  says first "preview-buffer (some " &&
                  again == shown &&
                  record == secondRecord &&
                  says second "preview-buffer (some " &&
                  !says second ((first.splitOn "preview-buffer ").getD 1 "?") &&
                  says said s!"{Acp.Table.previewName}: off" &&
                  says closed "preview-buffer none")
                s!"shown {shown}; first {first}; again {again}; record {record}; second {second}; said {said}; closed {closed}" }]

/-- Every check of the agent table, list and resume. -/
def tableChecks (context : HostContext) (packages : Array Package) : List Check :=
  stallChecks context packages ++ orderChecks context packages ++ restartChecks context packages ++
    resumeChecks context packages ++
    listBufferChecks context packages ++
    dashboardChecks context packages ++
    filterChecks context packages ++
    everyListChecks context packages ++
    previewChecks context packages

end AcpTest.Linked
