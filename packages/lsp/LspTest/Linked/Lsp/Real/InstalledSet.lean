import Editor.PackageLibrary
import Editor.RealHost
import Editor.Restore.Restart
import Editor.Test.Linked.Services
import Editor.Test.Linked.Trees
import Editor.Test.Linked.UserSet
import Lsp.Real
import LspTest.Check

/-!
# Linked tests: a config laid out as `install` leaves it builds with no Cargo, and its editor loads lsp's library

`mise run install` builds lsp's library from the checkout into the
package's `lib/` and adds `lsp-api` and `lsp`, by the checkout's paths, to
the config's lakefile, ahead of `editor-core` (`tools/install-app.sh`), as
it does acp's (`AcpTest.Linked.acpInstalledSetChecks`). The installed app's
`:reload` then builds that config with the bundle's `lake` and no Cargo:
the core's archive is reused as it is built (`rustSource false`), and lsp's
library target, for a set outside the repository whose package holds
`lib/`, answers the library already built (`lspLibraryForm`,
`lspInRepository` in lsp's lakefile). This check builds such a config with
the toolchain's `lake` the linked test is handed, through the real process
port, in a temporary directory of its own, with no `cargo` on the child's
`PATH` (docs/design/packages.md, "acp, ported, as built"):

1. It checks no `cargo` is on that `PATH` first: on a machine where one is,
   it fails saying it cannot show the property, rather than passing.
2. It copies lsp (the working directory, `.lake` left out) to
   `<tmp>/checkout/packages/lsp`, beside a stub `<tmp>/checkout/Cargo.toml`,
   so that, as in the real checkout, the directory two above lsp holds a
   `Cargo.toml` and only the workspace's root, the config outside it, makes
   the set a user's. It puts the library this linked test loaded
   (`Editor.PackageLibrary.staged "lsp" "lsp"`) at the copy's
   `lib/liblsp_service.<ext>`, and points the copy's three requires
   (`lsp-api`, `buffers-api`, `editor-core`) at the checkout's
   (`Editor.Test.Linked.repointRequires`).
3. It writes `<tmp>/config/lakefile.toml` as the install leaves a config
   that had none, for lsp's part: the editor's generated lakefile with
   `lsp-api` and the copy of lsp added through `:package-install`'s edit
   (`Editor.Test.Linked.installedConfigLakefile`), the checkout's default
   set and core standing in for the bundle's. The copy's manifest pins
   `lsp-api`, so the edit places lsp just ahead of it. It asserts, on the
   written text, that the requires are `default-set`, `lsp`, `lsp-api`,
   `editor-core` in that order, the core last, as
   `coreRefusal?` and the install require. The agents packages, which the
   install adds too, are left out: acp's own check builds them, and this
   one shows lsp's library alone.
4. It runs `lake update --keep-toolchain`, then `lake build -v :editor`,
   both exiting 0: any Cargo run, for the core's archive, for lsp's library
   or for a package's grammars, fails to spawn and fails the build. The
   build registers each job once and prints no wait from a sync task
   (`Editor.Test.Linked.lakeBuildsOnce`). The config requires the
   checkout's default set, whose `languages` takes its grammar libraries
   from its build directory, which `mise run lean` filled
   (`grammarSourceForm`'s built branch, `lean/lakefile.lean`).
5. It removes the copy of lsp, asserts the editor's `editor.libraries`
   names lsp's library staged under the config's build directory, and that
   the editor's `--probe` passes the build's own judgement
   (`Editor.Restore.probeFailure`), which it reaches only once
   `Lsp.Real`'s initialiser has loaded the library, from there.

**The child's environment** is the build job's shape, over the fixture
set's build record, with `PATH=/usr/bin:/bin` and a `HOME` of the check's
own (`Editor.Test.Linked.userSetEnvironment`). **What it writes outside
its directory** is only what the core's, the default set's and `lsp-api`'s
and `buffers-api`'s builds would write in place, which `mise run lean`
built just before. Its directory is removed only once a flush of the
process service has completed (`Editor.Test.Linked.withFlushedBase`), so
nothing still runs in it. Each run's completion is waited for on the run
itself (`Editor.Test.Linked.runToEnd`), the bound a hang guard
(`Editor.Test.Linked.userSetBuildGuard`), past which the run is cancelled.
A run that fails says what it saw (`saw`): its command and which of
`lake update`, `lake build -v :editor` and `editor --probe` it was, and
what it wrote.

The linked test runs in the package's directory (`tools/package-set.sh`),
so lsp's source and the repository are found from there.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.LspTest.Linked.Lsp.Real.InstalledSet : Editor.WiringSet :=
  .wiring
    "the toolchain's lake and the editor it builds, run through the real process port on a config laid out as install leaves it, in a temporary directory of its own"
    "only a real build shows which tools a set's build runs, and only a real executable loads lsp's staged library; no fake builds a set or starts an editor"

namespace LspTest.Linked

open Editor Editor.Test.Linked

/-- The library file a build of lsp makes on this platform. -/
def lspLibraryFile : String :=
  s!"liblsp_service.{if System.Platform.isOSX then "dylib" else "so"}"

/-- The requires of the config's lakefile, in order, as the install leaves
them for lsp's part: the set, the two language-session packages, lsp
ahead of the `lsp-api` it requires, and the core last. -/
def installedRequires : List String :=
  ["default-set", "lsp", "lsp-api", "editor-core"]

/-- Copies lsp, from the working directory, into the package directory of
a checkout at `checkout` (`<checkout>/packages/lsp`, beside a stub
`<checkout>/Cargo.toml`), with `library` at its `lib/` and its requires
pointed at the repository `repo`'s packages and core; answers the copy. -/
def copyLsp (checkout repo : System.FilePath) (library : String) : IO System.FilePath := do
  let copy := checkout / "packages" / "lsp"
  copyPackage "." copy
  IO.FS.writeFile (checkout / "Cargo.toml")
      "# A stub: the directory two above lsp holds a Cargo.toml, as the checkout does.\n"
  repointRequires copy
      [{ line := "require «lsp-api» from \"..\" / \"lsp-api\"", relative := "../lsp-api",
         directory := repo / "packages" / "lsp-api" },
        { line := "require «buffers-api» from \"..\" / \"buffers-api\"",
          relative := "../buffers-api", directory := repo / "packages" / "buffers-api" },
        { line := "require «editor-core» from \"..\" / \"..\" / \"lean\"", relative := "../../lean",
          directory := repo / "lean" }]
  IO.FS.createDirAll (copy / "lib")
  IO.FS.writeBinFile (copy / "lib" / lspLibraryFile) (← IO.FS.readBinFile library)
  return copy

/-- The check of a config laid out as `install` leaves it, built
with the toolchain's `lake` under `sysroot` through `services`' real
process port, in a temporary directory of its own. -/
def lspInstalledSetChecks (sysroot : String) (services : Editor.Test.Linked.Services) :
    List Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  [{  name :=
        "a config laid out as install leaves it, with lsp's library already built in its lib/, builds with the toolchain's lake and no cargo on PATH, and its editor loads lsp's library from the set's build once lsp's source is removed"
      run :=
        Editor.Test.Linked.withFlushedBase services.jobs fun tmp => do
          if let some reason← cargoOnUserPath? then
            return ← saw false reason
          let repo ← IO.FS.realPath (".." / "..")
          let record ←
            IO.FS.readFile
                (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
          let home := tmp / "home"
          IO.FS.createDirAll home
          let environment := userSetEnvironment record home
          let lsp ← copyLsp (tmp / "checkout") repo (← Editor.PackageLibrary.staged "lsp" "lsp")
          let config := tmp / "config"
          IO.FS.createDirAll config
          let text ←
            match
              ←
                installedConfigLakefile config (repo / "packages") (repo / "lean")
                    [("lsp-api", repo / "packages" / "lsp-api"), ("lsp", lsp)] with
            | .ok text =>
              pure text
            | .error how =>
              return ← saw false s!"the config's lakefile could not be made: {how}"
          unless
            requireNames text == installedRequires && lastRequireName? text == some "editor-core" do
            return ←
                saw false
                    s!"the config's lakefile requires {requireNames text}, not {installedRequires} with the core last:\n{text}"
          IO.FS.writeFile (config / "lakefile.toml") text
          if let .error how←
              lakeSucceeds services lake environment config #["update", "--keep-toolchain"] then
            return ← saw false how
          if let .error how←
              lakeBuildsOnce services lake environment config #["build", "-v", ":editor"] then
            return ← saw false how
          IO.FS.removeDirAll lsp
          let editor := config / ".lake" / "build" / "bin" / "editor"
          let staged := config / ".lake" / "build" / "libraries" / "lsp" / lspLibraryFile
          let libraries ← IO.FS.readFile (editor.toString ++ ".libraries")
          unless libraries == s!"lsp\t{staged}\n" do
            return ←
                saw false
                    s!"the config's editor.libraries holds {repr libraries}, not lsp's library at {staged}"
          match
            ←
              runToEnd services
                  { program := editor.toString, arguments := #["--probe"], directory := "/" } with
          | .error how =>
            saw false how
          | .ok ran =>
            let failure := Editor.Restore.probeFailure ran
            saw (failure == none)
                s!"the config's editor, with lsp's source removed: {failure.getD ""}" }]

end LspTest.Linked
