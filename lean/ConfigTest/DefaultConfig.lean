import ConfigTest.Check
import ConfigTest.Support.Configs
import ConfigTest.Support.Shipped
import Editor.Config.Directory
import Editor.Config.Packages
import Editor.Config.Registry
import Editor.Config.Reload
import Editor.Headless
import Editor.InputScheme.Test
import Editor.Test.Linked.Host
import Editor.Test.Linked.Lines

/-!
# Config tests: the default config

The tests of the default config `mise run install` ships (`config/default`):
`defaultConfigChecks`, through a host of the test scheme and on the
registry a host starts with: its bindings are written under `<leader>`, so
they are read through the scheme's leader (`InputScheme.leaders`), whatever
scheme that is. That the Vim scheme's leader is `SPC` is evil's
(`EvilTest.vimDefaultChecks`), and what the default editor runs for its
keys under it the headless fixture `tests/headless/default-config`'s. The default config is config, not a Lean module,
so this module mirrors none; it sits beside the mirrored ones under
`ConfigTest/`. The root module `ConfigTest` runs them; its module doc says what
each shows.
-/

namespace ConfigTest

open Editor
open Editor.Test.Linked

/-- The registrations of the default config (`config/default`, the
directory `context.defaultConfig` names), built as a reload builds them
(`Config.build`), under the test scheme, with the real
elaborator. Throws with the diagnostics when the build is rejected, so a
check that fails says why. -/
def defaultBuilt (context : Context) : IO Config.Registrations := do
  let outcome ←
    Config.build TestScheme.scheme context.elaborator
        (Config.Directory.source context.defaultConfig) Config.PackageFiles.none none none #[]
  match outcome.built with
  | some built =>
    return built.registrations
  | none =>
    throw <|
        IO.userError
          s!"the default config was rejected: {outcome.diagnostics.toList.map (·.message)}"

/-- The registry a host of the executable starts with, the one the packages
of the core's Lake package and the kit's stand-ins make
(`Config.State.ofPackages` of `shippedPackages`), with the
default config's bindings, prefix names
and leaders installed for the owner `.config`, as a reload installs them
(`Config.Reload.install`). -/
def defaultRegistry (registrations : Config.Registrations) : IO Config.Registry := do
  let (state, _) : Config.State Config.Elaborate.Base Config.Elaborate.Handle × Array String :=
    Config.State.ofPackages shippedPackages
  let registry :=
    (state.registry.replaceBindings .config registrations.bindings).replacePrefixNames .config
      registrations.prefixNames
  return { registry with
      leader := registrations.leader, localLeader := registrations.localLeader }

/-- The commands the default config binds that no package of the core's
Lake package registers: the command prompt's, `execute-command`, and the
binding search's, `search-bindings`, which default packages register, and
the twelve of the files, the buffers, the workspace, project search and the
working sets, which the default packages of those features register, and
the themes' `load-theme`, which the default package `themes` registers. They
are written as text, as a reacher inside the core names a name another
package declares (`docs/design/extension-points.md`, "Reaches by name"):
the core cannot import a package. The interface packages of the features
declare them: `execute-command-api` and `binding-search-api` the first two,
`files-api` `open-file`, `save-buffer` and `reload-buffer`, `buffers-api`
`switch-buffer`, `list-buffers` and `close-buffer`, `project-api`
`find-file-in-workspace`, `find-file-in-project` (bound to `<leader> p w`),
`project-buffer-switch` (bound to `<leader> p b`) and `project-switch`
(bound to `<leader> p p`), `project-search-api`
`project-search` and `project-search-symbol`, `working-set-api`
`working-set-add` and `working-set-open`, `themes-api` `load-theme`
(bound to `<leader> h t`), and `tab-commands-api` the tab commands the
config binds under `<leader> TAB`: `tab-switch`, `tab-new`, `tab-close`,
`tab-rename`, `tab-next`, `tab-previous` and `tab-select-1` to
`tab-select-9`, and `window-commands-api` the thirty-three window commands
the config binds under `<leader> w`, and the default package `compile`'s
run panel commands, `run`, `run-command` and `kill-run`, bound under
`<leader> r` (`packages/compile/Compile/Run.lean`; that `<leader> r r`
reruns into the docked panel is `CompileTest.runHostChecks`'), and the
default package `version-control`'s nine bound under `<leader> g`,
`vc-status`, `vc-commit`, `vc-log`, `vc-blame`, `vc-worktrees`,
`vc-stage-hunk`, `vc-unstage-hunk`, `vc-review` and `vc-review-since`
(`packages/version-control/VersionControl/Compiled.lean`). That the default editor runs the first sixteen
for their keys under the Vim scheme's leader (`SPC :`, `SPC ?`, `SPC f f`,
`SPC p f`, `SPC SPC`, `SPC p p`, `SPC p w`, `SPC p b`, `SPC s p`, `SPC /`, `SPC *`, `SPC k a`,
`SPC k o`) is the headless fixture
`tests/headless/default-config`'s. -/
def defaultPackageCommands : Array String :=
  #["execute-command", "search-bindings", "open-file", "save-buffer", "reload-buffer",
    "switch-buffer", "list-buffers", "close-buffer", "find-file-in-workspace",
    "find-file-in-project", "project-buffer-switch", "project-switch", "project-search",
    "project-search-symbol", "working-set-add", "working-set-open", "load-theme", "tab-switch",
    "tab-new", "tab-close", "tab-rename", "tab-next", "tab-previous", "tab-select-1",
    "tab-select-2", "tab-select-3", "tab-select-4", "tab-select-5", "tab-select-6", "tab-select-7",
    "tab-select-8", "tab-select-9", "window-split", "window-split-vertically", "window-new",
    "window-close", "window-quit", "window-only", "window-focus-left", "window-focus-down",
    "window-focus-up", "window-focus-right", "window-focus-next", "window-focus-previous",
    "window-focus-top", "window-focus-bottom", "window-focus-last", "window-exchange",
    "window-rotate", "window-rotate-back", "window-balance", "window-taller", "window-shorter",
    "window-wider", "window-narrower", "window-zoom", "window-promote", "window-demote",
    "window-main-more", "window-main-fewer", "window-edge-left", "window-edge-bottom",
    "window-edge-top", "window-edge-right", "window-float", "run", "run-command", "kill-run",
    "vc-status", "vc-commit", "vc-log", "vc-blame", "vc-worktrees", "vc-stage-hunk",
    "vc-unstage-hunk", "vc-review", "vc-review-since"]

