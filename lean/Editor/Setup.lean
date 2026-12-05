import Editor.Command.Call
import Editor.Completion
import Editor.Completion.AtPoint
import Editor.Completion.Display
import Editor.Completion.Keys
import Editor.Completion.Later
import Editor.Completion.Style
import Editor.DisplayRules
import Editor.Ex.Line
import Editor.Face
import Editor.Job
import Editor.Key.Notation
import Editor.Language
import Editor.Language.Grammar
import Editor.Layout
import Editor.Menu
import Editor.Mode
import Editor.ModeLine
import Editor.Process.Environment
import Editor.Store
import Editor.TabBar
import Editor.Window

/-!
# `setup`: what config registers

Config defines commands and jobs, and one action, `setup`, that registers
them with the editor:

```lean
def greet : EditorM Unit := do
  let text ← createText "hello"
  append text ", world"

def count : Unit → JobM Nat := fun _ => do
  sleep 10
  return 42

def setup : SetupM Unit := do
  command "greet" greet
  bindKey "C-c g" "greet"
  job "count" count fun n => discard <| createText s!"counted {n}"
  defineMode { name := "greeting", roles := [(Role.activate, "greet")], locals := [("g", "greet")] }
```

A job is registered with the handler that makes the command its result is
taken to the editor with. `setup` starts nothing: it is a collected program,
and nothing of a config exists until it is installed. A job is not a
command, and is not counted as one.

A job may take arguments (`jobWith`): plain values (`Argument`,
`Editor/Invocation.lean`), given by whoever starts it. A command starts a
job by its name with arguments (`startJob`, `Editor/Api.lean`), since a
request of the editor's port holds plain data and cannot hold the job:

```lean
def setup : SetupM Unit := do
  jobWith "double"
      (fun arguments => do
        let [.nat n] := arguments | throw "double takes one number"
        return 2 * n)
      fun n => message s!"doubled to {n}"
  command "ask" (discard <| startJob "double" [.nat 21])
```

A job registered with `job` takes none, and is the same job whatever it is
started with.

A job whose finishing command is built from the arguments it was started
with is registered as its work (`workJob`): a function from the arguments
to a `Work` (`Editor/Job.lean`), the job with its handler. `job` and
`jobWith` cannot say it, since their handler is given the result alone. It
is how the file commands' load job hands its command the window it was
asked from.

A command may be given what it was called with (`commandWith`, named as
`jobWith` is beside `job`): the `Call` (`Editor/Command/Call.lean`), which
holds the window it acts on, the invocation's arguments and the keys that
yielded it. A command registered with `command` is told none of it. So a
command of config's can read a count, and can be the continuation of a
prompt, which receives the answer as its first argument (`prompt`,
`Editor/Api.lean`):

```lean
def setup : SetupM Unit := do
  commandWith "greet-named" fun call =>
    match call.arguments with
    | .str name :: _ => message s!"hello {name}"
    | _ => message "hello"
  command "ask-name" (discard <| prompt "Name: " { command := "greet-named" })
```

Both kinds are commands under one set of names: a name registered twice is
refused whichever the two are.

A mode (`Editor/Mode.lean`) is defined with `defineMode`: the roles it
fills and its suffixes name commands, which are looked up when the keys are
typed. Its owner is the registry's to say, never the mode's. A mode is not a
command and is not counted as one.

A key sequence is bound to a command's name (`bindKey`), written as a key
string (`Editor/Key/Notation.lean`). The name is looked up when the keys
are typed, so a binding may name a package's command, or a command that is
not registered, which then says so in the echo area. A binding is not a
command and is not counted as one. It is called `bindKey` and not `bind`,
which would shadow the monad's inside `namespace Editor` and for config,
which opens it. Keys that are a value, shared by another module or built as
chords, are bound with `bindKeys`, which makes the binding `bindKey` makes
of the same keys written out and refuses no keys as it does.

A key sequence is bound to a vocabulary motion's name with `bindMotion`
(`Editor/Vocabulary.lean`, "A motion may be contributed"), for a motion a
`setup` registers at the point `Vocabulary.Motion`: what the keys run is
the input scheme's motion of that name (`InputScheme.motion`), so under the
Vim scheme they take a count and an operator as `w` does. Its keys are
written, expanded and refused as `bindKey`'s are, and a sequence bound as a
motion and as a command is bound twice.

A key string may be written with `<leader>` and `<localleader>`
(`Editor/Key/Notation.lean`, "The placeholders"), and config may set the
keys they stand for with `leaderKey` and `localLeaderKey`:

```lean
def setup : SetupM Unit := do
  command "find" (message "find")
  bindKey "<leader> f f" "find"
  leaderKey "\\"
  localLeaderKey "<leader> m"
```

- **The placeholders are expanded against the leaders in force** when the
  registry makes its keymaps (`Editor/Config/Registry.lean`): config's, or
  the input scheme's while config sets none (the Vim scheme's are `SPC` and
  `<leader> m`). So the order of the calls in `setup` does not matter, and a
  reload that sets another leader moves every binding written with it, and
  every mode's suffix, which is under the localleader. Changing the leader
  without a reload is not supported.
- **A binding under the leader or the localleader holds only where typing
  is not text**, as a mode's keys do: under the Vim scheme, `SPC` is still
  a space in insert state. The rule looks at the keys the binding expands
  to, so `SPC x` written out under the `SPC` leader is kept out too.
- **`bindKey … (states := [.insert])` says which of the scheme's states a
  binding holds in** (`SchemeState`; the Vim scheme's are `.normal`,
  `.insert`, `.visual`, `.visualLine` and `.minibuffer`). Given states, the
  binding holds there and nowhere else, under a leader or not. With none,
  the default, it holds in every state unless the rule above keeps it out.
- **Two bindings of one sequence are refused**, however each is written
  and whatever states each names: the registry's keymap holds a sequence
  once, so the later would hide the earlier in every state. The keys are
  compared as they expand against the leaders in force, so under the Vim
  scheme `<leader> f` and `SPC f` are one sequence.
- A key that reaches the leader from insert state, as general.el's
  `:non-normal-prefix` does, is not built.

`leaderKey` refuses a key string that is not keys, one that names no keys
(`leaderNoKeys`) and one written with a placeholder
(`leaderWrittenWithLeader`). `localLeaderKey` refuses a key string that is
not keys, one that names no keys (`localLeaderNoKeys`) and one written with
`<localleader>` (`localLeaderWrittenWithItself`); `<leader>` is allowed in
it. Each may be called once in a `setup`: a second call is refused.

The key hints, which list the keys that can follow a pending prefix, read
two labels config may give. A binding is described with `desc`, on the
binding and not on its command, so one command bound twice may be
described twice; and a prefix, which has no binding of its own, is named
with `prefixName`:

```lean
def setup : SetupM Unit := do
  bindKey "<leader> f f" "find" (desc := "Find file")
  prefixName "<leader> f" "file"
```

A prefix name is held by its keys as written and expanded against the
leaders in force, as a binding's keys are, so a new leader moves it too. A
reload replaces both, as it replaces the bindings: a config that no longer
names a prefix leaves it unnamed. `prefixName` refuses a key string that is
not keys, with the parser's reason, and one that names no keys
(`prefixNamedNoKeys`). One prefix named twice is refused, as written
(`Config.Registrations.prefixNamedTwice`) and as the keys expand under the
scheme's leaders (`Config.Registrations.prefixNamedTwiceAs`).

An ex name is bound to a command's name (`exCommand`): a line of the ex
command line whose first word is the name runs that command
(`docs/design/keymaps-and-modes.md`, "The ex command line"). By default the
name takes nothing after it; with `takes := .text` the rest of the line is
the command's first argument, a string, which is where a prompt's answer
goes, so the continuation above is an ex command as it stands; and with
`arguments` the command is always handed them first, which is how `w!` is
`save-buffer` with its force (`exCommand "w!" "save-buffer" (arguments :=
[.bool true])`):

```lean
def setup : SetupM Unit := do
  commandWith "greet-named" fun call =>
    match call.arguments with
    | .str name :: _ => message s!"hello {name}"
    | _ => message "hello"
  exCommand "greet" "greet-named" (takes := .text)
```

The command's name is looked up when the line is run, as a key binding's
is. An ex binding is not a command and is not counted as one. `exCommand`
refuses a name the ex line cannot read back as itself: one that is empty,
holds white space, or starts with `!`, `%`, `.`, `$`, `,` or a digit, which
the line reads as a range or as `:!` (`Ex.reachable`,
`Editor/Ex/Line.lean`).

`setup` is a program over a port of its own, the *setup port*, whose requests
carry what is registered. It is plain data like any program
(`Editor/Program.lean`): it holds no `IO` and changes nothing by itself. After
a config has elaborated, the editor runs its `setup` against a handler that
collects the requests into a value (`Editor/Config/Registry.lean`), on the
thread that elaborated it, and the editor thread installs that value later.
So a reload is all-or-nothing by construction: nothing is registered until
the whole of `setup` has run and what it collected has been checked.

`setup` may refuse: a `throw` with a message ends it, the reload is rejected
with that message, and the config that was loaded before stays.

