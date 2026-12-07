import Acp.Table.Preview
import AcpTest.Acp.Table.List

/-!
# Model tests: `Acp/Table/Preview.lean`

`previewChecks`: what the agents list's preview shows as the cursor moves
(agent-launcher-and-list phase 6): nothing while it is off; the buffer of
the row's conversation, first where the display rules say and then in the
window it used while that is still a window and is not the list's own;
nothing again for the row it shows already, nor on a header or group row;
and the record, never a resume, of a row no conversation holds a buffer
for. The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open Acp.Table (Preview)

/-- A conversation of the agent 1 holding the buffer 5. -/
def previewedConversation : Acp.Conversation :=
  { number := 1, agent := "claude-code", location := .local "/work/example", buffer := some 5
    session := some 1 }

/-- The record of the agent 1, with a session id. -/
def previewedRecord : AgentRecord :=
  { agentRecord 1 with
    sessionId := some "sess-0001", lastLine := some "All done." }

/-- The checks of what the preview shows. -/
def previewChecks : List Check :=
  [{  name := "preview off decides nothing for any row"
      run := do
        let decided :=
          [Preview.decide none (some previewedRecord) (some previewedConversation) 0 #[0, 1],
            Preview.decide none (some previewedRecord) none 0 #[0],
            Preview.decide none none none 0 #[0]]
        saw (decided == [.stay, .stay, .stay]) s!"{repr decided}" },
    { name :=
        "preview on shows the buffer of the row's conversation, in a new window first and in the window it used while that is still open and not the list's"
      run := do
        let first :=
          Preview.decide (some {}) (some previewedRecord) (some previewedConversation) 0 #[0]
        let other :=
          { previewedConversation with
            number := 2, buffer := some 7 }
        let second :=
          Preview.decide (some { shown := some (.buffer 5), view := some 3 }) (some (agentRecord 2))
            (some other) 0 #[0, 3]
        saw (first == .show (.buffer 5) .display && second == .show (.buffer 7) (.reuse 3))
            s!"{repr first} {repr second}" },
    { name :=
        "preview shows nothing again for the row it already shows, nor on a header or group row"
      run := do
        let held : Preview.Held := { shown := some (.buffer 5), view := some 3 }
        let again :=
          Preview.decide (some held) (some previewedRecord) (some previewedConversation) 0 #[0, 3]
        let header := Preview.decide (some held) none none 0 #[0, 3]
        let fresh := Preview.decide (some {}) none none 0 #[0]
        saw (again == .stay && header == .stay && fresh == .stay)
            s!"{repr again} {repr header} {repr fresh}" },
    { name := "preview of a row no conversation holds a buffer for shows its record, never a resume"
      run := do
        let resumable := Preview.decide (some {}) (some previewedRecord) none 0 #[0]
        let noBuffer :=
          Preview.decide (some {}) (some previewedRecord)
            (some { previewedConversation with buffer := none }) 0 #[0]
        let never := Preview.decide (some {}) (some (agentRecord 2)) none 0 #[0]
        let resumableText :=
          "1  claude-code 1\n\nagent      claude-code\nworkspace  local /work/example\nsession    sess-0001\nlast       All done.\n\nNot open here: visit it (o) to resume the session.\n"
        let neverText :=
          "2  claude-code 2\n\nagent      claude-code\nworkspace  local /work/example\nsession    none\nlast       -\n\nNever opened a session.\n"
        saw
            (resumable == .show (.record 1 resumableText) .display &&
              noBuffer == .show (.record 1 resumableText) .display &&
              never == .show (.record 2 neverText) .display)
            s!"{repr resumable} {repr noBuffer} {repr never}" },
    { name := "preview's held window that closed or is the list's own is displayed anew"
      run := do
        let other :=
          { previewedConversation with
            number := 2, buffer := some 7 }
        let closed :=
          Preview.decide (some { shown := some (.buffer 5), view := some 3 }) (some (agentRecord 2))
            (some other) 0 #[0, 4]
        let theList :=
          Preview.decide (some { shown := some (.buffer 5), view := some 0 }) (some (agentRecord 2))
            (some other) 0 #[0, 3]
        saw (closed == .show (.buffer 7) .display && theList == .show (.buffer 7) .display)
            s!"{repr closed} {repr theList}" }]

end AcpTest
