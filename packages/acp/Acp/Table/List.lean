import Acp.Conversation.Render
import AgentsApi.Table
import AgentsApi.View
import Editor.Columns

/-!
# A project's agents list, as text

The description of a project's agents list, pure, from each session's
cells as the chosen view lists them (`ConversationView.listed`) and each
cell's measured width (agent-launcher-and-list phase 3):

- **What is shown.** Every session of the project's agent table the
  list's filter (`ListFilter`) keeps (`visible`), in the list's order
  (`AgentsApi.Table.ordered`: by attention, then by id). With `all` unset
  an archived session has no row, no count and no place in the map of
  rows; with it set (`agent-list-all`) the archived sessions are shown too,
  under a group of their own. A narrowing (`name`) keeps only the sessions
  whose display name (`AgentRecord.name`) holds its text, ignoring case.
- **A session's row** (`rows`) is its cells, each one row (a line feed in a
  cell reads as a space), its trailing empty cells dropped, and two spaces
  before its first cell, so it sits under its group's row (`rowCells`,
  whose indent the every-project list makes four,
  `Acp/Table/Every.lean`). A row of that list also names its project
  (`ListedRow.project`), which a project's own list leaves none.
- **The header** (`header`) is `agents · <project>`, ending ` · all`
  when the list shows archived sessions and ` · names with "<text>"` while
  it is narrowed, then the counts `<w> waiting · <k> working · <i> idle`
  of the rows shown, archived ones left out (each count shown, even 0), or
  `no sessions` when no row is shown, then an empty row. A finished,
  unread session is not counted.