The editor refuses a `setup` too, the same way, when what it registered
cannot be meant: a command name or a job name registered twice (the first
could never run), a key sequence bound twice (the first binding could never
run; compared as the keys expand against the leaders in force, so
`<leader> f` twice is, and so is `<leader> f` with `SPC f` under the `SPC`
leader, whatever states each names), the leader or the
localleader set twice, an ex name bound twice, a store name declared twice, a theme defined
twice or named twice, a segment defined twice, the mode line listed twice,
a completion source defined twice, a completion style defined twice, the
style of one category or the default style chosen twice, a completion
display defined twice, the display of one category or the default display
chosen twice, a menu title defined twice,
a command over a store the `setup`
does not declare, a mode name defined twice, or a mode that cannot be meant
under any scheme (`Mode.problems`: a role that is not registered, a suffix
used twice, a suffix that is not keys, a hand-tuned key used twice for one
scheme or not keys). The diagnostic names the command,
the job, the keys, the store or the mode, and a mode's problem. A mode
`defineMode` gives may tune keys for a scheme by its name (`Mode.tuned`,
`Editor/Mode.lean`) with no other API. Whether a mode's hand-tuned key
shadows one of the scheme's own needs a scheme, which the registry does not
know: only `Mode.check` reports it. `bindKey` itself refuses a key string that is not keys, with the
key parser's reason, and one that names no keys.

Config sets faces the same way (`Editor/Face.lean`): `face "keyword"
{ foreground := some (Color.rgb 200 0 0) }` sets the attributes it names of
the face `keyword`, over the theme's, and leaves the rest to the theme. A
face a config stops setting is the theme's again when the config is
installed. One `setup` sets a name once: a second `face` of a name is
refused like a second command of a name, and the diagnostic names the face.

Config registers whole themes too, and names the one in force:

```lean
def setup : SetupM Unit := do
  defineTheme "dusk" (Theme.builtin ++
    #[{ name := ⟨"default"⟩, face := { foreground := some (Color.rgb 200 200 0) } }])
  useTheme "dusk"
  face "keyword" { foreground := some (Color.rgb 200 0 0) }
```

`defineTheme` registers a theme by name, for this config; `useTheme` names
the theme in force once the config is installed, a package's (`default`
is the built-in theme) or one the `setup` defines. A theme in force replaces
the built-in theme wholesale, not over it: it must define every face it
needs, the cursor faces, `selection`, `echo-area` and `mode-line` among them,
or those faces are not drawn (a cursor face nothing defines is not seen).
The example keeps the built-in faces by building `dusk` as `Theme.builtin`
followed by its own definitions; a later definition of a name is over an
earlier one. Config's own faces are over whichever theme is in force. A
`setup` that defines a theme name twice,
or names a theme twice, is refused. A name no theme is registered under is
not refused: it is looked up when the config is installed, and the theme in
force then stays, and the echo area says so (`Editor/Config/Reload.lean`).
A config that names no theme keeps the theme in force.

Config registers completion sources, by name (`Editor/Completion.lean`):

```lean
def setup : SetupM Unit := do
  defineSource (.ofTexts "picks" "pick" #["wq", "edit", "w"])
```

`defineSource` registers a source for this config; a prompt asked with
`.named "picks"` lists what it answers (`prompt`, `Editor/Api.lean`). Config's
source of a package's source's name is used in that one's place until a
reload drops it. A `setup` that defines a source name twice is refused
(`Config.Registrations.sourceTwice`).

A source that cannot answer before the next key answers later, from a job
it names (`Editor/Completion/Later.lean`):

```lean
def setup : SetupM Unit := do
  sourceJob "echo" fun query deliver => deliver #[.ofText query.text]
  defineSource (.answeringLater "echo" "pick" "echo" (reask := .afterPause 20))
```

`sourceJob` registers the job, which is given the query and delivers its
candidates in batches as they come; the source says which job answers it
and when it is asked again (`never`, or `afterPause` for one that depends
on the text). A reload cancels config's source jobs, as it cancels any job
of config's, and the listing keeps what came.

Config registers completion styles by name and chooses one for each
category, with a default for the rest (`Editor/Completion/Style.lean`):

```lean
def setup : SetupM Unit := do
  defineStyle (.keeping "starts" fun text candidate => candidate.startsWith text)
  useStyle "starts"
  useStyleFor "buffer" "orderless"
```

`defineStyle` registers a style for this config; the shipped styles,
`fuzzy`, `orderless` and `path` (`Completion.Styles.shipped`), are
registered by the default package `completion` (`packages/completion/`),
which the default set's hosts are handed, and config names them with
`import Completion.Styles`. `useStyleFor category name` chooses the style of the prompts of
`category`, and `useStyle name` the default for the others; with none
chosen the default is the style registered first, in registration order
(packages by dependency, then config), looked up by name, so config's
style of that name is used in its place: in the default set, `fuzzy`.
With no style registered at all it is the core's own
(`Completion.Style.unregistered`). A name no style is registered under is
not refused: it is looked up at install, the category falls to the
default, and the echo area says so (`Completion.Style.unknown`). A `setup` that defines a style name twice
is refused (`Config.Registrations.styleTwice`), and so is one that
chooses the style of one category, or the default, twice
(`Config.Registrations.styleChosenTwice`).

Config registers completion displays by name and chooses one for each
category, with a default for the rest (`Editor/Completion/Display.lean`),
as it does styles:

```lean
def setup : SetupM Unit := do
  defineDisplay (Completion.Displays.minibuffer (rows := 15))
  defineDisplay (Completion.Display.plain "plain")
  useDisplayFor "file" "plain"
```

`defineDisplay` registers a display for this config; the shipped display,
`minibuffer` (`Completion.Displays.shipped`), is registered by the
default package `completion` too, and config names it with
`import Completion.Displays`.
Config's display of a shipped name is used in its place: the first line
above replaces the shipped `minibuffer` with one that shows at most 15
rows, which is how config sets the most rows the minibuffer's list shows
(10 unless it does, `Completion.Displays.rows`). `useDisplayFor category
name` chooses the display of the prompts of `category`, and `useDisplay
name` the default for the others; with none chosen the default is the
display registered first, by the rule of styles: in the default set,
`minibuffer`, and with none registered the core's own
(`Completion.Display.unregistered`). `useDisplayAtPoint name` chooses the
display of a session at point whose category has none chosen: with none
chosen it is a package's default, in the default set the `completion`
package's `corfu`, which lines up each candidate's kind, text and
annotation, and else the default display. A name no display is registered under
is not refused: it is looked up at install, the category falls to the
default, and the echo area says so (`Completion.Display.unknown`).
A `setup` that defines a display name twice is refused
(`Config.Registrations.displayTwice`), and so is one that chooses the
display of one category, or the default, twice
(`Config.Registrations.displayChosenTwice`), or the display of a session at
point twice (`Config.Registrations.atPointDisplayChosenTwice`).

Config defines segments of the mode line and lists them for each side
(`Editor/ModeLine.lean`):

```lean
def setup : SetupM Unit := do
  defineSegment "greeting" fun _ =>
    #[{ text := "hi", face := ⟨"mode-line.secondary"⟩, padding := 4 }]
  modeLine ["state", "buffer", "modified"] ["greeting", "line-column", "position"]
```

`defineSegment` registers a segment by name, for this config: a function
from what a window shows (`ModeLine.Context`: its buffer, the scheme's
reported fields, its cursor, its rows, whether it is selected) to fields.
`modeLine` lists the segments of each side by name, shipped ones
(`ModeLine.shipped`) or the config's own. A name no segment is registered
under is left out, the rest are drawn, and the echo area says so. A config
that lists none has the default order. A `setup` that defines a segment
name twice, or lists the mode line twice, is refused.

Config sets the frame padding in points (`framePadding 12`): how far every
window's text is inset from its edges, the bottom row at least as far as
the window's corners reach. A config that sets none has the editor's 8,
and a reload changes it. Setting it twice is refused.

Config sets the key hint delay in milliseconds (`keyHintDelay 250`): how
long a prefix is pending before the keys that can follow it are listed
through the completion display chosen for the category `key`
(`Editor/Completion/Keys.lean`). `keyHintDelay 0` lists them at once, and
`keyHintDelay .never` turns them off. A config that sets none has the
editor's 500 (`Loop.keyHintDelay`), and a reload changes it. A value that
is not a delay (`keyHintDelay 0.5`, `keyHintDelay "fast"`) does not
elaborate, a delay over a minute is refused
(`Completion.Keys.keyHintDelayTooLong`), and so is setting it twice.

Config sets how many rows a notch of the mouse wheel scrolls with
`wheelRows 1`; with none it is 3 (`Loop.wheelRows`), and a reload changes
it with no restart. A trackpad's pixels are not counted in notches, so it
does not change them (`Editor/Loop.lean`, "A wheel"). 0 is refused
(`wheelRowsZero`), and so is setting it twice.

Config chooses the window layout (`layout`, `Editor/Layout.lean`), as a
value with its parameters, the way it sets the frame padding:
`layout (.masterStack { share := 60, side := .right })`, with main's count
of windows as `count` (`layout (.masterStack { count := 2 })`),
`layout .monocle`, or the manual split layout, `layout Layout.manual`,
whose tree of tiles the window commands grow and which is fitted to the
windows there are. A config that chooses none has master-and-stack with
main taking half on the left (`Layout.default`), and a reload changes it,
rearranging the same windows; a reload that chooses the same layout again
leaves the changes the window commands made. Any of them may be wrapped in
edges, `layout (.edge .left 25 Layout.default)`: the windows docked at an
edge's side share a strip of its size in percent, and the layout inside it
has the rest. Choosing it twice is refused, and so are a master-and-stack
share above 100, an edge above 100 and a side given twice, at any depth
(`Layout.problem?`).

Config chooses when the tab bar is shown (`tabBar`, `Editor/TabBar.lean`):
`tabBar .never` turns it off, `tabBar .always` shows it with one tab too,
and a config that chooses none has it while there are two tabs or more
(`TabBar.Shown.several`). A reload changes it. Choosing it twice is
refused.

