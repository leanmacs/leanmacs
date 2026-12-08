# The headless mode

```sh
editor headless [--render] [--generate] [--state <dir>] [--data <dir>] [--resume <k>] [<sysroot> <olean dir>] <config dir> <script file>
```

**A restart** (`:restart`, `lean/Editor/Restore/Restart.lean`) hands the
session to a new process: the script's `restarted` waits until this run has
handed it over and stops the script here, the run prints `restart: the
session is handed over` (with ` (no launcher, so no fallback)` when no
launcher started it) and execs, and the next process restores the session
and runs the script from the line after that `restarted`, on the same
standard output. **`--resume <k>`** is how: a run hands the next its own
command line with `--resume` one more than its own, and a run started with
`--resume <k>` skips the script through its k-th `restarted`. Through the
app's launcher (`target/release/leanmacs --default <editor> -- headless …`,
`crates/editor-launch-std`) the restart has the launcher's fallback; run
directly it has none.

**The launch flags** come before `headless`, and only a launcher gives them:
`--launched-by <launcher>`, `--shipped <exe>`, `--restore <index>` (the
index a restart handed over, restored in place of the highest),
`--handed-over <record>` and `--failed <exe>`
(`lean/Editor/Restart/Launch.lean`). **`editor --probe`** alone prints
`probe: ok`, `launched-by <launcher>` (or `none`) and CoreFoundation's main
bundle, `bundle <path> identifier <id>` (or `bundle none`), and the
executable it is, `executable <path>`, and exits 0: a restart's probe, run
before it hands anything over, and how a check sees which executable a
launcher chose. A probe handed a hand-over record (`--handed-over`) removes
it, so a cold start under the launcher's watch leaves none.

**`--state <dir>`** names the state directory (`docs/design/lean-runtime.md`,
"As built, the state directory"): the run restores the session of the last
run that did not end cleanly from it before anything of the script, holding
the script's requests until the restore has finished, and journals unsaved
text to it as it changes (`lean/Editor/Restore.lean`). Without it the run
has none and keeps nothing. With one, a change to the session index waits
on the job clock to be written (`restore-write`), so a `join` after it is
preceded by an `advance` that fires the write.

