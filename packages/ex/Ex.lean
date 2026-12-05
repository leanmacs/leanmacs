import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Ex.Line
import Editor.Quit
import ExApi
import FilesApi
import ShellApi

/-!
# The ex command line

The ex line is a prompt whose answer is run as a named ex command
(`docs/design/keymaps-and-modes.md`, "The ex command line"). It is one
command, `ex`, written over the editor API (`lean/Editor/Api.lean`): it asks for
a line and then runs it. The commands the shipped ex names run that are the
ex line's own are here too: `quit`, `quit-buffer`, `save-and-quit` and
`reload-config`.
The commands as compiled code registers them, and the ex names that ship,
are in `Ex/Compiled.lean`.

A module of the Lake package `ex` (`packages/ex/`) since the
features-as-packages roadmap's phase 8; its declarations keep their names
(`Editor.Ex.…`). The package's entry module brings it into the set's
config base (`Ex/EditorPackage.lean`), so config calls them. The names
`ex` and `quit` are the interface package's (`ExApi`,
`packages/ex-api/`), which whoever reaches the ex line by name, as the
Vim scheme's `:` does, imports in this module's place. What an ex line is
made of, its parts, its ranges and a name's binding, stays the core's
(`lean/Editor/Ex/Line.lean`).

## The ex command

- **`ex` asks for its line when it is given none** (`exCommand`), as the
  open command asks for its path (`packages/files/Files.lean`). With a string as
  its first argument it runs that line. With anything else first, or
  nothing, it asks with a prompt labelled `label`, whose continuation is
  `ex` itself with no argument of its own: when the prompt is accepted the
  command runs again with the line as its first argument, in the view it
  was asked from (`docs/design/concurrency.md`, "Prompts"). A key bound to
  it under the Vim scheme hands it a count and a register, so its first
  argument is no line, and it asks. Handed `false` and then a string
  (`ExApi.asking`), it asks with that string already typed in the prompt:
  the Vim scheme's `!` operator opens the line so, holding the stretch's
  range and `!`.
- **Where the prompt is refused**, because one is open, the echo area says
  so (`notAsking`): the command's name, then the refusal's sentence. The
  open prompt stays.
- **The prompt's candidates are the `:!` lines of the buffer's scope, then
  the ex names that are bound**: the history of the asking buffer's project,
  or the editor-wide one for a buffer outside any workspace, newest first
  (`Shell.history`, `shell-api`'s, `packages/shell-api/ShellApi.lean`), then the bound names (`exNames`,
  `lean/Editor/Api.lean`), which the loop answers from the registry as it is
  when the line is asked for. So while a line is being typed the scene
  lists the lines and names it matches, a key of the minibuffer chooses
  one, and accepting runs the chosen one (`packages/minibuffer/Minibuffer.lean`).
  Typing `!` lists the history. The prompt asks for the sources of the
  category `ex-line` (`lean/Editor/Completion.lean`), with two as its
  defaults, in that order: `historySource` (`ex-history`) and
  `namesSource` (`ex-names`), which compiled code registers under their
  names in that category too. So config adds to what the ex line lists by
  registering a source in `ex-line`, after the two, and replaces one by
  registering a source under its name; a host that registered none lists
  the two.
  - **The typed line is the pattern, whole.** A line with an argument
    matches no name, so nothing is listed, and accepting runs the line as
    typed. A name is completed, an argument is not.
  - **Nothing is chosen unless a key chooses it.** A typed name and the
    accept key run what was typed, as before there were candidates: `r`
    and the accept key is the name `r`, which nobody bound, and not
    `reload`.
