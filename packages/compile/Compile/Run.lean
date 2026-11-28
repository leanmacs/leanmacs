import Compile
import Compile.Day
import Compile.Errors
import Editor.Api
import Editor.Command.Call
import Editor.Job
import Editor.Mode
import Editor.Scene
import Editor.Workspace

/-!
# The run panel: `run` into a workspace's `*run*` buffer

A run is the second kind of a scope's record (`Compile.Kind.run`,
`Compile.lean`, "Two kinds of record"): a program's run on its input, over
and over, with its standard output, its standard error, its exit status
and its duration in a panel, `*run*`, docked at the bottom edge. It is the
compile mode's, not a package of its own (the operator's choice): it runs
on compile's job (`compile-run`, the order's kind saying it is a run), keeps
its record in a store of its own per workspace (`Compile.runStore`), reads
its output with the same error formats into a list of locations of its
own, and `next-error` and `RET` reach them as a compilation buffer's
(`Compile.lean`, "Stepping"). Written over the editor API
(`Editor/Api.lean`) and the job port (`Editor/Job.lean`). The commands, the
job and the mode as compiled code registers them are in
`Compile/Compiled.lean`.

## The commands

- **`run-command`** (`runCommandName`): a location that cannot run
  commands refuses, as compile's do (`Compile.scopeOf`). With a line, it
  is the scope's run line from then on: the run record keeps it as written,
  `{day}` and all, with the directory it runs in (the first on-mode's root,
  else the scope's root), the run history records it (`runHistoryStore`,
  per project, or the unscoped store's for a directory scope, apart from
  compile's), and the run starts ("Starting a run"). With none it prompts,
  `Run command: `, with the record's last line as its text, and two
  sources of candidates: the run history and the line of every command the
  active modes offer (`Compile.hookOffers`, after `Compile.refreshScope`);
  the answer comes back to it, and an empty answer says `run-command: no
  command`.
- **`run`** (`runName`): the same refusal; then the record's last line, in
  its directory, with no prompt, from any buffer of the workspace; with
  none, it opens `run-command`'s prompt.
- **`kill-run`** (`killRunName`): with the scope's run in flight, its job
  and its clock are cancelled by their keys, which kills the child with its
  process group, the record keeps `killed` as its end, the header says
  `killed after <elapsed>`, and the echo area `<label>: killed after
  <elapsed>`. With none, it says `kill-run: nothing is running in <label>`.

## Starting a run

`startRun`, for `run` and `run-command`:

1. **The day** is the day of the focused buffer's file name (`dayOf?`,
   `Compile/Day.lean`), else the day of the record's last run
   (`Record.day`): so `run` from `*run*`, which has no file, or from
   `Util.lean` reruns the last day.
2. **The substitution** (`substituteDay`): a line with `{day}` and no day
   says `noDay`, naming `{day}`, and starts nothing.
3. **The start** is compile's (`Compile.start` with `Kind.run`): the job
   keyed by `Kind.jobKey` (`run <location>`), so a run and a compile run at
   once; the record keeps the line as written and runs it with the day put
   in, keeps the day, and clears its last end, its locations and its
   current one. A run in flight is cancelled by the keyed start before the
   new one's job starts (`Loop.Driver`, "A spawn"; the host's keyed
   start), which kills its child: so there is no prompt, unlike compile's
   restart, and the new child starts only after the old one was killed.
4. **The clock** (`clockJob`, `run-clock`) is started keyed by
   `clockKey`; a host that is not handed it refuses it, and the refusal is
   not said: that host's header changes only on output and at the end.
