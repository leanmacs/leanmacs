import Compile
import Compile.Compiled
import CompileApiTest.Contract
import CompileApiTest.Listing
import CompileTest.Check
import Editor.Config.Packages
import Editor.Extension
import Editor.Role

/-!
# Model tests: `Compile/Compiled.lean`

The model tests of `Compile/Compiled.lean`: `compilePackageChecks`.
The test driver's root, `CompileTest/Model.lean`, runs them; its module doc
says what each shows.
-/

namespace CompileTest

open Editor

/-- The checks of the `compile` package (`Compile/Compiled.lean`):
the ex names it binds are its own to bind, and what it registers on its
own, read through the core's test double for that
(`Config.State.ofPackages`, `Editor/Config/Packages.lean`): the contract of
the interface package `compile-api` (`CompileApiTest.contractChecks`), with
a check that it bites; its commands,
its job, its mode, its ex names with what each takes, no key, and the
contributions that ship, each for the owner `compile`; and its run reported
as stopped by a restart (`workJob … (reported := true)`), and no job
restarted by its owner. -/
def compilePackageChecks : List Check :=
  -- The contract of `compile-api`, at whose point compile registers its
  -- shipped modes, over its package, each of its sentences one check.
  ((CompileApiTest.contractChecks Compile.package).map fun (name, held) =>
      { name, run := pure held }) ++
    [{  name :=
          "the contract of compile-api this list runs bites: over a package of the compile package's name that registers, at the point directly, a contribution with no marker, its sentence about markers fails and the others hold"
        run :=
          let broken : Package :=
            { name := Compile.package.name
              setup :=
                Extension.add ({ mode := "broken-mode", markers := #[] } : Compile.Contribution) }
          pure
            (((CompileApiTest.contractChecks broken).filter (!·.2)).map (·.1) ==
              [s!"every contribution `{Compile.package.name}` registers has a marker"]) },
      { name :=
          "the package compile binds the ex names compile, compile-command, recompile, kill-compilation, next-error, previous-error, run-command, run and kill-run, in that order, each to a command it registers"
        run :=
          let registered := Compile.package.registered
          pure
            (registered.ex.map (·.name) ==
                #["compile", "compile-command", "recompile", "kill-compilation", "next-error",
                  "previous-error", "run-command", "run", "kill-run"] &&
              registered.ex.all fun binding =>
                registered.commands.any (·.name == binding.command)) },
      { name :=
          "the package compile is accepted alone and registers, for the owner compile: compile, compile-command, recompile, compile-confirm, kill-compilation, compilation-output, next-error, previous-error, compile-goto-error and compile-visit, and the run's run, run-command, kill-run, run-output and run-tick; the jobs compile-run and run-clock and no job compile-list; the modes compilation and run, run's refresh run and its activate compile-goto-error; the ex names compile, compile-command and run-command, which take text, and recompile, kill-compilation, next-error, previous-error, run and kill-run, each bound to the command of its name; no key; and cargo-mode, lake-mode and mise-mode as its contributions, in that order"
        run :=
          let (state, refused) : Config.State Unit Unit × Array String :=
            Config.State.ofPackages #[Compile.package]
          let registry := state.registry
          let owned (name : String) : Bool :=
            (registry.find? name).any (·.owner == Compile.package.owner)
          pure
            (refused == #[] &&
              [Compile.compileName, Compile.commandName, Compile.recompileName, Compile.confirmName,
                    Compile.killName, Compile.outputName, Compile.nextName, Compile.previousName,
                    Compile.gotoName, Compile.visitName, Compile.runName, Compile.runCommandName,
                    Compile.killRunName, Compile.runOutputName, Compile.tickName].all
                owned &&
              registry.jobs.map (fun entry => (entry.registration.name, entry.owner)) ==
                #[(Compile.runJob, Compile.package.owner),
                  (Compile.clockJob, Compile.package.owner)] &&
              (registry.mode? Compile.modeName).isSome &&
              ((registry.mode? Compile.runModeName).map fun mode =>
                  mode.roles.map fun (role, command) => (role.name, command)) ==
                some
                  [(Role.refresh.name, Compile.runName), (Role.activate.name, Compile.gotoName)] &&
              registry.ex? "run-command" ==
                some { name := "run-command", command := Compile.runCommandName, takes := .text } &&
              (registry.ex? "run").map (·.command) == some Compile.runName &&
              (registry.ex? "kill-run").map (·.command) == some Compile.killRunName &&
              registry.ex? "compile" ==
                some { name := "compile", command := Compile.compileName, takes := .text } &&
              registry.ex? "compile-command" ==
                some
                  { name := "compile-command", command := Compile.commandName, takes := .text } &&
              (registry.ex? "recompile").map (·.command) == some Compile.recompileName &&
              (registry.ex? "kill-compilation").map (·.command) == some Compile.killName &&
              (registry.ex? "next-error").map (·.command) == some Compile.nextName &&
              (registry.ex? "previous-error").map (·.command) == some Compile.previousName &&
              registry.bindings.isEmpty &&
              (Test.hookOf registry).contributions.map (·.mode) ==
                #["cargo-mode", "lake-mode", "mise-mode"] &&
              (registry.extensions.filter (·.key == TypeName.typeName Compile.Contribution)).map
                  (·.owner) ==
                #[Compile.package.owner, Compile.package.owner, Compile.package.owner]) },
      { name :=
          "the package compile's job compile-run is reported as stopped by a restart, and it registers no other reported job, so not the run's clock run-clock, and none restarted by its owner"
        run :=
          let (state, _) : Config.State Unit Unit × Array String :=
            Config.State.ofPackages #[Compile.package]
          let registry := state.registry
          pure
            ((registry.jobs.filter (·.registration.reported)).map (·.registration.name) ==
                #[Compile.runJob] &&
              registry.reported Compile.runJob &&
              (registry.jobs.filter (·.registration.restarted)).isEmpty) }]

end CompileTest
