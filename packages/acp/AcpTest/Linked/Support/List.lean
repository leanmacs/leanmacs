import AcpTest.Linked.Support.Stage

/-!
# Linked tests' support: reading the agent table and the agents list

What the linked checks of `Acp/Table.lean` and of the list's keys in
`Acp/Conversation.lean` share (`AcpTest/Linked/Acp/Table.lean`,
`AcpTest/Linked/Acp/Conversation.lean`): the readers of the check's
`test-table` and `test-facts` and of the list the scene shows, the moves
of the stage's fake clock, the starts and prompts the checks set a table
up with over `Fake.table`, and the rows and record lines they expect.
-/

namespace AcpTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open AgentsApi
open AgentsApiTest

/-- What `test-table` says, without its label and quotes. -/
def tableText (session : Session) : IO String := do
  session.ask [.run tableName]
  let said ← session.echo
  -- The echo area's text comes quoted.
  let label := "\"table: "
  if said.startsWith label && said.endsWith "\"" then
    return String.ofList ((said.toList.drop label.length).dropLast)
  else
    return said

/-- What `test-facts` says. -/
def factsText (session : Session) : IO String := do
  session.ask [.run factsName]
  session.echo

/-- The lines of the agents list the scene shows. -/
def listLines (session : Session) : IO (Array String) :=
  bufferLines session "agents · "

/-- Moves the stage's clock by `ms` and steps the session to rest. -/
def advanced (session : Session) (ms : Nat) : IO Unit := do
  session.clock.advance ms
  session.step

/-- Prompts the focused conversation `text` and steps to rest. -/
def promptedWith (session : Session) (text : String) : IO Bool :=
  exStepped session s!"{Acp.Conversation.promptName} {text}"

/-- The record line of agent 1 working on `call-bash-1`, with the activity
`activity`. -/
def workingLine (activity : String) : String :=
  s!"1|sess-0001|claude-code 1|claude-code|/work/example|working|{activity}|-"

/-- A list's row of an agent of `claude-code` in `/work/example`, its cells
joined by a space and an empty `wants` dropped. -/
def listRow (id : Nat) (name age wants : String) : String :=
  let cells := #[s!"  {id}", name, "claude-code", "example", age]
  " ".intercalate (if wants.isEmpty then cells else cells.push wants).toList

/-- The first line of the last message of `Fake.table`'s `done` turn, which
a finished session's row says. -/
def doneLine : String :=
  "Done."

/-- The first line of the reply of `Fake.table`'s `bg` turn. -/
def bgLine : String :=
  "Started."

/-- Starts a session from the focused buffer and prompts it `text`, unless
`text` is empty: whether both were handled. -/
def startedWith (session : Session) (text : String) : IO Bool := do
  unless ← exStepped session Acp.Conversation.startName do
    return false
  if text.isEmpty then
    return true
  promptedWith session text

/-- Starts a working session and an idle one from the focused buffer, then
shows the agents list: whether each was handled. -/
def workingAndIdle (session : Session) : IO Bool := do
  session.ask [.reload]
  session.ask [.open opened]
  session.step
  for text in ["work", ""] do
    unless ← startedWith session text do
      return false
  settledAfter session
  exStepped session Acp.Conversation.listName

end AcpTest.Linked