- **Running a line** (`run`):
  1. the line is parsed into its range, its name and its argument
     (`Ex.parse`, `lean/Editor/Ex/Line.lean`). A line that is empty or all
     white space runs nothing and says nothing, as Vim's does. A range
     before a name, which no name takes, is said (`noRange`), and nothing
     runs; so is a range alone, which in Vim goes to a line
     (`rangeAlone`);
  2. **a line of the bang form** (`:!cmd`, `Line.bang`) is handed to the
     shell, by the names of the interface package `shell-api`
     (`packages/shell-api/ShellApi.lean`; the shell, `packages/shell/Shell.lean`, implements it). With
     no range, the command
     `shell-command` is asked to run after this one with the text after
     the `!` and the line, trimmed (`invoke`). With a range, `:{range}!cmd`,
     the range is resolved against the view the line was asked from
     (`Range.resolve`, `lean/Editor/Ex/Line.lean`): `.` is its primary cursor's
     line, `$` its buffer's last (`linesOf`). A range that resolves to no
     lines is said, `<line>: ` and why; otherwise `shell-filter` is asked
     to run with the first and the last line, the text and the line. `:!`
     with nothing after it is said (`ShellApi.noCommand`). No binding is asked
     of a bang line;
  3. the command asks which command the name is bound to (`exBinding`),
     which the loop answers from the registry as it is at this step. A
     name nobody bound is said in the echo area (`unknown`), and the
     editor goes on;
  4. the binding makes the invocation (`Binding.invocation?`). An argument
     for a name that takes nothing is said (`noArgument`), and nothing
     runs;
  5. the command asks for the invocation to be run after it (`invoke`).
- **The command a line runs is a step of its own.** `ex` does not run it:
  the loop hands the invocation to its host, which runs it before the next
  event, as it runs a prompt's continuation (`lean/Editor/Loop.lean`,
  "Prompts"). So an accepted ex line is three steps: the accept command,
  `ex` with the line, and the bound command. The bound command is looked
  up by the loop when its step runs, after `ex`'s step, and is run like
  any command: one rollback, one scene, and what becomes of it in the echo
  area under its own name. A name no command is registered under is said
  by the loop, `<command>: no such command`.
- **So an ex command's error goes to the echo area as a command's does**,
  with no rule here: a refusal of the bound command is the loop's to say,
  and an unknown ex name is a message of `ex`, which ran to its end.

## Quit

- **`quit`** (`quitName`, `quitCommand`) asks the editor to quit (`quit`,
  `lean/Editor/Api.lean`; `docs/design/concurrency.md`, "Quit"). The ex
  names `q` and `q!` are not bound to it: they run `quit-buffer` ("Quit a
  buffer", below), which runs this rule only when the buffer it closes is
  the last. The name, the rule and the command are the core's
  (`lean/Editor/Quit.lean`), since the loop runs the name and the rule;
  `quitName`, `notQuitting`, `closeRequested` and `quitCommand` here are
  defined from them. Config can bind `qa` and `qa!` to it.
- **It is refused while a buffer that holds a file has unsaved changes**,
  and says so in the echo area (`notQuitting`): `quit: <name> has unsaved
  changes`, with the first such buffer's name. The editor goes on.
- **A buffer with no file never blocks it.** The scratch buffer cannot be
  saved, and `:w !cmd` is not built, so a rule that counted it would leave
  no way to quit once anything was typed there. This departs from Vim,
  which refuses.
- **It waits for a save in flight.** The command asks, and the loop says
  stop once the save's result has been delivered (`lean/Editor/Loop.lean`,
  "Quit"): `w` then `q`, typed as fast as you like, writes the file and
  quits. If that save is refused the quit is withdrawn, and the save's
  refusal is what the echo area says, whether or not the buffer was
  modified: the editor never leaves on a save that did not write the
  file.
- **The system's quit runs it.** Command-Q, Quit from the Dock's menu, a
  logout, restart or shutdown reach the loop as `Event.quitRequested`,
  which runs the command named `quit`, not `quit-buffer`, by these rules (`lean/Editor/Loop.lean`,
  "Quit"). When it does not quit, the system is told to keep the editor
  running.
- **A quit discarding.** Called with `true` first, `quit` asks the
  editor to quit discarding (`forceQuit`, `lean/Editor/Api.lean`): never
  refused, it leaves with unsaved changes and without waiting for a save
  in flight, and the session restore ends the run, so nothing is restored
  at the next start. It is the way out of a quit that waits for ever, and
  what `q!` runs on the last buffer. Only a call with `true` first forces:
  the close button and the system's quit call `quit` with no arguments and
  keep the rules above.

## Quit a buffer

