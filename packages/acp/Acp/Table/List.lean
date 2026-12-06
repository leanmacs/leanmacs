import Acp.Conversation.Render
import AgentsApi.Table
import AgentsApi.View
import Editor.Columns

/-!
# A project's agents list, as text

The description of a project's agents list, pure, from each session's
cells as the chosen view lists them (`ConversationView.listed`) and each
cell's measured width (agent-launcher-and-list phase 3):

- **What is shown.** Every session of the project's agent table not
  archived (`visible`), in the list's order (`AgentsApi.Table.ordered`: by
  attention, then by id). An archived session has no row, no count and no
  place in the map of rows.
- **A session's row** (`rows`) is its cells, each one row (a line feed in a
  cell reads as a space), its trailing empty cells dropped, and two spaces
  before its first cell, so it sits under its group's row.
- **The header** (`header`) is `agents · <project>`, then the counts
  `<w> waiting · <k> working · <i> idle` (each count shown, even 0), or
  `no sessions` when none is shown, then an empty row. A finished, unread
  session is not counted.
- **The groups.** The rows go under a group row for each attention a
  shown session has, in the order `Waiting`, `Finished, unread`, `Working`
  and `Idle` (`groupTitle`); a group with no session is not shown. Each
  group is a fold (`Editor.Foldable`) over its group row through its last
  session row's line feed, keyed `group <attention>` (`groupKey`), its
  placeholder `<title> (<k>)`, declared unfolded; the key keeps a toggled
  group's state across the list's rewrite (`Fold.merge`).
- **The columns** line up across every group (`render`): one set of
  column starts over every session row (`Columns.starts`), each column past
  the widest cell of the one before it and the gap, the cells joined by a
  space (`Columns.placed`) and each cell after a row's first at an align-to
  stop at its column's x (`Columns.stopsAt`). A cell that names a face is
  drawn in it over its bytes. The widths are measured by the caller
  (`Acp/Table.lean`), so this module stays pure.

With the description comes the map of rows: for each row, the id of the
agent it shows, none for the header's rows and a group's, which
`agent-visit` reads to find the agent on the cursor's row (`rowOf` gives an
agent's row).
-/

namespace Acp.Table

open AgentsApi
open Editor (RichText)

/-- A session's row: its id, its attention and its cells, as the list
shows them (the module docs). -/
structure ListedRow where
  /-- The agent's id. -/
  id : Nat
  /-- Where it stands, which picks its group. -/
  attention : Attention
  /-- Its cells, the first indented under its group's row. -/
  cells : Array ListedCell
  deriving DecidableEq, Repr

/-- The groups, in the order the list shows them. -/
def groups : Array Attention :=
  #[.waiting, .finished, .working, .idle]

/-- A group row's title. -/
def groupTitle : Attention → String
  | .waiting => "Waiting"
  | .finished => "Finished, unread"
  | .working => "Working"
  | .idle => "Idle"

/-- A group's fold key. -/
def groupKey : Attention → String
  | .waiting => "group waiting"
  | .finished => "group finished"
  | .working => "group working"
  | .idle => "group idle"

/-- The sessions of `records` the list shows, in its order: none archived. -/
def visible (records : Array AgentRecord) : Array AgentRecord :=
  (Table.ordered records).filter (!·.archived)

/-- `cells` as a row of the list (the module docs): each one row, its
trailing empty cells dropped, and the first indented by two spaces. -/
def rowCells (cells : Array ListedCell) : Array ListedCell :=
  let oneRow := cells.map fun cell => { cell with text := cell.text.replace "\n" " " }
  let kept := (oneRow.toList.reverse.dropWhile (·.text.isEmpty)).reverse.toArray
  match kept[0]? with
  | some first => kept.set! 0 { first with text := "  " ++ first.text }
  | none => #[{ text := "  " }]

/-- The rows of the sessions of `records` the list shows (`visible`), as
`view` lists each, `shown` saying what to show of it. -/
def rows (view : ConversationView) (records : Array AgentRecord)
    (shown : AgentRecord → ListedShown) : Array ListedRow :=
  (visible records).map fun record =>
    { id := record.id, attention := record.attention
      cells := rowCells (view.listed record (shown record)) }

/-- The list's header (the module docs): its project, the counts of
`rows`, and an empty row. -/
def header (project : String) (rows : Array ListedRow) : Array String :=
  let count (attention : Attention) := (rows.filter (·.attention == attention)).size
  let counts :=
    if rows.isEmpty then "no sessions"
    else s!"{count .waiting} waiting · {count .working} working · {count .idle} idle"
  #[s!"agents · {project}", counts, ""]

/-- The description of one session's row, its cells at `starts`, ended by a
line feed. -/
def rowRich (row : ListedRow) (starts : Array Nat) : RichText :=
  let (text, offsets) := Editor.Columns.placed #[row.cells.map (·.text)]
  let cells := offsets[0]?.getD #[]
  let spans :=
    (row.cells.zip cells).filterMap fun ((cell : ListedCell), offset) =>
      cell.face.map fun face =>
        ({ start := offset, stop := offset + cell.text.utf8ByteSize, face } : Editor.Decoration)
  { text := text ++ "\n", stops := Editor.Columns.stopsAt offsets starts, spans }

/-- The description of the agents list of `project` showing `rows`, each
cell `widths` wide (row by row, cell by cell) with `gap` points between
columns, and for each row the id of the agent it shows, if any (the module
docs). -/
def render (project : String) (rows : Array ListedRow) (widths : Array (Array Nat)) (gap : Nat) :
    RichText × Array (Option Nat) :=
  Id.run do
    let starts := Editor.Columns.starts widths gap
    let top := header project rows
    let mut rich := ConversationView.lines top
    let mut map : Array (Option Nat) := top.map fun _ => none
    for attention in groups do
      let members := rows.filter (·.attention == attention)
      if members.isEmpty then
        continue
      let start := rich.text.utf8ByteSize
      rich := rich.append (ConversationView.lines #[groupTitle attention])
      map := map.push none
      for row in members do
        rich := rich.append (rowRich row starts)
        map := map.push (some row.id)
      let fold : Editor.Foldable :=
        { start, stop := rich.text.utf8ByteSize, key := groupKey attention
          text := s!"{groupTitle attention} ({members.size})" }
      rich := { rich with folds := rich.folds.push fold }
    return (rich, map)

/-- The branch checked out in the workspace of `workspaces` at `location`,
which a session's workspace cell names (`ListedShown.branch`); none when
there is no workspace there or it reports no branch. -/
def branchOf (workspaces : Editor.Workspace.Table) (location : Editor.Location) :
    Option Editor.Workspace.Branch :=
  (workspaces.workspace? location).bind (·.branch)

/-- The row of `map` that shows the agent `id`, if one does. -/
def rowOf (map : Array (Option Nat)) (id : Nat) : Option Nat :=
  map.findIdx? (· == some id)

end Acp.Table