Config chooses where a session of completion at point lists its candidates
(`atPointPlacement`, `Completion.Placement`): a config that chooses none
has them in a float at the region's start, and `atPointPlacement
.minibuffer` keeps them in the minibuffer's place, as a prompt's are. A
reload changes it. Choosing it twice is refused.

Config chooses whether a session at point shows its chosen candidate's
documentation in a float beside its list (`atPointDocumentation`): a
config that chooses none shows it, and `atPointDocumentation false` shows
the list alone. A reload changes it. Choosing it twice is refused.

Config says where a buffer a command makes is shown with display rules
(`displayRule`, `Editor/DisplayRules.lean`), matched in order on the
buffer's modes, its name and the command that opened it:
`displayRule { mode := some "notes", target := .edge .left }`. With none
the buffer goes to the stack. Nothing about a rule is refused by `setup`:
at install a rule whose target does not exist under the layout config
chose is left out, and the echo area says so.

The window commands are a package's, bound by the Vim scheme under `C-w`
in normal state. A config puts them in every state, insert state included,
with one line that binds the scheme's own table:
`for (keys, name) in Vim.Default.windowKeys do bindKey keys name`. Its
`C-w` prefix then shadows insert state's `C-w`, Vim's word delete, which a
config that binds nothing under `C-w` keeps.

Config keeps the system's standard title bar with `titleBar .standard`, in
place of the themed one, whose paper is the theme's. It is read when the
window opens, so a reload changes it at the next start. Choosing it twice
is refused.

A child's environment is built from sources the packages register at the
extension points of `environment-api` (`EnvironmentApi.lean`): the default
package `mise` registers mise as a directory source, and its setting,
`Mise.executable`, takes mise's path. Config chooses the base under every
directory source by name with `environmentBase`, a base source a package
registered or the core's `inherited`, launchd's environment, which is the
base when nothing chooses one:

```lean
def setup : SetupM Unit := do
  environmentBase "inherited"
```

In a package, `environmentBase` is a default, which config's overrides.
Choosing it twice in one `setup` is refused. A name no base answers to
refuses the config at reload, with a diagnostic that lists the bases there
are, and children keep the base they had. A reload that
installs takes the layers, and drops every cached environment, the base's
and each directory's. `processEnvironment`, which chose mise or no lookup,
is retired: a `setup` that calls it is refused with a message that names
what replaces it (`processEnvironmentGone`).

Config sets how long a `:!` or a filter may run before it is killed with
`shellTimeLimit`, in milliseconds (`shellTimeLimit 5000`); with none it is
30 seconds. Setting it twice is refused, and a reload changes it for the
next run.

Config sets how many entries the kill ring keeps with `killRingMax`
(`killRingMax 60`); with none it is 120 (`KillRing.defaultMax`, Emacs's
`kill-ring-max`; `Editor/KillRing.lean`). A push past it drops the oldest
entry. Setting it twice is refused, and so is 0, since a ring that keeps
nothing has no entry to add to; a reload changes it for the next push.

Config sets how long a text goes unchanged after an edit before it is parsed
whole again with `syntaxRefreshDelay`, in milliseconds
(`syntaxRefreshDelay 250`); with none it is 500 milliseconds
(`Highlight.defaultRefreshDelay`). Each edit's tree is the incremental
reparse, and the whole parse once the text is quiet makes it exact. Setting
it twice is refused, and a reload changes it from the next buffer whose mode
is entered.

Config sets the default indentation of every buffer whose language does not
set its own with `defaultIndentUnit` (one level of indentation, and what
`TAB` inserts) and `defaultTabWidth` (the columns a tab character reaches
to), each on its own:

```lean
def setup : SetupM Unit := do
  defaultIndentUnit (.spaces 4)
  defaultTabWidth 8
```

With neither a buffer is indented by two spaces and draws a tab two columns
wide (`Language.Indentation.shipped`, `Editor/Language/IndentUnit.lean`).
Setting either twice, or a tab width of 0, is refused, and a reload changes
them for every buffer from its next frame and its next command.

Config defines a language with `defineLanguage` (`Editor/Language.lean`):
the file names it is chosen for, its grammar with any query overrides, and
its indentation: its indent unit (`indentUnit`) and its tab width
(`tabWidth`), each `none` to leave it to config's default. One of a shipped
language's name replaces it whole, so config overrides the shipped Rust
entry's highlights query with

```lean
def setup : SetupM Unit := do
  defineLanguage
    { Language.rust with
      syntaxTree := { Language.rust.syntaxTree with highlights := some "(identifier) @variable" } }
```

and indents Go by tabs drawn four columns wide with

```lean
def setup : SetupM Unit := do
  defineLanguage
    { name := "go", patterns := [.extension "go"], syntaxTree := { grammar := "go" }
      indentUnit := some .tab, tabWidth := some 4 }
```

Each setting of a buffer's indentation is the first of these that sets it:
the buffer's own, set by a command (`set-tab-width`, `set-indent-unit`),
over its language's entry, over config's default (`defaultIndentUnit`,
`defaultTabWidth`), over the shipped default, two spaces and a tab width of
2 (`Language.Indentation.resolve`, `Editor/Language/IndentUnit.lean`).

Config's entries are matched before the shipped ones. Defining a language
name twice, or a pattern that is empty or holds `/`, is refused; a reload's
languages hold from the next file opened.

Config declares a grammar loaded from a native library at run time with
`defineGrammar` (`Editor/Language/Grammar.lean`), and a language names it
as it names a package's:

```lean
def setup : SetupM Unit := do
  defineGrammar "python" "/opt/grammars/libtree-sitter-python.dylib"
  defineLanguage
    { name := "python", patterns := [.extension "py"], syntaxTree := { grammar := "python" }
      indentUnit := some (.spaces 4), tabWidth := some 8 }
```

The symbol defaults to `tree_sitter_<name>` and the query directory to
`queries/` beside the library; `(symbol := "python")`,
`(queries := "/opt/python-queries")` and `(policy := ReparsePolicy.incremental)` give
others. A library built for each platform is declared with
`defineGrammarPerPlatform`, one path per platform and the query directory,
which then has no default:

```lean
def setup : SetupM Unit := do
  defineGrammarPerPlatform "python"
    [("darwin-aarch64", "/opt/grammars/darwin-aarch64/libtree-sitter-python.dylib"),
      ("linux-x86_64", "/opt/grammars/linux-x86_64/libtree-sitter-python.so")]
    "/opt/grammars/python-queries"
```

On a platform it does not list, the registration is refused with a message
naming the platform. A declaration whose symbol registers another name, a library or a
query directory that is not absolute, and a name declared twice are
refused. Each install registers the declared grammars in a job, and the
buffers of their languages are highlighted once it answers.

Config declares a workspace root with `workspace`, for a directory that is
not a repository, or to split one, with the name of the project it belongs
to if it gives one (`Editor/Workspace.lean`):

```lean
def setup : SetupM Unit := do
  workspace "/Users/me/notes"
  workspace "/Users/me/src/mono/tools" (some "tools")
```

A root that is not absolute is refused, and so is one root declared twice.
A reload that installs takes the roots, and bumps the config generation, so
the next file opened asks its directory's workspace again.

Config chooses the command that lists a workspace's files, for
`find-file-in-workspace` (`packages/workspace/Workspace/Lister.lean`), for one root
with `workspaceLister`, or for every workspace of a project, by its
identity, with `projectLister`; a root's lister is used before its
project's, and either before git's and the fallback's:

```lean
def setup : SetupM Unit := do
  workspaceLister "/Users/me/src/mono" "fd" #["--type", "f", "--hidden", "--exclude", ".git", "-0"] (nul := true)
  projectLister (.remote "github.com/me/tool") "rg" #["--files", "--null"] (nul := true)
