import CompileApi.Listing
import Editor.Extension
import Editor.Package
import Workspace.Attach
import Workspace.FindFile
import Workspace.FindInProject
import Workspace.Forget
import Workspace.ProjectBuffers
import Workspace.Switch

/-!
# The `workspace` package: the workspace commands, jobs and sources

What a host registers, as the package `workspace` (`Workspace.package`,
`Editor/Package.lean`), so that a buffer's file finds its workspace, so
that `workspace-current` says it (`Workspace/Attach.lean`), so
that `find-file-in-workspace` lists the workspace's files
(`Workspace/FindFile.lean`), and so that `find-file-in-project`
picks a workspace of the project to find files in
(`Workspace/FindInProject.lean`), and so that `project-buffer-switch` and
`project-buffers` switch among and list the project's open buffers
(`Workspace/ProjectBuffers.lean`), and so that the projects whose
workspaces were found are remembered across restarts and `project-forget`
drops one (`Workspace/RememberedDisk.lean`, `Workspace/Forget.lean`), and
so that `project-switch` switches to one (`Workspace/Switch.lean`). A host of a set that holds this Lake
package registers it for the owner `workspace` when its loop starts, before
any config (`Editor/Config/Packages.lean`), after the `files` and `buffers`
packages (`packages/files/`, `packages/buffers/`).

- **The commands**: `workspace-current`, which says the workspace
  of the buffer of the window it was called with in the echo area
  (`Workspace.currentCommand`); `find-file-in-workspace`, which opens
  a prompt over the files of that workspace (`FindFile.command`); and
  `find-file-in-project`, which opens a prompt over the project's
  workspaces and then `find-file-in-workspace` in the one chosen
  (`FindInProject.command`); and `find-file-in-another-workspace`, which
  closes the open workspace finder and opens that picker, carrying the
  text typed in the finder to the finder the choice opens
  (`FindInProject.escapeCommand`); and `project-buffer-switch`, which
  opens a prompt over the open buffers of the project of the buffer it was
  called from, each annotated with its workspace's label
  (`ProjectBuffers.switchCommand`), and `project-buffers`, which shows
  the project's list buffer (`ProjectBuffers.listCommand`). The package
  binds neither; the default config binds `SPC p b`. And `project-forget`,
  which opens a prompt over the remembered projects and drops the one
  chosen (`Forget.forgetCommand`), which nothing binds. And `project-switch`,
  which opens a prompt over the remembered projects and config's roots and
  opens `find-file-in-workspace` at the chosen one's most recently used root
  (`Switch.switchCommand`); the default config binds `SPC p p`. And its
  three placed commands, `project-switch-tab`, `project-switch-split` and
  `project-switch-split-vertically`, which switch with the chosen file
  opening in a new tab or a split (`Switch.placedCommand`).
