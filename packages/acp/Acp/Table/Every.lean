import Acp.Conversation.View
import Acp.Table.List
import AgentsApi.Table
import Editor.Completion.Candidate
import Editor.ModeLine

/-!
# Every project's sessions

What reaching any session from anywhere reads of every project's agent
table, pure (agent-launcher-and-list phase 5;
docs/design/agent-sessions-and-usage.md, "Moving between sessions from
anywhere"). The tables come in as each project's name and records, in the
editor's order of projects (`Acp.Table.everyTable`, which reads each
project's store as `AgentsApi.sessionsWithItem` does: no index is built).
Projects are told apart by their place in that order, never by their name,
so two projects of one name are never merged.

- **The order** (`everyOrder`): every session not archived, by attention
  (`Attention.rank`), then by its project's place, then by id. Restricted
  to one project it is that project's list order (`Table.ordered`) less
  its archived sessions. The every-project list's rows, `agent-switch`'s
  candidates, the conversation's next and previous session and
  `agent-next-waiting` all read this one order, read again at each use.
- **Next and previous** (`neighbour`): the session after or before one in
  the order; none past either end, and none for a session the order does
  not hold, such as an archived one. They do not wrap.
- **A run of steps** (`step`, `Stepping`): the conversation's next and
  previous session step by `neighbour` through the order as a run of
  presses sees it. A visit marks a finished session seen, which makes it
  idle and moves it to the order's end, so the order read again at the
  next press would skip every session after it. A run therefore holds
  the session its last step visited and the sessions its steps found
  finished, and ranks each of those, while it stays idle, as finished
  (`stepRank`, `stepOrder`): repeated `}` walk every session in the order
  as it stood, and `{` walks back the same way. A press in a conversation
  the run's last step did not visit starts a new run, which ranks every
  session by its attention now. A session the run marked seen that runs
  again, or waits, ranks by its attention.
- **The waiting sessions**: the first in the order other than the one
  given (`firstWaiting`), which `agent-next-waiting` visits, and how many
  there are (`otherWaiting`), which the status line counts.
- **`agent-switch`'s candidates** (`switchCandidates`): a session each, in
  the order, so the waiting come first; its text `<id> <display name>`, so
  typing filters by either, and its annotation `<group title> · <project>
  · <age>` (`Waiting · other · 1m`), the age in the list's words
  (`ageWords`), `-` when unknown.
- **The every-project list** (`everyRows`, `renderEvery`): its session
  rows are the sessions the list's filter keeps (`ListFilter.keeps`) in
  the order (`everyListed`: `everyOrder`, then, shown only with `all`, the
  archived sessions by project, then by id), so its moves (`nextSession`,
  `previousSession`) step as the conversation's next and previous do. It
  is laid out as a project's list is (`renderRows`, `Acp/Table/List.lean`):
  the header `agents · every project` with the counts across every
  project (`header`), then each attention group (`groups`, `groupTitle`,
  its fold keyed `groupKey` with the placeholder `<Title> (<k>)`), and in
  each group, before the first session of each project, a row `  <project>`
  (the order puts a group's sessions of one project together, in the
  editor's order of projects, by id within each), each session row
  indented four (`rowCells`). A project with no session in a group has no
  row there. The map of rows names a session row's agent and is none on
  every other row, the project rows among them, so the list's moves skip
  them; one set of column stops is shared by every session row.
- **The segment `agent-waiting`** (`waitingSegment`): one field, `<n>
  waiting`, in `mode-line.secondary`, from the buffer value
  `agent-waiting` (`waitingName`), a count acp keeps on each agent REPL
  buffer (`Acp.Table.showWaiting`); no field at 0 or with no value, so a
  buffer that is no conversation draws nothing. It is plain text: the key
  `w` reaches the session.

Pinned by `AcpTest.everyChecks`.
-/

namespace Acp.Table

open AgentsApi
open Editor (RichText)

/-- A session in the order across projects: its project's place in the
editor's order and its name, and its record. -/
structure Placed where
  /-- The place of its project in the editor's order. -/
  project : Nat
  /-- Its project's name. -/
  projectName : String
  /-- Its record. -/
  record : AgentRecord

/-- Whether `a` comes before `b` with each ranked by `rank`: by rank, then
by project, then by id. -/
def Placed.rankedBefore (rank : Placed → Nat) (a b : Placed) : Bool :=
  let rankA := rank a
  let rankB := rank b
  rankA < rankB ||
    rankA == rankB && (a.project < b.project || a.project == b.project && a.record.id < b.record.id)

/-- Whether `a` comes before `b` in the order (the module docs): by
attention, then by project, then by id. -/
def Placed.before (a b : Placed) : Bool :=
  Placed.rankedBefore (·.record.attention.rank) a b

/-- Every session of `tables`, each project's name and records in the
editor's order, archived ones too, each placed by its project. -/
def everyPlaced (tables : Array (String × Array AgentRecord)) : Array Placed :=
  tables.zipIdx.flatMap fun ((projectName, records), project) =>
    records.map fun record => { project, projectName, record }

/-- Every session not archived of `tables`, each project's name and
records in the editor's order, in the order (the module docs). -/
def everyOrder (tables : Array (String × Array AgentRecord)) : Array Placed :=
  ((everyPlaced tables).filter (!·.record.archived)).qsort Placed.before

/-- Every session of `tables` in the every-project list's order (the module
docs): the order (`everyOrder`), then the archived sessions by project,
then by id. -/
def everyListed (tables : Array (String × Array AgentRecord)) : Array Placed :=
  let archived :=
    ((everyPlaced tables).filter (·.record.archived)).qsort fun a b =>
      a.project < b.project || a.project == b.project && a.record.id < b.record.id
  everyOrder tables ++ archived

/-- The session after the agent `id` in `order`, or before it when not
`forward`: none past either end, or when `order` does not hold `id`. -/
def neighbour (order : Array Placed) (id : Nat) (forward : Bool) : Option Placed := do
  let index ← order.findIdx? (·.record.id == id)
  if forward then
    order[index + 1]?
  else if index == 0 then
    none
  else
    order[index - 1]?

/-- A run of steps through the sessions (the module docs): the agent the
last step visited, and the agents the run's steps found finished and so
marked seen. -/
structure Stepping where
  /-- The agent the last step visited. -/
  visited : Nat
  /-- The agents the run's steps found finished, unread, and marked seen. -/
  seen : Array Nat := #[]
  deriving DecidableEq, Repr

/-- `placed`'s rank for a step of a run that marked `seen` seen (the module
docs): finished's while it is one of them and idle, its attention's
otherwise. -/
def stepRank (seen : Array Nat) (placed : Placed) : Nat :=
  if seen.contains placed.record.id && placed.record.attention == .idle then Attention.finished.rank
  else placed.record.attention.rank

