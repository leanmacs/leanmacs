# The wiring set: checks that run a real loop thread or a real service

Most host checks run on a host stepped on the check's own thread
(`Headless.withStepped`, `lean/Editor/Headless/Stepped.lean`) over the
stage's fakes, which answer only on the check's step
([concurrency.md](../design/concurrency.md), "Stepped hosts in tests" and
"Recording fakes for the host's background collaborators"). The checks that
still run a real editor loop thread or a real background service are the
wiring set: each lives in a module that declares itself one, and
`lake build` refuses one anywhere else.

## The rule

A check runs a real editor loop thread, or a real background service (the
completion pump, the library's timer, file, process, watch, diff, grep or
syntax service, or the session journal over them), only in a module of the
wiring set. Such a check asserts the wiring alone: that the real adapter is
reached and answers. Every ordering property it touches is pinned by a
theorem (`lean/Editor/Job/Protocol/Theorems.lean`) or by a forced test on a
fake or the stepped host, cited beside it in the module's doc
(`AGENTS.md`, "Deterministic concurrency in tests").

## The marks and the declaration

Both are plain data, in the editor's own modules (`lean/Editor/RealHost.lean`),
read by name, as the inferred waits' marks are
([inferred-waits.md](inferred-waits.md)):

- **The mark.** An entry point that starts a real host or service has a
  declaration `<constant>.realHost : RealHost` before it, `.loop` (a real
  editor loop thread, which may reach real services too) or `.service` (a
  real background service and no loop thread). The production entry points
  are marked by hand (`Headless.withHost`, `withHostEnding`, `Hosting.real`,
  `run`, `runFrom`, `runAndDispose`, `main`, `shipped`; `Window.host`;
  `Main.run`; `Job.realTimers` and the other real services, `Job.pump`;
  `Headless.Journal.real`; `RealSyntaxTree.new`), and so are the test kits'
  real helpers (`withRealHost`, `onRealStage`, `Stage.overFiles`,
  `Services.start`, `withRealSyntaxHost`, ...).
- **The declaration.** A module of the wiring set declares
  `def wiringSet.<module> : Editor.WiringSet`: `.wiring "<adapter>" "<why>"`
  for wiring checks, `.contract "<port>"` for a port's contract against its
  real adapter (services, never a loop), `.edge "<why>"` for an
  executable's root, whose `main` alone starts services or runs scenarios.
  The declaration is under the root namespace `wiringSet`, so it makes no
  namespace of the module's own name.

