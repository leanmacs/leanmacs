import Lake

open Lake DSL System

/-! The package `lsp`: the implementation of `lsp-api`'s service `lsp` over
a language server's JSON-RPC (docs/design/language-servers.md, "The lsp
crate, as built"), and the language sessions that use it from Lean ("Sessions
from Lean, as built"). It holds a crate of its own, `lsp-service` (`rust/`),
which pins `lsp-types` and keeps every type of it inside, and ships it as a
library of its own, as acp does (docs/design/packages.md, "acp, ported, as
built"): the package-set build stages it beside every editor it links, and
the glue that binds it (`ffi/glue.c`) asks the core to load it from there
when the editor starts. No crate of a package is compiled into the editor's
Rust archive.

It is an implementation package: it declares no `editor-interface`
keyword, and no package imports it: consumers import `lsp-api` alone. It
is opt-in (docs/design/packages.md, "The module map"): the default set
does not require it, since the bundle stages no package's library yet; the
fixture set (tests/packages) does, so every package step covers it, and
`mise run install` adds it to a user's config with its library built from
the checkout.

Its lakefile is Lean and not TOML, as acp's is: a TOML lakefile cannot
declare a target that compiles C, a library's `moreLinkObjs`, or the target
that builds the library.

- `editorLibrary` is the package's library: for a user's set, the one
  already built in its `lib/`, which `install` places there; for the
  repository's own sets, or with no `lib/`, the crate's `cdylib` built by
  Cargo (`lspLibraryForm`, `lspInRepository`). The core's package-set
  build stages it beside every editor it links, and writes where in
  `<executable>.libraries`.
- `lspGlue.o` is the package's glue, `ffi/glue.c`, compiled against the
  toolchain's `lean.h`, with no path compiled in: `Lsp.Real`'s initialiser
  reads the library's staged path from the record beside the running
  executable and hands it to the glue's load. The library is not linked,
  so a rebuilt library needs no relink.
- `Lsp` is the package's library: the codec of the crate's text
  (`Lsp.Codec`), the service over a binding (`Lsp.Service`), the language
  sessions (`Lsp.Session` and the pure modules under it, Lean's server
  `Lsp.Lean`, the conversion of positions `Lsp.Positions` and the
  diagnostics kept `Lsp.Reported`), the diagnostics shown, moving to and
  listing them (`Lsp.Diagnostics` and the modules under it), the float beside the
  cursor (`Lsp.Float`), the hover at the cursor (`Lsp.Hover` and the module
  under it), the completion at point (`Lsp.Completion` and the module under
  it), its list of packages and its entry module. `LspReal` is the Rust-backed binding
  alone, whose `moreLinkObjs` is the glue, so the glue is linked into
  exactly the executables that import `Lsp.Real`: the set's editor,
  through the entry module, and the linked test.
- `lsp-test` is its test driver (`lake test`): the codec's golden lines,
  the service over a binding written in the test, and the sessions' pure
  rules, which need no Rust, rooted at `LspTest/Model.lean`.
- `LspTest` holds the test modules, `LspTest/Linked.lean` among them: the
  root of the executable the core's `editorLinked` facet links as the
  editor is linked, which runs the sessions on the stepped host over
  `lsp-api`'s fake, the load of lsp's library, `lsp-api`'s contract on the
  library over a scripted server, and the wiring check on the real `lake
  serve`, and the build of a config laid out as `install` leaves it; and
  `LspTest.FixtureSupport`, the setup of the headless fixture
  `tests/headless/server-table/`, which only the fixture harness's root
  imports.
- `buffers-api` is required for the linked test alone, whose checks close
  a buffer with its fake's `close-buffer`; the library imports nothing of
  it.

After changing a `require`, run in lean/:
  lake -d ../packages/lsp update --keep-toolchain
then the same for every set that reaches this package (tests/packages),
and commit each lake-manifest.json.

Every Lean linter is on and a warning fails the build, as in the core, and
the build's own linters are loaded as a Lean plugin (`lintPlugin`). -/

package lsp where
  testDriver := "«lsp-test»"
  leanOptions := #[⟨`linter.all, true⟩, ⟨`warningAsError, true⟩]

require «lsp-api» from ".." / "lsp-api"

require «buffers-api» from ".." / "buffers-api"

require «editor-core» from ".." / ".." / "lean"

/-- The core's build linters as a Lean plugin, which each library and the
test driver load (the core's `lintPlugin`). -/
def lintPlugin : TargetArray Dynlib :=
  #[`@«editor-core»/lintShared]

/-- Which form of lsp's library a set builds with (`lspLibraryForm`). A copy
of acp's `AcpLibraryForm` (packages/acp/lakefile.lean): one lakefile cannot
import another's definitions. -/
inductive LspLibraryForm where
  /-- The library already built in the package's `lib/`: no process runs. -/
  | prebuilt
  /-- The crate's `cdylib`, built by Cargo from the repository. -/
  | cargo
  deriving DecidableEq, Repr

/-- The form of lsp's library for a set, given whether it is inside the
repository (`lspInRepository`) and whether the package holds its library
already built in `lib/`: the prebuilt one only for a set outside the
repository, a user's, that has it; Cargo for a set in the repository even
with `lib/` present, so the checkout's own sets always build the library
from its source, and for a user's set with no `lib/`. A copy of acp's
`acpLibraryForm`. -/
def lspLibraryForm (inRepository prebuiltPresent : Bool) : LspLibraryForm :=
  if !inRepository && prebuiltPresent then .prebuilt else .cargo

/- Guards: the prebuilt form only outside the repository with `lib/`
present; Cargo inside it whatever `lib/` holds, and outside it with no
`lib/`. -/
#guard lspLibraryForm false true == .prebuilt

#guard lspLibraryForm true true == .cargo

#guard lspLibraryForm true false == .cargo

#guard lspLibraryForm false false == .cargo

/-- Whether the directory `dir` is the directory `root` or under it, both
as paths with their links resolved. A copy of acp's `acpIsUnder`. -/
def lspIsUnder (root dir : String) : Bool :=
  dir == root || dir.startsWith (root ++ "/")

/-- Whether a set is inside the repository, for lsp's library: the
directory two above the package, `repo`, holds a `Cargo.toml`
(`hasManifest`), and the workspace's root package, the set being built,
is in `repo` or under it (`workspaceRoot`); all paths resolved. A config
that requires lsp from the checkout's own `packages/lsp`, as `install`
leaves it, has a `Cargo.toml` two above lsp, so only the workspace's root,
outside the checkout, says it is a user's set. A copy of acp's
`acpInRepository`. -/
def lspInRepository (hasManifest : Bool) (repo workspaceRoot : String) : Bool :=
  hasManifest && lspIsUnder repo workspaceRoot

/- Guards: a set of the repository's own (the fixture set, lsp's own
workspace) is inside it; a user's config is not, though the repository two
above lsp holds its `Cargo.toml`; a directory that only starts with the
repository's name is not under it; and with no `Cargo.toml` above lsp no
set is inside a repository. -/
#guard lspInRepository true "/r" "/r/tests/packages"

#guard lspInRepository true "/r" "/r/packages/lsp"

#guard !lspInRepository true "/r" "/home/u/.config/leanmacs"

#guard !lspInRepository true "/r" "/r-other/set"

#guard !lspInRepository false "/r" "/r/tests/packages"

/-- The package's library (`docs/packages/writing-a-package.md`, "A native
library"), the target the package-set build stages beside every editor it
links (`editorLibrary`, found by name by the core's `setLibraries`): its
value is the library's absolute path, `liblsp_service.dylib` (`.so` off
macOS), in one of two forms (`lspLibraryForm`), acp's two
(packages/acp/lakefile.lean):

- **Already built**, for a set outside the repository, a user's
  (`lspInRepository`), when the package holds `lib/liblsp_service.dylib`:
  that is the library, and no process runs. `mise run install`
  builds it from the checkout and places it there, so the installed app's
  `:reload` of the config it leaves runs no Cargo.
- **Built with Cargo** otherwise, the checkout's own sets among them even
  when `lib/` is present, so a developer who edits lsp's Rust after an
  install never has the gate load a stale library: the crate's `cdylib`,
  built through Lake's `proc` with its own up-to-date check (`cargo build
  --release --locked --lib -p lsp-service`) over the repository's manifest,
  into its target directory, which the core's Rust builds share; the same
  command as `tools/install-app.sh` runs. `cargo` is the bare command name,
  as the core's `buildRust` keeps it, so a missing Cargo fails with Lake's
  own spawn line, which the core's staging reports naming lsp and cargo.
  Only the package-set build reaches this target, never the package's test
  driver, so `mise run lean-test`'s failing `cargo` never runs it.

Its content is the trace. -/
target editorLibrary pkg : FilePath :=
  Job.async do
    let extension := if Platform.isOSX then "dylib" else "so"
    let name := s!"liblsp_service.{extension}"
    let repo ← IO.FS.realPath (pkg.dir / ".." / "..")
    let workspaceRoot ← IO.FS.realPath (← getWorkspace).root.dir
    let inRepository :=
      lspInRepository (← (repo / "Cargo.toml").pathExists) repo.toString workspaceRoot.toString
    let prebuilt := pkg.dir / "lib" / name
    match lspLibraryForm inRepository (← prebuilt.pathExists) with
    | .prebuilt =>
      let library ← IO.FS.realPath prebuilt
      setTrace (← computeTrace library)
      return library
    | .cargo =>
      let targetDir := repo / "target"
      proc (quiet := true)
          { cmd := "cargo"
            args :=
              #["build", "--release", "--locked", "--lib", "-p", "lsp-service", "--manifest-path",
                (repo / "Cargo.toml").toString, "--target-dir", targetDir.toString] }
      let library := targetDir / "release" / name
      setTrace (← computeTrace library)
      return library

/-- The package's glue (`ffi/glue.c`), compiled against the toolchain's own
`lean.h`. No path is compiled in: the library is the one the package-set
build staged beside the executable, which `Lsp.Real`'s initialiser finds
when it runs. Nothing lints C for us, so every warning is an error. -/
target lspGlue.o pkg : FilePath := do
  let srcJob ← inputTextFile <| pkg.dir / "ffi" / "glue.c"
  buildLeanO (pkg.buildDir / "ffi" / "glue.o") srcJob #[] #["-O2", "-Wall", "-Wextra", "-Werror"]

/-- The codec, the service, the sessions, the diagnostics shown, the float,
the hover, the packages and the entry module: every module of the package
but its tests and the binding. -/
@[default_target] lean_lib Lsp where
  globs :=
  #[.one `Lsp.Codec, .one `Lsp.Service, .one `Lsp.Lean, .one `Lsp.Positions, .one `Lsp.Reported,
    .andSubmodules `Lsp.Session, .andSubmodules `Lsp.Diagnostics, .one `Lsp.Float,
    .andSubmodules `Lsp.Hover, .andSubmodules `Lsp.Completion, .one `Lsp.Packages,
    .one `Lsp.EditorPackage]
  plugins := lintPlugin

/-- The Rust-backed binding, with the package's glue. -/
@[default_target] lean_lib LspReal where
  roots := #[`Lsp.Real]
  moreLinkObjs := #[lspGlue.o]
  plugins := lintPlugin

/-- The test modules. -/
@[default_target] lean_lib LspTest where
  globs := #[.submodules `LspTest]
  plugins := lintPlugin

/-- The test driver: the tests that need no Rust. -/
lean_exe «lsp-test» where
  root := `LspTest.Model
  plugins := lintPlugin