```

The lister runs at the workspace's root, and its records are paths
relative to it. A root that is not absolute is refused, and so is a program
that names a relative path (a project's own script runs as `sh` with the
script as its argument), and one root or one project given a lister twice.
A reload that installs replaces config's listers.

What fits a kind of project, a minor mode's marker files, named commands
and error formats, and one project's own commands for a mode, are no
request of this port: `compileContribution` and `projectCommands` register
values at two extension points (`packages/compile-api/CompileApi.lean`,
`Editor/Extension.lean`), so the port names nothing of the compile mode.

A menu of the menu bar (`Editor/Menu.lean`) is defined with `defineMenu`,
one menu at a time, by its title:

```lean
def setup : SetupM Unit := do
  defineMenu { title := "Notes", items := #[.item "New Note" none (.command "new-note")] }
```

The bar shows each title once, at the place it was first defined, as its
latest definition (`Config.Registry.menuBar?`): config's menu of a title a
package defines replaces that one where it is, and one of a new title
comes after the others. A command item names no key: the bar shows the one
the key bindings give its command. A `setup` that defines a title twice is
refused (`Config.Registrations.menuTwice`).

A request of this port can carry an `EditorM`, which a request of the
editor's own port could not: the setup port is not the port `EditorM` runs
over, so the type does not refer to itself. A job's handler is carried the
same way, inside the job: a `Work` finishes with an `EditorM Unit`, so the
type of a job's result never reaches the registry.

## A package's `setup`

A package (`Editor/Package.lean`) registers with the same program: its
`setup` is a `SetupM Unit`, run by the same collecting handler and refused
for the same reasons. Two things differ, both said in
`Editor/Config/Packages.lean`:

- **A package may not set what only config chooses**: `useTheme`,
  `modeLine`, `framePadding`, `keyHintDelay`, `wheelRows`, `layout`,
  `tabBar`, `atPointPlacement`, `atPointDocumentation`, `titleBar`,
  `autoReload`, `searchHighlight`, `ignoreCase`, `smartCase`, `workspace`,
  `workspaceLister`, `projectLister`, `displayRule`, `shellTimeLimit`,
  `killRingMax`, `syntaxRefreshDelay`, `defaultIndentUnit`,
  `defaultTabWidth`, `leaderKey`, `localLeaderKey`, `useStyle`,
  `useDisplay` and `useDisplayFor`. A package that calls one is
  refused whole, with a message that names it and the setting.
- **A package's `useStyleFor` is a default**, not a choice: the style of
  the category unless config's `useStyleFor` chooses another. So is a
  package's `environmentBase`: the base unless config's chooses another;
  and a package's `useDisplayAtPoint`: the display of a session at point
  unless config's chooses another.

What a package registers belongs to the owner named after it, so the
sentences here that say "for this config" read "for this package", and a
reload never replaces it.

## Adding to the port

A new kind of registration (a subscription, an option) is a
constructor of `SetupRequest` with its case in `SetupRequest.Reply`, and an
operation here that makes the request. It then needs a clause in the
collecting handler (`Config.Registrations.collect`), which is where it
becomes part of what a reload installs, and a check in `ModelTest.setupChecks`,
which is what pins it. Grow the port with requests, not with new ways to run
`setup`.
-/

namespace Editor

/-- What `setup` may ask of the editor: each request registers one thing. -/
inductive SetupRequest where
  /-- Register `run` as the command called `name`. -/
  | command (name : String) (run : EditorM Unit)
  /-- Register `run` as the command called `name`, which is given what it
  was called with (`Editor/Command/Call.lean`). -/
  | commandWith (name : String) (run : Call → EditorM Unit)
  /-- Declare a store: a cell whose value survives a reload
  (`Editor/Store.lean`). -/
  | store (declaration : StoreDeclaration)
  /-- Register the command called `name` over the store called `store`:
  `step` takes the cell's tree to its new tree. -/
  | storeCommand (name : String) (store : String) (step : Value → EditorM Value)
  /-- Keep the store `codec` is for across a restart, with `codec`
  (`Editor/Store/Codec.lean`, "Kept across a restart"). -/
  | keepAcrossRestart (codec : StoreCodec)
  /-- Register `work` as the job called `name`: given the arguments it is
  started with, a job that finishes with the command that takes its result
  to the editor (`Editor/Job.lean`). `reported` says whether one running
  when the process ends is named as stopped by the next start's restore
  (`Editor/Restore/Run.lean`), and `restarted` whether its owner starts it
  again after a restart anyway, so it is not counted as stopped. -/
  |
  job (name : String) (work : List Argument → Work) (reported : Bool := false)
    (restarted : Bool := false)
  /-- Bind the key sequence `keys`, as written, placeholders in place, to
  the command called `command`, holding in the scheme's states named in
  `states`, or as the leader rule says when it names none, described by
  `desc` for the key hints if it is given, in the keymap of the prompt
  category `category` when it is given and the global keymap otherwise.
  The name is looked up when the keys are typed. -/
  |
  bind (keys : List Key.Stroke) (command : String) (states : List String) (desc : Option String)
    (category : Option String)
  /-- Bind the key sequence `keys`, as written, placeholders in place, to
  the vocabulary motion called `motion` (`Editor/Vocabulary.lean`, "A
  motion may be contributed"), holding in the scheme's states named in
  `states`, or wherever the scheme holds a motion's key when it names none,
  described by `desc` for the key hints if it is given, in the global
  keymap. The name is looked up when the keys are typed. -/
  |
  bindMotion (keys : List Key.Stroke) (motion : String) (states : List String)
    (desc : Option String)
  /-- Name the prefix `keys`, as written, placeholders in place, `name`, for
  the key hints. -/
  | prefixName (keys : List Key.Stroke) (name : String)
  /-- Set the leader to `keys`, as chords. -/
  | leader (keys : List Key)
  /-- Set the localleader to `keys`, as strokes over the leader. -/
  | localLeader (keys : List Key.Stroke)
  /-- Define the mode `mode`. -/
  | mode (mode : Mode)
  /-- Bind an ex name to a command's name (`Ex.Binding`,
  `Editor/Ex/Line.lean`). The command's name is looked up when a line of
  that name is run. -/
  | ex (binding : Ex.Binding)
  /-- Set the attributes `attributes` sets of the face called `name`, over
  the theme's (`Editor/Face.lean`). -/
  | face (name : FaceName) (attributes : Face)
  /-- Register `named` as a theme, by its name (`Editor/Face.lean`). -/
  | theme (named : NamedTheme)
  /-- Name the theme called `name` as the one in force once the config is
  installed. -/
  | useTheme (name : String)
  /-- Register `segment` as a segment of the mode line, by its name
  (`Editor/ModeLine.lean`). -/
  | segment (segment : Segment)
  /-- List the segments of the mode line, by name, for each side, once the
  config is installed. -/
  | modeLine (order : ModeLine.Order)
  /-- Set the frame padding, in whole points, once the config is installed:
  how far every window's content is inset from its edges, and the bottom
  row at least (`EditorState.paddingOf`). -/
  | framePadding (points : Nat)
  /-- Set how long a prefix is pending before its key hints are shown, once
  the config is installed (`Editor/Completion/Keys.lean`). -/
  | keyHintDelay (delay : Completion.Keys.Delay)
  /-- Set how many rows a notch of the mouse wheel scrolls, once the config
  is installed (`Editor/Loop.lean`, "A wheel"). -/
  | wheelRows (rows : Nat)
  /-- Choose the layout the frame's windows are arranged by, once the config
  is installed (`Editor/Layout.lean`). -/
  | layout (chosen : Layout)
  /-- Choose when the tab bar is shown, once the config is installed
  (`Editor/TabBar.lean`). -/
  | tabBar (shown : TabBar.Shown)
  /-- Choose where a session of completion at point lists its candidates,
  once the config is installed (`Completion.Placement`). -/
  | atPointPlacement (placement : Completion.Placement)
  /-- Choose whether a session of completion at point shows its chosen
  candidate's documentation in a float beside its list, once the config is
  installed. -/
  | atPointDocumentation (shown : Bool)
  /-- Choose the title bar the window opens with (`Window.TitleBar`). -/
  | titleBar (style : Window.TitleBar)
  /-- Choose the base of a child's environment by name: a base source
  registered at `EnvironmentApi.BaseSource`, or the core's `inherited`
  (`Editor/Process/Environment.lean`). In a package it is a default. -/
  | environmentBase (name : String)
  /-- Set auto-reload on or off (`Editor/Loop.lean`, "Auto-reload"). -/
  | autoReload (on : Bool)
  /-- Set the search highlight on or off (`Editor/State.lean`, "The search
  highlight"). -/
  | searchHighlight (on : Bool)
  /-- Set `ignorecase` on or off (`Editor/State.lean`, "The search's case"). -/
  | ignoreCase (on : Bool)
  /-- Set `smartcase` on or off (`Editor/State.lean`, "The search's case"). -/
  | smartCase (on : Bool)
  /-- Declare `root`, an absolute path, a workspace root, of the project
  called `project` when one is given (`Editor/Workspace.lean`). -/
  | workspace (root : System.FilePath) (project : Option String)
  /-- Declare `declared` the command that lists the files of a workspace
  root, or of every workspace of a project
  (`packages/workspace/Workspace/Lister.lean`). -/
  | workspaceLister (declared : Workspace.DeclaredLister)
  /-- Add `rule` to the display rules, after the ones made before it
  (`Editor/DisplayRules.lean`). -/
  | displayRule (rule : DisplayRule)
  /-- Set how long a `:!` or a filter may run, in milliseconds, before it is
  killed (`packages/shell/Shell.lean`). -/
  | shellTimeLimit (milliseconds : Nat)
  /-- Set how many entries the kill ring keeps (`Editor/KillRing.lean`). -/
  | killRingMax (entries : Nat)
  /-- Set how long a text goes unchanged after an edit, in milliseconds,
  before it is parsed whole again (`Editor/Highlight.lean`). -/
  | syntaxRefreshDelay (milliseconds : Nat)
  /-- Set the indent unit of a buffer whose language sets none
  (`Editor/Language/IndentUnit.lean`). -/
  | defaultIndentUnit (unit : Language.IndentUnit)
  /-- Set the tab width of a buffer whose language sets none
  (`Editor/Language/IndentUnit.lean`). -/
  | defaultTabWidth (columns : Nat)
  /-- Define the language `language`: a name, the file names it is chosen
  for, how its text is parsed and drawn, and its indent unit
  (`Editor/Language.lean`). -/
  | language (language : Language)
  /-- Declare `grammar`, a grammar loaded from a native library at run time,
  by the name languages name it with (`Editor/Language/Grammar.lean`). -/
  | grammar (grammar : Language.Grammar)
  /-- Register `source` as a completion source, by its name
  (`Editor/Completion.lean`). -/
  | source (source : Completion.Source)
  /-- Register `style` as a completion style, by its name
  (`Editor/Completion/Style.lean`). -/
  | style (style : Completion.Style)
  /-- Choose the completion style registered under `name` for the prompts of
  `category`, or, with `none`, for every prompt whose category has none
  chosen. -/
  | useStyle (category : Option String) (name : String)
  /-- Register `display` as a completion display, by its name
  (`Editor/Completion/Display.lean`). -/
  | display (display : Completion.Display)
  /-- Choose the completion display registered under `name` for the prompts
  of `category`, or, with `none`, for every prompt whose category has none
  chosen. -/
  | useDisplay (category : Option String) (name : String)
  /-- Choose the completion display registered under `name` for a session at
  point whose category has none chosen; in a package, a default config's
  overrides. -/
  | useDisplayAtPoint (name : String)
  /-- Register `atPoint` as an at-point completion source, by its name
  (`Editor/Completion/AtPoint.lean`). -/
  | atPoint (atPoint : Completion.AtPoint)
  /-- Have the buffers of the mode `mode`, or with `none` every buffer, ask
  the at-point source registered under `name`. -/
  | useAtPoint (mode : Option String) (name : String)
  /-- Define `menu`, one menu of the menu bar, by its title
  (`Editor/Menu.lean`). -/
  | menu (menu : Submenu)
  /-- Register `value` at the extension point `key`, the name of the type
  `value` was made from (`Editor/Extension.lean`). -/
  | extend (key : Lean.Name) (value : Dynamic)
  /-- Say that this `setup` gives the package's setting `name`, which one
  `setup` gives once (`Extension.setting`, `Editor/Extension.lean`): a second
  is refused (`Config.Registrations.settingTwice`). -/
  | setting (name : String)
  /-- Register the job called `name` over the extension point `key`: its
  work is made each time it is started, by `work` applied to the values
  registered at `key` then, in registration order, and the arguments it is
  started with (`Extension.workJob`, `Editor/Extension.lean`, "To a job").
  `reported` and `restarted` are as for `job`. -/
  |
  jobOver (key : Lean.Name) (name : String) (work : Array Dynamic → List Argument → Work)
    (reported : Bool := false) (restarted : Bool := false)

/-- The type of the reply to each request: nothing, for all of them. -/
def SetupRequest.Reply : SetupRequest → Type
  | .command .. => Unit
  | .commandWith .. => Unit
  | .store _ => Unit
  | .storeCommand .. => Unit
  | .keepAcrossRestart _ => Unit
  | .job .. => Unit
  | .bind .. => Unit
  | .bindMotion .. => Unit
  | .prefixName .. => Unit
  | .leader _ => Unit
  | .localLeader _ => Unit
  | .mode _ => Unit
  | .ex _ => Unit
  | .face .. => Unit
  | .theme _ => Unit
  | .useTheme _ => Unit
  | .segment _ => Unit
  | .modeLine _ => Unit
  | .framePadding _ => Unit
  | .keyHintDelay _ => Unit
  | .wheelRows _ => Unit
  | .layout _ => Unit
  | .tabBar _ => Unit
  | .atPointPlacement _ => Unit
  | .atPointDocumentation _ => Unit
  | .titleBar _ => Unit
  | .environmentBase _ => Unit
  | .autoReload _ => Unit
  | .searchHighlight _ => Unit
  | .ignoreCase _ => Unit
  | .smartCase _ => Unit
  | .workspace .. => Unit
  | .workspaceLister _ => Unit
  | .displayRule _ => Unit
  | .shellTimeLimit _ => Unit
  | .killRingMax _ => Unit
  | .syntaxRefreshDelay _ => Unit
  | .defaultIndentUnit _ => Unit
  | .defaultTabWidth _ => Unit
  | .language _ => Unit
  | .grammar _ => Unit
  | .source _ => Unit
  | .style _ => Unit
  | .useStyle .. => Unit
  | .display _ => Unit
  | .useDisplay .. => Unit
  | .useDisplayAtPoint _ => Unit
  | .atPoint _ => Unit
  | .useAtPoint .. => Unit
  | .menu _ => Unit
  | .extend .. => Unit
  | .setting _ => Unit
  | .jobOver .. => Unit

/-- The setup port: `SetupRequest` and the reply to each request. -/
abbrev setupPort : Port :=
  { Request := SetupRequest, Reply := SetupRequest.Reply }

/-- The type of `setup`: a program over the setup port that may refuse with a
message. -/
abbrev SetupM :=
  ExceptT String (Program setupPort)

/-- Registers `run` as the command called `name`. -/
def command (name : String) (run : EditorM Unit) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.command name run))

/-- Registers `run` as the command called `name`, which is given what it was
called with (`Call`): the window it acts on, the invocation's arguments and
the keys that yielded it. -/
def commandWith (name : String) (run : Call → EditorM Unit) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.commandWith name run))

/-- Declares `store`: the editor keeps a cell of that name for it, whose value
survives a reload. -/
def Store.declare {α : Type} (store : Store α) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.store store.declaration))

/-- Keeps `store` across a restart: the session index writes its cells
through `keep`, and the next start restores them (`Editor/Store/Codec.lean`,
"Kept across a restart"). `keep` is what of a value outlives the process: a
store that holds a buffer number drops it there. A store with no codec is
never written, and starts empty after a restart. Registering one store
twice in one `setup` is refused. -/
def Store.keptAcrossRestart {α : Type} (store : Store α) (keep : α → α := id) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.keepAcrossRestart (store.codec keep)))

/-- Registers the command called `name` over `store`: `run` takes the store's
value to its new value. The store must be declared in the same `setup`. -/
def Store.command {α : Type} (store : Store α) (name : String) (run : α → EditorM α) :
    SetupM Unit :=
  ExceptT.lift
    (Program.request (port := setupPort) (.storeCommand name store.name (store.step run)))

/-- Registers `run` as the job called `name`, and `handler` as what makes the
command that receives its result. Registering starts nothing: the editor
starts the job when it is asked to, on a pool thread, and runs the command
the handler makes on the editor thread when the job has finished.

`run` is a function, so that none of the job runs before its task exists.
The job takes no arguments: it is the same whatever it is started with. -/
def job {α : Type} (name : String) (run : Unit → JobM α) (handler : α → EditorM Unit) :
    SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.job name fun _ => Work.of run handler))

/-- Registers `run` as the job called `name`, which takes the arguments it
is started with, and `handler` as what makes the command that receives its
result. Registering starts nothing, as for `job`.

`run` is applied to the arguments inside the job, on the job's task: what
is made where the job is started is only the function the task applies, so
none of the job runs before its task exists. -/
def jobWith {α : Type} (name : String) (run : List Argument → JobM α) (handler : α → EditorM Unit) :
    SetupM Unit :=
  ExceptT.lift
    (Program.request (port := setupPort)
      (.job name fun arguments => Work.of (fun _ => run arguments) handler))

/-- Registers `work` as the job called `name`: given the arguments the job
is started with, the job with the handler that makes the command its result
is taken to the editor with (`Work`, `Editor/Job.lean`). It is for a job
whose finishing command is built from the arguments, which `job` and
`jobWith`, whose handler sees the result alone, cannot say. Registering
starts nothing, as for `job`.

`reported` is for a job a person waits on, such as a build or a search: one
running when the process ends uncleanly is named by the next start's
restore as stopped by the restart (`Editor/Restore/Run.lean`). `restarted`
is for a job its owner starts again after a restart anyway, such as a
watcher a reconciler arms for each buffer open: one running then is not
counted. Every other job running then is counted, in the restore's
`and M other jobs were running: the restart stopped them`. -/
def workJob (name : String) (work : List Argument → Work) (reported : Bool := false)
    (restarted : Bool := false) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.job name work reported restarted))

/-- Registers the job called `name` that answers a completion source that
answers later (`Editor/Completion/Later.lean`): `answer` is given the query
and a way to deliver a batch of candidates, which it may call as often as it
likes, as its candidates come. A source names it
(`Completion.Source.answeringLater`, registered with `defineSource`); the
editor starts it when a prompt asks that source, and cancels it when the
prompt closes or asks again. -/
def sourceJob (name : String)
    (answer : Completion.Query → (Array Completion.Candidate → JobM Unit) → JobM Unit) :
    SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.job name (Completion.answering answer)))

/-- The message a binding of no keys to the command called `command` is
refused with. -/
def boundToNoKeys (command : String) : String :=
  s!"the command `{command}` is bound to no keys"

/-- Binds the key sequence the key string `keys` names (`Key.parseStrokes`:
`"C-x C-s"`, `"<leader> f f"`) to the command called `command`. The name is
looked up when the keys are typed, so the command need not be one this
`setup` registers. `<leader>` and `<localleader>` are expanded against the
leaders in force when the registry makes its keymaps. With `states`, the
binding holds only in the scheme's states named there; with none, it holds
everywhere, except that one under the leader or the localleader does not
hold where typing is text. With `desc`, the binding is described by it in
the key hints (`(desc := "Find file")`). With `category`, the binding holds
only in the minibuffer of a prompt of that category, ahead of every other
keymap there (`(category := some "workspace-file")`); a sequence may be
bound once in each category and once globally.

Refuses the `setup` for a key string that is not keys, with the key
parser's reason, which names the stroke, and for one that names no keys. -/
def bindKey (keys : String) (command : String) (states : List SchemeState := [])
    (desc : Option String := none) (category : Option String := none) : SetupM Unit := do
  match Key.parseStrokes keys with
  | .error reason =>
    throw reason
  | .ok [] =>
    throw (boundToNoKeys command)
  | .ok strokes =>
    ExceptT.lift
        (Program.request (port := setupPort)
          (.bind strokes command (states.map (·.name)) desc category))

/-- The message a binding of no keys to the motion called `motion` is
refused with. -/
def motionBoundToNoKeys (motion : String) : String :=
  s!"the motion `{motion}` is bound to no keys"

/-- Binds the key sequence the key string `keys` names to the vocabulary
motion called `motion`, which a package's or config's `setup` registers at
the point `Vocabulary.Motion` (`Editor/Vocabulary.lean`, "A motion may be
contributed"). The name is looked up when the keys are typed, as a
command's is. What the keys are bound to is the input scheme's to say
(`InputScheme.motion`): under the Vim scheme a motion's key, which takes a
count, is an operator's target and holds where typing is not text, and
under a scheme that composes no motions nothing. With `states`, the
binding holds only in the scheme's states named there. With `desc`, the
binding is described by it in the key hints. It is never in a prompt
category, and never a menu item's key equivalent.

Refuses the `setup` for a key string that is not keys, with the key
parser's reason, and for one that names no keys
(`motionBoundToNoKeys`). -/
def bindMotion (keys : String) (motion : String) (states : List SchemeState := [])
    (desc : Option String := none) : SetupM Unit := do
  match Key.parseStrokes keys with
  | .error reason =>
    throw reason
  | .ok [] =>
    throw (motionBoundToNoKeys motion)
  | .ok strokes =>
    ExceptT.lift
        (Program.request (port := setupPort)
          (.bindMotion strokes motion (states.map (·.name)) desc))

/-- Binds the key sequence `keys`, given as values, to the command called
`command`, as `bindKey` binds a key string: the binding is the one `bindKey`
makes of the same keys written out, with the same `states`, `desc` and
`category`. It is for keys another module shares as a value, or builds as
chords, which have no placeholder to expand.

Refuses the `setup` for no keys, as `bindKey` does. -/
def bindKeys (keys : List Key) (command : String) (states : List SchemeState := [])
    (desc : Option String := none) (category : Option String := none) : SetupM Unit := do
  if keys.isEmpty then
    throw (boundToNoKeys command)
  ExceptT.lift
      (Program.request (port := setupPort)
        (.bind (keys.map .key) command (states.map (·.name)) desc category))

/-- The message the prefix name `name` given to no keys is refused with. -/
def prefixNamedNoKeys (name : String) : String :=
  s!"the prefix name `{name}` is given to no keys"

/-- Names the prefix the key string `keys` names (`Key.parseStrokes`:
`"<leader> f"`) `name`, for the key hints: a prefix has no binding of its
own to describe, so its name is held apart, by its keys as written, and
expanded against the leaders in force as a binding's are. A reload replaces
config's prefix names, as it replaces its bindings.

Refuses the `setup` for a key string that is not keys, with the key
parser's reason, and for one that names no keys (`prefixNamedNoKeys`). -/
def prefixName (keys : String) (name : String) : SetupM Unit := do
  match Key.parseStrokes keys with
  | .error reason =>
    throw reason
  | .ok [] =>
    throw (prefixNamedNoKeys name)
  | .ok strokes =>
    ExceptT.lift (Program.request (port := setupPort) (.prefixName strokes name))

/-- The message a leader of no keys is refused with. -/
def leaderNoKeys : String :=
  "the leader is set to no keys"

/-- The message a leader written with a placeholder is refused with. -/
def leaderWrittenWithLeader : String :=
  "the leader is written with `<leader>` or `<localleader>`: write the keys it is on"

/-- The message a localleader of no keys is refused with. -/
def localLeaderNoKeys : String :=
  "the localleader is set to no keys"

/-- The message a localleader written with `<localleader>` is refused
with. -/
def localLeaderWrittenWithItself : String :=
  "the localleader is written with `<localleader>`: write the keys it is on, with `<leader>` for the leader's"

/-- Sets the leader, the keys `<leader>` stands for in a key binding, to the
keys the key string `keys` names, in place of the input scheme's (`SPC`
under the Vim scheme). A reload moves every binding written with
`<leader>`, and the localleader when it is written with it.

Refuses the `setup` for a key string that is not keys, with the key
parser's reason, for one that names no keys, and for one written with
`<leader>` or `<localleader>`. A second call in one `setup` is refused. -/
def leaderKey (keys : String) : SetupM Unit := do
  match Key.parseStrokes keys with
  | .error reason =>
    throw reason
  | .ok strokes =>
    match Key.Stroke.keys? strokes with
    | none =>
      throw leaderWrittenWithLeader
    | some [] =>
      throw leaderNoKeys
    | some chords =>
      ExceptT.lift (Program.request (port := setupPort) (.leader chords))

/-- Sets the localleader, the keys `<localleader>` stands for in a key
binding and the prefix of every mode's suffixes, to the key string `keys`,
which may begin with `<leader>`, in place of the input scheme's
(`<leader> m` under the Vim scheme).

Refuses the `setup` for a key string that is not keys, with the key
parser's reason, for one that names no keys, and for one written with
`<localleader>`. A second call in one `setup` is refused. -/
def localLeaderKey (keys : String) : SetupM Unit := do
  match Key.parseStrokes keys with
  | .error reason =>
    throw reason
  | .ok strokes =>
    if strokes.contains .localLeader then
      throw localLeaderWrittenWithItself
    else if strokes.isEmpty then
      throw localLeaderNoKeys
    else
      ExceptT.lift (Program.request (port := setupPort) (.localLeader strokes))

/-- The message a binding of the ex name `name` to the command called
`command` is refused with when the ex line cannot read the name back as
itself (`Ex.reachable`): it is empty, holds white space, or starts with
what the line reads as a range or as `!`. -/
def unusableExName (name command : String) : String :=
  s!"the ex name `{name}` of the command `{command}` cannot be typed: it is empty, holds white space, or starts with a range or `!`"

/-- Binds the ex name `name` to the command called `command`: a line of the
ex command line whose first word is `name` runs that command. With
`takes := .text` the rest of the line is the command's first argument, a
string; by default the name takes nothing, and a line with more is refused
when it is run. With `arguments`, the command is always handed them, before
the line's own: how `w!` hands the save command its force
(`Ex.Binding.arguments`). The command's name is looked up when the line is
run, so the command need not be one this `setup` registers.

Refuses the `setup` for a name the ex line cannot read back as itself
(`Ex.reachable`): one that is empty, holds white space, or starts with `!`,
`%`, `.`, `$`, `,` or a digit, which the line reads as a range or as the
bang form. -/
def exCommand (name command : String) (takes : Ex.Takes := .nothing)
    (arguments : List Argument := []) : SetupM Unit := do
  if !Ex.reachable name then
    throw (unusableExName name command)
  ExceptT.lift (Program.request (port := setupPort) (.ex { name, command, takes, arguments }))

/-- Defines the mode `mode`: its roles and suffixes name commands, looked
up when the keys are typed, so they need not be ones this `setup`
registers. The editor refuses the `setup` for a mode name defined twice and
for a mode with a problem (`Mode.problems`). -/
def defineMode (mode : Mode) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.mode mode))

/-- Sets the attributes `attributes` sets of the face called `name`: each is
over the theme's, and an attribute left unset stays the theme's. It changes
what the face looks like from the first frame after the config is
installed. -/
def face (name : String) (attributes : Face) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.face ⟨name⟩ attributes))

/-- Registers `theme` as the theme called `name`, for this config: a config
can then name it (`useTheme`), and the command that loads a theme lists it.
The editor refuses the `setup` for a theme name defined twice. -/
def defineTheme (name : String) (theme : Theme) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.theme { name, theme }))

/-- Registers `source` as a completion source, for this config, under its
name: a prompt that asks for that name lists what it answers
(`Editor/Completion.lean`). Config's source of a package's source's name is
used in that one's place. The editor refuses the `setup` for a source name
defined twice. -/
def defineSource (source : Completion.Source) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.source source))

/-- Registers `style` as a completion style, for this config, under its
name (`Editor/Completion/Style.lean`): `useStyle` and `useStyleFor` can
then choose it. Config's style of a package's style's name is used in that
one's place. The editor refuses the `setup` for a style name defined
twice. -/
def defineStyle (style : Completion.Style) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.style style))

/-- Chooses the completion style registered under `name` as the default:
the style of every prompt whose category has none chosen (`useStyleFor`),
and of one with no category. The name is looked up when the config is
installed; one no style is registered under leaves the fuzzy style and is
said in the echo area. The editor refuses the `setup` for choosing the
default twice. -/
def useStyle (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useStyle none name))

/-- Chooses the completion style registered under `name` for the prompts of
`category`. The name is looked up when the config is installed; one no
style is registered under leaves the category to the default and is said
in the echo area. The editor refuses the `setup` for choosing one
category's style twice. -/
def useStyleFor (category name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useStyle (some category) name))

/-- Registers `display` as a completion display, for this config, under its
name (`Editor/Completion/Display.lean`): `useDisplay` and `useDisplayFor`
can then choose it. Config's display of a package's display's name is used
in that one's place, so `defineDisplay (Completion.Displays.minibuffer
(rows := n))` sets the rows the minibuffer's list shows. The editor refuses
the `setup` for a display name defined twice. -/
def defineDisplay (display : Completion.Display) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.display display))

/-- Chooses the completion display registered under `name` as the default:
the display of every prompt whose category has none chosen
(`useDisplayFor`), and of one with no category. The name is looked up when
the config is installed; one no display is registered under leaves the
minibuffer display and is said in the echo area. The editor refuses the
`setup` for choosing the default twice. -/
def useDisplay (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useDisplay none name))

/-- Chooses the completion display registered under `name` for the prompts
of `category`. The name is looked up when the config is installed; one no
display is registered under leaves the category to the default and is said
in the echo area. The editor refuses the `setup` for choosing one
category's display twice. -/
def useDisplayFor (category name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useDisplay (some category) name))

/-- Chooses the completion display registered under `name` for a session at
point whose category has none chosen (`useDisplayFor`): in the default set
the `completion` package's `corfu`. In config it is a choice; in a package
it is a default, which config's overrides. The name is looked up when the
config is installed; one no display is registered under leaves the
package's default, or the default display, and is said in the echo area.
The editor refuses the `setup` for choosing it twice. -/
def useDisplayAtPoint (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useDisplayAtPoint name))

/-- Registers `atPoint` as an at-point completion source, for this config,
under its name (`Editor/Completion/AtPoint.lean`): a mode's list and
`useAtPoint` can then name it. Config's at-point source of a package's one's
name is used in that one's place, so `defineAtPoint
(Completion.AtPoint.words (pause := 100))`, with `import AtPoint.Words`,
tunes the default package `at-point`'s `words`. The
editor refuses the `setup` for a name defined twice. -/
def defineAtPoint (atPoint : Completion.AtPoint) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.atPoint atPoint))

/-- Has every buffer ask the at-point source registered under `name`, after
the ones its modes ask (`Config.Registry.atPointNames`). The name is looked
up when a key asks; one no at-point source is registered under is said in
the echo area at install. -/
def useAtPoint (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useAtPoint none name))

/-- Has the buffers of the mode `mode`, and of the modes derived from it,
ask the at-point source registered under `name`, before the mode's own list
(`Mode.atPoint`). The name is looked up when a key asks. -/
def useAtPointIn (mode name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useAtPoint (some mode) name))

/-- Defines `menu`, one menu of the menu bar, under its title
(`Editor/Menu.lean`): the bar shows each title once, at the place it was
first defined, as its latest definition, so a menu of a title that is
already defined replaces that one where it is, and one of a new title comes
after the others (`Config.Registry.menuBar?`). A command item's key is
filled from the key bindings, so the menu names none. The editor refuses the
`setup` for a title defined twice. -/
def defineMenu (menu : Submenu) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.menu menu))

/-- Names the theme called `name` as the one in force once the config is
installed: a package's theme of that name, or one this `setup` defines.
The name is looked up when the config is installed, and a name no theme is
registered under keeps the theme in force and says so in the echo area. The
editor refuses the `setup` for naming a theme twice. -/
def useTheme (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.useTheme name))

/-- Registers a segment of the mode line called `name`, for this config:
`fields` gives its fields for what a window shows (`ModeLine.Context`), and
none when it has nothing to say. A config can then list it (`modeLine`).
Its fields' sides are the listing's; their faces and paddings are its own.
The editor refuses the `setup` for a segment name defined twice. -/
def defineSegment (name : String) (fields : ModeLine.Context → Array StatusField) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.segment { name, fields }))

/-- Lists the segments of the mode line once the config is installed: `left`
from the row's start and `right` ending at its end, each by its name, a
shipped one (`ModeLine.shipped`) or one this `setup` defines. A name nobody
registered is left out, and the echo area says so; the rest are drawn in
order. A config that lists none has the default order
(`ModeLine.Order.standard`). The editor refuses the `setup` for listing the
mode line twice. -/
def modeLine (left right : List String) : SetupM Unit :=
  ExceptT.lift
    (Program.request (port := setupPort)
      (.modeLine { left := left.toArray, right := right.toArray }))

/-- Sets the frame padding once the config is installed, in whole points
(logical pixels, which the display multiplies by the window's scale): how
far every window's text and its mode line's first and last fields are inset
from its edges, filled with the default face's background. The bottom row,
the echo and a prompt, is inset at least this, and at least as far as the
window's rounded corners reach outside fullscreen. A config that sets none
has the editor's 8 (`Loop.padding`); 0 draws as with no padding. A reload
changes it with no restart. The editor refuses the `setup` for setting the
frame padding twice. -/
def framePadding (points : Nat) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.framePadding points))

/-- Sets how long a prefix is pending before the keys that can follow it are
listed, once the config is installed: `keyHintDelay 250` waits 250
milliseconds, `keyHintDelay 0` lists them at once and `keyHintDelay .never`
turns them off. A config that sets none has the editor's 500
(`Loop.keyHintDelay`). A reload changes it with no restart. The editor
refuses the `setup` for a delay over a minute
(`Completion.Keys.keyHintDelayTooLong`) and for setting it twice. -/
def keyHintDelay (delay : Completion.Keys.Delay) : SetupM Unit := do
  if let .after ms := delay then
    if ms > Completion.Keys.longest then
      throw (Completion.Keys.keyHintDelayTooLong ms)
  ExceptT.lift (Program.request (port := setupPort) (.keyHintDelay delay))

/-- What a `setup` that sets the wheel's rows per notch to 0 is refused
with. -/
def wheelRowsZero : String :=
  "the wheel's rows per notch must be at least 1"

/-- Sets how many rows a notch of the mouse wheel scrolls, once the config
is installed: `wheelRows 1` scrolls one row a notch. A config that sets none
has the editor's 3 (`Loop.wheelRows`). A reload changes it with no restart.
A trackpad's pixels are not counted in notches, so it does not change them
(`Editor/Loop.lean`, "A wheel"). The editor refuses the `setup` for 0
(`wheelRowsZero`) and for setting it twice. -/
def wheelRows (rows : Nat) : SetupM Unit := do
  if rows == 0 then
    throw wheelRowsZero
  ExceptT.lift (Program.request (port := setupPort) (.wheelRows rows))

/-- Chooses the layout the frame's windows are arranged by once the config
is installed: master-and-stack with main's share, in percent, its side and
main's count (`layout (.masterStack { share := 60, side := .right })`),
monocle, which shows only the selected window (`layout .monocle`), or the
manual split layout (`layout Layout.manual`), fitted to the windows. A config that chooses
none has master-and-stack with main taking half on the left
(`Layout.default`). Any of them may be wrapped in edges, each giving the
windows docked at its side a strip of its size in percent
(`layout (.edge .left 25 Layout.default)`, the outermost cutting first). A
reload changes it with no restart. The editor refuses the `setup` for what
`Layout.problem?` finds, at any depth: a share above 100
(`Layout.shareTooLarge`), an edge above 100 (`Layout.edgeTooLarge`) and a
side given twice (`Layout.edgeTwice`); and for choosing the layout twice. -/
def layout (chosen : Layout) : SetupM Unit := do
  if let some problem := chosen.problem? then
    throw problem
  ExceptT.lift (Program.request (port := setupPort) (.layout chosen))

/-- Chooses when the tab bar is shown once the config is installed
(`Editor/TabBar.lean`): `tabBar .never`, `tabBar .always`, or
`tabBar .several`, the editor's own, while there are two tabs or more. A
reload changes it with no restart. The editor refuses the `setup` for
choosing it twice. -/
def tabBar (shown : TabBar.Shown) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.tabBar shown))

/-- Chooses where a session of completion at point lists its candidates
once the config is installed (`Completion.Placement`):
`atPointPlacement .minibuffer` in the minibuffer's place, as a prompt's
are, or `atPointPlacement .float`, the editor's own, in a float at the
region's start. A reload changes it with no restart. The editor refuses
the `setup` for choosing it twice. -/
def atPointPlacement (placement : Completion.Placement) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.atPointPlacement placement))

/-- Chooses whether a session of completion at point shows its chosen
candidate's documentation in a float beside its list once the config is
installed: `atPointDocumentation false` shows the list alone, and
`atPointDocumentation true`, the editor's own, shows the documentation
beside it. A reload changes it with no restart. The editor refuses the
`setup` for choosing it twice. -/
def atPointDocumentation (shown : Bool) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.atPointDocumentation shown))

/-- Adds `rule` to the display rules, after the ones made before it: where a
buffer a command shows goes, matched in order on its modes, its name and
the command that asked (`Editor/DisplayRules.lean`), for example
`displayRule { mode := some "notes", target := .edge .left }`. Nothing
about a rule is refused here: at install, a rule whose target the chosen
layout lacks is left out, and the echo area says so. -/
def displayRule (rule : DisplayRule) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.displayRule rule))

/-- Chooses the title bar the window opens with: `titleBar .standard` keeps
the system's standard title bar, above the content, in place of the themed
one, which shows the theme's paper under the window's title and buttons. A
config that chooses none has the themed title bar. It is read when the
window opens, once the start-up config has loaded, so a reload changes it
at the next start. The editor refuses the `setup` for choosing it twice. -/
def titleBar (style : Window.TitleBar) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.titleBar style))

/-- Chooses the base of a child's environment by name
(`Editor/Process/Environment.lean`): the base source registered under
`name` at `EnvironmentApi.BaseSource`, or the core's `inherited`, the base
when nothing chooses one. In config it is the choice; in a package, a
default, which config's choice overrides. A name no registered base answers
to refuses the config at reload, with a diagnostic that lists the bases
there are, and children keep the base they had. The editor
refuses the `setup` for choosing it twice. -/
def environmentBase (name : String) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.environmentBase name))

/-- What a `setup` that calls `processEnvironment` with `setting` is refused
with: the setting is gone, since a child's environment comes from the
packages' sources, and what replaces it, which names the mise package's
setting, `Mise.executable`. -/
def processEnvironmentGone (setting : Process.Setting) : String :=
  let advice :=
    match setting with
    | .inherited =>
      "to start children with the editor's own environment, leave the package `mise` out of the package set; its setting, `Mise.executable`, is gone with it"
    | .mise (some path) =>
      s!"to run mise at that path, call `Mise.executable \"{path}\"`, the setting of the package `mise`"
    | .auto | .mise none =>
      "the package `mise` looks for mise in the usual places itself; to run it at a path, call `Mise.executable`, its setting"
  s!"`processEnvironment` is gone: a child's environment comes from the packages' environment sources; {advice}"

/-- Kept only so that a config that still calls it elaborates and is then
refused, with a message that names what replaces it
(`processEnvironmentGone`): a child's environment comes from the packages'
sources (`EnvironmentApi`), mise's from the package `mise`. -/
def processEnvironment (setting : Process.Setting) : SetupM Unit :=
  throw (processEnvironmentGone setting)

/-- Turns auto-reload on, or with `false` off. With it on, a follow job
watches each file buffer's file, and a change on disk reloads a buffer with
no unsaved changes, or marks one with them (`Editor/Loop.lean`,
"Auto-reload"). It is off when config says nothing, and a command's choice
(`auto-reload-mode`, the ex names `autoread` and `noautoread`) decides over
it until the editor stops. A second call in one `setup` is refused, as a
second face of one name is. -/
def autoReload (on : Bool := true) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.autoReload on))