- **The groups.** The rows not archived go under a group row for each
  attention a shown session has, in the order `Waiting`, `Finished,
  unread`, `Working` and `Idle` (`groupTitle`); a group with no session is
  not shown. The archived rows, shown only with `all`, go last, under the
  group row `Archived` (`archivedTitle`), in id order: being under it is
  their mark, and their cells are the view's, unchanged. Each group is a
  fold (`Editor.Foldable`) over its group row through its last session
  row's line feed, keyed `group <attention>` (`groupKey`) or `group
  archived` (`archivedKey`), its placeholder `<title> (<k>)`, declared
  unfolded; the key keeps a toggled group's state across the list's
  rewrite (`Fold.merge`).
- **One layout** (`renderRows`) draws this list (`render`) and the
  every-project list (`Acp/Table/Every.lean`, `renderEvery`) from the
  header's rows and the rows in the list's order: each group takes its
  rows in that order, and a row that names a project different from the
  one before it in its group gets a project row before it, which a
  project's own list, whose rows name none, never has.
- **The columns** line up across every group (`renderRows`): one set of
  column starts over every session row (`Columns.starts`), each column past
  the widest cell of the one before it and the gap, the cells joined by a
  space (`Columns.placed`) and each cell after a row's first at an align-to
  stop at its column's x (`Columns.stopsAt`). A cell that names a face is
  drawn in it over its bytes. The widths are measured by the caller
  (`Acp/Table.lean`), so this module stays pure.

With the description comes the map of rows: for each row, the id of the
agent it shows, none for the header's rows and a group's, which
`agent-visit` and the list's keys read to find the agent on the cursor's
row (`rowOf` gives an agent's row), and over which `agent-list-next` and
`agent-list-previous` move from session row to session row
(`nextSession`, `previousSession`).
-/

namespace Acp.Table

open AgentsApi
open Editor (RichText)

/-- What a list shows of its project's sessions (the module docs): with
`all`, the archived ones too; with `name`, only those whose display name
holds the text, ignoring case. -/
structure ListFilter where
  /-- Whether archived sessions are shown (`agent-list-all`). -/
  all : Bool := false
  /-- The text the list is narrowed to, if any (`agent-list-narrow`). -/
  name : Option String := none
  deriving DecidableEq, Repr

/-- A session's row: its id, its attention, whether it is archived and its
cells, as the list shows them (the module docs). -/
structure ListedRow where
  /-- The agent's id. -/
  id : Nat
  /-- Where it stands, which picks its group. -/
  attention : Attention
  /-- Whether the session is archived, which puts it under `Archived`. -/
  archived : Bool := false
  /-- Its cells, the first indented under its group's row. -/
  cells : Array ListedCell
  /-- The place and the name of its project, in the every-project list
  (`Acp/Table/Every.lean`), which groups by project under each group; none
  in a project's own list. -/
  project : Option (Nat × String) := none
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

/-- The title of the group of archived sessions. -/
def archivedTitle : String :=
  "Archived"

/-- The fold key of the group of archived sessions. -/
def archivedKey : String :=
  "group archived"

/-- Whether `text` holds `part`, ignoring case. -/
def holds (text part : String) : Bool :=
  part.isEmpty || (text.toLower.splitOn part.toLower).length > 1

/-- Whether `filter` keeps `record` (the module docs). -/
def ListFilter.keeps (filter : ListFilter) (record : AgentRecord) : Bool :=
  (filter.all || !record.archived) && filter.name.all (holds record.name)

/-- The sessions of `records` the list shows under `filter`, in its order. -/
def visible (filter : ListFilter) (records : Array AgentRecord) : Array AgentRecord :=
  (Table.ordered records).filter filter.keeps

/-- `cells` as a row of the list (the module docs): each one row, its
trailing empty cells dropped, and the first indented by `indent`, two
spaces unless the caller gives another (the every-project list's four). -/
def rowCells (cells : Array ListedCell) (indent : String := "  ") : Array ListedCell :=
  let oneRow := cells.map fun cell => { cell with text := cell.text.replace "\n" " " }
  let kept := (oneRow.toList.reverse.dropWhile (·.text.isEmpty)).reverse.toArray
  match kept[0]? with
  | some first => kept.set! 0 { first with text := indent ++ first.text }
  | none => #[{ text := indent }]

/-- The rows of the sessions of `records` the list shows under `filter`
(`visible`), as `view` lists each, `shown` saying what to show of it. -/
def rows (view : ConversationView) (filter : ListFilter) (records : Array AgentRecord)
    (shown : AgentRecord → ListedShown) : Array ListedRow :=
  (visible filter records).map fun record =>
    { id := record.id, attention := record.attention, archived := record.archived
      cells := rowCells (view.listed record (shown record)) }

/-- The list's header (the module docs): its project and what `filter`
shows, the counts of `rows` not archived, and an empty row. -/
def header (project : String) (filter : ListFilter) (rows : Array ListedRow) : Array String :=
  let counted := rows.filter (!·.archived)
  let count (attention : Attention) := (counted.filter (·.attention == attention)).size
  let counts :=
    if rows.isEmpty then "no sessions"
    else s!"{count .waiting} waiting · {count .working} working · {count .idle} idle"
  let all := if filter.all then " · all" else ""
  let narrowed :=
    match filter.name with
    | some text => s!" · names with \"{text}\""
    | none => ""
  #[s!"agents · {project}{all}{narrowed}", counts, ""]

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

/-- The description of a list whose header's rows are `top`, showing
`rows` under its groups in the order they come, each cell `widths` wide
(row by row, cell by cell) with `gap` points between columns, and for each
row the id of the agent it shows, if any (the module docs): the one layout
of a project's list (`render`) and the every-project list
(`Acp/Table/Every.lean`, `renderEvery`). Each group takes its rows in the
order of `rows`; a row that names a project (`ListedRow.project`) other
than the row before it in its group is preceded by a row `  <project>`,
none in the map of rows and inside the group's fold. -/
def renderRows (top : Array String) (rows : Array ListedRow) (widths : Array (Array Nat))
    (gap : Nat) : RichText × Array (Option Nat) :=
  Id.run do
    let starts := Editor.Columns.starts widths gap
    let mut rich := ConversationView.lines top
    let mut map : Array (Option Nat) := top.map fun _ => none
    let live := rows.filter (!·.archived)
    let sections :=
      (groups.map fun attention =>
            (groupTitle attention, groupKey attention, live.filter (·.attention == attention))).push
        (archivedTitle, archivedKey, rows.filter (·.archived))
    for (title, key, members) in sections do
      if members.isEmpty then
        continue
      let start := rich.text.utf8ByteSize
      rich := rich.append (ConversationView.lines #[title])
      map := map.push none
      let mut project : Option Nat := none
      for row in members do
        if let some (index, name) := row.project then
          if project != some index then
            rich := rich.append (ConversationView.lines #[s!"  {name}"])
            map := map.push none
            project := some index
        rich := rich.append (rowRich row starts)
        map := map.push (some row.id)
      let fold : Editor.Foldable :=
        { start, stop := rich.text.utf8ByteSize, key, text := s!"{title} ({members.size})" }
      rich := { rich with folds := rich.folds.push fold }
    return (rich, map)

/-- The description of the agents list of `project` showing `rows` under
`filter`, each cell `widths` wide (row by row, cell by cell) with `gap`
points between columns, and for each row the id of the agent it shows, if
any (the module docs): the archived rows in id order (`renderRows`). -/
def render (project : String) (filter : ListFilter) (rows : Array ListedRow)
    (widths : Array (Array Nat)) (gap : Nat) : RichText × Array (Option Nat) :=
  let archived := (rows.filter (·.archived)).insertionSort fun a b => a.id < b.id
  renderRows (header project filter rows) (rows.filter (!·.archived) ++ archived) widths gap

/-- The branch checked out in the workspace of `workspaces` at `location`,
which a session's workspace cell names (`ListedShown.branch`); none when
there is no workspace there or it reports no branch. -/
def branchOf (workspaces : Editor.Workspace.Table) (location : Editor.Location) :
    Option Editor.Workspace.Branch :=
  (workspaces.workspace? location).bind (·.branch)

/-- The row of `map` that shows the agent `id`, if one does. -/
def rowOf (map : Array (Option Nat)) (id : Nat) : Option Nat :=
  map.findIdx? (· == some id)

/-- The first session row of `map` after `row` that `hidden` does not hide
(a row inside a folded group), if one is: where `agent-list-next` goes. -/
def nextSession (map : Array (Option Nat)) (hidden : Nat → Bool) (row : Nat) : Option Nat :=
  ((List.range map.size).filter fun index => row < index).find? fun index =>
    (map[index]?.join).isSome && !hidden index

/-- The last session row of `map` before `row` that `hidden` does not hide,
if one is: where `agent-list-previous` goes. -/
def previousSession (map : Array (Option Nat)) (hidden : Nat → Bool) (row : Nat) : Option Nat :=
  ((List.range (min row map.size)).reverse).find? fun index =>
    (map[index]?.join).isSome && !hidden index

end Acp.Table