- **`quit-buffer`** (`quitBufferName`, `quitBufferCommand`) closes the
  buffer of the window it was called with, as Doom Emacs's `:q` does, and
  quits the editor only when that buffer is the last (`closeOrQuit`). The
  ex name `q` is bound to it, and `q!` binds it with `true` first.
- **Which buffer is the last is `buffers-api`'s rule** (`BuffersApi.isLast`,
  "Which buffers count as open" in its module docs): no other open buffer
  holds a file. So `q` in the scratch buffer with a file's buffer open
  closes the scratch buffer, and `q` in the only file's buffer quits
  however many special buffers are open.
- **On the last buffer it is the quit**: the quit rule (`closeRequested`)
  without `true`, with its refusal, its wait for a save in flight and its
  withdrawal on a refused save ("Quit", above), and `forceQuit` with
  `true`. So `w` then `q` on the last buffer writes the file and quits.
- **On another buffer it closes it** through the buffers implementation
  (`BuffersApi.buffers?`'s `close`): every window that showed it shows
  another, by `close`'s rule. With no implementation it says
  `BuffersApi.noImplementation quitBufferName`. It says nothing when it
  closes, as `bd` does not.
  - **Unsaved changes refuse it** (without `true`), in the quit rule's
    words, `quit: <name> has unsaved changes` (`notQuitting`), so `q`
    says the same thing whether or not the buffer is the last. Nothing
    closes.
  - **A save in flight refuses it** (without `true`), as `bd` is refused:
    `quit: <name> is being saved; try again when it is written`
    (`beingSaved`). A close has nothing to wait in, and the save may yet
    be refused.
  - **With `true`** (`q!`) it closes the buffer whatever its changes and
    whatever save is in flight; the files feature handles a buffer removed
    while its save runs.
- **The refusals are checked here**, not by `close-buffer`, so the rule is
  this package's and its tests see it on `buffers-api`'s fake, whose close
  refuses nothing.

## A window's close request

- **A close request is a quit by `quit`'s rule**, the one `q` runs on the
  last buffer. The rule is one program,
  `closeRequested`, which `quitCommand` runs when not called with `true`,
  and which the loop runs itself for a window's close request
  (`lean/Editor/Loop.lean`, "Quit"): refused with
  `notQuitting` while a buffer that holds a file has unsaved changes,
  waiting for a save in flight, and withdrawn by a save that is refused.
- **The loop runs the rule, not the command registered as `quit`**, so a
  host that registers no ex command still closes its window, and config's
  `quit` does not replace what the close button does.

## Save and quit

- **`save-and-quit`** (`saveQuitName`, `saveQuitCommand`) is one command:
  it starts the save of the buffer of the window it was called with,
  through the files implementation's `save` (the interface library
  `files-api`, `FilesApi.files?`), and then closes that buffer, or quits
  when it is the last (`BuffersApi.isLast`, "Quit a buffer"). The ex name
  `wq` is bound to it. With no files implementation it says
  `FilesApi.noImplementation saveQuitName`, and neither closes nor quits.
- **On a buffer that is not the last, it closes it once the file is
  written.** The save is started with a follow-up job, `close-after-save`
  (`closeAfterSaveJob`), which the files implementation starts only after
  the write succeeded and never for a save that was refused; the job does
  no work, and its finishing command (`closeAfterSave`) runs `q`'s step
  (`closeOrQuit`) on the buffer if it is still there. So an edit made
  while the save ran refuses the close with `notQuitting`, and a buffer
  that has become the last by then quits by the rule. A save that did not
  start (no file, or an earlier save in flight), or was refused, says its
  own message and closes nothing.
  Closing at once would lose the edits if the save were then refused.
- **On the last buffer**, it reads the state again after starting the
  save, and asks the editor to quit only if that buffer then has a save in
  flight. The rest of this section is that path.
- **What the save says is the files implementation's.** The texts below
  (no file, a refusal, a save in flight) are its, the files feature's
  (`packages/files/Files.lean`) in the default set.
- **The quit waits for the save**, by the rule above: the file is
  written, the save's result is delivered, and that step says stop. The
  order is fixed by the wait, not by timing.