/-- Turns the search highlight on, or with `false` off: with it on, the
loop draws the last search's matches in `search-match` (Vim's `hlsearch`;
`Editor/State.lean`, "The search highlight"). It is off when config says
nothing, as Vim 9.1's is, and a command's choice (`search-highlight-mode`,
the ex names `hlsearch` and `hlsearch!`) decides over it until the editor
stops. A second call in one `setup` is refused, as a second auto-reload
is. -/
def searchHighlight (on : Bool := true) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.searchHighlight on))

/-- Turns `ignorecase` on, or with `false` off: with it on, a search folds
case unless its pattern says `\C` (Vim's `'ignorecase'`; `Editor/State.lean`,
"The search's case"). It is off when config says nothing, as Vim 9.1's is,
and a command's choice (`ignore-case-mode`, the ex names `ignorecase`,
`noignorecase` and `ignorecase!`) decides over it until the editor stops. A
second call in one `setup` is refused, as a second auto-reload is. -/
def ignoreCase (on : Bool := true) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.ignoreCase on))

/-- Turns `smartcase` on, or with `false` off: with it and `ignorecase` on, a
pattern with an upper-case letter keeps case (Vim's `'smartcase'`;
`Editor/State.lean`, "The search's case"). It is off when config says
nothing, as Vim 9.1's is, and a command's choice (`smart-case-mode`, the ex
names `smartcase`, `nosmartcase` and `smartcase!`) decides over it until the
editor stops. A second call in one `setup` is refused. -/
def smartCase (on : Bool := true) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.smartCase on))