5. **The panel.** A made buffer is read-only, made as the compilation
   buffer is, with the workspace or the `compile-directory` local, so the
   buffer's scope is the run's; it is named `*run*`, else `*run: <label>*`,
   else the first free name of that (`Compile.freeBufferName`), given the
   mode `run`, and shown where the display rules say for the opener, with
   the focus staying, and with no rule that matches docked at the bottom
   edge, or in the stack under a layout with no bottom edge
   (`Compile.Kind.fallback`, `BufferId.display`'s `fallback`). The default
   config's layout has a bottom edge (`config/default/init.lean`); an edge
   with no window docked reserves no strip.

## The panel

- **The header** is row 0 of `*run*` (`Run.header`): `<label>: <line> ·
  <state> · run <n>`, the line as it ran, the state `running <elapsed>`
  while the child runs, and once it ended `exit N after <duration>`,
  `signal N after …`, `killed after …`, `stopped after …: <why>` or `could
  not start: <why>` (`Run.state`), and the run's number in the workspace.
  It shows no clock time: the job clock only says how far apart two
  readings are (`Editor/Watch.lean`), and a wall clock is task
  `run-header-wall-clock`. It is derived from the record, so a check reads
  the state, not the pixels.
- **It is rewritten in place** (`rewriteHeader`) on each delivery of
  output, at the end, at a kill, and once a second while the child runs
  (`run-tick`, posted by `run-clock`, `Timer.every`). A rewrite that
  changes the row's length moves every span and link of the buffer and
  every location of the record by the difference (`Site.shift`,
  `Decoration.shift`, `Link.shift`), rows kept: the cost of a re-encode of the record, as
  each post already pays, fine for hundreds of locations.
- **Output.** `run-output` (`runOutputName`) appends, while the run is the
  one in flight (`Compile.current`), each delivery's lines, standard
  output's then standard error's, as one rich-text tail with following
  (`Compile.append`); each standard error line, from its first byte to its
  last, is a span in the face `run.stderr` (`stderrSpans`), and a standard
  output line has none, so it is drawn in the default face. The locations
  of those lines are found as compile finds them (`Compile.noteSites`),
  with the run's modes' formats, each a span and a link as a compilation
  buffer's are (`Compile.tailOf`), its link naming the run's list
  (`Kind.visitArguments`); their spans come after the standard error
  spans, so a location's face is drawn over the line's. The compile record's `latest`
  becomes `run` whenever lines were appended (`markLatest`), here and at
  the end.
- **The end** (`runFinished`): the run is cleared, its end and duration
  kept (`Record.ended`), the last delivery's lines appended as output's
  are, with no trailer line, the header rewritten, the clock cancelled, and
  `<label>: <state>` said. A killed or replaced run's late output and end
  are dropped.

## The job

The run's job is compile's, `compile-run` (`Compile.runWorkWith`), and
`Compile.runWork` here is the one a host is handed: its finish is
`Compile.finished` for a compile and `runFinished` for a run
(`finishedOf`). The clock is `run-clock` (`clockWork`): every second it
posts `run-tick` with the place and the run, as many times as the run job
reads at most.

## The mode

`run` (`runMode`), whose buffer is read-only. It fills `refresh` with `run`
and `activate` with `compile-goto-error`, which follows the link at the
cursor of `*run*` as of a compilation buffer, to the run's location.

Pinned by `CompileTest.runPanelChecks` and `CompileTest.compileDayChecks`,
on the loop's driver over the editor's models, the job model and the
process model, and `CompileTest.compileLocationChecks`, for the stepping
across the two lists; through a host on a stepped stage with the default
config by `CompileTest.runHostChecks`, and over the real process service by
`CompileTest.runRealProcessCheck`, in the package's linked test.
-/

namespace Editor.Compile

/-- The name the command that reruns the scope's run line is registered
under. -/
def runName : String :=
  "run"

/-- The name the command that sets the scope's run line and runs it is
registered under. -/
def runCommandName : String :=
  "run-command"

/-- The name the command that kills the scope's run is registered under. -/
def killRunName : String :=
  "kill-run"

/-- The name the command the clock posts each second is registered
under. -/
def tickName : String :=
  "run-tick"

/-- The name the job that ticks the run's header is registered under. -/
def clockJob : String :=
  "run-clock"

/-- The face a run's standard error line is drawn in. -/
def stderrFace : FaceName :=
  ⟨"run.stderr"⟩

/-- The label of `run-command`'s prompt. -/
def runPromptLabel : String :=
  "Run command: "

/-- What `run-command` says of an empty answer. -/
def noRunCommand : String :=
  s!"{runCommandName}: no command"

/-- What `kill-run` says with nothing running in the scope labelled
`label`. -/
def nothingRunningRun (label : String) : String :=
  s!"{killRunName}: nothing is running in {label}"

/-- The key of the clock of the run in `place`. -/
def clockKey : Place → String
  | .workspace location => s!"{clockJob} {location.describe}"
  | .directory path => s!"{clockJob} directory {path}"

/-! ## The pure core -/

/-- The state the header says of `record` at the clock's reading `now`
("The panel", in the module docs). -/
def Run.state (record : Record) (now : Nat) : String :=
  match record.running, record.ended with
  | some running, _ => s!"running {elapsed (now - running.started)}"
  | none, some (how, duration) =>
    let after := elapsed duration
    match how with
    | .exited (.code n) => s!"exit {n} after {after}"
    | .exited (.signal n) => s!"signal {n} after {after}"
    | .killed => s!"killed after {after}"
    | .stopped detail => s!"stopped after {after}: {detail}"
    | .couldNotStart detail => s!"could not start: {detail}"
  | none, none => "not run"

/-- The header of `*run*` in the scope labelled `label`, its run of `line`
as `record` keeps it, at the clock's reading `now` ("The panel", in the
module docs). -/
def Run.header (label line : String) (record : Record) (now : Nat) : String :=
  s!"{label}: {line} · {Run.state record now} · run {record.runs}"

