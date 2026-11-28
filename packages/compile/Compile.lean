import Compile.Contribution
import Compile.Errors
import CompileApi
import CompileApi.Format
import CompileApi.Listing
import Editor.Api
import Editor.Command.Call
import Editor.File
import Editor.Jumps
import Editor.Link
import Editor.Links
import Editor.Mode
import Editor.RichText
import Editor.Workspace
import FilesApi
import ShellApi

/-!
# The compile mode: `compile` into a workspace's compilation buffer

Emacs's `M-x compile`, one per workspace: a build or a test command runs as
`/bin/sh -c <line>`, and its output arrives in the workspace's compilation
buffer while editing goes on (`docs/design/keymaps-and-modes.md`, "The
compile mode, as built"; `docs/design/projects.md`). Written over the
editor API (`Editor/Api.lean`) and the job port (`Editor/Job.lean`). A
command may not wait and a job may, so a compile is the command `compile`,
which starts the job `compile-run`; the job, which runs the child and posts
its output as it comes (`post`); and the commands the posts and the job's
end run. The commands, the job and the mode as compiled code registers them
are in `Compile/Compiled.lean`. The run panel, `*run*`, is a second kind of
the same record over the same job ("Two kinds of record"), whose commands
are in `Compile/Run.lean`.

**It is a package, not a module of the core**: the library of the Lake
package `compile` (`packages/compile/`), a default package the default set
requires (`docs/design/packages.md`, "The default package `compile`"). Its
modules are named `Compile.…` and import only modules of the core's API;
paths written `Editor/…` here are the core's (`lean/Editor/…`). Its
declarations keep the namespace `Editor.Compile`, which the core's own
vocabulary for it is in already (`Compile.Contribution`, `Compile.Format`,
in `packages/compile-api/CompileApi.lean` and `packages/compile-api/CompileApi/Format.lean`), so
config writes `Compile.cargoMode` as it did. What stays the core's: that
vocabulary, the listing of computed commands with its job and its store
(`packages/compile-api/CompileApi/Listing.lean`), and the faces `compilation.*`
(`Editor/Face/Vocabulary.lean`).

## The scope

A compile belongs to the focused buffer's **scope** (`Scope`): its
workspace and project; for a buffer with no workspace, the directory its
`compile-directory` local names, which a directory's compilation buffer has;
else its file's directory; else the editor's working directory
(`EditorState.workingDirectory`). So a buffer with no workspace uses its
file's directory as a workspace of its own, and in a compilation buffer the
commands act on its own scope. A scope's label is its workspace's
(`Workspace.label`), or its directory's last component; its place (`Place`)
is what crosses as job arguments and keys its state and its job
(`Place.jobKey`: `compile <location>` or `compile directory <path>`), so
compiles in two workspaces run at once and never touch each other.

Each scope keeps a `Record`: the number of its compilation buffer, found by
it and never by its name; the last line it ran and the directory it ran in;
how many runs it has started; the run in flight, with its line and the
clock's reading when it started (`Watch.now`); the locations its last run's
output gave ("Locations"); the current location ("Stepping"); and the
on-modes its last run started with ("The hook"); and three fields a run
record or the compile record alone uses: the day its last run substituted
(`day`, a run's), how its last run ended and how long it ran (`ended`, a
run's) and the kind whose buffer last got the child's output (`latest`,
the compile record's; "Stepping"). A workspace's is in its
store (`store`), a directory's in the unscoped store, by directory
(`directoryStore`), so each workspace has its own error list and current
location. Both stores are at version 3, the version that added the run's
modes: a record written before the three later fields has none of them,
and reads with none, none and `compile`, as a site with no message does
(`Compile/Errors.lean`), so the version was kept. They live for the
session. Each post decodes and re-encodes
the record with every location so far: fine for hundreds of locations, and
revisited if a measured build says otherwise. The lines compiled are a history, newest first, each
once (`Shell.remember`): the project's (`historyStore`), so every worktree of
a codebase offers the same lines, or for a directory scope the unscoped
store's, which every directory shares. A line is recorded when its run
starts.

## Two kinds of record

A scope has two records, one of each kind (`Kind`): `compile`'s, for the
compilation buffer, and `run`'s, for the run panel `*run*`
(`Compile/Run.lean`). They are kept apart, in stores of their own
(`Kind.store`, `Kind.directoryStore`: `run` and `run-directories`, at
version 1), with histories of their own (`Kind.historyStore`:
`compile-history` and `run-history`), so a run never clears a compile's
list. What differs is data on the kind: the job key (`Kind.jobKey`,
`compile <location>` or `run <location>`, so a compile and a run of one
workspace run at once), the output command (`Kind.outputName`), the
buffer's mode (`Kind.modeName`), its name (`freeBufferName`), its first
line (`Kind.firstLine`, a compile's header or a run's empty row) and where
it is shown with no display rule that matches (`Kind.fallback`). The code
both use takes a kind, `compile` by default: `recordOf`, `setRecord`,
`history`, `remember`, `prepare`, `showFrom`, `start`, `current` and
`visitLocation`.

- **One job.** A run is started as a compile is, on `compile-run`; the
  order carries its kind (`Order.kind`), and the job posts to the kind's
  output command with the kind's arguments (`outputArguments`): a compile
  its lines, a run how many of them are standard output's first, so the
  panel tells the two streams apart. Inside one delivery standard output's
  lines come first, then standard error's, in both buffers. The job's end
  is the kind's (`runWorkWith`): the job a host is handed, `runWork`
  (`Compile/Run.lean`), ends a compile with `finished` and a run with its
  own.
- **The stored line and the run line.** `start` runs one line and keeps
  another as the record's last line and in the kind's history: a run keeps
  its line with `{day}` and runs it with the day put in.

## The commands

- **`compile`** (`compileName`): a location that cannot run commands
  (`Location.can`) refuses before anything is asked or started. With no
  line, or an empty one, it prompts, `Compile command: `, with the scope's
  last line as its text, or with none the first command the buffer's
  on-modes offer ("The hook"), and the scope's history as its candidates,
  and the answer comes back to it; an empty answer says `compile: no
  command`. With a line it starts the run ("The run"), in the first
  on-mode's root, or the scope's root with none.
- **`compile-command`** (`commandName`): the same location refusal; then,
  with no command any on-mode offers, it says `compile-command: no mode
  gives commands in <label>` and asks nothing. With no answer it prompts,
  `Mode command: `, empty, with the offers as candidates, `<name> (<mode>)`,
  in on-mode order ("The hook"). The answer chooses an offer, its whole
  candidate first, then a bare name (`chooseOffer`), whose line runs in its
  mode's root with no second prompt, through the same restart rule; an
  answer that chooses none says `compile-command: no command <answer> in
  <label>`, and an empty one `compile-command: no command`. No key binds
  it; it is a command and an ex name.
- **`recompile`** (`recompileName`): the same location refusal; then the
  scope's last line, in the directory it ran in, with no prompt; with none
  it says `recompile: nothing has been compiled in <label>`.
- **A restart asks first.** When the scope's own run is in flight, `compile`
  and `recompile` open a prompt, `Kill the compilation running in <label>?
  (y or n) `, whose continuation, `compile-confirm` (`confirmName`), starts
  the run on `y` or `yes`, in any case, which cancels the old job through
  its key and empties the buffer; any other answer says `<command>: left
  the compilation running in <label>`, and a cancelled prompt runs
  nothing.
- **`kill-compilation`** (`killName`): with the scope's run in flight, its
  job is cancelled by its key, which kills the child with its process
  group, the run is cleared, and `Compilation killed after <elapsed>` is
  appended and said with the label; with none, it says so.
- **`compile-visit`** (`visitName`), which no key runs: a location's link
  names it, with the scope's place and the location's index, and it visits
  that location, focusing the visiting view ("Stepping").

## The run

A start (`start`) runs the line in the directory it is handed: the first
on-mode's root, or the workspace's root, or the scope's directory; a start
that is refused is said, `compile: <refusal>`. Then the
scope's record keeps the run, and the compilation buffer is made, or its
text replaced by the header line:

- **The buffer** is the scope's kept buffer while its number still names a
  buffer; otherwise one is made, read-only (`BufferId.setReadOnly`), with
  the scope's workspace or its `compile-directory` local, named
  `*compilation: <label>*`, or, when that is taken, `*compilation: <label>
  (<parent>)*` with the last component of the root's parent directory, then
  the first free name of that (`EditorState.freeName`).
- **The header line** is `<label> in <directory>: <line>`.
- **Its mode**: a made buffer is given the major mode `compilation`
  (`BufferId.setMajorMode`) before it is shown, so a display rule can
  match the mode.
- **Shown** where config's display rules say, for the opener `compile` or
  `recompile` (whichever asked), asked from the asking view
  (`BufferId.display`, `Editor/DisplayRules.lean`): a window that shows it
  already is reused, so a recompile while it is open opens nothing; with
  no rule that matches, it opens in a new window at the end of the tiled
  list, the stack, and the focus stays where the user is editing, since
  compile passes `false` as the fallback's focus. A rule that matches
  keeps its own focus (decided 2026-11-17).

The job (`runWork`) starts the child as a streaming one, lines on both
streams, under `lineBound` a line, its input closed, and reads it: each
delivery's lines, standard output's then standard error's, decoded by the
store's escape rule (`File.decodeBytes`) with one trailing `\r` dropped, are
posted to `compilation-output` (`outputName`) while the child runs, with a
pause of `batchPause` after each, so a fast child is posted at most twenty
times a second and its output batches meanwhile. The delivery that ends the
child, a refused start and a refused read finish the job with `finished`.

**Following.** Before lines are appended, each view showing the buffer
whose cursor is on its last line, or on the empty row after it (its row is
at least the text's lines less one, `TextId.lineCount`), follows; after,
each follower's cursor is put at the start of the new last line, its shape
kept, and the loop's cursor-follow scrolls it into view. A view whose
cursor was moved up is left where it is. A restart puts every view's cursor
on the header line, so all follow.

`compilation-output` and `finished` act only while the scope's run in
flight is theirs, so a killed or replaced run's late output is dropped.
Each finds the locations in its lines ("Locations"), then appends the
lines' rich text to the kept buffer (`BufferId.appendRichText`, which
writes inside `BufferId.writing`): the lines, each ended with a line feed,
with a span and a link per location ("Faces and links").
`finished` then appends the last line, `Compilation <how> after <elapsed>`
(`lastLine`), clears the run and says `<label>: <last line>` in the echo
area. A compilation buffer closed while its run ran gets no output; the end
is still said.

## Locations

The error formats (`packages/compile-api/CompileApi/Format.lean`), read by the matcher
(`Compile/Errors.lean`), find the locations of a
run's output as its lines arrive, not at its end: `compilation-output` and
`finished` scan the lines they are about to append (`noteSites`, `scan`),
from the row and byte offset where they will start, the buffer's line
count and length before the append (`endOf`), with the text of the row
before them when it is output, so a lead line that came in an earlier post
is seen, and keep the locations in the scope's record. The header line and
the last line are never scanned, and a run whose compilation buffer was
closed finds none.

- **The formats** a run's output is read with are its on-modes'
  contributions' formats, in on-mode order, then the general format
  (`formatsOf`, `Compile/Contribution.lean`): so a line two formats
  read is the nearest mode's location.
- **A relative file** resolves against the directory the run ran in (the
  record's last directory, which `start` set for this run), lexically
  (`resolve`). Make's `Entering directory` lines are not tracked.
- **Faces and links.** The compilation buffer is built from rich-text
  descriptions (`Editor/RichText.lean`): `prepare` writes the header line
  alone, and each append adds its lines' tail (`tailOf`). Each new
  location's text, from its file through its line or column, is a span
  (`Site.span`) in its severity's face (`Severity.face`):
  `compilation.error`, `compilation.warning` or `compilation.note`; and a
  link over the same bytes (`Site.link`), whose target is the command
  `compile-visit` with the scope's place and the location's index, and for
  a location of `*run*` the kind after it (`Kind.visitArguments`), so the
  visit reads the run's list. A joined continuation line gets neither. The loop draws the spans under the last
  search's matches, and the links in `text.link` under the spans
  (`Editor/Loop.lean`, "Decorations"). The target is a command, not a
  file location: the links mode's keymaps go first in a buffer with links
  (`Config.Registry.activeMaps`), and a location target would be visited in
  the compilation buffer's own window and never made current. Its stops,
  wrap indents and foldable ranges stay empty.
- **A rerun resets them.** `start` writes the scope's record with no
  locations and no current one, and `prepare` writes the kept buffer from
  the header line alone, which empties its spans and links with its text.
  Only that scope's record is written, so a rerun in one workspace leaves
  every other workspace's list as it was.

## Stepping

Each scope's list has a current location (`Record.current`), none at
first. Three commands visit a location and make it the current one,
`compile-goto-error` through the `compile-visit` a location's link names:

- **The list** is the focused buffer's scope's (`Scope.of`), so in a buffer
  of another worktree, project or directory it is that one's list, and in
  a compilation buffer its own scope's. A scope has two lists, the
  compile's and the run's ("Two kinds of record"), and the one stepped is
  `stepKind`'s: in the scope's kept `*run*` buffer the run's, in its kept
  compilation buffer the compile's, and in any other buffer the list of
  the kind whose buffer last got the child's output (`Record.latest`, the
  compile record's, which `compilation-output`, `finished` and the run's
  output and end set whenever they append the child's lines), as Emacs's
  `next-error-last-buffer`. A step writes only the record of the list it
  steps, so a run never moves the compile's current location.
- **`next-error`** (`nextName`) visits the first location from none, else
  the one after the current; **`previous-error`** (`previousName`) the one
  before the current, and stops from none as from the first. A step past
  either end changes nothing and says `next-error: no more locations in
  <label>` or `previous-error: no earlier locations in <label>`; an empty
  list says `<name>: no locations in <label>` (`stepCommand`).
- **`compile-goto-error`** (`gotoName`), in the scope's kept compilation
  buffer or its kept `*run*` buffer, follows the link at the window's
  cursor (`Links.shownLinks`, `Link.at?`, `Links.followTarget`): a
  location's link runs `compile-visit` (`visitName`, `visitCommand`), which
  visits the location its arguments name in that buffer's list, a run's
  link naming the kind after the index (`Kind.visitArguments`). So it
  follows the link's target, not the cursor's row, and the links mode's
  `RET` (`link-follow`) takes the same path. Off a link, a joined
  continuation row or a location's message among it, it says
  `compile-goto-error: no location at the cursor`; in a buffer that is not
  its scope's compilation buffer, `compile-goto-error: <name> is not a
  compilation buffer` (`gotoCommand`). `compile-visit` with arguments that
  name no location says `compile-visit: no such location`.
- **A visit** (`visitLocation`) makes the location current, puts the
  cursor of every view of the kept compilation buffer on the location's
  first byte, its link's start, so the mode's `activate` after a step is
  on the link, and visits its file through the files
  implementation's `visit` (`files-api`, `FilesApi.files?`), recording a
  jump, at its line
  and column, both as printed: row `line - 1` and the column less the
  format's column base, in characters, or the row's start with no column.
  The visiting view (`visitingView`) is the asking view, unless that shows
  the scope's compilation buffer: then the first other view that is not
  the minibuffer's, else a new view split from the asking one, placed as
  the layout places a split, else the asking view. With no files
  implementation the location is made current all the same, and the
  command says `FilesApi.noImplementation` under its name and visits
  nothing.
- **Focus.** `compile-goto-error` and `compile-visit` focus the visiting
  view, as Emacs's `RET`; `next-error` and `previous-error` asked from a compilation buffer
  (by the ex line) keep the focus there, as Emacs's
  `next-error-no-select`; asked from any other view, the visiting view is
  that view.
- **Only these change the current location.** Moving the
  compilation buffer's cursor by hand changes nothing; a visit moves that
  cursor, so a view of it that followed stops following.
- **A file that is not there** is said by Files (`Files.notOpened`): the
  location is current and the compilation buffer's cursor on it, and no
  buffer is made, no other cursor moves and the focus stays.

## The hook

Minor modes give the compile mode what fits a kind of project
(`Compile.Contribution`, `packages/compile-api/CompileApi.lean`). A buffer's
on-modes (`Workspace.onModesOf`, `packages/compile-api/CompileApi/Listing.lean`), nearest
root first, then in registration order, decide where a run goes, what
`compile` offers and how the output is read. The contributions are read at their
extension point through the hook (`Compile.hook`, `packages/compile-api/CompileApi.lean`),
so a reload's change holds from the next command.

- **Where.** With on-modes, `compile` runs its line, typed or default, in
  the first on-mode's root; with none, in the scope's root.
- **The default.** `compile`'s prompt holds the scope's last line when it
  has one, as projectile keeps the last command per project; else the
  first command the on-modes offer (`offers`); else nothing. Its
  candidates stay the scope's history.
- **The run's modes.** A run keeps its on-modes in the scope's record
  (`Record.modes`), so `recompile`, the restart prompt (whose continuation
  carries them) and the scan of its output use the modes it started with.
  In the scope's own compilation buffer, which has no file and so no
  on-modes of its own, `compile` uses the record's (`modesOf`).
- **Named commands.** `compile-command` offers every on-mode's commands
  (`offers`) and runs the chosen one's line in its mode's root, or in the
  directory the command names.
- **Computed commands.** A use, `compile`'s prompt and every path of
  `compile-command`, first checks the on-modes' listings in the scope's
  place (`refreshScope`, `packages/compile-api/CompileApi/Listing.lean`), which reruns a
  listing whose markers' stamps changed, or after a reload; that use
  offers what was last listed, and a new list is offered from the use after
  the check's job's command arrives. The commands listed are offered with
  the contribution's own (`listedCommands`, `offers`).
- **Formats.** A run's output is read with its modes' formats, then the
  general one ("Locations").
- **Project commands.** Project commands (`projectCommands`,
  `packages/compile-api/CompileApi.lean`) have one source: the hook, which
  holds config's latest and then a package's, keyed by the project's identity. `compile` and
  `compile-command` take the scope's project's from it (`hookOffers`), and
  `projectSettings` reads a mode's settings from it, so a reload's change
  holds at the next read in any open buffer, with or without a compile
  first, and every worktree of the project reads the same. Nothing copies
  them into a store. They are offered only while their mode is on. A
  directory scope has no project, and no project commands.

## The mode

`compilation` (`mode`), whose buffer is read-only to editing commands
(`Editor/Command/Dispatch.lean`, "Read-only buffers"). It fills two roles:
`refresh` with `recompile` and `activate` with `compile-goto-error`. It
leaves `next-item` and `previous-item` unfilled: under the Vim scheme those
are `j` and `k`, which stay motions in a compilation buffer, so
`next-error` and `previous-error` are commands and ex names only, and no
global key binds them. Where the links mode is registered (the package
`link-commands`), its keymaps go first in a compilation buffer, which has
links: `activate` is its `link-follow`, which on a location follows the
link to `compile-visit`, the path `compile-goto-error` takes, and off one
runs the mode's own `activate`; `next-link` and `previous-link` move
between the locations.

Pinned by `CompileTest.compileChecks`, `CompileTest.compileErrorChecks`,
`CompileTest.compileLocationChecks` (the stepping across two lists among
them), `CompileTest.compileLinkChecks` and `CompileTest.compileHookChecks`, on the
loop's driver over the editor's models, the job model and the process
model, and over the real process service by `CompileTest.compileRunChecks`,
in the package's linked test, which also runs a compile in a headless host
(`CompileTest/Linked.lean`).
-/

namespace Editor.Compile

/-- The name the command that compiles is registered under. -/
def compileName : String :=
  "compile"

/-- The name the command that reruns the scope's last line is registered
under. -/
def recompileName : String :=
  "recompile"

/-- The name the continuation of the prompt that asks before a restart is
registered under. -/
def confirmName : String :=
  "compile-confirm"

/-- The name the command that runs one of the on-modes' named commands is
registered under. -/
def commandName : String :=
  "compile-command"

/-- The name the command that kills the scope's compilation is registered
under. -/
def killName : String :=
  "kill-compilation"

/-- The name the command that visits the next location is registered
under. -/
def nextName : String :=
  "next-error"

/-- The name the command that visits the previous location is registered
under. -/
def previousName : String :=
  "previous-error"

/-- The name the command that visits the location on the cursor's line of a
compilation buffer is registered under. -/
def gotoName : String :=
  "compile-goto-error"

/-- The name the command a location's link names is registered under: it
visits the location ("Stepping", in the module docs). -/
def visitName : String :=
  "compile-visit"

/-- The name the command a compile's job posts its output to is registered
under. -/
def outputName : String :=
  "compilation-output"

/-- The name the job that runs a compile is registered under. -/
def runJob : String :=
  "compile-run"

/-- The name of the compilation buffer's major mode. -/
def modeName : String :=
  "compilation"

/-- The name the command a run's job posts its output to is registered
under (`Compile/Run.lean`). -/
def runOutputName : String :=
  "run-output"

/-- The name of the `*run*` buffer's major mode (`Compile/Run.lean`). -/
def runModeName : String :=
  "run"

/-- The name of the buffer local that keeps a directory scope's directory in
its compilation buffer. -/
def directoryLocal : String :=
  "compile-directory"

/-- The most bytes a line of a compile's output may have: a mebibyte. -/
def lineBound : Nat :=
  1024 * 1024

/-- How long the job waits after posting a batch of output before it reads
again, in milliseconds. -/
def batchPause : Nat :=
  50

/-! ## The scope and its state -/

/-- Where a compile belongs ("The scope", in the module docs). -/
inductive Scope where
  /-- The buffer's workspace and its project. -/
  | workspace (workspace : Workspace) (project : Project)
  /-- A directory standing for a workspace of its own. -/
  | directory (path : System.FilePath)

/-- What a scope's state and its job are keyed by, and what crosses as job
arguments. -/
inductive Place where
  /-- The workspace at `location`. -/
  | workspace (location : Location)
  /-- The directory `path`. -/
  | directory (path : System.FilePath)
  deriving DecidableEq, Repr

/-- The scope of the buffer `buffer` in `state` ("The scope", in the module
docs). -/
def Scope.of (state : EditorState) (buffer : BufferId) : Scope :=
  match state.workspaceOf? buffer with
  | some (found, project) => .workspace found project
  | none =>
    match state.value? buffer directoryLocal with
    | some (.str path) => .directory path
    | _ =>
      match (state.buffer? buffer).bind (·.file) with
      | some file => .directory (file.path.parent.getD state.workingDirectory)
      | none => .directory state.workingDirectory

/-- The scope's place. -/
def Scope.place : Scope → Place
  | .workspace found _ => .workspace found.location
  | .directory path => .directory path

/-- The scope's listing place (`packages/compile-api/CompileApi/Listing.lean`): its
workspace's location, `some none` for a directory scope, and none for a
workspace whose location cannot run commands (`Location.can`). -/
def Scope.listingPlace : Scope → Option (Option Location)
  | .workspace found _ => placeOfLocation found.location
  | .directory _ => some none

/-- The scope's label: its workspace's, or its directory's last
component. -/
def Scope.label : Scope → String
  | .workspace found _ => found.label
  | .directory path => path.fileName.getD path.toString

/-- Where the scope's compile runs: its workspace's root, or its
directory. -/
def Scope.root : Scope → System.FilePath
  | .workspace found _ => found.location.root?.getD "/"
  | .directory path => path

/-- The job key of the run in `place`. -/
def Place.jobKey : Place → String
  | .workspace location => s!"compile {location.describe}"
  | .directory path => s!"compile directory {path}"

/-- A place as arguments: its kind, then its parts. -/
def Place.arguments : Place → List Argument
  | .workspace location => .str "workspace" :: location.arguments
  | .directory path => [.str "directory", .str path.toString]

/-- The place `arguments` start with (`Place.arguments`), and the rest. -/
def Place.of? : List Argument → Option (Place × List Argument)
  | .str "workspace" :: rest => do
    let (location, rest) ← Location.of? rest
    return (.workspace location, rest)
  | .str "directory" :: .str path :: rest => some (.directory path, rest)
  | _ => none

/-- `milliseconds` as the last line says it: seconds, with tenths. -/
def elapsed (milliseconds : Nat) : String :=
  s!"{milliseconds / 1000}.{milliseconds % 1000 / 100} s"

/-- How a run ended, as its last line says it. -/
inductive How where
  /-- The child exited with this status. -/
  | exited (exit : Process.Exit)
  /-- `kill-compilation` or `kill-run` killed it. -/
  | killed
  /-- Its output could not be read on, for this reason. -/
  | stopped (detail : String)
  /-- It could not be started, for this reason. -/
  | couldNotStart (detail : String)
  deriving DecidableEq, Repr

/-- How a run ended, in Emacs's words. -/
def How.describe : How → String
  | .exited (.code 0) => "finished"
  | .exited (.code n) => s!"exited abnormally with code {n}"
  | .exited (.signal n) => s!"killed by signal {n}"
  | .killed => "killed"
  | .stopped detail => s!"stopped: {detail}"
  | .couldNotStart detail => s!"could not start: {detail}"

/-- How a run whose child's last delivery said `ended` ended. -/
def How.ofEnd : Process.End → How
  | .exited exit => .exited exit
  | .lineTooLong .out bound => .stopped s!"a line of standard output was longer than {bound} bytes"
  | .lineTooLong .err bound => .stopped s!"a line of standard error was longer than {bound} bytes"
  | .failed detail => .stopped detail

/-- How a run ended, as a tree: its case's name, then its parts, an exit
status as its kind and its number. -/
def How.encode : How → Value
  | .exited (.code n) => .list [.str "exited", .str "code", .nat n]
  | .exited (.signal n) => .list [.str "exited", .str "signal", .nat n]
  | .killed => .list [.str "killed"]
  | .stopped detail => .list [.str "stopped", .str detail]
  | .couldNotStart detail => .list [.str "couldNotStart", .str detail]

/-- How a run ended, from its tree (`How.encode`), if it is one. -/
def How.decode : Value → Option How
  | .list [.str "exited", .str "code", .nat n] => some (.exited (.code n))
  | .list [.str "exited", .str "signal", .nat n] => some (.exited (.signal n))
  | .list [.str "killed"] => some .killed
  | .list [.str "stopped", .str detail] => some (.stopped detail)
  | .list [.str "couldNotStart", .str detail] => some (.couldNotStart detail)
  | _ => none

/-- The kind of a scope's record ("Two kinds of record", in the module
docs): a compile, into the compilation buffer, or a run, into `*run*`.
What differs between the two is data on it (`Kind.jobKey`,
`Kind.outputName` and the rest), so the code they share takes a kind and
does not branch on it. -/
inductive Kind where
  /-- A compile (`compile`, `recompile`). -/
  | compile
  /-- A run (`run`, `run-command`; `Compile/Run.lean`). -/
  | run
  deriving DecidableEq, Repr

/-- The kind as a tree, and as an argument: its name. -/
def Kind.name : Kind → String
  | .compile => "compile"
  | .run => "run"

/-- The kind named `name` (`Kind.name`), if one is. -/
def Kind.ofName? : String → Option Kind
  | "compile" => some .compile
  | "run" => some .run
  | _ => none

/-- The name of the command the kind's job posts its output to:
`compilation-output` or `run-output`. -/
def Kind.outputName : Kind → String
  | .compile => Compile.outputName
  | .run => runOutputName

/-- The major mode of the kind's buffer: `compilation` or `run`. -/
def Kind.modeName : Kind → String
  | .compile => Compile.modeName
  | .run => runModeName

/-- Where the kind's buffer is shown when no display rule matches: a
compilation buffer in the stack, `*run*` docked at the bottom edge, or the
stack under a layout with no bottom edge (`EditorState.displaying`). -/
def Kind.fallback : Kind → DisplayTarget
  | .compile => .stack
  | .run => .edge .bottom

/-- The job key of the kind's run in `place`: compile's `Place.jobKey`, or
`run <location>` or `run directory <path>`, so a compile and a run of one
workspace run at once. -/
def Kind.jobKey (kind : Kind) (place : Place) : String :=
  match kind, place with
  | .compile, place => place.jobKey
  | .run, .workspace location => s!"run {location.describe}"
  | .run, .directory path => s!"run directory {path}"

/-- What a location's link of the kind's list names after the place and the
location's index ("Faces and links", in the module docs): nothing for a
compile's, so its link is `compile-visit <place> <index>`, and the kind's
name for a run's. -/
def Kind.visitArguments : Kind → List Argument
  | .compile => []
  | .run => [.str Kind.run.name]

/-- The kind a location's link names after the place and the index
(`Kind.visitArguments`), if they name one. -/
def Kind.ofVisitArguments? : List Argument → Option Kind
  | [] => some .compile
  | [.str name] => Kind.ofName? name
  | _ => none

/-- The run in flight in a scope. -/
structure Running where
  /-- Its number among the scope's runs, from 1. -/
  run : Nat
  /-- Its line. -/
  line : String
  /-- The clock's reading when it started, in milliseconds. -/
  started : Nat
  deriving DecidableEq, Repr

/-- What a scope keeps ("The scope", in the module docs). -/
structure Record where
  /-- The number of its compilation buffer. -/
  buffer : Option Nat := none
  /-- The last line it ran, and the directory it ran in. -/
  last : Option (String × String) := none
  /-- How many runs it has started. -/
  runs : Nat := 0
  /-- The run in flight. -/
  running : Option Running := none
  /-- The locations its last run's output has given so far ("Locations", in
  the module docs). -/
  locations : Array Site := #[]
  /-- The index in `locations` of the current location, the one last
  visited ("Stepping", in the module docs); none at first. -/
  current : Option Nat := none
  /-- The on-modes its last run started with ("The hook", in the module
  docs), nearest first. -/
  modes : Array Workspace.OnMode := #[]
  /-- The day its last run substituted for `{day}` (`Compile/Day.lean`): a
  run record's only. -/
  day : Option String := none
  /-- How its last run ended and how long it ran, in milliseconds, once it
  is not running: the `*run*` header's state (`Run.state`). A run record's
  only. -/
  ended : Option (How × Nat) := none
  /-- The kind whose buffer last got the child's output in the scope
  ("Stepping", in the module docs): the compile record's only. -/
  latest : Kind := .compile
  deriving DecidableEq, Repr

/-- A record as a tree. -/
def Record.encode (record : Record) : Value :=
  .record
    [("buffer", optional .nat record.buffer),
      ("last", optional (fun (line, directory) => .list [.str line, .str directory]) record.last),
      ("runs", .nat record.runs),
      ("running",
        optional (fun running => .list [.nat running.run, .str running.line, .nat running.started])
          record.running),
      ("locations", .list (record.locations.toList.map Site.encode)),
      ("current", optional .nat record.current),
      ("modes", .list (record.modes.toList.map Workspace.OnMode.encode)),
      ("day", optional .str record.day),
      ("ended", optional (fun (how, duration) => .list [how.encode, .nat duration]) record.ended),
      ("latest", .str record.latest.name)]

/-- The record a tree is (`Record.encode`), if it is one. -/
def Record.decode : Value → Option Record
  | .record fields => do
    let buffer ←
      match field fields "buffer" with
      | .nat n =>
        some (some n)
      | .null =>
        some none
      | _ =>
        none
    let last ←
      match field fields "last" with
      | .list [.str line, .str directory] =>
        some (some (line, directory))
      | .null =>
        some none
      | _ =>
        none
    let .nat runs := field fields "runs" | none
    let running ←
      match field fields "running" with
      | .list [.nat run, .str line, .nat started] =>
        some (some { run, line, started })
      | .null =>
        some none
      | _ =>
        none
    let .list sites := field fields "locations" | none
    let locations ← sites.toArray.mapM Site.decode
    let current ←
      match field fields "current" with
      | .nat n =>
        some (some n)
      | .null =>
        some none
      | _ =>
        none
    let .list modes := field fields "modes" | none
    let modes ← modes.toArray.mapM Workspace.OnMode.decode?
    -- A record written before runs were kept has none of the three fields
    -- below, and each reads as `null`: so the stores keep their version.
    let day ←
      match field fields "day" with
      | .str day =>
        some (some day)
      | .null =>
        some none
      | _ =>
        none
    let ended ←
      match field fields "ended" with
      | .list [how, .nat duration] =>
        (How.decode how).map fun how => some (how, duration)
      | .null =>
        some none
      | _ =>
        none
    let latest ←
      match field fields "latest" with
      | .str name =>
        Kind.ofName? name
      | .null =>
        some .compile
      | _ =>
        none
    return { buffer, last, runs, running, locations, current, modes, day, ended, latest }
  | _ => none

/-- A workspace's record. -/
def store : Store Record :=
  { name := "compile", version := 3, initial := {}, encode := Record.encode
    decode := Record.decode }

/-- The records of the directory scopes of the store `name`, by directory,
in the unscoped store. -/
def directoryStoreNamed (name : String) : Store (Array (String × Record)) :=
  { name, version := 3, initial := #[]
    encode := fun all =>
      .list (all.toList.map fun (directory, record) => .list [.str directory, record.encode])
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .list [.str directory, tree] => (directory, ·) <$> Record.decode tree
          | _ => none
      | _ => none }

/-- The records of the directory scopes, by directory, in the unscoped
store. -/
def directoryStore : Store (Array (String × Record)) :=
  directoryStoreNamed "compile-directories"

/-- A workspace's run record (`Compile/Run.lean`). -/
def runStore : Store Record :=
  { name := "run", version := 1, initial := {}, encode := Record.encode, decode := Record.decode }

/-- The run records of the directory scopes, by directory, in the unscoped
store. -/
def runDirectoryStore : Store (Array (String × Record)) :=
  { directoryStoreNamed "run-directories" with version := 1 }

/-- The store of the kind's workspace records. -/
def Kind.store : Kind → Store Record
  | .compile => Compile.store
  | .run => runStore

/-- The store of the kind's directory records. -/
def Kind.directoryStore : Kind → Store (Array (String × Record))
  | .compile => Compile.directoryStore
  | .run => runDirectoryStore

/-- The record of `place` in `state`, of the kind `kind`. -/
def recordOf (state : EditorState) (place : Place) (kind : Kind := .compile) : Record :=
  match place with
  | .workspace location => state.workspaces.get kind.store location
  | .directory path =>
    (((state.workspaces.getUnscoped kind.directoryStore).find? (·.1 == path.toString)).map
          (·.2)).getD
      {}

/-- Has `place` keep `record` as its record of the kind `kind`. -/
def setRecord (place : Place) (record : Record) (kind : Kind := .compile) : EditorM Unit := do
  match place with
  | .workspace location =>
    discard <| Workspace.set kind.store location record
  | .directory path =>
    let key := path.toString
    let all := (← editorState).workspaces.getUnscoped kind.directoryStore
    let all :=
      if all.any (·.1 == key) then
        all.map fun entry => if entry.1 == key then (key, record) else entry
      else all.push (key, record)
    Workspace.setUnscoped kind.directoryStore all

/-- The lines compiled in a scope, newest first, each once: its project's, or,
for a directory scope, the unscoped store's, which every directory shares. -/
def historyStore : Store (Array String) :=
  { Shell.historyStore with name := "compile-history" }

/-- The lines run in a scope (`Compile/Run.lean`), kept as the lines
compiled are (`historyStore`), apart from them. -/
def runHistoryStore : Store (Array String) :=
  { Shell.historyStore with name := "run-history" }

/-- The store of the kind's history. -/
def Kind.historyStore : Kind → Store (Array String)
  | .compile => Compile.historyStore
  | .run => runHistoryStore

/-- The history of the kind `kind` that `scope` offers in `state`. -/
def history (state : EditorState) (scope : Scope) (kind : Kind := .compile) : Array String :=
  match scope with
  | .workspace _ project => state.workspaces.getOfProject kind.historyStore project.identity
  | .directory _ => state.workspaces.getUnscoped kind.historyStore

/-- Records `line` first in the history of the kind `kind` of `scope`
(`Shell.remember`). -/
def remember (scope : Scope) (line : String) (kind : Kind := .compile) : EditorM Unit := do
  let lines := Shell.remember line (history (← editorState) scope kind)
  match scope with
  | .workspace _ project =>
    discard <| Project.set kind.historyStore project.identity lines
  | .directory _ =>
    Workspace.setUnscoped kind.historyStore lines

/-- The settings config gives the project of `identity` for the mode
`mode`, as the hook the loop answers holds them ("The hook", in the module
docs); none when it gives none. -/
def projectSettings (identity : Project.Identity) (mode : String) :
    EditorM (List (String × Value)) := do
  return (← Compile.hook).settingsOf identity mode

/-- The commands the on-modes `modes` offer in `scope` ("The hook", in the
module docs): the hook asked of the loop, with the commands the scope's
listings last gave and, for a workspace scope, its project's commands. -/
def hookOffers (scope : Scope) (modes : Array Workspace.OnMode) : EditorM (Array Offer) := do
  let hook ← Compile.hook
  let projects :=
    match scope with
    | .workspace _ project => hook.projectsOf project.identity
    | .directory _ => #[]
  let state ← editorState
  let listed :=
    match scope.listingPlace with
    | some place => listedCommands state place
    | none => fun _ _ => #[]
  return offers hook.contributions projects modes listed

/-- Checks the listings of the on-modes `modes` in `scope`'s place, at a use
of the hook ("The hook", in the module docs). -/
def refreshScope (scope : Scope) (modes : Array Workspace.OnMode) : EditorM Unit := do
  if let some place := scope.listingPlace then
    refreshListings place modes

/-- The on-modes `modes` as arguments: each one's name, then its root. -/
def modeArguments (modes : Array Workspace.OnMode) : List Argument :=
  modes.toList.flatMap fun on => [.str on.mode, .str on.root.toString]

/-- The on-modes `arguments` are (`modeArguments`), if they are them. -/
def modesOfArguments? : List Argument → Option (Array Workspace.OnMode)
  | [] => some #[]
  | .str mode :: .str root :: rest => (modesOfArguments? rest).map (#[{ mode, root }] ++ ·)
  | _ => none

/-! ## What is said -/

/-- What `name` says in a workspace whose location cannot run commands. -/
def cannotRun (name : String) (workspace : Workspace) : String :=
  s!"{name}: {workspace.label} is {workspace.location.describe}, where commands cannot run"

/-- What `compile` says of an empty line. -/
def noCommand : String :=
  s!"{compileName}: no command"

/-- What `recompile` says in the scope labelled `label` when nothing was
compiled there. -/
def nothingCompiled (label : String) : String :=
  s!"{recompileName}: nothing has been compiled in {label}"

/-- What `name` says when the confirm prompt was answered no. -/
def leftRunning (name : String) (label : String) : String :=
  s!"{name}: left the compilation running in {label}"

/-- The label of the prompt that asks before the run in flight in the scope
labelled `label` is killed. -/
def confirmLabel (label : String) : String :=
  s!"Kill the compilation running in {label}? (y or n) "

/-- Whether `answer` confirms: `y` or `yes`, trimmed and in any case. -/
def confirms (answer : String) : Bool :=
  let answer := answer.trimAscii.toString.toLower
  answer == "y" || answer == "yes"

/-- What `kill-compilation` says with nothing running in the scope labelled
`label`. -/
def nothingRunning (label : String) : String :=
  s!"{killName}: nothing is compiling in {label}"

/-- What `name` says of a start that was refused. -/
def notStarted (name : String) (refusal : JobRefusal) : String :=
  s!"{name}: {refusal.describe}"

/-- What `next-error` says past the last location of the scope labelled
`label`. -/
def noMore (label : String) : String :=
  s!"{nextName}: no more locations in {label}"

/-- What `previous-error` says before the first location of the scope
labelled `label`, or with no current one. -/
def noEarlier (label : String) : String :=
  s!"{previousName}: no earlier locations in {label}"

/-- What the command `name` says in the scope labelled `label` with no
locations. -/
def noLocations (name : String) (label : String) : String :=
  s!"{name}: no locations in {label}"

/-- What `compile-goto-error` says with the cursor on no location's link. -/
def noLocationHere : String :=
  s!"{gotoName}: no location at the cursor"

/-- What `compile-visit` says of arguments that name no location. -/
def noSuchLocation : String :=
  s!"{visitName}: no such location"

/-- What `compile-goto-error` says in the buffer called `name`, which is not
its scope's compilation buffer. -/
def notCompilation (name : String) : String :=
  s!"{gotoName}: {name} is not a compilation buffer"

/-- The label of the prompt for a line. -/
def promptLabel : String :=
  "Compile command: "

/-- The label of `compile-command`'s prompt for one of the on-modes'
commands. -/
def commandPromptLabel : String :=
  "Mode command: "

/-- What `compile-command` says in the scope labelled `label` when no
on-mode offers a command. -/
def noModeCommands (label : String) : String :=
  s!"{commandName}: no mode gives commands in {label}"

/-- What `compile-command` says of an empty answer. -/
def noNamedCommand : String :=
  s!"{commandName}: no command"

/-- What `compile-command` says of an answer that chooses no command in
the scope labelled `label`. -/
def noSuchCommand (answer label : String) : String :=
  s!"{commandName}: no command {answer} in {label}"

/-- The header line of a run of `line` in `directory` in the scope labelled
`label`. -/
def header (label : String) (directory : System.FilePath) (line : String) : String :=
  s!"{label} in {directory}: {line}"

/-- The first line of the kind's buffer for a run of `line` in `directory`
in the scope labelled `label`: a compile's header line (`header`), or for a
run an empty row, which `*run*`'s header is written over once the run is
in its record (`Compile.rewriteHeader`). -/
def Kind.firstLine (kind : Kind) (label : String) (directory : System.FilePath) (line : String) :
    String :=
  match kind with
  | .compile => header label directory line
  | .run => ""

/-- The last line of a run that ended as `how` after `milliseconds`. -/
def lastLine (how : How) (milliseconds : Nat) : String :=
  s!"Compilation {how.describe} after {elapsed milliseconds}"

/-- The name of the compilation buffer of the scope labelled `label`. -/
def bufferName (label : String) : String :=
  s!"*compilation: {label}*"

/-- The name of the run panel's buffer (`Compile/Run.lean`). -/
def runBufferName : String :=
  "*run*"

/-- The name a new buffer of the kind `kind` of `scope` gets in `state`
("The run", in the module docs): for a compile, `*compilation: <label>*`,
else with the root's parent, else the first free name of that; for a run,
`*run*`, else `*run: <label>*`, else the first free name of that. -/
def freeBufferName (state : EditorState) (scope : Scope) (kind : Kind := .compile) : String :=
  let free (name : String) : Bool := (state.findBuffer name).isNone
  match kind with
  | .compile =>
    let plain := bufferName scope.label
    if free plain then plain
    else
      let parent := scope.root.parent.getD "/"
      let component := parent.fileName.getD parent.toString
      state.freeName (bufferName s!"{scope.label} ({component})")
  | .run =>
    let labelled := s!"*run: {scope.label}*"
    if free runBufferName then runBufferName
    else if free labelled then labelled else state.freeName labelled

/-! ## The order -/

/-- What the run job is started with. -/
structure Order where
  /-- The line, as `/bin/sh -c` is handed it. -/
  line : String
  /-- Where the child runs. -/
  directory : System.FilePath
  /-- The scope's place. -/
  place : Place
  /-- The run's number in its scope. -/
  run : Nat
  /-- The kind of the run: a compile or a run of `*run*`. -/
  kind : Kind := .compile
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with. -/
def Order.arguments (order : Order) : List Argument :=
  [.str order.line, .str order.directory.toString, .nat order.run, .str order.kind.name] ++
    order.place.arguments

/-- The order `arguments` are, if they are one (`Order.arguments`). -/
def Order.ofArguments? : List Argument → Option Order
  | .str line :: .str directory :: .nat run :: .str kind :: rest => do
    let kind ← Kind.ofName? kind
    match Place.of? rest with
    | some (place, []) =>
      some { line, directory, place, run, kind }
    | _ =>
      none
  | _ => none

/-- What a job of the kind `kind` posts for a delivery of the run `run` in
`place`, `stdout` and then `stderr` ("The run", in the module docs): for a
compile, the place, the run and the lines; for a run, the place, the run,
how many of the lines are standard output's, and the lines, so the panel
can tell the two streams apart. -/
def outputArguments (kind : Kind) (place : Place) (run : Nat) (stdout stderr : Array String) :
    List Argument :=
  let lines := (stdout ++ stderr).toList.map Argument.str
  match kind with
  | .compile => place.arguments ++ [.nat run] ++ lines
  | .run => place.arguments ++ [.nat run, .nat stdout.size] ++ lines

/-- The child an order runs: `/bin/sh -c <line>` in its directory. -/
def Order.command (order : Order) : Process.Command :=
  { program := "/bin/sh", arguments := #["-c", order.line], directory := order.directory }

/-! ## The buffer -/

/-- The views showing the buffer `id`. -/
def viewsOf (state : EditorState) (id : BufferId) : Array ViewId :=
  (state.windows.filter (·.buffer == id)).map (·.id)

/-- The kept compilation buffer of `record`, while its number still names a
buffer. -/
def kept (state : EditorState) (record : Record) : Option BufferId :=
  (record.buffer.filter fun index => (state.buffer? ⟨index⟩).isSome).map (⟨·⟩)

/-- The on-modes a command asked from the buffer `buffer` uses, given its
scope's record `record` ("The hook", in the module docs): the record's in
the scope's kept compilation buffer, else the buffer's own. -/
def modesOf (state : EditorState) (record : Record) (buffer : BufferId) : Array Workspace.OnMode :=
  if kept state record == some buffer then record.modes else Workspace.onModesOf state buffer

/-- Appends `tail`, the rich text of lines each ended with a line feed, to
the buffer `id` (`BufferId.appendRichText`, which writes inside `writing`):
its text at the end, and its spans and links moved past the buffer's text.
Each view showing it whose cursor is on the last line, or the empty row
after it, follows: its cursor is put at the start of the new last line
("Following", in the module docs). Others are left where they are. -/
def append (id : BufferId) (tail : RichText) : EditorM Unit := do
  if tail.text.isEmpty then
    return
  let .ok text ← id.text | return
  let count ← text.lineCount
  let mut followers := #[]
  for view in viewsOf (← editorState) id do
    if let .ok selection← view.selection then
      let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
      if (← text.pointOf head).row + 1 ≥ count then
        followers := followers.push view
  discard <| id.appendRichText tail
  let last ← text.offsetOf { row := (← text.lineCount) - 1, column := 0 }
  for view in followers do
    Jumps.placeCursor view last

/-- Shows the buffer `id` of the kind `kind` for a run the command `name`
asked from `view` ("The run", in the module docs): a made buffer is given
the kind's mode first (`compilation` or `run`), so a display rule can match
it, and the buffer is shown where the display rules say for `name`, a
window that shows it already reused, with the focus staying when no rule
matches, and, with none, where the kind's fallback says (`Kind.fallback`):
the stack, or for `*run*` the bottom edge. -/
def showFrom (name : String) (view : ViewId) (id : BufferId) (made : Bool)
    (kind : Kind := .compile) : EditorM Unit := do
  if made then
    discard <| id.setMajorMode kind.modeName
  discard <| id.display view name (focus := false) (fallback := kind.fallback)

/-- Makes the scope's buffer of the kind `kind` hold `content`, the header
line: the kept one's text replaced, or one made ("The run", in the module
docs). Its id, and whether it was made. -/
def prepare (scope : Scope) (record : Record) (content : String) (kind : Kind := .compile) :
    EditorM (Option (BufferId × Bool)) := do
  let state ← editorState
  match kept state record with
  | some id =>
    -- The header line alone, and no part: the last run's spans and links
    -- go with its text.
    let .ok () ← id.setRichText { text := content } | return none
    -- Every view of it starts the new run on the header line, so it follows.
    for view in viewsOf state id do
      Jumps.placeCursor view 0
    return some (id, false)
  | none =>
    let .ok id ← createBuffer (freeBufferName state scope kind) "" | return none
    discard <| id.setRichText { text := content }
    discard <| id.setReadOnly true
    match scope with
    | .workspace workspace _ =>
      Workspace.setBufferWorkspace id workspace.location
    | .directory path =>
      discard <| id.setValue directoryLocal (.str path.toString)
    return some (id, true)

/-! ## The commands, the job and its commands -/

/-- Starts a run of `line` in `directory` for `scope`, with the on-modes
`modes`, asked from `view` by the command `name`, as a run of the kind
`kind` ("The run", in the module docs), and answers whether it started. The
scope's record of the kind keeps `stored` as its last line, by default the
line itself, and the history of the kind records it: a run keeps its line
with `{day}` there and runs it with the day put in (`Compile/Run.lean`). A
run record also keeps `day`, the day the line was run with, and its last
end is cleared. The buffer starts with the kind's first line
(`Kind.firstLine`): a compile's header line, or a run's empty row. -/
def start (name : String) (view : ViewId) (scope : Scope) (line : String)
    (directory : System.FilePath) (modes : Array Workspace.OnMode) (kind : Kind := .compile)
    (stored : String := line) (day : Option String := none) : EditorM Bool := do
  let place := scope.place
  let record := recordOf (← editorState) place kind
  let run := record.runs + 1
  let order : Order := { line, directory, place, run, kind }
  match ← startJob runJob order.arguments (key := some (kind.jobKey place)) with
  | .error refusal =>
    message (notStarted name refusal)
    return false
  | .ok () =>
    remember scope stored kind
    let started ← Watch.now
    let first := kind.firstLine scope.label directory line
    let prepared ← prepare scope record (first ++ "\n") kind
    setRecord place
        { record with
          runs := run, last := some (stored, directory.toString)
          running := some { run, line, started }
          locations := #[], current := none, modes, day := day.orElse fun _ => record.day
          ended := none
          buffer := (prepared.map (·.1.index)).orElse fun _ => record.buffer }
        kind
    if let some (id, made) := prepared then
      showFrom name view id made kind
    return true

/-- The scope of the buffer of `call`'s window, and why it may not run a
command named `name`, if it may not. -/
def scopeOf (call : Call) (name : String) : EditorM (Scope × Option String) := do
  let scope := Scope.of (← editorState) call.target.window.buffer
  match scope with
  | .workspace workspace _ =>
    if workspace.location.can.runCommands then
      return (scope, none)
    else
      return (scope, some (cannotRun name workspace))
  | .directory _ =>
    return (scope, none)

/-- Starts a run of `line` in `directory` for `scope`, with the on-modes
`modes`, asked from `view` by the command `name`, unless the scope's own run
is in flight: then it asks first, the confirm prompt's continuation carrying
the run and its modes ("The commands", in the module docs). -/
def startOrAsk (name : String) (view : ViewId) (scope : Scope) (line : String)
    (directory : System.FilePath) (modes : Array Workspace.OnMode) : EditorM Unit := do
  if (recordOf (← editorState) scope.place).running.isSome then
    discard <|
        prompt (confirmLabel scope.label)
          { command := confirmName
            arguments := [.str name, .str line, .str directory.toString] ++ modeArguments modes }
  else
    discard <| start name view scope line directory modes

/-- `compile` ("The commands", in the module docs): the line is its first
argument; an answer of its prompt comes back with `true` after it. It runs
in the first on-mode's root, or the scope's ("The hook"). The prompt offers
the scope's last line, or the on-modes' first command, and its history. -/
def compileCommand (call : Call) : EditorM Unit := do
  let (scope, refusal) ← scopeOf call compileName
  if let some reason := refusal then
    message reason
    return
  let record := recordOf (← editorState) scope.place
  let modes := modesOf (← editorState) record call.target.window.buffer
  let directory := (modes[0]?.map (·.root)).getD scope.root
  match call.arguments with
  | .str line :: rest =>
    if !line.trimAscii.isEmpty then
      startOrAsk compileName call.target.window.id scope line directory modes
    else
      if rest matches .bool true :: _ then
        message noCommand
      else
        ask scope record modes
  | _ =>
    ask scope record modes
where
  /-- Opens the prompt for a line, whose answer comes back to `compile`. -/
  ask (scope : Scope) (record : Record) (modes : Array Workspace.OnMode) : EditorM Unit := do
    refreshScope scope modes
    let offered ← hookOffers scope modes
    let initial :=
      match record.last, offered[0]? with
      | some (line, _), _ => line
      | none, some offer => offer.line
      | none, none => ""
    let state ← editorState
    discard <|
        prompt promptLabel { command := compileName, arguments := [.bool true] } initial
          [.given (.ofTexts "compile-history" "compile" (history state scope))]

/-- `compile-command` ("The commands", in the module docs): the answer is
its first argument; an answer of its prompt comes back with `true` after
it. The chosen command's line runs in its mode's root, with every on-mode
as the run's. -/
def commandCommand (call : Call) : EditorM Unit := do
  let (scope, refusal) ← scopeOf call commandName
  if let some reason := refusal then
    message reason
    return
  let record := recordOf (← editorState) scope.place
  let modes := modesOf (← editorState) record call.target.window.buffer
  refreshScope scope modes
  let offered ← hookOffers scope modes
  if offered.isEmpty then
    message (noModeCommands scope.label)
    return
  match call.arguments with
  | .str answer :: rest =>
    if answer.trimAscii.isEmpty then
      if rest matches .bool true :: _ then
        message noNamedCommand
      else
        ask offered
    else
      match chooseOffer offered answer with
      | some offer =>
        startOrAsk commandName call.target.window.id scope offer.line offer.root modes
      | none =>
        message (noSuchCommand answer.trimAscii.toString scope.label)
  | _ =>
    ask offered
where
  /-- Opens the prompt for a command, whose answer comes back to
  `compile-command`. -/
  ask (offered : Array Offer) : EditorM Unit :=
    discard <|
      prompt commandPromptLabel { command := commandName, arguments := [.bool true] } ""
        [.given (.ofTexts "compile-commands" "compile-command" (offered.map (·.candidate)))]

/-- `recompile` ("The commands", in the module docs): reruns the scope's last
line in the directory it ran in, with no prompt, asking first when the
scope's own run is in flight. -/
def recompileCommand (call : Call) : EditorM Unit := do
  let (scope, refusal) ← scopeOf call recompileName
  if let some reason := refusal then
    message reason
    return
  match (recordOf (← editorState) scope.place).last with
  | none =>
    message (nothingCompiled scope.label)
  | some (line, directory) =>
    startOrAsk recompileName call.target.window.id scope line directory
        (recordOf (← editorState) scope.place).modes

/-- `compile-confirm`, the confirm prompt's continuation: its answer, then
the asking command's name, the line, the directory and the run's on-modes
(`modeArguments`). A yes starts the run, which cancels the one in flight
through its key; anything else leaves both alone and says so. -/
def confirmCommand (call : Call) : EditorM Unit := do
  let .str answer :: .str name :: .str line :: .str directory :: rest := call.arguments | return
  let scope := Scope.of (← editorState) call.target.window.buffer
  if confirms answer then
    discard <|
        start name call.target.window.id scope line directory ((modesOfArguments? rest).getD #[])
  else
    message (leftRunning name scope.label)

/-- `kill-compilation` ("The commands", in the module docs). -/
def killCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let scope := Scope.of state call.target.window.buffer
  let record := recordOf state scope.place
  match record.running with
  | none =>
    message (nothingRunning scope.label)
  | some running =>
    cancelJob scope.place.jobKey
    let text := lastLine .killed ((← Watch.now) - running.started)
    setRecord scope.place { record with running := none }
    if let some id := kept state record then
      append id { text := text ++ "\n" }
    message s!"{scope.label}: {text}"

/-- The record of the kind `kind` of `place` and its run in flight, while
`run` is that run. -/
def current (place : Place) (run : Nat) (kind : Kind := .compile) :
    EditorM (Option (Record × Running)) := do
  let record := recordOf (← editorState) place kind
  match record.running with
  | some running =>
    return if running.run == run then some (record, running) else none
  | none =>
    return none

/-- The face a location of `severity` is drawn in ("Locations", in the
module docs). -/
def Severity.face : Severity → FaceName
  | .error => ⟨"compilation.error"⟩
  | .warning => ⟨"compilation.warning"⟩
  | .note => ⟨"compilation.note"⟩

/-- The span a site's location text is drawn as: its byte range in the
compilation buffer, in its severity's face. -/
def Site.span (site : Site) : Decoration :=
  { start := site.start, stop := site.stop, face := site.severity.face }

/-- The link a site's location text is: its byte range in the buffer of the
kind `kind`, naming `compile-visit` with `place`'s arguments, the location's
index in its record, `index`, and the kind's arguments
(`Kind.visitArguments`) ("Faces and links", in the module docs). -/
def Site.link (place : Place) (index : Nat) (site : Site) (kind : Kind := .compile) : Link :=
  { start := site.start, stop := site.stop
    target :=
      .command
        { command := visitName
          arguments := place.arguments ++ [.nat index] ++ kind.visitArguments } }

/-- The rich text of the lines `written`, appended at the byte `offset` of
the buffer of the kind `kind` of `place`: each line ended with a line feed,
and a span and a link per site of `sites`, each with its index, at offsets
of the lines, so moved back by `offset` ("Faces and links", in the module
docs). -/
def tailOf (place : Place) (sites : Array (Nat × Site)) (offset : Nat) (written : Array String)
    (kind : Kind := .compile) : RichText :=
  let back (start stop : Nat) : Nat × Nat := (start - offset, stop - offset)
  { text := String.join (written.map (· ++ "\n")).toList
    spans :=
      sites.map fun (_, site) =>
        let (start, stop) := back site.start site.stop
        { site.span with
          start, stop }
    links :=
      sites.map fun (index, site) =>
        let (start, stop) := back site.start site.stop
        { site.link place index kind with
          start, stop } }

/-- `record` with the locations `lines` give, to be appended to the buffer
`id` at `start`, its row and byte offset, which are its line count and its
length before they are ("Locations", in the module docs); and the new
locations, each with its index, which a joined continuation adds none to.
Relative files resolve against the run's directory, and the lines are read
with the run's modes' formats, then the general one (`formatsOf`). -/
def noteSites (record : Record) (id : BufferId) (start : Nat × Nat) (lines : Array String) :
    EditorM (Record × Array (Nat × Site)) := do
  let state ← editorState
  let hook ← Compile.hook
  let directory : System.FilePath := (record.last.map (·.2)).getD state.workingDirectory
  -- The row before the first appended one, when it is output and not the
  -- header line (row 0), may be a lead.
  let previous ←
    if start.1 ≥ 2 then
      match ← id.text with
      | .ok text =>
        let from_ ← text.offsetOf ⟨start.1 - 1, 0⟩
        pure (some (← text.slice from_ (start.2 - 1)))
      | .error _ =>
        pure none
    else
      pure none
  let locations :=
    scan (formatsOf hook.contributions record.modes) directory record.locations start.1 start.2
      lines previous
  let added :=
    (locations.extract record.locations.size locations.size).zipIdx.map fun (site, index) =>
      (record.locations.size + index, site)
  return ({ record with locations }, added)

/-- Where lines appended to the buffer `id` start: its line count, the row
the first starts, since the text always ends in a line feed, and its
length. -/
def endOf (id : BufferId) : EditorM (Option (Nat × Nat)) := do
  let .ok text ← id.text | return none
  return some (← text.lineCount, ← text.byteLength)

/-- `compilation-output`: appends the lines its arguments carry after the
place and the run to the scope's kept buffer, with a span and a link per
location they give, while that run is in flight ("The run", in the module
docs). -/
def outputCommand (call : Call) : EditorM Unit := do
  let some (place, .nat run :: lines) := Place.of? call.arguments | return
  let some (record, _) ← current place run | return
  let some id := kept (← editorState) record | return
  let lines :=
    lines.toArray.filterMap fun
      | .str line => some line
      | _ => none
  if lines.isEmpty then
    return
  let some start ← endOf id | return
  let (record, added) ← noteSites record id start lines
  append id (tailOf place added start.2 lines)
  setRecord place { record with latest := .compile }

/-- The label of the scope at `place` in `state`: its workspace's, or its
directory's last component. -/
def placeLabel (state : EditorState) : Place → String
  | .workspace location =>
    ((state.workspaces.workspace? location).map fun (found : Workspace) => found.label).getD ""
  | .directory path => (Scope.directory path).label

/-- The command a finished compile hands the loop ("The run", in the module
docs): while the run is in flight, its last lines and its last line are
appended, the run is cleared and the end is said. -/
def finished (order : Order) (lines : Array String) (how : How) : EditorM Unit := do
  let some (record, running) ← current order.place order.run | return
  let state ← editorState
  let text := lastLine how ((← Watch.now) - running.started)
  let mut record := { record with running := none }
  if let some id := kept state record then
    if let some start← endOf id then
      let (noted, added) ← noteSites record id start lines
      record := noted
      if !lines.isEmpty then
        record := { record with latest := .compile }
      -- The last line is no output of the child's, and is never scanned.
      append id ((tailOf order.place added start.2 lines).append { text := text ++ "\n" })
  setRecord order.place record
  message s!"{placeLabel state order.place}: {text}"

/-! ## Stepping -/

/-- The view a location is visited in, asked from `asking` ("Stepping", in
the module docs): the asking view, unless it shows the scope's compilation
buffer `compilation`; then the first other view that is not the
minibuffer's, or, with none, a new view split from the asking one
(`ViewId.split`), or, when the split is refused, the asking view. -/
def visitingView (asking : ViewId) (compilation : Option BufferId) : EditorM ViewId := do
  let state ← editorState
  let shows (view : ViewId) : Bool :=
    compilation.isSome && (state.window? view).map (·.buffer) == compilation
  if !shows asking then
    return asking
  let minibuffer := state.minibufferView?
  match state.windows.find? fun window => !shows window.id && some window.id != minibuffer with
  | some window =>
    return window.id
  | none =>
    match ← asking.split with
    | .ok below =>
      return below
    | .error _ =>
      return asking

/-- Visits the location `index` of `place`'s record `record`, asked from
`asking` ("Stepping", in the module docs): it becomes the current location,
every view of the kept compilation buffer has its cursor put on the
location's first byte, its link's start, and its file is visited at its line
and column in
the visiting view (`visitingView`), which is focused with `focus`. With no
files implementation it says so under `name`, the command's. -/
def visitLocation (name : String) (asking : ViewId) (place : Place) (record : Record) (index : Nat)
    (focus : Bool) (kind : Kind := .compile) : EditorM Unit := do
  let some site := record.locations[index]? | return
  setRecord place { record with current := some index } kind
  let state ← editorState
  let compilation := kept state record
  if let some id := compilation then
    for view in viewsOf state id do
      Jumps.placeCursor view site.start
  let some files ← FilesApi.files? | message (FilesApi.noImplementation name)
  let visiting ← visitingView asking compilation
  files.visit visiting site.file
      { row := site.line - 1, column := (site.column.map (· - site.columnBase)).getD 0 } focus true

/-- The kind whose list a step asked from the buffer `buffer` of the scope
at `place` steps ("Stepping", in the module docs): the run's in the
scope's kept `*run*` buffer, the compile's in its kept compilation buffer,
and in any other buffer the kind whose buffer last got the child's output
(`Record.latest`, the compile record's), as Emacs's
`next-error-last-buffer`. -/
def stepKind (state : EditorState) (place : Place) (buffer : BufferId) : Kind :=
  let compiled := recordOf state place
  if kept state (recordOf state place .run) == some buffer then .run
  else if kept state compiled == some buffer then .compile else compiled.latest

/-- `next-error` (`forward`) and `previous-error` ("Stepping", in the module
docs), registered under `name`: one location on in the list of the focused
buffer's scope, from none to the first, stopping with a message at either
end. Asked from a compilation buffer, the focus stays there. -/
def stepCommand (name : String) (forward : Bool) (call : Call) : EditorM Unit := do
  let state ← editorState
  let scope := Scope.of state call.target.window.buffer
  let kind := stepKind state scope.place call.target.window.buffer
  let record := recordOf state scope.place kind
  if record.locations.isEmpty then
    message (noLocations name scope.label)
    return
  let index :=
    if forward then
      match record.current with
      | none => some 0
      | some current => if current + 1 < record.locations.size then some (current + 1) else none
    else
      match record.current with
      | some (current + 1) => some current
      | _ => none
  match index with
  | some index =>
    visitLocation name call.target.window.id scope.place record index false kind
  | none =>
    message (if forward then noMore scope.label else noEarlier scope.label)

/-- `compile-goto-error` ("Stepping", in the module docs): in its scope's
kept compilation buffer, follows the link at the window's cursor
(`Links.followTarget`), a location's `compile-visit`, which visits it and
focuses the visiting view; off a link it says so. -/
def gotoCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let buffer := call.target.window.buffer
  let scope := Scope.of state buffer
  let record := recordOf state scope.place (stepKind state scope.place buffer)
  if kept state record != some buffer then
    message (notCompilation call.target.buffer.name)
    return
  match (← Links.headOf call).bind (Link.at? (← Links.shownLinks call)) with
  | some link =>
    Links.followTarget call link.target
  | none =>
    message noLocationHere

/-- `compile-visit`, which a location's link names ("Stepping", in the module
docs): its arguments are the place, then the location's index in that
place's record of the kind its last arguments name (`Kind.visitArguments`),
which it visits from the call's window, focusing the visiting view.
Arguments that name no location say so. -/
def visitCommand (call : Call) : EditorM Unit := do
  let some (place, .nat index :: rest) := Place.of? call.arguments | message noSuchLocation
  let some kind := Kind.ofVisitArguments? rest | message noSuchLocation
  let record := recordOf (← editorState) place kind
  if record.locations[index]?.isNone then
    message noSuchLocation
    return
  visitLocation visitName call.target.window.id place record index true kind

/-- The lines of `frames` as text: each decoded by the store's escape rule,
one trailing carriage return dropped. -/
def linesOf : Process.Frames → Array String
  | .lines lines =>
    lines.map fun line =>
      let text := File.decodeBytes line
      if text.endsWith "\r" then String.ofList text.toList.dropLast else text
  | .bytes _ => #[]

/-- The most reads a run makes: more than any run lives for. -/
def readLimit : Nat :=
  1000000000

/-- The run job ("The run", in the module docs), finishing with `finish`:
starts its order's child, posts its output as it comes to its kind's output
command (`Kind.outputName`, `outputArguments`), and finishes with the
command `finish` makes of its last delivery's standard output, its standard
error and how it ended. It fails only for arguments that are not an order.
The job a host is handed is `Compile.runWork` (`Compile/Run.lean`), whose
`finish` is a compile's `finished` or a run's. -/
def runWorkWith (finish : Order → Array String → Array String → How → EditorM Unit)
    (arguments : List Argument) : Work := fun _ => do
  let some order :=
    Order.ofArguments? arguments | throw s!"{runJob}: its arguments are not a compile order"
  match
    ← Process.start order.command { stdout := .lines, stderr := .lines, bound := lineBound } with
  | .error error =>
    return finish order #[] #[] (.couldNotStart error.describe)
  | .ok child =>
    for _ in [0:readLimit] do
      match ← Process.read child with
      | .error error =>
        return finish order #[] #[] (.stopped error.describe)
      | .ok delivery =>
        let stdout := linesOf delivery.stdout
        let stderr := linesOf delivery.stderr
        match delivery.ended with
        | some ended =>
          return finish order stdout stderr (How.ofEnd ended)
        | none =>
          unless stdout.isEmpty && stderr.isEmpty do
            post {
                  command := order.kind.outputName
                  arguments := outputArguments order.kind order.place order.run stdout stderr }
          sleep batchPause
    return finish order #[] #[] (.stopped s!"no end after {readLimit} reads")

/-- The `compilation` mode ("The mode", in the module docs). -/
def mode : Mode :=
  { name := modeName, roles := [(Role.refresh, recompileName), (Role.activate, gotoName)] }

end Editor.Compile