- **The bindings**: `C-x C-d` runs `find-file-in-another-workspace`,
  in the prompt category `workspace-file` alone (`bindKeys`'s `category`), so
  it holds only while the workspace finder is open. And `C-t`, `C-s` and
  `C-v` run the three placed commands in the prompt category `project`
  alone (`Switch.placedKeys`), so they hold only while `project-switch`'s
  prompt is open.
- **The jobs**: `find-workspace`, which a file's open starts for its
  directory when no answer is cached under the config generation
  (`Workspace.findWork`). A host that is not handed it finds no workspace,
  and says nothing about it. And `find-mode-markers`, which gives a buffer
  whose file opened the minor modes its markers turn on
  (`Workspace.markerWork`, `Workspace/Modes.lean`). And
  `compile-list`, which that job's command starts for each mode it turned
  on whose contribution computes its commands: it runs the contribution's
  listing in the mode's root when its markers' stamps have changed
  (`Compile.listWork`, `packages/compile-api/CompileApi/Listing.lean`). It is registered
  here, not by the `compile` package, because the listing is the core's
  and the mode marker search is what starts it. And
  `workspace-files`, the job of the finder's source, which runs the
  workspace's lister and fzf (`FindFile.answer`). And the picker's three:
  `project-workspaces`, its source's job, which lists the repository's
  worktrees (`FindInProject.answer`); `project-workspace-choose`, which
  lists them again on accept and chooses (`FindInProject.chooseWork`);
  and `project-workspace-find`, which finds a worktree not yet found
  (`FindInProject.findWork`). And the remembered projects' two:
  `remembered-projects-load`, which reads their file the first time it is
  needed (`RememberedDisk.loadWork`), and `remembered-projects-save`, which
  writes it (`RememberedDisk.saveWork`). And the switch's two:
  `project-switch-check`, which checks the chosen root is still a directory
  (`Switch.checkWork`), and `project-switch-find`, which finds the
  workspace at a root not yet found (`Switch.findWork`).
- **Which jobs a restart counts.** `find-workspace`, `find-mode-markers`,
  `compile-list` and `remembered-projects-load` are registered restarted
  (`workJob … (restarted := true)`): a file's open starts them, and a
  restore opens every file buffer it puts back the same way
  (`Files.takeIn`), so it starts them again; one running at a restart is
  not counted as stopped by it. The finder's, the picker's and the switch's
  jobs and `remembered-projects-save` are counted.
- **The sources**: `workspace-files`, in the category
  `workspace-file`, `project-workspaces`, in the category
  `project-workspace`, and `project-buffers`, in the category
  `project-buffer`, kept apart from the global switch's `buffer` so that
  `switch-buffer` still lists every open buffer, and
  `remembered-projects`, in the category `remembered-project`, and
  `projects`, in the category `project`, which the package gives no style
  or display of their own: config picks them as for any category.

This module is apart from `Workspace/Attach.lean` because it is what
a host is handed, not what config calls.

Pinned by `WorkspaceTest.workspaceChecks`, `WorkspaceTest.workspaceModesChecks`,
`WorkspaceTest.findFileChecks`, `WorkspaceTest.findInProjectChecks`,
`WorkspaceTest.projectBufferChecks`, `WorkspaceTest.rememberedChecks`,
`WorkspaceTest.projectSwitchChecks` and `WorkspaceTest.openInChecks`, on the
models, and by `WorkspaceTest.workspacePackageChecks` over the registry the
package makes alone.
-/

namespace Editor.Workspace

/-- The package `workspace`: the workspace commands; the escape's key,
`C-x C-d`, in the workspace finder's prompt category alone; the jobs a
file's open starts to find its directory's workspace and its buffer's modes
on markers, the job that lists a mode's computed commands, the finder's
source's job and the picker's jobs; the project's buffer switch and list;
`project-forget` and the remembered projects' load and save; `project-switch`,
its placed commands and their keys in its prompt's category, and its check
and find jobs; and the finder's source, the picker's, the
project buffer source, the remembered projects' and the switch's. -/
def package : Package :=
  { name := "workspace"
    setup := do
      Extension.add ({ name := "workspace", opened := attach } : FilesApi.Opened)
      Extension.add
          ({  name := ProjectApi.implementationName
              reach := fun continuation path git view carried =>
                Reach.reach continuation path git view carried
              work := Reach.work } : ProjectApi.Workspaces)
      commandWith currentName currentCommand
      commandWith FindFile.name FindFile.command
      commandWith FindInProject.name FindInProject.command
      commandWith FindInProject.escapeName FindInProject.escapeCommand
      commandWith ProjectBuffers.switchName ProjectBuffers.switchCommand
      commandWith ProjectBuffers.listName ProjectBuffers.listCommand
      commandWith Forget.forgetName Forget.forgetCommand
      commandWith Switch.switchName Switch.switchCommand
      for openIn in Switch.placed do
        commandWith (Switch.placedName openIn) (Switch.placedCommand openIn)
      bindKeys FindInProject.escapeKeys FindInProject.escapeName (desc :=
          some FindInProject.escapeDesc) (category := some FindFile.category)
      for openIn in Switch.placed do
        bindKeys (Switch.placedKeys openIn) (Switch.placedName openIn) (desc :=
            some (Switch.placedDesc openIn)) (category := some Switch.category)
      workJob findJob findWork (restarted := true)
      workJob markerJob markerWork (restarted := true)
      workJob Compile.listJob Compile.listWork (restarted := true)
      sourceJob FindFile.job FindFile.answer
      Extension.workJob VcApi.Backend FindInProject.job fun backends =>
          Completion.answering (FindInProject.answer (VcApi.connect? backends))
      Extension.workJob VcApi.Backend FindInProject.chooseJob fun backends =>
          FindInProject.chooseWork (VcApi.connect? backends)
      workJob FindInProject.findJob FindInProject.findWork
      workJob RememberedDisk.loadJob RememberedDisk.loadWork (restarted := true)
      workJob RememberedDisk.saveJob RememberedDisk.saveWork
      workJob Switch.checkJob Switch.checkWork
      workJob Switch.findJob Switch.findWork
      defineSource FindFile.source
      defineSource FindInProject.source
      defineSource ProjectBuffers.source
      defineSource Forget.source
      defineSource Switch.source }

end Editor.Workspace