/-- Sets how long a `:!` or a filter may run before its child is killed and
the echo area says so, in milliseconds: 30 000 when config says nothing
(`Shell.defaultTimeLimit`, `packages/shell/Shell.lean`). A reload changes it for
the next run. A second call in one `setup` is refused, as a second frame
padding is. -/
def shellTimeLimit (milliseconds : Nat) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.shellTimeLimit milliseconds))

/-- Sets how many entries the kill ring keeps: 120 when config says nothing
(`KillRing.defaultMax`, `Editor/KillRing.lean`). A push past it drops the
oldest entry. A reload changes it for the next push. A second call in one
`setup` is refused, as a second shell time limit is, and so is 0. -/
def killRingMax (entries : Nat) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.killRingMax entries))

/-- Sets how long a text parsed with a grammar goes unchanged after an edit,
in milliseconds, before it is parsed whole again: 500 when config says
nothing (`Highlight.defaultRefreshDelay`, `Editor/Highlight.lean`). An
edit's tree is the incremental reparse, and the whole parse once the text
is quiet makes it exact. A reload changes it from the next buffer whose
mode is entered, for every text. A second call in one `setup` is refused,
as a second shell time limit is. -/
def syntaxRefreshDelay (milliseconds : Nat) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.syntaxRefreshDelay milliseconds))

