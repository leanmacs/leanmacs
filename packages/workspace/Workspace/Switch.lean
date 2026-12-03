import Editor.Api
import Editor.Command.Call
import Editor.File
import Editor.Job
import ProjectApi
import Workspace.FindInProject
import Workspace.OpenIn
import Workspace.Reach
import Workspace.Remembered
import Workspace.RememberedDisk

/-!
# `project-switch`

The command that switches to a remembered project (`Workspace/Remembered.lean`):
a prompt over the projects a switcher lists (`RememberedDisk.listing`), and
the file finder (`Workspace/FindFile.lean`) opened at the chosen project's
most recently used workspace, its chosen file opening in the window it was
asked from, a new tab or a split (`Workspace/OpenIn.lean`). Written over
the editor API, the job port and the reach (`Workspace/Reach.lean`).

## What is asked

- **It reads the store first** (`RememberedDisk.ensureRead`, with itself as
  the continuation): while the load is under way, started by it or by a
  file's open, it returns and runs again once the store is read. An
  unreadable store is not refused: its sentence was said when it was read,
  and the switch lists what is kept and config's roots, and writes nothing.
- **Nothing listed** is said (`noneRemembered`), and no prompt opens.
- **The candidates** (`candidates`) are the listing's projects in its order,
  most recently used first and then config's roots never used, with the
  project of the asking buffer (`currentOf?`), if it has one, moved to the
  end, so the most likely target comes first. Each is shown by its name,
  or, when two share it, as `name (<identity>)`, as `project-forget` tells
  them apart (`Remembered.candidateText`), annotated with its most recently
  used root. They come from the source `projects`, of the category
  `project`, its own, so its style and display stay apart from
  `project-forget`'s. The source reads only what the editor keeps: the
  command ensures the read before it asks.

## The command

Its calling form is `project-switch <text> [<placement>]`.

- **With a string first argument**, the prompt's answer or a direct call,
  it switches to the project it names, its file opening where the word after
  the text says: `here` (also for none), `tab`, `split` or
  `split-vertically` (`OpenIn.ofArguments?`). A word that names no placement
  is said (`badPlacement`), and nothing else is done. A blank text runs
  nothing; otherwise the candidate of exactly that text, and otherwise the
  first candidate, in the prompt's order, that the category's style matches
  it with (`matchByCategory`). Nothing matching is said (`noMatch`).
- **With anything else first** it asks, with a prompt labelled
  `switchPrompt` whose continuation is the command itself, carrying a
  placement other than `here` as its argument, after the answer. A refused
  prompt is said (`notAsking`).

## The prompt's keys

`RET` accepts the prompt, so the file opens in the asking window. Three
more commands each switch with a placement (`placedName`, `placedCommand`):
`project-switch-tab`, `project-switch-split` and
`project-switch-split-vertically`. A binding carries a command's name
alone, so each placement is a command of its own. Compiled code binds them
to `C-t`, `C-s` and `C-v` (`placedKeys`, described by `placedDesc`) in the
keymap of the prompt category `project` alone, so the keys hold only while
the project prompt is open: `C-s` and `C-v` are this editor's own Vim split
keys (`C-w C-s`, `C-w C-v`), and `C-t` the common finder key for a tab.
Config binds another key there with `bindKey … (category := some
"project")`. Each command:

- **With a string first argument** switches as `project-switch <text>
  <placement>` does.
