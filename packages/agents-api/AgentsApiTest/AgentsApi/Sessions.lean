import AgentsApi.Sessions
import AgentsApiTest.Check
import Editor.Command.Dispatch
import Editor.Test.Models

/-!
# Model tests: `AgentsApi/Sessions.lean`

`sessionsChecks`: `AgentsApi.sessionsWithItem` as the loop runs it, on the
editor's models, from an editor state holding two projects, each with an
agent table in its store (`Table.store`). It finds the records of both
projects whose item's reference is the one asked for, and none of another
reference or with no item: the first project's in table order, then the
second's, the projects in the editor's order. The filter within one table
is `Table.withItem`'s, pinned by `tableChecks`
(`AgentsApiTest/AgentsApi/Table.lean`). The test driver's root,
`AgentsApiTest/Model.lean`, runs them.
-/

namespace AgentsApiTest

open Editor
open Editor.Test
open AgentsApi

/-- The reference the check asks for. -/
def askedReference : String :=
  "rdm:task/shared"

/-- A record of `agent`, numbered `id`, in `root`, working on the item of
`reference`, or on none. -/
def sessionRecord (id : Nat) (agent root : String) (reference : Option String) : AgentRecord :=
  { id, agent, location := .local root
    item := reference.map fun reference => { reference, label := s!"item {id}" } }

/-- The first project, and its table: a record of the asked reference, one
of another, one with no item, and a second of the asked reference. -/
def firstProject : Project × Array AgentRecord :=
  (Project.ofRemote "git@example.com:first.git",
    #[sessionRecord 1 "claude-code" "/work/first" (some askedReference),
      sessionRecord 2 "claude-code" "/work/first" (some "rdm:task/other"),
      sessionRecord 3 "codex" "/work/first" none,
      sessionRecord 4 "codex" "/work/first" (some askedReference)])

/-- The second project, and its table: a record of another reference, then
one of the asked reference. -/
def secondProject : Project × Array AgentRecord :=
  (Project.ofRemote "git@example.com:second.git",
    #[sessionRecord 1 "codex" "/work/second" (some "rdm:task/other"),
      sessionRecord 2 "claude-code" "/work/second" (some askedReference)])

/-- An editor state holding `projects`, in order, each with its table kept
under `Table.store`. -/
def stateWithTables (projects : Array (Project × Array AgentRecord)) : EditorState :=
  { EditorState.none with
    workspaces :=
      {
        projects :=
          projects.map fun (project, records) =>
            (project, #[(Table.store.name, Table.store.encode records)]) } }

/-- What `sessionsWithItem reference` returns, as the loop runs it from
`state` on the editor's models, with the project's root and the record's
id of each; `none` when it does not finish. -/
def foundIn (state : EditorState) (reference : String) : Option (List (String × Nat)) :=
  let asking : EditorM (Guarded (Array AgentRecord) × EditorState) :=
    EditorM.dispatched (sessionsWithItem reference) {} state
  match asking.runModel editorModel with
  | (.ok (.finished records, _), _) =>
    some <|
      records.toList.map fun record =>
        ((record.location.root?.map (·.toString)).getD "?", record.id)
  | _ => none

/-- The checks of `AgentsApi/Sessions.lean`. -/
def sessionsChecks : List Check :=
  [{  name :=
        "sessionsWithItem searches every project: the records of the asked reference, the first project's in table order, then the second's, and none for a reference no record names"
      run :=
        let state := stateWithTables #[firstProject, secondProject]
        let found := foundIn state askedReference
        let none' := foundIn state "rdm:task/nobody"
        saw
          (found == some [("/work/first", 1), ("/work/first", 4), ("/work/second", 2)] &&
            none' == some [])
          s!"found {found}; for another reference {none'}" }]

end AgentsApiTest
