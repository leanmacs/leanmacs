import Acp.Launcher
import AcpTest.Linked.Acp.Table
import AgentsApiTest.StartFake

/-!
# Linked tests: `Acp/Launcher.lean`, the transient `agent-new`

The launcher through the headless host stepped on the check's thread over
`agents-api`'s fake (`AcpTest/Linked/Support/Stage.lean`) and
`transient-api`'s fake, which remembers nothing, so the values the menu
opens on are its provider's. Each check's project has two checkouts held
as workspaces: `/work/example` on `main` and its linked worktree
`/work/example-wt` on `feature` (`launcherAttach`), each opened by its
marker, the main checkout's last; and two agents: acp's `claude-code` and
the check's `test-agent` (`launcherPackage`).

- **AC1**: `agent-new` offers every registered agent and every workspace
  of the project, and opens on `claude-code` in the origin's own
  workspace before any launch; once a session of `test-agent` was started
  in the worktree, it opens on those.
- **AC2**: `RET` starts a session in the chosen workspace through
  `AgentsApi.start`: the check registers its own `agent-start` after
  acp's (`launcherPackage`), which keeps the start request it is handed
  and runs acp's command, so a request reaches it only by name, as
  `AgentsApi.start` runs it. It kept one request, for the worktree, with
  no prompt and `visit` true; the service was asked to open a session
  there and sent no order; the focused view shows the conversation, its
  cursor at the start of the input region; and the menu is closed.
- **AC3**: `s` starts a session with no prompt and `visit` false, and the
  focused buffer and its cursor's row are as they were before `agent-new`
  opened.
- **AC1, across projects**: with a workspace of another project also
  held, `/work/other` (`otherFound`, opened by its marker first), in
  which a session of `test-agent` was started through the launcher, so
  that project's agent table holds the latest record, `agent-new` from
  the main checkout offers neither that workspace's root nor opens on
  that record's values: it offers the two checkouts and opens on
  `claude-code` in the origin's own workspace.
- **AC4**: a name given in the launcher is the session's name in the
  conversation's header and in `agent-list`'s row, also after the agent
  sets a title.

None is of the wiring set: the root runs them in a plain group.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- The check's second agent. -/
def testAgent : Agent :=
  { name := "test-agent", program := "/bin/test-agent" }

/-- A child the stage's process fake runs, paused for ever. -/
def pausedChild (command : Process.Command) : Process.StreamScript :=
  { command, steps := #[.pause 1000000000] }

/-- The children of a launcher check: `claude-code` in either checkout, and
`test-agent` in the worktree. -/
def launcherChildren : Array Process.StreamScript :=
  #[agentChild, pausedChild (Acp.claudeCode.command worktreeRoot),
    pausedChild (testAgent.command worktreeRoot)]

/-- The workspace a directory is in: the main checkout `/work/example` on
`main`, or its linked worktree `/work/example-wt` on `feature`, of one
project, whose common directory is `/work/example/.git`. -/
def launcherFound (directory : System.FilePath) : Option Workspace.Found :=
  (checkoutFound root "main" (directory := directory)).orElse fun _ =>
    checkoutFound worktreeRoot "feature" (System.FilePath.mk root / ".git") directory

/-- The stand-in for the workspace's attach over both checkouts. -/
def launcherAttach : Package :=
  attachByPackage launcherFound

/-- The root of a checkout of another project, which the cross-project
check opens beside the two checkouts. -/
def otherRoot : String :=
  "/work/other"

/-- The other project's marker, which the cross-project check opens. -/
def otherMarker : String :=
  "/work/other/lakefile.lean"

/-- The workspace a directory is in, as `launcherFound` answers, or the
checkout `/work/other` on `main` of another project, whose common
directory is its own `.git`. -/
def otherFound (directory : System.FilePath) : Option Workspace.Found :=
  (launcherFound directory).orElse fun _ => checkoutFound otherRoot "main" (directory := directory)

/-- The file fake's model of the cross-project check: the stage's
(`files`) and the other project's checkout holding an empty marker. -/
def otherFiles : FileModel :=
  (files.withDirectory otherRoot).withFile otherMarker .empty

/-- The name of the check's command that says the rows of the transient
open under `transient-api`'s fake with their candidates:
`launcher: [<key> <candidate> <candidate> …, …]`. -/
def launcherProbe : String :=
  "test-probe-launcher"

/-- The name of the check's command that says the start requests its
`agent-start` kept: `starts: [<root> <agent> prompt <text or none> name
<text or none> visit <bool>, …]`. -/
def startsProbe : String :=
  "test-probe-starts"

/-- The start requests the check's `agent-start` kept, oldest first, in
the unscoped store. -/
def keptStarts : Store (Array Start) :=
  { name := "acp-test-starts", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map StartFake.encode)
    decode := fun
      | .list items => items.toArray.mapM StartFake.decode?
      | _ => none }

