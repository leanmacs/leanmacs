import Editor.Api
import Editor.Command.Call
import Editor.Jumps
import Editor.Workspace
import ProjectApi

/-!
# The project's buffers: `project-buffer-switch` and `project-buffers`

The commands over the open buffers of one project, written over the editor
API and the workspace table (`Editor/Workspace.lean`): `project-buffer-switch`,
a prompt, and `project-buffers`, a list buffer. The global commands over every
open buffer, `switch-buffer` and `list-buffers` (`packages/buffers/Buffers.lean`),
are left as they are; the buffers package knows nothing of projects, and these
commands name nothing of it.

**The project is the asking buffer's**: the project of the workspace of the
buffer of the window the command was called with
(`EditorState.workspaceOf?`). Its buffers are the open buffers whose
workspace belongs to that project, across all of its worktrees, in the order
they were last used (`EditorState.openBuffers`). A buffer outside any
workspace belongs to no project.

## Switch

- **With a string first argument** (`switchCommand`) the command shows the
  project's buffer it names in the window it was called with: the buffer of
  exactly that name, and otherwise the first of the project's buffers'
  names, in the prompt's order, that the completion style of the category
  `project-buffer` matches it with (`matchByCategory`). Nothing matching is
  said (`noMatch`), and the window keeps its buffer; a buffer of another
  project is never matched. Switching is a jump (`Jumps.record`), as
  `switch-buffer`'s is.
- **With anything else first** it asks, with a prompt labelled
  `switchPrompt` whose continuation is the command itself. The candidates
  are the project's buffers' names, most recently used first, the asking
  buffer last, each annotated with its workspace's label (`name@branch`,
  `Workspace.label`), so a buffer of one worktree is told from one of
  another. They come from the completion source `project-buffers`, of the
  category `project-buffer` (`source`), not `buffer`: `switch-buffer`'s
  prompt asks every source of `buffer`, and the global list stays every
  open buffer.
- **No project, no prompt**: from a buffer with no workspace the echo area
  says it is in no project (`noProject`), and nothing is asked.
- Where the prompt is refused, because one is open, the echo area says so
  (`notAsking`).

## List

- **The list is a text view over generated text** (`listCommand`): a buffer
  with no file, one per project, whose text is one line per buffer of the
  project (`listing`), most recently used first, the list itself left out.
  Each line is a mark, `+` for a buffer with unsaved changes
  (`BufferId.hasUnsavedChanges`) and a space otherwise, a space and the
  buffer's name, two spaces and its workspace's label, and for a buffer with
  a file two spaces and its path.
- **The list is the buffer marked as the project's list** (`listOf`): the
  command sets the buffer-local value `listMark` on the buffer it makes and
  gives it the asking buffer's workspace (`BufferId.inheritWorkspace`), so a
  later list from any buffer of the project, the list among them, finds it
  by the mark and its project, never by name, and replaces its whole text.
  The first is made under a free name made from the project's name
  (`listBuffer`, `EditorState.freeName`).
- **The list is shown where the display rules say** (`BufferId.display`),
  for the opener `project-buffers`. It is an ordinary buffer, a candidate
  of the project's switch.
- From a buffer with no workspace the echo area says it is in no project
  (`listNoProject`).

Pinned by `WorkspaceTest.projectBufferChecks`, on the finder checks' driver
over a world of two projects, and the source by the completion sources'
contract there.
-/

namespace Editor.Workspace.ProjectBuffers

/-- The name the switch command is registered under. -/
def switchName : String :=
  ProjectApi.projectBufferSwitchName

/-- The name the list command is registered under. -/
def listName : String :=
  ProjectApi.projectBuffersName

/-- The name of the switch prompt's completion source. -/
def sourceName : String :=
  "project-buffers"

/-- The category of the switch prompt and its source: its own, not the
global switch's `buffer`. -/
def category : String :=
  "project-buffer"

