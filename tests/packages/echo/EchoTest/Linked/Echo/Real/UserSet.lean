import Echo.Real
import EchoTest.Check
import Editor.PackageLibrary
import Editor.PackageSet.Build
import Editor.RealHost
import Editor.Restore.Restart
import Editor.Test.Linked.Services
import Editor.Test.Linked.Trees
import Editor.Test.Linked.UserSet

/-!
# Linked tests: a user's set with echo builds with no Cargo, and its editor loads echo's library from the set's build

A user's set is a set outside the repository, so it reuses the core's Rust
archive as it is built (`rustSource false`, `prebuilt`, in
`lean/lakefile.lean`) and no Cargo runs for it; a package whose native code
is a library of its own adds nothing there. These checks build such a set with the toolchain's
`lake` the linked test is handed, the one the app bundles and its build
job runs, through the real process port, in a temporary directory of the
check's own, with no `cargo` on the child's `PATH`
(docs/design/packages.md, "A package's library, staged and loaded, as
built"):

- **A prebuilt library builds with no Cargo, and loads from the set's
  build.** A copy of echo (`.lake` left out) holds the library this linked
  test loaded (`Editor.PackageLibrary.staged "echo" "echo"`) at
  `lib/libecho_service.<ext>`,
  so its `editorLibrary` target answers it and runs no process; its core
  require names the repository's core. A set requiring the default set,
  the copy and the core last, as a user's config does, resolves with
  `lake update --keep-toolchain` and builds with `lake build -v :editor`,
  both exiting 0: any Cargo run would fail to spawn and fail the build.
  The build registers each job once and prints no wait from a sync task
  (`Editor.Test.Linked.lakeBuildsOnce`): a job registered twice is a build
  key a lakefile facet fetched inside a job's continuation, which lets
  Lake 4.35.0's `computeExportInfo` await a job not yet done and flood the
  output with Lean's panic (docs/design/packages.md, "The build, as a
  job").
  Then the copy, the package's whole source directory, is removed, the
  set's `editor.libraries` names the library staged under the set's build
  directory, and that editor's `--probe` passes the build's own judgement
  (`Editor.Restore.probeFailure`), which it reaches only once echo's
  initialiser loaded its library, from there.
- **A library that must be built, with its tool missing, stops the build
  naming the package and the tool.** A second copy of echo, with no
  `lib/`, whose target then runs `cargo`, in a set of its own requiring
  only it and the core: `lake build :editorLibraries` exits non-zero, and
  the build job's reading of its lines (`PackageSet.missingTooling?`)
  answers the core's sentence for echo and cargo, so Lake's real line and
  the reader are held to each other.
- **A package that still declares an `editorRustCrate` target is
  refused, naming it and pointing at package libraries.** A third copy of
  echo, its library prebuilt in `lib/` so no Cargo is needed, with an
  `editorRustCrate` target appended to its lakefile, in a set requiring
  only it and the core: `lake build :editorLibraries` exits non-zero, and
  the build job's reading of its lines (`PackageSet.failureReason?`)
  answers the core's refusal for echo (`rustCrateRefusal` in
  `lean/lakefile.lean`).
- **What an app bundle ships of a set is listed with each job registered
  once.** A fourth copy of echo, its library prebuilt in `lib/`, placed
  under the set's own directory, since `editorShipped` refuses a package
  outside it (`shippedPlace`), in a set requiring only it and the core:
  `lake build -v :editorShipped :editor` passes `lakeBuildsOnce`. The
  first check's `:editor` reaches `coreIdentity` but not `editorShipped`,
  which only `editorApp` fetches, and that never runs in the gate (it
  signs, and needs an arm64 Mac). `editorShipped` comes first so that
  `:editor`'s fetch of the same modules on the fetch thread runs while
  any fetch the facet left in a job's continuation does: with its
  `oExport` fetches moved back into a `bindM`, this build registered
  about 585 captions twice in each run, where `:editor` first, or
  `:editorShipped` alone, registered none.

**The child's environment** is the build job's shape
(`PackageSet.Order.environmentOf`): the user's Lean, Lake and compiler
variables removed (`PackageSet.clearedVariables`), then the fixture set's
build record (`editor.build`, read with `PackageSet.buildIn`) set over
them, with `PATH=/usr/bin:/bin` and a `HOME` of the check's own, so
nothing reads the developer's PATH or home. That `cargo` is in neither
directory is checked first: on a machine where it is, the check fails
saying it cannot show the property, rather than passing.

