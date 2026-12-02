import Editor.Command.Call
import Editor.Config.Packages
import Editor.Invocation
import Editor.Test.Driver
import Editor.Test.Files
import Editor.Test.Keys
import Editor.Test.Sources
import Workspace.Compiled
import Workspace.FindInProject
import Workspace.Remembered
import Workspace.RememberedDisk
import Workspace.Switch
import WorkspaceTest.Check
import WorkspaceTest.Kit
import WorkspaceTest.Support.FindFile
import WorkspaceTest.Support.Remembered

/-!
# Model tests: `Workspace/Switch.lean`

The model tests of `Workspace/Switch.lean`: `projectSwitchChecks`. The test
driver's root, `WorkspaceTest/Model.lean`, runs them; its module doc says
what each shows.
-/

namespace WorkspaceTest

open Editor
open Editor.Test
open Editor.Workspace.Remembered

namespace SwitchTest

open RememberedSupport

/-- The world of the checks: the workspace driver's (`r`, at `/r` and its
worktree `/w`), with `/q`, a repository of a project of its own, `q`, on
`main`. -/
def switchWorld : Workspace.World :=
  { workspaceWorld with
    repositories :=
      workspaceWorld.repositories.push
        { toplevel := "/q", commonDir := "/q/.git", origin := some "git@github.com:o/q.git" }
    markerDirectories := workspaceWorld.markerDirectories.push "/q/.git" }