/-- The order a step of a run that marked `seen` seen reads (the module
docs): `everyOrder`, but each session ranked by `stepRank`. -/
def stepOrder (tables : Array (String × Array AgentRecord)) (seen : Array Nat) : Array Placed :=
  ((everyPlaced tables).filter (!·.record.archived)).qsort (Placed.rankedBefore (stepRank seen))

/-- The step from the agent `id` after or before it (the module docs), with
`run` the run held: the session to visit and the run after the step, or
none past either end or for a session the order does not hold. The run
goes on when its last step visited `id`, and a new one starts otherwise. -/
def step (tables : Array (String × Array AgentRecord)) (run : Option Stepping) (id : Nat)
    (forward : Bool) : Option (Placed × Stepping) := do
  let seen :=
    match run with
    | some run => if run.visited == id then run.seen else #[]
    | none => #[]
  let target ← neighbour (stepOrder tables seen) id forward
  let seen := if target.record.attention == .finished then seen.push target.record.id else seen
  pure (target, { visited := target.record.id, seen })

/-- Whether `placed` is waiting and is not the agent `except`. -/
def waitingOther (except : Option Nat) (placed : Placed) : Bool :=
  placed.record.attention == .waiting && except != some placed.record.id

/-- The first waiting session of `order` other than the agent `except`,
if one is. -/
def firstWaiting (order : Array Placed) (except : Option Nat) : Option Placed :=
  order.find? (waitingOther except)

/-- How many sessions of `order` wait, other than the agent `except`. -/
def otherWaiting (order : Array Placed) (except : Option Nat) : Nat :=
  (order.filter (waitingOther except)).size

/-- `agent-switch`'s candidates over `order` (the module docs), `age`
giving each record's age, if known. -/
def switchCandidates (order : Array Placed) (age : AgentRecord → Option Nat) :
    Array Editor.Completion.Candidate :=
  order.map fun placed =>
    let record := placed.record
    { text := s!"{record.id} {record.name}"
      annotation :=
        some
          s!"{groupTitle record.attention} · {placed.projectName} · {Acp.Conversation.ageWords (age record)}" }

/-- What the every-project list's header names in place of a project. -/
def everyTitle : String :=
  "every project"

/-- The rows of the sessions of every project of `tables` the list shows
under `filter` (`ListFilter.keeps`), in its order (`everyListed`), as
`view` lists each, `shown` saying what to show of it: each indented four
and naming its project (the module docs). -/
def everyRows (view : ConversationView) (filter : ListFilter)
    (tables : Array (String × Array AgentRecord)) (shown : AgentRecord → ListedShown) :
    Array ListedRow :=
  ((everyListed tables).filter (filter.keeps ·.record)).map fun placed =>
    let record := placed.record
    { id := record.id, attention := record.attention, archived := record.archived
      cells := rowCells (view.listed record (shown record)) (indent := "    ")
      project := some (placed.project, placed.projectName) }

/-- The description of the every-project list showing `rows` under
`filter`, in their order (`everyRows`), each cell `widths` wide (row by
row, cell by cell) with `gap` points between columns, and for each row the
id of the agent it shows, if any (the module docs): the list's layout
(`renderRows`) under the header `agents · every project`. -/
def renderEvery (filter : ListFilter) (rows : Array ListedRow) (widths : Array (Array Nat))
    (gap : Nat) : RichText × Array (Option Nat) :=
  renderRows (header everyTitle filter rows) rows widths gap

/-- The name of the buffer value that holds a conversation's count of the
other waiting sessions, and of the segment that draws it. -/
def waitingName : String :=
  "agent-waiting"

/-- The fields of `agent-waiting` for `context` (the module docs). -/
def waitingFields (context : Editor.ModeLine.Context) : Array Editor.StatusField :=
  match context.buffer.locals.find? (·.1 == waitingName) with
  | some (_, .nat count) =>
    if count == 0 then #[]
    else #[Editor.ModeLine.field s!"{count} waiting" Editor.ModeLine.secondaryFace]
  | _ => #[]

/-- The segment `agent-waiting`. -/
def waitingSegment : Editor.Segment :=
  { name := waitingName, fields := waitingFields }

end Acp.Table