**What it writes outside its directory** is only what the core's and the
default set's builds would write in place, which `mise run lean` built
just before. `languages`' grammar libraries come from
`packages/languages/.lake/build/grammars/<platform>/`, which `mise run
lean` filled, so the set still runs no Cargo (`grammarSourceForm`'s built
branch, `lean/lakefile.lean`). Its directory is removed only once a flush of the process
service has completed (`Editor.Test.Linked.withFlushedBase`), so nothing
still runs in it. Each run's completion is waited for on the run itself,
the bound a hang guard.

The linked test runs in the package's directory (`tools/package-set.sh`),
so echo's source and the repository are found from there. The helpers a
build of a user's set needs are the linked test kit's
(`Editor.Test.Linked.UserSet`), which acp's installed-set check shares.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.EchoTest.Linked.Echo.Real.UserSet : Editor.WiringSet :=
  .wiring
    "the toolchain's lake and the editor it builds, run through the real process port on a user's set in a temporary directory of its own"
    "only a real build shows which tools a set's build runs, and only a real executable loads a staged library; no fake builds a set or starts an editor"

namespace EchoTest.Linked

open Editor Editor.Test.Linked

/-- The library file a build of echo makes on this platform. -/
def echoLibraryFile : String :=
  s!"libecho_service.{if System.Platform.isOSX then "dylib" else "so"}"

/-- The sentence the core refuses echo with when it declares an
`editorRustCrate` target (`rustCrateRefusal "echo"` in
`lean/lakefile.lean`, whose `#guard` pins the whole text). -/
def echoRustCrateRefusal : String :=
  "echo declares an `editorRustCrate` target, but the editor no longer compiles a package's Rust into its own archive: ship it as a package library of its own, declared with an `editorLibrary` target and written against `editor-package` (docs/packages/writing-a-package.md, 'A native library')"

/-- Copies echo, from the working directory, into `copy`, its core required
from `core`, absolute, in its lakefile and its manifest
(`Editor.Test.Linked.repointRequires`, which throws when either holds no
line to replace); with `library`, that library at `lib/` of the copy. -/
def copyEcho (copy core : System.FilePath) (library : Option String) : IO Unit := do
  Editor.Test.Linked.copyPackage "." copy
  Editor.Test.Linked.repointRequires copy
      [{ line := "require «editor-core» from \"..\" / \"..\" / \"..\" / \"lean\"",
         relative := "../../../lean", directory := core }]
  if let some library := library then
    IO.FS.createDirAll (copy / "lib")
    IO.FS.writeBinFile (copy / "lib" / echoLibraryFile) (← IO.FS.readBinFile library)

