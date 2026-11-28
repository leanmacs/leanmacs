import Compile
import Compile.Run
import Compile.Shipped
import Editor.Package

/-!
# The `compile` package: the compile mode's commands, its job, its mode, the contributions that ship and its ex names

What a host registers so that `compile` runs (`Compile.lean`): the
package `compile` (`Compile.package`, `Editor/Package.lean`). A host
registers it for the owner `compile` when its loop starts, before any
config (`Editor/Config/Packages.lean`).

- **The commands**: `compile`, which starts a run in the focused
  buffer's scope (`Compile.compileCommand`); `compile-command`, which runs
  one of the on-modes' named commands (`Compile.commandCommand`), bound to
  no key; `recompile`, which reruns its
  last line (`Compile.recompileCommand`); `compile-confirm`, which no key
  runs: the prompt that asks before a restart answers it
  (`Compile.confirmCommand`); `kill-compilation`, which kills
  the scope's run in flight (`Compile.killCommand`); and
  `compilation-output`, which no key runs: the run job posts its output to
  it (`Compile.outputCommand`); `next-error` and `previous-error`, which
  step through the focused buffer's scope's locations
  (`Compile.stepCommand`); `compile-goto-error`, which follows the link of
  the location at the cursor of a compilation buffer or of `*run*`, the
  modes' `activate` (`Compile.gotoCommand`); and `compile-visit`, which no
  key runs: a location's link names it, and it visits that location
  (`Compile.visitCommand`). The run panel's
  (`Compile/Run.lean`): `run`, which reruns the scope's run line
  (`Compile.runRunCommand`); `run-command`, which sets it and runs it
  (`Compile.runCommandCommand`); `kill-run`, which kills the scope's run
  (`Compile.killRunCommand`); and `run-output` and `run-tick`, which no
  key runs: the run job posts a run's output to the first
  (`Compile.runOutputCommand`) and the clock its ticks to the second
  (`Compile.tickCommand`).
- **The jobs**: `compile-run`, which runs the child, a compile's or a
  run's, posts its output as it comes and finishes with how it ended
  (`Compile.runWork`). A host
  that is not handed it runs no compile, and says so when one is asked for.
  It is reported: one running when the process ends is said stopped by the
  next start's restore. `run-clock`, which posts `run-tick` every second
  while a run goes (`Compile.clockWork`); it is not reported, and a host
  not handed it rewrites the run's header on output and at the end only.
  The job `compile-list`, which runs a contribution's listing, is the
  `workspace` package's (`packages/workspace/Workspace/Compiled.lean`,
  `packages/compile-api/CompileApi/Listing.lean`): a host handed this package and not
  that one offers a contribution's own commands and no listed ones.
- **The modes**: `compilation`, the compilation buffer's major mode
  (`Compile.mode`), and `run`, `*run*`'s (`Compile.runMode`).
- **The contributions** that ship (`Compile.shipped`,
  `Compile/Shipped.lean`): `cargo-mode`, `lake-mode` and `mise-mode`,
  each registered with `compileContribution`.
- **The ex names** (`exCommand`), in this order, which the ex names'
  completion source keeps: `compile` runs `compile` and takes text: the
  rest of the line is the command line, run in the buffer's workspace; with
  none it asks for one. `compile-command` runs `compile-command` and takes
  text: the rest of the line chooses one of the buffer's on-modes' named
  commands, by its candidate or its bare name, and with none it asks for
  one. `recompile` runs `recompile` and takes nothing: it reruns the
  workspace's last line. `kill-compilation` runs `kill-compilation` and
  takes nothing. `next-error` and `previous-error` run the commands of
  those names and take nothing: they step through the locations of the
  focused buffer's workspace's compilation. `run-command` runs
  `run-command` and takes text: the rest of the line is the run line, kept
  for the workspace and run; with none it asks for one. `run` and
  `kill-run` run the commands of those names and take nothing. No global
  key binds them; the default config binds the run's under `SPC r`. A
  host must be handed the `ex` package (`packages/ex/Ex/Compiled.lean`) for a
  line to run them; this package names it nowhere, and the `ex` package
  does not name this one.

This module is apart from `Compile.lean` because it is what a host is
handed, not what config calls.

Pinned by `CompileTest.compilePackageChecks`, which reads what the package
registers on its own, and `CompileTest.compileChecks`,
`CompileTest.compileLocationChecks`, `CompileTest.compileHookChecks` and
`CompileTest.runPanelChecks`, on the models; and, in an editor built from a set that holds it, by the
package's headless fixtures (`tests/headless/ex-names`, `config`).
-/

namespace Editor.Compile

/-- The package `compile`: the compile mode's commands, its job, its mode,
the contributions that ship (`shipped`) and its ex names. -/
def package : Package :=
  { name := "compile"
    setup := do
      commandWith compileName compileCommand
      commandWith commandName commandCommand
      commandWith recompileName recompileCommand
      commandWith confirmName confirmCommand
      commandWith killName killCommand
      commandWith outputName outputCommand
      commandWith nextName (stepCommand nextName true)
      commandWith previousName (stepCommand previousName false)
      commandWith gotoName gotoCommand
      commandWith visitName visitCommand
      commandWith runName runRunCommand
      commandWith runCommandName runCommandCommand
      commandWith killRunName killRunCommand
      commandWith runOutputName runOutputCommand
      commandWith tickName tickCommand
      workJob runJob runWork (reported := true)
      workJob clockJob clockWork
      defineMode mode
      defineMode runMode
      for contribution in shipped do
        compileContribution contribution
      exCommand "compile" compileName (takes := .text)
      exCommand "compile-command" commandName (takes := .text)
      exCommand "recompile" recompileName
      exCommand "kill-compilation" killName
      exCommand "next-error" nextName
      exCommand "previous-error" previousName
      exCommand "run-command" runCommandName (takes := .text)
      exCommand "run" runName
      exCommand "kill-run" killRunName }

end Editor.Compile
