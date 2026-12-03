import Editor.Command.Call
import Editor.Invocation
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Prompts
import Editor.Test.Shell
import Editor.Test.Sources
import Editor.Test.Workspace
import Workspace.ProjectBuffers
import WorkspaceTest.Check
import WorkspaceTest.Kit
import WorkspaceTest.Support.FindFile

/-!
# Model tests: `Workspace/ProjectBuffers.lean`

The model tests of `Workspace/ProjectBuffers.lean`: `projectBufferChecks`.
The test driver's root, `WorkspaceTest/Model.lean`, runs them; its module
doc says what each shows.
-/

namespace WorkspaceTest

open Editor
open Editor.Test

namespace ProjectBuffersTest

/-- The `origin` of the second repository of the checks, `/q`. -/
def qOrigin : String :=
  "git@github.com:o/q.git"

/-- The world of the checks: the workspace driver's, with `/q`, a repository
of a project of its own, `q`, on `main`. -/
def projectsWorld : Workspace.World :=
  { workspaceWorld with
    repositories :=
      workspaceWorld.repositories.push
        { toplevel := "/q", commonDir := "/q/.git", origin := some qOrigin }
    markerDirectories := workspaceWorld.markerDirectories.push "/q/.git" }

/-- The commands of the checks: the finder checks', `project-buffer-switch`
and `project-buffers`. -/
def commands : List (String × Dispatched) :=
  FindFileTest.commands ++
    [(Workspace.ProjectBuffers.switchName, fun call => do
        Workspace.ProjectBuffers.switchCommand call
        return none),
      (Workspace.ProjectBuffers.listName, fun call => do
        Workspace.ProjectBuffers.listCommand call
        return none)]

/-- The keys of the checks: the finder checks', `C-o v` runs
`project-buffer-switch`, `C-o l` runs `project-buffers` and `C-o q` opens
`/q/src/q.lean`. -/
def bindings : List (String × Invocation) :=
  FindFileTest.bindings ++
    [("C-o v", invoke Workspace.ProjectBuffers.switchName),
      ("C-o l", invoke Workspace.ProjectBuffers.listName), ("C-o q", opens "/q/src/q.lean")]