/-- The checks of a user's set holding echo, built with the toolchain's
`lake` under `sysroot` through `services`' real process port, each in a
temporary directory of its own. -/
def echoUserSetChecks (sysroot : String) (services : Editor.Test.Linked.Services) : List Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  [{  name :=
        "a user's set outside the repository whose package declares a library already built builds with the toolchain's lake, with no cargo on PATH, and its editor loads the library from the set's build once the package's source directory is removed"
      run :=
        Editor.Test.Linked.withFlushedBase services.jobs fun tmp => do
          if let some reason← cargoOnUserPath? then
            return ← saw false reason
          let repo ← IO.FS.realPath (".." / ".." / "..")
          let record ←
            IO.FS.readFile
                (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
          let home := tmp / "home"
          IO.FS.createDirAll home
          let environment := userSetEnvironment record home
          let echo := tmp / "echo"
          copyEcho echo (repo / "lean") (some (← Editor.PackageLibrary.staged "echo" "echo"))
          let set := tmp / "set"
          IO.FS.createDirAll set
          IO.FS.writeFile (set / "lakefile.toml")
              (userSetLakefile "user-set"
                [("default-set", repo / "packages"), ("echo", echo),
                  ("editor-core", repo / "lean")])
          if let .error how←
              lakeSucceeds services lake environment set #["update", "--keep-toolchain"] then
            return ← saw false how
          if let .error how←
              lakeBuildsOnce services lake environment set #["build", "-v", ":editor"] then
            return ← saw false how
          IO.FS.removeDirAll echo
          let editor := set / ".lake" / "build" / "bin" / "editor"
          let staged := set / ".lake" / "build" / "libraries" / "echo" / echoLibraryFile
          let libraries ← IO.FS.readFile (editor.toString ++ ".libraries")
          unless libraries == s!"echo\t{staged}\n" do
            return ←
                saw false
                    s!"the set's editor.libraries holds {repr libraries}, not echo's library at {staged}"
          match
            ←
              runToEnd services
                  { program := editor.toString, arguments := #["--probe"], directory := "/" } with
          | .error how =>
            saw false how
          | .ok ran =>
            let failure := Editor.Restore.probeFailure ran
            saw (failure == none)
                s!"the set's editor, with echo's source removed: {failure.getD ""}" },
    { name :=
        "a user's set whose package's library must be built with cargo, and has no cargo on PATH, stops naming echo and cargo"
      run :=
        Editor.Test.Linked.withFlushedBase services.jobs fun tmp => do
          if let some reason← cargoOnUserPath? then
            return ← saw false reason
          let repo ← IO.FS.realPath (".." / ".." / "..")
          let record ←
            IO.FS.readFile
                (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
          let home := tmp / "home"
          IO.FS.createDirAll home
          let environment := userSetEnvironment record home
          let echo := tmp / "echo"
          copyEcho echo (repo / "lean") none
          let set := tmp / "set"
          IO.FS.createDirAll set
          IO.FS.writeFile (set / "lakefile.toml")
              (userSetLakefile "user-set" [("echo", echo), ("editor-core", repo / "lean")])
          if let .error how←
              lakeSucceeds services lake environment set #["update", "--keep-toolchain"] then
            return ← saw false how
          match
            ←
              runToEnd services
                  { program := lake, arguments := #["build", ":editorLibraries"], environment,
                    directory := set } with
          | .error how =>
            saw false how
          | .ok ran =>
            let said := (ranLines ran).findSome? PackageSet.missingTooling?
            let expected := "cargo is required to build echo's library, and none works here ("
            saw (ran.exit != .code 0 && (said.map (·.startsWith expected)) == some true)
                s!"the build ended {repr ran.exit} and said {repr said}:\n{ranTail ran}" },
    { name :=
        "a user's set whose package still declares an editorRustCrate target stops, naming the package and pointing at package libraries"
      run :=
        Editor.Test.Linked.withFlushedBase services.jobs fun tmp => do
          if let some reason← cargoOnUserPath? then
            return ← saw false reason
          let repo ← IO.FS.realPath (".." / ".." / "..")
          let record ←
            IO.FS.readFile
                (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
          let home := tmp / "home"
          IO.FS.createDirAll home
          let environment := userSetEnvironment record home
          let echo := tmp / "echo"
          copyEcho echo (repo / "lean") (some (← Editor.PackageLibrary.staged "echo" "echo"))
          let lakefile ← IO.FS.readFile (echo / "lakefile.lean")
          IO.FS.writeFile (echo / "lakefile.lean")
              (lakefile ++
                "\ntarget editorRustCrate pkg : FilePath :=\n  return Job.pure (pkg.dir / \"rust\" / \"Cargo.toml\")\n")
          let set := tmp / "set"
          IO.FS.createDirAll set
          IO.FS.writeFile (set / "lakefile.toml")
              (userSetLakefile "user-set" [("echo", echo), ("editor-core", repo / "lean")])
          if let .error how←
              lakeSucceeds services lake environment set #["update", "--keep-toolchain"] then
            return ← saw false how
          match
            ←
              runToEnd services
                  { program := lake, arguments := #["build", ":editorLibraries"], environment,
                    directory := set } with
          | .error how =>
            saw false how
          | .ok ran =>
            let said := (ranLines ran).findSome? PackageSet.failureReason?
            saw (ran.exit != .code 0 && said == some echoRustCrateRefusal)
                s!"the build ended {repr ran.exit} and said {repr said}:\n{ranTail ran}" },
    { name :=
        "a user's set holding echo under its own directory lists what an app bundle ships of it and links its editor in one verbose build, each job registered once"
      run :=
        Editor.Test.Linked.withFlushedBase services.jobs fun tmp => do
          if let some reason← cargoOnUserPath? then
            return ← saw false reason
          let repo ← IO.FS.realPath (".." / ".." / "..")
          let record ←
            IO.FS.readFile
                (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
          let home := tmp / "home"
          IO.FS.createDirAll home
          let environment := userSetEnvironment record home
          let set := tmp / "set"
          let echo := set / "echo"
          copyEcho echo (repo / "lean") (some (← Editor.PackageLibrary.staged "echo" "echo"))
          IO.FS.writeFile (set / "lakefile.toml")
              (userSetLakefile "user-set" [("echo", echo), ("editor-core", repo / "lean")])
          if let .error how←
              lakeSucceeds services lake environment set #["update", "--keep-toolchain"] then
            return ← saw false how
          match
            ←
              lakeBuildsOnce services lake environment set
                  #["build", "-v", ":editorShipped", ":editor"] with
          | .error how =>
            saw false how
          | .ok () =>
            saw true "" }]

end EchoTest.Linked