/-- The document the checks start with: `r`, most recently used at `/r` and
before that at `/w`; `gone`, whose root `/gone` is no directory; and `e`,
whose root `/e` is a directory in no repository. -/
def seeded : Document :=
  {
    projects :=
      #[{ identity := .remote "github.com/o/r", name := "r"
          workspaces := #[{ root := "/r", used := 5 }, { root := "/w", used := 1 }] },
        { identity := .root "/gone", name := "gone",
          workspaces := #[{ root := "/gone", used := 3 }] },
        { identity := .root "/e", name := "e", workspaces := #[{ root := "/e", used := 2 }] }] }

/-- The root config declares in the checks, of the project `c`. -/
def declared : Workspace.ConfigRoot :=
  { root := "/c", project := some "c" }

/-- The jobs of the checks: the remembered projects', the switch's two, the
picker's source's job with no version-control backend, and the finder
checks'. -/
def jobs (name : String) : Option (List Argument → Work) :=
  jobsWith
    (fun name =>
      if name == Workspace.Switch.checkJob then some Workspace.Switch.checkWork
      else
        if name == Workspace.Switch.findJob then some Workspace.Switch.findWork
        else
          if name == Workspace.FindInProject.job then
            some (Completion.answering (Workspace.FindInProject.answer none))
          else none)
    name

/-- The commands of the checks: the finder checks', `project-switch` and the
escape from the workspace finder. -/
def commands : List (String × Dispatched) :=
  FindFileTest.commands ++
    [(Workspace.Switch.switchName, fun call => do
        Workspace.Switch.switchCommand call
        return none),
      (Workspace.FindInProject.escapeName, fun call => do
        Workspace.FindInProject.escapeCommand call
        return none)]

/-- The keys of the checks: the finder checks', `C-o p` runs
`project-switch`, `C-o q` opens `/q/src/q.lean`. -/
def bindings : List (String × Invocation) :=
  FindFileTest.bindings ++
    [("C-o p", invoke Workspace.Switch.switchName), ("C-o q", opens "/q/src/q.lean")]

/-- The registry of compiled code's bindings, the escape's `C-x C-d` among
them. -/
def shipped : Config.Registry :=
  ({} : Config.Registry).replaceBindings .compiled Workspace.package.registered.bindings

/-- The driver of the checks: the finder checks' over `switchWorld`, with
the jobs `registered` (by default the jobs above), the commands and keys
above, compiled code's keymaps active ahead of its own, config's root `/c`
(`roots`), the store holding `seed`, git scripted in `/q/src`, `/r`, `/e`
and `/c`, the file `/q/src/q.lean`, and the directories `/q`, `/r`, `/w`,
`/e` and `/c`. -/
def switchDriver (seed : Document := seeded) (roots : Array Workspace.ConfigRoot := #[declared])
    (registered : String → Option (List Argument → Work) := jobs) : Option TestDriver :=
  (driverWith registered commands bindings (world := switchWorld) (roots := roots)).map
    fun driver =>
    let files :=
      ((["/q", "/r", "/w", "/e", "/c"] : List System.FilePath).foldl FileModel.withDirectory
            driver.jobs.files).withFile
        "/q/src/q.lean" "q".toUTF8
    { driver with
      keys :=
        { driver.keys with
          maps := fun state view =>
            shipped.activeMaps TestScheme.scheme state view ++ driver.keys.maps state view }
      jobs :=
        { driver.jobs with
          files :=
            if seed.projects.isEmpty then files else files.withFile storePath seed.render.toUTF8
          processes :=
            { driver.jobs.processes with
              scripts :=
                driver.jobs.processes.scripts ++
                  (switchWorld.jobModel "git" #["/q/src", "/r", "/e", "/c"]).processes.scripts } } }

/-- The document of the checks of roots that are no directory: `f`, whose
root `/f` is a file, and `rel`, whose root `rel` is not absolute, so the
file port refuses to stamp it. -/
def oddRoots : Document :=
  {
    projects :=
      #[{ identity := .root "/f", name := "f", workspaces := #[{ root := "/f", used := 2 }] },
        { identity := .root "rel", name := "rel", workspaces := #[{ root := "rel", used := 1 }] }] }

/-- `switchDriver` holding `oddRoots`, with the file `/f`. -/
def oddDriver : Option TestDriver :=
  (switchDriver (seed := oddRoots)).map fun driver =>
    { driver with jobs := { driver.jobs with files := driver.jobs.files.withFile "/f" "f".toUTF8 } }

/-- `driver` in `/q/src/q.lean`, of the project `q`, its workspace found and
the store read. -/
def inQ (driver : TestDriver) : TestDriver :=
  after driver "C-o q"

/-- Whether `driver` holds a job called `name` that has not finished. -/
def holds (driver : TestDriver) (name : String) : Bool :=
  driver.pending.any (·.name == name)

/-- The name of the buffer the window of the view 0 of `driver` shows. -/
def shownName (driver : TestDriver) : Option String :=
  (showing driver).map (·.buffer.name)

end SwitchTest

open SwitchTest RememberedSupport in
/-- The checks of `project-switch` (`Workspace/Switch.lean`): the pure
candidates, then the acceptance criteria of project-switching phase 3 on the
finder checks' driver over the job model, with the state directory `/state`
holding `r`, `gone` and `e`, config's root `/c`, and the project `q`. -/
def projectSwitchChecks : List Check :=
  [{    name :=
          "the candidates are the entries in their order, the current project's moved to the end, each by its name annotated with its most recently used root, and two of one name each told apart by its identity"
        run :=
          pure <|
            let a : Entry :=
              { identity := .remote "github.com/o/a", name := "a", roots := #["/a2", "/a1"]
                used := some 4 }
            let b : Entry :=
              { identity := .root "/b", name := "b", roots := #["/b"], used := some 3 }
            let otherB : Entry :=
              { identity := .root "/x/b", name := "b", roots := #["/x/b"], used := some 2 }
            let c : Entry :=
              { identity := .declared "c", name := "c", roots := #["/c"], used := none }
            let shown (current : Option Project.Identity) : Array (String × Option String) :=
              (Workspace.Switch.candidates #[a, b, otherB, c] current).map fun (_, candidate) =>
                (candidate.text, candidate.annotation)
            shown (some a.identity) ==
                #[(s!"b ({b.identity.describe})", some "/b"),
                  (s!"b ({otherB.identity.describe})", some "/x/b"), ("c", some "/c"),
                  ("a", some "/a2")] &&
              shown none ==
                #[("a", some "/a2"), (s!"b ({b.identity.describe})", some "/b"),
                  (s!"b ({otherB.identity.describe})", some "/x/b"), ("c", some "/c")] &&
              (Workspace.Switch.candidates #[a, b, otherB, c] (some c.identity)).map (·.1) ==
                #[a, b, otherB, c] },
      { name :=
          "criterion 1 on the models: project-switch, run from a buffer of q, opens Switch to project: listing every remembered project and config's root, most recently used first, each annotated with its most recently used root, and q, the current project, last"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let asked := after (inQ driver) "C-o p"
              FindFileTest.labelOf asked == some Workspace.Switch.switchPrompt &&
                (asked.loop.state.prompt.map (·.candidates.category)) ==
                  some (some Workspace.Switch.category) &&
                listed asked ==
                  some
                    #[("r", some "/r"), ("gone", some "/gone"), ("e", some "/e"), ("c", some "/c"),
                      ("q", some "/q")] },
      { name :=
          "criterion 2 on the models: choosing r checks its root, finds its workspace under project-switch-find and opens Find file in r@main: listing r's files; the file accepted opens in the window the switch was asked from; a second switch to r, now found, starts no find job"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let start := inQ driver
              let asked := after start "C-o p"
              let checking :=
                settledExcept (fedTo asked (presses "C-o j C-o y")).1 Workspace.Switch.findJob
              let finding := drained checking
              let opened := after finding "C-o j C-o y"
              let again :=
                settledExcept
                  (fedTo (after opened "C-o p") (presses "C-o j C-o j C-o j C-o j C-o j C-o y")).1
                  Workspace.Switch.findJob
              let typedAgain :=
                settledExcept
                  (opened.stepped
                      (opened.loop.invoke opened.handed
                        { command := Workspace.Switch.switchName, arguments := [.str "r"] })).1
                  Workspace.Switch.findJob
              holds checking Workspace.Switch.findJob &&
                FindFileTest.labelOf finding == some "Find file in r@main: " &&
                FindFileTest.listedTexts finding == some #["src/a.lean", "only-r"] &&
                shownName opened == some "a.lean" &&
                ((showing opened).bind (·.buffer.file.map (·.path))) ==
                  some ("/r/src/a.lean" : System.FilePath) &&
                opened.loop.state.frame.focused == start.loop.state.frame.focused &&
                opened.loop.state.prompt.isNone &&
                !holds typedAgain Workspace.Switch.findJob &&
                FindFileTest.labelOf typedAgain == some "Find file in r@main: " &&
                !holds again Workspace.Switch.findJob },
      { name :=
          "criterion 3 on the models: choosing gone, whose root is no directory, says project-switch: /gone is gone, opens no prompt and starts no find job, and the window keeps q.lean, focused"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let start := inQ driver
              let chosen :=
                settledExcept (fedTo (after start "C-o p") (presses "C-o j C-o j C-o y")).1
                  Workspace.Switch.findJob
              chosen.loop.state.echo == Workspace.Switch.gone "/gone" &&
                chosen.loop.state.prompt.isNone &&
                !holds chosen Workspace.Switch.findJob &&
                shownName chosen == some "q.lean" &&
                chosen.loop.state.frame.focused == start.loop.state.frame.focused },
      { name :=
          "choosing f, whose root /f is a file, says project-switch: /f is gone, opens no prompt and starts no find job, and the window keeps q.lean"
        run :=
          pure <|
            match oddDriver with
            | none => false
            | some driver =>
              let chosen :=
                settledExcept (fedTo (after (inQ driver) "C-o p") (presses "C-o j C-o y")).1
                  Workspace.Switch.findJob
              let typed := ran (inQ driver) Workspace.Switch.switchName [.str "f"]
              chosen.loop.state.echo == Workspace.Switch.gone "/f" &&
                chosen.loop.state.prompt.isNone &&
                !holds chosen Workspace.Switch.findJob &&
                shownName chosen == some "q.lean" &&
                typed.loop.state.echo == Workspace.Switch.gone "/f" &&
                typed.loop.state.prompt.isNone },
      { name :=
          "choosing rel, whose root the file port refuses to stamp as not absolute, says project-switch: rel cannot be read: and why, and opens no prompt"
        run :=
          pure <|
            match oddDriver with
            | none => false
            | some driver =>
              let chosen := ran (inQ driver) Workspace.Switch.switchName [.str "rel"]
              chosen.loop.state.echo ==
                  Workspace.Switch.unreadable "rel" FileError.relativePath.describe &&
                chosen.loop.state.prompt.isNone &&
                shownName chosen == some "q.lean" },
      { name :=
          "a check job that cannot be started is said, naming the command and why, and a prompt that cannot open is said (notAsking): asked again while its own prompt is open, it is refused as a prompt open already, and that prompt stays"
        run :=
          pure <|
            let unchecked (name : String) : Option (List Argument → Work) :=
              if name == Workspace.Switch.checkJob then none else jobs name
            match switchDriver, switchDriver (registered := unchecked) with
            | some driver, some refusing =>
              let refused := ran (inQ refusing) Workspace.Switch.switchName [.str "r"]
              let asked := after (inQ driver) "C-o p"
              let again := ran asked Workspace.Switch.switchName
              refused.loop.state.echo ==
                  s!"{Workspace.Switch.switchName}: {(JobRefusal.noSuchJob Workspace.Switch.checkJob).describe}" &&
                refused.loop.state.prompt.isNone &&
                (match asked.loop.state.minibufferView? with
                | none => false
                | some view =>
                  again.loop.state.echo == Workspace.Switch.notAsking (.alreadyOpen view)) &&
                FindFileTest.labelOf again == some Workspace.Switch.switchPrompt
            | _, _ => false },
      { name :=
          "with nothing remembered and no root config declares, project-switch says no project is remembered and opens no prompt"
        run :=
          pure <|
            match switchDriver (seed := {}) (roots := #[]) with
            | none => false
            | some driver =>
              let asked := after driver "C-o p"
              asked.loop.state.echo == Workspace.Switch.noneRemembered &&
                asked.loop.state.prompt.isNone },
      { name :=
          "project-switch with a text switches to the project of exactly that text, else to the first the category's style matches, and says when none matches: gon reaches gone and says it is gone, zz says no project matches"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let start := inQ driver
              let exact := ran start Workspace.Switch.switchName [.str "r"]
              let styled := ran start Workspace.Switch.switchName [.str "gon"]
              let none_ := ran start Workspace.Switch.switchName [.str "zz"]
              let blank := ran start Workspace.Switch.switchName [.str "  "]
              FindFileTest.labelOf exact == some "Find file in r@main: " &&
                styled.loop.state.echo == Workspace.Switch.gone "/gone" &&
                none_.loop.state.echo == Workspace.Switch.noMatch "zz" &&
                none_.loop.state.prompt.isNone &&
                blank.loop.state.prompt.isNone &&
                blank.loop.state.echo == start.loop.state.echo },
      { name :=
          "choosing e, whose root is a directory in no repository, says project-switch: /e is in no workspace any more and opens no prompt"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let chosen := ran (inQ driver) Workspace.Switch.switchName [.str "e"]
              chosen.loop.state.echo == Workspace.Switch.noWorkspace "/e" &&
                chosen.loop.state.prompt.isNone },
      { name :=
          "project-switch run while the load a file's open started is under way waits for it and then opens its prompt, with q last"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let loading :=
                settledExcept (fedTo driver (presses "C-o q")).1 Workspace.RememberedDisk.loadJob
              let asking :=
                settledExcept (fedTo loading (presses "C-o p")).1 Workspace.RememberedDisk.loadJob
              let done := drained asking
              (kept asking).disk == .reading && (kept asking).waiting.size == 1 &&
                asking.loop.state.prompt.isNone &&
                FindFileTest.labelOf done == some Workspace.Switch.switchPrompt &&
                ((listed done).bind (·.back?)) == some ("q", some "/q") },
      { name :=
          "the escape C-x C-d in the finder project-switch opened at r, from a buffer of q, opens the picker of r's workspaces, not q's"
        run :=
          pure <|
            match switchDriver with
            | none => false
            | some driver =>
              let finding := ran (inQ driver) Workspace.Switch.switchName [.str "r"]
              let escaped := after finding "C-x C-d"
              FindFileTest.labelOf finding == some "Find file in r@main: " &&
                FindFileTest.labelOf escaped == some "Find file in a workspace of r: " &&
                FindFileTest.listedTexts escaped == some #["r@main"] }] ++
    -- The completion sources' contract over the switch's source, the
    -- workspace feature's shipped value; the core's `sourceContractChecks`
    -- run it over the model and the core's sources.
    (sourceContract Workspace.Switch.source).map fun (name, held) => { name, run := pure held }

end WorkspaceTest
