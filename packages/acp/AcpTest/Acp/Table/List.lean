import Acp.Conversation.View
import Acp.Table.List
import AcpTest.Check
import AcpTest.Support.View

/-!
# Model tests: `Acp/Table/List.lean` and the default view's `listed`

`listChecks`: a project's agents list as the default view shows it
(agent-launcher-and-list phase 3).

- **Criterion 1**: the default view's cells of a waiting, a finished, a
  working and an idle session: id, name, agent, workspace, age and what it
  wants; the age's words at their bounds; an item's label after the name.
- **Criterion 2**: the rows grouped under `Waiting`, `Finished, unread`,
  `Working` and `Idle`, in that order, each group keeping the list's order
  by id, and an empty group not shown.
- **Criterion 4**: the header's counts of waiting, working and idle
  sessions, and `no sessions` with none shown.
- **Criterion 5**: an archived session has no row, no count and no place
  in the map of rows.
- **Criterion 6**: the workspace cell is the branch its workspace reports
  in the workspace table (`branchOf`), or the root's last segment, never
  the root.
- **Agent-launcher-and-list phase 4**: the list's filter (`ListFilter`):
  archived sessions kept only with `all`, under a trailing `Archived`
  group with its own fold and out of the counts (criterion 4), and a
  narrowing by display name with the header saying it; and the moves to
  the next and previous session row over the map of rows, skipping hidden
  rows (`nextSession`, `previousSession`).
- **Supporting**: the cells of every row aligned in columns at one set of
  stops, a cell's face drawn over it, trailing empty cells dropped and a
  line feed in a cell read as a space; each group a fold over its rows;
  the map of rows and `rowOf`; and a view whose `listed` adds a cell
  shows it.

Widths are a point a character (`charWidths`) and the gap 2 points, so
the stops can be counted by hand. Rows are read from the description's
text (`textRows`). The test driver's root, `AcpTest/Model.lean`, runs
them.
-/

namespace AcpTest

open AgentsApi
open Acp.Conversation (defaultView)

/-- Agent `id` of `claude-code` in `/work/example`. -/
def agentRecord (id : Nat) : AgentRecord :=
  { id, agent := "claude-code", location := .local "/work/example" }

/-- `call-bash-1` in flight. -/
def bashWork : WorkItem :=
  { id := "call-bash-1", title := "Run the tests", kind := "execute" }

