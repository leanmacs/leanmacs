import AgentsApi.Table
import AgentsApiTest.Check

/-!
# Model tests: `AgentsApi/Table.lean`

`tableChecks`: the reducer's attention and activity over a table of events
(AC1 of acp-agents phase 7), an agent idle in the conversation with work
in flight among them, an agent whose prompt was refused, which is idle
and not watched, and a session opened or resumed again, whose new
process numbers its turns from 1; an event of the agent's settings,
which only counts as heard; the stall watchdog's verdict at its
deadline; the list's order; the minted id; the display name; a record
kept across a restart; and the table's tree, read back through the
store's codec and refused when it is not one. A session's item: kept
through the codec and across a restart, kept by every change, read as
none from a hand-written tree of the store's previous version, migrated,
and found by its reference alone, compared exactly. A user's name: the
display name while it is set, a title never overwriting it, kept by every
change, `quiet`, `fresh` and a restart and through the codec, and read as
none from a hand-written version-2 tree without it, the store still at
version 2. The test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open AgentsApi

/-- Record 1: `claude-code` in `/work/example`, as a session starts. -/
def r0 : AgentRecord :=
  { id := 1, agent := "claude-code", location := .local "/work/example" }

/-- `call-bash-1`, running the tests, with `status`. -/
def bash (status : String) : ToolCall :=
  { id := "call-bash-1", title := "Run the tests", kind := "execute", status }

/-- The work item of `call-bash-1`. -/
def bashItem : WorkItem :=
  WorkItem.of (bash "in_progress")

/-- `record` after each of `changes`, in order. -/
def after (record : AgentRecord) (changes : List Change) : AgentRecord :=
  changes.foldl AgentRecord.apply record

/-- Prompted, and its turn 1 begun. -/
def rowC : List Change :=
  [.prompted, .sent (some 1)]