- **When the save did not start, it does not quit.** A buffer with no
  file says so (the files feature's `Files.noFile`), and the editor goes on, as Vim's `wq`
  does with no file name.
- **When the save is refused**, the file having changed on disk, the quit
  is withdrawn and the echo area says the save's refusal
  (the files feature's `Files.notSaved`). That holds for a buffer that is not modified too:
  its save is refused all the same, and the editor goes on.
- **Another buffer's unsaved changes do not stop it.** Only a buffer
  that holds a file can have them, and such a buffer counts, so the one
  saved is then not the last: it is closed once written and the other
  stays open. On the last buffer every other buffer has no file, and the
  quit rule finds none unsaved.
- **It saves a buffer that is not modified too**, as Vim's `wq` does.
- **While an earlier save of the buffer is in flight** the save command
  says so (the files feature's `Files.beingSaved`) and starts none; the buffer has a save in
  flight, so the quit is asked.
  - It waits for that save, and the echo area keeps the save command's
    message until the save's result is delivered.
  - If the buffer was edited since that save began, the quit is refused
    with the buffer's name, and the refusal (`notQuitting`) is what the
    echo area says, in place of the save command's message. The earlier
    save still writes the text from before the edit, and the buffer
    stays modified.

## Reload

- **`reload-config`** (`reloadName`, `reloadCommand`) asks for the config
  to be reloaded (`reloadConfig`, `lean/Editor/Api.lean`). The ex name `reload`
  is bound to it.
- **The reload is asynchronous.** The command runs to its end at once; the
  host starts the reload job, and the new config is installed between two
  later events (`docs/design/concurrency.md`, "Reload"). A key typed
  before the install runs the old config's binding.
- **It says nothing.** A reload's report is the host's to show: the
  headless host prints it, and nothing puts it in the echo area.

## Where an addition goes

| Addition | Where |
|---|---|
| An ex name | A binding in `Ex/Compiled.lean`, or config's `exCommand` (`lean/Editor/Setup.lean`); nothing here |
| A command an ex name runs | Here if it is the ex line's own, with its name and its messages, and its registration in `Ex/Compiled.lean` |
| A part of a line | `lean/Editor/Ex/Line.lean`, and its use in `run` |

Pinned by `ExTest.exChecks`, on the loop's driver over the editor's
models and the test scheme.
-/

namespace Editor.Ex

/-- The name the ex command is registered under: the interface
package's. -/
def name : String :=
  ExApi.name

/-- The label of the prompt the ex command asks for its line with. -/
def label : String :=
  ":"

/-- What the echo area says when a line's name is one nobody bound. -/
def unknown (name : String) : String :=
  s!"{name}: not an ex command"

/-- What the echo area says when a line gives an argument to a name that
takes nothing. -/
def noArgument (name : String) : String :=
  s!"{name}: takes no argument"

/-- What the echo area says when a line gives a range to a name: no name
but the bang form's takes one. -/
def noRange (name : String) : String :=
  s!"{name}: takes no range"

/-- What the echo area says for a line that is a range alone: Vim goes to
that line, which is not built. -/
def rangeAlone : String :=
  "a range alone, to go to a line, is not built"

/-- What the echo area says when the ex command was called with no line and
could not ask for one: the refusal's own sentence, after the command's
name. -/
def notAsking (refusal : PromptRefusal) : String :=
  s!"{name}: {refusal.describe}"

/-- How many lines the text of `target`'s buffer has (`TextId.lineCount`),
and the line of its primary cursor, from 1, no further than the last. -/
def linesOf (target : Target) : TextM (Nat × Nat) := do
  let text := target.buffer.text
  let count ← text.lineCount
  let selection ← target.selection
  let head := (selection.ranges[selection.primary]?).map (·.head) |>.getD 0
  return (count, min count ((← text.pointOf head).row + 1))

/-- Runs the ex line `line`, typed in the view of `target` ("Running a
line", in the module docs): parses it; hands a bang line to the shell,
resolving its range against `target` first; otherwise asks which command
its name is bound to, and asks for that command to be run after this one,
with the line's argument. A line that is empty or all white space runs
nothing. A name nobody bound, an argument for a name that takes nothing, a
range before a name and a range that resolves to no lines are each said in
the echo area, and nothing runs. -/
def run (target : Target) (line : String) : EditorM Unit := do
  let some parsed := parse line | return
  let typed := trimmed line
  if parsed.bang then
    match parsed.range, parsed.argument with
    | _, none =>
      message ShellApi.noCommand
    | none, some text =>
      invoke { command := ShellApi.commandName, arguments := [.str text, .str typed] }
    | some range, some text =>
      let (count, current) ← linesOf target
      match range.resolve current count with
      | .error why =>
        message s!"{typed}: {why}"
      | .ok (first, last) =>
        invoke
            { command := ShellApi.filterName
              arguments := [.nat first, .nat last, .str text, .str typed] }
    return
  if parsed.range.isSome then
    message (if parsed.name.isEmpty then rangeAlone else noRange parsed.name)
    return
  let some binding ← exBinding parsed.name | message (unknown parsed.name)
  let some invocation := binding.invocation? parsed.argument | message (noArgument parsed.name)
  invoke invocation

/-- The completion source of the `:!` lines of the scope of the buffer the
query's view shows (`Shell.history`), newest first, for the ex line's
prompt: `ex-history`, of the category `ex-line`. A view with no window
answers none. -/
def historySource : Completion.Source :=
  { name := "ex-history", category := "ex-line"
    candidates := fun query => do
      let state ← editorState
      let some target := state.target? query.view | return #[]
      return (Shell.history state target.window.buffer).map Completion.Candidate.ofText }

/-- The completion source of the ex names that are bound (`exNames`), for
the ex line's prompt: `ex-names`, of the category `ex-line`. -/
def namesSource : Completion.Source :=
  { name := "ex-names", category := "ex-line"
    candidates := fun _ => return (← exNames).map Completion.Candidate.ofText }

/-- The ex command as it is called: runs the line that is its first
argument, a string, in the view it was called with (`run`). With anything
else first, or nothing, it asks
for the line (`prompt`, labelled `label`), with itself as the continuation
and the ex names that are bound as the candidates:
the answer is then its first argument, and it runs in the view it was asked
from. Handed `false` and then a string (`ExApi.asking`), it asks so with
that string already typed. Where the prompt is refused, because one is open, it says so in the
echo area (`notAsking`). -/
def exCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str line :: _ =>
    run call.target line
  | .bool false :: .str initial :: _ =>
    asking initial
  | _ =>
    asking ""
where
  /-- Ask for the line with `initial` already typed. -/
  asking (initial : String) : EditorM Unit := do
    if let .error refusal←
        prompt label { command := name } (initial := initial) (sources :=
          [.category "ex-line" [historySource, namesSource]]) then
      message (notAsking refusal)

/-- The name the quit command is registered under: the interface
package's, which is the core's (`Quit.name`, `lean/Editor/Quit.lean`). -/
def quitName : String :=
  ExApi.quitName

/-- What the echo area says when the quit command was refused: its name,
then why. The core's (`Quit.notQuitting`). -/
def notQuitting : QuitRefusal → String :=
  Quit.notQuitting

/-- The quit rule, as the quit command and a window's close request run it
("A window's close request", in the module docs): the core's
(`Quit.closeRequested`, `lean/Editor/Quit.lean`), which the loop runs for a
close request (`lean/Editor/Loop.lean`, "Quit"). -/
def closeRequested : EditorM Unit :=
  Quit.closeRequested

/-- The quit command as it is called, the core's (`Quit.command`,
`lean/Editor/Quit.lean`): with `true` first, as `q!` calls it, it asks the
editor to quit discarding (`forceQuit`, `lean/Editor/Api.lean`); with
anything else it asks the editor to quit (`quit`) and says a refusal in the
echo area (`notQuitting`), by the rule a close request runs
(`closeRequested`). -/
def quitCommand (call : Call) : EditorM Unit :=
  Quit.command call

/-- The name the command that closes the window's buffer, and quits the
editor on the last, is registered under ("Quit a buffer", in the module
docs). -/
def quitBufferName : String :=
  "quit-buffer"

/-- What the echo area says when the buffer called `name`, which is not the
last, was not closed because a save of it is in flight. -/
def beingSaved (name : String) : String :=
  s!"{quitName}: {name} is being saved; try again when it is written"

/-- Closes the buffer `id`, or quits the editor when it is the last
(`BuffersApi.isLast`; "Quit a buffer", in the module docs). On the last it
asks the editor to quit, discarding (`forceQuit`) when `discarding`, and by
the quit rule (`closeRequested`) otherwise. On another, unless
`discarding`, a save in flight (`beingSaved`) and unsaved changes
(`notQuitting`) refuse it; then it is closed through the buffers
implementation (`BuffersApi.buffers?`'s `close`), and with none that is
said (`BuffersApi.noImplementation`). It says nothing when it closes. -/
def closeOrQuit (id : BufferId) (discarding : Bool) : EditorM Unit := do
  let state ← editorState
  if BuffersApi.isLast state id then
    if discarding then
      forceQuit
    else
      closeRequested
    return
  unless discarding do
    let name := ((state.buffer? id).map (·.name)).getD ""
    if (state.buffer? id).any (·.file.any (·.saving.isSome)) then
      message (beingSaved name)
      return
    if let .ok true← id.hasUnsavedChanges then
      message (notQuitting (.unsaved name))
      return
  let some buffers ← BuffersApi.buffers? | message (BuffersApi.noImplementation quitBufferName)
  buffers.close id

/-- The quit-buffer command as it is called: closes the buffer of the window
it was called with, or quits on the last (`closeOrQuit`), discarding
exactly when its first argument is `true`, as `q!` calls it. -/
def quitBufferCommand (call : Call) : EditorM Unit :=
  closeOrQuit call.target.window.buffer
    (match call.arguments with
    | .bool true :: _ => true
    | _ => false)

/-- The name of the job a `wq` on a buffer that is not the last has its
save start once the file is written ("Save and quit", in the module
docs). -/
def closeAfterSaveJob : String :=
  "close-after-save"

/-- What the job `close-after-save` finishes with, given the arguments it
was started with: for the index of a buffer that is still there, the
close-or-quit step of `q` (`closeOrQuit`, not discarding); nothing for a
buffer that is gone or for any other arguments. -/
def closeAfterSave : List Argument → EditorM Unit
  | [.nat index] => do
    let id : BufferId := ⟨index⟩
    if ((← editorState).buffer? id).isSome then
      closeOrQuit id false
  | _ => pure ()

/-- The name the save-and-quit command is registered under. -/
def saveQuitName : String :=
  "save-and-quit"

/-- The save-and-quit command as it is called ("Save and quit", in the
module docs). On a buffer that is not the last (`BuffersApi.isLast`) it
saves the buffer of the window it was called with (`FilesApi.files?`'s
`save`) with the job `close-after-save` as the save's follow-up, which
closes it once the file is written, and does nothing else. On the last it
saves the buffer, and, when that buffer then has a save in flight, asks
the editor to quit, which waits for the save. When the save did not start, the save
command's message stays and the editor is not asked. A quit that is
refused, for another buffer, is said in the echo area (`notQuitting`), and
the save goes on. -/
def saveQuitCommand (call : Call) : EditorM Unit := do
  let id := call.target.window.buffer
  let some files ← FilesApi.files? | message (FilesApi.noImplementation saveQuitName)
  unless BuffersApi.isLast (← editorState) id do
    files.save id false (some { name := closeAfterSaveJob, arguments := [.nat id.index] })
    return
  files.save id false none
  -- The state is read again: the save is in flight only if it started.
  if ((← editorState).buffer? id).any (·.file.any (·.saving.isSome)) then
    if let .error refusal← quit then
      message (notQuitting refusal)

/-- The name the command that reloads the config is registered under. -/
def reloadName : String :=
  "reload-config"

/-- The reload command as it is called: asks for the config to be reloaded
(`reloadConfig`, `lean/Editor/Api.lean`). It says nothing, and reads nothing of
its call. -/
def reloadCommand (_ : Call) : EditorM Unit :=
  reloadConfig

end Editor.Ex
