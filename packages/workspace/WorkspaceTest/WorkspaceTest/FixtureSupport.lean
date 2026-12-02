import Editor.Job.Model
import Editor.Test.Fixture.Setup
import Editor.Test.Jobs
import Workspace.FindFile
import Workspace.Finder
import Workspace.Lister
import WorkspaceTest.Check
import WorkspaceTest.FixtureSupport

/-!
# Model tests: `WorkspaceTest/FixtureSupport.lean`

The model tests of the workspace package's fixture support:
`fixtureSupportChecks`. The test driver's root, `WorkspaceTest/Model.lean`,
runs them; its module doc says what each shows.
-/

namespace WorkspaceTest

open Editor
open Editor.Test
open Editor.Test.Fixture

/-- The checks of the workspace package's fixture support, each pure. -/
def fixtureSupportChecks : List Check :=
  [{  name :=
        "the default config's fixture runs the shipped config/default in an empty working directory, where the finder's default source with no workspace finds nothing: its fallback lister and its filter are answered as in an empty directory"
      run := do
        let setup := Setup.of "tests/headless/default-config/script" FixtureSupport.support.setups
        let lister := Workspace.Lister.fallback
        let (outcome, _) :=
          modelled
            (Workspace.FindFile.found (Workspace.FindFile.filtering lister setup.workingDirectory)
              lister "")
            { processes := setup.processes }
        let foundNothing :=
          match outcome with
          | .finished (.ok records) => records.isEmpty
          | _ => false
        saw (setup.config == some "config/default" && setup.workingEntries.isEmpty && foundNothing)
            s!"config={setup.config} entries={setup.workingEntries} outcome={repr outcome}" },
    { name :=
        "the two-project fixture copies its tree under /tmp/two-projects.stepped0, git answers in alpha and beta as outside a repository, and at beta the fallback lister and its filter answer beta.txt and .project for the empty text and beta.txt alone for beta.txt"
      run := do
        let setup :=
          Setup.of "packages/workspace/tests/headless/two-projects/script"
            FixtureSupport.support.setups
        let tree := s!"{FixtureSupport.twoProjectsDirectory}/tree"
        let lister := Workspace.Lister.fallback
        let found (text : String) : Option (Array String) :=
          match
            (modelled
                (Workspace.FindFile.found (Workspace.FindFile.filtering lister s!"{tree}/beta")
                  lister text)
                { processes := setup.processes }).1 with
          | .finished (.ok records) => some records
          | _ => none
        let outside (directory : String) : Bool :=
          match
            (modelled (Workspace.Git.revParse "git" directory)
                { processes := setup.processes }).1 with
          | .finished none => true
          | _ => false
        saw
            (setup.directory == some FixtureSupport.twoProjectsDirectory &&
              setup.seeds == #[.tree "packages/workspace/tests/headless/two-projects/tree" tree] &&
              setup.dropJobLines &&
              found "" == some #["beta.txt", ".project"] &&
              found "beta.txt" == some #["beta.txt"] &&
              outside s!"{tree}/alpha" &&
              outside s!"{tree}/beta")
            s!"empty={found ""} typed={found "beta.txt"}" }]

end WorkspaceTest