/-- `rowC`, then a permission request parked as ticket 1. -/
def rowD : List Change :=
  rowC ++ [.event (.permission 1 (some 1) (bash "pending") #[])]

/-- `rowC`, then `call-bash-1` in progress. -/
def rowG : List Change :=
  rowC ++ [.event (.toolCall (bash "in_progress"))]

/-- `rowG`, then its turn's end. -/
def rowH : List Change :=
  rowG ++ [.event (.turnEnded 1 "end_turn")]

/-- `rowH`, then a visit: idle in the conversation with work in flight. -/
def rowI : List Change :=
  rowH ++ [.seen]

/-- One row of AC1's table: its name, the record it reaches, and the
attention and activity it must have. -/
structure Row where
  /-- The row's letter and what it is. -/
  name : String
  /-- The record its events reach. -/
  record : AgentRecord
  /-- Its attention. -/
  attention : Attention
  /-- Its activity. -/
  activity : Activity
  /-- What else must hold of it. -/
  holds : AgentRecord → Bool := fun _ => true

/-- AC1's table of events, each row from `r0`. -/
def rows : List Row :=
  [{ name := "a: no events", record := r0, attention := .idle, activity := .items #[] },
    { name := "b: prompted", record := after r0 [.prompted], attention := .working
      activity := .items #[] },
    { name := "c: prompted, sent 1", record := after r0 rowC, attention := .working
      activity := .items #[] },
    { name := "c2: prompted, the prompt refused: nothing in flight"
      record := after r0 [.prompted, .sent none], attention := .idle, activity := .items #[]
      holds := fun record => !record.awaiting && record.turn.isNone && !record.watched },
    { name := "d: c, permission 1", record := after r0 rowD, attention := .waiting
      activity := .items #[] },
    { name := "e: d, answered 1", record := after r0 (rowD ++ [.answered 1])
      attention := .working, activity := .items #[] },
    { name := "f: d, withdrawn 1", record := after r0 (rowD ++ [.event (.withdrawn 1)])
      attention := .working, activity := .items #[] },
    { name := "g: c, a tool call in progress", record := after r0 rowG, attention := .working
      activity := .items #[bashItem] },
    { name := "h: g, its turn's end", record := after r0 rowH, attention := .finished
      activity := .items #[bashItem] },
    { name := "i: h, seen: idle in the conversation with work in flight"
      record := after r0 rowI, attention := .idle, activity := .items #[bashItem] },
    { name := "j: i, the tool call completed"
      record := after r0 (rowI ++ [.event (.toolCall (bash "completed"))]), attention := .idle
      activity := .items #[] },
    { name := "k: the turn's end before the prompt's reply"
      record := after r0 [.prompted, .event (.turnEnded 1 "end_turn"), .sent (some 1)]
      attention := .finished, activity := .items #[] },
    { name := "l: g, stalled at its generation", record := after r0 (rowG ++ [.stalled 1])
      attention := .working, activity := .unknown },
    { name := "m: g, a stale stall", record := after r0 (rowG ++ [.stalled 0])
      attention := .working, activity := .items #[bashItem] },
    { name := "n: i, stalled while idle", record := after r0 (rowI ++ [.stalled 2])
      attention := .idle, activity := .items #[bashItem] },
    { name := "o: l, then a chunk",
      record := after r0 (rowG ++ [.stalled 1, .event (.chunk (some "msg-1") "More.")])
      attention := .working, activity := .items #[bashItem] },
    { name := "p: d, stalled at its generation while waiting"
      record := after r0 (rowD ++ [.stalled 1]), attention := .waiting, activity := .items #[] },
    { name := "q: a resumed session's replayed history adds no work"
      record :=
        after r0
          [.resumed "sess-0001", .event (.toolCall (bash "in_progress")),
            .event (.userChunk (some "msg-u1") "Read notes.txt."), .event (.title "Example title")]
      attention := .idle, activity := .items #[]
      holds := fun record =>
        record.name == "Example title" && record.sessionId == some "sess-0001" &&
          record.replaying },
    { name := "r: g, the session ended", record := after r0 (rowG ++ [.event (.ended (.exited 0))])
      attention := .finished, activity := .items #[]
      holds := (·.ended == some "the agent exited 0") },
    { name := "s: g, stopped", record := after r0 (rowG ++ [.stopped "session stopped"])
      attention := .idle, activity := .items #[]
      holds := (·.ended == some "session stopped") },
    { name := "t: a title of two lines", record := after r0 [.event (.title "Line one\nLine two")]
      attention := .idle, activity := .items #[], holds := (·.name == "Line one") },
    { name := "u: d across a restart", record := (after r0 rowD).afterRestart
      attention := .finished, activity := .items #[]
      holds := (·.ended == some "the editor restarted") },
    { name := "v: i across a restart", record := (after r0 rowI).afterRestart, attention := .idle
      activity := .items #[] },
    { name := "x: h across a restart, resumed and prompted: the new process's turn 1 is in flight"
      record := after (after r0 rowH).afterRestart ([.resumed "sess-0001"] ++ rowC)
      attention := .working, activity := .items #[] },
    { name := "y: h, a session opened again and prompted: the new process's turn 1 is in flight"
      record := after (after r0 rowI) ([.opened "sess-0002"] ++ rowC), attention := .working
      activity := .items #[] },
    { name := "z: x, its turn's end before the prompt's reply"
      record :=
        after (after r0 rowH).afterRestart
          [.resumed "sess-0001", .prompted, .event (.turnEnded 1 "end_turn"), .sent (some 1)]
      attention := .finished, activity := .items #[] }]

/-- `rowG`'s record, its tool call heard at `time` on the job clock, the
watchdog armed at its prompt, at the generation 0. -/
def heardAt (time : Nat) : AgentRecord :=
  after r0 (rowC ++ [.heardAt time, .event (.toolCall (bash "in_progress"))])

/-- The stall timeout. -/
def timeout : Nat :=
  AgentRecord.stallTimeout

/-- Two records of the table, `claude-code` 1 and 2. -/
def twoRecords : Array AgentRecord :=
  #[r0, { r0 with id := 2 }]

/-- The item a session works on, as a package names it. -/
def exampleItem : SessionItem :=
  { reference := "rdm:task/example", label := "Example task" }

/-- `r0` with `exampleItem`. -/
def itemRecord : AgentRecord :=
  { r0 with item := some exampleItem }

/-- `r0` with a user's name. -/
def namedRecord : AgentRecord :=
  { r0 with userName := some "Launcher check" }

/-- One change of each kind `AgentRecord.apply` takes, an event of each
kind the reducer acts on among them. -/
def everyChange : List Change :=
  [.prompted, .sent (some 1), .sent none, .event (.permission 1 (some 1) (bash "pending") #[]),
    .event (.withdrawn 1), .event (.toolCall (bash "in_progress")), .event (.title "T"),
    .event (.turnEnded 1 "end_turn"), .event (.ended (.exited 0)), .heardAt 1500, .answered 1,
    .opened "sess-0001", .resumed "sess-0001", .resuming, .seen, .stalled 0, .stopped "stop"]

/-- `r0`'s tree as the store's version 1 wrote it, field by field, with no
item: written out by hand, never by `encode`. -/
def versionOneRecord : Editor.Value :=
  .record
    [("id", .nat 1), ("agent", .str "claude-code"), ("source", .str "acp"),
      ("location", r0.location.encode), ("sessionId", .null), ("title", .null),
      ("pending", .list []), ("awaiting", .bool false), ("turn", .null), ("lastEnded", .nat 0),
      ("unread", .bool false), ("work", .list []), ("stalled", .bool false), ("heard", .nat 0),
      ("heardAt", .null), ("replaying", .bool false), ("ended", .null)]

/-- `itemRecord`'s tree as the store's version 2 wrote it before a user's
name was added, field by field: written out by hand, never by
`encode`. -/
def versionTwoRecord : Editor.Value :=
  match versionOneRecord with
  | .record fields => .record (fields ++ [("item", AgentRecord.encodeItem exampleItem)])
  | other => other

/-- The checks of `AgentsApi/Table.lean`. -/
def tableChecks : List Check :=
  [{  name :=
        "AC1: the reducer's attention and activity on a table of events, an agent idle in the conversation with work in flight among them"
      run := do
        let wrong :=
          rows.filter fun row =>
            row.record.attention != row.attention || row.record.activity != row.activity ||
              !row.holds row.record
        saw wrong.isEmpty
            s!"{wrong.map fun row => s!"{row.name}: {repr row.record.attention}, {repr row.record.activity}, {repr row.record}"}" },
    { name :=
        "AC1 w: an event for agent 2 changes agent 2's record alone, and one for an unknown id none"
      run := do
        let changed := Table.apply twoRecords { agent := 2, change := .prompted }
        let unknown := Table.apply twoRecords { agent := 3, change := .prompted }
        saw
            (changed[0]? == some r0 && (changed[1]?.map (·.attention)) == some .working &&
              unknown == twoRecords)
            s!"{repr changed}" },
    { name :=
        "the stall watchdog's verdict at its deadline: nothing while the agent is not working or has stalled; a stall at the generation it was armed at when nothing was heard since; armed again for the last batch's timeout when one came since; and a stall at the last batch's generation when that batch is a whole timeout old"
      run := do
        let deadline := 1000 + timeout
        let verdicts :=
          [(after r0 rowH).verdict 1 deadline, (after r0 (rowG ++ [.stalled 1])).verdict 1 deadline,
            (after r0 rowG).verdict 1 deadline, (heardAt 1500).verdict 0 deadline,
            (heardAt 1000).verdict 0 deadline, (after r0 rowG).verdict 0 deadline]
        let stalled := (after r0 rowG).apply (.stalled 1)
        saw
            (verdicts ==
                [.rest, .rest, .stall 1, .rearm (1500 + timeout) 1, .stall 1,
                  .rearm (deadline + timeout) 1] &&
              stalled.activity == .unknown &&
              (heardAt 1500).heardAt == some 1500 &&
              (after (heardAt 1500) [.event (.chunk (some "msg-1") "More.")]).heardAt ==
                some 1500 &&
              (heardAt 1500).afterRestart.heardAt.isNone &&
              (after (heardAt 1500) [.resumed "sess-0001"]).heardAt.isNone)
            s!"{repr verdicts}" },
    { name :=
        "an event of the agent's settings counts as heard and changes nothing else of the record"
      run := do
        let before := after r0 rowG
        let settings : Event :=
          .settings
            #[{ id := "model", name := "Model", kind := .model, value := "model-small"
                choices := #[{ id := "model-small", name := "Small" }] }]
        let heard := before.heardEvent settings
        saw (heard == { before with heard := before.heard + 1 }) s!"{repr heard}" },
    { name := "the stall watchdog watches a record while it is working and has not stalled"
      run := do
        saw
            (!r0.watched && (after r0 [.prompted]).watched && (after r0 rowG).watched &&
              !(after r0 rowD).watched &&
              !(after r0 (rowG ++ [.stalled 1])).watched &&
              !(after r0 rowH).watched)
            s!"{repr (after r0 rowG)}" },
    { name :=
        "the list's order is by attention, waiting, finished and unread, working and idle, then by id"
      run := do
        let records :=
          #[{ r0 with id := 5 }, after { r0 with id := 4 } rowG, after { r0 with id := 3 } rowH,
            after { r0 with id := 2 } rowD, { r0 with id := 1 }, after { r0 with id := 6 } rowD]
        let ids := (Table.ordered records).map (·.id)
        saw (ids == #[2, 6, 3, 4, 1, 5]) s!"{ids}" },
    { name :=
        "an id is minted one past the largest held, and the first is 1; a record added again replaces its own"
      run := do
        let added := Table.add twoRecords { r0 with title := some "Again" }
        saw
            (Table.mint #[] == 1 && Table.mint #[3, 1, 7] == 8 && added.size == 2 &&
              (added[0]?.bind (·.title)) == some "Again" &&
              (Table.add twoRecords { r0 with id := 9 }).size == 3)
            s!"{Table.mint #[3, 1, 7]}" },
    { name :=
        "the display name is the title's first line, trimmed and cut at sixty characters, or the agent and the id"
      run := do
        let long := String.ofList (List.replicate 70 'x')
        let names :=
          [r0.name, { r0 with title := some "  Tidy  \nmore" }.name,
            { r0 with title := some long }.name, { r0 with title := some " \nmore" }.name]
        saw
            (names ==
              ["claude-code 1", "Tidy", String.ofList (List.replicate 60 'x'), "claude-code 1"])
            s!"{names}" },
    { name :=
        "across a restart a record keeps its identity, workspace and title, loses what died with its process, is unread when it was cut off, and keeps an ending it had"
      run := do
        let working := (after r0 (rowG ++ [.event (.title "Example title")])).afterRestart
        let ended := (after r0 (rowG ++ [.event (.ended (.exited 0)), .seen])).afterRestart
        saw
            (working.id == 1 && working.location == r0.location &&
              working.title == some "Example title" &&
              working.unread &&
              working.work.isEmpty &&
              working.turn.isNone &&
              !working.awaiting &&
              working.heard == 0 &&
              working.ended == some "the editor restarted" &&
              ended.ended == some "the agent exited 0" &&
              !ended.unread)
            s!"{repr working}; {repr ended}" },
    { name :=
        "a resume forgets the ending and the unread mark, and a stop after it keeps its own reason"
      run := do
        let resuming := after r0.afterRestart [.resuming]
        let refused := after resuming [.stopped "the session did not resume: refused: gone"]
        saw
            (resuming.ended.isNone && resuming.attention == .idle &&
              refused.ended == some "the session did not resume: refused: gone")
            s!"{repr refused}" },
    { name :=
        "the table's tree is read back through the store's codec as it was written, its keep applying the restart, and a tree that is no table is refused"
      run := do
        let full : AgentRecord :=
          { after r0
              (rowD ++
                [.event (.toolCall (bash "in_progress")),
                  .event (.title "T")]) with
            sessionId := some "sess-0001",
            heardAt := some 1500, stalled := true, replaying := true
            ended := some "x", location := .reachable "ssh" "example" "/work/example" }
        let records := #[full, r0]
        let codec := Table.store.codec Table.keep
        let tree := Table.store.encode records
        let kept := codec.keep tree
        saw
            (Table.store.decode tree == some records &&
              kept.bind Table.store.decode == some (records.map AgentRecord.afterRestart) &&
              (Table.store.decode (.list [.record [("id", .str "1")]])).isNone &&
              (Table.store.decode (.str "agents")).isNone &&
              (codec.keep (.nat 1)).isNone)
            s!"{repr (Table.store.decode tree)}" },
    { name :=
        "a session's item is read back through the store's codec, and kept by its keep across a restart"
      run := do
        let records := #[itemRecord, after itemRecord rowG]
        let codec := Table.store.codec Table.keep
        let tree := Table.store.encode records
        saw
            (Table.store.decode tree == some records &&
              (codec.keep tree).bind Table.store.decode ==
                some (records.map AgentRecord.afterRestart) &&
              (records.map AgentRecord.afterRestart).all (·.item == some exampleItem))
            s!"{repr (Table.store.decode tree)}" },
    { name := "every change keeps a session's item, and so does a restart"
      run := do
        let lost :=
          everyChange.filter fun change =>
            (itemRecord.apply change).item != some exampleItem ||
              (itemRecord.apply change).afterRestart.item != some exampleItem
        let all := after itemRecord everyChange
        saw (lost.isEmpty && all.item == some exampleItem) s!"{repr lost}" },
    { name :=
        "the store is at version 2, and a record its version 1 wrote reads back migrated with no item; nothing else migrates"
      run := do
        let v1 := Editor.Value.list [versionOneRecord]
        let read := (Table.store.migrate 1 v1).bind Table.store.decode
        saw
            (Table.store.version == 2 && read == some #[{ r0 with item := none }] &&
              (Table.store.migrate 1 (.str "agents")).isNone &&
              (Table.store.migrate 2 v1).isNone)
            s!"{repr read}" },
    { name :=
        "a user's name is the display name, and a title the agent sets never overwrites it; with none the name is the title's, as before"
      run := do
        let titled := namedRecord.apply (.event (.title "Example title"))
        let plain := r0.apply (.event (.title "Example title"))
        saw
            (namedRecord.name == "Launcher check" && titled.name == "Launcher check" &&
              titled.title == some "Example title" &&
              plain.name == "Example title" &&
              r0.userName.isNone &&
              r0.name == "claude-code 1")
            s!"{titled.name}, {plain.name}" },
    { name := "every change, quiet, fresh and a restart keep a user's name, and so does the codec"
      run := do
        let lost :=
          everyChange.filter fun change =>
            (namedRecord.apply change).userName != namedRecord.userName ||
              (namedRecord.apply change).afterRestart.userName != namedRecord.userName
        let all := after namedRecord everyChange
        let records := #[namedRecord, after namedRecord rowG]
        let tree := Table.store.encode records
        saw
            (lost.isEmpty && all.userName == namedRecord.userName &&
              namedRecord.quiet.userName == namedRecord.userName &&
              namedRecord.fresh.userName == namedRecord.userName &&
              Table.store.decode tree == some records)
            s!"{repr lost}; {repr (Table.store.decode tree)}" },
    { name :=
        "a record the store's version 2 wrote before a user's name was added reads back with none, and the store stays at version 2"
      run := do
        let read := Table.store.decode (.list [versionTwoRecord])
        saw (Table.store.version == 2 && read == some #[itemRecord] && itemRecord.userName.isNone)
            s!"{repr read}" },
    { name :=
        "the records with an item reference are those whose item's reference is exactly it, in table order; one with no item never matches"
      run := do
        let withA := { r0 with item := some { reference := "rdm:a", label := "A" } }
        let records :=
          #[withA, { r0 with id := 2 },
            { r0 with
              id := 3, item := some { reference := "rdm:b", label := "B" } },
            { withA with id := 4 }]
        let found := (Table.withItem records "rdm:a").map (·.id)
        saw
            (found == #[1, 4] && (Table.withItem records "rdm:A").isEmpty &&
              (Table.withItem records "rdm:a ").isEmpty &&
              (Table.withItem records "").isEmpty)
            s!"{found}" }]

end AgentsApiTest