/-- Four agents, one of each attention: 1 working with a call in flight, 2
waiting, 3 finished with a call in flight, and 4 idle. -/
def fourAgents : Array AgentRecord :=
  #[{ agentRecord 1 with
      awaiting := true, work := #[bashWork], sessionId := some "sess-0001" },
    { agentRecord 2 with
      pending := #[1], sessionId := some "sess-0002" },
    { agentRecord 3 with
      unread := true, work := #[bashWork], sessionId := some "sess-0003" },
    { agentRecord 4 with sessionId := some "sess-0004" }]

/-- Each cell of `rows` a point a character wide. -/
def charWidths (rows : Array Acp.Table.ListedRow) : Array (Array Nat) :=
  rows.map (·.cells.map (·.text.length))

/-- The agents list of `example` under `filter` as `view` lists `records`,
every session running, with `charWidths` and a gap of 2. -/
def listWith (filter : Acp.Table.ListFilter) (view : ConversationView)
    (records : Array AgentRecord) : Editor.RichText × Array (Option Nat) :=
  let rows := Acp.Table.rows view filter records fun _ => { running := true }
  Acp.Table.render "example" filter rows (charWidths rows) 2

/-- The agents list of `example` as `view` lists `records`, unfiltered. -/
def listOf (view : ConversationView) (records : Array AgentRecord) :
    Editor.RichText × Array (Option Nat) :=
  listWith {} view records

/-- The byte where row `row` of `lines` starts, each line ended by a line
feed. -/
def rowStart (lines : Array String) (row : Nat) : Nat :=
  (lines.extract 0 row).foldl (fun total line => total + line.utf8ByteSize + 1) 0

/-- Eight agents, two of each attention, their ids mixed: waiting 5 and 2,
finished 7 and 1, working 3 and 8, idle 6 and 4. -/
def eightAgents : Array AgentRecord :=
  #[{ agentRecord 5 with pending := #[1] }, { agentRecord 7 with unread := true },
    { agentRecord 3 with awaiting := true }, { agentRecord 6 with sessionId := some "s" },
    { agentRecord 2 with pending := #[2] }, { agentRecord 1 with unread := true },
    { agentRecord 8 with awaiting := true }, agentRecord 4]

/-- The cells' texts the default view gives `record` shown as `shown`. -/
def cellTexts (record : AgentRecord) (shown : ListedShown) : Array String :=
  (defaultView.listed record shown).map (·.text)

/-- The checks of the agents list. -/
def listChecks : List Check :=
  [{  name :=
        "criterion 1: the default view's row of a waiting, a finished, a working and an idle session is its id, name, agent, workspace, age and what it wants"
      run := do
        let waiting := { agentRecord 1 with pending := #[1] }
        let finished :=
          { agentRecord 2 with
            unread := true, lastLine := some "Done. The endpoint returns…" }
        let working :=
          { agentRecord 3 with
            awaiting := true, work := #[bashWork] }
        let idle := agentRecord 4
        let ended := { agentRecord 5 with ended := some "the editor restarted" }
        let rows :=
          #[cellTexts waiting
              { running := true, age := some 120000
                permission := some "Edit lean/Editor/Loop.lean" },
            cellTexts waiting { running := true },
            cellTexts finished { running := true, age := some 0 },
            cellTexts working { running := true }, cellTexts idle { running := true },
            cellTexts ended { running := false }, cellTexts idle { running := false }]
        saw
            (rows ==
              #[#["1", "claude-code 1", "claude-code", "example", "2m",
                  "? Edit lean/Editor/Loop.lean"],
                #["1", "claude-code 1", "claude-code", "example", "-", "? permission"],
                #["2", "claude-code 2", "claude-code", "example", "now",
                  "Done. The endpoint returns…"],
                #["3", "claude-code 3", "claude-code", "example", "-",
                  "1 in flight (Run the tests)"],
                #["4", "claude-code 4", "claude-code", "example", "-", ""],
                #["5", "claude-code 5", "claude-code", "example", "-",
                  "ended: the editor restarted"],
                #["4", "claude-code 4", "claude-code", "example", "-", "not running"]])
            s!"{rows}" },
    { name :=
        "the age reads - when unknown, now under a minute, then minutes, hours and days, each rounded down"
      run := do
        let words :=
          [none, some 0, some 59999, some 60000, some (15 * 60000 - 1), some 3599999, some 3600000,
                some (3 * 3600000), some 86399999, some 86400000, some (2 * 86400000 + 1)].map
            Acp.Conversation.ageWords
        saw (words == ["-", "now", "now", "1m", "14m", "59m", "1h", "3h", "23h", "1d", "2d"])
            s!"{words}" },
    { name :=
        "criterion 6: the branch a session's workspace cell names is the one the workspace table reports for its location (`branchOf`, which the list draws with); none where no workspace is"
      run := do
        let root : System.FilePath := "/work/editor-project__worktrees/usage-spike"
        let record := { agentRecord 1 with location := .local root }
        let found :=
          Editor.Workspace.Found.ofGit
            { toplevel := root, commonDir := "/work/editor-project/.git"
              branch := .named "flake-root" } none
        let workspaces := ({} : Editor.Workspace.Table).record root 0 (some found)
        let cellOf (record : AgentRecord) :=
          cellTexts record
            { running := true, branch := Acp.Table.branchOf workspaces record.location }
        let named := cellOf record
        let elsewhere := cellOf (agentRecord 2)
        saw (named[3]? == some "flake-root" && elsewhere[3]? == some "example")
            s!"{named}; {elsewhere}" },
    { name :=
        "criterion 6: the workspace cell names the branch checked out, or the worktree's last path segment when there is none or HEAD is detached, never the absolute root"
      run := do
        let record :=
          { agentRecord 1 with location := .local "/work/editor-project__worktrees/usage-spike" }
        let named := cellTexts record { running := true, branch := some (.named "flake-root") }
        let none_ := cellTexts record { running := true }
        let detached := cellTexts record { running := true, branch := some .detached }
        saw
            (named[3]? == some "flake-root" && none_[3]? == some "usage-spike" &&
              detached[3]? == some "usage-spike" &&
              ([named, none_, detached].all fun cells =>
                cells.all fun cell => (cell.splitOn "/work").length == 1))
            s!"{named}; {none_}; {detached}" },
    { name := "a session started on an item names the item's label after its name"
      run := do
        let record :=
          { agentRecord 1 with
            item := some { reference := "rdm:task/example", label := "Example task" } }
        let cells := cellTexts record { running := true }
        saw (cells[1]? == some "claude-code 1 · Example task") s!"{cells}" },
    { name :=
        "criterion 2: the rows are grouped under Waiting, Finished, unread, Working and Idle, in that order, each group in the list's order by id; a group with no session is not shown"
      run := do
        let (rich, map) := listOf defaultView eightAgents
        let lines := textRows rich
        let ids := map.filterMap id
        let (noFinished, _) :=
          listOf defaultView (eightAgents.filter fun record => record.attention != .finished)
        saw
            (lines[3]? == some "Waiting" && lines[6]? == some "Finished, unread" &&
              lines[9]? == some "Working" &&
              lines[12]? == some "Idle" &&
              lines.size == 15 &&
              ids == #[2, 5, 1, 7, 3, 8, 4, 6] &&
              lines[4]? == some "  2 claude-code 2 claude-code example - ? permission" &&
              !(textRows noFinished).contains "Finished, unread" &&
              (textRows noFinished).contains "Working")
            s!"{lines}; {ids}" },
    { name :=
        "criterion 4: the header names the project and counts its waiting, working and idle sessions, and says no sessions when none is shown"
      run := do
        let records :=
          #[{ agentRecord 1 with pending := #[1] }, { agentRecord 2 with pending := #[2] },
            { agentRecord 3 with awaiting := true }, { agentRecord 4 with unread := true },
            agentRecord 5, agentRecord 6, agentRecord 7]
        let lines := textRows (listOf defaultView records).1
        let none_ := textRows (listOf defaultView #[]).1
        saw
            (lines.extract 0 3 == #["agents · example", "2 waiting · 1 working · 3 idle", ""] &&
              none_ == #["agents · example", "no sessions", ""])
            s!"{lines}; {none_}" },
    { name :=
        "criterion 5: an archived session has no row, no count and no place in the map of rows, and the same session not archived has all three"
      run := do
        let ended := { agentRecord 9 with ended := some "session stopped" }
        let (archived, archivedMap) :=
          listOf defaultView #[agentRecord 1, { ended with archived := true }]
        let (kept, keptMap) := listOf defaultView #[agentRecord 1, ended]
        let rows := textRows archived
        let keptRows := textRows kept
        saw
            (rows ==
                #["agents · example", "0 waiting · 0 working · 1 idle", "", "Idle",
                  "  1 claude-code 1 claude-code example -"] &&
              !archivedMap.contains (some 9) &&
              keptRows[1]? == some "0 waiting · 0 working · 2 idle" &&
              keptRows[5]? == some "  9 claude-code 9 claude-code example -" &&
              keptMap.contains (some 9) &&
              Acp.Table.visible {} #[{ ended with archived := true }] == #[])
            s!"{rows}; {keptRows}" },
    { name :=
        "every session row's cells sit at one set of stops, each column past the widest cell of the one before it and the gap; a cell's face is drawn over its bytes; trailing empty cells are dropped and a line feed in a cell reads as a space"
      run := do
        let face : Editor.FaceName := ⟨"agent.list.wide"⟩
        let view :=
          { defaultView with
            listed := fun record _ =>
              if record.id == 1 then
                #[{ text := "1" }, { text := "aaaa" }, { text := "c" }, { text := "" }]
              else
                if record.id == 2 then
                  #[{ text := "2" }, { text := "b", face := some face }, { text := "d\ne" }]
                else #[{ text := "" }, { text := "" }] }
        let (rich, map) := listOf view #[agentRecord 1, agentRecord 2, agentRecord 3]
        let lines := textRows rich
        let row1 := rowStart lines 4
        let row2 := rowStart lines 5
        saw
            (lines.extract 3 7 == #["Idle", "  1 aaaa c", "  2 b d e", "  "] && map.size == 7 &&
              rich.stops ==
                #[{ offset := row1 + 4, x := 5 }, { offset := row1 + 9, x := 11 },
                  { offset := row2 + 4, x := 5 }, { offset := row2 + 6, x := 11 }] &&
              rich.spans == #[{ start := row2 + 4, stop := row2 + 5, face }])
            s!"{lines}; {repr rich.stops}; {repr rich.spans}" },
    { name :=
        "each group is a fold keyed group <attention>, over its group row through its last session row, its placeholder the group's title and count, declared unfolded"
      run := do
        let (rich, _) := listOf defaultView eightAgents
        let lines := textRows rich
        let fold (key title : String) (first : Nat) : Editor.Foldable :=
          { start := rowStart lines first, stop := rowStart lines (first + 3), key
            text := s!"{title} (2)" }
        saw
            (rich.folds ==
              #[fold "group waiting" "Waiting" 3, fold "group finished" "Finished, unread" 6,
                fold "group working" "Working" 9, fold "group idle" "Idle" 12])
            s!"{repr rich.folds}" },
    { name :=
        "the map of rows names each session row's agent and no other row's, and rowOf finds an agent's row"
      run := do
        let (_, map) := listOf defaultView eightAgents
        saw
            (map.size == 15 && map[0]? == some none && map[3]? == some none &&
              map[4]? == some (some 2) &&
              map[14]? == some (some 6) &&
              Acp.Table.rowOf map 7 == some 8 &&
              (Acp.Table.rowOf map 9).isNone)
            s!"{map}" },
    { name := "a view whose listed adds a cell shows it in the session's row"
      run := do
        let view :=
          { defaultView with
            listed := fun record shown =>
              (defaultView.listed record shown).push { text := "more" } }
        let lines := textRows (listOf view #[{ agentRecord 1 with awaiting := true }]).1
        saw (lines[4]? == some "  1 claude-code 1 claude-code example - nothing in flight more")
            s!"{lines}" },
    { name :=
        "phase 4: the filter keeps archived sessions only with all set, and a narrowing keeps the sessions whose display name holds its text, ignoring case, in the list's order"
      run := do
        let records :=
          #[{ agentRecord 3 with userName := some "Fix Flake root" }, agentRecord 2,
            { agentRecord 1 with title := some "the flake in CI" },
            { agentRecord 4 with
              ended := some "session stopped", archived := true }]
        let ids (filter : Acp.Table.ListFilter) := (Acp.Table.visible filter records).map (·.id)
        saw
            (ids {} == #[1, 2, 3] && ids { all := true } == #[1, 2, 3, 4] &&
              ids { name := some "FLAKE" } == #[1, 3] &&
              ids { name := some "claude-code 2" } == #[2] &&
              ids { name := some "nothing" } == #[])
            s!"{ids {}} {ids { all := true }} {ids { name := some "FLAKE" }}" },
    { name :=
        "phase 4's criterion 4: with all set, an archived session's row goes under a trailing Archived group, folded by the key group archived with the placeholder Archived (1), its map entry its id, and the counts leave it out"
      run := do
        let archived :=
          { agentRecord 9 with
            ended := some "session stopped", archived := true }
        let other :=
          { agentRecord 7 with
            ended := some "session stopped", archived := true }
        let (rich, map) := listWith { all := true } defaultView #[agentRecord 1, archived, other]
        let lines := textRows rich
        let (one, _) := listWith { all := true } defaultView #[agentRecord 1, archived]
        let oneLines := textRows one
        saw
            (lines ==
                #["agents · example · all", "0 waiting · 0 working · 1 idle", "", "Idle",
                  "  1 claude-code 1 claude-code example -", "Archived",
                  "  7 claude-code 7 claude-code example -",
                  "  9 claude-code 9 claude-code example -"] &&
              map == #[none, none, none, none, some 1, none, some 7, some 9] &&
              rich.folds.back? ==
                some
                  { start := rowStart lines 5, stop := rowStart lines 8, key := "group archived"
                    text := "Archived (2)" } &&
              one.folds.back?.map (·.text) == some "Archived (1)" &&
              oneLines[5]? == some "Archived")
            s!"{lines}; {map}; {repr rich.folds}" },
    { name :=
        "phase 4: a narrowed list's header ends with the narrowing and counts only the rows shown; with neither all nor a narrowing the header is unchanged"
      run := do
        let records :=
          #[{ agentRecord 1 with pending := #[1] },
            { agentRecord 2 with userName := some "Fix flake" }]
        let narrowed := textRows (listWith { name := some "flake" } defaultView records).1
        let both := textRows (listWith { all := true, name := some "flake" } defaultView records).1
        let plain := textRows (listOf defaultView records).1
        saw
            (narrowed.extract 0 2 ==
                #["agents · example · names with \"flake\"", "0 waiting · 0 working · 1 idle"] &&
              narrowed.size == 5 &&
              both[0]? == some "agents · example · all · names with \"flake\"" &&
              plain.extract 0 2 == #["agents · example", "1 waiting · 0 working · 1 idle"])
            s!"{narrowed}; {both}; {plain}" },
    { name :=
        "phase 4: next and previous session skip the header's rows, group rows and hidden rows, go from a group row to its first session or the last above it, and find none past either end"
      run := do
        -- Rows: header 0-2, Waiting 3, agent 2 at 4, Idle 5, agent 4 at 6, agent 6 at 7.
        let map : Array (Option Nat) := #[none, none, none, none, some 2, none, some 4, some 6]
        let shown (_ : Nat) := false
        let hidden (row : Nat) := row == 6 || row == 7
        let next := Acp.Table.nextSession map shown
        let previous := Acp.Table.previousSession map shown
        saw
            (next 0 == some 4 && next 4 == some 6 && next 3 == some 4 && next 5 == some 6 &&
              next 7 == none &&
              previous 7 == some 6 &&
              previous 6 == some 4 &&
              previous 5 == some 4 &&
              previous 4 == none &&
              previous 0 == none &&
              Acp.Table.nextSession map hidden 4 == none &&
              Acp.Table.previousSession map hidden 7 == some 4)
            s!"{next 0} {next 4} {previous 7} {previous 4}" }]

end AcpTest
