import Editor.Command
import Editor.Completion
import Editor.Completion.AtPoint
import Editor.Completion.Style
import Editor.Highlight
import Editor.Language
import Editor.Language.Grammar
import Editor.Mode

/-!
# A dispatched command

How the command loop runs a command: `EditorM.dispatched`. It is one
transformation of the command's program that does two things. It guards the
command, so that the user can stop it: the watch port's interrupt flag
(`Editor/Watch.lean`) is asked before each of the command's requests that
reaches the library, and once the flag is up the command makes no further
request. And it answers the command's state requests
(`Editor/State/Request.lean`), from the editor state the loop hands in,
its questions to the registry and config (`Editor/Command/Registry.lean`),
from what the loop is told of them, and its control requests
(`Editor/Command/Control.lean`), by ending its program or putting a
registered program before the rest. What comes back is how the command ended (`Guarded`) and the state it left.

## The guard

The rule has one definition, the last case of `Program.dispatched`: nothing
else guards a program, and every command a host runs goes through it.

- **A command stops at its next request.** One question, whether the flag
  is up, is put before each request of the program that is not a state,
  registry or control request. When the answer is yes the program is finished there: the
  request is not made, and the continuation is not applied.
- **A command cannot catch an interrupt.** Being interrupted is not a reply
  to the command's request and nothing is thrown: the rest of the command is
  dropped, as the job runner drops a cancelled job's
  (`docs/design/concurrency.md`, "Cancellation"). So a `try`/`catch` round a
  request does not go on. What a command made before it stopped is the
  loop's to roll back.