**`--data <dir>`** names the data directory, where a user's package-set
build installs its editors (`docs/design/packages.md`, "User package
sets"). Without it the headless mode has none and never builds a package
set, so no script can reach a user's own. With one, a reload whose config
lakefile or manifest differs from the running editor's starts the job
`package-build`, whose output goes to the buffer `*package-build*`, and
the commands `package-install`, `package-remove` and `package-update` (ex
names of the same) edit the config's `lakefile.toml`. What the build
decides is held by `ModelTest.packageSetBuildChecks`, and the edits'
texts by config-test's `packageSetEditChecks`.

This is the editor with no window. It loads the config in a directory, runs
a script against it and prints what happened. It writes nothing into the
config directory unless it is given `--generate` ("A config directory",
below). `<sysroot>` is the Lean
toolchain's directory (`lean --print-prefix`) and `<olean dir>` the
directory of the core's `.olean` files
(`lean/.lake/build/lib/lean`). They are given both or neither, so three or
five paths are refused; from the build tree they are always given, and
every check of the gate gives them. Nothing is read from
the environment or the working directory.

**`<olean dir>` is a search path**: one directory, or several joined with
`:`, searched in order for the modules config is elaborated on. Outside a
bundle the editor then searches the directories the build that linked it
recorded beside it (`<editor>.oleans`, one a Lake package of its set;
`lean/Editor/ModuleLookup.lean`). Those modules are the editor's config
base: `Editor`, and then the entry module of each package of its set
outside the core ([packages.md](../design/packages.md), "The config base
of a set"), whose `.olean` files are in the package's own build directory.
So the core's directory alone is enough for an editor `mise run lean`
linked, and config may name a default package's declarations
(`Compile.cargoMode`, `ShippedThemes.themes`). An editor with no record
beside it, a copy or a relinked one, is given every directory:
`<core dir>:<package dir>`. With a directory missing, a reload is rejected
and the diagnostic says what to give. For a copy of the default set's
editor handed the core's directory alone:

```
reload 1: rejected
diagnostic: base:0:0: error: the base config is elaborated on could not be imported: unknown module prefix 'ShippedThemes'. The base is Editor, ShippedThemes.EditorPackage, Compile.EditorPackage, looked for in .lake/build/lib/lean, <sysroot>/lib/lean: no .olean file of ShippedThemes.EditorPackage, Compile.EditorPackage is there. Each package of the editor's set has an .olean directory of its own; an executable with no record of them beside it (<executable>.oleans) must be given every one, the core's and each package's, joined with `:` (--oleans, or the headless mode's <olean dir>)
```

The script then runs with no config, and the exit status is still 0: a
rejected reload is something to print, not a failure, unless the script
asks with `installed` (below).

The executable is the one `mise run lean` links from the default package
set, `packages/.lake/build/bin/editor`
([`building.md`](building.md)). The examples below are run in `lean/`, so
they name it `../packages/.lake/build/bin/editor`.

## From an app bundle

An executable at `<bundle>/Contents/MacOS/<name>` is in a bundle, whatever
the bundle is called, and finds its modules there when the two directories
are left out:

```
Leanmacs.app/Contents/MacOS/editor
Leanmacs.app/Contents/Resources/editor.oleans              the .olean directories, one a line
Leanmacs.app/Contents/Resources/lean/toolchain/            the Lean toolchain, whole
Leanmacs.app/Contents/Resources/lean/lean/.lake/build/lib/lean/                 the core's modules
Leanmacs.app/Contents/Resources/lean/set/shipped-themes/.lake/build/lib/lean/   a default package's
Leanmacs.app/Contents/Resources/lean/set/compile/.lake/build/lib/lean/          another's
```

`Contents/Resources/lean/toolchain` is a sysroot: the whole Lean
toolchain, so config in a bundled editor may import any module of `Init`,
`Std` or `Lean`, and a user's package-set build runs its `lake`. The
editor's `.olean` directories are the lines of the bundle's record,
`Contents/Resources/editor.oleans`, each relative to `Contents/Resources`:
the core's and each default package's own build directory, staged with
their sources, so the modules are shipped once and a build from the bundle
reads them as up to date. A bundle with no record has no `.olean`
directory. The bundle ships its package set at `Contents/Resources/lean/set`,
so with `--generate` a bundled editor creates `lean-toolchain` and a
`lakefile.toml` that requires that set. Two directories given on the
command line are used in place of the bundle's. Outside a bundle there is
no toolchain to fall back on, so two paths are refused, status 2, with
`editor: no Lean toolchain: give <sysroot> <olean dir> before the config directory, or run the executable from an app bundle; <olean dir> is a search path, directories joined with `:`, which must hold the core's and every package's of the editor's set unless the build recorded them beside the executable (<executable>.oleans)`
before the usage. The resolution is a pure function of the executable's
path and the record (`lean/Editor/ModuleLookup.lean`, pinned by
`ModelTest.moduleLookupChecks` and `ModelTest.headlessCommandLineChecks`),
and the executable's path is read from `IO.appPath`.

The `stage-bundle` binary (`editor_release::bundle`) lays out that bundle;
its tests (`crates/editor-release-std/tests/stage_bundle.rs`) hold what it
stages, and the gate runs no bundled editor. To stage one by hand, from
`lean/`, into a directory of your own:

```sh
lake -d ../packages query :editorShipped > <dir>/shipped
cargo run --quiet --locked -p editor-release-std --bin stage-bundle -- \
  <dir>/Leanmacs.app ../packages/.lake/build/bin/editor \
  "$(lean --print-prefix)" <dir>/shipped
```

On APFS the toolchain and the module files are cloned, so the stage costs
about 0.3 GB of disk, the editor and the launcher, and takes about 13 s.
The binary's `--closure` and `--roots` forms stage module files alone into
one directory, `Contents/Resources/lean/editor`, which they name in the
record; `mise run module-bench` uses them to measure what config may
import ([`lean-runtime.md`](../design/lean-runtime.md), "What config may
import, measured").

`mise run app` builds this layout for real, as `Leanmacs.app`
([`building.md`](building.md), "The app bundle"), and `mise run dmg-check`
runs its `--generate` from the packed image
([on-demand-checks.md](on-demand-checks.md), "The disk image, on
demand").

## Drawing it: `--render`

Without `--render` the display is a recorder: it keeps the scenes and
answers layout's questions with the display model's rule, and nothing is
drawn. With it, the display is the real binding over the library's layout
in cells of 8 by 16 pixels, bound to the library's headless render session:
a render loop on the CPU renderer, at each scene's size and a scale of 1,
which draws every frame published and keeps the frame journal. It is the
same editor loop the window mode runs; only the display and its drawing
differ. The scenes a script prints are the same either way. Three
directives read the drawing:

- **`agree`** asks the editor thread whether the last rows query about the
  focused view, at the anchor it was published with, answered the rows of
  the frame laid out of that scene: `agree view <id>: <n> rows asked from
  <anchor>, <m> in the frame: agrees`, or `…: disagrees: asked <rows>,
  frame <rows>`. The queries are the loop's own, made as it follows the
  cursor before each publish, and a scroll command's. Without `--render`:
  `agree: no frame`.
- **`idle`** waits until the editor thread has handled everything sent so
  far (a wait that publishes nothing) and the render loop is at rest (on
  the step that records the rest, never a poll); then the editor thread
  answers once more with nothing sent, and once the loop has rested again
  it prints what the loop drew and was handed between the two rests:
  `idle: <d> frames drawn, <s> frames submitted`. Both ends are rests, so
  the count is what a loop left alone was asked, fixed by events and never
  by a window of time: nothing should ask for a frame while nobody types,
  so both are 0. It paces a key too: the key's frame is drawn before the
  next is sent. It takes nothing after it: `idle <ms>`, the old windowed form, is
  refused, naming `idle`. Without `--render`: `idle: no render loop`.
- **`journal`** settles, waits for the loop to rest, and prints how many
  frames were presented since the last `journal` line, their
  `present - input` median, 99th percentile (nearest rank) and largest in
  microseconds, and the rows they rebuilt. Its numbers vary between runs,
  so it is for measuring (`mise run milestone-bench`), never for a
  fixture.

## A config directory

A config is a root, `init.lean`, and the config files it imports, directly
or through others, each a Lean module under `Config/`
([lean-runtime.md](../design/lean-runtime.md), "Config and reload"):

```
<config dir>/init.lean            the root: the one file whose `setup` is run
<config dir>/Config/Greet.lean    a config file: the module `Config.Greet`
<config dir>/lakefile.toml        read, never written without `--generate`
<config dir>/lean-toolchain       the same
```

- Every file writes its own header: `import Editor`, and `open Editor` to
  name the editor's declarations with no prefix. Nothing is imported or
  opened for it.
- A file may import a config file (`import Config.Greet`), a module of the
  editor's package set, and a module of `Init`, `Std` or `Lean`. An import
  of anything else rejects the reload, with a diagnostic at the import that
  names the module. When the directory's `lakefile.toml` requires the
  package that module belongs to, the diagnostic says the package set needs
  a rebuild: the headless mode reads the lakefile for that, and only reads
  it.
- A file under `Config/` that nothing imports is not read.
- Only the `setup` the root itself defines is run.
- A directory with no `init.lean` that holds `.lean` files directly in it is
  a config in the old form, files in byte order with no header. It is
  rejected with one diagnostic that names the files and
  `mise run config-migrate`, which converts it. When one of those files is
  `init.lean` but for case (`Init.lean`), the diagnostic instead names it
  and says to rename it to `init.lean`. A directory with neither is an
  empty config.

**`--generate`** lets the headless mode write into the config directory, as
the window mode does: before it elaborates anything, a reload creates the
directory's `lakefile.toml` and `lean-toolchain` when they are absent, and
never changes one that is there. The gate runs the headless mode on the
config directories checked in under `tests/` with no `--generate`, so none
of them is ever written to, and uses the option only on temporary copies
(the `window-host-generate` window scenario, and config-test's checks of
the generated lakefile).

## What config defines, and the script

Config defines commands and jobs, and a `setup` that registers them. The
fixture `tests/headless/config` is two files, `Config/Greet.lean`:

```lean
import Editor
open Editor

def greet : EditorM Unit := do
  let text ← createText "hello"
  append text ", world"

def count : Unit → JobM Nat := fun _ => do
  sleep 1
  return 42

```

and the root, `init.lean`, which imports it:

```lean
import Editor
import Config.Greet
open Editor

def setup : SetupM Unit := do
  command "greet" greet
  job "count" count fun n => discard <| createText s!"counted {n}"
```

The examples below leave the header out.

A command (`EditorM`) may change editor state and cannot wait. A job
(`JobM`) may wait, here for a millisecond, and cannot change editor state:
it runs in the background, and its result goes to the handler it was
registered with, which makes a command the editor runs. A job is not a
command, and a reload's report does not count it as one.

A command can start a job, by the name it is registered under, and hand it
arguments; a job that takes them is registered with `jobWith`. The command
does not wait: the job's result comes back later, as the command its
handler makes, here one that says the result in the echo area:

```lean
def double : List Argument → JobM Nat := fun arguments => do
  let [.nat n] := arguments | throw "double takes one number"
  sleep 1
  return 2 * n

def setup : SetupM Unit := do
  jobWith "double" double fun n => message s!"doubled to {n}"
  command "ask" (discard <| startJob "double" [.nat 21])
```

What else a command is written with (buffers, windows, selections, undo,
modes, messages) is the editor API, `lean/Editor/Api.lean`
(`docs/design/lean-runtime.md`, "The editor API").

A job can also load a file and save one, which a command cannot: it waits
for the library to do it. `File.load` takes an absolute path and the longest
file to load, in bytes, and answers the file's text, as a snapshot the job
holds, or why it was refused; the refusal is a value the job matches on.
The job's handler takes what was loaded into the editor's texts:

```lean
def openNote : Unit → JobM JobSnapshotId := fun _ => do
  match ← File.load "/home/me/note.txt" 1000000 with
  | .ok file => return file.snapshot
  | .error error => throw error.describe

def setup : SetupM Unit := do
  job "open" openNote fun loaded => discard loaded.toText
```

`File.save` writes a snapshot as a file, by a temporary file beside it and
a rename, and is told what to expect on disk: the stamp a load or the last
save answered, no file, or whatever is there. A save that finds another
file than it expects is refused, with what is there, and writes nothing.

Everything the editor ships is registered by a **package**: the headless
host is handed the packages of the executable's package set (each Lake
package of the set lists its own in its entry module, and the core's Lake
package lists none; the executable's
generated root passes them to it through `Editor.Main.run`) and registers
them in order as its loop
starts, before any config, each for the owner named after it
([lean-runtime.md](../design/lean-runtime.md), "Packages"). A reload never
replaces a package's commands, and config's command of a package's
command's name runs in its place. A package the host refuses is said on
stderr, in a line that starts `package: `, and skipped. "Compiled in",
below, means registered by one of those packages.

The editor ships two commands over those, compiled in, so they are there
with no config and `show` lists them before config's
(`packages/files/Files.lean`):

| Command | Does |
|---|---|
| `open-file` | Opens the file at the path that is its first argument in the window it is called with: it starts the job `load-file`, and when the file is loaded a buffer of its text, called by its base name, is shown there. A path a buffer already holds is shown at once. A file that is not there, or is refused for another reason, is said in the echo area, `cannot open <path>: <why>`, and the window shows what it showed. With no path it asks for one, with the prompt `Open file: `, whose text starts as the window's directory (its buffer's file's, else its workspace's root, else the working directory) and which lists that directory's entries, directories first, the directory typed so far listed again as it changes; and opens the answer, read as a typed path: a name that is not absolute under that directory, `~` under the home directory, which the headless mode does not know, and a restart after `//` or `/~/` as Emacs reads it. |
| `save-buffer` | Saves the buffer of the window it is called with to its file: it starts the job `save-file`, and when the file is written the echo area says `wrote <path>` and the buffer is no longer modified. A file that changed on disk since it was loaded is left as it is, and the echo area says `cannot save <path>: <why>`. With `true` as its first argument it writes whatever is on disk. |
| `reload-buffer` | Reloads the buffer of the window it is called with from its file: it starts the job `reload-file`, which loads the file and diffs it against the buffer's text off the editor thread, and the buffer then takes the file's text as one edit, with the cursor kept on the lines the diff kept, not modified, which one undo takes back. It is refused while the buffer has unsaved changes, saying `<name> has unsaved changes; :e! discards them`, unless its first argument is `true`. A text edited while the file loaded is reloaded once more, and then left, saying `<path> was edited while it reloaded; :e reloads it`. |
| `auto-reload-mode` | Turns auto-reload on with `true` first, off with `false`, and toggles it with neither, saying `auto-reload on` or `auto-reload off`. With it on, a job `follow-file` watches each file buffer's file, and another program's change reloads a buffer with no unsaved changes, or marks one with them `[changed on disk]` in face `mode-line.changed`, the mode line's `changed` segment. Off by default; config's `autoReload` in `setup` decides until a command does. How soon a change is shown, criterion 9's "within a second", is real time: it is measured by `mise run config-bench`'s auto-reload row, with its budget beside it, never pass or fail in a test. |
| `edit-file` | What the ex names `e` and `e!` run: a leading `true` is the force; a path opens it as `open-file` does; with none it reloads the window's buffer as `reload-buffer` does when that has a file, and otherwise asks for a path. |

`run <name>` hands a command no argument, so a script cannot give
`open-file` its path that way. Config's own command calls the operation
the command is written with, `Files.open view path`, as the fourth fixture
below does; `Files.save buffer` is the save. Or the script runs
`open-file` with no path, commits the path into the minibuffer and accepts,
as the fixture `open-file` does. While a load or a save is in flight the editor
goes on answering: what is typed meanwhile is handled first.

The default package `minibuffer` ships the commands that answer a
prompt, compiled in, and one mode (`packages/minibuffer/Minibuffer.lean`,
in the core until the features-as-packages roadmap's phase 4): every
command in the table below is that package's, and so are
`minibuffer-delete-backward`, `minibuffer-delete-to-start`,
`minibuffer-ask` and `minibuffer-candidates`. An editor built from a set
without it opens a prompt that nothing answers (`tests/empty-set`'s,
below). A command asks for a string with
`prompt label continuation initial`, which opens the minibuffer and
returns at once; `continuation` names the command that receives the
answer, as its first argument.

| Command | Does |
|---|---|
| `minibuffer-accept` | Accepts the open prompt: it is closed, the focus goes back to the window it was asked from, and the command the prompt named runs with the answer. The answer is the chosen candidate, when one is chosen, and otherwise the minibuffer's text. With no prompt open it says so in the echo area. |
| `minibuffer-cancel` | Cancels the open prompt: it is closed, the focus goes back, and the command it named does not run. With no prompt open it says so. |
| `minibuffer-next` | Moves the choice to the next of the candidates the open prompt has listed: from nothing chosen to the first, and from the last to nothing chosen. The minibuffer's text is not changed. With nothing listed it does nothing, and with no prompt open it says so. |
| `minibuffer-previous` | The same, backward: from nothing chosen to the last, and from the first to nothing chosen. |
| `minibuffer-insert` | Puts a candidate in the input: the chosen one, or the first listed when nothing is chosen, replaces the minibuffer's text, the bar at its end, and the prompt stays open. With nothing listed for the text it does nothing, and with no prompt open it says so. |

One more compiled command switches the theme (`packages/themes/Themes.lean`):

| Command | Does |
|---|---|
| `load-theme` | With a name as its first argument, makes the theme registered under it the theme in force, with no reload, and the next scene is drawn in it. With none it asks `Theme: `, with the registered themes' names as its candidates. A name nobody registered is said in the echo area, ``load-theme: no theme is registered as `<name>` ``, and changes nothing. The editor ships four themes, `default`, `solarized-dark`, `solarized-light` and `fairy-floss`; config registers more with `defineTheme` and names the one in force with `useTheme`. |

Two more run a command: any registered one by name
(`lean/Editor/ExecuteCommand.lean`), and any one a key reaches, by its keys
(`lean/Editor/BindingSearch.lean`):

| Command | Does |
|---|---|
| `execute-command` | With a name as its first argument, runs the command registered under it as a step of its own, with no argument, so a command that asks for its own asks in turn. A text that is no command's name runs the first command the style chosen for the category `command` lists for it; one nothing matches is said in the echo area, ``execute-command: no command matches `<text>` ``, and an empty one runs nothing. With none it asks `Command: `, with every registered command's name as its candidates, compiled ones first, each annotated with the keys that reach it in the asking view and the first of their descriptions, `SPC ., SPC f f  Find file`. |
| `search-bindings` | With a text as its first argument, runs the binding it names as its key would: the input scheme is fed the binding's keys from rest, and runs what they complete, so a Vim key gets no count and no register and changes the state as typing it does. A text that is no binding's exactly runs the first binding the style chosen for the category `binding` lists for it; one nothing matches is said in the echo area, ``search-bindings: no binding matches `<text>` ``, and an empty one runs nothing; keys that no longer complete anything are said, `<keys>: not bound`. With none it asks `Binding: `, with every key sequence the scheme reaches in the asking view whose binding runs a command as its candidates, each `<keys>  <command>`, annotated with its description. The default config binds it to `SPC ?`. |

The mode `minibuffer` is the major mode of the minibuffer's buffer. It
puts four of the commands on the keys the input scheme has for the roles
`activate`, `quit`, `next-item` and `previous-item`; under the Vim scheme,
where typing in the minibuffer is text, they are on `<Enter>`, `<Escape>`,
`C-n` and `C-p`, and `<Tab>` runs `minibuffer-insert`, as Doom's vertico
binds them. Shift with `<Tab>` is not bound there. `<Enter>` on a chosen
candidate that is a directory goes into it, the prompt still open.

A prompt may be asked with candidates, from completion sources given as
values or registered by name with `defineSource`
(`prompt label continuation initial (sources := [.named "picks"])`). The
scene's `status` line of the minibuffer's view is the prompt's label alone,
in the face `minibuffer.prompt`, and the candidates are a view of their
own, printed after it: the candidate list, a text view with no selection,
one candidate a line, best first, at most ten, with its `decorations` line.
Each row is in the face `minibuffer.candidate`, the chosen one's in
`minibuffer.chosen`, and over it the ranges the typed text matched in
`minibuffer.match`, an annotation in `minibuffer.annotation`, and a group's
header in `minibuffer.group`. Once the list has shown rows it stays in the
scene while the prompt is open, with fewer lines, or none, when typing
cuts the matches: the minibuffer's place grows and never shrinks. Its view
takes a view id the first time it is drawn, so every view made after it
has one more.

And it ships evil, compiled in (`packages/evil/Evil.lean` and the modules
beside it): the commands the Vim scheme's keys run, so the editor moves,
edits, undoes, repeats and scrolls with no config.

| Command | Keys | Does |
|---|---|---|
| `move` | `h j k l w b e W B E 0 ^ $ g g G`, each after a count | Moves the cursor by the motion the key names, as Vim does; in a visual state it moves the selection's head. |
| `insert`, `append`, `insert-line-start`, `append-line-end` | `i`, `a`, `I`, `A` | Run by its key, begins an insert: before the cursor, after it, at the line's first character that is not a blank, at the line's end. Run by its name it begins none (below). |
| `self-insert` | A key that prints, in insert state and in the minibuffer | Inserts what the key prints at the cursor. Everything typed until `<Escape>` is one step of the history. |
| `normal` | `<Escape>` | Run by its key, returns to normal state. From insert state the cursor steps back one character. Run by its name it leaves the view in the state it is in (below). |
| `visual`, `visual-line` | `v`, `V` | Run by its key, enters a visual state: a motion then extends the selection, by characters or by whole lines. Run by its name it enters none (below). |
| `operate` | `d`, `c`, `y`, each with a motion (`d w`, `c 2 e`), typed twice (`d d`), or in a visual state | Deletes, changes or yanks what the motion, the lines or the selection covers, as Vim does, into the unnamed register and onto the kill ring, where `"0`, `"1` to `"9` and `"-` read it (below). `c` then begins an insert. An operator whose motion cannot be made (`d j` on the last line) gives up: nothing changes, and the echo area says `operate: down cannot move`. Where the motion moved before it failed (`d 3 b` that reaches an empty first line with a step left over) the cursor is left where the motion got to, nothing else changes, and the command is printed as having broken off. |
| `delete-char` | `x` | Deletes the character under the cursor, or a count of them, into the unnamed register and onto the kill ring, as a small deletion (`"-`). |
| `put-after`, `put-before` | `p`, `P` | Puts the register named (`"1p`), the unnamed one with none, after or before the cursor, or below or above the line when the register holds whole lines. With nothing to put it gives up; an unset letter register says `E353: Nothing in register <name>`. |
| `open-below`, `open-above` | `o`, `O` | Opens an empty line below or above the cursor's line and begins an insert on it. |
| `undo`, `redo` | `u`, `C-r` | Undoes or redoes one step of the buffer's history, or a count of them, and puts the cursor where it was before the change, or where the change left it. |
| `repeat` | `.` | Makes the last change again at the cursor, with the text typed in it. A count before `.` replaces the change's count. It runs the command that is registered under the change's name when `.` is pressed, so config's command of that name is what it replays. Run by its name, which hands it no change, it gives up. |
| `scroll-down`, `scroll-up` | `C-d`, `C-u`, in normal state and the visual states | Scrolls the view and moves the cursor by half the rows the view fits, or by a count of rows. The cursor keeps its column. At the text's end the last row stays the last row shown and the cursor goes on to the last line. |
| `scroll-page-down`, `scroll-page-up` | `C-f`, `C-b` | The same, by the rows the view fits, or a count of that many. |
| `pointer-set-cursor` | `<PrimaryPress>`, a click of the primary button (`pointer press primary …`) | Focuses the window clicked and puts its cursor at the click: on the line's last character past its end in normal state, after it in insert state, which it keeps, and ending a visual selection in normal state. It cancels a count or an operator typed before it, records no jump, keeps no wanted column and is no change `.` repeats. Run by its name, with no click, it gives up. |
| `wheel-scroll-down`, `wheel-scroll-up` | `<WheelDown>` and `<WheelUp>`, a turn of the mouse wheel or a trackpad's scroll (`wheel lines …`, `wheel pixels …`) | Scrolls the window under the pointer, which keeps the focus where it was, by the rows the wheel turned: three a notch, or config's `wheelRows`, and a trackpad's pixels in rows of the default face's line height. Its cursor stays unless the scroll leaves it outside the scroll margin; then it is pulled to the nearest row that holds the margin, at its own x, and rested by the state's rule. At the text's start going up, or where its last row is shown going down, nothing changes. It cancels a count or an operator typed before it, and is no change `.` repeats; in insert state it restarts the change. Run by its name, with no wheel, it gives up. |
| `scroll-line-to-top`, `scroll-line-to-center`, `scroll-line-to-bottom` | `z t`, `z z`, `z b` | Scrolls the view so that the cursor's row is the first row shown, the middle one or the last. The cursor does not move. |
| `kill-line` | `C-k`, in insert state (the default package `kill-ring`) | Emacs's `kill-line`: kills from the cursor to the line's end, or, with only blanks left there, the blanks and the line break, onto the kill ring, labelled `kill-ring.kill`; with a count, through that many line breaks. Directly after a kill it adds to the newest entry instead of pushing, so two in a row leave the line and its break as one entry. It then writes the newest entry to the in-process clipboard, the whole entry after an append. At the text's end it says `kill-line: end of buffer`. |
| `kill-region`, `kill-ring-save` | None: run by name (`run kill-region`, or through the command prompt) | Kill the selection, as the scheme reports it, onto the kill ring, `kill-region` deleting it and `kill-ring-save` leaving the text and the selection as they are; after a kill they add to its entry, and then write the newest entry to the in-process clipboard. In a visual state the view stays in it. With no region selected they say `no region is selected`. |
| `yank`, `yank-pop` | `C-y`, `M-y`, in insert state (the default package `kill-ring`) | Emacs's `yank`: first takes in a text another command wrote to the in-process clipboard unnoted, pushing it labelled `kill-ring.clipboard` (never a text the editor wrote or took in itself), then inserts the kill ring's entry yanking reads at the cursor, the cursor after it; on an empty ring it says `yank: kill ring is empty`. Directly after a `yank` or a `yank-pop`, `yank-pop` replaces the text just inserted with the entry one older, wrapping from the oldest to the newest, each as an undo step of its own; after any other command it changes nothing and says `yank-pop: previous command was not a yank`. |

**Scrolling needs a frame with a height.** The headless frame is made 0 by
0, and a view of no height shows no row: there no view follows its cursor,
every scene prints `scroll 0`, and the seven scroll commands do nothing and
say nothing. A script gives the frame a size with `resize` (below). The
display is then a recorder that lays text out in cells 8 pixels across and
16 down, so `resize 640 480` is a view of 80 columns and 30 rows. From
then on, before each scene, a view whose cursor is not among the rows it
shows has its scroll anchor moved just far enough to show it, and the
`scroll` of its `view` line is the anchor's byte offset. A command sets
how many rows are kept round the cursor with `setScrollMargin`
(`lean/Editor/Api.lean`); no command that ships sets it, and it is 0.

`j` and `k` need no frame size. They ask the recorder about a line laid
out unwrapped, so they aim for the display column in a frame of 0 by 0
too: on the recorder a tab reaches to the next multiple of 8 cells and a
wide character is two cells.

**Registers.** A yank and a deletion set the unnamed register and push
the same text onto the kill ring. `"` and then `+` before an operator,
`x`, `p` or `P` names the clipboard: the headless host has no window
system, so it keeps a clipboard of its own in the process, which starts
holding no text and which no other program sees. What one command writes
there the next reads. The kill commands write the same in-process
clipboard, and `C-y` reads it (the table above). `"0`, `"1` to `"9` and `"-` are built, and read the
kill ring: `"0` the last yank, `"1` to `"9` the last deletions Vim
numbers (of whole lines, of text holding a line break, or made with `%`,
`(`, `)`, `` ` ``, `/`, `?`, `n`, `N`, `{` or `}`), newest first, and
`"-` the last deletion within one line. A yank or a deletion that names
one of them acts as one that names none. `"a` to `"z` and `"A` to `"Z`
are built: a lowercase letter replaces its register, an uppercase one
appends to the lowercase letter's (line-wise when either text is), the
unnamed register then holds the whole letter register, and the kill ring
gets what was taken; a named yank is not `"0` and a named deletion within
one line not `"-`, but a named numbered deletion is still `"1`. A put
from a letter never set says `E353: Nothing in register a` in the echo
area and changes nothing. Any other register name gives the command up.

The fixture `packages/evil/tests/headless/registers/` holds six scripts
on a config that registers nothing, run stepped by `mise run ffi-test`,
each printing exactly the `<x>-expected` beside it.
`numbered-script` types four lines, presses `dd` three times from the
first, then `"1p`, `"2p` and `"3p`, and its scenes show the third, second
and first lines deleted put below `end` in turn.
`yank-zero-script` types `one two` and `line`, yanks the first word with
`yw`, deletes the second line with `dd`, and shows `"0p` putting the word
and `"1p` the line. `small-delete-script` types `abc` and `line`,
deletes the second line with `dd` and the first character with `x`, and
shows `"-p` putting the character and `"1p` still putting the line.
`named-script` types `one two`, yanks the first word with `"ayw` and
shows `"ap` putting it after the cursor. `append-script` types `ab` and
`cd`, yanks the first line with `"ayy`, appends the second with `"Ayy`,
and shows `"ap` putting both lines below the last. `unset-script` types
`ab` and shows `"ap` changing nothing, the echo area saying
`put-after: E353: Nothing in register a`.

**A Vim state is entered by a key, not by a command.** The Vim scheme
enters the state when a key bound to it completes, and the command that
key runs then gives the selection the shape of the state the view is now
in. So `normal`, `visual`, `visual-line`, `insert`, `append`,
`insert-line-start` and `append-line-end` enter a state only when a key
that enters it runs them:

- `run <name>` of one of the seven prints `run <name>: ok` and enters no
  state: the view's status line names the state it was in, the next key
  is looked up in that state's keymaps, and the echo area says nothing.
  In normal state `run insert` leaves the cursor where it is, and a
  `commit` after it is still dropped.
- The command still reshapes the selection, for the state the view is
  in. In normal state `run append` moves the cursor one character on,
  `run append-line-end` to the line's last character and
  `run insert-line-start` to its first character that is not a blank,
  which is where each insert would begin, rested as normal state rests a
  cursor.
- A key that config binds to one of these names (`bindKey "C-c i"
  "insert"`) enters no state either: a binding to a command's name runs
  the command and leaves the scheme's state as it was.
- A script enters a state with `key`: `key i KeyI -`, `key <Escape>
  Escape -`, `key v KeyV -`.

Why the command cannot do it, or say that it did not, is in
`docs/design/keymaps-and-modes.md`, "What a scheme reports of a view".

And it ships the ex command line, compiled in (`packages/ex/Ex.lean`): a
prompt labelled `:`, whose answer is run as a named ex command.

| Command | Does |
|---|---|
| `ex` | Opens the ex line: a prompt labelled `:`. When it is accepted, the line's first word is looked up as an ex name and the command it is bound to runs, with the rest of the line as its first argument if the name takes one. The Vim scheme's `:` key runs it. With a string as its first argument it runs that line with no prompt. |
| `quit` | Asks the editor to quit. It is refused while a buffer that holds a file has unsaved changes, and says `quit: <name> has unsaved changes`. A buffer with no file, the scratch buffer among them, never blocks it. While a save is in flight the editor quits once that save's result has been delivered. |
| `save-and-quit` | Saves the buffer of the window it is called with, as `save-buffer` does, and asks the editor to quit if the save started. The quit waits for the save. |
| `reload-config` | Asks for the config to be reloaded, as the `reload` directive does. It says nothing: the reload's report is printed. |

And it ships the buffer commands, compiled in (`packages/buffers/Buffers.lean`),
which the ex names `b`, `ls` and `bd` run.

| Command | Does |
|---|---|
| `switch-buffer` | Shows another open buffer in the window it is called with: the buffer of exactly the name that is its first argument, or else the first of the open buffers' names, in the prompt's order, that the style of the category `buffer` matches it with (the best fuzzy match by default). With no string it asks, with a prompt labelled `Buffer: ` whose candidates are the open buffers' names, most recently used first and the window's own buffer last. Nothing matching says `switch-buffer: no buffer matches <text>`. |
| `list-buffers` | Shows a buffer called `buffer-list` (`buffer-list<2>` and so on where another buffer, such as a file's, has that name), with no file, whose text lists the open buffers, most recently used first: `+` for one with unsaved changes, its name, and its path for a buffer with a file. A later list replaces the text. |
| `close-buffer` | Closes the buffer its first argument names, or the window's buffer: every window that showed it shows the most recently used buffer left, and closing the last leaves an empty `scratch`. It is refused while the buffer holds a file and has unsaved changes, and says `close-buffer: <name> has unsaved changes`; and while a save of the buffer is in flight, saying `close-buffer: <name> is being saved; try again when it is written`. |

| Ex name | Runs | Takes |
|---|---|---|
| `w` | `save-buffer` | Nothing |
| `w!` | `save-buffer` with `true` | Nothing: writes the buffer over whatever the file on disk is |
| `e <path>` | `edit-file` | The rest of the line, whole, as the path. With none it reloads the window's file, refused while the buffer has unsaved changes; on a buffer with no file it asks for a path |
| `e! <path>` | `edit-file` with `true` | As `e`, but with none the reload discards unsaved changes, as one step `u` undoes |
| `autoread` | `auto-reload-mode` with `true` | Nothing: turns auto-reload on |
| `noautoread` | `auto-reload-mode` with `false` | Nothing: turns it off, ending every follow job |
| `q` | `quit` | Nothing |
| `wq` | `save-and-quit` | Nothing |
| `reload` | `reload-config` | Nothing |
| `b <buffer>` | `switch-buffer` | The rest of the line, the buffer's name or a pattern. With none it asks for one |
| `ls` | `list-buffers` | Nothing |
| `bd <buffer>` | `close-buffer` | The rest of the line, a buffer's name. With none it closes the window's buffer |

- A line is its first word and the rest. White space round the line and
  after the name is dropped; the rest is one argument, spaces included.
  An empty line runs nothing.
- A name nobody bound says `<name>: not an ex command` in the echo area,
  and an argument for a name that takes nothing says
  `<name>: takes no argument`. The editor goes on. So `w!` and `:w` are
  unknown names: `!`, ranges and a leading colon are not read.
- The command a line runs is run like any command: what became of it is
  in the echo area under its own name.
- An accepted line is three commands, one after the other, each followed
  by a scene: `minibuffer-accept`, `ex` with the line, and the bound
  command.
- A script runs a line with `run ex`, a `commit` of the line and `key
  <Enter> Enter -`, as the seventh fixture below does.

`setup` binds an ex name to a command's name with `exCommand`, by default
taking nothing:

```lean
def setup : SetupM Unit := do
  commandWith "greet-named" greetNamed
  exCommand "greet" "greet-named" (takes := .text)
```

Config's binding of a name the editor ships, `w` say, runs in its place
until a reload drops it. A name that is empty or holds white space is
refused, and so is a `setup` that binds one ex name twice. `show` does not
list ex names.

Every default key of the Vim scheme names a command the editor ships. A
key that config binds to a name nothing registers says
`<name>: no such command` in the echo area.

A `setup` registers each command name and each job name once. One that
registers a name twice is rejected, like a file that does not elaborate.

`setup` also binds key sequences to command names, written as key strings
(`C-c s`, `<Escape>`; the table in `docs/design/keymaps-and-modes.md`, "Key
strings"):

```lean
def setup : SetupM Unit := do
  command "greet" greet
  bindKey "C-c g" "greet"
```

A key string that is not keys, or names none, is refused, and so is a
`setup` that binds one sequence twice. A binding to a name nothing
registers is accepted, and says `<name>: no such command` when the key
runs. A reload replaces config's bindings with the new config's; one that
is rejected keeps them.

A script is one directive a line. Blank lines and lines that start with `#`
are skipped.

**Headless time is fake.** The headless mode's job clock, which every job's
wait, every time limit and the pause of completion at point wait on, is a
fake clock: real time never moves it, and the script moves it with
`advance <milliseconds>`. So a job that sleeps ends only once the script
advances past its sleep, and a pause fires only when a script advances, and
saved outputs stay deterministic. An `advance` waits for a wait due within
its milliseconds before it moves the clock, so `advance 1` after `spawn
count` cannot move the clock before `count` is in its sleep. `idle` waits
for the render loop's rest, which is the render thread's and not the job
clock's, on the rest itself and never for a time. The window mode keeps the real
timers.

| Directive | Does |
|---|---|
| `reload` | Asks for the config to be reloaded. Elaboration runs in the background, and the editor goes on answering. The command `reload-config`, and so the ex line `reload`, asks the same. |
| `settle` | Waits until everything asked so far has been handled and no reload is running: for the reload's end. Its 30 seconds are a hang guard: a settle that reaches them says the hang once on stderr and fails the run, so the headless mode never hangs. |
| `settle <milliseconds>` | As `settle`, with that many milliseconds as its guard in place of 30 seconds, and a failure names that many. A directive's own bound becomes a hang guard named for it (`HangGuard.on "the settle" <milliseconds>`, and so "the join", "the index's write" and "the restart" for `join`, `indexed` and `restarted` with seconds). It is for a fixture whose cold reload is known to be slow, with the reason beside it in the script. Anything but one number is refused. |
| `run <name>` | Runs the command registered under that name, through the editor loop, as a key would: with the focused window, guarded against the interrupt key, and rolled back if it does not run to its end. It is no key, so the input scheme's state is as it was: a command that a key enters a Vim state with enters none (the table of evil's commands, above). |
| `spawn <name>` | Starts the job registered under that name. It runs in the background, and the editor goes on answering. |
| `join [<seconds>]` | Waits until everything asked so far has been handled and no job is running, or until the editor is idle with a job still running, which fails the run at once (`the join on line N of the script found the editor idle with a job still running`): a job that sleeps on the clock no `advance` moves. Its 30 seconds, or the seconds given, are a hang guard, said once and failing the run: a package-set build takes longer than 30 seconds. With seconds, the editor thread's answer is guarded by them too, as a `settle <milliseconds>`'s is, and a failure names them, in milliseconds. |
| `advance <milliseconds>` | Moves the headless mode's job clock on by that many milliseconds, once it holds a wait due within them, completing every wait then due: a job's sleep, a time limit, the pause of completion at point. It sends nothing to the editor thread that shows and prints nothing, so a scene count is unchanged by it. One that finds the editor idle with no wait due within the time stalls the run at once, saying `the advance on line N found the editor idle with no wait due within M ms on the clock`. Its 30 seconds are a hang guard only. Anything but one number is refused. |
| `show` | Prints the commands, the texts and the stores. |
| `journalled` | Waits as `settle` does, then, for up to 30 seconds, until the library's file service holds no request: the session journal's writes, which nothing else waits for, are then on disk. |
| `indexed [<seconds>]` | Waits as `settle` does, then until the session index is written: no write or save of it running, no job running but those the script started with `spawn`, and the library's file service holding no request. Each round ends on an event or at idle, publishing nothing (`Wait.Kind.indexed`). Each write of the index waits on the job clock (`Restore.writeDelay`), and a job that ends can start another, so at idle with a write in its sleep and no other job running it moves the clock past the write's delay and waits again: what the jobs changed is then in one write, and the scene count is the same from run to run. At idle otherwise, a background job asleep on the clock no `advance` moves, it fails the run at once (`the join or indexed on line N of the script found the editor idle with a job still running`). It needs no `join`, so a script with a long job of its own running can wait for the index. Its 30 seconds, or the seconds given, are a hang guard; with seconds, a failure names them, in milliseconds. |
| `workspaces` | Prints the workspace table: `workspace <label> at <location>:` and each value of its store as ` <name>=<value>`, a line for each workspace; then `project <name>:` and its values, for each project; then `unscoped:` and the values of the store of the buffers outside any workspace. |
| `installed` | Waits as `settle` does, then fails the run at once, with status 1, unless the last reload that finished installed its config (`the installed on line N of the script found the config not installed: …`): a rejected reload, or none finished. For a script whose run must not pass on a config that did not load, as the benchmarks' (`tests/bench/generate`, `tests/headless/bundle`). Anything after it is refused. |
| `highlights` | Waits as `settle` does, then for the library to deliver the tree of the snapshot the focused view of the last scene shows (`Progress.focused`), a wait in the library, never for time, then has the editor thread print `highlights <view>: <face> <start>..<stop> …`: the captures over the whole text of the view's buffer's highlights query (its resolved tree's), each capture's face by the mode's mapping, faceless ones left out (`Highlight.capturedFaces`). It prints `highlights <view>: none` for a buffer with no syntax tree or a text the library has not attached, which it does not wait for, and `highlights: no focused view` when the last scene has none (or none was published) and `highlights: the focused view's snapshot is not published` when the table of snapshots holds none of its id, each in place of the faces. An attached text whose tree is not delivered within the run's patience is a hang: its hang line, with the line number, and the run fails (`Failure.undelivered`). The library tells these apart, never the time a wait took. Anything after it is refused. Its subject is the library's real parse, so a fixture whose script holds it is refused stepped; the install check reads it (`on-demand-checks.md`, "A package's grammar, installed, on demand"). |
| `abort` | Ends the process at once with the status 134 and no shutdown, as an abort would, once what was printed is flushed: no job is cancelled and no file request waited for. It is not the signal SIGABRT, which on a macOS desktop raises the crash reporter. |
| `restarted [<seconds>]` | Waits, for up to 30 seconds, or for up to the seconds given, until the loop has ended with the session handed over (a `:restart` the script asked for): the script stops in this process, which prints `restart: the session is handed over`, shuts down and execs the plan. The next process, started with `--resume`, runs the script from the line after. With no hand-over within the wait, the run fails, naming the line, and with seconds, them, in milliseconds. |
| `key <logical> <physical> <modifiers>` | Sends a press of a key, with no text, as the window would report it: through the library's window input, in order with what was asked before. `<logical>` is one character (`a`), `SPC` for the space character `" "` (what a window reports for Space, as the key notation writes it), or a named key in angle brackets (`<Escape>`, a W3C UI Events `key` name; `<Space>` is the named key, not the character); `<physical>` is a W3C UI Events `code` (`KeyA`) or `-`; `<modifiers>` is `shift`, `control`, `alt` and `super` joined with `+`, or `-`. The editor prints `key arrived:` with the three. The editor loop steps the key through its input scheme, and runs the command a completed sequence is bound to. |
| `pointer <action> <button> <x> <y> <modifiers>` | Sends a pointer event as the window would report it, the same way as `key`. `<action>` is `press`, `drag` or `release` (a wheel is refused, naming the three and the `wheel` directive); `<button>` is `primary`, `secondary`, `middle`, `back`, `forward` or a number; `<x>` and `<y>` are whole numbers of the frame's physical pixels; `<modifiers>` are as `key` takes them. The editor prints `pointer arrived:` with the event. A primary press over a window's text is stepped through the input scheme as the key `<PrimaryPress>` for that window, and the command it is bound to runs there with the position under the pointer; every other pointer event changes nothing (`lean/Editor/Loop.lean`, "A pointer press"). |
| `wheel <lines\|pixels> <dx> <dy> <x> <y> <modifiers>` | Sends a wheel as the window would report it, with no button, the same way as `key`: in `lines`, a mouse's notches, or `pixels`, a trackpad's, by `<dx>` across and `<dy>` down, each a signed decimal (an optional `-`, digits, and an optional `.` and digits), a negative `<dy>` bringing later rows into view; at `<x>` and `<y>`, whole numbers of the frame's physical pixels; with `<modifiers>` as `key` takes them. A unit that is neither, a delta that is no signed decimal and a bad modifier are refused, each naming what it expects. The editor prints `pointer arrived: wheel <lines\|pixels> <dx>,<dy> - <x>,<y> <modifiers>`. A wheel over a window that turns a whole row is stepped as `<WheelDown>` or `<WheelUp>` for that window, and the command it is bound to runs there with the rows (`lean/Editor/Loop.lean`, "A wheel"). |
| `commit <text>` | Sends the rest of the line, trimmed, as an input method's composition would end with it, the same way as `key`. The editor loop inserts it at the focused window's cursors where the view takes typed text: under the Vim scheme, in insert state and in the minibuffer. In normal state it is dropped. A `commit` with no text is refused. |
| `resize <width> <height>` | Sends a resize of the frame to that many physical pixels across and down, at a scale of 1, the same way as `key`. The next scene's frame has that size and its views are laid out in it. Anything but two numbers is refused. Until a script resizes, the frame is 0 by 0, no view shows a row, and nothing scrolls (above). |
| `scene` | Prints the last scene the editor loop published: the frame, then each view and the text its snapshot holds, then, for a view that has any, a line `decorations <view>: <face> <start>..<stop> ...` (its decorations: the matches of the last search in `search-match` while the search highlight is on, its buffer's spans and links), and after each view its status line: the mode line's left fields, then ` \| ` and its right ones, each with its face, its text and its padding. Under the default order that is the view's Vim state as a badge, its buffer's name, a modified mark while the buffer is modified, a changed mark while a check has found its file changed on disk, and the directory its file was opened in, then its line:col and its position. While a prompt is open the minibuffer's view is printed after the windows', with the prompt text as its status line. |
| `published` | Prints `published <n>`: how many scenes the editor loop has published so far. A scene line carries no count. After every event once a frame exists a scene is published, so the count says how many events there were, but a library parse, a Rust poster, a real-time watch or the render loop post from outside idle, in one delivery or two depending on the run. Write `published` only where no scene before it came from such a source, as `scene-script`, `ex` and the shipped themes' `themes` fixture do; pin what was published (`scene`), not how many times, everywhere else. Anything after it is refused. |

With the fixture the gate uses (`tests/headless`):

```console
$ cd lean
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/config ../tests/headless/script
reload 1: installed, 2 files, 1 commands
run greet: ok
run missing: no such command
commands: ex quit quit-buffer save-and-quit reload-config toggle-fullscreen minimise-window window-split window-split-vertically window-new window-close window-quit window-only window-focus-left window-focus-down window-focus-up window-focus-right window-focus-next window-focus-previous window-focus-top window-focus-bottom window-focus-last window-exchange window-rotate window-rotate-back window-balance window-taller window-shorter window-wider window-narrower window-zoom window-promote window-demote window-main-more window-main-fewer window-edge-left window-edge-bottom window-edge-top window-edge-right window-float tab-new tab-close tab-next tab-previous tab-switch tab-rename tab-move-right tab-move-left tab-select-1 tab-select-2 tab-select-3 tab-select-4 tab-select-5 tab-select-6 tab-select-7 tab-select-8 tab-select-9 restore-modes restart restart-abandon package-install package-remove package-update package-build-started package-build-output move normal visual visual-line insert append insert-line-start append-line-end self-insert replace-state replace-self-insert replace-delete-backward operate select-object delete-char put-after put-before replace-char invert-char increment-number decrement-number open-below open-above undo redo repeat scroll-down scroll-up scroll-page-down scroll-page-up scroll-line-to-top scroll-line-to-center scroll-line-to-bottom scroll-line-to-top-first-non-blank scroll-line-to-center-first-non-blank scroll-line-to-bottom-first-non-blank scroll-line-down scroll-line-up insert-delete-backward insert-delete-word-backward insert-newline insert-tab insert-left insert-right insert-up insert-down clipboard-cut clipboard-copy clipboard-paste select-all jump-backward jump-forward set-mark pointer-set-cursor wheel-scroll-down wheel-scroll-up search-highlight-mode hide-search-highlight ignore-case-mode smart-case-mode load-theme open-file save-buffer edit-file reload-buffer auto-reload-mode switch-buffer list-buffers close-buffer set-tab-width set-indent-unit workspace-current find-file-in-workspace find-file-in-project find-file-in-another-workspace project-buffer-switch project-buffers project-forget project-switch project-switch-tab project-switch-split project-switch-split-vertically project-search project-search-found project-search-symbol project-search-visit working-set-add working-set-open working-set-visit working-set-remove working-set-note working-set-refresh shell-command shell-filter keyboard-quit transient-open transient-recompute transient-infix transient-option transient-suffix transient-quit transient-save transient-help vc-status vc-status-refresh vc-status-visit vc-status-toggle vc-status-stage vc-status-unstage vc-status-discard vc-status-discard-confirm vc-status-next vc-status-previous vc-status-parent vc-dispatch vc-show vc-stage-hunk vc-unstage-hunk vc-commit vc-commit-accept vc-commit-abort vc-commit-help vc-commit-amend vc-commit-reword vc-commit-extend vc-commit-fixup vc-commit-squash vc-commit-fixup-pick vc-commit-transient vc-fetch-upstream vc-fetch-elsewhere vc-fetch-all vc-fetch-pick vc-fetch-transient vc-pull-upstream vc-pull-transient vc-push-upstream vc-push-elsewhere vc-push-pick vc-push-transient vc-branch-checkout vc-branch-create-checkout vc-branch-create vc-branch-rename vc-branch-delete vc-branch-set-upstream vc-branch-pick vc-branch-delete-force vc-branch-transient vc-stash-both vc-stash-index vc-stash-worktree vc-stash-apply vc-stash-pop vc-stash-drop vc-stash-message vc-stash-drop-confirm vc-stash-transient vc-worktrees vc-worktrees-refresh vc-worktrees-visit vc-review vc-review-refresh vc-review-keep vc-review-revert vc-review-since vc-log vc-log-visit vc-log-refresh vc-blame vc-blame-visit vc-gutter-moved minibuffer-accept minibuffer-cancel minibuffer-next minibuffer-previous minibuffer-insert minibuffer-delete-backward minibuffer-delete-to-start minibuffer-ask minibuffer-candidates minibuffer-history-older minibuffer-history-newer execute-command search-bindings compile compile-command recompile compile-confirm kill-compilation compilation-output next-error previous-error compile-goto-error compile-visit run run-command kill-run run-output run-tick at-point-complete at-point-next at-point-previous at-point-tab at-point-backtab at-point-return at-point-quit at-point-triggered at-point-paused link-follow link-next link-previous fold-toggle fold-open fold-close fold-open-all fold-close-all input-method-key toggle-input-method kill-line kill-region kill-ring-save yank yank-pop repl repl-activate repl-send repl-interrupt repl-restart repl-clear repl-previous-input repl-next-input repl-next-turn repl-previous-turn repl-goto-input repl-started repl-events repl-lean-evaluate repl-lean-project-start repl-lean-project-kill greet
text 0: ""
text 1: "hello, world"
spawn count: job 1
job 1 count: ok
commands: ex quit quit-buffer save-and-quit reload-config toggle-fullscreen minimise-window window-split window-split-vertically window-new window-close window-quit window-only window-focus-left window-focus-down window-focus-up window-focus-right window-focus-next window-focus-previous window-focus-top window-focus-bottom window-focus-last window-exchange window-rotate window-rotate-back window-balance window-taller window-shorter window-wider window-narrower window-zoom window-promote window-demote window-main-more window-main-fewer window-edge-left window-edge-bottom window-edge-top window-edge-right window-float tab-new tab-close tab-next tab-previous tab-switch tab-rename tab-move-right tab-move-left tab-select-1 tab-select-2 tab-select-3 tab-select-4 tab-select-5 tab-select-6 tab-select-7 tab-select-8 tab-select-9 restore-modes restart restart-abandon package-install package-remove package-update package-build-started package-build-output move normal visual visual-line insert append insert-line-start append-line-end self-insert replace-state replace-self-insert replace-delete-backward operate select-object delete-char put-after put-before replace-char invert-char increment-number decrement-number open-below open-above undo redo repeat scroll-down scroll-up scroll-page-down scroll-page-up scroll-line-to-top scroll-line-to-center scroll-line-to-bottom scroll-line-to-top-first-non-blank scroll-line-to-center-first-non-blank scroll-line-to-bottom-first-non-blank scroll-line-down scroll-line-up insert-delete-backward insert-delete-word-backward insert-newline insert-tab insert-left insert-right insert-up insert-down clipboard-cut clipboard-copy clipboard-paste select-all jump-backward jump-forward set-mark pointer-set-cursor wheel-scroll-down wheel-scroll-up search-highlight-mode hide-search-highlight ignore-case-mode smart-case-mode load-theme open-file save-buffer edit-file reload-buffer auto-reload-mode switch-buffer list-buffers close-buffer set-tab-width set-indent-unit workspace-current find-file-in-workspace find-file-in-project find-file-in-another-workspace project-buffer-switch project-buffers project-forget project-switch project-switch-tab project-switch-split project-switch-split-vertically project-search project-search-found project-search-symbol project-search-visit working-set-add working-set-open working-set-visit working-set-remove working-set-note working-set-refresh shell-command shell-filter keyboard-quit transient-open transient-recompute transient-infix transient-option transient-suffix transient-quit transient-save transient-help vc-status vc-status-refresh vc-status-visit vc-status-toggle vc-status-stage vc-status-unstage vc-status-discard vc-status-discard-confirm vc-status-next vc-status-previous vc-status-parent vc-dispatch vc-show vc-stage-hunk vc-unstage-hunk vc-commit vc-commit-accept vc-commit-abort vc-commit-help vc-commit-amend vc-commit-reword vc-commit-extend vc-commit-fixup vc-commit-squash vc-commit-fixup-pick vc-commit-transient vc-fetch-upstream vc-fetch-elsewhere vc-fetch-all vc-fetch-pick vc-fetch-transient vc-pull-upstream vc-pull-transient vc-push-upstream vc-push-elsewhere vc-push-pick vc-push-transient vc-branch-checkout vc-branch-create-checkout vc-branch-create vc-branch-rename vc-branch-delete vc-branch-set-upstream vc-branch-pick vc-branch-delete-force vc-branch-transient vc-stash-both vc-stash-index vc-stash-worktree vc-stash-apply vc-stash-pop vc-stash-drop vc-stash-message vc-stash-drop-confirm vc-stash-transient vc-worktrees vc-worktrees-refresh vc-worktrees-visit vc-review vc-review-refresh vc-review-keep vc-review-revert vc-review-since vc-log vc-log-visit vc-log-refresh vc-blame vc-blame-visit vc-gutter-moved minibuffer-accept minibuffer-cancel minibuffer-next minibuffer-previous minibuffer-insert minibuffer-delete-backward minibuffer-delete-to-start minibuffer-ask minibuffer-candidates minibuffer-history-older minibuffer-history-newer execute-command search-bindings compile compile-command recompile compile-confirm kill-compilation compilation-output next-error previous-error compile-goto-error compile-visit run run-command kill-run run-output run-tick at-point-complete at-point-next at-point-previous at-point-tab at-point-backtab at-point-return at-point-quit at-point-triggered at-point-paused link-follow link-next link-previous fold-toggle fold-open fold-close fold-open-all fold-close-all input-method-key toggle-input-method kill-line kill-region kill-ring-save yank yank-pop repl repl-activate repl-send repl-interrupt repl-restart repl-clear repl-previous-input repl-next-input repl-next-turn repl-previous-turn repl-goto-input repl-started repl-events repl-lean-evaluate repl-lean-project-start repl-lean-project-kill greet
text 0: ""
text 1: "hello, world"
text 2: "counted 42"
```

Text 0 is the scratch buffer's: the editor loop makes its frame, and that
buffer, for the first command it runs. Evil's forty-four, from `move` to
`wheel-scroll-up`, the ex line's five, from `ex` to `reload-config`, the frame's
two, `toggle-fullscreen` and `minimise-window`, the window and tab
commands, `load-theme`, and the rest to `package-build-output` are the
core's commands; the default packages' follow, in the order they
register: the seven features phase 6 of the features-as-packages roadmap
moved out first, the `files` package's five, from `open-file` to
`auto-reload-mode`, the `buffers` package's three, from `switch-buffer` to
`close-buffer`, the `workspace` package's four, `project-search`'s four,
`working-set`'s six, `shell`'s three and version control's, to
`vc-gutter-moved`; then the `minibuffer` package's nine, from
`minibuffer-accept` to `minibuffer-candidates`, `execute-command`,
`search-bindings`, the `compile` package's ten, from `compile` to
`compile-visit`, and the `at-point` package's nine, from
`at-point-complete` to `at-point-paused`. They are the commands the editor
ships, compiled in: `show` lists them before config's.

The gate runs a second script on the same config, `tests/headless/keys-script`,
whose output must be exactly `tests/headless/keys-expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/config ../tests/headless/keys-script
key arrived: a KeyA shift+control
key arrived: <Escape> Escape -
```

`count` sleeps on the headless mode's clock, so the script advances it
(`advance 1`) before its `join`.

A third script, `tests/headless/scene-script`, presses `i`, commits text
and asks for the scene, then reloads and runs a job, advancing the clock
past its sleep (`advance 1`) before its `join`; its output must be
exactly `tests/headless/scene-expected`. A committed text is typed text, so
it is inserted in insert state, which `i` enters; in normal state it would
be dropped:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/config ../tests/headless/scene-script
key arrived: i KeyI -
published 2
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "hello", scroll 0, selections 5..5, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:6" +4, mode-line.secondary "All" +4
reload 1: installed, 2 files, 1 commands
spawn count: job 1
job 1 count: ok
published 10
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "hello", scroll 0, selections 5..5, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:6" +4, mode-line.secondary "All" +4
```

A fourth, `tests/headless/files/script`, runs the file commands the editor
ships, on the config in `tests/headless/files/config`, and touches no file.
`save-buffer` is compiled in, so it runs with no config registering it: on
the scratch buffer, which shows no file, it says so in the echo area. The
config registers `open-relative`, which calls `Files.open` on the focused
view with a path that is not absolute:

```lean
def openRelative : EditorM Unit := do
  Files.open (← editorState).frame.focused "notes/relative.txt"
```

That starts the compiled job `load-file`. The library refuses a path that
is not absolute before it asks the file system, the refusal comes back as
the job's result, and the job's command says it in the echo area. Its
output must be exactly `tests/headless/files/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/files/config ../tests/headless/files/script
reload 1: installed, 1 files, 1 commands
run save-buffer: ok
scene 0x0, focused 0, echo "scratch has no file to save to", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run open-relative: ok
job 1 load-file: started
job 1 load-file: ok
scene 0x0, focused 0, echo "cannot open notes/relative.txt: the path is not absolute", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A fifth, the default package `minibuffer`'s
`packages/minibuffer/tests/headless/prompt/script` (the core's until the
features-as-packages roadmap's phase 4, moved byte for byte), asks for a
prompt and answers it, on the config in
`packages/minibuffer/tests/headless/prompt/config`. A command cannot wait for
an answer, so it names the command that receives it and returns at once.
The config registers that command with `commandWith`, which gives it what
it was called with: the answer is its first argument.

```lean
def greetNamed (call : Call) : EditorM Unit :=
  match call.arguments with
  | .str name :: _ => message s!"hello {name}"
  | _ => message "hello"

def askName : EditorM Unit :=
  discard <| prompt "Name: " { command := "greet-named" } "Ada"

def setup : SetupM Unit := do
  commandWith "greet-named" greetNamed
  command "ask-name" askName
```

While the prompt is open the minibuffer is a view of its own, view 1, with
the focus, and under the Vim scheme it is in a state where typing is text:
a key that prints is inserted there, by the compiled command
`self-insert`, and so is a text `commit` sends. `scene` prints the input
typed so far as that view's text and the prompt text as its status line,
in the face `minibuffer.prompt`. The script types `!` with a key, after
the `Ada` the prompt was asked with. `<Enter>` accepts and `<Escape>`
cancels: the minibuffer's state binds those two keys to the compiled
commands `minibuffer-accept` and `minibuffer-cancel`. The command that
receives the answer prints no line of its own: what it said is in the echo
area. Its output must be exactly
`packages/minibuffer/tests/headless/prompt/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/minibuffer/tests/headless/prompt/config ../packages/minibuffer/tests/headless/prompt/script
reload 1: installed, 1 files, 2 commands
run ask-name: ok
key arrived: ! Digit1 shift
scene 0x0, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,0 0x0: "Ada!", scroll 0, selections 4..4, padding 8 0
status 1: minibuffer.prompt "Name: "
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "hello Ada!", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run ask-name: ok
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A sixth, `tests/headless/evil-script`, runs on the first fixture's config
directory and loads none of it: it has no `reload`. So every command its
keys run is one the editor ships. It presses `i`, which begins an insert,
then the five keys of `hello`, each typed text; `<Escape>`, which returns
to normal state with the cursor on the last character typed; and `0`,
which is a motion there. It goes on to search with `/`, `n` and `N`, to
type a pair of brackets after the text and go back over it with `%`, and
to delete inside it with `d i (`, so the library's bracket walk answers
both. Its output must be exactly
`tests/headless/evil-expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/config ../tests/headless/evil-script
key arrived: i KeyI -
key arrived: h KeyH -
key arrived: e KeyE -
key arrived: l KeyL -
key arrived: l KeyL -
key arrived: o KeyO -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "hello", scroll 0, selections 5..5, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:6" +4, mode-line.secondary "All" +4
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "hello", scroll 0, selections 4..4, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:5" +4, mode-line.secondary "All" +4
key arrived: 0 Digit0 -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "hello", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

The status line's first field is the badge of the view's Vim state, in the
face `mode-line.state.<state>`: `INSERT` while the keys are typed text, and
`NORMAL` before `i` and after `<Escape>`. In insert state the selection is a bar
between characters, after what was typed; in normal state it is on a
character. `scene` prints a selection's two ends and not its shape or the
cursor's.

A seventh, `tests/headless/ex/script`, runs the ex command line on the
first fixture's config directory, of which it loads nothing. Each line is
the prompt opened, a `commit` of the line, and `<Enter>`. The first and
the last open it as a user does, with the `:` key (`key : Semicolon
shift`), which the Vim scheme's normal state binds to `ex` and hands a
count and a register; the second opens it with `run ex`. `bogus` is a name nobody bound; `w` runs `save-buffer`, and the
scratch buffer has no file. The third line is `e`, and a scene is printed
with the prompt open: the ex line's candidates are the bound ex names, so
the candidate list, view 2, lists `e`, which is the text, and then the
other names `e` matches, at most ten, each with the range `e` matched in
`minibuffer.match`. `<Tab>` puts the first listed in the input, `e`, the
text already there, and `<Enter>` runs it: `e` with no path asks for one
with the file prompt, which starts with the executable's working directory
and lists it, a machine's path, so the script waits for its listing with
`join`, prints none of it, and `<Escape>` cancels it before the next
scene. `q` quits the editor. The loop ends at that
last `<Enter>`, so the `scene` line the script has after it is not run,
and the exit status is 0. Its output must be exactly
`tests/headless/ex/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/config ../tests/headless/ex/script
key arrived: : Semicolon shift
key arrived: <Enter> Enter -
published 4
scene 0x0, focused 0, echo "bogus: not an ex command", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run ex: ok
key arrived: <Enter> Enter -
published 11
scene 0x0, focused 0, echo "scratch has no file to save to", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: : Semicolon shift
scene 0x0, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 4 0,0 0x0: "e", scroll 0, selections 1..1, padding 8 0
status 4: minibuffer.prompt ":"
view 2 0,0 0x0: "e\ne!\nnext-error\nprevious-error\nautoread\nnoautoread\nreload\nrestart\npackage-install\npackage-remove", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..1 minibuffer.match 0..1 minibuffer.candidate 2..4 minibuffer.match 2..3 minibuffer.candidate 5..15 minibuffer.match 6..7 minibuffer.candidate 16..30 minibuffer.match 18..19 minibuffer.candidate 31..39 minibuffer.match 36..37 minibuffer.candidate 40..50 minibuffer.match 47..48 minibuffer.candidate 51..57 minibuffer.match 52..53 minibuffer.candidate 58..65 minibuffer.match 59..60 minibuffer.candidate 66..81 minibuffer.match 72..73 minibuffer.candidate 82..96 minibuffer.match 88..89
status 2: -
key arrived: <Tab> Tab -
key arrived: <Enter> Enter -
job 1 files: started
job 1 files: ok
job 1 files: ok
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: : Semicolon shift
key arrived: <Enter> Enter -
```

Four scenes are published between the first `:` key and the first
`published`: for `ex`, for the commit, for the accept command and for `ex`
with the line, so it prints `published 4`. The second line adds a fifth,
for `save-buffer`.

An eighth, the default package `minibuffer`'s
`packages/minibuffer/tests/headless/candidates/script` (the core's until
the features-as-packages roadmap's phase 4, moved byte for byte), asks
for a prompt with candidates and chooses one, on the config in
`packages/minibuffer/tests/headless/candidates/config`, with the
library's fuzzy matcher and the `completion` package's `fuzzy` style.
Config's `pick` asks `Pick: ` with the candidates `wq`, `edit` and `w`.
With `w` typed, the candidate list, view 2, lists `w` and then `wq`: the
library scores the two the same and `wq` came first, so only the rule
that a candidate that is the text is first orders them. `C-n` twice
chooses `wq`, which is then in the face `minibuffer.chosen`, and `<Enter>`
gives config's `picked` that candidate and not the typed text. With `z`
typed nothing is listed, so the second prompt's list, which showed three
rows for the empty initial text, is empty but stays in the scene; `<Tab>`
puts nothing in the input, and `picked` receives `z`. Last, with `e`
typed, `<Tab>` puts the first listed, `edit`, in the input, the bar at its
end and the prompt still open, and `<Enter>` gives `picked` that text. Its output must be exactly `packages/minibuffer/tests/headless/candidates/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/minibuffer/tests/headless/candidates/config ../packages/minibuffer/tests/headless/candidates/script
reload 1: installed, 1 files, 2 commands
run pick: ok
key arrived: w KeyW -
scene 0x0, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,0 0x0: "w", scroll 0, selections 1..1, padding 8 0
status 1: minibuffer.prompt "Pick: "
view 2 0,0 0x0: "w\nwq", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..1 minibuffer.match 0..1 minibuffer.candidate 2..4 minibuffer.match 2..3
status 2: -
key arrived: n KeyN control
key arrived: n KeyN control
scene 0x0, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,0 0x0: "w", scroll 0, selections 1..1, padding 8 0
status 1: minibuffer.prompt "Pick: "
view 2 0,0 0x0: "w\nwq", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..1 minibuffer.match 0..1 minibuffer.chosen 2..4 minibuffer.match 2..3
status 2: -
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "picked wq", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run pick: ok
key arrived: z KeyZ -
scene 0x0, focused 3, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,0 0x0: "z", scroll 0, selections 1..1, padding 8 0
status 3: minibuffer.prompt "Pick: "
view 2 0,0 0x0: "", scroll 0, selections , padding 8 0
status 2: -
key arrived: <Tab> Tab -
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "picked z", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run pick: ok
key arrived: e KeyE -
key arrived: <Tab> Tab -
scene 0x0, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 4 0,0 0x0: "edit", scroll 0, selections 4..4, padding 8 0
status 4: minibuffer.prompt "Pick: "
view 2 0,0 0x0: "edit", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..4 minibuffer.match 0..4
status 2: -
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "picked edit", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A ninth is a fixture of the default package `shipped-themes`, which the
package steps run on the fixture harness of each set that holds the
package, stepped ("How the gate runs a fixture", below;
`tools/package-set.sh run`, in `mise run ffi-test`), not a line of the
task: `packages/shipped-themes/tests/headless/themes/script` switches the
theme, on the config in `themes/config` beside it, which defines two themes, `first` and
`second`, and names `first` (`useTheme`). The first scene is drawn in
`first`. `load-theme` is run, `second` committed into its minibuffer and
`<Enter>` accepts: the theme is switched with no reload, and the next scene
is drawn in `second`. The switch is followed by a scene of its own, after
the scene the accepted command's step published, so the count of scenes
goes up by one more. Then `load-theme` is run again, and `solarized-dark`,
a theme the editor ships, is committed and accepted: the next scene is
drawn in it. Last, `fairy-floss`, another shipped theme, is loaded the same
way, and the next scene is drawn in it. Its output must be exactly
`themes/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/shipped-themes/tests/headless/themes/config ../packages/shipped-themes/tests/headless/themes/script
reload 1: installed, 1 files, 0 commands
key arrived: <Escape> Escape -
published 1
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "first"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run load-theme: ok
key arrived: <Enter> Enter -
published 8
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "second"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run load-theme: ok
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "solarized-dark"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run load-theme: ok
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "fairy-floss"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A tenth, the same package's
`packages/shipped-themes/tests/headless/shipped-themes/script`, runs on the
config in `shipped-themes/config` beside it, which names a shipped theme,
`solarized-light` (`useTheme`): the `shipped-themes` package registers its
themes before any config, so the name is found when the config is
installed. Config names the theme by its name and no declaration of the
package. The first
scene is drawn in `solarized-light`. Then `load-theme` is answered with
`fairy-floss`, and the next scene is drawn in it. Its output must be
exactly `shipped-themes/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/shipped-themes/tests/headless/shipped-themes/config ../packages/shipped-themes/tests/headless/shipped-themes/script
reload 1: installed, 1 files, 0 commands
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "solarized-light"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run load-theme: ok
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "fairy-floss"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

The package has a third fixture,
`packages/shipped-themes/tests/headless/load-theme/script`, on a config
that defines no theme and names none. The first scene is drawn in
`default`, the core's built-in theme. `load-theme`, run with no name, opens
its prompt, and the scene printed with it open lists every registered
theme in the candidate list, the view after the minibuffer's, in the order
they were registered: the core's `default`, then the package's
`solarized-dark`, `solarized-light` and `fairy-floss`. Then
`solarized-light` is committed and accepted, and the next scene is drawn
in it. This is the fixture that pins which themes the default editor
offers and in what order. Its output must be exactly `load-theme/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/shipped-themes/tests/headless/load-theme/config ../packages/shipped-themes/tests/headless/load-theme/script
reload 1: installed, 1 files, 0 commands
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
run load-theme: ok
scene 0x0, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,0 0x0: "", scroll 0, selections 0..0, padding 8 0
status 1: minibuffer.prompt "Theme: "
view 2 0,0 0x0: "default\nsolarized-dark\nsolarized-light\nfairy-floss", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..7 minibuffer.candidate 8..22 minibuffer.candidate 23..38 minibuffer.candidate 39..50
status 2: -
key arrived: <Enter> Enter -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "solarized-light"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

An editor whose set supplies no input scheme refuses to start: the one
`mise run lean` links from the set `tests/empty-set`, which requires the
core alone, the default set with its packages, `evil` among them,
dropped. The Vim scheme is that package's
([packages.md](../design/packages.md), "Input schemes"), so the editor
prints one line on stderr and exits 1 before it reads the script or loads
the config, and `editor --probe` does the same:

```console
$ ../tests/empty-set/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean <config dir> <script>
editor: no input scheme is installed: no package of this editor's package set supplies one
$ echo $?
1
```

Until the features-as-packages roadmap's phase 7 the core supplied the
scheme, and this editor ran two fixtures, `core-themes` and
`core-ex-names`, which showed an editor with no default package: the theme
`default` and no palette, the core's own candidate display, a prompt
nothing answers and an ex line with no `compile`. They are retired; where
those facts are held now is in
[packages.md](../design/packages.md), "Dropping evil or themes leaves…".

An eleventh, the default package `mode-line`'s
`packages/mode-line/tests/headless/mode-line/script` (the core's until
the features-as-packages roadmap's phase 3, moved byte for byte), runs on
the config in `packages/mode-line/tests/headless/mode-line/config`, which defines a segment of its own,
`greeting` (`defineSegment`), and lists the mode line for each side
(`modeLine`), naming one segment nobody registered, `nope`. The reload is
installed, says the unknown segment on a line of its own and in the echo
area, and draws the rest; then the scenes in normal state, in insert state
with `abc` typed, after `<Escape>`, and with the ex prompt open, where the
asking window keeps its badge and the candidate list shows the first ten
ex names. Its output must be exactly
`packages/mode-line/tests/headless/mode-line/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/mode-line/tests/headless/mode-line/config ../packages/mode-line/tests/headless/mode-line/script
reload 1: installed, 1 files, 0 commands
segment: no segment is registered as `nope`
key arrived: <F5> F5 -
scene 0x0, focused 0, echo "reload: no segment is registered as `nope`", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "hi" +4, mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: i KeyI -
key arrived: a KeyA -
key arrived: b KeyB -
key arrived: c KeyC -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "abc", scroll 0, selections 3..3, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "hi" +4, mode-line.secondary "1:4" +4, mode-line.secondary "All" +4
key arrived: <Escape> Escape -
scene 0x0, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "abc", scroll 0, selections 2..2, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "hi" +4, mode-line.secondary "1:3" +4, mode-line.secondary "All" +4
key arrived: : Semicolon shift
scene 0x0, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "abc", scroll 0, selections 2..2, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "hi" +4, mode-line.secondary "1:3" +4, mode-line.secondary "All" +4
view 1 0,0 0x0: "", scroll 0, selections 0..0, padding 8 0
status 1: minibuffer.prompt ":"
view 2 0,0 0x0: "w\nw!\ne\ne!\nautoread\nnoautoread\nq\nwq\nreload\nb", scroll 0, selections , padding 8 0
decorations 2: minibuffer.candidate 0..1 minibuffer.candidate 2..4 minibuffer.candidate 5..6 minibuffer.candidate 7..9 minibuffer.candidate 10..18 minibuffer.candidate 19..29 minibuffer.candidate 30..31 minibuffer.candidate 32..34 minibuffer.candidate 35..41 minibuffer.candidate 42..43
status 2: -
```

A twelfth, `tests/headless/padding/script`, runs on the config in
`tests/headless/padding/config`, which sets the frame padding to 12 points
(`framePadding 12`). After a resize to 640 by 480 the window's view is
padded 12 across and 12 down and the echo 12, the padding, since the
headless window's corners are square; with the ex prompt open the
minibuffer's view and the candidate list's above it are padded 12 across
and none down, and the window is shorter by the list's ten rows. Its output must be
exactly `tests/headless/padding/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/padding/config ../tests/headless/padding/script
reload 1: installed, 1 files, 0 commands
scene 640x480, focused 0, echo "", echo padding 12, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 12 12
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: : Semicolon shift
scene 640x480, focused 1, echo "", echo padding 12, preedit -, theme "default"
view 0 0,0 640x288: "", scroll 0, selections 0..0, padding 12 12
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,448 640x32: "", scroll 0, selections 0..0, padding 12 0
status 1: minibuffer.prompt ":"
view 2 0,288 640x160: "w\nw!\ne\ne!\nautoread\nnoautoread\nq\nwq\nreload\nb", scroll 0, selections , padding 12 0
decorations 2: minibuffer.candidate 0..1 minibuffer.candidate 2..4 minibuffer.candidate 5..6 minibuffer.candidate 7..9 minibuffer.candidate 10..18 minibuffer.candidate 19..29 minibuffer.candidate 30..31 minibuffer.candidate 32..34 minibuffer.candidate 35..41 minibuffer.candidate 42..43
status 2: -
```

A thirteenth, `tests/headless/monocle/script`, runs on the config in
`tests/headless/monocle/config`, which chooses the monocle layout
(`layout .monocle`) and binds `C-c s` to a command that splits the window
it is pressed in and `C-c o` to one that focuses the next window of the
frame's list. After a resize to 640 by 480 each scene has one window's
view, `640x464`, the area above the bottom row: view 0, view 0 again after
the split, since the focus stays, then view 1 once `C-c o` focuses it; and
with the ex prompt open, view 1, the prompt's asker, `640x288`, above the
candidate list's ten rows, `640x160`, and the minibuffer's view. Its output must be exactly
`tests/headless/monocle/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/monocle/config ../tests/headless/monocle/script
reload 1: installed, 1 files, 2 commands
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: c KeyC control
key arrived: s KeyS -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: c KeyC control
key arrived: o KeyO -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 1 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: : Semicolon shift
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 1 0,0 640x288: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 2 0,448 640x32: "", scroll 0, selections 0..0, padding 8 0
status 2: minibuffer.prompt ":"
view 3 0,288 640x160: "w\nw!\ne\ne!\nautoread\nnoautoread\nq\nwq\nreload\nb", scroll 0, selections , padding 8 0
decorations 3: minibuffer.candidate 0..1 minibuffer.candidate 2..4 minibuffer.candidate 5..6 minibuffer.candidate 7..9 minibuffer.candidate 10..18 minibuffer.candidate 19..29 minibuffer.candidate 30..31 minibuffer.candidate 32..34 minibuffer.candidate 35..41 minibuffer.candidate 42..43
status 3: -
```

A fourteenth, `tests/headless/two-windows/script`, runs on the config in
`tests/headless/two-windows/config`, which keeps the default layout and
binds the same two keys as the monocle fixture's (each fixture's config
directory is self-contained). In a frame of 640 by 120 it types twelve
lines, more than a window shows, goes back to the first, and splits the
window: views 0 and 1 are side by side, `0,0 318x104` and `320,0 320x104`,
with the divider `318,0 2x104` between them, on one buffer, both at scroll 0. Then view 1 is focused and `G` takes its
cursor to the last line, its anchor following it down, and view 0, focused
again, appends `,world` to its first line. The last scene shows both views
with the edit; view 0 is still at scroll 0 with its cursor on the first
line, and view 1 at the last line's start, with its anchor further down,
each moved by the edit. Its output must be exactly
`tests/headless/two-windows/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/two-windows/config ../tests/headless/two-windows/script
reload 1: installed, 1 files, 2 commands
key arrived: i KeyI -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Enter> Enter -
key arrived: <Escape> Escape -
key arrived: g KeyG -
key arrived: g KeyG -
key arrived: c KeyC control
key arrived: s KeyS -
scene 640x120, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x104: "hello\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "Top" +4
view 1 320,0 320x104: "hello\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "Top" +4
divider 318,0 2x104 in window-divider
key arrived: c KeyC control
key arrived: o KeyO -
key arrived: G KeyG shift
key arrived: c KeyC control
key arrived: o KeyO -
key arrived: A KeyA shift
key arrived: <Escape> Escape -
scene 640x120, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x104: "hello,world\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12", scroll 0, selections 10..10, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:11" +4, mode-line.secondary "Top" +4
view 1 320,0 320x104: "hello,world\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12", scroll 33, selections 42..42, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "12:1" +4, mode-line.inactive "Bot" +4
divider 318,0 2x104 in window-divider
```

A fifteenth, `tests/headless/manual-splits/script`, runs on the config in
`tests/headless/manual-splits/config`, which chooses the manual split layout
(`layout Layout.manual`) and binds no key: the window commands are reached
by the keys the Vim scheme ships under `C-w`. In a frame of 640 by 480,
`C-w s` puts view 1 above view 0 and focuses it, `0,0 640x230` and
`0,232 640x232`, the upper one giving up the divider `0,230 640x2`; `C-w v`
puts view 2 left of view 1 and focuses it, `0,0 318x230` and
`320,0 320x230`, with a divider down between them, view 0's row as it was; `C-w j` focuses view 0, below; `C-w C-w`
wraps from view 0, the last in Vim's numbering, to view 2, the first; and
`C-w C-c` three times closes view 2 and view 1 and is refused on view 0,
the last, which takes the whole tiled area, with
`window-close: the last window cannot be closed` in the echo area. Its
output must be exactly `tests/headless/manual-splits/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/manual-splits/config ../tests/headless/manual-splits/script
reload 1: installed, 1 files, 0 commands
key arrived: w KeyW control
key arrived: s KeyS -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 1 0,0 640x230: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 0 0,232 640x232: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 0,230 640x2 in window-divider
key arrived: w KeyW control
key arrived: v KeyV -
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 318x230: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 320,0 320x230: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 0 0,232 640x232: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x232 in window-divider
divider 0,230 318x2 in window-divider
divider 320,230 320x2 in window-divider
key arrived: w KeyW control
key arrived: j KeyJ -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 318x230: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 320,0 320x230: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 0 0,232 640x232: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x232 in window-divider
divider 0,230 318x2 in window-divider
divider 320,230 320x2 in window-divider
key arrived: w KeyW control
key arrived: w KeyW control
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 318x230: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 320,0 320x230: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 0 0,232 640x232: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x232 in window-divider
divider 0,230 318x2 in window-divider
divider 320,230 320x2 in window-divider
key arrived: w KeyW control
key arrived: c KeyC control
key arrived: w KeyW control
key arrived: c KeyC control
key arrived: w KeyW control
key arrived: c KeyC control
scene 640x480, focused 0, echo "window-close: the last window cannot be closed", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A sixteenth, `tests/headless/insert-window-keys/script`, runs on the
config in `tests/headless/insert-window-keys/config`, which binds every key
of the Vim scheme's `C-w` table with `bindKey` (`for (keys, name) in
Vim.Default.windowKeys do bindKey keys name`) and keeps the default layout.
A binding of config's holds in every Vim state, and its `C-w` prefix
shadows insert state's own `C-w`, the word delete. `C-w v` splits view 0:
under master-and-stack the new window goes right after it, so view 1 is
the stack, on the right, and focused. `i` and a committed `ab` type in
view 1; `C-w h` in insert state focuses view 0, on the left, and `C-w l`
focuses view 1 again, whose status line still says `INSERT`; a committed
`c` then goes after `ab`, and both views show `abc`. Its output must be
exactly `tests/headless/insert-window-keys/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/insert-window-keys/config ../tests/headless/insert-window-keys/script
reload 1: installed, 1 files, 0 commands
key arrived: w KeyW control
key arrived: v KeyV -
key arrived: i KeyI -
key arrived: w KeyW control
key arrived: h KeyH -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "ab", scroll 0, selections 2..2, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:3" +4, mode-line.secondary "All" +4
view 1 320,0 320x464: "ab", scroll 0, selections 2..2, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:3" +4, mode-line.inactive "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: l KeyL -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "ab", scroll 0, selections 2..2, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:3" +4, mode-line.inactive "All" +4
view 1 320,0 320x464: "ab", scroll 0, selections 2..2, padding 8 8
status 1 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:3" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "abc", scroll 0, selections 3..3, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:4" +4, mode-line.inactive "All" +4
view 1 320,0 320x464: "abc", scroll 0, selections 3..3, padding 8 8
status 1 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:4" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
```

A seventeenth, `tests/headless/insert-word-delete/script`, runs on the
config in `tests/headless/insert-word-delete/config`, which binds no key
under `C-w`, so insert state keeps Vim's word delete there: after `i` and a
committed `hello world`, `C-w` leaves `hello `, still in insert state, and
the `l` pressed after it is text, `hello l`. Its output must be exactly
`tests/headless/insert-word-delete/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/insert-word-delete/config ../tests/headless/insert-word-delete/script
reload 1: installed, 1 files, 0 commands
key arrived: i KeyI -
key arrived: w KeyW control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "hello ", scroll 0, selections 6..6, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:7" +4, mode-line.secondary "All" +4
key arrived: l KeyL -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "hello l", scroll 0, selections 7..7, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "1:8" +4, mode-line.secondary "All" +4
```

An eighteenth, `tests/headless/display-rules/script`, runs on the config in
`tests/headless/display-rules/config`, which keeps the default layout,
binds `C-c n` to a command that makes a buffer called `notes` and displays
it (`BufferId.display`), and makes one display rule, whose target, the
right edge, the default layout lacks. The reload is installed, with a `rule:` line
for the rule left out, and the echo area says the same sentence after
`reload: `. `:ls` shows the buffer list in a new window at the end of the
tiled list, the stack, on the right, focused, while main keeps `scratch`,
the buffer being edited; `C-w h` then `C-c n` puts `notes` in another new
window below the list; and `:ls` again focuses the list's window, with the
list brought up to date, and makes no window. The views' ids skip the
minibuffer's, which the `:` prompt took. Its output must be exactly
`tests/headless/display-rules/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/display-rules/config ../tests/headless/display-rules/script
reload 1: installed, 1 files, 1 commands
rule: display rule 1 is left out: the layout has no right edge
scene 640x480, focused 0, echo "reload: display rule 1 is left out: the layout has no right edge", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: i KeyI -
key arrived: <Escape> Escape -
key arrived: : Semicolon shift
key arrived: <Enter> Enter -
scene 640x480, focused 3, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "draft", scroll 0, selections 4..4, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:5" +4, mode-line.inactive "All" +4
view 3 320,0 320x464: "  scratch\n", scroll 0, selections 0..0, padding 8 8
status 3 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "buffer-list" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: h KeyH -
key arrived: c KeyC control
key arrived: n KeyN -
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "draft", scroll 0, selections 4..4, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:5" +4, mode-line.inactive "All" +4
view 3 320,0 320x230: "  scratch\n", scroll 0, selections 0..0, padding 8 8
status 3 in mode-line.inactive: mode-line.inactive "buffer-list" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 4 320,232 320x232: "a note", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
divider 320,230 320x2 in window-divider
key arrived: : Semicolon shift
key arrived: <Enter> Enter -
scene 640x480, focused 3, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "draft", scroll 0, selections 4..4, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4, mode-line.inactive "●" +4 | mode-line.inactive "1:5" +4, mode-line.inactive "All" +4
view 3 320,0 320x230: "  notes\n  scratch\n", scroll 0, selections 18..18, padding 8 8
status 3 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "buffer-list" +4, mode-line.modified "●" +4 | mode-line.secondary "3:1" +4, mode-line.secondary "Bot" +4
view 4 320,232 320x232: "a note", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.inactive: mode-line.inactive "notes" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x464 in window-divider
divider 320,230 320x2 in window-divider
```

A nineteenth, `tests/headless/edge-sidebar/script`, runs on the config in
`tests/headless/edge-sidebar/config`, which chooses
`layout (.edge .left 25 Layout.default)`, sends the buffers of the minor
mode `notes` to the left edge with a display rule, and binds `C-c n` to a
command that makes such a buffer and displays it. The buffer is docked in
the left strip, 160 pixels of the 640, and main has the rest; `C-w l` and
`C-w h` move between them; `C-w H` moves the docked window back to the end
of the tiled list, where no window is docked and so no strip is kept, and
again docks it; `C-w m` makes it main; `C-w H` and `C-w C-c` dock and close
it, and the strip goes; and `C-w H` on the last tile is refused, with the
reason in the echo area. Its output must be exactly
`tests/headless/edge-sidebar/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/edge-sidebar/config ../tests/headless/edge-sidebar/script
reload 1: installed, 1 files, 1 commands
key arrived: c KeyC control
key arrived: n KeyN -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 160,0 480x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 0,0 158x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 158,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: l KeyL -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 160,0 480x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,0 158x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "notes" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 158,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: h KeyH -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 160,0 480x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 0,0 158x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 158,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: H KeyH shift
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 320,0 320x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: H KeyH shift
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 160,0 480x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 0,0 158x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 158,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: m KeyM -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 1 0,0 318x464: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 0 320,0 320x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: H KeyH shift
key arrived: w KeyW control
key arrived: c KeyC control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: w KeyW control
key arrived: H KeyH shift
scene 640x480, focused 0, echo "window-edge-left: the last tiled window cannot leave the tiles", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A twentieth, `tests/headless/float-rule/script`, runs on the config in
`tests/headless/float-rule/config`, which keeps the default layout, binds
`C-c n` and `C-c m` to commands that each make a buffer and display it, and
sends what the first opens to a float and what the second opens to a float
`(pinned := true)` with two display rules. `C-c n` opens `notes` in a
float, view 1, centred in the tiled area at 60 by 50 percent, 384 by 232
at 128, 116, listed after view 0 and focused; `C-w C-p` focuses view 0,
and the float, transient, is gone; `C-c m` opens `memo` in a pinned float,
view 2, placed the same way, which stays when `C-w C-p` focuses view 0
again; and `C-w C-w` (the next window; plain `C-w w` is left for tabs)
reaches it, and `C-w F` moves it into the tiles, where it joins the stack
beside main. Its output must be exactly
`tests/headless/float-rule/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/float-rule/config ../tests/headless/float-rule/script
reload 1: installed, 1 files, 2 commands
key arrived: c KeyC control
key arrived: n KeyN -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 128,116 384x232: "a note", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "notes" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: w KeyW control
key arrived: p KeyP control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: c KeyC control
key arrived: m KeyM -
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 2 128,116 384x232: "a memo", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "memo" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: w KeyW control
key arrived: p KeyP control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 2 128,116 384x232: "a memo", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.inactive: mode-line.inactive "memo" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
key arrived: w KeyW control
key arrived: w KeyW control
key arrived: w KeyW control
key arrived: F KeyF shift
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 2 320,0 320x464: "a memo", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "memo" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
```

A twenty-first, `tests/headless/float-anchor/script`, runs on the config
in `tests/headless/float-anchor/config`, which keeps the default layout,
binds `C-c f` to a command that puts eighty lines, `line00` to `line79`, at
the cursor, and `C-c h` to one that opens a buffer `hint` in a transient
float anchored at the cursor (`BufferId.float`), 50 percent of the tiled
area wide and 25 percent tall, without the focus. With the cursor on the
third row at its fifth column, the float is placed directly under the row,
at 40, 56: the padding of 8 and 4 cells of 8 across, the padding and two
rows of 16 down, and the row's 16. `C-f` scrolls the anchor's row out of
the view, and the float closes, the focus staying on view 0. With the
cursor on the last row the view shows, a new float has no room below the
row and is flipped above it, its bottom at the row's top, at 40, 308. Its
output must be exactly `tests/headless/float-anchor/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/float-anchor/config ../tests/headless/float-anchor/script
reload 1: installed, 1 files, 2 commands
key arrived: c KeyC control
key arrived: f KeyF -
key arrived: g KeyG -
key arrived: g KeyG -
key arrived: 2 Digit2 -
key arrived: j KeyJ -
key arrived: 4 Digit4 -
key arrived: l KeyL -
key arrived: c KeyC control
key arrived: h KeyH -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "line00\nline01\nline02\nline03\nline04\nline05\nline06\nline07\nline08\nline09\nline10\nline11\nline12\nline13\nline14\nline15\nline16\nline17\nline18\nline19\nline20\nline21\nline22\nline23\nline24\nline25\nline26\nline27\nline28\nline29\nline30\nline31\nline32\nline33\nline34\nline35\nline36\nline37\nline38\nline39\nline40\nline41\nline42\nline43\nline44\nline45\nline46\nline47\nline48\nline49\nline50\nline51\nline52\nline53\nline54\nline55\nline56\nline57\nline58\nline59\nline60\nline61\nline62\nline63\nline64\nline65\nline66\nline67\nline68\nline69\nline70\nline71\nline72\nline73\nline74\nline75\nline76\nline77\nline78\nline79", scroll 0, selections 18..18, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "3:5" +4, mode-line.secondary "3%" +4
view 1 40,56 320x116: "a hint", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "hint" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
key arrived: f KeyF control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "line00\nline01\nline02\nline03\nline04\nline05\nline06\nline07\nline08\nline09\nline10\nline11\nline12\nline13\nline14\nline15\nline16\nline17\nline18\nline19\nline20\nline21\nline22\nline23\nline24\nline25\nline26\nline27\nline28\nline29\nline30\nline31\nline32\nline33\nline34\nline35\nline36\nline37\nline38\nline39\nline40\nline41\nline42\nline43\nline44\nline45\nline46\nline47\nline48\nline49\nline50\nline51\nline52\nline53\nline54\nline55\nline56\nline57\nline58\nline59\nline60\nline61\nline62\nline63\nline64\nline65\nline66\nline67\nline68\nline69\nline70\nline71\nline72\nline73\nline74\nline75\nline76\nline77\nline78\nline79", scroll 189, selections 207..207, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "30:5" +4, mode-line.secondary "37%" +4
key arrived: 2 Digit2 -
key arrived: 4 Digit4 -
key arrived: j KeyJ -
key arrived: c KeyC control
key arrived: h KeyH -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "line00\nline01\nline02\nline03\nline04\nline05\nline06\nline07\nline08\nline09\nline10\nline11\nline12\nline13\nline14\nline15\nline16\nline17\nline18\nline19\nline20\nline21\nline22\nline23\nline24\nline25\nline26\nline27\nline28\nline29\nline30\nline31\nline32\nline33\nline34\nline35\nline36\nline37\nline38\nline39\nline40\nline41\nline42\nline43\nline44\nline45\nline46\nline47\nline48\nline49\nline50\nline51\nline52\nline53\nline54\nline55\nline56\nline57\nline58\nline59\nline60\nline61\nline62\nline63\nline64\nline65\nline66\nline67\nline68\nline69\nline70\nline71\nline72\nline73\nline74\nline75\nline76\nline77\nline78\nline79", scroll 189, selections 375..375, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "54:5" +4, mode-line.secondary "67%" +4
view 2 40,308 320x116: "a hint", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.inactive: mode-line.inactive "hint" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
```

A twenty-second, `tests/headless/tabs/script`, runs on the config in
`tests/headless/tabs/config`, which keeps the default layout and binds
`tab-rename` to `C-c r` and `tab-move-right` to `C-c m`; every other tab
command is reached by the Vim scheme's own keys under `C-w`, tmux's. `C-w
s` splits view 0, with no tab bar for one tab. `C-w c` makes a second tab
and brings it into view: view 2 alone in a tiled area now 640 by 448, and
the tab bar's view last, view 3, in the strip above the bottom row, its
line `" 1 scratch   2 scratch "` with the second chip in
`tab-bar.selected`, no selection and no status field (`status 3: -`).
`C-w s C-w z` zooms the second tab on its new window, view 4 (the bar took
3). `C-w p` shows the first tab as it was left, views 0 and 1 side by side
and the focus on 1, with the first chip selected, and `C-w n` the second,
still zoomed. `C-w 3` is refused, `tab-select-3: there is no tab 3`.
`C-c r`, `notes` and `<Enter>` rename the second tab, `C-c m` on the last
tab moves nothing, and `C-w w`, `1` and `<Enter>` switch to the first.
`C-w &` closes it, leaving `notes` zoomed and no bar, and `C-w &` again is
refused, `tab-close: the last tab cannot be closed`. Its output must be
exactly `tests/headless/tabs/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/tabs/config ../tests/headless/tabs/script
reload 1: installed, 1 files, 0 commands
key arrived: w KeyW control
key arrived: s KeyS -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 320,0 320x464: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: c KeyC -
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 scratch ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..23
status 3: -
key arrived: w KeyW control
key arrived: s KeyS -
key arrived: w KeyW control
key arrived: z KeyZ -
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 4 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 scratch ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..23
status 3: -
key arrived: w KeyW control
key arrived: p KeyP -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x448: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 320,0 320x448: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 scratch ", scroll 0, selections , padding 8 0
decorations 3: tab-bar.selected 0..11 tab-bar 12..23
status 3: -
divider 318,0 2x448 in window-divider
key arrived: w KeyW control
key arrived: n KeyN -
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 4 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 scratch ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..23
status 3: -
key arrived: w KeyW control
key arrived: 3 Digit3 -
scene 640x480, focused 4, echo "tab-select-3: there is no tab 3", echo padding 8, preedit -, theme "default"
view 4 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 scratch ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..23
status 3: -
key arrived: c KeyC control
key arrived: r KeyR -
key arrived: <Enter> Enter -
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 4 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 notes ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..21
status 3: -
key arrived: c KeyC control
key arrived: m KeyM -
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 4 0,0 640x448: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 notes ", scroll 0, selections , padding 8 0
decorations 3: tab-bar 0..11 tab-bar.selected 12..21
status 3: -
key arrived: w KeyW control
key arrived: w KeyW -
key arrived: <Enter> Enter -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 318x448: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 320,0 320x448: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 3 0,448 640x16: " 1 scratch   2 notes ", scroll 0, selections , padding 8 0
decorations 3: tab-bar.selected 0..11 tab-bar 12..21
status 3: -
divider 318,0 2x448 in window-divider
key arrived: w KeyW control
key arrived: & Digit7 shift
scene 640x480, focused 4, echo "", echo padding 8, preedit -, theme "default"
view 4 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
key arrived: w KeyW control
key arrived: & Digit7 shift
scene 640x480, focused 4, echo "tab-close: the last tab cannot be closed", echo padding 8, preedit -, theme "default"
view 4 0,0 640x464: "", scroll 0, selections 0..0, padding 8 8
status 4 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

A twenty-third, `tests/headless/window-dividers/script`, runs on the
config in `tests/headless/window-dividers/config`, which chooses the manual
split layout and binds no key. In a frame of 640 by 480, `C-w v` puts view
1 left of view 0 and focuses it: view 1 gives up 2 pixels at its right,
`0,0 318x464`, and the scene's one divider is that strip,
`divider 318,0 2x464 in window-divider`, with none along the frame's
edges. `C-w s` splits view 1 and focuses the new view 2 above it, which
gives up 2 pixels at its right and at its foot, `0,0 318x230`: three
dividers, down the column's right beside each view and across between
them. The selected window's status line says `in mode-line.active`, and
`C-w C-w` moves it to view 1. Its output must be exactly
`tests/headless/window-dividers/expected`:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/headless/window-dividers/config ../tests/headless/window-dividers/script
reload 1: installed, 1 files, 0 commands
key arrived: w KeyW control
key arrived: v KeyV -
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 1 0,0 318x464: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 0 320,0 320x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x464 in window-divider
key arrived: w KeyW control
key arrived: s KeyS -
scene 640x480, focused 2, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 318x230: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 1 0,232 318x232: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 0 320,0 320x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x232 in window-divider
divider 0,230 318x2 in window-divider
divider 318,232 2x232 in window-divider
key arrived: w KeyW control
key arrived: w KeyW control
scene 640x480, focused 1, echo "", echo padding 8, preedit -, theme "default"
view 2 0,0 318x230: "", scroll 0, selections 0..0, padding 8 8
status 2 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
view 1 0,232 318x232: "", scroll 0, selections 0..0, padding 8 8
status 1 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
view 0 320,0 320x464: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.inactive: mode-line.inactive "scratch" +4 | mode-line.inactive "1:1" +4, mode-line.inactive "All" +4
divider 318,0 2x232 in window-divider
divider 0,230 318x2 in window-divider
divider 318,232 2x232 in window-divider
```

A twenty-fourth, the default package `at-point`'s
`packages/at-point/tests/headless/at-point/script` (the core's until the
features-as-packages roadmap's phase 4, moved byte for byte), shows
completion at point's auto popup on the shared config it ran on, copied
into it byte for byte (`packages/at-point/tests/headless/at-point/config`,
a copy of `tests/headless/config`), under
the Vim scheme that ships: in insert state it commits `alpha alpine beta`,
breaks the line with `RET`, types `a` and `l`, each re-arming the pause of
the shipped `words` source, and settles; then `advance 240` fires the pause,
`join` waits for the `words` job, and the scene lists the words of the open
buffers that match `al`, nothing chosen, with the `completion` package's
at-point display, `corfu` (in `corfu.candidate`, the match in
`corfu.match`), in the candidate list's view in a
float under the region's start (`8,40`: the window's padding across, and
the row below the region's), its two rows tall and its widest row,
`alpine`, wide with the padding on each side, while the window keeps its
full height. `C-n` chooses the first and previews it in the buffer's text,
drawn in `completion-preview` while the region holds the chosen text;
`RET` accepts it, and the session and its float are gone. Its output must be exactly
`packages/at-point/tests/headless/at-point/expected`. Its sibling
`at-point-tuned`, written before the move, runs the same script with
`advance 100` on a config that defines `Completion.AtPoint.words (pause
:= 100)` (`import AtPoint.Words`), so the session opens at the tuned
pause:

```console
$ ../packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../packages/at-point/tests/headless/at-point/config ../packages/at-point/tests/headless/at-point/script
reload 1: installed, 2 files, 1 commands
key arrived: i KeyI -
key arrived: <Enter> Enter -
key arrived: a KeyA -
key arrived: l KeyL -
job 1 words: started
job 1 words: ok
job 1 words: ok
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "alpha alpine beta\nal", scroll 0, selections 20..20, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "2:3" +4, mode-line.secondary "Bot" +4
view 1 8,40 64x32: "alpha\nalpine", scroll 0, selections , padding 8 0
decorations 1: corfu.candidate 0..5 corfu.match 0..2 corfu.candidate 6..12 corfu.match 6..8
status 1: -
key arrived: n KeyN control
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "alpha alpine beta\nalpha", scroll 0, selections 23..23, padding 8 8
decorations 0: completion-preview 18..23
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "2:6" +4, mode-line.secondary "Bot" +4
view 1 8,40 64x32: "alpha\nalpine", scroll 0, selections , padding 8 0
decorations 1: corfu.chosen 0..5 corfu.match 0..2 corfu.candidate 6..12 corfu.match 6..8
status 1: -
key arrived: <Enter> Enter -
scene 640x480, focused 0, echo "", echo padding 8, preedit -, theme "default"
view 0 0,0 640x464: "alpha alpine beta\nalpha", scroll 0, selections 23..23, padding 8 8
status 0 in mode-line.active: mode-line.state.insert "INSERT" +8, mode-line.buffer "scratch" +4, mode-line.modified "●" +4 | mode-line.secondary "2:6" +4, mode-line.secondary "Bot" +4
```

The default package `completion`'s `at-point-corfu`
(`packages/completion/tests/headless/at-point-corfu/`) shows that display
with kinds and annotations: its config defines an at-point source `dots`,
triggered by `.`, over members that carry kinds and annotations, and
chooses no display. In insert state it commits `xs` and `.`, and the scene
lists the members in a float, each row its kind in its family's face
(`corfu.kind.function`, `corfu.kind.variable`), its text and its
annotation in `corfu.annotation`, the float as wide as the widest row;
`C-n` draws the first row in `corfu.chosen` and previews it, the region
drawn in `completion-preview`, and `RET`
accepts it. The scene prints no align-to stops: the annotations' stop is
pinned by the core's model tests (`ModelTest.atPointLoopChecks`) and the
display's checks (`CompletionTest.corfuDisplayChecks`). Its output must be
exactly `packages/completion/tests/headless/at-point-corfu/expected`.

A twenty-fifth, `tests/headless/click/`, shows a click (mouse support's
phase 2) on the config in `tests/headless/click/config`, which sets
nothing, under the Vim scheme that ships. Its `script` types `hello`, a
line feed and `ab`, splits with `C-w v` (view 0 at `0,0 318x464`, view 1
at `320,0 320x464`, focused), and sends `pointer` lines at the centres of
characters of the recorder's cells of 8 by 16 with a padding of 8 (row
`r`, column `c` of view 0 is centred on `(12 + 8c, 16 + 16r)`): a press on
the unfocused view focuses it with its cursor on the character, one past
a line's end rests on its last character in normal state and after it in
insert state, one in visual state ends the selection in normal state, one
after `d` or a count cancels it, and a secondary press, a release, a drag
and presses on a status row and on the divider change nothing. Its
`tab-bar-script` presses on the tab bar's view of a second tab, which
changes nothing; its `scrolled-script` types ten lines in a frame of 640
by 128, whose view shows five, so the view is scrolled to `l5`, and
presses on its first row, which puts the cursor on `l5`, not `l0`: the
press is read from the view's scroll anchor; and its `rebind-script`, on
`rebind-config`, which binds `<PrimaryPress>` to `window-close`, presses
over the unfocused view, which closes it: the press runs what it is bound
to, on the window under the pointer. Each output must be exactly its
expected file (`expected`, `tab-bar-expected`, `scrolled-expected`,
`rebind-expected`).

A twenty-sixth, `tests/headless/wheel/`, shows the mouse wheel and the
trackpad (mouse support's phase 3) under the Vim scheme that ships. Each
of its scripts types twenty lines, `l0` to `l19`, in a frame of 640 by 208,
whose view, `0,0 640x192`, shows ten rows, and sends `wheel` lines at
`(100, 50)` over view 0 and `(400, 50)` over view 1 of a split. Its
`script`, on `config`, which sets nothing: a notch up at the text's start
changes nothing; 16 pixels scroll one row; a notch down moves the anchor
three rows and pulls the cursor from above to the first row shown; pixels
of 10 and 5 scroll nothing and 2 more scroll one row, and after a key 15
more scroll nothing; and a notch over the unfocused view of a split
scrolls it, the focus staying. Its `margin-script`, on `margin-config`,
whose `<F5>` sets the scroll margin to two: a notch from the text's start
pulls the cursor to the third row shown, and in a split two notches over
the unfocused view scroll it, the second pulling its cursor, the focus
staying. Its `notch-script`, on `notch-config`, which sets `wheelRows 1`:
one notch scrolls one row. Each output must be exactly its expected file
(`expected`, `margin-expected`, `notch-expected`).

Two more fixtures are on a file, and so on a script that cannot be checked
in whole: the file port takes absolute paths only. Each is a template in
which `@FILE@` stands for the file's path, and the fixture harness runs it
stepped with its setup ("How the gate runs a fixture", below;
`Editor.Test.Fixture.Setup`): `tests/headless/ex/note.txt` copied into the
file fake's model at `/fixture/note.txt`, which `@FILE@` stands for. There
is no expected file: the model's copy must then hold the bytes of
`tests/headless/ex/note-expected`, and no line of the output may start with
`commands:`, which the `show` line at the end of each script would print
if the editor had not quit before it.

- `tests/headless/ex/save-quit-script`: `e` and the path, `join`, `i`, a
  committed text, `<Escape>`, `w`, `join`, `q`, and then `show`.
- `tests/headless/ex/wq-script`: the same with `wq` in place of `w`, the
  `join` and `q`, and a `join` after it, and then `show`.

**An evil session on a file** is a third fixture of the same form
(`tests/headless/session/`): its setup copies `verse.txt` into the file
fake's model at `/fixture/verse.txt`, which the template `script`'s
`@FILE@` stands for. The script
loads no config. It opens the file with the `:` key and `e`, and then
runs, by keys, `2dw`, `.`, `u`, `j`, `cw`, the typed text `new`,
`<Escape>`, `w`, `.`, `v`, `e`, `y`, `$`, `p`, `u`, `C-r`, and `:w`,
with a `scene` line after each step. Its output, with `/fixture` written
`@DIR@`, must be exactly `tests/headless/session/expected`: each scene's text, its
selection (`26..32` while the visual selection is open, one offset twice
otherwise), the state's badge in the status line (`NORMAL`, `INSERT`,
`VISUAL`), the cursor's line:col and position, and the echo, which is empty until the save says
`wrote @DIR@/verse.txt`. And the model's copy must hold the bytes of
`tests/headless/session/verse-expected`.

**A view that follows its cursor** is a fourth process check of the same
form (`tests/headless/view/`): the entry copies `lines.txt`, 120 lines
`000` to `119`, into its temporary directory and writes the template
`script` there. The script loads no config. It begins with
`resize 640 480`, opens the file with the `:` key and `e`, and then, with
a `scene` line after each step, runs `100j`, `C-u`, `C-f` twice, `z t`,
`z b`, and `resize 640 160`. The run must exit with status 0, and its
output, with the temporary directory's path written `@DIR@`, must be
exactly `tests/headless/view/expected`. Each `view` line prints the scroll
anchor's byte offset and the cursor's: line n of the file starts at byte
4n, so `scroll 284, selections 400..400` after `100j` is a view whose
first row is line 71 and whose cursor is on line 100, the last of its 30
rows. The script's comments say what each step's numbers are and why
([the gate](the-gate.md) has them in one table).

**`j` and `k` aiming for a display column** is a fifth process check of
the same form (`tests/headless/column/`): the entry copies `lines.txt`,
three lines of which one has a tab and one a wide character, and writes
the template `script` there. The script loads no config and has no
`resize`, so the frame stays 0 by 0. It opens the file and, with a `scene`
line after each step, runs `l l j`, `k` and `G l k`. The run must exit
with status 0, and its output, with the temporary directory's path written
`@DIR@`, must be exactly `tests/headless/column/expected`: the cursor at
bytes 12, 2 and 6 ([the gate](the-gate.md) says which characters those
are).

**A script waits where a command starts a job.** A script's lines are
posted to the editor without waiting, and a job's result is queued when
the job ends, so what the script has after a line that starts a job is
handled before the job's result unless the script waits:

- **After `e`.** The open is a job. Without a `join` the committed text
  goes into the scratch buffer, `w` says that buffer has no file, `q`
  still quits with status 0, and the file is as it was.
- **Between `w` and `q`**, the `join` only puts the host's lines in one
  order. Either order writes the file and quits: `q` waits for a save in
  flight.
- **After `wq`.** The quit `wq` asks for waits for the save, so the loop
  is still running when the accept key has been handled. Without a `join`
  the `show` line is handled while the save runs and prints a `commands:`
  line, and the end of the script stops the loop, which cancels its jobs,
  the save among them: the file is then left unwritten, or written, by
  timing. With the `join`, the wait ends when the delivery of the save's
  result has ended the loop; the script is read no further, and its end
  stops nothing. The same holds for a `q` typed while a save is in
  flight.

The editor runs its command loop, under the Vim scheme. The loop has no
frame until it is first needed: for the first event from the window input
(a `key` or a `commit`), the first `run`, or the first job's command. It
then makes one, 0 by 0, with one window on a buffer called `scratch` of an
empty text, which is text 0 in what `show` prints. Every command goes
through the loop, whichever of the three ran it. Once there is a frame,
every event the editor handles is followed by one scene, published to a
recorder that stands in for the window's display: a window event, a
request, a reload that installs, a job's command. `published` counts them,
so the second `scene` of the third script, seven events after the first,
shows that the reload and the job were each followed by one. A command
that quits the editor (`quit`, `save-and-quit`) ends the loop once no
buffer that holds a file has unsaved changes and no save is in flight, and
a window's close request is a quit by the same rule: while a buffer that
holds a file has unsaved changes it is refused, with `quit: <name> has
unsaved changes` in the echo area, and the loop goes on. The editor then cancels the jobs that
are left and prints nothing more, and the lines of the script after the
quit are not run: a `settle` or a `join` that was waiting ends at once,
and is no failure.

A key press is stepped through the scheme. Config's bindings are looked up
first, then the scheme's own keymaps, which are those of the view's Vim
state. Every default key runs a command the editor ships: the motions,
the operators, `x p P o O`, `u`, `C-r`, `.`, `i a I A`, `v V`,
`<Escape>`, `:`, typed text and the minibuffer's two keys. A
command a key runs prints nothing: what became of it is
in the next scene's echo area, `<name>: no such command`,
`<name>: refused: <error>`, `<name>: interrupted`, or `<name>: <reason>`
for a command that gave up or broke off, and a command that was
refused or interrupted, or that gave up, is rolled back: its buffer's text and selections are
as they were before it. A command that broke off is not rolled back: what
it did stays, and the key that ran it has entered no state (an operator
whose motion failed after it moved leaves the cursor where the motion got
to). `C-g` is the interrupt key: it stops a command that
is running at its next request to the editor, and is then looked up like
any other key; under the Vim scheme it runs `keyboard-quit`, which cancels
a running `:!` or says `Quit`. A command that takes longer than 100 ms is logged on stderr,
`slow command: <name> took <n> ms`, and not on the output.

A command run by `run <name>` and a job's command are treated the same way,
and each also prints a line: how it ended. A job's command is named by its
job in the echo area, `job <id> <name>: refused: <error>`. It does not
clear the echo area as a key's command and a `run` do, so what it leaves
there is what it said itself (`message`), or what the last command left.
A job a command asks for is started once the command has run to its end,
and printed, `job <id> <name>: started`; a command that fails starts none.

The lines it can print:

```
reload <n>: installed, <c> files, <k> commands
reload <n>: rejected
diagnostic: <source>:<line>:<column>: <severity>: <first line of the message>
theme: no theme is registered as `<name>`
segment: no segment is registered as `<name>`
style: no completion style is registered under `<name>`
rule: display rule <n> is left out: <reason>
run <name>: ok            (or "refused: <error>", "interrupted",
                           "gave up: <reason>", "broke off: <reason>",
                           "no such command", "no window", or "no frame"
                           when the loop's frame could not be made)
spawn <name>: job <id>    (or "no such job")
job <id> <name>: started  (a command asked for the job)
job <id> <name>: ok       (or "refused: <error>", "interrupted",
                           "failed: <message>", "cancelled", "no frame")
event <source id> <code>
key arrived: <logical> <physical> <modifiers>
commands: <names>
text <index>: <quoted text>
store <name> v<version>: <value>
scene <w>x<h>, focused <id or ->, echo <quoted>, echo padding <n>, preedit <quoted or ->, theme <quoted name>
view <id> <x>,<y> <w>x<h>: <quoted text>, scroll <offset>, selections <anchor>..<head> …, padding <across> <down>[ top <n>]
status <view id>[ in <status face>]: <face> <quoted text>[ +<padding>], … | <face> <quoted text>[ +<padding>], …   (or "-" for no field)
scene: none
published <n>
loop: refused: <error>
```

`<c>` is how many files the installed config has: the root and the config
files it imports. A diagnostic's `<source>` is the file's path in the config
directory (`init.lean`, `Config/Greet.lean`), with the file's own line and
column, or `setup`, `config` or `base` for one that is about no file.

`scene` prints the frame's size, the focused view (`-` while the frame does
not have the keyboard focus), the echo area and its padding in points (the
bottom row's inset: the frame padding, and at least the window's corner
clearance outside fullscreen, which the headless window says is 0), the
input method's preedit
(`-` when there is none) and the name
of the theme the scene was drawn in (`default` until a config names another
or `load-theme` loads one); then, for
each view in drawing order, its rectangle, the text of its snapshot, read
from the library, the offsets of its scroll anchor and of each range of
its selection, and its padding across and down in points: the frame
padding both ways for a window (config's `framePadding`, or the editor's 8),
and for the minibuffer's view the bottom row's inset across and none down.
A window along the frame's top edge is padded further at the top by what a
window's title bar covers of it, printed as ` top <n>` after the padding
when it is not 0; the driver's `resize` says no title bar, so no line of
the headless mode prints one.
After each view's line comes its status line, one entry a
field, each the field's face, its text and, when it has one, its padding
in points after `+`: the left fields, then ` | ` and the right fields when
there are any. A view with a status face prints it after its id, as `in
mode-line.active` for the selected window and `in mode-line.inactive` for
one that is not. Under the default
mode line (`Editor/ModeLine.lean`) the left side is the badge of the
view's Vim state (`NORMAL` in `mode-line.state.normal`), the buffer's name
in `mode-line.buffer`, while the buffer is modified `●` in
`mode-line.modified`, while a check has found its file changed on disk
`[changed on disk]` in `mode-line.changed`, and the directory its file was
opened in; the right
side its major mode, the cursor's line:col and its position, each in
`mode-line.secondary`. A segment with nothing to say has no field: a
buffer that is not modified has no mark, and the scratch buffer no
directory. This is how a script sees a view's state, its buffer's name,
whether the buffer is modified and where its cursor is. A temporary
directory's path in the directory field is written `@DIR@` by the gate's
`sed`, as it is everywhere else.
`scene: none` means no scene has been published: the loop has not been
needed yet.

A reload whose config names a theme nobody registered is installed, and
its report's lines end with `theme: no theme is registered as `<name>``;
the echo area says ``reload: no theme is registered as `<name>` ``. A
reload whose config lists a segment nobody registered (`modeLine`) is
installed too, the segment left out: its report has a line
``segment: no segment is registered as `<name>` `` for each, after the
theme's, and the echo area says each sentence after `reload: `, joined by
`; ` (`packages/mode-line/tests/headless/mode-line`). A reload whose config chooses a
completion style nobody registered (`useStyle`, `useStyleFor`) is
installed too, its category left to the default style and the default to
the style registered first, `fuzzy` on the default set's editor (the
`completion` package's), the core's own `ranked` on an editor that
registers none: its report has a line
``style: no completion style is registered under `<name>` `` for each,
after the segments', and the echo area says each sentence after the
segments'. A reload whose config makes a display
rule whose target does not exist under the layout it chose (`displayRule`)
is installed too, the rule left out: its report has a line
`rule: display rule <n> is left out: <reason>` for each, `<n>` its place
in the `setup` from 1, after the styles', and the echo area says each
sentence after the styles' (`tests/headless/display-rules`).

What the editor loop is refused is in the scene's echo area, as
`refused: <error>`: a commit the library refused, and a text or a snapshot
that was gone when the scene was made. A view whose buffer's text was
released, by a command, is left out of the scene, so the scene line is then
followed by fewer view lines, or none. `loop: refused: <error>` is for a
program of the loop that was itself refused. None is today; the line is
there so that one would not be dropped in silence.

A job's line is printed when the editor has dealt with its result: `ok` when
the handler's command ran, `refused` when the library refused that command
and `interrupted` when the interrupt key stopped it, each rolled back,
`failed` when the job threw, and `cancelled` when a reload that installed
replaced the config that registered it. A job the script leaves running is
cancelled when the script ends.

A reload that is rejected (a file does not elaborate, an import is refused,
or `setup` throws)
prints its diagnostics and leaves the config that was loaded in place, with
its jobs still running. The exit status is 0 when the script ran to its end
or a command quit the editor before it,
1 when it could not, and 2 for a command line it does not understand. With
status 1 a line on stderr says why: the script cannot be read; with
`--render`, the render session could not be started, with the library's
reason (the system refused its render thread); a `settle`, named by its
line, reached its guard with a reload still running (a file or `setup` is
slow or does not end); a `join`, named by its line, found the editor idle
with a job still running; a `join` or an `advance` reached its guard with
work still running; an `advance` found the editor idle with nothing due; the
editor thread did not answer; or the editor loop did not end (`editor: the
editor loop had not ended …; giving up`). Each that reached a guard is a
hang: its line on stderr starts `a hang:`, after the wait's own, said once
in its guard's words (`HangGuard.hang`): `editor: a hang: <the guard's
event> had not come within M ms: the <wait> on line N`, the event the
headless mode's own guard's, or a `settle <milliseconds>`'s, `join
<seconds>`'s, `indexed <seconds>`'s or `restarted <seconds>`'s.

When the script ends or fails, the headless mode waits for its loop to
end. A loop that has not ended 30 s (the patience) after the script
stopped it is said on stderr once, `editor: a hang: the editor loop had not
ended 30000 ms after it was asked to stop; waiting for it`, and the run
then waits up to 5 s more (`Headless.hangGrace`). A loop that ends within
that grace leaves the exit status as it was: a loop slow to stop is no
failure by itself. One that does not is the failure above, with status 1,
so the run never hangs.

### What each wait ends on

Every wait of the headless driver ends on an event: what it waits for
happening, or the editor being **idle**, which no time can change. A host is
idle when the editor thread has handled every event posted before the
wait's marker, no work that can end by itself is running or queued (no job
that can run, no reload, no request on a real service, no event a job or
the reload posted and the loop has not handled), and the fake clock holds
no wait that is due ([`docs/design/concurrency.md`](../design/concurrency.md),
"The idle signal"). Its milliseconds are only a guard against a hang: a
wait that reaches its guard says the hang once on stderr and fails the run,
never passes it. What each wait waits for (`Wait.Kind`) and how each of its
rounds is judged (`Round.judge`, `lean/Editor/Headless/Wait.lean`) are said
once in the core, and the driver, a stepped host and the config tests all
wait through them ([`docs/design/concurrency.md`](../design/concurrency.md),
"One verdict, one set of kinds").

| Wait | Ends on (the event) | Hang guard | At the guard | On the stepped host |
|---|---|---|---|---|
| `settle` | The reload's end, after everything asked was handled | 30 s, or the line's milliseconds | Its hang line, then the run fails as `reloading` | The rest of the fakes; a reload in flight blocks on its wake-up, under the same guard |
| `join` | No job running, or idle with one running, which fails as `working` (not a hang) | 30 s, or the line's seconds | Its hang line, then the run fails as `busy` | The rest; a job still running at rest, asleep on the clock, answers `working` at once |
| `advance` | A wait due within the move, or idle with none due, which stalls (not a hang) | 30 s | Its hang line, then the run fails as `busy` | `dueWithin` first; else the rest, then `dueWithin`; a stall at once when nothing is due |
| The editor thread's answer, inside each wait | The loop answering the wait's marker | The wait's guard, or a `settle <ms>`'s or `join <s>`'s own | Its hang line, then the run fails as `unanswered` | None: the stepped host's turn is the driver's own, so every event sent is handled in the wait's drain |
| `journalled` | The file service's flush | 30 s | The run fails as `unanswered` | The rest, then the journal fake's drain, resolved by its own step during the rest |
| `indexed [<seconds>]` | The index written, or idle with a write in its sleep, which moves the clock past it and waits again, or idle with a background job still running, which fails as `working` (not a hang) | 30 s, or the seconds given | Its hang line, then the run fails as `unanswered` | The same loop over the rest: at rest with the write asleep, the clock is moved past it and the next rest writes the index into the file fake's model |
| `installed` | As `settle`, then the last reload's outcome (`Progress.installed`) | 30 s | Its hang line, then the run fails as `reloading`; a config not installed fails it as `notInstalled` | As `settle` |
| `highlights` | As `settle`, then the library's delivery of the focused view's tree (`Collaborators.treeDelivery`: `Ffi.syntaxSettle`, a wait in the library); a text the library has not attached is not waited for | 30 s | Its hang line, then the run fails as `reloading`; past the delivery's guard, with the text still attached, the hang line `the delivery of the focused view's tree on line N`, then the run fails as `undelivered`, with nothing read | Not run: a fixture whose script uses it is refused |
| `restarted [<seconds>]` | The loop's task ending | 30 s, or the seconds given | The run fails as `notRestarted` | The rest: a turn that ended the loop with a hand-over (`Progress.handOver`), or `notRestarted` at once with none; a fixture whose script uses it is refused |
| The loop's end | Its task, which ends once a reload it started has ended | 30 s, then `Headless.hangGrace` (5 s) | Its hang line, then the run fails as `hung`, exit 1 | The bracket's end: each job cancelled stepped to its end on the fakes |
| `idle` | Everything sent handled, then the render loop's rest (`Render.awaitRest`, on the step that records it) | 30 s | `idle: the render loop did not come to rest within M ms` | Everything sent handled to rest; with no render loop it says so |

### How the gate runs a fixture

**Every headless fixture runs stepped**, on the stepped host with the
fakes. A fixture is a file named `script` or
`<x>-script` in a discovery root or a directory directly under it, its
expected output `expected` or `<x>-expected` beside it, and its config
directory the first there is of `<x>-config` and `config` beside it and the
root's `config` (`lean/Editor/Test/Fixture/Discover.lean`). The gate's
three groups are `tests/headless/` (`mise run ffi-test`), and each
package's `tests/headless/`, `tests/packages/*`'s and the writing guide's
`docs/packages/word-count` among them (`tools/package-set.sh run`).

The harness is a package set's own executable, `fixture-test`, linked as
the editor is from a root the package-set build writes beside the
editor's (`lake -d <set dir> build :editorFixtures`;
`lean/Editor/Test/Fixture/Main.lean`), since a fixture's output depends
on the set's packages, input scheme and config base. The shipped
`editor headless` is unchanged by it. `fixture-test <sysroot> <olean
dirs> --repo <repository> run <root>...` runs the script runner
(`Headless.runOn`, the same one the CLI runs) over a host stepped on its
own thread (`Headless.Stepped.runFrom`), whose waits are answered at the
rest of the fakes (`lean/Editor/Headless/Stepped.lean`, "A wait over the
fakes"; "On the stepped host" in the table above), with the CLI's
collaborators but for the fakes: the fake scheduler and pump, the file
fake over the setup's model, the process fake, a fake clock and watches,
the recording journal and the syntax service's fake. Its working
directory is `/work/lean`, a directory of the file fake's model with one
empty file, as the gate's `lean/` is never empty. Each fixture gets fresh
fakes; only the elaborator's base is shared. Its output must be its
expected file line for line, the fakes quiescent and the library's queue
as it was; a fixture that differs fails, naming its first differing line
with both texts, and one whose run throws (a hang given up at its guard
among them) fails with `fixture-test: <script>: its run threw: <error>`,
and the harness goes on to the next fixture. It prints `fixture-test: <script>: stepped, as expected`
for each and `fixture-test: ran <n> fixtures stepped under <root>` for
each root, for people; it exits 1 when a fixture differs or a root holds
no fixture.

A script that aborts or waits for a restart (`restarted`) is always
refused stepped: its subject is a real effect, which a fixture cannot
show on the fakes. So is one that asks `highlights`
(`Editor.Test.Fixture.Setup.needsRealParse`): its subject is the library's
real parse, which the stepped stage's syntax fake does not do; the
directive is pinned over a real host by
`ConfigTest.highlightsDirectiveCheck`
(`lean/ConfigTest/Editor/SyntaxTree/Real.lean`). The restart's hand-over and the session's restore are
held by their model tests instead (`lean/ModelTest/Editor/Restart/Handover.lean`,
`lean/ModelTest/Editor/Restore/`).

**Seeds go in a setup** (`Editor.Test.Fixture.Setup`, keyed by the
script's path): the model directory `@DIR@` stands for and what `@FILE@`
stands for, the checked-in files and trees copied into the file fake's
model, what is scrubbed of the output (the directory, written back as
`@DIR@`; the `job ` lines, where the gate dropped them), after-checks (a
model file equal to a checked-in one, no line starting with a prefix),
scripted process answers, another working directory, and another config
directory, a path from the repository's root read in place, never copied,
in place of the one discovery found (`config`; `tests/headless/default-config`
names the shipped `config/default`). The core's
setups are `Setup.core`; a fixture whose run reaches a package's processes
takes its setup from that Lake package's fixture support,
`<P>Test.FixtureSupport`, whose `support` the package-set build hands the
set's harness, which takes its setups after the core's (`fixturesRootSource`
in `lean/lakefile.lean`; `Support.merge`), so the process answers are
built from the package's own command lines and the core never repeats
them. A script holding a placeholder no setup says
what it stands for is refused, and so is a fixture with no expected file
and no after-check. **`expected` is never edited to fit a stepped run**:
it is the CLI's. A stepped run that differs is a fake that answers unlike
its adapter, fixed with a failing property of that port's contract first;
else a missing seed, added to the setup; else a real effect, which
belongs in a test of the adapter that has it, not in a fixture.

**A package's fixture support brings setups and service fakes**
(`lean/Editor/Test/Fixture/Support.lean`): a package whose fixtures need a
setup, or a package service the stepped host does not have (its package
services are its fakes alone), declares `support :
Editor.Test.Fixture.Support` in its module `<P>Test.FixtureSupport`. The
package-set build finds that module by its name, as it finds an entry
module, and only the harness's generated root imports it, handing
`Main.run` the supports in the set's order; the editor's root imports
none, so no fake is linked into an editor. The harness's setups are the
core's, then each support's (`Support.merge`, which refuses a script two
declare a setup of, naming both), and each run makes each support's fakes
afresh (`Harness.fakes`), held to quiescence at the end like the rest. A
set with no support runs as before.

## A package's fixtures

A package outside the core keeps its headless fixtures in its own
directory: `<package>/tests/headless/<name>/`, each a `config/`
directory, a `script` and an `expected`
([packages.md](../design/packages.md), "A package's tests and the gate's
steps over them"). `mise run ffi-test` runs them on the fixture harness of
each package set that holds the package, stepped, once a package
(`tools/package-set.sh run`, "How the gate runs a fixture", above): each
must print exactly `expected`, or the harness exits 1 and the step fails.
Run through the CLI, the set's editor prints the same:

```console
$ cd lean
$ ../tests/packages/.lake/build/bin/editor headless "$(lean --print-prefix)" .lake/build/lib/lean ../tests/packages/greeting/tests/headless/hello/config ../tests/packages/greeting/tests/headless/hello/script
reload 1: installed, 1 files, 0 commands
run greeting-hello: ok
scene 0x0, focused 0, echo "hello from the greeting package", echo padding 8, preedit -, theme "default"
view 0 0,0 0x0: "", scroll 0, selections 0..0, padding 8 8
status 0 in mode-line.active: mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 | mode-line.secondary "1:1" +4, mode-line.secondary "All" +4
```

- **The harness is the set's**, `tests/packages/.lake/build/bin/fixture-test`
  for the fixture set, as the editor is: the package's command is
  compiled into both. The editor of the default set, which does not hold
  the fixture package, answers `run greeting-hello: no such command` to
  the same script.
- **The `.olean` directory given is the core's.** Config is elaborated on
  the set's base, `Editor` and then the entry module of each package of
  the set outside the core, and the editor finds a package's modules
  through the record the build wrote beside it. So a fixture's config can
  name a package's declarations, as
  `packages/shipped-themes/tests/headless/package-names` and
  `packages/compile/tests/headless/config` do, and can bind and run a
  package's commands by name.
- **The standing fixtures under `tests/headless/` are the core's**, run on
  the default set's harness, and none of them changed when the editor came
  to be built from a package set. Five lines of three of them changed
  when the compile mode moved into a default package, for the order it
  registers in, three lines of two when the command prompt and the
  binding search did, and five lines of three when completion at point
  and the minibuffer did: the `commands:` lines twice, and `SPC :`'s
  listing in `tests/headless/default-config`
  ([packages.md](../design/packages.md), "Registration order is
  visible"). `tests/headless/default-config` runs the default
  config (`config/default`), stepped on the fakes with the shipped
  directory as its setup's config, in an empty working directory `/d/cwd`
  whose fallback lister and filter answer nothing as `find` and `fzf` do
  there (the workspace package's `WorkspaceTest.FixtureSupport`, built from
  its `Lister.fallback` and `FindFile.filtering`): `SPC :`
  and `SPC ?`, run from the binding search as their keys would run, open
  the command prompt and the binding search. The binding search lists its
  workspace, project-search, working-set and `SPC b` keys, and `SPC f f`,
  `SPC p f`, `SPC SPC`, `SPC p p`, `SPC p w`, `SPC p b`, `SPC s p`, `SPC /`, `SPC *`,
  `SPC k a` and `SPC k o`, run the same way, open their prompts (`Open file: `,
  `Find file in @DIR@/cwd: `, `Search @DIR@/cwd: `) or say why they
  cannot (`project-switch: no project is remembered; remembered projects are
  kept for this run only: no state directory`,
  `find-file-in-project: scratch is in no project`,
  `project-buffer-switch: scratch is in no project`, `E348: No
  string under cursor`, `working-set-add: scratch has no file`,
  `working-set-open: scratch has no workspace`). The editor runs in an
  empty working directory, written `@DIR@/cwd`, so what starts at the
  working directory or searches it is the same on every machine.
- **`tests/headless/working-set-from-search`** is project search and the
  working sets together, on the default set's editor with no config: `:e`
  opens a file of a tree that is a workspace by its marker `.project`,
  `project-search` searches `needle`, in two of its files, a row of the
  results is added to a new working set (`found: added b.txt:3`, the
  file's range, not the results'), and `working-set-open` shows that row
  of the file as the set's one excerpt, nothing drifted, which `RET`
  visits. A search's deliveries are what the library has found when its
  job reads it, so how many there are differs from run to run on a real
  host: its setup leaves the job lines out, and a scene line carries no
  count of the scenes published.
- **`packages/workspace/tests/headless/two-projects`** is the
  project-switching roadmap's two-project workflow, the workspace package's
  own fixture, run on each set's harness that holds the package: a tree of
  two projects, `alpha` and `beta`, each a workspace by its marker
  `.project`, so no git is needed. `:e` opens a file of each and `:bd`
  closes `beta`'s; `SPC p p` lists `beta` first, and `C-t` on it opens
  `beta`'s finder with still one tab; `beta.txt` accepted opens in a new
  tab named `beta@beta`, the first tab unchanged; there `SPC p b` lists
  `beta.txt` alone and `SPC b b` every open buffer. Its setup is the
  package's fixture support (`WorkspaceTest.FixtureSupport.twoProjects`):
  git answers as outside a repository in both projects, the fallback lister
  and fzf at `beta` answer as the CLI's run's did, and the job lines are
  left out. Its config binds the default config's keys of the workflow,
  which the script presses through the binding search.
- **`tests/headless/environment-sources`** is the default set's wiring of
  a child's environment, the one check that the set registers the `mise`
  package's directory source and the `login-shell` package's base, and
  chooses that base: its config's command `layers` reads the installed
  registry through `environment-api` (`EnvironmentApi.ofRegistry`, with
  the base the registry names, `RegistryRequest.environmentBase`, as the
  host reads them at a reload that installs) and says the base and the
  directory sources it gives in the window mode, with the home directory
  `/u`, and in the headless mode. With no setting, `base login-shell in
  /u, probed by /usr/bin/printenv SHELL, /usr/bin/id -P, else /bin/zsh;
  mise first of /u/.local/bin/mise, /opt/homebrew/bin/mise,
  /usr/local/bin/mise, else skip | headless: base inherited; none`
  (`LoginShell.program`, `Mise.candidates`); with `Mise.executable
  "/opt/mise"` in config (`executable-config/`), `mise at /opt/mise` in
  both, config's value replacing the package's, over the same bases. A
  set that drops `mise`, from its lakefile's requires or its entry
  modules, says `none` for the directory sources and rejects the second
  config; one that drops `login-shell` says `base inherited` in both
  modes. A config
  that calls `Mise.executable` twice (`twice-config/`) is rejected, its
  diagnostic saying the setting `Mise.executable` is set twice. It starts
  no child.
- **The fixtures of the four features that moved in the
  features-as-packages roadmap's phase 3 are their packages'**:
  `packages/mode-line/tests/headless/mode-line`, the core's until then;
  `packages/execute-command/tests/headless/command-prompt` and
  `packages/binding-search/tests/headless/binding-search`, written on the
  editor with both features in the core and moved with their config's
  import changed (`import ExecuteCommand`, `import BindingSearch`). The
  command prompt lists every registered command, and a set may register
  more than `Loop.inlineMatches` or fewer (the default set registers more
  since project-switching phase 2 added `project-forget`), so on one the
  prompt is matched by a `completion-match` job and on another inline: its
  script `join`s after the typed text, which waits for that job or for
  nothing, and its setup (`ExecuteCommandTest.FixtureSupport`) drops the
  `job ` lines, so one expected file holds on every set. The core's
  `tests/headless/default-config`, which runs on the default set alone,
  `join`s after opening the command prompt and expects the match job's
  lines.
- **The fixtures of the three features that moved in its phase 4 are
  their packages'**: `packages/minibuffer/tests/headless/prompt` and
  `candidates`, and `packages/at-point/tests/headless/at-point`, the
  core's until then, the last with the shared config it ran on copied in
  as its `config/`; `packages/completion/tests/headless/completion-choices`,
  a config that defines `Completion.Displays.minibuffer (rows := 2)` and
  chooses `Completion.Styles.orderless` for a category of its own, and
  `packages/at-point/tests/headless/at-point-tuned`, both written on the
  editor with the features in the core and moved with their config's
  imports changed (`import Completion.Styles`, `import
  Completion.Displays`; `import AtPoint.Words`).
- **The compile mode's fixtures are its package's**:
  `packages/compile/tests/headless/ex-names`, in which each of `:next-error`,
  `:previous-error`, `:recompile`, `:kill-compilation`, `:compile` and
  `:compile-command`, typed in an editor that has compiled nothing,
  reaches its command (`next-error: no locations in lean`, the prompt
  `Compile command: `, and so on; `lean` is the working directory's last
  name, where the gate runs the editor); and
  `packages/compile/tests/headless/config`, a config written on
  `Compile.cargoMode`, `Compile.Format` and `Compile.shipped`; and
  `packages/compile/tests/headless/shipped-formats`, whose config hands
  canned output of cargo, lake and mise to the compile mode's reader with
  the shipped modes' formats and says the locations found (`cargo-mode
  reads 1 of #[rustc, general]: rustc error proj/src/main.rs:4:18 rows 2-8
  mismatched types`), with no process and only relative paths. A run of a
  child through a host is no static fixture: the package's linked test runs
  one on a stepped stage, the child the stage's process fake
  (`CompileTest.compileHostChecks`).
- **The REPL's Vim fixture is `repl-fakes`'**:
  `tests/packages/repl-fakes/tests/headless/vim-transcript`, on the fixture
  set's harness, the REPL buffer under the real Vim scheme. `:repl
  fake-lean` opens the REPL of repl-api's fake backend, which the fixture
  package registers, and `:repl-send` sends `go`, whose reply streams a row
  a step: config's `step-lean` starts the package's job `repl-fake-step`,
  which releases the turn's next beat, and an `advance 50` passes the
  session job's pause. While it streams, `k` and `j` in the transcript
  move one line each, `C-p` goes to the turn's input row and `C-n` says
  `repl-next-turn: no turn after the cursor`; `v` and `j` select `5..12`,
  which a streamed row leaves as it is, and `y` then `G$p` put the yanked
  text in the input region. After the turn ends, `v`, `j` and `l` select
  `5..13` and `y` then `G$p` put it at the region's end; `:bd` closes the
  buffer, which stops the session. Its service is repl-api's fake from
  `repl-fakes`' fixture support. It is stepped only: through the CLI the
  fake backends' service is missing and the session is refused.
- **The conversation's fixture is `acp`'s**:
  `packages/acp/tests/headless/conversation`, in which `:e` opens a text
  file beside the working directory's marker (a text file of no language,
  so `lsp`, also in the fixture set, follows no buffer), `:agent-start`
  starts a session in its workspace, the view's cursor at the start of the
  input region, `:agent-prompt Read notes.txt.` and an `advance 50` past the
  session job's pause show the reply, the tool call with its final diff
  (its rows are in the buffer under a fold of the core's, which a scene
  does not print), the usage, the
  title and the mode the session reports, the header's fields in view in
  their `agent.header` faces on each scene's `decorations` line, the
  prompt and the reply as their text, `/Edit` finds the call and `<Tab>`
  (the core's `fold-toggle`) toggles its fold with the text unchanged,
  `:agent-cancel` says there is no turn in flight
  and `:agent-stop` ends the session. Its service is `agents-api`'s fake
  over the fixtures' script (`Fake.fixture`, which answers this
  fixture's prompt as the conversation script does), from `agents-api`'s
  fixture support, and
  its agent's child the process fake's, paused for ever, from `acp`'s. It
  is stepped only: through the CLI it would start the user's real
  `claude-agent-acp`.
- **The REPL fixtures on acp's backend are `acp`'s** (repl-mode phase 5):
  `packages/acp/tests/headless/repl-reply`, `repl-permission`,
  `repl-interrupt` and `repl-resume`, on the same fakes, each opening
  `notes.txt` and running `:repl claude-code` in its workspace: a reply as
  one rendered item and the tool call drawn by the chat's view, the status
  said by config's `repl-status`; a permission request answered by
  following its `Yes` span; a turn interrupted mid-flight; and, through
  config's `claude-code-resumed`, whose start names `sess-0001`, a resumed
  history and a new turn's reply of its own. The service `acp-repl` is
  made by the harness over its stepped completions.
- **The server-table fixture is `lsp`'s**:
  `packages/lsp/tests/headless/server-table`, whose config registers a
  TOML server, `taplo lsp stdio` rooted at `taplo.toml`, beside the Lean
  server `lsp` ships. `:e notes.toml` and an `advance 50` past the session
  job's pause start that command in the working directory and check the
  session, which `:lsp-sessions` says; `:e Main.lean` then starts Lean's
  `lake serve` there, a second session; and `:bd` twice ends both, so
  `:lsp-sessions` says `none`. Its service is `lsp-api`'s fake over the
  canonical script, from `lsp-api`'s fixture support, and its servers'
  children the process fake's, paused for ever, from `lsp`'s, which also
  lays out the working directory's files. It is stepped only: through the
  CLI it would start the user's real `taplo` and `lake serve`.
- **The transient's fixture is `transient-menu`'s**:
  `packages/transient-menu/tests/headless/transient`, whose config defines
  the transient `test-transient` through the interface package
  `transient-api` (`import TransientApi`, a module of the set, which the
  base reaches through `transient-menu`'s entry module) and binds `<F2>` to
  it: `<F2>` opens its float, listing each key, its description and its
  argument, the float's `decorations` line showing each key in
  `transient.key` and the switch's and the option's arguments in
  `transient.inactive-argument`; `- s` toggles the switch to on, its row's
  text the same and its argument now in `transient.argument`; `- o` asks
  `An option: `, and the answer `v` is shown in its row, in
  `transient.value`, with the focus back on the float; `x` runs
  config's recorder with exactly `[--switch, --option=v]`, closes the float
  and gives the focus back; reopening shows those values; `- s` and
  `<Escape>` run nothing and keep them, as the next opening shows; `z`
  says `z: not bound in test-transient` with the menu open; and `q`
  closes it.
- **`vc-dispatch`'s fixture is `version-control`'s**:
  `packages/version-control/tests/headless/vc-dispatch`, whose setup is the
  package's fixture support (`VersionControlTest.FixtureSupport`): a
  repository `@DIR@/r` with no commit yet, `a.txt` added and changed since
  and `b.txt` untracked, so the `.git` marker finds its workspace and the
  gutter tracks nothing. `:e` opens `a.txt`, `vc-status` shows the status
  and the cursor goes to `a.txt`'s Unstaged row; `SPC m ?`, run from the
  binding search as its keys would run, opens the `vc-dispatch` float
  listing its twelve commands; and `s` stages `a.txt`, the float closes, and
  the status read after the stage shows `a.txt` staged alone, the status
  buffer's mode line showing no modified mark. Each read is
  followed by `vc-status-recent`, the read of `HEAD`'s recent commits and
  the remotes, which finds no commit and no remote, so the buffer draws no
  Recent commits section and says nothing. Its git
  answers are built from version control's command lines and the
  repository model, the read after the stage answered only once the stage
  has run (`Process.Script.after`), as real git's was when the CLI made its
  expected file, run in a repository made with `mktemp -d
  /private/tmp/vc-dispatch.XXXXXXXX`.
- **`vc-push`'s fixture is `version-control`'s too**:
  `packages/version-control/tests/headless/vc-push`, whose setup is the
  same support's (`FixtureSupport.pushProcesses`): a repository with
  commits, `main` one commit ahead of its upstream `main` of `origin`, a
  bare repository beside it. A born repository's file would be tracked by
  the gutter, whose watch a `join` would wait on for good, so `:e` opens
  `a.txt` through `@DIR@/link`, a link to the repository in the CLI's run:
  its path is not under the workspace's root, which git's finder names with
  links resolved, and the gutter tracks nothing. `vc-status` shows the
  upstream line, ahead 1, and the Unpushed section; `SPC m P`, run from the
  binding search, opens the push transient's float, which redraws with
  `u` described as the upstream, `origin/main`, once the repository read
  its opening starts (`vc-repository-read`) lands; and `u` pushes to the
  upstream: the push is said, and the status read after it shows the
  branch even with its upstream and no Unpushed section. Its git answers
  are the finder's in the link and the repository model's, every answer
  after the push the model's own once the push has started
  (`Process.Script.after`), the ids those real git gave the commits made
  with a fixed author and time, as the script's comment says, in a
  repository made with `mktemp -d /private/tmp/vc-push.XXXXXXXX`.
- **An editor without the compile package**: a host of the core alone is
  handed no package, so it has nothing of the compile mode and `compile`
  as an ex name is not bound there (`ModelTest.packageChecks` and
  `ConfigTest.hostChecks`: a host handed no package registers nothing).
  The editor
  linked from `tests/empty-set` ran a fixture of it,
  `core-ex-names`, until the features-as-packages roadmap's phase 7, when
  that editor lost its input scheme with evil and the fixture was retired.