/-- `offset` moved by `delta`, and never before 0. -/
def shiftOffset (offset : Nat) (delta : Int) : Nat :=
  ((offset : Int) + delta).toNat

/-- The site with its byte range moved by `delta`, its rows kept: what a
rewrite of the header that changed its length by `delta` does to it. -/
def Site.shift (site : Site) (delta : Int) : Site :=
  { site with
    start := shiftOffset site.start delta, stop := shiftOffset site.stop delta }

/-- The span moved by `delta`. -/
def Decoration.shift (span : Decoration) (delta : Int) : Decoration :=
  { span with
    start := shiftOffset span.start delta, stop := shiftOffset span.stop delta }

/-- The link moved by `delta`, its target kept. -/
def Link.shift (link : Link) (delta : Int) : Link :=
  { link with
    start := shiftOffset link.start delta, stop := shiftOffset link.stop delta }

/-- The spans of the standard error lines `stderr`, appended after the
lines `stdout` at the byte offset `start`, each ended with a line feed:
each from its first byte to its last, in `run.stderr`; an empty line has
none. -/
def stderrSpans (start : Nat) (stdout stderr : Array String) : Array Decoration :=
  let first := start + (stdout.map (·.utf8ByteSize + 1)).foldl (· + ·) 0
  (stderr.foldl
      (fun (state : Array Decoration × Nat) (line : String) =>
        let (spans, offset) := state
        let stop := offset + line.utf8ByteSize
        ((if line.isEmpty then spans else spans.push { start := offset, stop, face := stderrFace }),
          stop + 1))
      (#[], first)).1

/-! ## The panel -/

/-- Rewrites the header of the kept `*run*` buffer of `place`, its run of
`line`, from its run record ("The panel", in the module docs), and moves
the record's locations and the buffer's spans and links by the change in
its length. -/
def rewriteHeader (place : Place) (line : String) : EditorM Unit := do
  let state ← editorState
  let record := recordOf state place .run
  let some id := kept state record | return
  let .ok text ← id.text | return
  let header := Run.header (placeLabel state place) line record (← Watch.now)
  -- The text always ends in a line feed, so row 1 starts after the header.
  let old := (← text.offsetOf ⟨1, 0⟩) - 1
  id.writing do
      text.replaceRange 0 old header
  let delta : Int := (header.utf8ByteSize : Int) - (old : Int)
  if delta != 0 then
    let spans := ((state.buffer? id).map (·.spans)).getD #[]
    unless spans.isEmpty do
      discard <| id.setSpans (spans.map (Decoration.shift · delta))
    let links := ((state.buffer? id).map (·.links)).getD #[]
    unless links.isEmpty do
      discard <| id.setLinks (links.map (Link.shift · delta))
    unless record.locations.isEmpty do
      setRecord place { record with locations := record.locations.map (·.shift delta) } .run

/-- Has the compile record of `place` say that the run's buffer got the
child's output last ("Stepping", in `Compile.lean`). -/
def markLatest (place : Place) : EditorM Unit := do
  let record := recordOf (← editorState) place
  unless record.latest == .run do
    setRecord place { record with latest := .run }

/-- Appends the lines `stdout` and then `stderr` of the run in flight to the
kept `*run*` buffer of `place`, with its standard error spans and the
locations they give, and keeps `record` with them; the compile record's
`latest` becomes `run` ("The panel", in the module docs). -/
def appendRun (place : Place) (record : Record) (stdout stderr : Array String) : EditorM Unit := do
  let state ← editorState
  setRecord place record .run
  let some id := kept state record | return
  let lines := stdout ++ stderr
  if lines.isEmpty then
    return
  let some start ← endOf id | return
  let (noted, added) ← noteSites record id start lines
  let tail := tailOf place added start.2 lines .run
  -- The standard error spans go first, so a location's face is drawn over
  -- its line's.
  append id { tail with spans := stderrSpans 0 stdout stderr ++ tail.spans }
  setRecord place noted .run
  markLatest place

/-- `run-output`: appends the lines its arguments carry after the place, the
run and how many are standard output's (`outputArguments`) to the scope's
`*run*` buffer, while that run is in flight, and rewrites the header ("The
panel", in the module docs). -/
def runOutputCommand (call : Call) : EditorM Unit := do
  let some (place, .nat run :: .nat count :: rest) := Place.of? call.arguments | return
  let some (record, running) ← current place run .run | return
  let lines :=
    rest.toArray.filterMap fun
      | .str line => some line
      | _ => none
  appendRun place record (lines.extract 0 count) (lines.extract count lines.size)
  rewriteHeader place running.line

/-- The command a finished run hands the loop ("The panel", in the module
docs): while the run is in flight, it is cleared and its end kept, its last
lines appended, the header rewritten, the clock cancelled and the end
said. -/
def runFinished (order : Order) (stdout stderr : Array String) (how : How) : EditorM Unit := do
  let some (record, running) ← current order.place order.run .run | return
  let duration := (← Watch.now) - running.started
  let record :=
    { record with
      running := none, ended := some (how, duration) }
  appendRun order.place record stdout stderr
  rewriteHeader order.place running.line
  cancelJob (clockKey order.place)
  message s!"{placeLabel (← editorState) order.place}: {Run.state record 0}"

/-- The command a finished run job hands the loop: a compile's `finished`,
its two streams joined, or a run's `runFinished` ("The job", in the module
docs). -/
def finishedOf (order : Order) (stdout stderr : Array String) (how : How) : EditorM Unit :=
  match order.kind with
  | .compile => finished order (stdout ++ stderr) how
  | .run => runFinished order stdout stderr how

/-- The run job a host is handed, `compile-run` (`Compile.runWorkWith`),
finishing with `finishedOf`. -/
def runWork (arguments : List Argument) : Work :=
  runWorkWith finishedOf arguments

/-- `run-tick`: rewrites the header of the run its arguments name, the place
and the run, while it is in flight; otherwise nothing. -/
def tickCommand (call : Call) : EditorM Unit := do
  let some (place, [.nat run]) := Place.of? call.arguments | return
  let some (_, running) ← current place run .run | return
  rewriteHeader place running.line

/-- The clock job, `run-clock` ("The job", in the module docs): every second
from its start, it posts `run-tick` with its arguments, the place and the
run. It fails only for arguments that are not those. -/
def clockWork (arguments : List Argument) : Work := fun _ => do
  let some (place, [.nat run]) :=
    Place.of? arguments | throw s!"{clockJob}: its arguments are not a place and a run"
  let mut timer ← Timer.every 1000
  for _ in [0:readLimit] do
    timer ← timer.tick
    post { command := tickName, arguments := place.arguments ++ [.nat run] }
  return pure ()

/-! ## The commands -/

/-- Starts a run of `stored`, the scope's run line as written, in
`directory` for `scope`, with the on-modes `modes`, asked from `view`
showing `buffer` by the command `name` ("Starting a run", in the module
docs). -/
def startRun (name : String) (view : ViewId) (buffer : BufferId) (scope : Scope) (stored : String)
    (directory : System.FilePath) (modes : Array Workspace.OnMode) : EditorM Unit := do
  let state ← editorState
  let record := recordOf state scope.place .run
  let fileDay := ((state.buffer? buffer).bind (·.file)).bind fun file => dayOf? file.path.toString
  let day := fileDay.orElse fun _ => record.day
  match substituteDay stored day with
  | .error reason =>
    message reason
  | .ok line =>
    unless ← start name view scope line directory modes .run stored day do
      return
    rewriteHeader scope.place line
    if let some running := (recordOf (← editorState) scope.place .run).running then
      -- A host not handed the clock refuses it; its header changes on
      -- output and at the end only.
      discard <|
          startJob clockJob (scope.place.arguments ++ [.nat running.run]) (key :=
            some (clockKey scope.place))

/-- `run-command` ("The commands", in the module docs): the line is its
first argument; an answer of its prompt comes back with `true` after it. It
runs in the first on-mode's root, or the scope's. The prompt offers the
record's last line, and the run history and the active modes' commands. -/
def runCommandCommand (call : Call) : EditorM Unit := do
  let (scope, refusal) ← scopeOf call runCommandName
  if let some reason := refusal then
    message reason
    return
  let state ← editorState
  let record := recordOf state scope.place .run
  let buffer := call.target.window.buffer
  let modes := modesOf state record buffer
  let directory := (modes[0]?.map (·.root)).getD scope.root
  match call.arguments with
  | .str line :: rest =>
    if !line.trimAscii.isEmpty then
      startRun runCommandName call.target.window.id buffer scope line directory modes
    else
      if rest matches .bool true :: _ then
        message noRunCommand
      else
        ask scope record modes
  | _ =>
    ask scope record modes
where
  /-- Opens the prompt for a line, whose answer comes back to
  `run-command`. -/
  ask (scope : Scope) (record : Record) (modes : Array Workspace.OnMode) : EditorM Unit := do
    refreshScope scope modes
    let offered ← hookOffers scope modes
    let state ← editorState
    discard <|
        prompt runPromptLabel { command := runCommandName, arguments := [.bool true] }
          ((record.last.map (·.1)).getD "")
          [.given (.ofTexts "run-history" runCommandName (history state scope .run)),
            .given (.ofTexts "run-mode-commands" runCommandName (offered.map (·.line)))]

/-- `run` ("The commands", in the module docs): reruns the scope's run line
in its directory with no prompt; with none, it asks as `run-command` does. -/
def runRunCommand (call : Call) : EditorM Unit := do
  let (scope, refusal) ← scopeOf call runName
  if let some reason := refusal then
    message reason
    return
  let record := recordOf (← editorState) scope.place .run
  match record.last with
  | none =>
    runCommandCommand { call with arguments := [] }
  | some (line, directory) =>
    startRun runName call.target.window.id call.target.window.buffer scope line directory
        record.modes

/-- `kill-run` ("The commands", in the module docs). -/
def killRunCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let scope := Scope.of state call.target.window.buffer
  let record := recordOf state scope.place .run
  match record.running with
  | none =>
    message (nothingRunningRun scope.label)
  | some running =>
    cancelJob (Kind.run.jobKey scope.place)
    cancelJob (clockKey scope.place)
    let record :=
      { record with
        running := none, ended := some (.killed, (← Watch.now) - running.started) }
    setRecord scope.place record .run
    rewriteHeader scope.place running.line
    message s!"{scope.label}: {Run.state record 0}"

/-- The `run` mode ("The mode", in the module docs). -/
def runMode : Mode :=
  { name := runModeName, roles := [(Role.refresh, runName), (Role.activate, gotoName)] }

end Editor.Compile