/-- The driver of the checks: the finder checks' over `projectsWorld`, with
git scripted in `/q/src` and the file `/q/src/q.lean`. -/
def projectsDriver : Option TestDriver :=
  (FindFileTest.driver (world := projectsWorld) (commands := commands) (bindings := bindings)).map
    fun driver =>
    { driver with
      jobs :=
        { driver.jobs with
          files := driver.jobs.files.withFile "/q/src/q.lean" "q".toUTF8
          processes :=
            { driver.jobs.processes with
              scripts :=
                driver.jobs.processes.scripts ++
                  (projectsWorld.jobModel "git" #["/q/src"]).processes.scripts } } }

/-- `driver` with `/r/src/a.lean`, `/w/src/b.lean`, `/q/src/q.lean` and
`/x/a.txt` opened, each workspace settled, and then `/r/src/a.lean` shown
again. -/
def opened (driver : TestDriver) : TestDriver :=
  ["C-o a", "C-o w", "C-o q", "C-o x", "C-o a"].foldl settledAfter driver

/-- The annotations the prompt open in `driver` lists. -/
def listedAnnotations (driver : TestDriver) : Option (Array (Option String)) :=
  (candidatesOf driver).map (·.listed.map (·.candidate.annotation))

/-- The open buffers of `driver` that keep the project list's mark. -/
def lists (driver : TestDriver) : Array BufferId :=
  driver.loop.state.openBuffers.filter fun id =>
    (driver.loop.state.value? id Workspace.ProjectBuffers.listMark).isSome

/-- The number of entries in the jump list of the view 0 of `driver`. -/
def jumps (driver : TestDriver) : Nat :=
  ((driver.loop.state.window? ⟨0⟩).map (·.jumps.list.entries.size)).getD 0

end ProjectBuffersTest

open ProjectBuffersTest FindFileTest in
/-- The checks of `project-buffer-switch` and `project-buffers`
(`Workspace/ProjectBuffers.lean`), on the finder checks' driver over a world
of two projects, `r`, with its worktrees `/r` and `/w`, and `q`. -/
def projectBufferChecks : List Check :=
  [{    name :=
          "criterion 1 on the models: project-buffer-switch, run from a buffer of r while buffers of r, q and none are open, opens a prompt labelled Project buffer: that lists exactly r's buffers, the one in the other worktree among them, the asking buffer last; from q's buffer it lists q's alone"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let asked := drainedAfter (opened driver) "C-o v"
              let fromQ := drainedAfter (settledAfter (opened driver) "C-o q") "C-o v"
              labelOf asked == some Workspace.ProjectBuffers.switchPrompt &&
                (asked.loop.state.prompt.map (·.continuation.command)) ==
                  some Workspace.ProjectBuffers.switchName &&
                listedTexts asked == some #["b.lean", "a.lean"] &&
                listedTexts fromQ == some #["q.lean"] },
      { name :=
          "criterion 2 on the models: each candidate of project-buffer-switch is annotated with its buffer's workspace label, r@feature and r@main"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let asked := drainedAfter (opened driver) "C-o v"
              listedAnnotations asked == some #[some "r@feature", some "r@main"] },
      { name :=
          "choosing a candidate and accepting shows that buffer in the window, closes the prompt and records a jump; a typed text that matches only another project's buffer says no buffer matches and the window keeps its buffer"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let start := opened driver
              let asked := drainedAfter start "C-o v"
              let chosen := drainedAfter asked "C-o j C-o y"
              let typed := drainedAfter asked "q C-o y"
              ((showing chosen).map (·.buffer.name)) == some "b.lean" &&
                chosen.loop.state.prompt.isNone &&
                jumps chosen == jumps start + 1 &&
                typed.loop.state.echo == Workspace.ProjectBuffers.noMatch "q" &&
                ((showing typed).map (·.buffer.name)) == some "a.lean" },
      { name :=
          "a typed text that is no buffer's name but that the category's style matches with only one of r's buffers, b, shows that buffer when accepted, whether it is listed first, asked from a.lean, or last, asked from b.lean"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let typed := drainedAfter (drainedAfter (opened driver) "C-o v") "b C-o y"
              let fromB := drainedAfter (settledAfter (opened driver) "C-o w") "C-o v"
              let typedFromB := drainedAfter fromB "b C-o y"
              ((showing typed).map (·.buffer.name)) == some "b.lean" &&
                typed.loop.state.prompt.isNone &&
                listedTexts fromB == some #["a.lean", "b.lean"] &&
                ((showing typedFromB).map (·.buffer.name)) == some "b.lean" &&
                typedFromB.loop.state.prompt.isNone &&
                typedFromB.loop.state.echo != Workspace.ProjectBuffers.noMatch "b" },
      { name :=
          "criterion 4 on the models: project-buffer-switch, run from a buffer with no workspace and from scratch, says the buffer is in no project and opens no prompt"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let fromX := drainedAfter (settledAfter (opened driver) "C-o x") "C-o v"
              let fromScratch := drainedAfter driver "C-o v"
              fromX.loop.state.echo == Workspace.ProjectBuffers.noProject "a.txt" &&
                fromX.loop.state.prompt.isNone &&
                fromScratch.loop.state.echo ==
                  Workspace.ProjectBuffers.noProject EditorState.scratchName &&
                fromScratch.loop.state.prompt.isNone },
      { name :=
          "project-buffers, run from a buffer of r, shows a buffer with no file, marked as the project's list, whose text is one line per buffer of r, with its workspace label and path, and not q's, a.txt or the list itself"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let listed := drainedAfter (opened driver) "C-o l"
              let focused := showingFocused listed
              lists listed == ((focused.map (·.id)).toArray) &&
                (focused.map (·.buffer.file.isNone)) == some true &&
                (focused.bind (·.text)) ==
                  some "  a.lean  r@main  /r/src/a.lean\n  b.lean  r@feature  /w/src/b.lean\n" },
      { name :=
          "project-buffers, run after a character is typed into a.lean, marks a.lean's line + for its unsaved changes and b.lean's with a space"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let listed := drainedAfter (drainedAfter (opened driver) "z") "C-o l"
              (lists listed)[0]?.bind (bufferText listed) ==
                some "+ a.lean  r@main  /r/src/a.lean\n  b.lean  r@feature  /w/src/b.lean\n" },
      { name :=
          "project-buffers again, from another buffer of r, replaces the list's text in the same buffer; from q's buffer it makes a list of q's own; from a buffer with no workspace it says the buffer is in no project"
        run :=
          pure <|
            match projectsDriver with
            | none => false
            | some driver =>
              let listed := drainedAfter (opened driver) "C-o l"
              let first := lists listed
              let again := drainedAfter (settledAfter listed "C-o c") "C-o l"
              let fromQ := drainedAfter (settledAfter again "C-o q") "C-o l"
              let fromX := drainedAfter (settledAfter again "C-o x") "C-o l"
              let qLists := (lists fromQ).filter (!first.contains ·)
              first.size == 1 && lists again == first &&
                (first[0]?.bind (bufferText again)) ==
                  some
                    "  c.lean  r@main  /r/src/c.lean\n  a.lean  r@main  /r/src/a.lean\n  b.lean  r@feature  /w/src/b.lean\n" &&
                (qLists[0]?.bind (bufferText fromQ)) == some "  q.lean  q@main  /q/src/q.lean\n" &&
                qLists.size == 1 &&
                fromX.loop.state.echo == Workspace.ProjectBuffers.listNoProject "a.txt" &&
                lists fromX == first }] ++
    -- The completion sources' contract over the project buffer source, the
    -- workspace feature's shipped value; the core's `sourceContractChecks`
    -- run it over the model and the core's sources.
    (sourceContract Workspace.ProjectBuffers.source).map fun (name, held) =>
      { name, run := pure held }

end WorkspaceTest