/-- Sets one level of indentation, and what `TAB` inserts, for every
buffer whose language's entry sets none: two spaces when config says
nothing (`Language.Indentation.shipped`, `Editor/Language/IndentUnit.lean`).
A buffer's own setting beats it. A reload changes it for every buffer. A
second call in one `setup` is refused. -/
def defaultIndentUnit (unit : Language.IndentUnit) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.defaultIndentUnit unit))

/-- Sets the columns a tab character reaches to, drawn and counted, for
every buffer whose language's entry sets none: 2 when config says nothing
(`Language.Indentation.shipped`, `Editor/Language/IndentUnit.lean`). A
buffer's own setting beats it. A reload changes it for every buffer. A
second call in one `setup`, or a width of 0, is refused. -/
def defaultTabWidth (columns : Nat) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.defaultTabWidth columns))

/-- Defines the language `language` (`Editor/Language.lean`): a buffer
opened from a file whose name it matches records it and is put in the
`code` mode, whose text is parsed and drawn as the language says. A
language of a shipped language's name (`Language.shipped`) replaces that
one whole; config's entries are matched before the shipped ones, in the
order config defines them. A reload's languages hold from the next file
opened. The editor refuses the `setup` for a language name defined twice,
and for a pattern no file name can be meant by or a tab width of 0
(`Language.problems`). -/
def defineLanguage (language : Language) : SetupM Unit :=
  ExceptT.lift (Program.request (port := setupPort) (.language language))