- **In `project-switch`'s open prompt** takes the answer the prompt's
  accept would give (`Candidates.answer` of the minibuffer's text), closes
  the prompt (`cancelPrompt`), and switches to it from the view the prompt
  was asked from, with its placement. A blank answer runs nothing, as the
  accept would.
- **In another prompt** says `notSwitchPrompt` and leaves it open.
- **With no prompt open** asks as `project-switch` does, the placement
  carried in the prompt's continuation.

## Choosing

`choose` takes the chosen project's most recently used root and starts
the unkeyed job `project-switch-check` (`checkWork`) with an order
(`SwitchOrder`: the root, the asking view and the placement). The job asks the file port
whether a directory is still there (`File.stamp`, the rule
`Workspace.markerThere` reads a marker by), and its command (`checked`):

- **Gone** (nothing there, or a file): `project-switch: <root> is gone`
  (`gone`) is said, and nothing else: the window keeps its buffer and the
  focus, and no prompt opens.
- **Unreadable**: `unreadable` is said.
- **There**: the root is reached (`Reach.reach`, with `continuation`), as
  `find-file-in-project` reaches a worktree: a cached answer at once,
  otherwise through the unkeyed job `project-switch-find` (`findWork`),
  which runs the finder and records its answer. The placement rides
  through the reach as an argument the order carries
  (`Reach.Order.carried`), on either path. Then `find-file-in-workspace`
  runs at the root found, by name, in the window of the asking view, with
  the placement after the typed text (`FindInProject.openAt`,
  `FindFile.placedArguments`), so the chosen file opens through
  `open-file` in that window, or in the tab or split the finder makes once
  a file is accepted, whose open uses the root (`RememberedDisk.use`): the
  switch writes nothing itself. No tab or window is made before a file is
  chosen, so a cancelled finder leaves the layout as it was
  (`Workspace/FindFile.lean`, "The command"). A directory in no workspace
  any more is said (`noWorkspace`).

A tab opened for a project is named after its workspace's label and does
not own the project: the project in play is still that of the focused
buffer, so `project-buffer-switch` in that tab lists the project's buffers
because they belong to it. A tab that owns a project, the tabspaces model,
is not built.

From the finder it opens, `find-file-in-another-workspace` (`C-x C-d`)
steps out to the switched-to project's workspaces, since the escape asks of
the workspace the finder searches (`Workspace/FindInProject.lean`,
"Stepping out of the finder"). The placement is not carried through the
escape: the picker's choice opens in the asking window.

## Where an addition goes

| Addition | Where |
|---|---|
| A key that runs it | A binding in the default config, under the leader (`config/default/Config/Leader.lean`, pinned by `ConfigTest.defaultConfigChecks`) |
| Another placement (where the chosen file opens) | A case of `OpenIn` (`Workspace/OpenIn.lean`); a key for it is a placed command, its name in `project-api`, its key in `placedKeys` |
| Another key in the prompt | A binding of a placed command in the prompt category `project` |
| Another sentence of a root's state | A case of `Checked`, said by `checked` |

Pinned by `WorkspaceTest.projectSwitchChecks`, on the finder checks' driver
over the job model, which also hold its source to the sources' contract
(`sourceContract`), and over the registry the package makes alone by
`WorkspaceTest.workspacePackageChecks`.
-/

namespace Editor.Workspace.Switch

open Remembered

/-- The name the command is registered under. -/
def switchName : String :=
  ProjectApi.projectSwitchName

/-- The name of the prompt's completion source. -/
def sourceName : String :=
  "projects"

/-- The category of the prompt and its source: its own. -/
def category : String :=
  "project"

/-- The label of the prompt that asks which project to switch to. -/
def switchPrompt : String :=
  "Switch to project: "

/-- The key of the placed command of `openIn` in the prompt ("The prompt's
keys", in the module docs): `C-t` a tab, `C-s` a split, `C-v` a vertical
split; none for `here`, which `RET` accepts. -/
def placedKeys : OpenIn → List Key
  | .here => []
  | .tab => [Key.chord { logical := .character "t", modifiers := { control := true } }]
  | .split => [Key.chord { logical := .character "s", modifiers := { control := true } }]
  | .splitVertically => [Key.chord { logical := .character "v", modifiers := { control := true } }]

/-- The description of the placed command of `openIn`'s key, for the key
hints. -/
def placedDesc : OpenIn → String
  | .here => "Open here"
  | .tab => "Open in a new tab"
  | .split => "Open in a split"
  | .splitVertically => "Open in a vertical split"

/-- The placements the prompt's alternate keys choose, each a placed
command. -/
def placed : List OpenIn :=
  [.tab, .split, .splitVertically]

/-- The name of the job that checks the chosen root is still a
directory. -/
def checkJob : String :=
  "project-switch-check"

/-- The name of the job that finds the workspace at a root not yet found. -/
def findJob : String :=
  "project-switch-find"

/-- What is said when no project is remembered and config declares no
root. -/
def noneRemembered : String :=
  s!"{switchName}: no project is remembered"

/-- What is said when no project matches `text`. -/
def noMatch (text : String) : String :=
  s!"{switchName}: no project matches {text}"

/-- What is said when the chosen root `root` is no directory any more. -/
def gone (root : System.FilePath) : String :=
  s!"{switchName}: {root} is gone"

/-- What is said when the chosen root `root` is a directory in no workspace
any more. -/
def noWorkspace (root : System.FilePath) : String :=
  s!"{switchName}: {root} is in no workspace any more"

/-- What is said when whether `root` is there cannot be read, for `why`. -/
def unreadable (root : System.FilePath) (why : String) : String :=
  s!"{switchName}: {root} cannot be read: {why}"

/-- What is said when the command could not ask: the refusal's own sentence,
after the command's name. -/
def notAsking (refusal : PromptRefusal) : String :=
  s!"{switchName}: {refusal.describe}"

/-- What is said when the arguments after the text, `arguments`, name no
placement (`OpenIn.badPlacement`). -/
def badPlacement (arguments : List Argument) : String :=
  OpenIn.badPlacement switchName arguments

/-- The name of the command that switches with the placement `openIn`, one
of the prompt's alternate keys ("The prompt's keys", in the module docs):
`project-switch` for `here`. -/
def placedName : OpenIn → String
  | .here => switchName
  | .tab => ProjectApi.projectSwitchTabName
  | .split => ProjectApi.projectSwitchSplitName
  | .splitVertically => ProjectApi.projectSwitchSplitVerticallyName

/-- What the placed command `command` says when the open prompt is not
`project-switch`'s. -/
def notSwitchPrompt (command : String) : String :=
  s!"{command}: the open prompt is not {switchName}'s"

/-- The project of the buffer of the window of `view` in `state`, if it has
a workspace. -/
def currentOf? (state : EditorState) (view : ViewId) : Option Project.Identity := do
  let target ← state.target? view
  let (_, project) ← state.workspaceOf? target.window.buffer
  return project.identity

/-- The prompt's candidates ("What is asked", in the module docs), each with
its entry: `entries` in their order, the one of `current` moved to the end,
by name, annotated with the most recently used root; two of one name each
told apart by its identity. -/
def candidates (entries : Array Entry) (current : Option Project.Identity) :
    Array (Entry × Completion.Candidate) :=
  let isCurrent (entry : Entry) : Bool := current == some entry.identity
  let ordered := entries.filter (!isCurrent ·) ++ entries.filter isCurrent
  let names := entries.map (·.name)
  ordered.map fun entry =>
    (entry,
      { text := candidateText names entry.name entry.identity
        annotation := entry.roots[0]?.map (·.toString) })

/-- The completion source of the prompt's candidates (`candidates`), as the
editor keeps them when it is asked and from the view that asks: `projects`,
of the category `project`. -/
def source : Completion.Source :=
  { name := sourceName, category
    candidates := fun query => do
      let entries ← RememberedDisk.listing
      return (candidates entries (currentOf? (← editorState) query.view)).map (·.2) }

/-- The entry `text` names among `all`: the candidate of exactly that text,
and otherwise the first the category's style matches it with; `none` when
none matches. -/
def resolve (all : Array (Entry × Completion.Candidate)) (text : String) : EditorM (Option Entry) :=
  resolveNamed category all text

/-- What the check job is started with: the root to switch to and the view
that asked. -/
structure SwitchOrder where
  /-- The chosen project's most recently used root. -/
  root : System.FilePath
  /-- The view the switch was asked from. -/
  view : ViewId
  /-- Where the chosen file opens. -/
  openIn : OpenIn := .here
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the root and the
view, then the placement's word for one other than `here`. -/
def SwitchOrder.arguments (order : SwitchOrder) : List Argument :=
  [.str order.root.toString, .nat order.view.index] ++
    if order.openIn == .here then [] else order.openIn.arguments

/-- The order `arguments` are, if they are one (`SwitchOrder.arguments`); the
root and the view alone are an order of `here`, and a word that names no
placement makes none. -/
def SwitchOrder.ofArguments? : List Argument → Option SwitchOrder
  | .str root :: .nat view :: rest =>
    (OpenIn.ofArguments? rest).map fun openIn => { root, view := ⟨view⟩, openIn }
  | _ => none

/-- What the check job found at a root. -/
inductive Checked where
  /-- A directory is there. -/
  | present
  /-- Nothing is there, or a file. -/
  | gone
  /-- Whether anything is there cannot be read, for the reason given. -/
  | unreadable (why : String)
  deriving DecidableEq, Repr

/-- What reaching the chosen root comes to ("Choosing", in the module docs):
`find-file-in-workspace` run at the workspace's root in the asking view's
window, or the root said to be in no workspace; its find runs under
`project-switch-find`. The placement rides on the order as an argument it
carries (`Reach.Order.carried`). -/
def continuation : Reach.Continuation :=
  { job := findJob, name := switchName, gone := noWorkspace
    reached := fun order location =>
      FindInProject.openAt order.view location (openIn :=
        (OpenIn.ofArguments? order.carried).getD .here) }

/-- The command the check job hands the loop ("Choosing", in the module
docs): the root said to be gone or unreadable, or reached. -/
def checked (order : SwitchOrder) (result : Checked) : EditorM Unit := do
  match result with
  | .gone =>
    message (gone order.root)
  | .unreadable why =>
    message (unreadable order.root why)
  | .present =>
    let (settings, _) ← RegistryRequest.ask .workspaceSettings
    Reach.reach continuation order.root settings.git order.view (carried :=
        if order.openIn == .here then [] else order.openIn.arguments)

/-- The check job: asks the file port whether a directory is at the order's
root, and finishes with `checked`. It fails only for arguments that are not
an order. -/
def checkWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    SwitchOrder.ofArguments? arguments | throw s!"{checkJob}: its arguments are not an order"
  let result : Checked :=
    match ← File.stamp order.root with
    | .error .notAFile => .present
    | .ok _ => .gone
    | .error error => .unreadable error.describe
  return checked order result

/-- The find job of a root not yet found: `Reach.work` handing on to
`continuation`. -/
def findWork : List Argument → Work :=
  Reach.work continuation

/-- Switches from `view` to the project of `entry` ("Choosing", in the module
docs): its check job started at its most recently used root, the file chosen
to open as `openIn` says. -/
def choose (view : ViewId) (entry : Entry) (openIn : OpenIn := .here) : EditorM Unit := do
  let some root := entry.roots[0]? | RememberedDisk.say (gone entry.name)
  let order : SwitchOrder := { root, view, openIn }
  if let .error refusal← startJob checkJob order.arguments then
    message s!"{switchName}: {refusal.describe}"

/-- The switch as the command `self` is called with `call` (the module docs),
the placement fixed by `self` when `fixed` is one, else the one after the
text: `project-switch`'s and its placed commands' work once no prompt of
theirs is open. -/
def switchWith (self : String) (fixed : Option OpenIn) (call : Call) : EditorM Unit := do
  unless ← RememberedDisk.ensureRead (some { command := self, arguments := call.arguments }) do
    return
  let entries ← RememberedDisk.listing
  if entries.isEmpty then
    RememberedDisk.say noneRemembered
    return
  match call.arguments with
  | .str text :: rest =>
    let some openIn := fixed.orElse fun _ => OpenIn.ofArguments? rest
      | RememberedDisk.say (badPlacement rest)
    let text := text.trimAscii.toString
    if text.isEmpty then
      return
    let view := call.target.window.id
    match ← resolve (candidates entries (currentOf? (← editorState) view)) text with
    | none =>
      RememberedDisk.say (noMatch text)
    | some entry =>
      choose view entry openIn
  | _ =>
    let openIn := fixed.getD .here
    if let .error refusal←
        prompt switchPrompt
          { command := switchName
            arguments := if openIn == .here then [] else openIn.arguments } (sources :=
          [.category category [source]]) then
      message (notAsking refusal)

/-- `project-switch` as it is called (the module docs). -/
def switchCommand (call : Call) : EditorM Unit :=
  switchWith switchName none call

/-- The placed command of `openIn` (`placedName`) as it is called ("The
prompt's keys", in the module docs): in `project-switch`'s open prompt, the
switch to the answer its accept would give, from the view it was asked
from, with the placement; in another prompt, said and the prompt left
open; otherwise as `project-switch` with the placement. -/
def placedCommand (openIn : OpenIn) (call : Call) : EditorM Unit := do
  let self := placedName openIn
  let state ← editorState
  match state.prompt, call.arguments with
  | some open_, _ =>
    if open_.candidates.category != some category then
      message (notSwitchPrompt self)
      return
    let text ←
      match state.target? open_.view with
      | some minibuffer =>
        minibuffer.buffer.text.read
      | none =>
        pure ""
    let answer := open_.candidates.answer text
    discard cancelPrompt
    let .ok target ← open_.asker.target | return
    switchWith self (some openIn) { target, arguments := [.str answer] }
  | none, _ =>
    switchWith self (some openIn) call

end Editor.Workspace.Switch
