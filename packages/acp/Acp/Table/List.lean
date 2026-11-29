import Acp.Conversation.Render
import AgentsApi.Table
import AgentsApi.View

/-!
# A project's agents list, as text

The description of a project's agents list, pure (`Acp.Table.render`): the
header `agents of <project>`, then `<k> sessions`, `1 session` or `no
sessions`, an empty row, then each session of the project's agent table in
the list's order (`AgentsApi.Table.ordered`: by attention, then by id), as
the chosen view lists it (`ConversationView.listed`), terminated by the
reader's rule as a conversation's items are (`ConversationView.terminated`),
so a view cannot break the map of rows. With it comes that map, from each
session's row count (`ConversationView.rowCount`): for each row, the id of
the agent it shows, which `agent-visit` reads to find the agent on the
cursor's row (`rowOf` gives an agent's first row).
-/

namespace Acp.Table

open AgentsApi

/-- The list's header: its project, how many sessions, and an empty row. -/
def header (project : String) (count : Nat) : Array String :=
  let counted :=
    match count with
    | 0 => "no sessions"
    | 1 => "1 session"
    | count => s!"{count} sessions"
  #[s!"agents of {project}", counted, ""]

/-- The description of the agents list of `project` as `view` lists
`records`, `running` saying whether a session of an id runs, and for each
row the id of the agent it shows, if any (the module docs). -/
def render (view : ConversationView) (project : String) (records : Array AgentRecord)
    (running : Nat → Bool) : Editor.RichText × Array (Option Nat) :=
  Id.run do
    let top := header project records.size
    let mut rich := ConversationView.lines top
    let mut map : Array (Option Nat) := top.map fun _ => none
    for record in Table.ordered records do
      let shown := ConversationView.terminated (view.listed record (running record.id))
      rich := rich.append shown
      map := map ++ Array.replicate (ConversationView.rowCount shown) (some record.id)
    return (rich, map)

/-- The text of the list. -/
def text (view : ConversationView) (project : String) (records : Array AgentRecord)
    (running : Nat → Bool) : String :=
  (render view project records running).1.text

/-- The first row that shows the agent `id`, if one does. -/
def rowOf (view : ConversationView) (project : String) (records : Array AgentRecord)
    (running : Nat → Bool) (id : Nat) : Option Nat :=
  (render view project records running).2.findIdx? (· == some id)

end Acp.Table
