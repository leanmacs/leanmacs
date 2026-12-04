import AgentsApi.Table
import Editor.Api

/-!
# The sessions that work on an item

How a package finds the sessions it started on one of its items
(`docs/design/agent-hosting.md`, "A package's item on a session, as
built"): `sessionsWithItem` reads every project's agent table
(`Table.store`) and keeps the records whose item's reference is the one
given, exactly (`Table.withItem`), so an rdm detail buffer can list the
sessions of its item. Every project is searched, since an item may be
worked on in any project the editor holds.

The reference stays opaque: it is compared, never parsed. The pure rule is
pinned by `AgentsApiTest.tableChecks`; the search of every project, in
order, by `AgentsApiTest.sessionsChecks`
(`AgentsApiTest/AgentsApi/Sessions.lean`), on a state of two projects; the
lookup over a running editor by
the start contract's property 6 (`AgentsApiTest/Linked/StartContract.lean`),
on the start fake and on the implementation.
-/

namespace AgentsApi

open Editor

/-- The records of every project's agent table whose item's reference is
`reference`, exactly: each project's in table order, the projects in the
editor's order. -/
def sessionsWithItem (reference : String) : EditorM (Array AgentRecord) := do
  let state ← editorState
  return state.workspaces.projects.flatMap fun (project, _) =>
      Table.withItem (state.workspaces.getOfProject Table.store project.identity) reference

end AgentsApi
