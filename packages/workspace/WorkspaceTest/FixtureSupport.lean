import Editor.Completion.Filtering
import Editor.Process.Model
import Editor.Test.Fixture.Support
import Editor.Workspace
import Workspace.FindFile
import Workspace.Lister

/-!
# The workspace package's fixture support

What the workspace package brings to the stepped fixture harness of a set
that holds it (`Editor.Test.Fixture.Support`,
`lean/Editor/Test/Fixture/Support.lean`): the setups of the fixtures whose
runs reach its processes. The package-set build finds this module by its
name and only the fixture harness's root imports it, handing `support` to
the harness after the core's setups (`fixturesRootSource` in
`lean/lakefile.lean`; `docs/dev-practices/headless-mode.md`, "How the gate
runs a fixture").

`tests/headless/default-config` runs the shipped `config/default` in an
empty working directory, where the finder's default source, with no
workspace, runs the fallback lister and fzf as its filter. Their command
lines are built here from the package's own (`Lister.fallback`,
`FindFile.filtering`) and the core's (`Completion.Filtering.filterFor`),
so the lister stays defined in `Workspace/Lister.lean` alone.

`packages/workspace/tests/headless/two-projects` is the two-project
workflow of the project-switching roadmap: its tree, two workspaces by
their marker `.project`, is copied under `/tmp/two-projects.stepped0`
(`twoProjectsDirectory`), git answers in each as outside a repository, as
it does under `/tmp` (`gitOutsideAt`, its command line the finder's own,
`Workspace.Git.revParseCommand`), and the fallback lister and the filter at
`beta` answer as `find` and `fzf` did in the CLI's run (`betaListing`).

Pinned by `WorkspaceTest.fixtureSupportChecks`
(`WorkspaceTest/WorkspaceTest/FixtureSupport.lean`).
-/

namespace WorkspaceTest.FixtureSupport

open Editor
open Editor.Test.Fixture

/-- What the finder's default source runs in the empty directory
`directory` with no workspace, answered as the real programs answer there:
the fallback lister lists nothing, and the filter, given the empty query,
answers none, exiting 1, as fzf and its stand-in
(`tests/completion/filter`) do. -/
def emptyListing (directory : String) : ProcessModel :=
  let filtering := Workspace.FindFile.filtering Workspace.Lister.fallback directory
  let ended (status : Nat) : Except ProcessError Process.Ran :=
    .ok { exit := .code status, stdout := .empty, stderr := .empty }
  {
    scripts :=
      #[{ command := filtering.lister, reply := ended 0 },
        { command := filtering.filterFor "", reply := ended 1 }] }

/-- The model directory of the two-project fixture, of the byte length of
the gate's `mktemp` template. -/
def twoProjectsDirectory : String :=
  "/tmp/two-projects.stepped0"

/-- A run that exits 0, writing `records` as NUL-ended records. -/
def records (records : List String) : Except ProcessError Process.Ran :=
  .ok {
      exit := .code 0,
      stdout := records.foldl (fun bytes text => (bytes ++ text.toUTF8).push 0) .empty
      stderr := .empty }

/-- What git answers in `directory`, outside a repository, as the real git
does under `/tmp`: its error and status 128, to the finder's own command
line (`Workspace.Git.revParseCommand`). -/
def gitOutsideAt (directory : String) : Process.Script :=
  { command := Workspace.Git.revParseCommand "git" directory
    reply :=
      .ok {
          exit := .code 128, stdout := .empty
          stderr :=
            "fatal: not a git repository (or any of the parent directories): .git\n".toUTF8 } }

/-- What the finder's source runs at `root`, the workspace `beta`, answered
as `find` and `fzf` answered the CLI's run: the fallback lister lists its
two files, the filter given the empty query answers both, and given
`beta.txt` answers that one. -/
def betaListing (root : String) : Array Process.Script :=
  let filtering := Workspace.FindFile.filtering Workspace.Lister.fallback root
  let listed := ["./beta.txt", "./.project"]
  #[{ command := filtering.lister, reply := records listed },
    { command := filtering.filterFor "", reply := records listed },
    { command := filtering.filterFor "beta.txt", reply := records ["./beta.txt"] }]

/-- The setup of the two-project fixture (the module docs). -/
def twoProjects : Setup :=
  let tree := s!"{twoProjectsDirectory}/tree"
  { Setup.tree "packages/workspace/tests/headless/two-projects/tree"
      twoProjectsDirectory with
    dropJobLines := true
    processes :=
      {
        scripts :=
          #[gitOutsideAt s!"{tree}/alpha", gitOutsideAt s!"{tree}/beta"] ++
            betaListing s!"{tree}/beta" } }

/-- The setups of the fixtures whose runs reach the workspace package's
processes, keyed by their scripts' paths from the repository's root. -/
def setups : Array (String × Setup) :=
  #[("tests/headless/default-config/script",
      { config := some "config/default", directory := some "/d", workingDirectory := "/d/cwd"
        workingEntries := #[], processes := emptyListing "/d/cwd" }),
    ("packages/workspace/tests/headless/two-projects/script", twoProjects)]

/-- The workspace package's fixture support: its setups. -/
def support : Support :=
  { name := "workspace", setups }

end WorkspaceTest.FixtureSupport
