import Acp.Permissions
import AcpTest.Linked.Support.Stage

/-!
# Linked tests' support: the audit log on a stage

What the linked checks of `Acp/Permissions.lean` and `Acp/Repl.lean` share
of the audit log (`AcpTest/Linked/Acp/Permissions.lean`,
`AcpTest/Linked/Acp/Repl.lean`): the state directory a stage that keeps the
log is handed (`stateDirectory`) and the log's path under it (`auditLog`),
the log as the file fake's model holds it (`logHeld`), the text records'
lines make (`logText`), and a package that registers a policy that answers
`allow_once` (`allowOncePolicy`).
-/

namespace AcpTest.Linked

open Editor
open Editor.Test.Linked
open AgentsApi

/-- The state directory of the stages that keep an audit log. -/
def stateDirectory : System.FilePath :=
  "/state"

/-- The audit log of `stateDirectory`. -/
def auditLog : System.FilePath :=
  Acp.Permissions.logPath stateDirectory

/-- The log as the file fake's model holds it, as text. -/
def logHeld (fakes : Stage.Fakes) : IO String := do
  return (((← fakes.services.files.model).file? auditLog).map fun file =>
          String.fromUTF8! file.bytes).getD
      ""

/-- The records' lines, each ended by a line feed. -/
def logText (lines : List String) : String :=
  String.join (lines.map (· ++ "\n"))

/-- A package after acp's that registers, under the default name, a policy
that answers `allow_once`: so it is the latest `default`. -/
def allowOncePolicy : Package :=
  { name := "acp-test-policy"
    setup :=
      Extension.add
        ({  name := PermissionPolicy.defaultName
            decide := fun request => .ofKind request "allow_once" } : PermissionPolicy) }

end AcpTest.Linked