/-- A start request as `test-probe-starts` says it. -/
def startWords (request : Start) : String :=
  s!"{request.root} {request.agent} prompt {request.prompt.getD "none"} name {request.name.getD "none"} visit {request.visit}"

/-- The check's package: `test-agent` at `AgentsApi.Agent`; an
`agent-start` registered after acp's, which keeps the start request it is
handed, if it is one, and runs acp's `agent-start`; `test-probe-starts`,
which says the requests kept; and `test-probe-launcher`. -/
def launcherPackage : Package :=
  { name := "acp-test-launcher"
    setup := do
      Extension.add testAgent
      commandWith AgentsApi.startName fun call => do
          if let some request := Start.ofArguments? call.arguments then
            let held := (← editorState).workspaces.getUnscoped keptStarts
            Workspace.setUnscoped keptStarts (held.push request)
          Acp.Conversation.startCommand call
      commandWith startsProbe fun _ => do
          let held := (← editorState).workspaces.getUnscoped keptStarts
          message s!"starts: {held.toList.map startWords}"
      commandWith launcherProbe fun _ => do
          let opened := (← editorState).workspaces.getUnscoped TransientApiTest.fakeStore
          let rows :=
            ((opened.map (·.transient.infixes)).getD #[]).toList.map fun declared =>
              " ".intercalate (declared.key :: declared.candidates.toList)
          message s!"launcher: {rows}" }

/-- Runs `check` over a conversation stage of `Fake.conversation` whose
project has both checkouts, with `transient-api`'s fake, the check's
package and `extra`. -/
def withLauncher (context : HostContext) (packages : Array Package)
    (check : Session → Fake → Stage.Fakes → IO Bool) (extra : Array Package := #[]) : IO Bool :=
  withConversation context packages Fake.conversation check (extra :=
    #[TransientApiTest.fake, launcherPackage] ++ extra) (attach := launcherAttach) (children :=
    launcherChildren)

/-- Runs `check` as `withLauncher` does, with the other project's
checkout as well (`otherFound`, `otherFiles`) and `test-agent`'s child
in it. -/
def withOtherProject (context : HostContext) (packages : Array Package)
    (check : Session → Fake → Stage.Fakes → IO Bool) : IO Bool :=
  withConversation context packages Fake.conversation check (extra :=
    #[TransientApiTest.fake, launcherPackage]) (attach := attachByPackage otherFound) (children :=
    launcherChildren.push (pausedChild (testAgent.command otherRoot))) (model := otherFiles)

/-- Opens the worktree's marker and then the main checkout's, so both
workspaces are held and the focused buffer is in the main checkout, and
steps to rest. -/
def inBothCheckouts (session : Session) : IO Unit := do
  session.ask [.reload]
  session.ask [.open worktreeMarker]
  session.step
  session.ask [.open opened]
  session.step

/-- Opens `agent-new` from the focused buffer and steps to rest. -/
def openLauncher (session : Session) : IO Bool :=
  exStepped session Acp.Launcher.name

/-- Cycles the where row from the main checkout, the last of the editor's
workspaces since the worktree was opened first, to the worktree: past the
last value to unset, then to the first. -/
def toWorktree (session : Session) : IO Unit := do
  pressKeys session "w"
  pressKeys session "w"

/-- What `test-probe-launcher` says. -/
def launcherOf (session : Session) : IO String := do
  session.ask [.run launcherProbe]
  session.echo

/-- What `test-probe-starts` says. -/
def startsOf (session : Session) : IO String := do
  session.ask [.run startsProbe]
  session.echo

/-- The requests the service's fake was asked to open a session with, by
their directory. -/
def openedIn (fake : Fake) : IO (Array String) := do
  return (← fake.log).filterMap fun (request, _, _) =>
      match request with
      | .open _ cwd _ => some cwd
      | _ => none

/-- The checks of the launcher (the module docs). -/
def launcherChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC1: agent-new offers every registered agent and every workspace of the project, each opening on the last launch's value in the project: claude-code in the origin's workspace before any"
      run :=
        withLauncher context packages fun session _ _ => do
          inBothCheckouts session
          unless ← openLauncher session do
            return false
          let offered ← launcherOf session
          let before ← transientOf session
          pressKeys session "a"
          toWorktree session
          pressKeys session "RET"
          session.ask [.open opened]
          session.step
          unless ← openLauncher session do
            return false
          let after ← transientOf session
          quitTransient session
          saw
              (says offered
                  "launcher: [a claude-code test-agent, w /work/example-wt /work/example, n]" &&
                says before
                  "transient: agent-new [a Agent=claude-code, w Where=example@main, n Name=derived from the title]" &&
                says after
                  "transient: agent-new [a Agent=test-agent, w Where=example@feature, n Name=derived from the title]")
              s!"offered {offered}; before {before}; after {after}" },
    { name :=
        "AC1, across projects: agent-new offers no workspace of another project and opens on none of that project's sessions' values"
      run :=
        withOtherProject context packages fun session _ _ => do
          session.ask [.reload]
          session.ask [.open otherMarker]
          session.step
          unless ← openLauncher session do
            return false
          pressKeys session "a"
          pressKeys session "RET"
          let starts ← startsOf session
          session.ask [.open worktreeMarker]
          session.step
          session.ask [.open opened]
          session.step
          unless ← openLauncher session do
            return false
          let offered ← launcherOf session
          let opening ← transientOf session
          quitTransient session
          saw
              (says starts s!"starts: [{otherRoot} test-agent prompt none name none visit true]" &&
                says offered
                  "launcher: [a claude-code test-agent, w /work/example-wt /work/example, n]" &&
                says opening
                  "transient: agent-new [a Agent=claude-code, w Where=example@main, n Name=derived from the title]")
              s!"starts {starts}; offered {offered}; opening {opening}" },
    { name :=
        "AC2: RET starts a session in the chosen workspace through AgentsApi.start, with no prompt sent, the REPL asked to open and show its buffer, the cursor at the start of the new conversation's input region and the menu closed"
      run :=
        withLauncher context packages fun session fake _ => do
          inBothCheckouts session
          unless ← openLauncher session do
            return false
          toWorktree session
          pressKeys session "RET"
          let starts ← startsOf session
          let place ← placeOf session
          let input ← inputOf session
          let menu ← transientOf session
          let openedAt ← openedIn fake
          let orders ← ordersOf fake
          session.ask [.run openFakeProbe]
          let asked ← session.echo
          unless ← stopped session do
            return false
          saw
              (says starts
                  "starts: [/work/example-wt claude-code prompt none name none visit true]" &&
                says asked
                  "requests [claude-code /work/example-wt none (some (1 claude-code)) (some (*agent: claude-code example@feature*)) none true agent-start]" &&
                says place "place: *agent: claude-code example@feature*" &&
                says input "head 0," &&
                says menu "transient: none" &&
                openedAt == #[worktreeRoot] &&
                orders.isEmpty)
              s!"starts {starts}; place {place}; input {input}; menu {menu}; opened {openedAt}; orders {repr orders}; open fake {asked}" },
    { name :=
        "AC3: s starts a session in the chosen workspace with no prompt, the REPL asked to open its buffer unshown, leaving the focused buffer and its cursor where they were"
      run :=
        withLauncher context packages fun session fake _ => do
          inBothCheckouts session
          let before ← placeOf session
          unless ← openLauncher session do
            return false
          toWorktree session
          pressKeys session "s"
          let after ← placeOf session
          let starts ← startsOf session
          let table ← tableText session
          let openedAt ← openedIn fake
          let orders ← ordersOf fake
          session.ask [.run openFakeProbe]
          let asked ← session.echo
          saw
              (before == after && says before s!"place: {opened} 0" &&
                says starts
                  "starts: [/work/example-wt claude-code prompt none name none visit false]" &&
                says asked
                  "requests [claude-code /work/example-wt none (some (1 claude-code)) (some (*agent: claude-code example@feature*)) none false agent-start]" &&
                says table "1|" &&
                openedAt == #[worktreeRoot] &&
                orders.isEmpty)
              s!"before {before}; after {after}; starts {starts}; table {table}; opened {openedAt}; orders {repr orders}; open fake {asked}" },
    { name :=
        "AC4: a name given in the launcher is the session's name in the conversation's header and in agent-list, also after the agent sets a title"
      run :=
        withLauncher context packages fun session _ _ => do
          inBothCheckouts session
          unless ← openLauncher session do
            return false
          pressKeys session "n"
          unless ← acceptAnswer session "Launcher check" do
            return false
          pressKeys session "RET"
          let starts ← startsOf session
          let header ← conversationLines session
          unless ← exStepped session s!"{Acp.Conversation.promptName} {promptText}" do
            return false
          session.clock.advance Acp.Conversation.batchPause
          session.step
          let titled ← conversationLines session
          unless ← exStepped session Acp.Conversation.listName do
            return false
          let rows ← bufferLines session "agents · "
          saw
              (says starts "name Launcher check visit true" &&
                header[1]? == some "title: (untitled)" &&
                header[2]? == some "name: Launcher check" &&
                titled[1]? == some "title: Example title" &&
                titled[2]? == some "name: Launcher check" &&
                rows.any (·.startsWith "  1 Launcher check claude-code "))
              s!"starts {starts}; header {header}; titled {titled}; rows {rows}" }]

end AcpTest.Linked