`linter.realHost` (`lean/Lint/RealHost.lean`), loaded with the wait linters
as the build's plugin, reads the info trees of each command: a reference to
a marked constant in a test module (one whose root ends in `Test`, or the
core's kits under `Editor.Test`) is refused unless the module declares
`.wiring`, or `.contract` for a service, or `.edge` inside `main`, or the
reference is inside a declaration that has a mark itself. A private wrapper
launders nothing, and a public helper of a wiring module that hands a mark
on must be marked, `main` or a check. Its fixtures are
`ConfigTest/Lint/RealHost.lean`, the greeting package's
`GreetingTest/Linked/Lint/RealHost.lean` and model-test's `ModelTest/Lint/RealHost.lean`
and `ModelTest/Lint/RealHost/`.

## Where a module of the wiring set goes

1. **The real adapter has a module of its own:** its wiring checks go in the
   test module that mirrors it, as AGENTS.md's mirror rule says.
2. **A mirror module whose every remaining check is a wiring check**
   declares itself in place.
3. **The real adapter has no module of its own** (the real loop lives in
   `Editor/Headless.lean` beside everything the stepped checks test, and a
   package's checks run the core's adapters through its commands): the
   wiring checks go beside the mirror of the module they test, in
   `<mirror>/Real.lean`, or `<mirror>/Real/<Subject>.lean` when the subjects
   are several. The mirror itself keeps the stepped checks. The wait
   linter counts such a module as the mirror only when it declares
   `.wiring` (`Lint.wiresBeside`, over the declaration `declaredHere?`
   reads, `lean/Lint/Marks.lean`, as this linter does): a module of that
   name that declares nothing, a `.contract` or an `.edge` is no mirror, so
   its name alone grants no inferred wait.

## The wiring set, by module and reason

| Module | Declares | The real adapter, and why |
|---|---|---|
| `lean/ConfigTest/Editor/Headless/Real/Bracket.lean` | `.wiring` | The editor loop thread and its join (`Headless.withHost`, `withHostEnding`): the thread and its join are the subject, and a stepped host has no thread to join. |
| `lean/ConfigTest/Editor/Headless/Real/Waits.lean` | `.wiring` | The driver's waits across the loop thread: the idle signal read from another thread and an unanswering editor thread exist only on a real one; and the parity of a stepped host's scenes with a real one's. |
| `lean/ConfigTest/Editor/Headless/Real/Runner.lean` | `.wiring` | The headless CLI's runner over a real loop (`Headless.run`, `runAndDispose`, `Hosting.real`): its logic is pinned stepped, its real hosting and dispose after the join are what the CLI runs. |
| `lean/ConfigTest/Editor/Test/Linked/Host/Real.lean` | `.wiring` | The linked kit's real-host brackets (`hostingReal`, `onRealStage`) over the library's editor queue: the queue is shared by every real host of the process, and only a real loop thread pulls it; the bracket itself is pinned on plain bodies in the mirror (`realBracketChecks`). |
| `lean/ConfigTest/Editor/Headless/Queue/Real.lean` | `.wiring` | The library's editor queue and its interrupt flag: a stepped host never pulls it. |
| `lean/ConfigTest/Editor/SyntaxTree/Real.lean` | `.wiring` | The library's syntax service, whose parses come back over the library's queue; and the script's `highlights` over a real host (`Hosting.real`), whose subject is the library's real parse. |
| `lean/ConfigTest/Editor/Indent.lean` | `.wiring` | The shipped Rust `indents` query over the real syntax service: the syntax model holds JSON alone. |
| `lean/ConfigTest/Editor/Window/Real.lean` | `.wiring` | The window mode's start-up wait on a real host: its edge. |
| `lean/ConfigTest/Editor/Job/Real.lean` | `.wiring` | The library's diff and grep services, each end to end, reached by a host's job. |
| `lean/FfiTest/Editor/Window/Real.lean` | `.wiring` | `Editor.Window.host` on the scripted platform: the window mode's wiring, its restart's exec and real timers. |
| `packages/evil/EvilTest/Linked/Evil/Operators.lean`, `.../Evil/TreeObjects.lean` | `.wiring` | The shipped Rust `indents` and `textObjects` queries through the Vim scheme's keys, which the syntax model does not hold. |
| `packages/files/FilesTest/Linked/Files/Real.lean` | `.wiring` | The library's file, watch and syntax services through the files package's commands, each end to end. |
| `tests/grammar-set/ini-grammar/IniGrammarTest/Linked/IniGrammar/Real.lean` | `.wiring` | The library's grammar, file and syntax services and its display: a package's grammar file reaches the real loader and the highlighter only through them, and what the grammar set's build staged is read through the record beside the set's editor. |
| `packages/languages/LanguagesTest/Linked/Languages/Grammars/Real.lean` | `.wiring` | The library's grammar, file and syntax services and its display: the grammars the set's build compiled from source reach the real loader and the highlighter only through them, where every grammar registers and its queries compile (the kit's `declaredRegistered`), and what the default set's build staged is read through the record beside its editor (the kit's `stagedGrammarsDirectory`). |
| `packages/languages/LanguagesTest/Linked/Languages/Grammars/Real/SourceSet.lean` | `.wiring` | The toolchain's `lake`, and `cargo` through the set's build, run through the real process port on a set in a temporary directory of its own whose package's grammar source does not compile (`crates/editor-grammar-build-fixture`): only a real build shows that the set's build fails naming the package and the grammar; no fake builds a set. It writes outside its directory only what the gate's set builds write in place: the fixture crate's build in the root's `target/`. Its waits are each run's completion, under a hang guard. |
| `packages/compile/CompileTest/Linked/Compile/Real.lean` | `.wiring` | The library's process service through the compile mode: a child's streamed lines and its exit status. |
| `packages/login-shell/LoginShellTest/Linked/LoginShell/Real.lean` | `.wiring` | The library's process service under a child's layered environment: a real login shell's variables (a fixture shell) reaching a real directory source's lookup (a fixture standing in for mise), and a real child started over both; no fake runs a shell or a child. |
| `tests/packages/echo/EchoTest/Linked/Echo/Real/Attach.lean` | `.wiring` | The library's process service, taken over by echo's library through the package runtime: the subject is a child the real process port opened, and no fake opens a child the crate can take. |
| `tests/packages/echo/EchoTest/Linked/Echo/Real/Probe.lean` | `.wiring` | The fixture set's editor, run with `--probe` through the real process port: only a real executable runs its module initialisers, echo's load of its library among them, and no fake starts one. |
| `tests/packages/echo/EchoTest/Linked/Echo/Real/UserSet.lean` | `.wiring` | The toolchain's `lake` and the editor it builds, run through the real process port on a user's set in a temporary directory of its own, with no `cargo` on the child's `PATH`: only a real build shows which tools a set's build runs, and only a real executable loads a staged library; no fake builds a set or starts an editor. It writes outside its directory only what the core's and the default set's builds would write in place, which `mise run lean` built just before. |
| `packages/acp/AcpTest/Linked/Acp/Real/Session.lean` | `.wiring` | acp's library on a real child through the process service, reached only through the glue's table: only a real child exercises the take-over, the SDK's threads and the completion queue together. Its waits are on each job's outcome, the session job's posts and the runner's flushes; the orders it relies on are proved on agents-api's protocol model and forced on the stepped host over agents-api's fake. |
| `packages/acp/AcpTest/Linked/Acp/Real/InstalledSet.lean` | `.wiring` | The toolchain's `lake` and the editor it builds, run through the real process port on a config laid out as `install` leaves it (acp's library already built in its `lib/`, the config's lakefile made by the editor's generator and `:package-install`'s core-last edit), in a temporary directory of its own, with no `cargo` on the child's `PATH`: only a real build shows which tools a set's build runs, and only a real executable loads acp's staged library; no fake builds a set or starts an editor. It writes outside its directory only what the core's, the default set's and `agents-api`'s builds would write in place, which `mise run lean` built just before. Its waits are each run's completion, under a hang guard. |
| `packages/agents-api/AgentsApiTest/Linked/AgentsApi/Real/PublishedSet.lean` | `.wiring` | The toolchain's `lake`, and `git`, run through the real process port on a user's set whose package requires `agents-api` by git from a local repository published at a nightly tag (`Editor.Test.Linked.publishRepository`), in a temporary directory of its own, with no `cargo` on the child's `PATH` and no system or global git config: only a real lake resolve shows which require of a name wins and what is cloned; no fake resolves a set. It writes outside its directory only what the core's, the default set's and `agents-api`'s own builds would write in place, which `mise run lean` built just before. Its waits are each run's completion, under a hang guard. |
| `packages/lsp/LspTest/Linked/Lsp/Real/LakeServe.lean` | `.wiring` | lsp's library on the real `lake serve` the toolchain ships, through the process service, on a copy of the fixture Lake project in a temporary directory of its own: only the real server shows that the crate's exchange, notices and reading of `lake serve`'s diagnostics, `$/lean/fileProgress`, hovers, completions, their resolves and the documentation float agree with the server the toolchain ships, that `K`'s hover, run by a host stepped on the check's thread whose jobs run on the real services, floats the real server's answer, and that completion at point after `Array.fo` on such a host lists `foldl` with a kind and, once it is chosen, gives it the documentation the server's resolve answers and shows that documentation in a float beside the list. Its waits are on the session job's outcome, the runner's flushes and the posts to the host's queue; what the crate makes of each message is pinned by its replay fixtures, the hover's and the completion's orders (the stale rule, the two steps of delivery, the resolve asked once) on the stepped host over lsp-api's fake, the withdrawals by lsp-api's protocol model. |
| `packages/lsp/LspTest/Linked/Lsp/Real/InstalledSet.lean` | `.wiring` | The toolchain's `lake` and the editor it builds, run through the real process port on a config laid out as `install` leaves it for lsp's part (lsp's library already built in its `lib/`, the config's lakefile made by the editor's generator and `:package-install`'s core-last edit with `lsp-api` and `lsp`), in a temporary directory of its own, with no `cargo` on the child's `PATH`: only a real build shows which tools a set's build runs, and only a real executable loads lsp's staged library; no fake builds a set or starts an editor. It writes outside its directory only what the core's, the default set's, `lsp-api`'s and `buffers-api`'s builds would write in place, which `mise run lean` built just before. Its waits are each run's completion, under a hang guard. |
| `packages/version-control/VersionControlTest/Linked/VersionControl/Git.lean`, `packages/workspace/WorkspaceTest/Linked/Workspace/Contract.lean`, `.../Workspace/Lister.lean`, `tests/packages/echo/EchoTest/Linked/Echo/Real.lean`, `packages/acp/AcpTest/Linked/Acp/Real/Contract.lean` (agents-api's service on the acp crate), `packages/lsp/LspTest/Linked/Lsp/Real/Contract.lean` (lsp-api's service on the lsp crate, over a scripted server), `packages/mise/MiseTest/Linked/Mise/Contract.lean` (environment-api's directory-source contract against mise-shaped fixtures), `packages/login-shell/LoginShellTest/Linked/LoginShell/Contract.lean` (environment-api's base contract against a fixture login shell) | `.contract` | A port's contract against its real adapter, which the module's root hands it. |
| The roots `lean/ConfigTest.lean`, `lean/FfiTest.lean` and the linked roots of compile, version-control, workspace, files, echo, acp, agents-api, lsp, mise, login-shell, languages and the test package `ini-grammar` (`tests/grammar-set/ini-grammar/IniGrammarTest/Linked.lean`) | `.edge` | Their `main` starts the process's services and pump, or runs the benches or scenarios, and hands them to the modules above. |

The modules a root hands real services by value (`services.jobs`) are
declared `.wiring` or `.contract`, so the value's flow is visible at both
ends: the linter confines construction and reference, not values.

## Outside the rule

- `contract-test` (`lean/ContractTest/`): every module under `ContractTest`
  is a contract root, which may reach a real service and never a real loop.
- The `.contract` modules above, for the same reason.
- The Rust crates' tests, which exercise the real adapters by design.
- FfiTest's binding checks, which reach the raw `Editor.Ffi` bindings, the
  adapters' own surface, and start no loop or service through a mark.

The headless fixtures run stepped, on the fakes (`fixture-test`;
[headless-mode.md](headless-mode.md), "How the gate runs a fixture"), so
none of them is in the set.

## How the set runs

The gate runs each item of this set once, and the stress loop
(`tools/stress.sh`; [on-demand-checks.md](on-demand-checks.md), "The
stress loop, on demand") runs it each round, both read from code, never
from a list kept here. Every run passes or fails by its exit status;
nothing prints a line for something else to count.

- **A root's check set.** Each test root's checks are a check set,
  `List (Editor.CheckGroup κ α)` (`lean/Editor/RealHost.lean`), Lean-free
  data: the lists of each module of the wiring set sit in
  `.wired "<module>" wiringSet.<module>` groups, every other list in a
  `.plain` group. A module may have several groups where its lists sit
  between other modules' (FilesTest's `Files/Real.lean`): a normal run
  (`CheckGroup.all`) keeps the order the checks always ran in, and
  `CheckGroup.wiring` merges a module's groups into one entry. config-test,
  ffi-test and every linked test with such a module take a wiring mode
  that runs those groups alone (`config-test … --wiring`, `ffi-test
  wiring`, `<P>Test-Linked … --wiring`, through `tools/package-set.sh
  --wiring run`, which runs every linked test with `--wiring`) and answer
  `wiring-modules`, which a reviewer reads. The test package
  `ini-grammar`'s linked test takes `--wiring` too, but no package step
  reaches its set (`tests/grammar-set/`), so the stress loop's
  `tools/package-set.sh --wiring run` does not run it; the gate's
  `ffi-test` runs it once (rdm task `grammar-set-outside-stress-loop`).
  Every root reads its mode with a shared reader of
  `CheckGroup.Mode` and selects its checks by it with `CheckGroup.select`,
  so the roots cannot drift apart: a linked root with
  `CheckGroup.Mode.ofArguments?`, config-test with `CheckGroup.Mode.read?`
  and its own reader of the `--timings <file>` after the mode, and
  ffi-test, whose runs are subcommands, with
  `CheckGroup.Mode.ofSubcommand?`, which maps `wiring` to the wiring mode.
  A linked test with no such module has a check set of plain groups and
  reads its mode the same way; its wiring run selects no check and passes
  with status 0, building no host (`CheckGroup.running`, pinned by
  `ModelTest.checkGroupChecks`): an empty wiring selection is a subset of
  the root's checks, not a failed root. contract-test is of the set whole.
- **`linter.wiringSet`** (`lean/Lint/Wiring.lean`, in the build's plugin,
  imported by no module) holds the check sets true and complete: (t) a
  group's tag is its module's declaration, and a wiring module's list sits
  only in a group of its own module; (a) every check of a wiring module the
  root imports is reached from its wired groups; (u) no check twice; (b) a
  module of the set declares no IO list producer (`IO (List String)` and
  the like) unless it is marked; and, for a root that links the library,
  (c) its `main` reaches a wiring module only through a check set or a
  table of scenarios (`List Editor.Scenario`) and (d) selects its checks
  by the shared wiring mode: it reaches a check set, `CheckGroup.select`
  and one of the shared readers above. Naming the wiring groups
  (`CheckGroup.wiring`) is not a wiring mode, nor is reading `--wiring`
  itself and selecting by the mode it maps it to; greeting's fixtures show
  both refused, and a `main` that reads the mode but never selects by it.
  model-test's `.wiring` modules are the linters' fixtures and link no
  library, so (c) and (d) do not hold it. Its fixtures are
  `ModelTest/Lint/Wiring.lean`, the modules under `ModelTest/Lint/Wiring/`
  and greeting's `GreetingTest/Linked/Lint/Wiring.lean`; its rules'
  functions are `LintTest.lintWiringChecks`.
- **The scenarios.** FfiTest's window scenarios are a table,
  `FfiTest.windowScenarios : List Editor.Scenario`, in their `.wiring`
  module: `main` dispatches each subcommand through it, and
  `ffi-test wiring-scenarios` lists it.
- **The scenarios' runs.** `mise.toml`'s `window-scenarios` task, a gate
  step of its own, has one line for each entry of
  `FfiTest.windowScenarios`, each passing or failing by its status. Each
  scenario copies the file or config directory it may write into a
  temporary directory of its own. That every entry has its line is a
  reviewer rule (`.agents/rules/structure.md`, "The wiring set's runs"),
  which `ffi-test wiring-scenarios` lists for.
- **Once in the gate, by structure.** `mise run ffi-test` runs each root
  once (ffi-test, contract-test and config-test, each a step) and the
  linked tests once through the fixture set: `package-set.sh run ../tests/packages` runs every linked
  test, since the fixture set requires the default set and Lake names
  every default package for it too, and the default set's run is
  `package-set.sh --no-linked run ../packages`, which runs its headless
  fixtures on the shipped set's harness and no linked test.
  `mise run window-scenarios` runs each scenario once. An item no runner
  reaches is a gap reviewers hold, not a gate step. Nothing in `ci` runs a
  real root's wiring mode or calls `stress.sh`.
- **Each round of stress.** The loop's default suites are the wiring
  modes (`linked-wiring` over the fixture set alone), contract-test and
  the window scenarios; each run passes when it exits 0.

### Adding a check to the wiring set

1. **A Lean check in a module that declares `wiringSet.<M>`.** Put its
   list in a `.wired "<M>" wiringSet.<M>` group of the root's check set.
   `linter.wiringSet` refuses the build until the check is reached from
   one. The root then runs it in its normal run, the gate's, and in its
   wiring mode, stress's, with nothing else to update.
2. **A new linked test.** Give it a check set, read its mode with
   `CheckGroup.Mode.ofArguments?`, run it through `CheckGroup.running`,
   select with `CheckGroup.select` (rule (d), for one with such a module)
   and answer `wiring-modules`. `package-set.sh run` finds it through
   Lake.
3. **A window scenario.** Add an entry to `FfiTest.windowScenarios` and a
   line to `mise.toml`'s `window-scenarios` task.

## config-test's wall time

Measured with the method of the phase's plan: an idle machine (an 18-core
Mac, no `yes` processes, nothing else from mise running), `lake build`
done first so no build is timed, and from `lean/` five sequential runs of
`/usr/bin/time -p .lake/build/bin/config-test "$(lean --print-prefix)"
.lake/build/lib/lean ../tests/syntax ../config/default`.

| | Commit | Checks | Runs, `real` s | Median |
|---|---|---|---|---|
| Before, 2026-11-21 04:38 | `9439623d` | 326 | 13.34, 13.42, 13.35, 13.54, 13.49 | 13.42 |
| After, 2026-11-21 07:07 | `1a8ed1dc` | 340 | 14.79, 14.61, 14.66, 14.46, 14.42 | 14.61 |

The two sets were taken hours apart, and the second while another
checkout's gate had just loaded the machine (its 5-minute load average
was 8, against 2.5 for the first). So both binaries were also run
interleaved, before then after, five times each, minutes apart, the
1-minute load between 2.7 and 3.6:

| | Commit | Checks | Runs, `real` s | Median |
|---|---|---|---|---|
| Before | `9439623d` | 326 | 13.80, 13.55, 13.73, 13.80, 13.57 | 13.73 |
| After | `1a8ed1dc` | 340 | 13.53, 13.46, 13.74, 13.88, 13.45 | 13.53 |

Interleaved, the after median is below the before median and below the
largest before run: config-test's wall time did not grow, with 14 checks
more. Per check, timed in a run of each, the checks summed to 13.27 s
before and 13.18 s after; the 142 moved checks to 4.53 s before and 4.46 s
after. Most of a check's time is the real elaborator's, which the stepped
hosts keep.
