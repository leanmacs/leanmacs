import Acp.Conversation.View
import Acp.Table.Every
import AcpTest.Acp.Table.List
import AcpTest.Check
import AcpTest.Support.View
import Editor.Test.Config

/-!
# Model tests: `Acp/Table/Every.lean`

`everyChecks`: every project's sessions, pure (agent-launcher-and-list
phase 5).

- **The order** (`everyOrder`): two projects' records, given shuffled,
  come out by attention, then by the project's place, then by id; archived
  records are left out; and one project alone is exactly its list's order
  less its archived records.
- **Next and previous** (`neighbour`): the sessions either side of one in
  the order, none past either end and none for an id the order does not
  hold.
- **A run of steps** (`step`, `stepOrder`): over waiting 1, finished 5,
  working 4 and idle 2, each step marking its session seen as a visit
  does, `}` from 1 walks 5, 4, 2 and stops, and `{` from 2 walks back 4,
  5, 1; a press outside the run (none held, or its last step visited
  another session) ranks 5 as idle; a session the run marked seen that
  runs again ranks as working.
- **The waiting sessions** (`firstWaiting`, `otherWaiting`): the first
  waiting session in the order, skipping the one pressed in, none when only
  that one waits, and the count of the others across both projects,
  archived ones left out.
- **`agent-switch`'s candidates** (`switchCandidates`): two projects'
  sessions, waiting first, each `<id> <name>` annotated with its group's
  title, its project and its age, an unknown age read as `-`.
- **The every-project list** (`everyRows`, `renderEvery`): its header
  counts across projects; under each attention group a row for each
  project with sessions in it, in the editor's order, and under that its
  sessions by id, indented four; a project with no session in a group has
  no row there; two projects of one name are never merged; the map of
  rows is none on the header, group and project rows, so the moves between
  session rows skip project rows; each group's fold covers its project
  rows; and every session row's cells sit at one set of stops. Its
  session rows are the order's sessions one for one, in the order, over a
  session of every attention in both projects, and narrowed; with `all`
  the archived ones follow (`everyListed`), under `Archived`, grouped by
  project.
- **The segment `agent-waiting`** (`waitingSegment`): `<n> waiting` in
  `mode-line.secondary` from the buffer's value, and no field at 0 or with
  no value.

The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open Editor
open Editor.Test
open Acp.Conversation (defaultView)

/-- The root of the second project's checkout. -/
def otherProjectRoot : String :=
  "/work/other"

/-- Agent `id` of `claude-code` at `root`. -/
def agentAt (root : String) (id : Nat) : AgentRecord :=
  { id, agent := "claude-code", location := .local root }

