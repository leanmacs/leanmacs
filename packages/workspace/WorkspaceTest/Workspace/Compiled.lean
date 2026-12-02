import Editor.Config.Packages
import Editor.InputScheme.Test
import Editor.Test.Keys
import ProjectApiTest.Contract
import Workspace.Compiled
import WorkspaceTest.Check

/-!
# Model tests: `Workspace/Compiled.lean`

The model tests of `Workspace/Compiled.lean`: `workspacePackageChecks`. The
test driver's root, `WorkspaceTest/Model.lean`, runs them; its module doc
says what each shows.
-/

namespace WorkspaceTest

open Editor

/-- The registry the `workspace` package makes registered alone, as a host
of a set that holds it registers it. -/
def workspaceRegistry : Config.Registry :=
  let (state, _) : Config.State Unit Unit × Array String :=
    Config.State.ofPackages #[Workspace.package]
  state.registry

/-- The checks of the `workspace` package (`Workspace/Compiled.lean`):
the contract of the interface library `project-api`
(`ProjectApiTest.contractChecks`), with a check that it bites, which of
its jobs a restart leaves to it to start again, and what it registers, in
the registry it makes alone (`workspaceRegistry`): its commands, sources,
jobs and binding, each for its owner, the project buffer source in its
own category, none in the global switch's, and `project-forget` with its
source and the remembered projects' two jobs, and `project-switch` with its
source and its two jobs, and its three placed commands with their keys in
the category `project`. -/
def workspacePackageChecks : List Check :=
  -- The contract of `project-api`, which workspace implements, over its
  -- package, each of its sentences one check.
  ((ProjectApiTest.contractChecks Workspace.package).map fun (name, held) =>
      { name, run := pure held }) ++
    [{  name :=
          "the contract of project-api this list runs bites: over a package of the workspace package's name that registers nothing, every check of it fails"
        run :=
          let broken : Package := { name := Workspace.package.name, setup := pure () }
          pure ((ProjectApiTest.contractChecks broken).all (!·.2)) },
      { name :=
          "the package workspace registers find-workspace, find-mode-markers, compile-list and remembered-projects-load as restarted by their owner, since a restore opens each file it puts back as an open does, and reports none: the finder's, the picker's and the switch's jobs and remembered-projects-save running at a restart are counted among the other jobs"
        run :=
          let jobs := Workspace.package.registered.jobs
          pure
            ((jobs.filter (·.restarted)).map (·.name) ==
                #[Workspace.findJob, Workspace.markerJob, Compile.listJob,
                  Workspace.RememberedDisk.loadJob] &&
              (jobs.filter (·.reported)).isEmpty &&
              [Workspace.FindInProject.chooseJob, Workspace.FindInProject.findJob,
                    Workspace.RememberedDisk.saveJob, Workspace.Switch.checkJob,
                    Workspace.Switch.findJob].all
                fun name => jobs.any fun job => job.name == name && !job.restarted) },
      { name :=
          "the workspace package registers find-file-in-workspace, the source workspace-files in the category workspace-file, which it alone is in, filtered and answered later by its job workspace-files, registered by it"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          return (registry.find? "find-file-in-workspace").any (·.owner == owner) &&
              registry.sources.any
                (fun entry =>
                  entry.source.name == "workspace-files" && entry.owner == owner &&
                    entry.source.filtered &&
                    entry.source.later.map (·.job) == some "workspace-files") &&
              registry.sourcesIn "workspace-file" == #["workspace-files"] &&
              registry.jobs.any
                (fun entry =>
                  entry.registration.name == "workspace-files" && entry.owner == owner) },
      { name :=
          "the workspace package registers find-file-in-project, the source project-workspaces in the category project-workspace, which it alone is in, answered later by its job project-workspaces, and that job, project-workspace-choose and project-workspace-find"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          let jobs := ["project-workspaces", "project-workspace-choose", "project-workspace-find"]
          return (registry.find? "find-file-in-project").any (·.owner == owner) &&
              registry.sources.any
                (fun entry =>
                  entry.source.name == "project-workspaces" && entry.owner == owner &&
                    entry.source.later.map (·.job) == some "project-workspaces") &&
              registry.sourcesIn "project-workspace" == #["project-workspaces"] &&
              jobs.all fun name =>
                registry.jobs.any
                  (fun entry => entry.registration.name == name && entry.owner == owner) },
      { name :=
          "the workspace package registers project-buffer-switch and project-buffers, and the source project-buffers in the category project-buffer, which it alone is in; it registers no source in the category buffer, so switch-buffer's prompt lists every open buffer as before"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          return ["project-buffer-switch", "project-buffers"].all
                (fun name => (registry.find? name).any (·.owner == owner)) &&
              registry.sources.any
                (fun entry => entry.source.name == "project-buffers" && entry.owner == owner) &&
              registry.sourcesIn "project-buffer" == #["project-buffers"] &&
              registry.sourcesIn "buffer" == #[] },
      { name :=
          "the workspace package registers project-forget, the source remembered-projects in the category remembered-project, which it alone is in, and the jobs remembered-projects-load and remembered-projects-save"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          return (registry.find? "project-forget").any (·.owner == owner) &&
              registry.sources.any
                (fun entry => entry.source.name == "remembered-projects" && entry.owner == owner) &&
              registry.sourcesIn "remembered-project" == #["remembered-projects"] &&
              ["remembered-projects-load", "remembered-projects-save"].all fun name =>
                (registry.findJob? name).any (·.owner == owner) },
      { name :=
          "the workspace package registers project-switch, the source projects in the category project, which it alone is in, and the jobs project-switch-check and project-switch-find"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          return (registry.find? "project-switch").any (·.owner == owner) &&
              registry.sources.any
                (fun entry => entry.source.name == "projects" && entry.owner == owner) &&
              registry.sourcesIn "project" == #["projects"] &&
              ["project-switch-check", "project-switch-find"].all fun name =>
                (registry.findJob? name).any (·.owner == owner) },
      { name :=
          "the workspace package registers project-switch-tab, project-switch-split and project-switch-split-vertically, each with one binding in the prompt category project alone, C-t described Open in a new tab, C-s Open in a split and C-v Open in a vertical split; the global keymap binds none of the three keys"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          let placed :=
            [("project-switch-tab", "C-t", "Open in a new tab"),
              ("project-switch-split", "C-s", "Open in a split"),
              ("project-switch-split-vertically", "C-v", "Open in a vertical split")]
          let global : Keymap Invocation := registry.keymap TestScheme.scheme
          return placed.all fun (name, keys, desc) =>
              (registry.find? name).any (·.owner == owner) &&
                (registry.bindings.filter (·.binding.command == name)).map
                    (fun entry => (entry.owner, entry.binding)) ==
                  #[(owner,
                      { keys := (Test.keys keys).map .key, command := name
                        category := some "project", desc := some desc })] &&
                global.find? (Test.keys keys) == none },
      { name :=
          "the workspace package registers find-file-in-another-workspace and one binding of it, C-x C-d in the prompt category workspace-file, described Find in another workspace; the global keymap does not bind C-x"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          let escapes :=
            registry.bindings.filter (·.binding.command == "find-file-in-another-workspace")
          let global : Keymap Invocation := registry.keymap TestScheme.scheme
          return (registry.find? "find-file-in-another-workspace").any (·.owner == owner) &&
              escapes.map (fun entry => (entry.owner, entry.binding)) ==
                #[(owner,
                    { keys := (Test.keys "C-x C-d").map .key
                      command := "find-file-in-another-workspace"
                      category := some "workspace-file"
                      desc := some "Find in another workspace" })] &&
              global.find? (Test.keys "C-x") == none &&
              !global.continues (Test.keys "C-x") },
      { name :=
          "the workspace package registers the jobs find-mode-markers and compile-list, beside find-workspace, and compile-list once: the listing is the core's, whichever package gives the contributions it lists"
        run := do
          let registry := workspaceRegistry
          let owner := Workspace.package.owner
          return (registry.findJob? "find-mode-markers").any (·.owner == owner) &&
              (registry.findJob? "find-workspace").any (·.owner == owner) &&
              (registry.jobs.filter (·.registration.name == Compile.listJob)).map (·.owner) ==
                #[owner] }]

end WorkspaceTest
