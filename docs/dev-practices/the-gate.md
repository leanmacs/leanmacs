# The gate

```sh
mise run ci
```

This is everything that must pass before review and before landing. It
builds the code, runs its tests, checks its formatting and runs the
structural tools, and each step passes or fails by its command's exit
status alone (`.agents/rules/gates.md`). `hk check` runs the same task, the
pre-commit hook runs it when a staged path is one the gate reads ("The
pre-commit hook", below), and CI runs it, unchanged, on `macos-26` and on
`ubuntu-24.04` for every push and pull request ([`ci.md`](ci.md)).

The gate opens no window, makes no surface on one, reads and writes no
clipboard, and needs neither a display nor Docker: every window it runs is
the window port's fake, the scripted platform, and every clipboard the
clipboard port's fake. What needs a display, a person or a container is a
task of its own ([`on-demand-checks.md`](on-demand-checks.md)), and a
change that touches the window, the surface or the clipboard is done when
`mise run linux-window` exits 0 too.

## What `ci` runs

`ci` is its `depends`, each a task of `mise.toml`, whose comments say the
details:

- **`fmt`**: `cargo fmt --all --check`.
- **`lint`**: clippy over every crate and target with warnings denied,
  under the root `clippy.toml`'s bans, and over `tests/wait-lints/`, whose
  calls of each banned wait must each be refused ("The wait lints", below).
- **`deny`**: cargo-deny's bans over the workspace's dependency graph
  (`deny.toml`), stale wrappers errors, and over each package crate's graph
  alone, echo's, acp's and `languages`' grammar-source crate's ("The Rust
  bans check").
- **`doc`**: rustdoc over every crate, private items included, broken
  intra-doc links denied.
- **`test`**: `cargo test --workspace`: the Rust unit, integration and doc
  tests, and the unit tests of the examples declared `test = true`.
- **`lean-test`**: the Lean model tests (`lake test`), the linters' checks
  (`lake exe lint-test`) and each package's Lake test driver over the
  fixture set ("The package steps"), and the test driver of the package
  `ini-grammar` of the grammar set (`tests/grammar-set/`), which no package
  step reaches, all with a `cargo` that fails first on the PATH, so none of
  them needs the Rust library.
- **`lean`**: `lake build` of the core and its test executables with every
  linter on and warnings errors, which runs Cargo for the Rust static
  library; the editor and fixture harness of the default set (`packages/`)
  and of the fixture set (`tests/packages/`), whose builds compile
  `languages`' seventeen grammars from their pinned sources through Cargo, the
  shipped languages' among them, since the library compiles in none
  (`editorGrammars`;
  [`packages.md`](../design/packages.md), "A package's grammars"), each
  package's targets and linked test ("The package steps"); the editor of
  the set that holds
  no package (`tests/empty-set/`); and the editor of the grammar set
  (`tests/grammar-set/`), whose build stages its package's `grammars/`
  and writes `editor.grammars`, with its package's targets and linked
  test, each on a line of its own.
- **`lean-deny`**: lean-deny's check of the structure rules
  (`.agents/rules/structure.md`) over the default set and over the core
  ("The structure check").
- **`lean-fmt`**: lean-fmt's format and lint checks over the core, each
  package of the fixture set ("Formatting") and the grammar set's package.
- **`ffi-test`**: cargo-deny over the core's generated crate ("The Rust
  bans check"); `ffi-test`'s checks of the Lean/Rust boundary;
  `contract-test`, the ports' contracts against their real bindings;
  `config-test`, the config session against the real elaborator; the
  display, theme and excerpt pictures; the headless fixtures under
  `tests/headless` on the default set's fixture harness, stepped on the
  fakes ([`headless-mode.md`](headless-mode.md), "How the gate runs a
  fixture"); each package's linked test and headless fixtures ("The
  package steps"), `languages`' among them, which checks the grammars the
  default set's build compiled, draws a `.rs` file and a Markdown
  paragraph's inline markup with them, and that a grammar source that does
  not compile fails a set's build; and the grammar set's package's linked
  test, handed the
  grammar set's editor, the fixture grammar library Cargo builds and the
  syntax fixtures. Two test-only crates are built by Cargo for it, each
  line building the one it needs and passing the path its binary prints:
  `editor-syntax-fixture-ini`'s INI grammar library, `contract-test`'s
  fourth argument and the grammar set's linked test's second; and
  `editor-syntax-fixture-grammars`' directory of the six former built-ins,
  built as libraries from `languages`' pins with its queries beside them,
  since the library compiles in no grammar: `ffi-test`'s one
  argument (after `wiring` for its wiring run), `contract-test`'s fifth,
  `config-test`'s ninth, and every linked test's third, through
  `tools/package-set.sh run`'s. The install check of that package
  (`mise run grammar-install-check`), and that of the default set's
  grammars (`mise run languages-install-check`), are on demand, never here
  ([`on-demand-checks.md`](on-demand-checks.md)).
- **`window-scenarios`**: each window scenario of `ffi-test`
  (`FfiTest.windowScenarios`), the window mode's wiring on the scripted
  platform with a real editor loop thread, a line each
  ([`real-thread-checks.md`](real-thread-checks.md), "How the set runs").
- **`c-fmt`**: clang-format's check over the tracked C and C++ sources
  ("Formatting").
- **`workflow-lint`**: actionlint and zizmor over `.github/workflows`.
  What the workflows must do beyond that is a reviewer rule
  (`.agents/rules/workflows.md`).

Two checks of the repository rather than the editor are outside `ci`:
`mise run secrets-scan`, gitleaks over `main`'s history, which CI runs as
a job of its own, and `mise run infra-check`, the offline checks of the
repository's GitHub settings ([`publishing.md`](publishing.md)).

## The package steps

`tools/package-set.sh` runs one step of the gate over every package of a
set, in the order Lake names them (`lake -d <set> query
:editorPackages`), and passes each command's exit status through, stopping
at the first that fails:

- `test`, in `lean-test`: each package's Lake test driver.
- `build`, in `lean`: the set's editor and fixture harness, then each
  package's default targets and its linked test's executable.
- `fmt`, in `lean-fmt`: lean-fmt over each package.
- `run`, in `ffi-test`: each package's linked test, in its directory, with
  the toolchain's directory, the core's `.olean` directory and the test
  grammars' directory (`editor-syntax-fixture-grammars`, which a linked test
  that draws with a real grammar declares or registers, and every other
  ignores), then the set's fixture harness over its `tests/headless/`.

The gate runs them over the fixture set, which requires the default set,
so every default package is among them; `ffi-test` then runs the default
set's fixtures on the default set's own harness (`--no-linked run`), so no
linked test runs twice. The stress loop's `linked-wiring` suite is `run
--wiring`, each linked test's wiring groups alone.

## The Rust bans check

A package's crate is one of two kinds, and neither is linked into the
editor's Rust archive:

- a package **library's** crate (echo's, acp's) is a library of its own,
  loaded by the editor, which depends on `editor-package` alone and on
  nothing else of the editor's;
- a package's **grammar-source** crate (`languages-grammar-sources`) is no
  library: a build-time crate whose binary the set's build runs, which
  reaches `editor-grammar-build` alone of the editor's crates, as a
  build-dependency.

The root `deny.toml` refuses every edge of a package's crate to a crate of
the editor's that has an entry (`editor-service`'s wrappers name no
package crate), but cannot hold the edges to `editor-ffi` or to another
package's crate (its header says why). So `deny` runs cargo-deny's bans
again over each such crate's graph alone, echo's (`--manifest-path
tests/packages/echo/rust/Cargo.toml`, with
`tests/packages/echo/rust/deny.toml`), acp's (`--manifest-path
packages/acp/rust/Cargo.toml`, with `packages/acp/rust/deny.toml`) and
`languages`' (`--manifest-path packages/languages/rust/Cargo.toml`, with
`packages/languages/rust/deny.toml`), each config's `allow` list naming
every crate that graph may hold and refusing the rest. acp's lists the Agent Client Protocol's SDK and its tree, so a
bump of the SDK that changes the tree changes that list in the same
commit. `ffi-test` runs cargo-deny's bans, offline, over the crate the
core's build generates for its archive (`target/editor-rust/core/`,
written by `rustlib` in `mise run lean`), with the `deny.toml` the build
writes beside it (`rustDenyConfig` in `lean/lakefile.lean`): `editor-ffi`'s
one parent there is the generated crate, and `editor-release-std` is not in
the archive. Each passes by cargo-deny's exit status.

## The structure check

`mise run lean-deny` checks the structure rules of
`.agents/rules/structure.md` with lean-deny, a checker of import rules over
Lake's resolved module graph, as cargo-deny's bans check the Rust crates.

- **lean-deny is required by a package of its own, its host**
  (`tools/lean-deny/lakefile.toml`), as lean-fmt is ("Formatting"): the
  core and the default set fetch no git repository
  ([packages.md](../design/packages.md), "Manifests: a set's build fetches
  nothing"). Its clone and build stay under `lean/.lake/packages` (the
  host's `packagesDir`), and its `lean-toolchain` links to the pin, so it
  is built with this repository's Lean, and the Lake inside it elaborates
  `lean/lakefile.lean` as this repository's Lake does.
- **Two policies, one per workspace.** `packages/lean-deny.toml`, over
  `packages/` (the default set, which requires the core), holds Core
  imports, Host imports, What a package may import, Three layers,
  Leave-out, Module map (it reads `docs/design/packages.md`) and Lint
  plugins. `lean/lean-deny.core.toml`, over `lean/`, holds the core
  imports rules that the core alone answers. The task runs `lake -d
  ../tools/lean-deny exe lean-deny check --workspace … --config …` in
  `lean/` once for each.
- **It runs after `lean`.** The default-set policy reads the two roots the
  package-set build generates (`packages/.lake/build/root/EditorSetRoot.lean`
  and `EditorSetFixtures.lean`) as `[[root]]` tables, and lean-deny never
  runs Lake to write them, so the task depends on `lean`.
- **It passes by exit status**: 0 when every rule holds, 1 on a violation,
  2 on a bad policy or workspace, a selector that matches nothing, or an
  entry that has no effect.
- **Bumping the pin**: lean-deny has no release tag yet, so the host pins
  a commit. Change `rev` in `tools/lean-deny/lakefile.toml` and run `lake
  -d ../tools/lean-deny update --keep-toolchain` in `lean/`.

## The wait lints

Every time bound in a test is a value that says which kind it is, and a
wait takes only that type (`docs/design/concurrency.md`, "What a test may
still wait on time for"; [`inferred-waits.md`](inferred-waits.md)). What
a type cannot say is held by lints, part of the build or of `mise run
lint`:

- **Lean** (`lean/Lint/`, loaded as a plugin by every library of the core
  and of each package in this repository, so part of every `lake build`):
  `linter.rawClock` refuses a raw sleep or clock read outside
  `Editor.Bound`; `linter.inferredWait` a count, idle or first-after wait
  outside its subject modules; and `linter.realHost` a real host or
  service outside the wiring set's modules
  ([`real-thread-checks.md`](real-thread-checks.md)). Their rules are
  `LintTest`'s checks, and the `#guard_msgs` fixtures under
  `ModelTest/Lint/`, `ConfigTest/Lint/`, `ContractTest/Lint/`,
  `FfiTest/Lint/` and greeting's `GreetingTest/Lint/` hold the errors.
  That every target loads the plugin is a reviewer rule
  (`.agents/rules/structure.md`, "Lint plugins").
- **Rust** (`mise run lint`): the root `clippy.toml` bans the raw timed
  primitives, the readout waits and the outside world a core reaches only
  through its ports; `editor-wait`'s types take their place. An opt-out is
  an `#[expect]` with a reason at its site (`.agents/rules/structure.md`,
  "Clippy's bans"), and clippy over `tests/wait-lints/` holds each wait
  ban to refusing its call.

## The pre-commit hook

```sh
hk run pre-commit
```

The pre-commit hook and `hk check` (`hk.pkl`) have one step, `mise_ci`,
which runs `mise run ci` when any staged path matches its glob, and passes
or fails by its exit status. The glob is every file the gate reads; a
commit that stages only other files (the rest of `docs/`, `README.md`,
`.agents/`, `infra/`) runs no step. Faster selection from the build graphs,
by a tool, is rdm task `build-graph-test-selection-tool`. The step runs
`mise run ci` with `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE` unset:
git exports them to a hook, and without this the tests' git setups and
Lake's own git calls would act on the real repository and not the
directory each was given.

## Formatting

```sh
mise run lean-format   # Lean, with lean-fmt
mise run c-format      # C, with clang-format (.clang-format)
cargo fmt --all        # Rust
```

`mise run c-format` and its check, `mise run c-fmt`, look at tracked files
only, so `git add` a new C file before running them. They leave `vendor/`
out: vendored C is upstream's generated code (`vendor/README.md`). They
leave out the fixture grammar's `crates/editor-syntax-fixture-ini/grammar/src/`
too, the parser the tree-sitter CLI generated (the fixture's `README.md`);
the fixture's own `grammar/exports.c` is checked, and so is the
grammar-source fixture's `crates/editor-grammar-build-fixture/broken/src/parser.c`,
one `#error` line of ours. And they leave out the
package runtime's C header, `crates/editor-package-runtime/include/`,
which cbindgen generates and a test holds to it
(`editor-package-runtime-header`).

`mise run lean-format` and its check, `mise run lean-fmt`, run lean-fmt
over the core and then over each package of the fixture set
(`tools/package-set.sh format`, `fmt`), its workers sized to the machine's
memory (`tools/lean-fmt-workers.sh`).

- **lean-fmt is required by a package of its own, its host**
  (`tools/lean-fmt/lakefile.toml`), not by the core: a package set that
  requires the core would fetch every git dependency of the core
  ([packages.md](../design/packages.md), "Manifests: a set's build fetches
  nothing"). The tasks run it as `lake -d ../tools/lean-fmt exe lean-fmt …
  --root <package>` in `lean/`, `.` for the core.
- **The clone stays under `lean/.lake/packages`** (the host's
  `packagesDir`). Its pin is the host's `lake-manifest.json`; to bump it,
  change `rev` in the host's lakefile with `lean/lean-toolchain` and run
  `lake -d ../tools/lean-fmt update --keep-toolchain` in `lean/`.
- **It writes a cache in the root it is given**, `.lean-fmt-cache`, which
  git ignores, and it refuses a root with no `lean-toolchain`, which is one
  reason every package holds a link to the pin.
- **A package's headless fixtures are excluded** by a `lean-fmt.toml` in
  the package (`exclude = ["tests/**"]`): a config file is a module of a
  config directory, another Lake package.

## On demand

What the gate does not run, and when to run it, is in
[`on-demand-checks.md`](on-demand-checks.md).