/-- Declares the grammar `name`, loaded from the native library at
`library`: its language exported under `symbol`, `tree_sitter_<name>` when
none is given; its queries read from `queries`, the directory `queries/`
beside the library when none is given; registered with `policy`, or
`whole` (`Editor/Language/Grammar.lean`). A language names it by `name`.
Refuses the `setup` for a symbol that registers another name and for a
library or query directory that is not absolute (`Language.Grammar.problem?`),
and for a name declared twice. -/
def defineGrammar (name : String) (library : System.FilePath) (symbol : Option String := none)
    (queries : Option System.FilePath := none) (policy : Option ReparsePolicy := none) :
    SetupM Unit := do
  let grammar := Language.Grammar.declare name library symbol queries policy
  if let some problem := grammar.problem? then
    throw problem
  ExceptT.lift (Program.request (port := setupPort) (.grammar grammar))

/-- Declares the grammar `name`, loaded on each platform of `libraries`
from the native library given for it, by the platform's name
(`darwin-aarch64`, `darwin-x86_64`, `linux-aarch64`, `linux-x86_64`;
`Language.Grammar.platformOf`), its queries read from `queries`, which has
no default; the symbol and the policy as `defineGrammar`'s. On a platform it
does not list, its registration is refused with a message naming the
platform, and its languages have no syntax tree. Refuses the `setup` for no
platform, a platform listed twice, a path that is not absolute, a symbol
that registers another name (`Language.Grammar.problem?`), and a name
declared twice. -/
def defineGrammarPerPlatform (name : String) (libraries : List (String × System.FilePath))
    (queries : System.FilePath) (symbol : Option String := none)
    (policy : Option ReparsePolicy := none) : SetupM Unit := do
  let grammar := Language.Grammar.declarePerPlatform name libraries queries symbol policy
  if let some problem := grammar.problem? then
    throw problem
  ExceptT.lift (Program.request (port := setupPort) (.grammar grammar))

/-- The message a workspace root is refused with when it is not absolute. -/
def relativeWorkspace (root : System.FilePath) : String :=
  s!"a workspace root must be absolute: {root}"

/-- Declares `root` a workspace root, of the project called `project` when
one is given, which then identifies it; otherwise the root is its own
project. A file under the root belongs to its workspace whatever git says,
the deepest root winning (`Editor/Workspace.lean`). Refuses the `setup` for
a root that is not absolute, and for a root declared twice. -/
def workspace (root : System.FilePath) (project : Option String := none) : SetupM Unit := do
  unless root.isAbsolute do
    throw (relativeWorkspace root)
  ExceptT.lift (Program.request (port := setupPort) (.workspace root project))

/-- The message a workspace lister is refused with when its program names a
relative path. -/
def relativeLister (program : String) : String :=
  s!"a workspace lister's program must be a bare name or an absolute path: {program}; run a script of the project's own as `sh` with the script as its argument"

/-- Declares the command that lists the files of the workspace whose root is
`root` (`packages/workspace/Workspace/Lister.lean`): `program` with `arguments`, run at
the root, its standard output the root-relative paths, one a line, or one
a NUL-ended record with `nul`. It is used in place of git's and the
fallback's, and of a lister its project declares. Refuses the `setup` for
a root that is not absolute, for a program that names a relative path,
which every process service refuses, and for a root given a lister
twice. -/
def workspaceLister (root : System.FilePath) (program : String) (arguments : Array String := #[])
    (nul : Bool := false) : SetupM Unit := do
  unless root.isAbsolute do
    throw (relativeWorkspace root)
  if Process.Command.namesRelative { program, directory := root } then
    throw (relativeLister program)
  ExceptT.lift
      (Program.request (port := setupPort)
        (.workspaceLister { scope := .root root, program, arguments, nul }))

/-- Declares the command that lists the files of every workspace of the
project identified by `project` (`packages/workspace/Workspace/Lister.lean`), as
`workspaceLister` does for one root; a root's own lister is used before
it. Refuses the `setup` for a program that names a relative path, and for
a project given a lister twice. -/
def projectLister (project : Project.Identity) (program : String) (arguments : Array String := #[])
    (nul : Bool := false) : SetupM Unit := do
  if Process.Command.namesRelative { program, directory := "/" } then
    throw (relativeLister program)
  ExceptT.lift
      (Program.request (port := setupPort)
        (.workspaceLister { scope := .project project, program, arguments, nul }))

end Editor