/-- The label of the prompt the switch command asks for a buffer with. -/
def switchPrompt : String :=
  "Project buffer: "

/-- The name of the buffer-local value the list command sets on the buffer
it makes, by which a later list finds it (`listOf`). -/
def listMark : String :=
  "project-buffers"

/-- What the name of the list buffer of the project named `project` is made
from. -/
def listBuffer (project : String) : String :=
  s!"*project-buffers: {project}*"

/-- What the echo area says when the switch is run from the buffer called
`buffer`, which is in no project. -/
def noProject (buffer : String) : String :=
  s!"{switchName}: {buffer} is in no project"

/-- What the echo area says when no buffer of the project matches `text`. -/
def noMatch (text : String) : String :=
  s!"{switchName}: no buffer of the project matches {text}"

/-- What the echo area says when the switch could not ask for a buffer: the
refusal's own sentence, after the command's name. -/
def notAsking (refusal : PromptRefusal) : String :=
  s!"{switchName}: {refusal.describe}"

/-- What the echo area says when the buffer called `name` was chosen and the
state refused to show it. -/
def notShown (name : String) : String :=
  s!"{switchName}: could not show {name}"

/-- What the echo area says when the list is run from the buffer called
`buffer`, which is in no project. -/
def listNoProject (buffer : String) : String :=
  s!"{listName}: {buffer} is in no project"

/-- What the echo area says when the list could not be made or shown. -/
def notListed : String :=
  s!"{listName}: could not show the list"

/-- The project of the buffer `id`, if it has a workspace. -/
def projectOf? (state : EditorState) (id : BufferId) : Option Project :=
  (state.workspaceOf? id).map (·.2)

/-- The open buffers of `state` whose workspace belongs to the project of
`project`, with their names and workspaces, most recently used first. -/
def members (state : EditorState) (project : Project.Identity) :
    Array (BufferId × String × Workspace) :=
  state.openBuffers.filterMap fun id => do
    let buffer ← state.buffer? id
    let (workspace, owner) ← state.workspaceOf? id
    guard (owner.identity == project)
    return (id, buffer.name, workspace)

/-- The buffers of the project of `asking` in the switch prompt's order:
most recently used first, `asking` last; `none` when `asking` is in no
project. -/
def ordered (state : EditorState) (asking : BufferId) :
    Option (Array (BufferId × String × Workspace)) := do
  let project ← projectOf? state asking
  let all := members state project.identity
  return (all.filter (·.1 != asking)) ++ all.filter (·.1 == asking)

