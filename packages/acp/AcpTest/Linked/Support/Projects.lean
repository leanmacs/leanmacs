import Acp.ClaudeCode
import AcpTest.Linked.Support.List
import AcpTest.Linked.Support.Stage
import Editor.Test.Workspace

/-!
# Linked tests' support: two projects on the stepped stage

What the linked checks that hold sessions of two projects share
(`AcpTest/Linked/Acp/Launcher.lean`, the launcher's check across
projects; `AcpTest/Linked/Acp/Conversation.lean`, `switchChecks`;
`AcpTest/Linked/Acp/Table.lean`, `everyListChecks`): a checkout of a
second project at `/work/other` (`otherRoot`), its marker (`otherMarker`),
the file fake's model holding it (`otherFiles`), a child paused for ever
(`pausedChild`); and the stage of agent-launcher-and-list phase 5, two
projects of their own (`twoProjectsFound`, `withTwoProjects`) and four
sessions across them (`twoProjectSessions`).
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- A child the stage's process fake runs, paused for ever. -/
def pausedChild (command : Process.Command) : Process.StreamScript :=
  { command, steps := #[.pause 1000000000] }

/-- The root of a checkout of another project, which the cross-project
checks open beside `/work/example`. -/
def otherRoot : String :=
  "/work/other"

/-- The other project's marker, which the cross-project checks open. -/
def otherMarker : String :=
  "/work/other/lakefile.lean"

/-- The file fake's model of the cross-project checks: the stage's
(`files`) and the other project's checkout holding an empty marker. -/
def otherFiles : FileModel :=
  (files.withDirectory otherRoot).withFile otherMarker .empty

/-- The workspace a directory is in: the checkout `/work/example` or the
checkout `/work/other`, each on `main` and each a project of its own, its
common directory its own `.git`. -/
def twoProjectsFound (directory : System.FilePath) : Option Workspace.Found :=
  (checkoutFound root (directory := directory)).orElse fun _ =>
    checkoutFound otherRoot (directory := directory)

/-- Runs `check` over a conversation stage of `Fake.table` whose files are
in two projects (`twoProjectsFound`, `otherFiles`), with Claude Code's
child in either. -/
def withTwoProjects (context : HostContext) (packages : Array Package)
    (check : Session → Fake → Stage.Fakes → IO Bool) : IO Bool :=
  withConversation context packages Fake.table check (attach := attachByPackage twoProjectsFound)
    (children := #[agentChild, pausedChild (Acp.claudeCode.command otherRoot)]) (model :=
    otherFiles)

/-- Starts four sessions across the two projects and steps to rest: in
`/work/example`, 1 waiting (`ask`) and 2 idle; a minute later, in
`/work/other`, 3 waiting (`ask`) and 4 working (`work`). The order across
projects is then 1, 3, 4, 2. Whether every start and prompt was
handled. -/
def twoProjectSessions (session : Session) : IO Bool := do
  session.ask [.reload]
  session.ask [.open opened]
  session.step
  for text in ["ask", ""] do
    unless ← startedWith session text do
      return false
  settledAfter session
  advanced session 60000
  session.ask [.open otherMarker]
  session.step
  for text in ["ask", "work"] do
    unless ← startedWith session text do
      return false
  settledAfter session
  return true

end AcpTest.Linked