/-- Two projects' tables, each record given out of order: `example`
(first) holding waiting 7 and 1, idle 2 and working 5; `other` holding
working 4, waiting 3 and an archived 6 with a request pending. -/
def twoTables : Array (String × Array AgentRecord) :=
  #[("example",
      #[{ agentAt "/work/example" 7 with pending := #[1] }, agentAt "/work/example" 2,
        { agentAt "/work/example" 5 with awaiting := true },
        { agentAt "/work/example" 1 with
          pending := #[1], lastActivity := some 0 }]),
    ("other",
      #[{ agentAt otherProjectRoot 4 with awaiting := true },
        { agentAt otherProjectRoot 3 with
          pending := #[1], lastActivity := some 60000 },
        { agentAt otherProjectRoot 6 with
          pending := #[2], ended := some "session stopped", archived := true }])]

/-- The ids of `order`. -/
def placedIds (order : Array Acp.Table.Placed) : Array Nat :=
  order.map (·.record.id)

/-- The every-project list of `tables` under `filter`, unfiltered unless
the caller gives one, every session running, with `charWidths` and a gap
of 2. -/
def everyListOf (tables : Array (String × Array AgentRecord))
    (filter : Acp.Table.ListFilter := {}) : RichText × Array (Option Nat) :=
  let rows := Acp.Table.everyRows defaultView filter tables fun _ => { running := true }
  Acp.Table.renderEvery filter rows (charWidths rows) 2

/-- `twoTables` with a session of each attention in each project: a
finished, unread 8 in `example` and 9 in `other`, an idle 10 in `other`
and an archived 11 in `example`. -/
def everyAttention : Array (String × Array AgentRecord) :=
  twoTables.mapIdx fun index (name, records) =>
    if index == 0 then
      (name,
        records ++
          #[{ agentAt "/work/example" 8 with unread := true },
            { agentAt "/work/example" 11 with
              ended := some "session stopped", archived := true }])
    else
      (name,
        records ++
          #[{ agentAt otherProjectRoot 9 with unread := true }, agentAt otherProjectRoot 10])

/-- One project's table holding waiting 1, finished 5, working 4 and idle
2: the order 1, 5, 4, 2. -/
def stepTable : Array (String × Array AgentRecord) :=
  #[("example",
      #[{ agentAt "/work/example" 1 with pending := #[1] },
        { agentAt "/work/example" 5 with unread := true },
        { agentAt "/work/example" 4 with awaiting := true }, agentAt "/work/example" 2])]

/-- `tables` with the record of the agent `id` changed by `change`. -/
def changedIn (tables : Array (String × Array AgentRecord)) (id : Nat)
    (change : AgentRecord → AgentRecord) : Array (String × Array AgentRecord) :=
  tables.map fun (name, records) =>
    (name, records.map fun record => if record.id == id then change record else record)

/-- The sessions `presses` steps from the agent `start` visit, after or
before it, with `run` held at the first, each visit marking its session
seen as `agent-visit` does, stopping at the first press that finds none;
then the tables and the run after the last. -/
def stepWalk (tables : Array (String × Array AgentRecord)) (run : Option Acp.Table.Stepping)
    (start : Nat) (forward : Bool) (presses : Nat) :
    Array Nat × Array (String × Array AgentRecord) × Option Acp.Table.Stepping :=
  Id.run do
    let mut tables := tables
    let mut run := run
    let mut current := start
    let mut visited := #[]
    for _ in [0:presses] do
      match Acp.Table.step tables run current forward with
      | some (placed, next) =>
        tables := changedIn tables placed.record.id fun record => { record with unread := false }
        run := some next
        current := placed.record.id
        visited := visited.push current
      | none =>
        break
    return (visited, tables, run)

/-- The fields of the segment `agent-waiting` in a window on a buffer that
holds `locals`, as texts and faces. -/
def waitingTexts (locals : Array (String × Value)) : Array (String × String) :=
  (Acp.Table.waitingSegment.fields (loopContext { loopLean with locals })).map fun field =>
    (field.text, field.face.name)

/-- The checks of `Acp/Table/Every.lean`. -/
def everyChecks : List Check :=
  let order := Acp.Table.everyOrder twoTables
  [{  name :=
        "phase 5: every project's sessions are ordered by attention, then the project's place, then id, archived ones left out"
      run := do
        let projects := order.map fun placed => (placed.project, placed.projectName)
        saw
            (placedIds order == #[1, 7, 3, 5, 4, 2] &&
              projects ==
                #[(0, "example"), (0, "example"), (1, "other"), (0, "example"), (1, "other"),
                  (0, "example")])
            s!"{placedIds order}; {projects}" },
    { name :=
        "phase 5: one project's slice of the order is exactly its list's order less its archived records"
      run := do
        let records :=
          eightAgents.push
            { agentRecord 9 with
              ended := some "session stopped", archived := true }
        let alone := placedIds (Acp.Table.everyOrder #[("example", records)])
        let listed := (Table.ordered records).filter (!·.archived) |>.map (·.id)
        saw (alone == listed && !alone.contains 9) s!"{alone}; {listed}" },
    { name :=
        "phase 5: the next and previous sessions are the neighbours in the order, none past either end and none for an id the order does not hold"
      run := do
        let step (id : Nat) (forward : Bool) :=
          (Acp.Table.neighbour order id forward).map (·.record.id)
        saw
            (step 3 true == some 5 && step 3 false == some 7 && step 2 true == none &&
              step 1 false == none &&
              step 6 true == none &&
              step 99 false == none)
            s!"{step 3 true} {step 3 false} {step 2 true} {step 1 false} {step 6 true}" },
    { name :=
        "phase 5 review: a run of steps walks every session in the order though a visit marks a finished one seen: } from 1 visits 5, 4, 2 and stops; { from 2 visits 4, 5, 1"
      run := do
        let (forward, seen, run) := stepWalk stepTable none 1 true 4
        let (back, _, _) := stepWalk seen run 2 false 4
        let fresh := (Acp.Table.step seen none 5 true).map (·.1.record.id)
        let elsewhere :=
          (Acp.Table.step seen (some { visited := 4, seen := #[5] }) 5 true).map (·.1.record.id)
        let restarted := changedIn seen 5 fun record => { record with awaiting := true }
        let working (forward : Bool) :=
          (Acp.Table.step restarted (some { visited := 5, seen := #[5] }) 5 forward).map
            (·.1.record.id)
        saw
            (forward == #[5, 4, 2] && run == some { visited := 2, seen := #[5] } &&
              back == #[4, 5, 1] &&
              placedIds (Acp.Table.stepOrder seen #[5]) == #[1, 5, 4, 2] &&
              placedIds (Acp.Table.stepOrder seen #[]) == #[1, 4, 2, 5] &&
              fresh == none &&
              elsewhere == none &&
              working true == some 2 &&
              working false == some 4)
            s!"forward {forward}; run {repr run}; back {back}; fresh {fresh}; elsewhere {elsewhere}; working {working true} {working false}" },
    { name :=
        "phase 5: the first waiting session in the order skips the one pressed in, none when only it waits; the count of the other waiting sessions spans both projects and leaves archived ones out"
      run := do
        let first (except : Option Nat) := (Acp.Table.firstWaiting order except).map (·.record.id)
        let alone :=
          Acp.Table.everyOrder
            #[("example", #[{ agentAt "/work/example" 1 with pending := #[1] }]),
              ("other", #[agentAt otherProjectRoot 2])]
        saw
            (first none == some 1 && first (some 1) == some 7 && first (some 5) == some 1 &&
              (Acp.Table.firstWaiting alone (some 1)).isNone &&
              Acp.Table.otherWaiting order none == 3 &&
              Acp.Table.otherWaiting order (some 1) == 2 &&
              Acp.Table.otherWaiting order (some 3) == 2 &&
              Acp.Table.otherWaiting alone (some 1) == 0)
            s!"{first none} {first (some 1)} {Acp.Table.otherWaiting order none}" },
    { name :=
        "phase 5: agent-switch's candidates are both projects' sessions in the order, waiting first, each its id and name annotated with its group, its project and its age, an unknown age read as -"
      run := do
        let candidates :=
          Acp.Table.switchCandidates order fun record => record.lastActivity.map (60000 - ·)
        let fields := candidates.map fun candidate => (candidate.text, candidate.annotation)
        saw
            (fields ==
              #[("1 claude-code 1", some "Waiting · example · 1m"),
                ("7 claude-code 7", some "Waiting · example · -"),
                ("3 claude-code 3", some "Waiting · other · now"),
                ("5 claude-code 5", some "Working · example · -"),
                ("4 claude-code 4", some "Working · other · -"),
                ("2 claude-code 2", some "Idle · example · -")])
            s!"{fields}" },
    { name :=
        "phase 5: the every-project list's header counts across projects; under each attention group a row for each project with sessions in it, in order, and under it its sessions by id, indented four; a project with no session in a group has none there"
      run := do
        let (rich, _) := everyListOf twoTables
        let lines := textRows rich
        saw
            (lines ==
              #["agents · every project", "3 waiting · 2 working · 1 idle", "", "Waiting",
                "  example", "    1 claude-code 1 claude-code example - ? permission",
                "    7 claude-code 7 claude-code example - ? permission", "  other",
                "    3 claude-code 3 claude-code other - ? permission", "Working", "  example",
                "    5 claude-code 5 claude-code example - nothing in flight", "  other",
                "    4 claude-code 4 claude-code other - nothing in flight", "Idle", "  example",
                "    2 claude-code 2 claude-code example -"])
            s!"{lines}" },
    { name :=
        "phase 5 review: the every-project list's session rows are the order's sessions, one for one and in the order, across every attention of both projects, so its n and p step as } and { do; with all, the archived ones follow, by project then id"
      run := do
        let sessions (filter : Acp.Table.ListFilter) :=
          (everyListOf everyAttention filter).2.filterMap id
        let listed (filter : Acp.Table.ListFilter) :=
          placedIds ((Acp.Table.everyListed everyAttention).filter (filter.keeps ·.record))
        let ordered := placedIds (Acp.Table.everyOrder everyAttention)
        saw
            (sessions {} == ordered && ordered == #[1, 7, 3, 8, 9, 5, 4, 2, 10] &&
              listed {} == ordered &&
              sessions { all := true } == listed { all := true } &&
              listed { all := true } == ordered ++ #[11, 6] &&
              sessions { name := some "claude-code 1" } == #[1, 10])
            s!"{sessions {}}; {ordered}; {sessions { all := true }}; {listed { all := true }}" },
    { name :=
        "phase 5 review: with all, the every-project list's archived sessions go last under Archived, grouped by project in the editor's order"
      run := do
        let lines := textRows (everyListOf everyAttention { all := true }).1
        let tail := lines.extract (lines.size - 5) lines.size
        saw
            (lines[0]? == some "agents · every project · all" &&
              tail ==
                #["Archived", "  example", "    11 claude-code 11 claude-code example -", "  other",
                  "    6 claude-code 6 claude-code other - ? permission"])
            s!"{lines}" },
    { name := "phase 5: two projects of one name each have their own row, never merged"
      run := do
        let lines :=
          textRows
            (everyListOf
                #[("example", #[agentAt "/work/example" 1]),
                  ("example", #[agentAt "/work/example2" 2])]).1
        saw
            (lines.extract 3 lines.size ==
              #["Idle", "  example", "    1 claude-code 1 claude-code example -", "  example",
                "    2 claude-code 2 claude-code example2 -"])
            s!"{lines}" },
    { name :=
        "phase 5: the every-project list's map of rows is none on the header, group and project rows; next and previous skip project rows; each group's fold covers its project rows; every session row's cells sit at one set of stops"
      run := do
        let (rich, map) := everyListOf twoTables
        let lines := textRows rich
        let never := fun _ => false
        let fold (key title : String) (first last count : Nat) : Foldable :=
          { start := rowStart lines first, stop := rowStart lines (last + 1), key
            text := s!"{title} ({count})" }
        let xsOf (row : Nat) :=
          (rich.stops.filter fun stop =>
                rowStart lines row ≤ stop.offset && stop.offset < rowStart lines (row + 1)).map
            (·.x)
        saw
            (map ==
                #[none, none, none, none, none, some 1, some 7, none, some 3, none, none, some 5,
                  none, some 4, none, none, some 2] &&
              Acp.Table.nextSession map never 6 == some 8 &&
              Acp.Table.previousSession map never 8 == some 6 &&
              Acp.Table.nextSession map never 13 == some 16 &&
              rich.folds ==
                #[fold "group waiting" "Waiting" 3 8 3, fold "group working" "Working" 9 13 2,
                  fold "group idle" "Idle" 14 16 1] &&
              !(xsOf 5).isEmpty &&
              xsOf 5 == xsOf 8 &&
              -- The idle row has no last cell, so no stop for it.
              (xsOf 5).extract 0 4 == xsOf 16)
            s!"{map}; {repr rich.folds}; {xsOf 5} {xsOf 8} {xsOf 16}" },
    { name :=
        "phase 5: the segment agent-waiting draws 2 waiting in mode-line.secondary from the buffer's value, and no field at 0 or with no value"
      run := do
        let two := waitingTexts #[(Acp.Table.waitingName, .nat 2)]
        let zero := waitingTexts #[(Acp.Table.waitingName, .nat 0)]
        let none_ := waitingTexts #[]
        saw
            (two == #[("2 waiting", "mode-line.secondary")] && zero.isEmpty && none_.isEmpty &&
              Acp.Table.waitingSegment.name == "agent-waiting" &&
              Acp.Table.waitingName == "agent-waiting")
            s!"{two}; {zero}; {none_}" }]

end AcpTest