/-- The switch prompt's candidates, as `state` is, asked from a window
showing `asking`: the project's buffers' names (`ordered`), each annotated
with its workspace's label; none for a buffer in no project. -/
def candidates (state : EditorState) (asking : BufferId) : Array Completion.Candidate :=
  ((ordered state asking).getD #[]).map fun (_, name, workspace) =>
    { text := name, annotation := some workspace.label }

/-- The completion source of the switch prompt's candidates (`candidates`),
as the state is when it is asked, with the buffer of the view the query is
asked from as the asking one: `project-buffers`, of the category
`project-buffer`. A view with no window answers none. -/
def source : Completion.Source :=
  { name := sourceName, category
    candidates := fun query => do
      let state ← editorState
      let some target := state.target? query.view | return #[]
      return candidates state target.window.buffer }

/-- The buffer of the project `text` names, as `state` is, asked from a
window showing `asking`: the one of exactly that name, and otherwise the
first of the project's buffers' names, in the prompt's order, that the style
of the category `project-buffer` matches it with; `none` when none
matches. -/
def resolve (state : EditorState) (asking : BufferId) (text : String) : EditorM (Option BufferId) :=
  do
  let all := (ordered state asking).getD #[]
  if let some (id, _) := all.find? (·.2.1 == text) then
    return some id
  let hits ← matchByCategory category text (all.map (·.2.1))
  return (hits[0]?.bind (all[·.index]?)).map (·.1)

/-- Shows the buffer of the project `text` names (`resolve`) in `view`, or,
for the minibuffer's view, in the window its prompt was asked from
(`EditorState.shownIn`). Nothing matching is said (`noMatch`), and the
window keeps its buffer. -/
def switchTo (view : ViewId) (text : String) : EditorM Unit := do
  let state ← editorState
  let some target := state.target? (state.shownIn view) | message (noMatch text)
  let some id ← resolve state target.window.buffer text | message (noMatch text)
  let name := ((state.buffer? id).map (·.name)).getD text
  -- Switching buffers is a jump, as opening a file is.
  Jumps.record (state.shownIn view)
  if let .error _← (state.shownIn view).show id then
    message (notShown name)

/-- The switch command as it is called ("Switch", in the module docs): from
a buffer in no project it says so (`noProject`); with a string first
argument it shows the project's buffer it names (`switchTo`); otherwise it
asks for one (`prompt`, labelled `switchPrompt`), with itself as the
continuation and the project's buffers as the candidates (`source`). -/
def switchCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let asking := call.target.window.buffer
  if (projectOf? state asking).isNone then
    message (noProject call.target.buffer.name)
    return
  match call.arguments with
  | .str text :: _ =>
    switchTo call.target.window.id text
  | _ =>
    if let .error refusal←
        prompt switchPrompt { command := switchName } (sources :=
          [.category category [source]]) then
      message (notAsking refusal)

/-- The list buffer of the project of `project` in `state`, if there is one:
the open buffer with no file that keeps the value `listMark` and whose
workspace belongs to that project. -/
def listOf (state : EditorState) (project : Project.Identity) : Option BufferId :=
  state.openBuffers.find? fun id =>
    (state.buffer? id).any (·.file.isNone) && (state.value? id listMark).isSome &&
      (projectOf? state id).any (·.identity == project)

/-- The text of the project's list ("List", in the module docs): one line
per buffer of the project of `project` (`members`) but the list's own
(`listOf`), each `+` when `unsaved` says the buffer has unsaved changes and
a space otherwise, a space and the buffer's name, two spaces and its
workspace's label, and for a buffer with a file two spaces and its path,
each line ending in a line feed. -/
def listing (state : EditorState) (project : Project.Identity) (unsaved : BufferId → Bool) :
    String :=
  let list := listOf state project
  String.join <|
    (members state project).toList.filterMap fun (id, name, workspace) => do
      guard (list != some id)
      let buffer ← state.buffer? id
      let mark := if unsaved id then "+" else " "
      let path := (buffer.file.map fun file => s!"  {file.path}").getD ""
      return s!"{mark} {name}  {workspace.label}{path}\n"

/-- The list command as it is called ("List", in the module docs): from a
buffer in no project it says so (`listNoProject`); otherwise it makes the
text of the project's list (`listing`), puts it in the project's list
buffer (`listOf`), made by the first list with the asking buffer's workspace
and marked with `listMark`, its whole text replaced by a later one, and
displays that buffer where the display rules say, for the opener
`listName`. -/
def listCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let asking := call.target.window.buffer
  let some project := projectOf? state asking | message (listNoProject call.target.buffer.name)
  let mut unsaved : Array BufferId := #[]
  for (id, _, _) in members state project.identity do
    if let .ok true← id.hasUnsavedChanges then
      unsaved := unsaved.push id
  let text := listing state project.identity unsaved.contains
  let mut made : Option BufferId := none
  if let some id := listOf state project.identity then
    if let .ok held← id.text then
      let length ← held.byteLength
      held.replaceRange 0 length text
      made := some id
  else if let .ok id← createBuffer (state.freeName (listBuffer project.name)) text then
    if let .ok ()← id.inheritWorkspace asking then
      if let .ok ()← id.setValue listMark (.bool true) then
        made := some id
  let some id := made | message notListed
  if let .error _← id.display call.target.window.id listName then
    message notListed

end Editor.Workspace.ProjectBuffers