- **A dispatched command is not refused.** How it ended is its value
  (`Guarded`): it finished, it was refused, it was interrupted, it gave up
  ("A command that gives up"), or it broke off ("A command that breaks
  off"). So the loop that runs it goes on to roll back, where it does, and
  to publish whichever it was.
- **A state, registry or control request is not guarded.** Each is pure
  Lean, not a call into the library, and what the guard bounds is the requests that reach the library
  (`docs/design/concurrency.md`, "When it is asked"). It also keeps a move
  in the history whole towards the guard: the last text request of an undo
  drops the inverses it crossed, and the request after it is the state
  request that records the moved tree. A check between the two could stop a
  command with the inverses dropped and the move unrecorded, which no
  rollback could then take back. A check before the drop stops it with
  nothing dropped. The program a control request runs is guarded: its
  requests are the command's own.
- **A command that makes no request is not interruptible**, nor is one that
  makes state requests alone: there is no request to stop it at. That is
  accepted (`docs/design/concurrency.md`, "Runaway code is not a design
  driver").
- **The flag is only asked, never lowered, here.** It comes down when the
  loop takes the interrupt key off the queue (`Loop.take`).
- **What it costs**: one request of the watch port, a call into the
  library, for each request of the command that reaches the library.

## The state requests

- **A state request is answered in place.** The transformation holds the
  editor state, answers each state request of the command with the
  requests' pure handler (`EditorState.handle`) and goes on with the state
  after it. No state request is left in the program it returns, so none
  reaches a runner, and the handler is the same function on the models and
  against the library by construction.
- **So are the registry's questions and the control requests.** A
  question is answered `Loop.Registered.answer`, and a control request
  ends the program or puts a registered program before its rest ("Requests
  that name something registered"). Neither is left in the program it
  returns either.
- **The state comes back however the command ended**: finished, refused,
  interrupted, having given up or having broken off. A rollback needs the undo trees the
  command left (`Editor/Loop.lean`, "Rollback"), so the state a command
  that did not run to its end had reached is handed back with how it
  ended, and the loop decides what to keep of it.
- **Only the command is dispatched.** The transformation is applied to the
  command alone. The loop's own requests round it are neither guarded nor
  answered here, so a flag that is up never stops a rollback or a scene.

## A command that gives up

A command ends itself, with a reason, by one control request
(`ControlRequest.giveUp`, made by `giveUp`, `Editor/Api.lean`): it found that
what it was asked cannot be done, and what it did so far is to be taken
back (`docs/design/concurrency.md`, "Foreground: commands").

- **The program is finished at that request**, with `Guarded.gaveUp` of
  the reason and the state the command had reached. The continuation is
  not applied, as an interrupted command's is not: nothing is thrown, so a
  `try`/`catch` round the call does not go on.
- **It is not a refusal.** The store refused nothing, so the loop says the
  reason alone, with no `refused:` (`Editor/Loop.lean`, "Running an
  invocation"). A command that threw a `TextError` to end itself would be
  said in the store's words for something the store did not refuse.
- **It is not a message and a return.** A command that only said its
  reason would have run to its end: the scheme would keep the state its
  key entered, and what the command did so far would stay.
- **The case recurses nowhere**: it ends the program.

## A command that breaks off

A command also ends itself, with a reason, by a second control request
(`ControlRequest.breakOff`, made by `breakOff`, `Editor/Api.lean`): it found
that what its key stands for cannot be done, and what it did so far is to
stay. Evil's operate command breaks off when its motion failed after it
moved the cursor, as Vim cancels the operator and leaves the cursor where
the motion got to, or failed where it was having handed back a find or a
search to keep, as Vim keeps them (`packages/evil/Evil/Operators.lean`).

- **The program is finished at that request**, with `Guarded.brokeOff` of
  the reason and the state the command had reached, as one that gives up
  is: the continuation is not applied, and nothing is thrown.
- **It is not a give-up.** The loop rolls nothing back: the state the
  command reached is the loop's, as a finished command's is. It is not a
  command that ran to its end either: the loop says the reason, and puts
  the input scheme back in its state at rest, so the key that ran the
  command has entered no state and is no last change
  (`Editor/Loop.lean`, "Running an invocation").

## Requests that name something registered

A request holds plain data, so it names a mode where it means one, and what
the name stands for is the registry's. `Loop.Registered` is what the
transformation is told of the registry. It is rebuilt by the loop's caller
for each step, with the keymaps (`Loop.Keys`), so a reload's modes hold
from the next command.

- **Setting a major mode** (`StateRequest.setMajorMode`) is refused with
  `noSuchWindow` for a view with no window, and then with `noSuchMode` for
  a name no mode is registered under (`Loop.Registered.entering`), each
  with the state as it was and nothing run. Otherwise the mode is set in
  the state, and, when it became the buffer's major mode, the on-enter
  action of each mode of its lineage runs, root first, each once, with the
  view, then each value registered at `Mode.Entered` (`Editor/Mode.lean`),
  in registration order, once, with the buffer's id, before the command
  goes on with its reply (`Loop.Registered.entered`). Setting the major
  mode the buffer already has runs nothing.
- **Setting a buffer's major mode by its id**
  (`StateRequest.setBufferMajorMode`) needs no window: it is refused with
  `noSuchBuffer` for a buffer there is none of, and then with `noSuchMode`,
  each with the state as it was and nothing run. Otherwise it is set as
  above, and the lineage's on-enter actions run once with each view that
  shows the buffer, in the order of the state's windows, and with none for
  a buffer no window shows; then each value at `Mode.Entered` runs once,
  with the buffer's id, whether or not a window shows it. The compilation buffer is given its mode this
  way before it is displayed, so a display rule can match the mode
  (`packages/compile/Compile.lean`).
- **A major mode with a syntax tree is highlighted first.** When the new
  lineage says how its text is parsed and drawn (`Mode.syntaxTreeOf`), the
  loop runs `Highlight.enter` for the buffer's text before the on-enter
  actions: it attaches the text and has it highlighted, and says a refusal
  in the echo area without refusing the command (`Editor/Highlight.lean`).
  When it says nothing and the old major mode's lineage did, the text is
  detached (`Highlight.leave`). When neither says, the syntax tree port is
  asked nothing. It runs inside the command as an on-enter action does, so
  its requests are guarded. The injected languages of its step 7 are
  resolved by the same rule as the buffer's language, by grammar name
  (`Loop.Registered.injectedTreeOf`, below).
- **The buffer's language is the `code` mode's tree.** Both lineages, the
  old and the new, are read with the tree of the buffer's language
  (`Buffer.language`, looked up by name in `Loop.Registered.languages`),
  which a mode that takes the language's (`Mode.syntaxTreeOfLanguage`,
  `Editor/Language.lean`) gives. A buffer with no language, or one no
  entry is registered under, gives none: `code` over it is plain text.
  The language's tree is resolved first against the grammars config
  declares (`Loop.Registered.grammars`) and the answers their registration
  recorded in the state (`EditorState.grammars`), under the config
  generation the loop is told (`Language.Grammar.treeOf`,
  `Editor/Language/Grammar.lean`): a declared grammar with no answer of
  this generation, or one refused that the library does not list, gives
  none, and a registered one fills in the queries read from its directory.
  Each injected language's tree is resolved by the same rule, by grammar
  name, from the first language entry naming the grammar
  (`Loop.Registered.injectedTreeOf`, `Language.Grammar.injectedTreeOf`),
  read from the state before the mode is set, as the language's tree is.
- **Highlighting again** (`StateRequest.rehighlight`, made by the core's
  `register-grammars` job's command) needs no window and runs no on-enter
  action. For each open buffer, in the state's order, whose language's
  tree names one of the request's grammars and whose major mode is
  registered, the loop runs `Highlight.leave` on its text, then
  `Highlight.enter` with the tree its major mode's lineage now says over
  the resolved language's (`Mode.syntaxTreeOf`), when it says one. The
  detach first makes the library open a new session, so a buffer whose
  grammar was just overridden gets the new parser. Then every other open
  buffer whose text is drawn with a tree and whose major mode is
  registered (`Loop.Registered.reinjected`) is injected into again
  (`Highlight.reinject`): its injections and injected languages alone,
  with the injected trees the recorded answers now resolve, so a Markdown
  buffer's fence of a grammar that was awaiting its answer, or that the
  answer replaced, takes the answered queries, while its own parse and
  highlights stay. Buffers drawn plain are asked nothing.
- **An on-enter action runs inside the command.** Its program is put before
  the rest of the command's and goes through this same transformation: its
  state requests are answered from the state the command had reached, its
  other requests are guarded, and what it did is rolled back with the
  command if the command does not run to its end.
- **An on-enter action that is refused refuses the command**, at the
  request that set the mode: the command cannot catch it, since it is no
  reply to that request.
- **Starting a job** (`StateRequest.startJob`, and
  `StateRequest.startJobIfUnfinished`) is refused with `noSuchJob`
  for a name no job is registered under (`Loop.Registered.jobs`), with the
  state as it was. Otherwise the start is kept in the state, with its key
  if it has one, for the loop to hand to its host once the command has run
  to its end, or, for `startJobIfUnfinished`, once it has not
  (`Editor/Loop.lean`, "Jobs from commands"). A cancel
  (`StateRequest.cancelJob`) is the handler's: its key is kept the same
  way, whether or not a job of that key is running.
- **A question to the registry or config** (`RegistryRequest`,
  `Editor/Command/Registry.lean`) is answered `Loop.Registered.answer`, the
  state not read and not changed. What each asker uses its answer for:
  - an ex binding (`ex`, from `Loop.Registered.ex`): the command the name
    runs and what it takes, or `none` for a name nobody bound; the ex
    line's rules are the asking command's (`packages/ex/Ex.lean`), and the ex
    names that are bound (`exNames`), each once, are its prompt's
    candidates;
  - the themes registered (`themeNames`): the command that loads a theme
    asks, for the candidates of its prompt;
  - the commands registered (`commandNames`, from
    `Loop.Registered.commandNames`), each once, in their order: the
    command prompt asks, for its candidates (`packages/execute-command/ExecuteCommand.lean`);
  - the key sequences that reach a command in a view (`keyBindings`, from
    `Loop.Registered.keyBindings`), which the loop fills per step from the
    input scheme, in the scheme's state of that step, not from the
    registry: the binding search and the command prompt ask
    (`packages/binding-search/BindingSearch.lean`, `packages/execute-command/ExecuteCommand.lean`);
  - config's auto-reload setting (`autoReload`): whether auto-reload is in
    effect where no command chose (`Files.autoReloadOn`,
    `packages/files/Files.lean`), a command's choice being the state's;
  - config's search highlight setting (`searchHighlight`): whether the last
    search's matches are drawn where no command chose
    (`packages/evil/Evil/SearchHighlight.lean`), a command's choice being
    the state's;
  - config's `ignorecase` and `smartcase` settings (`searchCase`): how a
    search folds case where no command chose
    (`packages/evil/Evil/SearchOptions.lean`), a command's choice being the
    state's;
  - the workspace settings (`workspaceSettings`, from
    `Loop.Registered.workspaceSettings`: config's workspace roots, the git
    program and config's workspace
    listers; the marker modes are filled by who reads the compile hook,
    `Workspace.markerSettings`, `packages/compile-api/CompileApi/Listing.lean`) and the config generation
    (`generation`): a file's open asks, for its directory's workspace
    (`packages/workspace/Workspace/Attach.lean`), and the version-control commands ask,
    for the git program; the gutter's reconciler is handed the same
    (`Editor/Loop.lean`, `Stepped.published`);
  - config's display rules (`displayRules`), in order: `BufferId.display`
    asks, to decide where a buffer a command made goes
    (`Editor/DisplayRules.lean`, `EditorState.displaying`);
  - config's shell time limit (`shellTimeLimit`), or `none`: `:!` asks, for
    its run's limit (`packages/shell/Shell.lean`); and its syntax refresh delay
    (`syntaxRefreshDelay`): a mode's entry asks, for the interval it hands
    the syntax service (`Editor/Highlight.lean`);
  - config's cap on the kill ring (`killRingMax`), or
    `KillRing.defaultMax`, 120, when config set none: the editor API's
    `pushKill` asks (`Editor/Api.lean`, "The kill ring");
  - a path's language (`languageOf`): the name of the language the loop's
    table chooses (`Language.forPath` over `Loop.Registered.languages`), or
    `none`; a file's open asks, for the language its buffer records
    (`packages/files/Files.lean`);
  - a language's indentation (`indentationOf`): each setting of the first
    entry of that name in the table (config's entries first), else config's
    default (`Loop.Registered.indentation`), else the shipped default
    (`Loop.Registered.indentationOf`); for no language, config's default
    over the shipped one. `Target.indentation` asks, and lays the buffer's
    own setting over the answer (`Editor/Api.lean`);
  - each grammar's tree (`languageTrees`): the grammars of the loop's
    table (`Loop.Registered.languages`, config's entries over the shipped
    ones), then the declared grammars (`Loop.Registered.grammars`), once
    each, each resolved by `Loop.Registered.injectedTreeOf` against the
    answers the state recorded, the one rule a buffer's injected languages
    follow, and left out where it gives none; a rendered Markdown view asks,
    for the queries it parses with and the faces it draws a layer's
    captures in (`Editor/Markdown/View.lean`);
  - whether a job is registered (`hasJob`, from `Loop.Registered.jobs`, as
    a start is checked): `prompt` asks it of a source that answers later;
  - which sources a category has (`categorySources`, filled from
    `Config.Registry.sourcesIn`), none for a category with none: `prompt`
    asks each by name with `askSource`;
  - which at-point sources a buffer's chain has for an occasion
    (`atPointSources`, from `Loop.Registered.atPointNames` and
    `atPoint`), handed the buffer's major and minor modes:
    `completeAtPoint` asks (`Editor/Api.lean`);
  - the name of the base of a child's environment a host installs
    (`environmentBase`, `Config.Registry.baseName`): a command that says the
    layers asks, as the default set's standing fixture
    `tests/headless/environment-sources` does.
  - the command a buffer's own modes fill a role with (`roleCommand`, from
    `Config.Registry.roleCommand`), handed the buffer's major and minor
    modes: `link-follow` asks for `activate` off a link
    (`Editor/Links.lean`).
- **Loading a theme** (`StateRequest.loadTheme`) is refused with
  `noSuchTheme` for a name the loop was not told a theme is registered
  under, with the state as it was. Otherwise the name is kept in the state,
  for the loop to hand to its host once the command has run to its end
  (`Editor/Loop.lean`, "A theme switch from a command").
- **Running a command inside the asking command**
  (`ControlRequest.runCommand`) is answered `false` for a name no command is
  registered under (`Loop.Registered.command`), with nothing run.
  Otherwise the command's program, for the call the request hands it, is
  put before the rest of the asking command's, as an on-enter action's
  is, and the reply is `true` once it has run to its end. A reply cannot
  hold the command itself: a command is a program over the port the reply
  is part of.
  - **It is part of the asking command.** Its state requests are answered
    from the state the asking command had reached, its other requests are
    guarded, and what it did is rolled back with the asking command if
    that does not run to its end.
  - **How it ends is how the asking command ends**, when it does not run
    to its end: refused, it refuses the asking command at the request;
    giving up or breaking off, it ends the asking command's program, as
    the request made by the asking command itself would.
  - **Which command a name stands for is the loop's to say.** The loop
    fills `Loop.Registered.command` from the lookup a key's invocation
    goes through (`Editor/Loop.lean`, "A command run inside another"), so
    a name is one command however it comes to run. It is how evil's dot
    repeat replays a change with the command the change's own keys ran
    (`packages/evil/Evil/Repeat.lean`).
- **Asking a completion source inside the asking command**
  (`ControlRequest.askSource`) is answered `none` for a name no source is
  registered under (`Loop.Registered.sources`), with nothing run.
  Otherwise the source's program, for the query the request hands it, is
  put before the rest of the asking command's, as a command's is for
  `runCommand`, and the reply is the candidates it answered, with the
  source's category and whether it filtered already
  (`Completion.Answer`). It is part of
  the asking command the same way: its state requests are answered from
  the state reached, its other requests are guarded, what it did is rolled
  back with the asking command, and a refusal refuses the asking command
  at the request. A reply cannot hold the source: it is a program over the
  port the reply is part of. `prompt` asks it for a source named
  (`Editor/Api.lean`, "Prompts"), and the registry fills the lookup
  (`Config.Registry.registered`). A source that answers later
  (`Completion.Source.later`) is not run: the reply is its category,
  whether it filtered, no candidates and how it answers, and its job
  answers (`Editor/Completion/Later.lean`).
- **Asking an at-point source inside the asking command**
  (`ControlRequest.askAtPoint`) is answered `none` for a name no at-point
  source is registered under (`Loop.Registered.atPoint`), with nothing
  run. Otherwise the source's program, for the spot the request hands it,
  is put before the rest of the asking command's, as a source's is for
  `askSource`, and the reply is the region it answered.
- **Matching a text with a category's style**
  (`ControlRequest.matchCandidates`) runs the style the loop was told for
  the category (`Loop.Registered.matching`, `Completion.Matching.styleFor`:
  the default for a category with none chosen and for none) over the text
  and the candidates, before the rest of the asking command's program,
  and the reply is its hits. A style is a program over the fuzzy port
  alone, so its requests are guarded as the command's own are, and it
  cannot be refused. The loop fills the styles from the ones it lists
  prompts with (`Loop.Keys.matching`), so a command that resolves a typed
  answer with it resolves it as the prompt listed it.

Putting an action's program, or a command's, before the rest of the command
makes the transformation recurse into a program that is no part of the one
it was given, so it is `partial`, and no theorem is about it. On-enter
actions that set each other's major modes for ever, and commands that run
each other inside themselves for ever, are runaway config code, which
nothing here stops (`docs/design/concurrency.md`, "Runaway code is not a
design driver").

It is a pure transformation of the program, so it runs on the models as it
runs against the library.

## The first edit after a change on disk

After the interrupt flag is asked, and before an insert, a delete, a
transaction or an applied inverse of a text (`TextRequest.edited?`), the
transformation looks the text up among the buffers: when its buffer's file
changed on disk and the user was not told (`EditorState.untold?`,
`Editor/State.lean`, "A buffer's file"), the program ends there, with
`Guarded.superseded`, the edit not made. The loop rolls the command back,
marks the change as told, and says so (`Editor/Loop.lean`, "Files that
changed on disk"), so the next edit lands. An edit script
(`TextId.applyScript`) is not looked at: a reload is never refused by it.
Undo is an edit here too; the loop's own rollback is not dispatched.

## Read-only buffers and excerpt sources

Before the first-edit check, the same requests are looked at for a
read-only buffer over the text that refuses them (`EditorState.readOnlyAt?`,
`Editor/State.lean`, "Buffers"): the program ends there, the edit not made,
as a command that gives up, with `<name> is read-only`
(`EditorState.readOnlyReason`). So the loop rolls the command back and says
`<command>: <name> is read-only` ("A command that gives up"). The command
that owns the buffer writes it inside `BufferId.writing`
(`Editor/Api.lean`), which clears the flag for the edit, as a state request
this transformation answers in place.

- **What is looked at** is what the request reaches (`TextRequest.reach?`):
  the start of each range an insert, a delete or a transaction changes, in
  the text before it (`Change.ranges`). A read-only buffer with no editable
  tail refuses every one of them. One with a tail refuses an edit one of
  whose ranges starts before its boundary, so an insert at the boundary is
  the tail's, and an edit spanning the boundary (a delete across it, a
  backspace at the tail's start, a transaction with one range in the
  generated part) is refused whole, not clamped to the tail.
- **Undo is an edit here too.** An applied inverse is refused at once by a
  buffer read-only whole, so `u` there is refused. Over a buffer with a
  tail it is refused at once when its first revision is at or before the
  one the owner's last write, or the last move of the boundary, left
  (`EditorState.writtenSince?`): the step holds a generated write, and the
  patch alone cannot show that, since a write that only took bytes from
  the generated part's end moved the boundary back to where its inverse
  inserts them, just as the undo of a delete at the tail's start inserts
  at the boundary. Otherwise
  the text's log is asked what changed since the revision before the
  inverse's first (`TextId.changesSince`): the store applies an inverse
  only to a text at its last revision, so that patch is exactly what the
  inverse changes, and the start of each of its edits' new spans is looked
  at as an edit's ranges are. So an undo of tail edits is made, and one
  whose step holds a generated write is refused. A log that does not
  answer, one forgotten for instance, refuses the inverse: nothing shows
  that it stays in the tail. A tail from 0 asks no log.
- **An edit script** (`TextId.applyScript`) is not looked at, so a reload
  is never refused by the rule.

An edit of an excerpt buffer's text (`Editor/State.lean`, "Excerpt
buffers") is its sources' edit, and what may edit a source is the editor's
buffer policy, not the store's. So after those two checks, an insert, a
delete or a transaction of the text of an excerpt buffer
(`EditorState.excerptBufferOver?`) is looked at for the sources it
reaches (`excerptSources`): the store is asked where the start of each
range it changes is (`TextId.locate`, `Change.ranges`), and each source is
mapped to its buffer (`EditorState.bufferOver?`).

- **A source no buffer holds** ends the program as a command that gives
  up, with `<excerpt buffer> reads a text no buffer holds`
  (`EditorState.unheldReason`): neither the rollback nor an undo could
  reach the edit.
- **A read-only source buffer** ends it the same way, with `<source> is
  read-only`, by the same rule at the range's start in the source
  (`Located.offset`), so a source with an editable tail takes an edit in
  its tail.
- **A source buffer whose file changed on disk unbeknown to the user** ends
  it with `Guarded.superseded`, as the first edit of that buffer would.
- Each is decided before the edit is made. A refusal of `locate`, or an
  offset it finds no excerpt for, lets the edit through: the store then
  refuses it itself.
- **An accepted edit is noted** in the excerpt buffer: the source buffers
  it reached are touched (`EditorState.touch`), so the loop makes them one
  step of the excerpt buffer's history at the end of the event.
- An inverse applied to a source is guarded by the source's own buffer, as
  today: `u` in an excerpt buffer over a read-only source gives up as `u`
  in that buffer does.

Pinned by `ModelTest.guardChecks` (the guard, on commands that make no
state request), `ModelTest.dispatchStateChecks`, for the questions to the
registry and where the registry's and the control's arms stand towards the
guard, `ModelTest.dispatchRegistryChecks`,
`ModelTest.modeEnterChecks`, for the first edit after a change on disk,
`FilesTest.stalenessChecks`, for read-only buffers,
`ModelTest.readOnlyChecks`, for an editable tail,
`ModelTest.editableTailChecks` and `ModelTest.editReachChecks`, and for
excerpt sources, `ModelTest.excerptBufferChecks`.
-/

namespace Editor

/-- How a dispatched command ended. -/
inductive Guarded (α : Type) where
  /-- It ran to its end, with `value`. -/
  | finished (value : α)
  /-- It was refused, with `error`. -/
  | refused (error : TextError)
  /-- The interrupt flag was up before one of its requests, which it did not
  make, nor any after. -/
  | interrupted
  /-- It gave up, with `reason`, and made no request after that one. -/
  | gaveUp (reason : String)
  /-- It broke off, with `reason`, and made no request after that one: what
  it did so far is to stay. -/
  | brokeOff (reason : String)
  /-- It was about to edit the text of the buffer `buffer`, whose file at
  `path` changed on disk and the user was not told: the edit was not made,
  nor any request after it. `found` is the file's stamp now, `none` for a
  file that is gone. -/
  | superseded (buffer : BufferId) (path : System.FilePath) (found : Option File.Stamp)
  deriving BEq, Repr

/-- The text a request edits, for the requests the first-edit refusal looks
at: an insert, a delete, a transaction and an applied inverse. An edit
script is not among them, so a reload is never refused by it. -/
def TextRequest.edited? : TextRequest → Option TextId
  | .insert text .. | .delete text .. | .apply text .. | .applyInverse text .. => some text
  | _ => none

/-- What the read-only rule looks at of an edit ("Read-only buffers and
excerpt sources", in the module docs). -/
inductive EditReach where
  /-- The edit changes ranges that start at these offsets, in the text before
  it. -/
  | starts (starts : Array Nat)
  /-- The edit is the inverse of the text's run of revisions from `first`
  on: it changes what changed since the revision before `first`, which only
  the text's log can say. -/
  | inverseOf (first : Nat)
  deriving BEq, Repr

/-- The text an edit request edits and what the read-only rule looks at of
it: the starts of the ranges an insert, a delete and a transaction change
(`Change.ranges`), and the first revision of an applied inverse. An edit
script is not among them, so a reload is never refused by it, and neither
are the reads and the marker requests. -/
def TextRequest.reach? : TextRequest → Option (TextId × EditReach)
  | .insert text offset _ => some (text, .starts #[offset])
  | .delete text start _ => some (text, .starts #[start])
  | .apply text transaction _ =>
    some (text, .starts ((Change.ranges transaction.changes).map (·.1)))
  | .applyInverse text first .. => some (text, .inverseOf first)
  | _ => none

/-- Why an edit through an excerpt buffer is not made ("Read-only buffers
and excerpt sources", in the module docs). -/
inductive ExcerptGuard where
  /-- A source buffer, called `name`, is read-only. -/
  | readOnly (name : String)
  /-- A source is a text no buffer holds. -/
  | unheld
  /-- The file of the source buffer `buffer`, at `path`, changed on disk and
  the user was not told; `found` is its stamp now, `none` for a file that is
  gone. -/
  | untold (buffer : BufferId) (path : System.FilePath) (found : Option File.Stamp)
  deriving BEq, Repr

/-- The source buffers an edit of the excerpt text `text` that changes
`ranges` reaches, each once, or why the edit is not made: for each range,
the store is asked where its start is (`TextId.locate`), and the source
found is mapped to its buffer in `state`. A refusal of the question, or an
offset no excerpt holds, lets the edit through: the store then refuses it
itself. It is not refused. -/
def excerptSources (state : EditorState) (text : TextId) (ranges : Array (Nat × Nat)) :
    TextM (Except ExcerptGuard (Array BufferId)) := do
  let mut sources := #[]
  for (start, _) in ranges do
    let .ok (some found) ← observing (text.locate start) | continue
    let some buffer := state.bufferOver? found.source | return .error .unheld
    if let some (_, name) := state.readOnlyAt? found.source #[found.offset] then
      return .error (.readOnly name)
    if let some (untold, path, stamp) := state.untold? found.source then
      return .error (.untold untold path stamp)
    unless sources.contains buffer do
      sources := sources.push buffer
  return .ok sources

/-- The excerpt buffer an edit request reaches through, its text and the
ranges the edit changes ("Read-only buffers and excerpt sources", in the
module docs): an insert, a delete or a transaction of the text of an
excerpt buffer of `state`. -/
def excerptEdit? (state : EditorState) :
    TextRequest → Option (BufferId × TextId × Array (Nat × Nat))
  | .insert text offset _ => (state.excerptBufferOver? text).map (·, text, #[(offset, offset)])
  | .delete text start stop => (state.excerptBufferOver? text).map (·, text, #[(start, stop)])
  | .apply text transaction _ =>
    (state.excerptBufferOver? text).map (·, text, Change.ranges transaction.changes)
  | _ => none

/-- Whether `reply` says the store accepted `request`, for the requests
`excerptEdit?` looks at. -/
def TextRequest.accepted : (request : TextRequest) → request.Reply → Bool
  | .insert .., reply => ((reply : Except TextError Unit) matches .ok _)
  | .delete .., reply => ((reply : Except TextError Unit) matches .ok _)
  | .apply .., reply => ((reply : Except TextError Nat) matches .ok _)
  | _, _ => false

/-- What the loop is told of the registry and config, for the state
requests that name something registered, the questions to the registry
(`Loop.Registered.answer`) and the control requests that run something
registered. A step is handed one, made from the registry as it
then is. -/
structure Loop.Registered where
  /-- The modes whose on-enter actions run when the mode of this name
  becomes a buffer's major mode: its lineage, root first. `none` for a name
  no mode is registered under. -/
  entering : String → Option (List Mode) := fun _ => none
  /-- Whether a job is registered under this name, for a command to
  start. -/
  jobs : String → Bool := fun _ => false
  /-- The ex binding of an ex name (`Editor/Ex/Line.lean`): the command it
  runs and what it takes. `none` for a name nobody bound. -/
  ex : String → Option Ex.Binding := fun _ => none
  /-- The ex names that are bound, each once. Whoever fills this and `ex`
  fills them from one list of bindings, so that every name here has a
  binding there. -/
  exNames : Array String := #[]
  /-- The names themes are registered under, each once, for the command
  that loads a theme: its candidates, and the names it may load. -/
  themeNames : Array String := #[]
  /-- The names commands are registered under, each once, for the command
  prompt (`packages/execute-command/ExecuteCommand.lean`). Whoever fills this and `command`
  fills them from one registry. -/
  commandNames : Array String := #[]
  /-- The key sequences that reach a command in each view, as the input
  scheme says (`InputScheme.keyBindings`): filled per step by the loop
  (`Loop.run`), in the scheme's state of that step, not from the registry.
  None where no loop runs the command. -/
  keyBindings : ViewId → Array KeyBinding := fun _ => #[]
  /-- The command registered under this name, as one run inside another is
  run: given the call, its program. `none` for a name no command is
  registered under. The loop fills it from the lookup a key's invocation
  goes through (`Loop.dispatch`), in place of what it is handed here. -/
  command : String → Option (Call → EditorM Unit) := fun _ => none
  /-- Whether config's setting turns auto-reload on (`autoReload`,
  `Editor/Setup.lean`): what decides while no command has chosen. -/
  autoReload : Bool := false
  /-- Whether config's setting turns the search highlight on
  (`searchHighlight`, `Editor/Setup.lean`): what decides while no command
  has chosen (`EditorState.searchMatchesShown`). -/
  searchHighlight : Bool := false
  /-- Config's `ignorecase` and `smartcase` settings (`ignoreCase`,
  `smartCase`, `Editor/Setup.lean`): what decides while no command has
  chosen (`EditorState.searchCase`). -/
  searchCase : SearchCase := {}
  /-- The workspace roots config declares (`workspace`, `Editor/Setup.lean`),
  which the finder is handed. -/
  workspaceRoots : Array Workspace.ConfigRoot := #[]
  /-- The workspace listers config declares (`workspaceLister`,
  `projectLister`, `Editor/Setup.lean`), which choose what lists a
  workspace's files (`packages/workspace/Workspace/Lister.lean`). -/
  workspaceListers : Array Workspace.DeclaredLister := #[]
  /-- The git program (`Workspace.Settings.git`): a bare name, looked up on
  the `PATH`, or an absolute path. -/
  git : String := ({} : Workspace.Settings).git
  /-- The config generation: how many configs have been installed. A
  directory's cached workspace is an answer only under the generation it
  was found under (`Editor/Workspace.lean`). -/
  generation : Nat := 0
  /-- Config's display rules (`displayRule`, `Editor/Setup.lean`), in
  order, as the install left them: each rule's target exists under the
  layout config chose. -/
  displayRules : Array DisplayRule := #[]
  /-- How long a `:!` or a filter may run, in milliseconds, as config set it
  (`shellTimeLimit`, `Editor/Setup.lean`); `none` for the shell's
  default. -/
  shellTimeLimit : Option Nat := none
  /-- How long a text goes unchanged after an edit before it is parsed
  whole again, in milliseconds, as config set it (`syntaxRefreshDelay`,
  `Editor/Setup.lean`); `none` for the default. -/
  syntaxRefreshDelay : Option Nat := none
  /-- How many entries the kill ring keeps, as config set it (`killRingMax`,
  `Editor/Setup.lean`); `none` for `KillRing.defaultMax`. -/
  killRingMax : Option Nat := none
  /-- Config's default indentation (`defaultIndentUnit`, `defaultTabWidth`,
  `Editor/Setup.lean`), each setting `none` when config did not set it. -/
  indentation : Language.Indentation.Override := {}
  /-- The language table, in precedence order (`Language.forPath`): config's
  entries, then the compiled ones it did not replace by name. -/
  languages : List Language := []
  /-- The grammars config declares (`defineGrammar`, `Editor/Setup.lean`),
  each owner's over the earlier owners' by name: which languages' trees
  wait for the registration's answers (`Language.Grammar.treeOf`). -/
  grammars : List Language.Grammar := []
  /-- The completion source registered under a name, for a prompt that asks
  for it by name (`ControlRequest.askSource`). `none` for a name no source is
  registered under. -/
  sources : String → Option Completion.Source := fun _ => none
  /-- The names of the completion sources registered in a category, in
  registration order, for a prompt that asks for a category
  (`RegistryRequest.categorySources`). None for a category no source is
  registered in. -/
  categorySources : String → Array String := fun _ => #[]
  /-- The completion styles chosen by category, for a command that matches
  a text as a prompt of a category lists it
  (`ControlRequest.matchCandidates`). The loop fills it from the styles it
  lists prompts with (`Loop.Keys.matching`). -/
  matching : Completion.Matching := Completion.Matching.unregistered
  /-- The at-point source registered under a name
  (`Editor/Completion/AtPoint.lean`), for a command that asks it
  (`ControlRequest.askAtPoint`). `none` for a name none is registered
  under. -/
  atPoint : String → Option Completion.AtPoint := fun _ => none
  /-- The names of a buffer's chain of at-point sources, given its major
  mode and its minor modes in the order they were added
  (`Config.Registry.atPointNames`), for a command that asks
  (`RegistryRequest.atPointSources`). -/
  atPointNames : Option String → Array String → Array String := fun _ _ => #[]
  /-- The codec the store of a name is kept across a restart with, and its
  owner's name (`Config.Registry.codec?`): what the session restore meets a
  kept cell with (`RegistryRequest.storeCodec`). `none` for a store no
  codec is registered for. -/
  codec? : String → Option (String × StoreCodec) := fun _ => none
  /-- Whether the job of a name is reported as stopped by a restart
  (`workJob … (reported := true)`, `Editor/Setup.lean`): what a host hands
  the session's reconciler of the jobs running (`Loop.Keys.running`). -/
  reported : String → Bool := fun _ => false
  /-- The values registered at an extension point, by the name of its type,
  in registration order (`Config.Registry.extensionsAt`), for a command that
  asks (`RegistryRequest.extensions`, `Editor/Extension.lean`). -/
  extensions : Lean.Name → Array Dynamic := fun _ => #[]
  /-- The values config registered at an extension point, by the name of its
  type, in registration order (`Config.Registry.configExtensionsAt`): the
  tail of `extensions`' answer, for a command that asks for config's apart
  (`RegistryRequest.configExtensions`, `Extension.configValues`). -/
  configExtensions : Lean.Name → Array Dynamic := fun _ => #[]
  /-- The name of the base of a child's environment a host installs
  (`Config.Registry.baseName`), for a command that asks
  (`RegistryRequest.environmentBase`). -/
  environmentBase : String := Process.inheritedName
  /-- The command a buffer's own modes fill a role with, given its major mode
  and its minor modes, the one added last first
  (`Config.Registry.roleCommand`), for a command that asks
  (`RegistryRequest.roleCommand`). `none` where no mode fills it. -/
  roleCommand : Option String → Array String → Role → Option String := fun _ _ _ => none

/-- The workspace settings `registered` says: config's workspace roots, the
git program, and config's workspace listers. The marker modes are not the
loop's to say: they are filled from the compile hook by who reads it
(`Workspace.markerSettings`, `packages/compile-api/CompileApi/Listing.lean`). What the workspace settings are asked for answers
(`RegistryRequest.workspaceSettings`), and what the loop hands the
version-control gutter, so that every reader of the git program reads the
one. -/
def Loop.Registered.workspaceSettings (registered : Loop.Registered) : Workspace.Settings :=
  { roots := registered.workspaceRoots, git := registered.git
    listers := registered.workspaceListers }

/-- A program that ends at once, interrupted, with no state: what the
compiler is shown for `Program.dispatched`, which is `partial`. -/
instance {α : Type} : Inhabited (Program editorPort (Guarded α × EditorState)) :=
  ⟨.done (.interrupted, EditorState.none)⟩

/-- The tree of the language called `language`, if `registered` has an
entry of it, resolved against the declared grammars `registered` holds and
the answers `state` recorded, under `registered`'s generation
(`Language.Grammar.treeOf`): `none` for a buffer drawn plain. -/
def Loop.Registered.treeOfLanguage (registered : Loop.Registered) (state : EditorState)
    (language : Option String) : Option Mode.SyntaxTree :=
  (language.bind fun name => registered.languages.find? (·.name == name)).bind fun language =>
    Language.Grammar.treeOf registered.grammars state.grammars registered.generation
      language.syntaxTree

/-- The tree an injected language of each grammar, by name, gets in a
buffer's highlighting (`Highlight.enter`, step 7), by `registered` and the
answers `state` recorded: the tree of the first of `registered`'s language
entries naming the grammar, resolved as `treeOfLanguage` resolves a
buffer's (`Language.Grammar.injectedTreeOf`). -/
def Loop.Registered.injectedTreeOf (registered : Loop.Registered) (state : EditorState) :
    String → Option Mode.SyntaxTree :=
  Language.Grammar.injectedTreeOf registered.grammars state.grammars registered.generation
    registered.languages

/-- The tree of each grammar `registered`'s language entries name, then of
each grammar it declares, once each and in that order, by `injectedTreeOf`;
a grammar whose tree is none is left out. What `RegistryRequest.languageTrees`
is answered. -/
def Loop.Registered.languageTrees (registered : Loop.Registered) (state : EditorState) :
    List Mode.SyntaxTree :=
  let names :=
    (registered.languages.map (·.syntaxTree.grammar) ++ registered.grammars.map (·.name)).foldl
      (fun kept name => if kept.contains name then kept else kept ++ [name]) []
  names.filterMap (registered.injectedTreeOf state)

/-- The indentation of a buffer of `language`, or of no language, with no
setting of its own: the table's first entry of that name over config's
default over the shipped default (`Language.Indentation.resolve`). The loop
answers `indentationOf` with it, and draws a buffer's tabs at its width with
the buffer's own setting over it (`Editor/Loop.lean`). -/
def Loop.Registered.indentationOf (registered : Loop.Registered) (language : Option String) :
    Language.Indentation :=
  let entry := language.bind fun name => registered.languages.find? (·.name == name)
  Language.Indentation.resolve {} ((entry.map (·.override)).getD {}) registered.indentation

/-- The indentation of `buffer`: its own setting (`Buffer.indentation`)
over its language's (`indentationOf`, `Language.Indentation.Override.over`).
Its tab width is what the loop draws its tabs at and asks the display with
(`Loop.views`, `Loop.hitAt`). -/
def Loop.Registered.indentationOfBuffer (registered : Loop.Registered) (buffer : Buffer) :
    Language.Indentation :=
  buffer.indentation.over (registered.indentationOf buffer.language)

/-- The answer to `request`, a question to the registry or config, from what
`registered` says ("Requests that name something registered", in the module
docs), and, for the trees, the grammars' answers `state` recorded. -/
def Loop.Registered.answer (registered : Loop.Registered) (state : EditorState) :
    (request : RegistryRequest) → request.Reply
  | .ex name => registered.ex name
  | .exNames => registered.exNames
  | .themeNames => registered.themeNames
  | .commandNames => registered.commandNames
  | .keyBindings view => registered.keyBindings view
  | .autoReload => registered.autoReload
  | .searchHighlight => registered.searchHighlight
  | .searchCase => registered.searchCase
  | .workspaceSettings => (registered.workspaceSettings, registered.generation)
  | .displayRules => registered.displayRules
  | .shellTimeLimit => registered.shellTimeLimit
  | .syntaxRefreshDelay => registered.syntaxRefreshDelay
  | .killRingMax => registered.killRingMax.getD KillRing.defaultMax
  | .languageOf path => (Language.forPath registered.languages path).map (·.name)
  | .indentationOf language => registered.indentationOf language
  | .languageTrees => some (registered.languageTrees state)
  | .hasJob name => registered.jobs name
  | .categorySources category => registered.categorySources category
  | .atPointSources major minors occasion =>
    (registered.atPointNames major minors).filter fun name =>
      (registered.atPoint name).any (·.asksOn occasion)
  | .storeCodec name => registered.codec? name
  | .extensions key => registered.extensions key
  | .configExtensions key => registered.configExtensions key
  | .environmentBase => registered.environmentBase
  | .roleCommand major minors role => registered.roleCommand major minors role

/-- The tree `buffer`'s text is parsed and drawn with, by `registered` and
the answers `state` recorded: what its major mode's lineage says
(`Mode.syntaxTreeOf`) over its language's tree (`treeOfLanguage`); `none`
for a buffer with no major mode, one `registered` does not hold, or one
drawn plain. The one rule the loop's highlighting follows: entering a major
mode, highlighting again, and a host's readout of it (`Headless.Running.highlights`). -/
def Loop.Registered.treeOfBuffer (registered : Loop.Registered) (state : EditorState)
    (buffer : Buffer) : Option Mode.SyntaxTree :=
  (buffer.major.bind registered.entering).bind fun lineage =>
    Mode.syntaxTreeOf lineage (registered.treeOfLanguage state buffer.language)

/-- The buffers `rehighlight grammars` highlights again, in the state's
order: each open buffer whose language's tree, as `registered` holds it,
names one of `grammars`, and whose major mode is registered, with that
mode's name and lineage, root first. -/
def Loop.Registered.rehighlighted (registered : Loop.Registered) (state : EditorState)
    (grammars : Array String) : List (Buffer × String × List Mode) :=
  state.buffers.toList.filterMap fun slot => do
    let buffer ← slot
    let name ← buffer.language
    let language ← registered.languages.find? (·.name == name)
    if !grammars.contains language.syntaxTree.grammar then
      none
    let major ← buffer.major
    let lineage ← registered.entering major
    return (buffer, major, lineage)

/-- The buffers `rehighlight grammars` injects into again, in the state's
order: each open buffer `rehighlighted` does not pick whose text is drawn
with a tree (`treeOfBuffer`), with its major mode's name and that tree. -/
def Loop.Registered.reinjected (registered : Loop.Registered) (state : EditorState)
    (grammars : Array String) : List (Buffer × String × Mode.SyntaxTree) :=
  let picked := (registered.rehighlighted state grammars).map (·.1.text)
  state.buffers.toList.filterMap fun slot => do
    let buffer ← slot
    if picked.contains buffer.text then
      none
    let major ← buffer.major
    let tree ← registered.treeOfBuffer state buffer
    return (buffer, major, tree)

/-- What `rehighlight grammars` runs ("Highlighting again", in the module
docs): each buffer `rehighlighted` picks detached, then entered as its
major mode's lineage now says over its language's resolved tree; then
each buffer `reinjected` picks injected into again (`Highlight.reinject`). -/
def rehighlighting (registered : Loop.Registered) (state : EditorState) (grammars : Array String) :
    EditorM Unit := do
  for (buffer, major, _) in registered.rehighlighted state grammars do
    Highlight.leave buffer.text
    if let some tree := registered.treeOfBuffer state buffer then
      Highlight.enter major buffer.text tree (registered.injectedTreeOf state)
  for (buffer, major, tree) in registered.reinjected state grammars do
    Highlight.reinject major buffer.text tree (registered.injectedTreeOf state)

/-- What runs when the mode `name`, of `lineage` (root first), has become
the major mode of a buffer over `text` whose old major mode said
`before` of how its text is parsed: the text highlighted with the new
lineage's syntax tree, the buffer's `language`'s for a mode that reads its
language's (`Mode.syntaxTreeOf`), its injected languages' trees by grammar
name from `injected`, or detached when only the old said one, then the
lineage's on-enter actions, root first, once with each of `views`, then
each of `entered`, in order, once with `buffer`, the buffer's id: given
apart from `views`, which may be empty. -/
def enteringMode (name : String) (buffer : BufferId) (text : TextId) (lineage : List Mode)
    (language : Option Mode.SyntaxTree) (injected : String → Option Mode.SyntaxTree)
    (before : Option Mode.SyntaxTree) (views : List ViewId) (entered : Array Mode.Entered) :
    EditorM Unit := do
  match Mode.syntaxTreeOf lineage language, before with
  | some syntaxTree, _ =>
    Highlight.enter name text syntaxTree injected
  | none, some _ =>
    Highlight.leave text
  | none, none =>
    pure ()
  for view in views do
    lineage.forM (·.onEnter view)
  for value in entered do
    value.run buffer

/-- The values registered at `Mode.Entered`, in registration order: what
runs after the on-enter actions each time a mode becomes a buffer's major
mode. -/
def Loop.Registered.entered (registered : Loop.Registered) : Array Mode.Entered :=
  (registered.extensions (TypeName.typeName Mode.Entered)).filterMap (·.get? Mode.Entered)

/-- `program`, a command's, with its state requests answered from `state`,
each from the state the one before left, its questions to the registry and
config answered from `registered` (`Loop.Registered.answer`), and the
interrupt flag asked before each of its other requests but its control
requests: how the command ended, and the state it left, or had reached when
it was refused or when the flag was found up, with that request and
everything after it not made. A control request to give up ends the program
there, with its reason and the state it had reached ("A command that gives
up", in the module docs), and so does one to break off ("A command that
breaks off").

A request to set a major mode, of a view's buffer or of a buffer by its id,
is answered with what `registered` says of the mode ("Requests that name
something registered", in the module docs):
the on-enter actions it runs, then the values at `Mode.Entered`, are put
before the rest of the program. A
request to start a job or to load a theme is answered with what
`registered` says of the name. For a control request to run a command, the
command `registered` has of the name is put before the rest of the program,
and for one to ask a completion source, an at-point source or a category's
style, that program. -/
partial def Program.dispatched {α : Type} (registered : Loop.Registered) :
    EditorState →
      Program editorPort (Except TextError α) → Program editorPort (Guarded α × EditorState)
  | state, .done (.ok value) => .done (.finished value, state)
  | state, .done (.error error) => .done (.refused error, state)
  | state, .step (.state (.setMajorMode view name)) next =>
    match state.target? view, registered.entering name with
    | none, _ => dispatched registered state (next (.error (.noSuchWindow view)))
    | some _, none => dispatched registered state (next (.error (.noSuchMode name)))
    | some target, some lineage =>
      let language := registered.treeOfLanguage state target.buffer.language
      let injected := registered.injectedTreeOf state
      let before := registered.treeOfBuffer state target.buffer
      match state.handle (.setMajorMode view name) with
      | (.ok true, state) =>
        dispatched registered state do
          match
            ←
              (enteringMode name target.window.buffer target.buffer.text lineage language injected
                    before [view] registered.entered).run with
          | .ok () =>
            next (.ok true)
          | .error error =>
            pure (.error error)
      | (reply, state) => dispatched registered state (next reply)
  | state, .step (.state (.setBufferMajorMode id name)) next =>
    match state.buffer? id, registered.entering name with
    | none, _ => dispatched registered state (next (.error (.noSuchBuffer id)))
    | some _, none => dispatched registered state (next (.error (.noSuchMode name)))
    | some buffer, some lineage =>
      let language := registered.treeOfLanguage state buffer.language
      let injected := registered.injectedTreeOf state
      let before := registered.treeOfBuffer state buffer
      let views := (state.windows.filter (·.buffer == id)).toList.map (·.id)
      match state.handle (.setBufferMajorMode id name) with
      | (.ok true, state) =>
        dispatched registered state do
          match
            ←
              (enteringMode name id buffer.text lineage language injected before views
                    registered.entered).run with
          | .ok () =>
            next (.ok true)
          | .error error =>
            pure (.error error)
      | (reply, state) => dispatched registered state (next reply)
  | state, .step (.state (.rehighlight grammars)) next =>
    let (reply, state) := state.handle (.rehighlight grammars)
    dispatched registered state do
      match ← (rehighlighting registered state grammars).run with
      | .ok () =>
        next reply
      | .error error =>
        pure (.error error)
  | state, .step (.state (.startJob name arguments key)) next =>
    if registered.jobs name then
      let (reply, state) := state.handle (.startJob name arguments key)
      dispatched registered state (next reply)
    else dispatched registered state (next (.error (.noSuchJob name)))
  | state, .step (.state (.startJobIfUnfinished name arguments)) next =>
    if registered.jobs name then
      let (reply, state) := state.handle (.startJobIfUnfinished name arguments)
      dispatched registered state (next reply)
    else dispatched registered state (next (.error (.noSuchJob name)))
  | state, .step (.state (.loadTheme name)) next =>
    if registered.themeNames.contains name then
      let (reply, state) := state.handle (.loadTheme name)
      dispatched registered state (next reply)
    else dispatched registered state (next (.error (.noSuchTheme name)))
  | state, .step (.registry request) next =>
    dispatched registered state (next (registered.answer state request))
  | state, .step (.control request) next =>
    -- Exhaustive, so that a new control request cannot fall through to the
    -- guard.
    match request, next with
    | .runCommand name call, next =>
      match registered.command name with
      | none => dispatched registered state (next false)
      | some command =>
        dispatched registered state do
          match ← (command call).run with
          | .ok () =>
            next true
          | .error error =>
            pure (.error error)
    | .askSource name query, next =>
      match registered.sources name with
      | none => dispatched registered state (next none)
      | some { category, filtered, later := some later, .. } =>
        -- A source that answers later is not run: its job answers.
        dispatched registered state
          (next (some { category, filtered, candidates := #[], later := some later }))
      | some source =>
        dispatched registered state do
          match ← (source.candidates query).run with
          | .ok candidates =>
            next (some { category := source.category, filtered := source.filtered, candidates })
          | .error error =>
            pure (.error error)
    | .askAtPoint name spot, next =>
      match registered.atPoint name with
      | none => dispatched registered state (next none)
      | some atPoint =>
        dispatched registered state do
          match ← (atPoint.ask spot).run with
          | .ok region =>
            next region
          | .error error =>
            pure (.error error)
    | .matchCandidates category text candidates, next =>
      dispatched registered state do
        next (← ((registered.matching.styleFor category).hits text candidates).embedFuzzy)
    | .giveUp reason, _ => .done (.gaveUp reason, state)
    | .breakOff reason, _ => .done (.brokeOff reason, state)
  | state, .step (.state request) next =>
    let (reply, state) := state.handle request
    dispatched registered state (next reply)
  | state, .step request next =>
    .step (.watch .interrupted) fun (raised : Bool) =>
      if raised then .done (.interrupted, state)
      else
        -- What follows once the read-only rule lets the request through.
        let rest : Unit → Program editorPort (Guarded α × EditorState) := fun () =>
          -- The first edit of a buffer whose file changed on disk, which the
          -- user was not told of, is not made ("The first edit after a change
          -- on disk", in the module docs).
          let untold :=
            match request with
            | .text text => text.edited?.bind state.untold?
            | _ => none
          match untold with
          | some (buffer, path, found) => .done (.superseded buffer path found, state)
          | none =>
            match request, next with
            | .text text, next =>
              -- An edit through an excerpt buffer is looked at for the
              -- sources it reaches ("Read-only buffers and excerpt sources",
              -- in the module docs).
              match excerptEdit? state text with
              | none => .step (.text text) fun reply => dispatched registered state (next reply)
              | some (excerpt, edited, ranges) =>
                Program.bind (excerptSources state edited ranges).run.embedText fun guarded =>
                  match guarded with
                  | .ok (.ok sources) =>
                    .step (.text text) fun reply =>
                      let state :=
                        if TextRequest.accepted text reply then state.touch excerpt sources
                        else state
                      dispatched registered state (next reply)
                  | .ok (.error (.readOnly name)) =>
                    .done (.gaveUp (EditorState.readOnlyReason name), state)
                  | .ok (.error .unheld) =>
                    .done
                      (.gaveUp
                          (EditorState.unheldReason
                            (((state.buffer? excerpt).map (·.name)).getD "")),
                        state)
                  | .ok (.error (.untold buffer path found)) =>
                    .done (.superseded buffer path found, state)
                  -- `excerptSources` observes every refusal of its own.
                  | .error error => .done (.refused error, state)
            | request, next => .step request fun reply => dispatched registered state (next reply)
        let readOnly (name : String) : Program editorPort (Guarded α × EditorState) :=
          .done (.gaveUp (EditorState.readOnlyReason name), state)
        -- An edit of a read-only buffer is not made ("Read-only buffers and
        -- excerpt sources", in the module docs), and is looked at first.
        match request with
        | .text text =>
          match text.reach? with
          | some (edited, .starts starts) =>
            match state.readOnlyAt? edited starts with
            | some (_, name) => readOnly name
            | none => rest ()
          | some (edited, .inverseOf first) =>
            -- A buffer read-only whole refuses every inverse, and so does a
            -- buffer with a tail whose owner wrote it at the step's first
            -- revision or later; with no read-only buffer, or a tail from
            -- 0, nothing else is refused; and a tail from further on asks
            -- the log what the inverse changes.
            match state.readOnlyAt? edited #[], state.writtenSince? edited first,
              state.readOnlyAt? edited #[0] with
            | some (_, name), _, _ => readOnly name
            | none, some (_, name), _ => readOnly name
            | none, none, none => rest ()
            | none, none, some (_, name) =>
              Program.bind (edited.changesSince (first - 1)).run.embedText fun answered =>
                match answered with
                | .ok patch =>
                  match state.readOnlyAt? edited (patch.edits.map (·.new.start)) with
                  | some (_, name) => readOnly name
                  | none => rest ()
                -- A log that does not answer cannot show that the inverse
                -- stays in the tail.
                | .error _ => readOnly name
          | none => rest ()
        | _ => rest ()

/-- `command` as the loop runs it from the editor state `state`: its state
requests answered in place, and stopped at its next other request once the
interrupt flag is up. It is not itself refused: how the command ended is
its value, with the editor state it left, or had reached when it was
refused or interrupted, gave up or broke off. -/
def EditorM.dispatched {α : Type} (command : EditorM α) (registered : Loop.Registered)
    (state : EditorState) : EditorM (Guarded α × EditorState) :=
  ExceptT.lift (command.run.dispatched registered state)

end Editor