/-- The commands of opt-in packages (not in the default set) the default
config binds, by name: the package `lsp`'s `diagnostic-show`, bound to
`<leader> c d` (`packages/lsp/Lsp/Diagnostics/Shown.lean`), and its
`diagnostics-list`, bound to `<leader> c x`
(`packages/lsp/Lsp/Diagnostics/Listed.lean`). An editor without `lsp` says
`diagnostic-show: no such command` for the key, as for any name nobody
registered. -/
def optInPackageCommands : Array String :=
  #["diagnostic-show", "diagnostics-list"]

/-- The checks of the default config `mise run install` ships
(`config/default`), read from the directory the fourth argument names: it
loads with no reload error, each binding names a registered command or one of
`defaultPackageCommands` or `optInPackageCommands`, and each prefix it binds
under the leader is named.
What its keys into the default packages do is the headless fixture
`tests/headless/default-config`'s. -/
def defaultConfigChecks (context : Context) : List Check :=
  [{  name :=
        "the default config: a reload installs it, its leader map and its layout with a bottom edge, with no diagnostic"
      run := do
        let files ← configFiles context.defaultConfig
        withTestHost context files fun session => do
            session.ask [.reload]
            let output ← session.output.get
            let installed := output.any (·.startsWith "reload 1: installed")
            let clean := !output.any (·.startsWith "diagnostic:")
            return installed && clean },
    { name :=
        "the default config: every binding names a command registered compiled, by the config, or one of the default packages' commands it binds, by name (defaultPackageCommands); <leader> f f is bound to open-file, <leader> : to execute-command, described Execute command, and <leader> ? to search-bindings, described Search bindings, <leader> p f and <leader> SPC to find-file-in-workspace, described Find file in workspace, <leader> p p to project-switch, described Switch project, <leader> p w to find-file-in-project, described Switch workspace, <leader> p b to project-buffer-switch, described Switch project buffer, <leader> s p and <leader> / to project-search, described Search workspace, <leader> * to project-search-symbol, described Search symbol in workspace, <leader> k a to working-set-add, described Add to working set, <leader> k o and <leader> RET to working-set-open, described Open working set, <leader> r r, <leader> r c and <leader> r k to run, run-command and kill-run, described Run, Run command and Kill run, and <leader> c d and <leader> c x to the opt-in diagnostic-show and diagnostics-list (optInPackageCommands), described Show diagnostic and List diagnostics, and <leader> g g, c, l, B, w, s, u, r and R to vc-status, vc-commit, vc-log, vc-blame, vc-worktrees, vc-stage-hunk, vc-unstage-hunk, vc-review and vc-review-since"
      run := do
        let registrations ← defaultBuilt context
        let registry ← defaultRegistry registrations
        let unregistered :=
          registrations.bindings.filter fun binding =>
            (registry.find? binding.command).isNone &&
              !registrations.commands.any (·.name == binding.command) &&
              !defaultPackageCommands.contains binding.command &&
              !optInPackageCommands.contains binding.command
        unless unregistered.isEmpty do
          throw <| IO.userError s!"unregistered commands: {unregistered.toList.map (·.command)}"
        return !registrations.bindings.isEmpty &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> f f" &&
                  binding.command == "open-file") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> :" &&
                  binding.command == "execute-command" &&
                  binding.desc == some "Execute command") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> ?" &&
                  binding.command == "search-bindings" &&
                  binding.desc == some "Search bindings") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> p f" &&
                  binding.command == "find-file-in-workspace" &&
                  binding.desc == some "Find file in workspace") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> SPC" &&
                  binding.command == "find-file-in-workspace" &&
                  binding.desc == some "Find file in workspace") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> p p" &&
                  binding.command == "project-switch" &&
                  binding.desc == some "Switch project") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> p w" &&
                  binding.command == "find-file-in-project" &&
                  binding.desc == some "Switch workspace") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> p b" &&
                  binding.command == "project-buffer-switch" &&
                  binding.desc == some "Switch project buffer") &&
            ["<leader> s p", "<leader> /"].all
              (fun keys =>
                registrations.bindings.any fun binding =>
                  Key.strokeNotations binding.keys == keys && binding.command == "project-search" &&
                    binding.desc == some "Search workspace") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> *" &&
                  binding.command == "project-search-symbol" &&
                  binding.desc == some "Search symbol in workspace") &&
            registrations.bindings.any
              (fun binding =>
                Key.strokeNotations binding.keys == "<leader> k a" &&
                  binding.command == "working-set-add" &&
                  binding.desc == some "Add to working set") &&
            ["<leader> k o", "<leader> <Enter>"].all
              (fun keys =>
                registrations.bindings.any fun binding =>
                  Key.strokeNotations binding.keys == keys &&
                    binding.command == "working-set-open" &&
                    binding.desc == some "Open working set") &&
            [("<leader> r r", "run", "Run"), ("<leader> r c", "run-command", "Run command"),
                  ("<leader> r k", "kill-run", "Kill run"),
                  ("<leader> c d", "diagnostic-show", "Show diagnostic"),
                  ("<leader> c x", "diagnostics-list", "List diagnostics"),
                  ("<leader> g g", "vc-status", "Git status"),
                  ("<leader> g c", "vc-commit", "Commit"), ("<leader> g l", "vc-log", "Log"),
                  ("<leader> g B", "vc-blame", "Blame"),
                  ("<leader> g w", "vc-worktrees", "Worktrees"),
                  ("<leader> g s", "vc-stage-hunk", "Stage hunk"),
                  ("<leader> g u", "vc-unstage-hunk", "Unstage hunk"),
                  ("<leader> g r", "vc-review", "Review branch"),
                  ("<leader> g R", "vc-review-since", "Review since last review")].all
              fun (keys, command, desc) =>
              registrations.bindings.any fun binding =>
                Key.strokeNotations binding.keys == keys && binding.command == command &&
                  binding.desc == some desc },
    { name :=
        "the default config: every prefix it binds under the leader has a prefix name, and those prefixes are <leader> f, <leader> b, <leader> w, <leader> TAB, <leader> h, <leader> p, <leader> s, <leader> k, <leader> r, <leader> c and <leader> g, the last six named project, search, working set, run, code and git"
      run := do
        let registrations ← defaultBuilt context
        let registry ← defaultRegistry registrations
        let leaders := registry.leaders TestScheme.scheme
        let leader := leaders.leader.map Key.chord
        let mut prefixes : Array (List Key) := #[]
        for binding in registrations.bindings do
          let keys := (Key.expand leaders binding.keys).map Key.chord
          unless keys.take leader.length == leader do
            continue
          for n in [leader.length + 1:keys.length] do
            let begun := keys.take n
            unless prefixes.contains begun do
              prefixes := prefixes.push begun
        let unnamed :=
          prefixes.filter fun begun => (registry.prefixName? TestScheme.scheme begun).isNone
        unless unnamed.isEmpty do
          throw <| IO.userError s!"unnamed prefixes: {unnamed.toList.map Key.notations}"
        -- A prefix as config writes it, under the leader in force.
        let under (text : String) : List Key :=
          ((Key.parseStrokes text).toOption.map fun strokes =>
                (Key.expand leaders strokes).map Key.chord).getD
            []
        let expected :=
          ["<leader> f", "<leader> b", "<leader> w", "<leader> TAB", "<leader> h", "<leader> p",
                "<leader> s", "<leader> k", "<leader> r", "<leader> c", "<leader> g"].map
            under
        return prefixes.size == expected.length && expected.all prefixes.contains &&
            registry.prefixName? TestScheme.scheme (under "<leader> p") == some "project" &&
            registry.prefixName? TestScheme.scheme (under "<leader> s") == some "search" &&
            registry.prefixName? TestScheme.scheme (under "<leader> k") == some "working set" &&
            registry.prefixName? TestScheme.scheme (under "<leader> r") == some "run" &&
            registry.prefixName? TestScheme.scheme (under "<leader> c") == some "code" &&
            registry.prefixName? TestScheme.scheme (under "<leader> g") == some "git" }]

end ConfigTest
