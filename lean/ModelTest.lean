import Editor.Api.Cases
import Editor.Clipboard.Contract
import Editor.Display
import Editor.Display.Contract
import Editor.File.Cases
import Editor.Fuzzy.Contract
import Editor.Job.Contract
import Editor.SyntaxTree.Contract
import Editor.Text.Contract
import Editor.UndoTree.Cases
import Editor.Watch.Contract
import ModelTest.Check
import ModelTest.Editor.Api
import ModelTest.Editor.Api.Cases
import ModelTest.Editor.Appearance
import ModelTest.Editor.BeforeScene
import ModelTest.Editor.Bound
import ModelTest.Editor.Clipboard.Contract
import ModelTest.Editor.Clipboard.Model
import ModelTest.Editor.Columns
import ModelTest.Editor.Command
import ModelTest.Editor.Command.Append
import ModelTest.Editor.Command.Call
import ModelTest.Editor.Command.Control
import ModelTest.Editor.Command.Dispatch
import ModelTest.Editor.Command.Registry
import ModelTest.Editor.Completion.AtPointContract
import ModelTest.Editor.Completion.Candidate
import ModelTest.Editor.Completion.Contract
import ModelTest.Editor.Completion.Display
import ModelTest.Editor.Completion.DisplayContract
import ModelTest.Editor.Completion.Filtering
import ModelTest.Editor.Completion.Keys
import ModelTest.Editor.Completion.Later
import ModelTest.Editor.Completion.Style
import ModelTest.Editor.Completion.StyleContract
import ModelTest.Editor.Config.Elaborator.Model
import ModelTest.Editor.Config.LakePackage
import ModelTest.Editor.Config.Lakefile
import ModelTest.Editor.Config.Packages
import ModelTest.Editor.Config.Registry
import ModelTest.Editor.Config.Reload
import ModelTest.Editor.Config.Session
import ModelTest.Editor.Config.Stores
import ModelTest.Editor.Display.Contract
import ModelTest.Editor.Display.Model
import ModelTest.Editor.DisplayRules
import ModelTest.Editor.Evaluation.Contract
import ModelTest.Editor.Evaluation.Model
import ModelTest.Editor.Event
import ModelTest.Editor.Ex.Line
import ModelTest.Editor.ExcerptView
import ModelTest.Editor.Executable
import ModelTest.Editor.Executable.Refusal
import ModelTest.Editor.Extension
import ModelTest.Editor.Face
import ModelTest.Editor.Face.Vocabulary
import ModelTest.Editor.File
import ModelTest.Editor.File.Cases
import ModelTest.Editor.File.Model
import ModelTest.Editor.FileJobs
import ModelTest.Editor.FileWatch.Model
import ModelTest.Editor.Floating
import ModelTest.Editor.Fold
import ModelTest.Editor.Folds
import ModelTest.Editor.Fuzzy.Contract
import ModelTest.Editor.Fuzzy.Model
import ModelTest.Editor.Grep.Model
import ModelTest.Editor.Gutter
import ModelTest.Editor.Gutter.Track
import ModelTest.Editor.Headless.CommandLine
import ModelTest.Editor.Headless.Journal.Contract
import ModelTest.Editor.Headless.Queue
import ModelTest.Editor.Headless.Wait
import ModelTest.Editor.Highlight
import ModelTest.Editor.History
import ModelTest.Editor.Indent
import ModelTest.Editor.InputMethod
import ModelTest.Editor.InputMethod.Composing
import ModelTest.Editor.InputScheme
import ModelTest.Editor.InputScheme.Contract
import ModelTest.Editor.Invocation
import ModelTest.Editor.Job.Activity
import ModelTest.Editor.Job.Contract
import ModelTest.Editor.Job.Fake
import ModelTest.Editor.Job.FlushContract
import ModelTest.Editor.Job.HandleContract
import ModelTest.Editor.Job.Jobs
import ModelTest.Editor.Job.Model
import ModelTest.Editor.Job.Pool
import ModelTest.Editor.Job.Protocol
import ModelTest.Editor.Job.ProtocolContract
import ModelTest.Editor.Job.PumpContract
import ModelTest.Editor.Job.Runner
import ModelTest.Editor.Job.SchedulerContract
import ModelTest.Editor.Job.Table
import ModelTest.Editor.Json
import ModelTest.Editor.JumpList
import ModelTest.Editor.Jumps
import ModelTest.Editor.Jumps.Go
import ModelTest.Editor.Key.Notation
import ModelTest.Editor.KeyCapture
import ModelTest.Editor.Keymap
import ModelTest.Editor.KillRing
import ModelTest.Editor.Language
import ModelTest.Editor.Language.Grammar
import ModelTest.Editor.Language.Grammar.Answer
import ModelTest.Editor.Language.Grammar.Register
import ModelTest.Editor.Language.IndentUnit
import ModelTest.Editor.Layer
import ModelTest.Editor.Layout
import ModelTest.Editor.Link
import ModelTest.Editor.Links
import ModelTest.Editor.Loop
import ModelTest.Editor.Loop.Driver
import ModelTest.Editor.Markdown.Cases
import ModelTest.Editor.Markdown.Doc
import ModelTest.Editor.Markdown.Fenced
import ModelTest.Editor.Markdown.Parse
import ModelTest.Editor.Markdown.Target
import ModelTest.Editor.Markdown.View
import ModelTest.Editor.Marks
import ModelTest.Editor.Marks.Follow
import ModelTest.Editor.Menu
import ModelTest.Editor.Mode
import ModelTest.Editor.ModeLine
import ModelTest.Editor.ModuleLookup
import ModelTest.Editor.PackageLibrary
import ModelTest.Editor.PackageSet.Build
import ModelTest.Editor.PackageSet.Edit
import ModelTest.Editor.PackageSet.Fetch
import ModelTest.Editor.PackageSet.Fingerprint
import ModelTest.Editor.PackageSet.Running
import ModelTest.Editor.Process.Environment
import ModelTest.Editor.Process.Model
import ModelTest.Editor.Program
import ModelTest.Editor.Quit
import ModelTest.Editor.RealHost
import ModelTest.Editor.Reconciler
import ModelTest.Editor.Restart.Handover
import ModelTest.Editor.Restart.Launch
import ModelTest.Editor.Restore
import ModelTest.Editor.Restore.Document
import ModelTest.Editor.Restore.Frame
import ModelTest.Editor.Restore.Indexed
import ModelTest.Editor.Restore.Journal
import ModelTest.Editor.Restore.Restart
import ModelTest.Editor.Restore.Run
import ModelTest.Editor.Restore.Value
import ModelTest.Editor.Restore.Workspaces
import ModelTest.Editor.RichText
import ModelTest.Editor.Scene
import ModelTest.Editor.Scroll
import ModelTest.Editor.SearchRoot
import ModelTest.Editor.Setup
import ModelTest.Editor.State
import ModelTest.Editor.State.Request
import ModelTest.Editor.Store
import ModelTest.Editor.Store.Codec
import ModelTest.Editor.SyntaxTree.Contract
import ModelTest.Editor.SyntaxTree.DeliveryContract
import ModelTest.Editor.SyntaxTree.Fake
import ModelTest.Editor.SyntaxTree.Model
import ModelTest.Editor.SyntaxTree.Registration.Model
import ModelTest.Editor.TabBar
import ModelTest.Editor.Test.Fixture.CommandLine
import ModelTest.Editor.Test.Fixture.Discover
import ModelTest.Editor.Test.Fixture.Setup
import ModelTest.Editor.Test.Fixture.Support
import ModelTest.Editor.Test.Jobs
import ModelTest.Editor.Text
import ModelTest.Editor.Text.Columns
import ModelTest.Editor.Text.Contract
import ModelTest.Editor.Text.Model
import ModelTest.Editor.Text.Word
import ModelTest.Editor.TypedPath
import ModelTest.Editor.UndoTree
import ModelTest.Editor.Version
import ModelTest.Editor.Vocabulary
import ModelTest.Editor.Watch.Contract
import ModelTest.Editor.Watch.Model
import ModelTest.Editor.Window
import ModelTest.Editor.WindowCheck
import ModelTest.Editor.Workspace
import ModelTest.EnvironmentApi
import ModelTest.FilesApi
import ModelTest.Lint.RealHost
import ModelTest.Lint.RealHost.Contract
import ModelTest.Lint.RealHost.Declaration
import ModelTest.Lint.RealHost.Edge
import ModelTest.Lint.RealHost.Launder
import ModelTest.Lint.Wait.Unwired.Real
import ModelTest.Lint.Wait.Unwired.Real.Deeper
import ModelTest.Lint.Wait.Wired.Real
import ModelTest.Lint.Wiring

/-!
# The model tests

`lake test` builds and runs this executable (`mise run lean-test`). It links
no C glue and no Rust archive: everything here runs in Lean alone, against
hand-written fakes and the pure models of the editor's ports. With no
arguments it runs every check in `checks`, names the ones that failed, and
exits non-zero if any did.

The checks themselves live in test modules that mirror the module they
test: the checks of `Editor/State.lean` are in `ModelTest/Editor/State.lean`
(`ModelTest.Editor.State`), and a run of a port's contract against its model
is in the test module of that contract, such as `displayFailures` in
`ModelTest/Editor/Display/Contract.lean`. A test module keeps the helpers
only its checks use. Helpers and fakes that several test modules use are in
small support modules, each of one kind of fixture: under
`ModelTest/Support/`, and, for the ones a package's tests are also written
on, under `Editor/Test/` (the core's test kit, in the namespace
`Editor.Test`, which the core publishes as a test double;
`docs/design/packages.md`, "What a package may import").
`ModelTest.Check` holds the `Check` type and `failures`. Each module
imports the editor's modules and the model test modules it uses, and no
others. Every check list is in the namespace `ModelTest`, so a list is
`ModelTest.<name>Checks` whichever module holds it. This module keeps only
`checks`, which runs them in order, and `main`.

The checks of the program type run programs over a small port of their own
(`Ask`) against a fake that records the requests it receives.

The text port's contract (`Editor/Text/Contract.lean`) is run against its pure
model here. `contract-test` runs the same list against the real binding.

The display interface's contract (`Editor/Display/Contract.lean`) is run
against its model here, in cells of two sizes (`displayFailures`). The real
binding's run of it is the display pipeline's. `sceneChecks` and
`displayChecks` are what only the model shows: the scenes published to it,
and its exact layout rule. `faceChecks` are the checks of faces as data and
of the built-in theme (`Editor/Face.lean`), the markup faces' families and
looks among them: the prose face names the prose family alone, and the code
faces and the agent conversation's tool-output face the monospace family,
so code or tool output over prose over default is monospace.

The policy by which a view follows its cursor (`Editor/Scroll.lean`) is
programs over the display port, and is checked on the display model alone
(`scrollChecks`), with a view's scroll anchor and its cursor as offsets:
which anchors are kept, how far one moves, the margin, what the policy
costs in requests, the anchors a scroll by rows and a scroll to the
cursor's row place, and where a scroll pulls the cursor (`Scroll.pull`) so
that the follow keeps the anchor. Each row a check names is one the model answered, so no
check says where a text wraps.

A command is tested the same way: as a property, a command that returns
whether it held, run against the model (`commandProperties`). The `editor`
executable runs the same command source against the real binding.

A command is a program over the editor's composite port
(`Editor/Command.lean`), run here against the text model, the display model
and the watch model side by side (`EditorModel`). `commandPortChecks` pin
what that runner does with each sub-port's requests: a text program lifted
into a command does what it does alone, the display answers from the text
model's snapshots, a display refusal is the text port's of the same name,
and a watch request goes to the watch model. `registryRequestChecks` and
`controlRequestChecks` pin what a runner answers a question to the
registry and a control request where no loop runs the command
(`Editor/Command/Registry.lean`, `Editor/Command/Control.lean`), and
`dispatchRegistryChecks` the loop's answers to the questions and that
neither sub-port is guarded.

The watch port's contract (`Editor/Watch/Contract.lean`: the interrupt flag
and a clock) is run against its model here (`watchFailures`), and
`contract-test` runs the same list against the real binding. `watchChecks`
are what only the model shows: an interrupt key that arrives at a request a
test names, and a clock that moves with a command's requests. `guardChecks`
run commands on those models as the loop runs one
(`Editor/Command/Dispatch.lean`, "The guard"): a command stops at its next
request once the flag is up, and cannot catch it. `editReachChecks` pin
what the read-only rule looks at of an edit request, pure
(`TextRequest.reach?`): the starts of the ranges an insert, a delete and a
transaction change, the revision an applied inverse goes back from, and
nothing for an edit script, a read or a marker request.

The clipboard interface's contract (`Editor/Clipboard/Contract.lean`) is
run against its model here (`clipboardFailures`). `clipboardChecks` are
what only the model shows: a clipboard that is not available refuses and
keeps what it held, and one that holds nothing answers no text. They also
show the contract biting: a clipboard written here that drops every write
is reported.

The fuzzy matching interface's contract (`Editor/Fuzzy/Contract.lean`) is
run against its model here (`fuzzyFailures`), and `contract-test` runs the
same list against the real binding. `fuzzyChecks` are what only the model
shows: its rule of what matches, and that after the candidates that are
the pattern its order is the candidates'; and of a located pattern, its
order among spans of the fewest errors (nearest, earliest, longest) and
that it answers no span that cuts a character. They also show the contract
biting on each of the three things it asks: a matcher written here that
ignores case, one that does not put an exact match first, and locators
that answer nothing or a span with more errors than the fewest.

The completion style interface (`Editor/Completion/Style.lean`) is checked
over the fuzzy model (`styleChecks`): the core's own style, `ranked`,
answers the model's order with no ranges, the model keeps what its
predicate says, and a category picks its style. Its contract
(`Editor/Completion/StyleContract.lean`) is run against the core's own
style and the model (`styleContractChecks`), and seen to bite on a style
that answers an index twice and on one with a range past its candidate's
end; `contract-test` runs it against the core's own style over the real
binding. The styles that ship are the default package `completion`'s
(`packages/completion/`), whose own tests hold them
(`CompletionTest.shippedStyleChecks`).

The completion display interface (`Editor/Completion/Display.lean`) is
checked pure (`completionDisplayChecks`): a sheet's text, whether a listing
is grouped, the model, the core's own display, a category's display
chosen, a session at point's display (`atPointFor`) and a sheet's align-to
stops (`alignStops`). Its contract (`Editor/Completion/DisplayContract.lean`)
is run against the model, `Display.plain`, and the core's own display
(`displayContractChecks`), and seen to bite on a display with a decoration
past its row's end and on one whose aligned offset is not a character
boundary of its row. The displays that ship, `minibuffer` and `corfu`, are
the `completion` package's too (`CompletionTest.minibufferDisplayChecks`,
`CompletionTest.corfuDisplayChecks`).

The layouts (`Editor/Layout.lean`) are pure functions, checked by
enumeration (`layoutChecks`): master-and-stack's rectangles tile the area
for one to eight windows at every sample size, share, side and count of
main's, with its geometry pinned; monocle gives the whole area to the
selected window; and the manual split layout's tiles the area for every
tree its operations reach, with its geometry and its operations (insert,
remove and its inheritor, balance, resize, fit) pinned; and an edge
layout's strip is pinned at 25 percent, reserves nothing with no window
docked, tiles the area under compositions of up to two edges round each
layout, and passes the list's operations through to the layout inside
it. The carve (`Layout.carve`) is pinned by examples and, over the same
layouts, by its rule: the carved tiles and the dividers tile the area, and
a tile along the area's edge keeps that edge.

The placement of a float (`Editor/Floating.lean`) is checked by
`floatChecks`: beside a position, as a property over the sample areas,
the rectangles master-and-stack gives one to three windows in each, spots
at the left, middle and last pixel and at the top, middle and last row of
each, rows of 1, 16 and the window's height, and every share of a sweep on
each axis, that the float is inside the area, against the row and clear of
it, at the position or shifted left just enough, the share wide, and the
share tall below when it fits there and above when it fits there; and by
examples of each case, centred, and a share resized; and docked at the
bottom, as a property over the sample areas, row counts and row heights,
that it spans the area's width with its last row on the area's last row,
its rows and status row tall, clamped to the area, and placed so whatever
the laid windows, its share and its spot. Beside a position again, over the
same areas, windows and spots, two sets of row heights, and sizes of every
share and of row counts and widths up to past the area's, that the float is
inside the area; and, for a size of its content, that it is its rows of
text tall with no status row, below the row when that fits and else above
it, else on the side with more room clamped to that room, and as wide as
asked or as the area, with an example. Beside another float
(`Floating.besideFloat`), over the same areas, anchor floats at each of
their corners, in their middle, across their width, the whole area, an
empty one and one past their right and bottom edges, the two sets of row
heights, and the same shares and contents: that the float is inside the
area; that, for an anchor inside the area, it shares no pixel with the
anchor whenever its size fits on a side; and that it goes right of the
anchor when it fits there, else left, else below or above, whichever has
more room, below on a tie, clamped to that room, with examples of each.

The syntax tree interface's contract (`Editor/SyntaxTree/Contract.lean`)
is run against its model here (`syntaxTreeFailures`), with each property's
texts as the snapshots `0`, `1` and so on, and `contract-test` runs the
same list against the real binding. `syntaxTreeChecks` are what only the
model shows: the JSON tree of a small text node by node, the root of a text
of blanks, the `ERROR` answer outside the subset, what the query subset
refuses as unsupported, the contract biting on a model written here
that answers a range with the whole text's captures, and a model whose
trees a test says are not delivered refusing questions of captures with
`notParsed`, and a model given a registry listing its registered grammars
alone, attaching and compiling for them and shipping no query of any kind
for them, another name refused as unknown.
`grammarRegistryChecks` pin the grammar registry's model
(`Editor/SyntaxTree/Registration/Model.lean`): given a table, a
registration, the override of the compiled-in `json`, the default policy,
and each refusal leaving the registry unchanged; given none, the
unsupported refusal; and the name rule.

A prompt's history as plain data (`Editor/History.lean`) is checked pure
(`historyChecks`), on Table H of the vim-search roadmap's phase 5: an add
drops an empty line, moves a line typed again to the newest place, keeps a
line typed after the other separator, or with none, apart and keeps the
newest 200; a recall goes older and newer with the prefix or without,
stays where nothing older matches, puts the typed text back past the
newest, takes the prefix again after an edit, turns the separators of a
line typed after the other one, and escapes the prompt's separator in a
line added with none, as `*` and `#` add theirs.

A window's jump list as plain data (`Editor/JumpList.lean`) is checked
pure, over line numbers (`jumpListChecks`): a record appends and drops the
oldest past the limit, a filter-map changes and drops entries and carries
the index, a clean-up keeps the latest entry of a line and carries the
index, a step's plan records first from one past the end and
fails off either end, and `:help jumplist`'s worked example step by step.

The kill ring as plain data (`Editor/KillRing.lean`) is checked pure
(`killRingChecks`): the default cap is Emacs's 120; a push past the cap
keeps the newest, newest first; an extension joins text at the newest
entry's end or start, keeps its line-wise flag and the ring's length, and
starts an empty ring with the empty label; an entry keeps the label its
pusher gave it through an extension; and yanking reads the newest after a push or an
extension, rotation moves it older and wraps either way, and an empty
ring rotates to itself.

The rules of marks across line deletions and undo (`Editor/Marks.lean`)
are checked pure (`markRuleChecks`): a place's marker is an anchor with
the bias `after`; a deletion of a whole line with its
line break removes it and one of part of it does not, the row an edit
starts at the start of only when the edit stops at a row's start, the last
row only with the line break before it; a node made keeps the marks at the
boundary, an undo and a redo across it put back what it kept and swap in
the marks before the move, and a move across more than one edge or to
another tree puts back nothing. The loop's following of the editor
state's marks (`Editor/Marks/Follow.lean`) is checked on the text model
(`markFollowChecks`): a mark whose line an edit removed is erased, and one
a command decided about is not; the marker a mark put back replaced is
given up; an excerpt buffer's marks are not followed; a buffer whose text
refuses is left as it was, the others followed and the refusal handed
back; `BufferId.followMarks` erases, leaves an excerpt buffer alone and is
refused by a text that refuses; and, through the loop, on the test scheme
with the kit's editing keys and a command of the checks' that sets the
mark, a mark's marker is given up once the mark is erased by a delete of a
selection across its line or of its whole line, or put back by an undo,
and a mark set on an excerpt buffer is kept by a delete across its line.

The editor state (`Editor/State.lean`) is checked on the text model
(`stateChecks`): the initial state, that the rectangles of its views are
the layout's above the minibuffer's strip, and the layout operations, each refused with the state as it
was when it would break an invariant. The places of jump lists and marks
(`placeChecks`, part of `stateChecks`): the defaults, each set and read and
refused, a split's copy of the jumps, a removed buffer's places dropped,
what a buffer keeps beside its marks set, the place markers listed
once, and those a state after no longer holds
given up (`givenUpPlaces`). The invariants themselves are checked
to refuse: states built in code that each break one (`spoilings`) are not
well formed, so `EditorState.wellFormed` is seen to answer false for every
one of its clauses. The operations the window commands are made of
(`windowOperationChecks`, part of `stateChecks`) are checked there too: a
split's placement, a removal's inheritor, zoom, the last window focused,
each change of `EditorState.arrange`, focus by direction against a property
over sample states of the three layouts, with and without docked windows,
and focus in list order; and a docked window focused, closed, split,
promoted, moved between an edge and the tiles, a layout chosen without its
edge, and a window opened at a spot. The floating windows
(`floatingWindowChecks`, part of `stateChecks`): the focus rule, a float
moved into the tiles and out of them, each operation's rule for a float,
what happens when an anchor goes, a float opened at each anchor and its
refusals, the floats' rectangles, a float docked at the bottom re-placed
above a prompt's strip, and the spots a publish sets; the
direction property runs over states with none to two floats. The loop's
placing of floats (`floatViewChecks`) is checked on its driver.
`stateChecks` also checks a buffer marked as restored, and that every change
of the workspace table bumps its revision, a restored table among them.
The kill ring, the last command and the clipboard note as fields of the
state (`killRingStateChecks`): the initial state has an empty ring, no
last command and an empty clipboard note, pushing, extending and rotating
the state's ring do what the ring's own operations do and change nothing
else, a push past the cap it is handed keeps the newest, a last command set
replaces the one before and changes nothing else, and the note's held
text and refusal are each set in place of what they were and change
nothing else.

Display rules (`Editor/DisplayRules.lean`) are checked by
`displayRuleChecks`: which rule a buffer's facts choose, which targets a
layout lacks, where `EditorState.displaying` puts a buffer, and, on the
loop's driver over the editor's models, a list a command shows (the
stand-in for `ls`) and a command's buffer going to the stack while main
keeps the file, a mode's buffer docked at the
left edge by a rule, and a command's buffer opened in a float centred in
the tiled area by a float rule.

The package of each registers the commands its list names
(`WindowCommands.names`, `TabCommands.names`), which a scheme's key tables
are held to. The window commands (`Editor/WindowCommands.lean`) are checked by key on
the loop's driver over the editor's models, under the test scheme with the
keys of the checks' own table (`windowTable`, in the test module, on the
kit's `handedOver`, `Editor/Test/Windows.lean`; `windowCommandChecks`): Vim 9.1's `C-w` behaviours under the manual split
layout, resizes among them, the reorders, zoom and resizes under
master-and-stack, focus by direction under the three layouts, the refusals
in the echo area. A config's `C-w` keys reached in the Vim scheme's insert
state, while one that binds none keeps the word delete, is evil's
(`evilInsertChecks`).

Tabs (`Editor/State.lean`, "Tabs") are checked on the state's model
(`tabChecks`): a new tab, selecting, closing, renaming and moving one, the
refusals, a tab left closing its transient floats, focusing and showing a
buffer in a hidden tab's window, and config's layout rearranging the tab in
view alone. A restored frame (`restoreFrameStateChecks`): its tabs, windows,
next view, chosen layout and most recent buffer set, what is frame-wide
kept, a float at a position held by the marker handed, and each refusal,
`malformed` for each break of `wellFormed` and `promptOpen`, leaving the
state as it was. The tab commands (`Editor/TabCommands.lean`) are checked by
key under the test scheme with the checks' own tables (`tabCommandChecks`), the
windows split and zoomed by the kit's stand-ins: tmux's keys under
`C-w`, the prompts of `tab-switch` and `tab-rename`, each command acting on
the tab of its call's window, a publish's layout reaching the tab in
view alone, and the tabs' completion source held to the sources' contract.
The tab bar (`Editor/TabBar.lean`) is checked by `tabBarChecks`:
its line, its strip, and the view a publish draws it in, the tabs made,
named and closed by the kit's stand-ins for the tab commands
(`Editor.Test.Windows`), so it names neither feature.

The menu bar's mechanism (`Editor/Menu.lean`) is checked by `menuChecks`
on a menu and a registry written in the test: a chosen item runs the
command it names, config's command of that name in a package's place, an
item that names no command says so, and the key equivalents a registry
gives a menu's items, never a chord a system item shows. The menu that
ships, its items and the chords the `menu` package binds to them are that
package's (`MenuTest.standardMenuChecks`, `packages/menu/`), and the
frame's commands and bindings the package `frame-commands`'
(`FrameCommandsTest.frameCommandChecks`, `packages/frame-commands/`), each
on the kit's frame driver (`Editor/Test/Frame.lean`).

The command loop (`Editor/Loop.lean`) is checked on the editor's models
(`loopChecks`): events fed to `Loop.step` one by one, the state each leaves
(a layout a restore holds passed over until config installs past it among
them)
and the scenes the display model records. Among them is what the loop does
when publishing is refused, with a text or a snapshot released behind it:
the scene is published all the same, with the refusal in its echo.

What a key does in the loop is checked the same way (`dispatchChecks`), on
the editor's models and the test scheme, with keymaps and commands written
in the test, so that none of them names a shipped scheme's keys or a
registered command:

- `dispatchKeyChecks`: which keys are stepped through the scheme, the
  pending keys the scene shows, and the command a completed sequence runs,
  with its arguments and its keys;
- `dispatchRollbackChecks`: a command that fails leaves the texts, the
  windows' markers, the history, the kill ring, the clipboard note (while
  the clipboard keeps what it wrote) and the scheme's state as they were,
  what
  cannot be rolled back is said, a move in the history is not taken back,
  and a mark of the saved state is; and the recorded departure of task
  `places-restore-on-rollback`, a mark and a jump entry inside the deleted
  text carried to the end of the text put back;
- `dispatchInterruptChecks`: on the watch model, an interrupt key that
  arrives while a command runs, before one and between two;
- `pressedChecks`: the reserved invocation that presses keys
  (`InputScheme.keysName`, `Loop.pressed`): its keys are fed from rest,
  even with a prefix pending, and what they complete runs with those keys
  as pressing them does, under the test scheme and under a scheme written
  in the test whose report a key switches; a sequence they do not complete
  is said (`Loop.notBound`) and runs nothing. That the Vim scheme's keys
  run so (`i` enters insert, `x` deletes) is evil's (`evilInsertChecks`).
  They are registered after `dispatchChecks`;
- `dispatchSlowChecks`: on the watch model's clock, which a command's
  requests move, a command slower than the threshold is logged once;
- `dispatchGiveUpChecks`: what the loop gives up once a command has run to
  its end, and not before: a closed window's markers, the markers of a
  jump list's entries and marks no place holds any more, before a removed
  buffer's text, a removed buffer's text, the snapshot of a save that is no longer in flight, and the
  minibuffer of a prompt that was accepted or cancelled;
- `dispatchMinibufferNoticeChecks`: the loop tells its scheme when a
  command that ran to its end opened the minibuffer's view, in both states
  of the scheme it keeps, after the views the command closed, and tells it
  nothing after a later command, a key's or a job's, that ran with the
  prompt open;
- `dispatchUndoChecks`: undo from a command, and that what is edited while
  a view is in an insert session is one step of the history;
- `dispatchReportChecks`: a command is called with what the scheme reports
  of its view, in the scheme's state after its key;
- `dispatchCommandGivesUpChecks`: a command that gives up (`giveUp`,
  `Editor/Api.lean`) is rolled back, its reason is in the echo area with
  no `refused:`, and the scheme is back at rest. It is another thing than
  `dispatchGiveUpChecks`, which is what the loop gives up after a command;
- `dispatchCommandBreaksOffChecks`: a command that breaks off (`breakOff`,
  `Editor/Api.lean`) keeps what it did, its reason is in the echo area with
  no `refused:`, and the scheme is back at rest;
- `dispatchRunCommandChecks`: a command that has another run inside it
  (`runCommand`, `Editor/Api.lean`) runs the one a key's invocation of the
  name runs, as part of itself;
- `dispatchUnfinishedChecks`: a job a command asks for if it does not run
  to its end (`startJobIfUnfinished`, `Editor/Api.lean`) is handed back,
  with what the echo area says after the command's name as its last
  argument, when the command gives up, breaks off, is refused or is
  interrupted, or runs a command that gives up, with what the echo area
  says of the change on disk when it is superseded, and not when it runs
  to its end;
- `dispatchLastCommandChecks`: the loop records the invocation of a
  command that ran to its end as the last command
  (`EditorState.lastCommand`), which the next command reads with its name
  and arguments; a fresh loop's first command reads none, and a command
  that was refused or broke off, a job's delivered command and a command
  run inside another record nothing of their own;
- `dispatchHintChecks`: what the key hints list after a prefix, a
  binding's description and a prefix's name and count, shown at once with
  a delay of 0;
- `keyHintLoopChecks`: when and where the key hints are shown: the
  reconciler `Loop.armedHints` opening, keeping and closing them and
  arming and withdrawing their delay, the hints drawn as the candidate
  list's view and following the walk, the delay handed to the host, a
  fake display chosen for `key` drawing them, the pending keys drawn
  in the selected window's status line, and the publish with no step
  (`Loop.publishHinted`) closing the hints and withdrawing their delay
  under `.never`, and opening them and arming it under a delay;
- `keyCaptureLoopChecks`: a key capture in the loop (`Loop.captured`): a
  sequence the global keymap binds runs nothing while the focused view is
  captured and the echo area says it is not bound in the capture, a
  captured binding runs with the capture's keys and the scheme stays at
  rest, the capture's pending keys are the scene's, a capture of an
  unfocused view does not apply, a capture a failing command set is rolled
  back, and once the captured view is closed the keys reach the scheme;
- `pointerPressChecks`: a pointer press in the loop (`Loop.pointed`): a
  primary press over an unfocused window's text runs the binding of
  `<PrimaryPress>` with that window as its target and the position under
  the pointer, the focus left where it was; a press past a line's end is
  at its end; the pixel is the floor; control held is `C-<PrimaryPress>`;
  a command refused after it edits is rolled back; and a secondary press,
  a release, a drag, a wheel, a press outside the frame, on a status row,
  on the divider, on the tab bar's view, while a prompt is open and while
  a key capture holds run nothing;
- `wheelChecks`: a wheel in the loop (`Loop.wheeled`): a notch over a view
  runs the binding of `<WheelDown>` or `<WheelUp>` with that view's window
  as its target and the rows (`Call.wheelRows`), three a notch or
  `Keys.wheelRows`, the focus left where it was, over its status row too;
  control held is `C-<WheelDown>`; a trackpad's pixels under a row run
  nothing and are kept for their view (`Loop.wheel`) until one more passes
  a row, a key and a line wheel clear them, and two views keep theirs
  apart; and a wheel only across, on the divider, outside the frame, on
  the tab bar's view, while a prompt is open and while a key capture holds
  runs nothing.

What the loop does with a scheme's report of a view is checked with a
scheme written here, `switching`: the test scheme, with a report of each
view that an invocation it yields switches. So the checks of the scene's
cursor and status field (`loopChecks`), of the report a command is told,
of insert sessions and of where a committed text is inserted
(`commitChecks`) name no Vim state and no Vim key.

The core's input-method stage (`Editor/InputMethod.lean`, `Editor/Loop.lean`,
"Input methods") is checked with a method written in the checks, so nothing
of the package that ships is run:

- `inputMethodComposingChecks`: an active method kept as a buffer-local
  value and read back, and what reads as no method;
- `inputMethodChecks`: which method a buffer has on, and which keys go to
  it, each condition false alone;
- `inputMethodLoopChecks`: a routed key steps no scheme, the method's
  commit, preedit and guidance, a key handed on in the same step with both
  commands' outputs kept, a command that gives up or asks for a write, the
  system's input method and the reconciler dropping a composition, a
  session's one undo step, the pressed keys bypassing the method, and what
  completion at point sees of the step.

Jobs started from commands are checked on the loop's driver over the
editor's models and the job model (`Editor/Loop/Driver.lean`):

- `driverChecks`: a command starts a job by its name, the job's result
  comes back as a command, events fed meanwhile are handled first, a job
  reads a snapshot its command took, and a job's command is handed what its
  own job loaded; and the key hint delay on the driver's time: hints shown
  once it has passed and not before, none after a sequence completed
  before it, and a delay of another generation that changes nothing; and
  a journal order the file model refuses is kept, its path and why, with
  the orders after it still handed; a grammar a job registers listed by
  the syntax tree model once the job has run, before its command; and the
  core's own work started outside a step, under the next id, delivered by
  `finish`;
- `promptChecks`: prompts on that driver. `promptLoopChecks`, with commands
  written here under keys of the global keymap: an accepted prompt's
  answer is handed back with the step, and the answer's command runs
  before the next event, with the asking view as its target; a
  continuation with no command, one that is refused and one that asks
  again; and rollback and the interrupt around an open prompt.
  `echoPromptChecks`: a command that says something and then asks leaves
  no echo, and what a job's command says while the prompt is open is kept;
  `historyPromptChecks`: a prompt that keeps a history adds the line typed
  when accepted and when cancelled, not an empty one, and
  `recallHistory` puts an older or newer line in the minibuffer with the
  bar at its end;
- `candidateChecks`: a prompt's candidates on that driver, with commands
  written here: first, that a prompt matched by a style and drawn by a
  display written here, neither shipped, registered in a registry the loop
  is handed, lists what the style keeps, draws the display's rows and
  accepts the chosen one; then, matched and drawn by the style and the
  display written for tests (`marking` and `windowed`, the kit's
  `Editor/Test/Listings.lean`), the listing the loop makes before
  each scene, for the
  initial text and for the text typed so far, what a command that fails
  is rolled back to, what the listing costs in requests, and that a
  refusal of the listing's read refuses no step, leaves the listing and
  the choice and is in the scene's echo; and the candidate list the scene
  draws, in a view of its own directly above the minibuffer's, its window
  scrolled round the choice, its strip kept as tall as it has been while
  the prompt is open and given back when it closes. What is
  listed is compared with what the fuzzy model answers
  (`FuzzyModel.rank`), never with an order written out;
- `displayStateChecks`: the candidate list in the state, pure: the sheet
  the display answered kept on the prompt, the window round the choice,
  the minibuffer's place that grows and never shrinks while the prompt is
  open, the strip cut into the list's part and the minibuffer view's, a
  frame too short for it, and the list's view's rectangle, padding and
  well-formedness;
- `keyHintStateChecks`: the key hints in the state, pure: a candidate
  list with no typed text that takes the list's place above the bottom
  row once due, with no input row, gives way to an open prompt, grows and
  never shrinks while open, and a delay of another generation that
  changes nothing;
- `richTextStateChecks`: a buffer's parts written from a rich-text
  description (`Editor/State.lean`, "Buffers"), pure: `setRichText` setting
  the five parts by the prefix rule over the buffer's own and clearing its
  rendered document, a toggled fold whose key is declared again staying
  folded, `appendRichText` appending the tail's parts past the offset, and
  both refusing `noSuchBuffer` with the buffers unchanged;
- `editableTailStateChecks`: a generated buffer with an editable tail in
  the state (`Editor/State.lean`, "Buffers"), pure: `setEditableFrom`
  setting and clearing the boundary and refusing `noSuchBuffer`,
  `readOnlyAt?` letting through a buffer that is not read-only, refusing a
  read-only one with no tail whatever the starts, and one with a tail
  exactly when a start is before its boundary, and the state halves of
  `setRichText`, `appendRichText` and `spliceRichText` moving the boundary
  to the generated part's new end, and giving no tail to a buffer with
  none, `markWritten` recording the owner's last written revision, and
  `writtenSince?` answering a read-only buffer with a tail exactly when
  that revision is at or after the one asked; and `editableTailChecks`, the
  same buffer on the loop's driver over
  the models (`Editor/Command/Dispatch.lean`, "Read-only buffers and
  excerpt sources"; `Editor/Loop.lean`, the commit): an insert, a delete, a
  delete across the boundary and a transaction with one range in the
  generated part each giving up with `<command>: <buffer> is read-only`
  and changing nothing, an insert at the boundary, one at the end and a
  delete in the tail each made with the boundary where it was, an edit
  through an excerpt of the buffer made at the boundary and refused before
  it, by the offsets in the source, committed text inserted at a cursor in
  the tail and dropped at one in the generated part, an undo of a tail
  edit taking it back, an undo of a generated write refused, one that
  only removed the generated part's end among them, and so an undo of the
  owner's write before the buffer was given its tail, an undo of a delete
  at the tail's start made, and one of a tail edit before a write that
  edited no text, an undo with the text's log forgotten refused, and made
  with the tail from 0, and the owner's raw write inside `writing` made;
- `reaskChecks`: when a source that answers later is asked again
  (`Completion.Reask`, `Editor/Completion/Candidate.lean`): the reask that
  follows its answer's incomplete flag, `whileIncomplete`, asking again
  only after an incomplete answer, with its pause, its answers listed for
  any text and its hidden candidates matched against the whole text, and
  every other reask ignoring the flag;
- `documentationChecks`: how a candidate's documentation is shown in a
  float (`Completion.Documentation.shown?`,
  `Editor/Completion/Candidate.lean`): markdown as the core's fenced rule
  renders it, plain text as written with no spans and its blank lines at
  both ends dropped, and a blank one of either format as nothing;
- `laterChecks`, `completionJobChecks` and `laterLoopChecks`: sources that
  answer later (`Editor/Completion/Later.lean`), their orders and batches
  as arguments and their jobs on the job model, a job that hands its order
  to the editor thread (`handing`) among them; the reconciler of a
  prompt's jobs (`Loop.completionJobs`), pure over the state; and, through
  the loop on that driver, completion phase 3's four criteria on the
  models, with a job held at each post and a match job delivered at
  `finish`, and a match that fails;
- `filteringChecks`: a source a command filters
  (`Editor/Completion/Filtering.lean`): its job on the job model with
  canned process answers, the lister then the filter fed its output with
  the typed text as one argument, the first records delivered in one batch,
  a cut head's whole records, the no-matches statuses, a lister's
  partial-listing statuses and the failures naming the program, a lister's or a filter's time-out among them; and through the loop on the driver, a new text
  cancelling the old generation, a stale batch never listed, the filter's
  order kept with the style's ranges, and a missing filter said in the
  echo area; and the lister and filter started with their layers'
  environment;
- `sourceContractChecks`: the completion sources' contract
  (`Editor/Completion/Contract.lean`) on the model, the fake and the key
  hints' source, run on the kit's
  runner over `twoBuffers` and the editor's models
  (`Editor.Test.sourceRunner`, `Editor/Test/Sources.lean`), and seen to
  report a source that writes and one that is refused. The ex line's two
  sources are held to it by the package `ex`'s `ExTest.exChecks`, the tabs' source by
  `tabCommandChecks`, and the command prompt's and the binding search's by
  their own lists. The files package's
  file source is held to it by `FilesTest.pathsChecks` (in its package), the buffers package's
  buffer source by `BuffersTest.bufferCommandChecks` (in its package), and the workspace's find-file and
  find-in-project sources by `WorkspaceTest.findFileChecks` and `WorkspaceTest.findInProjectChecks` (in its package);
- `keyHintSourceChecks`: the key hints' source
  (`Editor/Completion/Keys.lean`): a candidate of each kind of hint, its
  annotation and kind, a source of the category `key` that has filtered
  and answers the same for any text, and the delay's notation and its
  longest;
- `jumpChecks`: a window's jump list held by markers (`Editor/Jumps.lean`)
  on that driver, over the model of files, with the kit's opener and
  stand-ins for switching and closing (`ModelTest/Support/Jumps.lean`): a
  record, an entry following edits before it on the text model, a closed
  buffer's places detached into its file or dropped, attached again when
  the file is loaded, deleting rows erasing their lowercase marks, and
  keeping the first row's as decided;
- `jumpGoChecks`: going through the list to another buffer or a closed
  file (`Editor/Jumps/Go.lean`) on that driver with the real file and
  buffer commands (`ModelTest/Support/JumpsGo.lean`): the index moving at
  once, the cursor at the entry once the load lands, no entry recorded by
  the visit of a `C-o` or of a jump to a place, entries edits brought onto
  one line being one at the next move, a move past either end, opening a
  file, a visit and switching buffers each recording a jump, and a visit at
  a row's first non-blank or that records none, and with no files
  implementation a jump to a closed file's place said and nothing loaded;
- `loopFileJobChecks`: when the loop starts the file jobs
  (`Loop.fileJobs`, `Editor/Loop.lean`) under the core's names, on that
  driver with stand-in works and no files feature: the focus coming back
  starts one `check-files` with every file buffer in the core's order, and
  none with no such job; with auto-reload on and `follow-file` registered
  each file buffer gets one follow keyed by it, and none with it off or the
  job not registered; a new file's buffer, with no stamp, is neither
  checked nor followed, and is followed once its first save gives it one;
- `fileJobChecks`: the names and orders of the file jobs the loop starts
  (`Editor/FileJobs.lean`), pure: a check's files and a follow's order
  through their arguments and back, the names, and what the loop says of a
  first edit refused for a file changed or gone;
- `openFilesChecks`: the loop's handling of the files a window asks to open
  (`Event.openFiles`, `Editor/Loop.lean`) on that driver with the kit's
  opener (`Editor/Test/Opener.lean`): it runs `open-file` with the paths,
  so two paths leave two buffers and one path's is shown, and config's
  command of that name runs in its place. They touch no file;
- `dispatchQuitChecks`: quitting in the loop (`Editor/Loop.lean`, "Quit")
  on that driver and the model of files, with the kit's opener's open and
  save commands and commands written here that
  ask the editor to quit: the step says stop once the editor can leave,
  after its scene; a quit waits for a save in flight and stops at the
  delivery of its result; and a quit that cannot go ahead is withdrawn,
  when the save is refused and when the buffer is edited meanwhile. They
  name no ex name. They are apart from `dispatchChecks`, which are
  defined before the driver;
- `callChecks`: what a command reads of its call
  (`Editor/Command/Call.lean`): its count, the first argument when that is
  a natural number, and its steps, at least one;
- `orGiveUpChecks`: giving up on a layout refusal (`orGiveUp`,
  `Editor/Api.lean`): the command ends with the refusal's sentence, and a
  value is handed on;
- `richTextCallChecks`: one call writing a generated buffer from a
  rich-text description (`BufferId.setRichText`, `Editor/Api.lean`), on the
  stepped loop over the models: a read-only buffer holds the description's
  text and every part, with no rendered document, the next scene draws
  them, a fold declared folded shows its placeholder, and a buffer there is
  none of is refused `noSuchBuffer` with nothing changed;
  `richTextAppendChecks`, a description extended at its tail
  (`BufferId.appendRichText`): no edit of the text before the tail, each
  part's prefix exactly the head's and the rest the tail's moved past it,
  a fold toggled in the prefix still folded, and the scene drawing both
  halves; and a write from the head's end (`setRichText … start`) whose
  description disagrees on the prefix keeping the buffer's bytes and parts
  there, the parts from there on and the fold crossing it the
  description's; and a write from 0, then from 9, whose text from there
  the buffer already holds making no edit and leaving the text's revision
  as it was, while each still writes its parts;
  `richTextSpliceChecks`, one byte range of a description rewritten
  (`BufferId.spliceRichText`): a splice of a read-only buffer's middle row
  answering ok with no edit before the range, the text model holding the
  spliced text, the buffer's parts `RichText.splice`'s, a fold toggled after
  the range still folded, the next scene drawing the moved parts, a splice
  whose text the buffer already holds there making no edit and leaving the
  text's revision as it was while it writes the piece's parts, a start and
  a stop past the text's end taken as its end, and a buffer there is none
  of refused `noSuchBuffer` with nothing changed; and
  `richTextTailChecks`, the three calls on a buffer with an editable tail:
  `setRichText` from 0 and from inside the generated part, `appendRichText`
  inserting at the boundary with its parts moved past it, and
  `spliceRichText` stopping at the boundary, each leaving the tail's text
  as it was, the boundary at the generated part's new end and each cursor
  in the tail as far into it as before; `BufferId.setEditableFrom`
  clamping a boundary to the text's end and refusing `noSuchBuffer`; and
  `BufferId.generatedEnd` the boundary, the text's end when the boundary is
  past it, and the text's end on a buffer with no tail;
- `quitChecks`: the quit rule and its name, the core's (`Editor/Quit.lean`),
  on a driver whose `quit` runs the rule: with nothing unsaved the editor
  leaves, and a refusal is said under the core's name;
- `systemQuitChecks`: the system's quit (`Event.quitRequested`,
  `Editor/Loop.lean`, "Quit") on that driver, with the compiled `quit`
  registered: with nothing unsaved the step says stop; with unsaved
  changes the editor goes on, says why, and asks the frame `keepRunning`
  once; with a save in flight it waits, and a refused save withdraws the
  quit and asks `keepRunning`; config's `quit` runs in its place; and a
  quit the system did not ask asks the frame nothing;
- `faceVocabularyChecks`: the face vocabulary (`Editor/Face/Vocabulary.lean`)
  names each face once with its meaning, marks its cursor faces, and
  lists every face the mode line and the loop draw, layout's four, the
  markup faces (`text.`, the prose face among them), the agent
  conversation's faces (its tool output in the monospace family alone) and
  the diff faces its tool calls draw, and the faces declared
  ahead (the faces the Vim scheme draws are held to it by
  `vimDefaultChecks`); the completeness check (`Editor/Theme/Check.lean`)
  holds a theme to the vocabulary's cursor faces or to the ones a scheme
  written there lists, and finds each
  problem in a theme spoiled from the built-in one, a cursor colour that
  falls through to the default face's among them; one palette mapping over
  two palettes gives two complete themes; and the built-in theme is
  complete, pads the mode line and the echo area and defines the tab bar's
  faces, the compile mode's, and a language server's diagnostics', their
  underlines curly for an error and a warning and dotted for information
  and a hint, and their marks bold, and the preview face of a session at
  point (`Loop.atPointPreviewFace`), a single cyan underline that a theme
  setting it changes.

The palettes that ship are a package outside the core
(`packages/shipped-themes/`), and their checks are its own
(`ShippedThemesTest.shippedThemesChecks`, `.solarizedChecks`,
`.fairyFlossChecks`).

The ex command line is a package outside the core too (`packages/ex/`),
since the features-as-packages roadmap's phase 8, and its checks are its
own (`ExTest.exChecks`, `ExTest.exPackageChecks`); what an ex line is made
of stays the core's, with its checks (`exLineChecks`).

The undo tree (`Editor/UndoTree.lean`) is plain Lean over the text port, so
its cases (`Editor/UndoTree/Cases.lean`) are properties of the same kind and
run against the model in the same list; `contract-test` runs them against
the real binding. `undoTreeChecks` are the checks of its pure operations,
which ask nothing of a text. `textModelStepChecks` hold a premise of the
theorems about undo (`TextModel.InStep`, `Editor/Text/Model.lean`) where
it is not proved: after each request of a sample sequence, every live text
of the model is in step. `textModelSearchChecks` pin how the model reads a
literal pattern: `\n` is a line feed.

The job system is tested here with no Rust library:

- `boundChecks`: the typed time bounds (`Editor/Bound.lean`): a hang
  guard's message names its event and its bound, and says when it ran out
  on purpose; real time under test names its timing; a guarded wait on an
  ended task is its value with no clock read, one on a task that ends is
  its value, and one on a promise nobody resolves runs out to `none`; a
  deadline of 0 ms has expired and what is left of it is a guard on the
  same event; an alarm withdrawn before its span has ended `false` when the
  withdrawal returns, and a short one rings `true`. The module's `fail_if_success` examples show that a number,
  an anonymous constructor and a structure instance are not a bound. They
  run last;
- the wait linters' fixtures (`ModelTest/Lint/Wait.lean` and the modules
  under `ModelTest/Lint/Wait/`), which hold no check: bad declarations the
  linters refuse (a raw sleep, a raw clock read, a count wait outside its
  modules, one in a module named beside a mirror that declares no wiring
  set, `Unwired/Real.lean` and `Unwired/Real/Deeper.lean`, beside the
  `.wiring` module that may, `Wired/Real.lean`, a laundering wrapper, a
  new count wait in a check list beside a check under an allow, a constant
  whose mark they cannot read), built and never run, and a `fail_if_success` that
  shows that `Job.awaitWithin` takes no number. The build loads the
  linters as a plugin, so this module imports none of them; the
  first-after wait is `ContractTest`'s, the idle waits put together from a
  host's parts `ConfigTest`'s, and the linters' own checks
  `LintTest.lintWaitChecks`;
- the real-host linter's fixtures (`ModelTest/Lint/RealHost.lean` and the
  modules under `ModelTest/Lint/RealHost/`), which hold no check either:
  over a stand-in marked in each module, a check outside the wiring set
  that reaches a real host, directly or through a private wrapper, and a
  constant whose mark it cannot read (`RealHost.lean`); a declaration with
  an empty string, after which the module declares nothing, and one named
  after another module (`Declaration.lean`); a public helper of a `.wiring`
  module that hands a real host on unmarked, beside the list of checks it
  may export (`Launder.lean`); a `.contract` module that reaches a loop
  (`Contract.lean`); and a check of an `.edge` module, beside its `main`
  (`Edge.lean`). The linter's own checks are `LintTest.lintRealHostChecks`;
- the wiring-set linter's fixtures (`ModelTest/Lint/Wiring.lean` and the
  modules under `ModelTest/Lint/Wiring/`), which hold no check run here:
  check sets over a `.wiring`, a `.contract`, an `.edge` and a plain
  module, one that passes with two groups of one module, and one refused
  for a list of the wiring set in a plain group, a group mistagged, a group
  holding another module's list, a list left out and a list run twice; an
  IO list producer of a `.wiring` module refused, beside a generic one and
  a helper module's that are not (`Wired.lean`); and a `main` not refused,
  since model-test links no library. The linter's own checks are
  `LintTest.lintWiringChecks`;
- `poolChecks`: warming Lean's task pool (`Editor/Job/Pool.lean`). They take
  the pool's size as Lean's runtime does (`Pool.expected`:
  `LEAN_NUM_THREADS` when it is set, else the machine's), and hold that many
  tasks at once with `Pool.holdAll`, each start an event, never a window;
- `jobModelChecks`: the job port's pure model (`Editor/Job/Model.lean`), its
  clock and its cancellation, what only the model's exact clock can
  show: that a timer does not drift, and a package request answered by the
  model's packages, a service it does not know `noSuchService`, a reply
  of another type than the one `PackageService.askAs` asks for refused, and
  a grammar registration answered from the model's registry and recorded
  there, with no clock moved;
- `protocolChecks`: the job runner's protocol as a pure transition system
  (`Editor/Job/Protocol.lean`): each transition enabled and refused as its
  row of the table says, a replay renaming each job's number to its place
  among the trace's starts and naming where it is refused, the checker
  seeing a state that breaks each invariant, and a bounded search
  (`search`, iterative deepening over `protocolMoves`) finding no broken
  invariant within 6 steps of one job and 5 of two. The same search over
  the protocol as it was before the runner-park fix (`PreFix`,
  `ModelTest/Support/Protocol.lean`) finds the shortest counterexample, a
  job that gives its unit back before it records its wait, which breaks
  `cancelFindsRunningOrRecorded`. Each is pure;
- `waitChecks`: a wait that reaches its guard throws the hang its guard
  says (`Job.awaitOrHang`), and the table of waits and the fake clock, with
  no job;
- `activityChecks`: a host's activity count (`Editor/Job/Activity.lean`),
  what its idle is made of: begin and done move the count and its epoch, a
  round from 0 to 1 and back between two readings is not idle, a done with
  nothing held is refused, a wait for a change ends at the next one and not
  before, and the untracked count is never idle. Each runs on the check's
  own thread;
- `runnerChecks`: the runner (`Editor/Job/Runner.lean`) over the fake clock
  (`Editor/Job/Fake.lean`). A check controls time by moving its own fake
  clock and holds a job on a promise it resolves; it sleeps for nothing, and
  waits on events (the rig's idle, a job's outcome, a fake's arrival), each
  bounded only by the kit's hang guard;
- `activityRunnerChecks`: the runner's activity accounting
  (`Editor/Job/Runner.lean`, "Activity") over a count of each check's own: a
  job holds a unit while it can run and none in a sleep on the fake clock,
  the unit of a wait's end is taken on the thread that ends it, a sleep
  already due never lets the count read 0, a cancel in a park gives back
  exactly one unit, and a load on a file service that ends it by itself
  holds the job's. Each waits on the count's own changes;
- `rigChecks`: the test kit's waits (`Editor/Test/Jobs.lean`), each forced
  into the order it must not get wrong: a rig's idle has not come while a
  job is held in its leading work, the start gate resolves at its count and
  after the start it decorates, and the stepped driver fails a job stuck at
  idle at once. They hold a job in pure code, so they run after the checks
  that count pool threads;
- `protocolContractChecks`: the runner's protocol contract
  (`Editor/Job/ProtocolContract.lean`) on the fake clock and the fake files,
  each recorded run on a rig of its own: a sleep woken, one cancelled while
  parked, one already due, a cancel held at a job's ask of a sleep and of a
  load, a sleep then a load asked once the job has resumed, a load, and
  several jobs at once each record a trace that replays on the model, in
  the order the transitions took effect; a transition held at its record,
  inside its section, holds the table's lock, so a competing cancel records
  after it; and the loop's end is refused, recording nothing, while a
  cancelled job is not done, and recorded once it is. The park property (`parkHolds`): a job held just after
  it gave its unit back for its sleep is in a wait the cancel made there
  withdraws, on the runner over the fakes and on the model, and is in none
  on the protocol before the runner-park fix (`PreFix`). A package's wait
  that completes, and one cancelled, each stepped over the fake package
  service, record a trace that asks a `service` wait and replays on the
  model breaking no invariant. Each waits on the
  fake recorder's events and the jobs' `finishedRan`, and holds a thread on
  a promise, so they run after the checks that count pool threads;
- `flushContractChecks`: the services' flush contract
  (`Editor/Job/FlushContract.lean`) on the fakes: the fake files, diffs and
  processes held by their held completions, so a flush asked behind held
  work has not ended until it is let go, and the fake clock and watches
  idle; and the contract biting on a file service whose flush completes at
  its call;
- `queueContractChecks`: the editor queue port's contract
  (`Editor/Headless/Queue/Contract.lean`) held of the in-memory queue
  (`Queue.Memory`), as `contract-test` holds it of the library's editor
  queue; and `queueMemoryChecks`, what only the memory queue has: its
  next-push task ends at the next push and not before, and a push after
  its close is refused;
- `waitRoundChecks`: a driver's wait's round judgement (`Round.judge`,
  `Editor/Headless/Wait.lean`), the one verdict the real host's wait and a
  stepped host's both take: settled once the wait is no longer busy; at
  idle, the count 0 at the epoch the round began with and no fake-clock
  wait due, the wait's idle outcome, or a block until its guard for a wait
  with none; another round when the count is 0 but moved or a wait is due;
  and otherwise a block on the count's next change, or the hang at the
  guard. A host that keeps no count is never idle. Each is a pure verdict;
- `fixtureDiscoverChecks`, `fixtureSetupChecks`, `supportChecks` and
  `fixtureCommandLineChecks`: the headless fixture harness's pure parts
  (`Editor/Test/Fixture/`, `docs/dev-practices/headless-mode.md`, "How the
  gate runs a fixture"): discovery over a tree written by hand (a script
  and an `<x>-script` at a root and one directory down, its expected file
  and its config chosen in order, a directory holding no script skipped,
  a fixture with no config refused), the path helpers; the setups' defaults,
  placeholders, substitution and scrubbing, the model a setup makes, the
  after-checks over it, the harness's refusals (a script asking
  `highlights` among them) and the lines compared as
  the shell's diff sees them; a package's fixture support merged after
  the core's setups, its fakes gathered, and a script two declare a setup
  of refused; and the harness's command line;
- `checkGroupChecks` (`ModelTest/Editor/RealHost.lean`): a root's check set
  as data (`Editor.CheckGroup`): a normal run runs every group in order; a
  wiring run takes each module of the wiring set once, in the order its
  first group comes, with all its groups' checks, and drops the plain
  groups and an edge's; a listing names those modules; a run's lines
  name the root, each module and its count; and a root's mode
  (`CheckGroup.Mode`), read from the arguments after its directories
  (`--wiring`, alone or with the root's own reader of what follows it) or
  from ffi-test's subcommands (`wiring`), selects a normal run's checks or
  the wiring run's (`CheckGroup.select`); and a wiring run of a check set
  with no module of the wiring set selects nothing and passes, status 0,
  without the root's run (`CheckGroup.running`);
- `restVerdictChecks`: a stepped host's wait over its fakes, judged at their
  rest (`Rest.judge`, `Editor/Headless/Wait.lean`), which reads no
  activity count: settled once the wait is no longer busy; a block on the
  reload's wake-up while a reload is in flight, the one work off the
  caller's thread, and the hang once its guard has run out; and otherwise
  the wait's idle outcome at once, `working` for a wait with none, never a
  hang. Each is a pure verdict;
- `untrackedWaitChecks`: the untracked block on a watched value
  (`Watched.blockWhile`, `Editor/Headless/Wait.lean`), the window mode's
  wait on its host's progress, as one contract over a hand-written fake of
  `Watched` and over the real host's published progress (`Published`),
  each through a probe that records every read and arm: a publish wakes a
  wait armed for the next change, and a wait armed at an epoch already
  moved ends at once; the block reads the value only once its epoch has
  changed, arming at each epoch it knows; a publish made while it is armed
  wakes it, with no time passing; a publish between the reading a
  round judged and its block is not missed; the loop's end wakes a block
  armed with no publish, which reads nothing; and a block whose guard has
  run out answers the guard;
- `handleContractChecks`: the contract of a file request's handle
  (`Editor/Job/HandleContract.lean`) on the fake file service, held by its
  held completions: a held request's handle has not ended until it is let
  go, then ends with its reply, and a dropped handle's reply is still
  taken, so the service keeps nothing;
- `syntaxDeliveryChecks`: the contract of the syntax service's deliveries
  (`Editor/SyntaxTree/DeliveryContract.lean`) on the fake
  (`FakeSyntaxService`), settled by stepping it, and the fake's own
  promises: captures refused as not parsed until a step, each step posting
  once on the stepping thread, every request on the check's thread, a new
  snapshot of an attached text pending, quiescent once stepped;
- `syntaxFakeChecks`: what the fake of the syntax service's deliveries
  promises of itself (`Editor/SyntaxTree/Fake.lean`): a snapshot it does
  not know learnt through `learn` once, a highlight and an injection each
  making the text's delivery pending, and a detach dropping a pending one;
- `pumpContractChecks`: the contract of the completion pump
  (`Editor/Job/PumpContract.lean`) on the fake pump (`FakePump`), `pumpFrom`
  run over its source on the check's thread, and the fake's own promises:
  nothing finished before a step, every finish on the stepping thread, an
  arrival resolved once that many are handed, quiescent once stepped;
- `schedulerContractChecks`: the contract of the scheduler, where the
  runner runs a job's code (`Editor/Job/SchedulerContract.lean`), on the
  fake (`FakeScheduler`), stepped on the check's thread, and on Lean's task
  pool (`Scheduler.pool`), and the fake's own promises: nothing run before
  a step, the oldest piece that can run run on the stepping thread, a
  continuation passed over until its wait has ended, quiescent once
  stepped;
- `jobFakeChecks`: what the job services' fakes promise of themselves
  (`Editor/Job/Fake.lean`): the stepped runner (`FakePump.runToEnd`) steps
  a completion handed off its thread just after a step that found nothing
  due; the fake file, process and watch services each log, in order and
  with the check's thread, every order that changed what they hold and no
  cancel of an id they do not hold; the file service resolves a starts
  arrival in the start that makes the count, or at once; the fake clock
  runs an action armed with `atRead` inside the read it names, on the
  reading thread; and the file service learns a published snapshot a save
  or a diff names through its reader when it takes the request, and tells
  its holding hook of each load's text and each release;
- `fakeHandOffChecks`: the fake process service's hand-off of a child to
  a package's crate (`FakeProcesses.handOff`, `Editor/Job/Fake.lean`),
  each check named after the property of `editor_service::stream`'s
  contract it mirrors: a second hand-off refused as taken
  (`REFUSED_TAKEN`), a child with a read pending refused until the read is
  withdrawn (`REFUSED_READ_PENDING`), an unknown child and one whose end
  was taken refused as no such child (`REFUSED_NO_SUCH_CHILD`); the job's
  read, write and close of a child handed over `noSuchProcess`; a kill
  telling the consumer, on the killing thread, the lines not taken and
  `cancelled`; and a child that exited before its hand-off still giving
  its lines and its exit;
- `journalContractChecks`: the contract of the session journal's port
  (`Editor/Headless/Journal/Contract.lean`) on its recording fake
  (`RecordingJournal`), held by not stepping it, and the fake's own
  promises: nothing is worked and no drain ends before a step, each order
  is recorded with its thread and answered on the stepping thread, and it
  is quiescent once stepped to its end;
- `tableChecks`: the job table (`Editor/Job/Table.lean`), which is pure;
- `ownerChecks`: the shell over the table and the runner
  (`Editor/Job/Jobs.lean`): removing an owner cancels its jobs;
- `fileModelChecks`: the pure model of the files a job reaches
  (`Editor/File/Model.lean`): its decoding of bytes into the text model's
  escapes against texts written out by hand, what a load and a save answer
  and in what order they are refused, and the file data's own functions.
  They touch no file;
- `fileRefusalChecks`: the refusal a reply to each kind of file request
  holds (`FileRequest.refusal`, `Editor/File.lean`), pure: the error of a
  refusal, and none of a result;
- `processChecks`: the pure model of the processes a job runs
  (`Editor/Process/Model.lean`), its order of refusals and its record of
  what a cancelled job had killed, and the runner's process waits on the
  fake of the process service (`Job.FakeProcesses`): cancelling a job in a
  process wait withdraws it, which is how the library comes to kill the
  child, and a runner with no process service refuses as a value. They
  start no process;
- `packageServiceChecks`: the runner's package services
  (`JobRequest.package`, `Editor/PackageService.lean`) on the fake
  (`FakePackageService`), stepped on the check's thread over the fake
  scheduler and pump (`ModelTest/Support/Packages.lean`): a request
  reaches the service it names on the check's thread and completes on a
  step, read back typed; one of a service the runner was not given is
  `noSuchService` at once, asking no wait; one the service does not take
  has its wait finished by the runner and is refused; a cancel in a
  package wait withdraws it at the service; a flush completes behind the
  request held before it; and the package properties
  (`JobContract.packageProperties`) hold of the model and of the stepped
  fake;
- `fileRunnerChecks`, and one check among `runnerChecks`: the runner's file
  waits, on the fake of the file service (`Job.FakeFiles`,
  `Editor/Job/Fake.lean`): a file wait holds no thread, cancelling
  withdraws it, what a job loaded is released however the job ends, a job
  cannot save what another job holds, and a save finds what the editor has
  published when it is made.

The job port's contract (`Editor/Job/Contract.lean`) is run here against the
model and against the runner over the fake clock, and its file properties
against the model of files and against the runner over the fake of the file
service, in a made-up directory: no file is touched. `contract-test` runs
the same lists against the runner over the Rust library's services. Its URL
opener properties (`urlOpenerJobFailures`) run against the job model's
opener and the runner given the opener's model, which record what they
take, so nothing is launched; `urlOpenerWaitChecks` pins that an open
moves neither clock and registers no wait. Its evaluation properties
(`evaluationJobFailures`) run against the job model's evaluation model and
the runner given a handler over the same model, each with the contract's
config installed; `evaluationWaitChecks` pins that an evaluation request
moves neither clock and registers no wait. The evaluation model's own
language and slots are `evaluationModelChecks`, and the port's contract
(`Editor/Evaluation/Contract.lean`) held of the model is
`evaluationContractChecks`.

The cases that cross the text port and the job port
(`Editor/File/Cases.lean`) are played here on the two models
(`playOnModels`), with the snapshots handed across as values: a command, a
job that reads what the command published, the job's command, which is
handed what the job held, and a last command, which is handed nothing.
`contract-test` plays them on the real binding and the library's file
service.

The config session's decisions are tested here too, with no elaborator:

- `setupChecks`: what a `setup` registers, commands, stores, jobs, key
  bindings (in a prompt category too, and of keys given as values), a
  key binding of a vocabulary motion (`bindMotion`) and its refusals, the leader and the localleader, modes, ex bindings and faces,
  a job given as its work, an ex name's fixed arguments and menus, a
  store's codec across a restart and a job reported as stopped by one,
  grammar declarations (`defineGrammar`, `defineGrammarPerPlatform`) with
  their defaults and the values given, and when it is refused;
- `setupHintChecks`: a binding's description (`bindKey`'s `desc`) and a
  prefix's name (`prefixName`), as a `setup` collects them, and the names
  it refuses;
- `registryChecks`: the registry, its commands, its jobs, its key
  bindings, its modes, its ex bindings and its faces, replaced by owner,
  and the keymap it makes, its bindings expanded against the leaders in
  force and bound by where they hold, and the bindings a scheme's leaders
  make one sequence, which are refused; a motion's binding, bound to what
  the scheme binds a motion's key to, left out under a scheme that
  composes none and of the menu bar's key equivalents, and bound twice
  beside a command's binding of its keys; a prompt category's keymap, first
  among the open prompt's minibuffer view's active keymaps and out of the
  global keymap and the menu bar's, and a sequence bound twice in one
  category, which is refused; its menus, replaced by owner, and the
  menu bar they make (`menuBar?`); its store codecs across a restart,
  the latest owner's found, and the jobs reported by one, as the loop is
  told them; and the style and the display a prompt gets with no choice:
  the one registered first, config's of that name in its place, or with
  none registered the core's own, owned by `compiled`; and a job
  registered over an extension point (`Extension.workJob`), kept with its
  point and its owner, whose own work fails saying how it is started and
  whose work `workWith` makes from the values handed it; and the
  precedence of an owned table (`ownedTable`), which the language and
  grammar tables share: each owner's items over the owners' before it, by
  name;
- `registryHintChecks`: a binding's description on the registry's keymap,
  and its prefix names, by owner, expanded against the leaders in force,
  and two names a scheme's leaders make one prefix, which are refused;
- `storeChecks`: the rule that meets a new config's stores with the cells
  there are, one check for each case, and that it is the install rule
  `StoreDeclaration.meet` with the owner and name filled in; and an install
  with cells a restore parked;
- `storeCodecDeclarationChecks`: that install rule over a version and a
  tree (`Editor/Store/Codec.lean`), pure, one check for each case;
- `storeCodecChecks`: a store's codec across a restart (`Store.codec`),
  which keeps what its `keep` keeps and answers none for a tree its
  decode refuses;
- `sessionChecks`: one reload (`Config.build`), on the elaborator's model
  and a source held in memory, built for the test scheme: the order a
  config's files are elaborated in and what each is handed, which files a
  reload keeps (after a change to one file, that file and the files that
  import it are elaborated, and no other), the base grown by a linked
  module a file imports, what is refused before anything is elaborated (a
  module that is not linked, with what the config's lakefile says of it, in
  a host with no package port and in one with no generator too; a config
  file that is not there; a cycle; a config in the old form; a root spelt
  `Init.lean`, which is a misspelt root and not the old form), the generated
  lakefile and toolchain file, what an outcome carries, and what every
  reload reads of the config directory as a package set (`packageFacts`);
- `lakePackageChecks`: the config directory as a Lake package
  (`Editor/Config/LakePackage.lean`): the generated lakefile's text, and
  what is done about the lakefile and the toolchain file given what the
  directory holds;
- `lakefileChecks`: the library a package's modules are under, and which
  of a lakefile's requires a module belongs to
  (`Editor/Config/Lakefile.lean`);
- `elaboratorContractChecks`: the elaborator port's contract
  (`Editor/Config/Elaborator/Contract.lean`) held of its model, which
  `config-test` holds of the real adapter; `elaboratorModelChecks`: the
  edges of the model's language, and a base asked to hold a module that is
  not linked;
- `reloadChecks`: the reducer that serialises reloads, with outcomes built
  by hand. The phase's acceptance tests are here on fakes (reload replaces a
  command, a rejected reload keeps the old config, a reload does not
  double-register, a store value survives a reload), and `config-test` runs
  them again with the real elaborator, queue and text binding. The reducer
  also says when the old config's jobs are cancelled: when a reload
  installs, and only then; and what the theme is: the built-in one then the
  installed config's faces, replaced as a set by an install and kept by a
  rejected reload. An install replaces config's key bindings, modes and ex
  bindings and keeps the compiled ones, and replaces config's menus and
  keeps another owner's. The cells a restore kept for config are parked and
  met at its first install that declares them with a codec, or dropped and
  said; the cells' revision moves with each writer; and a package's
  declared store goes through the host's half (`restoreCells`,
  `keptCells`). A reload whose package set differs from the running
  editor's starts one build after its report and keeps what it read; none
  while a build is in flight, whoever started it, and one again once it
  ended; none for a reload that matches; and what it has to say instead
  (no `lake`) is said once. Each finished reload counts one more read of
  the package set, the same facts or not. An install puts config's grammar declarations
  in the registry, which tells the loop of them beside the languages that
  name them, and starts their registration for the new generation after
  cancelling config's jobs and before its report; an install that
  declares none starts none, and so does a rejected reload once a
  registration has been asked for. A start with no config, and a first
  reload that is rejected, start the registration of the packages'
  grammars alone, once; a first reload that installs registers once, its
  own table. A reload whose registry would
  name a base of a child's environment no source answers to, config's
  choice or a package's default, is rejected with an error that lists the
  bases, and the config loaded stays;
- `reloadHintChecks`: an install replaces config's descriptions and prefix
  names with its bindings, so a later config without them clears them;
- `packageChecks`: packages (`Editor/Package.lean`) and registering them
  (`Editor/Config/Packages.lean`): a package's registrations of every kind
  belong to the owner named after it; packages register in the order of
  the array, and of one name the later package's is found; a package with
  a reserved, empty or repeated name, one whose `setup` is refused and one
  that sets what only config may choose register nothing and are reported
  by name, and the others register; a reload leaves a package's entries,
  its style default and its store's cell; config's command and binding
  replace a package's until a reload drops them; a package's
  `useStyleFor` is a default config's `useStyleFor` overrides; and of two
  packages that contribute one compile mode the later package's is the one
  listed, once, where the mode was first registered; and a host handed no
  package starts from a registry that holds nothing, no entry of any kind
  a package of every kind fills, which is what the core's Lake package
  registers, having no entry module; a package's grammars, relative to
  its Lake package's grammars directory, resolved under the staged
  directory a host is handed, a path that leaves it refusing the package
  with the path, grammars with no staged directory refusing it with the
  keyword, config's declaration of a name over a package's, and the
  tagging of an entry module's packages with their Lake package
  (`Package.shipping`);
- `extensionChecks`: extension points (`Editor/Extension.lean`), laid out
  as an interface package, two implementation packages and a consumer:
  values two packages register at a point come back typed, in
  registration order, to a consumer that names neither; a value's fields
  are programs over the editor's port; a point nobody registered at holds
  nothing, bare too; a value is registered at its own type's point only;
  a reload replaces config's values and keeps a package's; and `named`
  finds the latest value of a name, config's over a package's; and a job
  over a point (`Extension.workJob`) is made, when it is started, from the
  values registered there then, in registration order, from none when
  none is, from config's once a reload installs it and the package's alone
  after one drops it, and never from another type's point; and a
  package's setting (`Extension.setting`) registers as `add` does, and a
  `setup` that gives one setting twice is refused, naming it;
- the shipped styles and displays are the default package `completion`'s
  (`packages/completion/`), the shipped segments the default package
  `mode-line`'s (`packages/mode-line/`), and the `code` mode with the
  shipped languages the default package `languages`'
  (`packages/languages/`), whose own tests hold them
  (`CompletionTest.completionPackageChecks`,
  `ModeLineTest.modeLinePackageChecks`,
  `LanguagesTest.languagePackageChecks`);
- `packageSetFingerprintChecks`: a user's package set's fingerprint
  (`Editor/PackageSet/Fingerprint.lean`): each require's line, a path
  made absolute and normalised; the manifest's git pins, read from a
  manifest a real `lake update` wrote, its path entries left out; the
  comparison, which ignores the set's name and a manifest's path entries;
  the record `editor.packages` and its read; the shipped default's
  fingerprint, which a generated lakefile matches; a `lakefile.lean`
  known by its hash; and the root's own-core require left out, by any path
  that resolves to the running core against the config directory
  (`namesCore`, which the edits and the build's core check share); and a
  manifest's entry of any name (`Fingerprint.entry?`), path or git with
  its rev and subDir, which `coreEntry?` reads for `editor-core`, and how
  the build's refusals say one (`ManifestEntry.describe`); and a require's
  line read back to the require (`Require.ofLine?`);
- `packageSetRunningChecks`: what the running editor knows of its own
  package set (`Editor/PackageSet/Running.lean`): the records beside it,
  or in an app bundle's `Contents/Resources`, the shipped fingerprint with no `.packages` record and the recorded one
  with one, and the toolchain's `lake` only when it is there;
- `packageSetEditChecks`: the edits of a config's `lakefile.toml`
  (`Editor/PackageSet/Edit.lean`), on exact texts: where each require's
  table is, install of a path, a git and a Reservoir require, remove, the
  default set expanded without one of its packages, a rev set, each
  refusal, and the core's require at the root through the one composition
  the commands make each edit through (`withCoreEdit`): a set-only
  lakefile repaired, a git or other-path core replaced, a repaired
  lakefile a fixed point, a relative path to the running core taken for
  it as the fingerprint takes it, and `editor-core` refused to install,
  rev and remove through it; an install placed just ahead of the first
  require whose name the package itself requires, a comment above that
  require kept with it, and after the last require with none; the names a
  package's own manifest shares with the lakefile (`sharedNames`),
  `editor-core` never among them; the whole install (`installEdit`), the
  core still last; the requires such an install leaves
  (`installedRequires`); and where a path package's own manifest is read;
- `packageSetFetchChecks`: how a package's own manifest is read before
  `:package-install` places it (`Editor/PackageSet/Fetch.lean`), on the
  job and process models: a path package's read in its directory; a git
  package's fetched into a scratch directory of its own, the exact git
  commands, the scratch directory removed before and after, failure
  included; git required as the build requires it; a failed fetch said
  with git's first line; a revision with no manifest and a Reservoir
  package answering none;
- `packageSetBuildChecks`: a user's package-set build
  (`Editor/PackageSet/Build.lean`), registered by the kit's stand-in
  (`Test.PackageSet.buildPackage`) beside the kit's `restore`:
  when a reload starts it and when it says it cannot, an editor in a
  bundle starting none for the lakefile generated for it; the order carried
  as text; the requires resolved; the user's Lean, Lake and compiler
  variables removed from every command it runs, and the build record set
  over them; git required and absent or failing, for
  a git and for a Reservoir dependency;
  Cargo required for a Rust crate and none run for a set with no crate; a
  failing build shown, its staging directory removed and nothing
  published; macOS refusing a bundle's lake at lake update, lake query
  and lake build, decided in one place (`LakeFailure.of`); a failing
  probe, and one whose package initialiser threw a refused library load,
  its text carried to the build's failure line; the core check, a relative entry resolved against the config
  directory, as the require check's first case; the require check
  (`requireRefusal?`): a set where a package's require of a name won over
  the user's own refused, naming the name, the package that won (the last
  later root require whose own manifest holds it, transitively) and the
  table to move, by the pure decision and by the job, which reads no
  package's manifest for a set that passes; each require kind's
  resolution; a missing entry left to Lake; a success that writes the record, publishes version 1 and
  restarts into it; and what is pruned, never the running
  editor's version;
- `packageLibraryChecks`: how a package's library load is read back
  (`Editor/PackageLibrary.lean`): each status the core's load answers, 0
  and the eight refusals, a newer runtime and another interface carrying
  both of their numbers; each refusal's sentence, naming the package, the
  library and, for those two, both versions; and each sentence carried to
  the package build's failure line by its probe;
- `packageLibraryStagedChecks`: where a package's staged library is found
  (`Editor/PackageLibrary.lean`, `staged`), through a fake reader: the
  line of the libraries record beside a set's editor, a relative line
  beside an installed one resolved against its directory, the bundle's
  record in a bundle, and the sentence naming the package, its Lake
  package and the record when none is staged;
- the core's Lake package registers no package and has no entry module
  (the features-as-packages roadmap's phase 8): `packageChecks` holds that
  a host handed no package starts from a registry that holds nothing, and
  what each default package registers is its own tests'.

How a key becomes an invocation is pure Lean with no port, so its checks
need no model and no fake of a collaborator:

- `keymapChecks`: a keymap (`Editor/Keymap.lean`), on keys built in code:
  what a sequence is bound to, which sequences a binding begins with, the
  chord a binding names a key by, the walk through a list of keymaps
  in precedence order, a binding's description, and the keys that can
  follow a pending prefix, in order, with what the walk makes of each, and
  every sequence the walk completes from rest over two tiers, shadowed and
  unreachable bindings left out;
- `keyNotationChecks`: key strings (`Editor/Key/Notation.lean`): the keys
  a string names, the strokes it is written as with `<leader>` and
  `<localleader>` and their expansion against leaders, the strings that are
  refused, and that the notation of a chord names it back;
- `eventPointerChecks`: the pointer as a key (`Editor/Event.lean`): a
  primary press is the key `<PrimaryPress>` with its modifiers and no other
  pointer event is a key, a position's pixel is its floor and a negative or
  NaN one is none, the key's notation, and how a pointer event is
  described, a wheel's delta with it; the rows a wheel's line and pixel
  deltas turn and the remainder they keep (`WheelDelta.rows`), and the
  wheel's keys' notation;
- `invocationChecks`: an invocation (`Editor/Invocation.lean`): two are
  compared by their command names and their arguments;
- `keyCaptureChecks`: a key capture's walk (`Editor/KeyCapture.lean`): a
  key it binds runs its invocation with its keys, the first key of a longer
  binding is pending, a key it does not bind resets what was pending and is
  named with the keys it ends, a shifted letter is matched as its chord, and
  the reset is the proved one (`KeyCapture.walk_unbound`);
- `exLineChecks`: an ex line (`Editor/Ex/Line.lean`): the name and the
  argument a typed line parses to, and the invocation an ex binding makes
  of an argument, by what the binding takes;
- `schemeChecks`: the scheme interface (`Editor/InputScheme.lean`) on the
  test scheme (`Editor/InputScheme/Test.lean`), with keymaps written as key
  strings: what the keys of a bound sequence yield, that an unbound key
  resets the scheme, which of two keymaps wins, the pending keys it
  reports, its self-insert, the leaders in force, that it composes no
  motions, and its name, `test`, beside a scheme's default of none;
- `schemePackageChecks`: the scheme a package supplies (`SchemePackage`):
  none is chosen of none, with what an editor says then, the last supplied
  is chosen of two, and a scheme written by hand in the test, supplied as a
  scheme package, drives the loop with a command a package written there
  registers;
- `executableRefusalChecks`: the executable's scheme refusal
  (`Executable.schemeRefusal?`, `Editor/Executable/Refusal.lean`): with no
  scheme the headless mode, the window mode and the probe are refused with
  `editor: ` and the sentence that none is installed, the demonstration,
  the version and the keyboard check are not, and with one scheme no mode
  is;
- `schemeHintChecks`: what a scheme says can follow a pending prefix
  (`InputScheme.continuations`): nothing from a scheme that says nothing,
  the test scheme's list, and a continuation as a key hint;
- `schemeContractChecks`: the scheme contract
  (`Editor/InputScheme/Contract.lean`) holds of the test scheme, and
  reports schemes written here that each break one property of it, `eager`
  among them, which emits on a strict prefix, and `miscoloured`, which
  draws a cursor in a face it does not list;
- `continuationsContractChecks`: the contract's property of what can
  follow a pending prefix reports a scheme that lists a prefix key its walk
  does not continue, and one that lists keys at rest;
- `keyBindingsContractChecks`: the contract's property of the key bindings
  a scheme lists reports a scheme that lists one its walk does not
  complete, and the test scheme lists those of its keymaps.

The Vim scheme and evil, what its invocations run, are not checked here:
they are the default package `evil` (`packages/evil/`) since the
features-as-packages roadmap's phase 7, and their checks, `vimEditChecks`
through `vimContractChecks`, `evilRestChecks` through `evilScrollChecks`,
`treeObjectRuleChecks`, `atPointRepeatChecks` and `clipboardCommandChecks`,
moved with them, under their names, to that package's test driver
(`packages/evil/EvilTest/Model.lean`, whose module doc says what each
shows). No check here presses a Vim key: what is typed is typed on the test
scheme, the kit's editing keys (`Editor/Test/Editing.lean`) or a scheme
written in the check.

The command that loads a theme is not checked here either: it is the
default package `themes` (`packages/themes/`) since that phase, and
`themeChecks` moved with it, under its name, to that package's test driver
(`packages/themes/ThemesTest/Model.lean`).

A view that follows its cursor (`Editor/Loop.lean`, "Following the
cursor") is checked on the loop's driver under the test scheme, with the
kit's editing keys (`viewChecks`), in frames a few rows tall
(`viewDriver`): keys are pressed, the frame is resized, and what the next
scene shows of a view is asked of the driver's models (`viewSeen`,
`Editor/Test/Views.lean`): where its scroll anchor is, the rows the display
model answers from it for the scene's view, and the row it answers for the
cursor. So no check says where a text wraps. They are the phase's
acceptance criteria for following, the scroll margin among them, and what
following costs in requests, as a difference between two frames. Evil's
scroll commands by key, and the margin after every motion of its
vocabulary, are checked the same way under the Vim scheme that ships
(`evilScrollChecks`, `packages/evil/EvilTest/Evil/Scroll.lean`), as are its
scroll commands over the header blocks of an excerpt buffer.

Modes are checked on the test scheme, by the roles and the leader it reports
(`InputScheme.roleKey`, `InputScheme.leader`), so that no check of a mode
names a scheme's key:

- `modeRecordChecks`: the registered roles (`Editor/Role.lean`), and the
  keymaps a mode makes for a scheme (`Editor/Mode.lean`): its roles at the
  scheme's keys for them, bound as the scheme binds a role's key
  (`InputScheme.roleCommand`), its suffixes under the localleader, and its
  hand-tuned keys for the scheme, by the scheme's name, ahead of both, none
  for another name or a nameless scheme; the problems of a tuned key that
  is not keys or is tuned twice for one scheme; and what `Mode.check`
  reports;
- `modeDescriptionChecks`: a mode's descriptions of its roles and
  suffixes (`Mode.roleDescs`, `Mode.localDescs`) are on their keys in its
  keymaps;
- `indentationChecks`: a buffer's indentation
  (`Editor/Language/IndentUnit.lean`), pure: the shipped default, two
  spaces and a tab two columns wide, and the precedence of the settings,
  each on its own: the buffer's own over its language's entry over
  config's default over the shipped default; and a buffer's own setting
  over its language's resolved indentation (`Override.over`);
- `grammarAnswerChecks`: the answers recorded for config's declared
  grammars (`Editor/Language/Grammar/Answer.lean`), pure: an answer is
  found only under the generation it was recorded for, and the queries of
  a name's last registration under any;
- `grammarDeclarationChecks`: a grammar declaration
  (`Editor/Language/Grammar.lean`), pure: its defaults, the values it is
  given, the problems of a symbol that registers another name and of a
  relative path, a later owner's declaration over an earlier's, the tree
  a buffer's language resolves to in each case, that of an injected
  language by its grammar's first language entry, and the sentences a
  refusal and an unread query file are said in; the platform a target
  triple names, the library a per-platform declaration gives on a listed
  and an unlisted platform, its problems, and the rule a package's
  relative path is kept inside its grammars directory by (`within?`);
- `grammarRegisterChecks`: the core's `register-grammars` job and its
  command (`Editor/Language/Grammar/Register.lean`), driven from the
  reload reducer's effect through the loop's driver on the job model and
  the editor's models: a declared grammar registered, its highlights read
  from `queries/` beside its library, and a buffer of its language plain
  until the job's command and highlighted from it on, opened before or
  after; a Markdown buffer of the declared `markdown`, opened before the
  command, plain until it and then highlighted, its declared `lean`
  injected with the declared query, as at an editor's startup; a `.rs`
  buffer of an editor started with no config, and of one whose first
  reload is rejected, plain until the packages' grammars' job's command
  and highlighted from it on; a refused
  new grammar said, its buffers left plain; a declared `lean` registered
  and its buffers highlighted with the declared query; a query file that cannot be read said, the grammar still registered; the
  command of an older generation's job doing nothing over the answers of
  a later one; and a grammar registered by one install and refused by the
  next said to stay, its buffer highlighted again with the queries read
  at the first registration; a grammar with no library for the platform
  refused before the service is asked and said with that platform, and a
  package's such grammar leaving its language's buffers with no syntax
  tree; and config's declaration of a package grammar's name registered in
  its place;
- `modeRegistryChecks`: modes in the registry
  (`Editor/Config/Registry.lean`): a mode's lineage, the active keymaps
  of a view, in precedence order, the links mode's first in a buffer with
  links, and the command a buffer's own modes fill a role with;
- `modeDispatchChecks`: keys in the loop over the registry's active
  keymaps, on the editor's models: a role's key runs the major mode's
  command in a view of its buffer and the global binding elsewhere, a minor
  mode's wins over the major mode's, a derived mode falls to its parent,
  and the leader then a suffix runs the mode's local command;
- `modeEnterChecks`: a mode's on-enter action, on the editor's models: it
  runs once, with the view, when the mode becomes a buffer's major mode, a
  derived mode's lineage root first, and a refusal runs nothing; each
  value at `Mode.Entered` after it, once, with the buffer, in registration
  order, by view and by buffer, and rolled back with a command it gives up;
  the `code`
  mode over a buffer whose language names a declared grammar, plain until
  an answer of the generation is recorded and highlighted with the recorded
  query then; and highlighting again, which detaches and enters again only
  the buffers whose language names the grammars, with no on-enter action;
- `highlightFaceChecks`: the capture-to-face rule (`Editor/Highlight.lean`),
  pure: the shipped default from the face vocabulary, markdown's captures
  drawn in the `text.` faces by it, the fallback of a
  dotted capture to its first component, and config's mapping over both;
- `highlightEnterChecks`: a major mode with a syntax tree, on the editor's
  models through the loop's dispatch: a tree that names no highlights
  query asking the port nothing but a detach and said in the echo area,
  the text attached and highlighted in the faces the rule gives, a mode's
  own query, a refusal said in the echo
  area with the mode still set, a parent's syntax tree taken, and the text
  detached when a mode with none replaces it; and the steps after the
  highlights: injections, a language for the model's grammar, and the text
  objects and indents queries kept, each refusal said and stopping its own
  step alone.
- `highlightInjectedChecks`: the languages a Markdown buffer's injections
  are given for grammars registered at run time, driven from a config's
  install through the `register-grammars` job's command: a config-declared
  grammar's highlights read from its query directory, a package grammar's
  from the package's, a declaration of `lean` over the `lean` registered
  before drawn with the declared query, a language entry's own highlights
  winning over the grammar's file, a declared grammar's injections query
  read from its directory, a Markdown buffer opened before the command
  injected into again by it, its overridden `lean` fence taking the
  declared query; and the same resolution through the dispatch's other
  two paths: a declared language's buffer highlighted again by the
  command, and a mode set through a window.
- `indentRuleChecks`: the indent rule (`Editor/Indent.lean`), pure, over
  hand-built rows: begins on one row count once, a branch takes a level
  away only as a row's first non-blank, the level never below 0, the rows
  of an ignored node after its first kept, a node ending at a row's start
  not reaching it, a blank row's level, names the rule does not read
  ignored, and an opening bracket the tree did not close counting for every
  later row an incomplete node that holds it reaches, and for none after;
- `indentOpeningChecks`: the opening rule and the widening
  (`Editor/Indent.lean`), pure, over hand-built nodes: a begin node holding
  the position counts, an unclosed bracket before it counts, a branch at
  the first non-blank that moves takes a level away, a position inside an
  ignored node adds nothing, and an incomplete node widens a question to
  its start;
- `indentEditChecks`: levels as edits (`Editor/Indent.lean`), pure: the
  columns a line's text reaches to, a tab to the next multiple of the tab
  width (`Indent.columnsOf`, which evil's shift and fill count by), a
  level's whitespace in spaces or tabs, the re-indent's edits, a blank row
  emptied and a kept row left, what a new line gets for each answer, and
  the edit that breaks a line;
- `indentLevelChecks`: the indent primitives (`TextId.indentLevels`,
  `TextId.openingLevel`, `TextId.reindentEdits`), on the editor's models: a
  pretty-printed JSON text under a test mode's indents query gets each
  row's indent in levels, a text with no syntax tree is refused, an empty
  indents source answers 0 for every row, a question is widened to an
  incomplete node's start, a line opened at a position gets its level, and
  the re-indent's edits are read from the text;
- `wholeLinesChecks`: a text's whole lines (`TextId.wholeLines`,
  `Editor/Text.lean`), on the text model: lines followed by others go
  through their last line break; a bare last line takes the line break
  before the first instead, a CRLF whole; and the text they hold ends in
  the buffer's line ending where the last has no line break, the empty
  text's one line included;
- `wordChecks`: the word under the cursor, the core's (`Editor/Text/Word.lean`),
  on the text model: a line's cells and their offsets, which cells are
  blanks and word characters, the word under the cursor by each of its
  four steps and none, its whole-word pattern, and Vim's E348 when there is
  none. Evil's `*` and `#` hold the same through the keys
  (`evilSearchChecks`);
- `textColumnsChecks`: a row's columns in other units, the core's
  (`Editor/Text/Columns.lean`), pure: a UTF-16 column after `→`, `×` and
  `·` and its byte column, both ways; a character outside the Basic
  Multilingual Plane as two units and four bytes; a unit between its two,
  and a byte inside a character, at the character's start; a column past
  the end clamped to the end; an empty row; and, on the text model,
  agreement with its `pointOf` and `offsetOf` in UTF-16 code units on
  every exact point of a table of rows.

The interface library the core holds is checked with no git, on the
core's kit (version control is the `version-control` package's,
`packages/version-control/`; the interface packages `vc-api` and
`project-api`, staged here until phase 6, check their own,
`VcApiTest.vcApiChecks`, `.versionControlModelChecks`,
`.versionControlContractFailures` and `ProjectApiTest.projectApiChecks`,
which were this driver's, and so do `buffers-api` and `shell-api`, staged
here until phase 8: `BuffersApiTest.buffersApiChecks` and
`ShellApiTest.shellApiChecks`):

- `filesApiChecks`: the interface library `files-api` (`FilesApi.lean`):
  its names; its fake (`FilesApiTest.fake`, the kit's opener with the
  hooks as its runners) keeps its contract; the contract fails a package
  that lacks a command, one that registers none, one whose open and save
  run no hook (for a loaded file and for a new file's buffer), one whose save starts its follow-up at once, before the
  file is written and on a refused save, one whose visit ignores the point
  and one whose visit records a jump whatever it is told; the fake records
  the language the registry's table chooses for a file it opens; and a set's own `Files` value of
  the name `files`,
  registered after the feature's, is the one `files?` answers;
- `environmentRegistryChecks`: the interface library `environment-api`'s
  reading rules (`EnvironmentApi.lean`): the directory-source hook keeps
  registration order and replaces a value of a name in its place; the base
  choice gives `inherited` with nothing registered and the latest value of
  a name, and refuses a name nobody answers to with the bases listed,
  `inherited` first, each once, joined `a, b and c`;
  `registered` keeps the base installed before for an unknown name; and,
  on the job model, with nothing registered a child starts exactly as its
  command says with no lookup, and the base setting picks the registered
  base of that name, `inherited` when unset, config's choice over a
  package's default;
- `environmentApiChecks`: `environment-api`'s fakes keep its directory and
  base contracts on the model rigs, a base whose program is probed among
  them, and the contracts fail a package that
  registers nothing and a source that ignores its output;
- `linkChecks`: the lookups over a buffer's links (`Editor/Link.lean`),
  which link holds an offset and the next and previous from one, and the
  check a URL passes before it is handed to the system opener;
  `linkFollowChecks` and `linkMoveChecks`, following and moving between a
  buffer's links (`Editor/Links.lean`) on a hosted driver over the core's
  `Links.setup`: each kind of target followed by `activate`'s key, the
  links mode's precedence over a mode's own `activate` and the mode's
  handler off a link, a mode of the buffer's own that fills `activate` with
  `link-follow` itself not running it again, a location's jump and `C-o`
  back, each refusal, and the link roles' keys stepping across links and stopping at either end;
- `foldChecks`: the pure functions over a buffer's foldable ranges
  (`Editor/Fold.lean`): a declaration merged by key, the shown folds of
  nested and overlapping ranges, a step of rows over shown folds, the range
  an open, a close and a toggle act on, the next fold's start and the
  previous fold's end counting a closed fold as one, and the rows a range
  covers through the text model;
  `foldToggleChecks`, `foldOpenCloseChecks` and `foldRegenerateChecks`,
  `fold-toggle`, `fold-open`, `fold-close`, `fold-open-all` and
  `fold-close-all` (`Editor/Folds.lean`) on a hosted driver over the core's
  `Folds.setup`: a folded range unfolded and an unfolded one folded by the
  `toggle` role's key with the text and its revision unchanged, nested
  ranges unfolded outer first, the buffer's own `toggle` off every range, a
  mode of the buffer's own that fills `toggle` with `fold-toggle` itself not
  running it again, open and close on nested ranges (close inner then
  outer, each moving the cursor to its start, a count ignored), each
  saying nothing when
  there is nothing to do and saying there is no fold off every range,
  close-all moving the cursor to the shown fold that holds it, open-all
  and close-all in a buffer with none saying so, and a regeneration keeping
  each surviving key's toggled state;
- `columnsChecks`: the column arithmetic of align-to stops
  (`Editor/Columns.lean`), pure and on the display model, and a generated
  buffer's stops and spans reaching its view; `stopChecks`, beside the
  decoration checks, a buffer's stops reaching every view of it in its
  range and none the minibuffer's; `indentChecks`, beside them, a buffer's
  wrap indents whose ranges touch a view's range reaching it, and none the
  minibuffer's; `linkDecorationChecks`, beside them, a
  buffer's links drawn in `text.link` under its spans in the same range,
  and none in the minibuffer's view; `foldViewChecks`, beside them, a
  buffer's folded ranges reaching its view as placeholders the display
  model shows as one row each, and the range decorations are read over
  counting a fold as one row;
- `markdownCaseChecks`: the Markdown fixtures under `tests/markdown/`
  (`Editor/Markdown/Cases.lean`): each layers file decodes, round-trips
  through `encode`, and the syntax tree model with the canned answers
  answers each fixture's text its layers, the same layers
  `ContractTest.markdownCaseChecks` holds the library to;
- `markdownParseChecks`: the languages a Markdown text is parsed once with
  (`Markdown.languagesOf`, `Editor/Markdown/Parse.lean`): the host's
  rendered query, with its injections and its rendered injections joined;
  the inline grammar's rendered query; each other grammar once, in order,
  with its highlights; and a tree with no query it needs left out;
- `markdownTargetChecks`: what a Markdown link's destination and a bare
  reference in rendered text name (`Editor/Markdown/Target.lean`): each web
  scheme a URL, any other scheme a reference, `path:line[:column]` a
  location with its row and column from 0, a relative path resolved against
  the root and unlinked with none, a destination's angle brackets,
  escapes, fragment and query, the token rule's edges and the
  `path:line:text` token linked over its location; and a `file:`
  URL's location (`fileLocation?`), and every target kept by `FileUrls.url`
  while `FileUrls.location` makes a `file:` URL its location or unlinked;
- `markdownProseChecks` and `markdownHeadingChecks`: the Markdown renderer
  (`Editor/Markdown/Doc.lean` and the modules it imports) over the fixtures'
  canned layers: the exact rendered text of `prose.md`, `code.md` and
  `headings.md` with the markup left out, prose under `text.prose` and no
  code-block byte under it, a fence's captures in their faces and an
  unknown language's in `text.code-block` alone, a fence inside a list
  item, each heading under its level's face, and emphasis, strong and a
  code span under theirs; `markdownTableChecks`, a table's rows and cells
  with the pipes and the delimiter row gone, its header under
  `text.table-header` and a cell's code span rendered; `markdownLinkChecks`,
  each kind of link in `links.md` over its text with its exact target, the
  bare URL and the `path:line` in prose and in a code span, an image linked
  to its source, an image in a link's text linked to the link's destination
  alone, a reference link left as its source, a relative one
  unlinked with no root, and `agent-file-links.md`'s `file:` links (inline,
  autolink, image) URLs by default and locations of their paths with
  `fileUrls := .location`, kept so across an append; `markdownFoldChecks`, the exact foldable ranges of
  `folds.md`: each heading's to the next of the same or a higher level and
  each fence's over its rows, an empty fence's over its empty row, their
  keys and placeholders, every one unfolded; `markdownListChecks`, `lists.md`'s exact text, no
  spaces of indent, a bullet as `•`, an ordered item's number kept, a quote's
  `>` and a thematic break's markup gone, `text.list-marker` over each
  marker alone and `text.quote` over the quote and the nested quote;
  `markdownIndentChecks`, `lists.md`'s indents: each item hanging after its
  marker and space, a nested item's first line 16 points in, a quote's lines
  16 and a nested quote's 32, no other line indented, and `stream.md`'s
  indents the same whole and streamed; `markdownStreamChecks`, `stream.md` streamed in chunks: each
  append parses exactly its checked-in tail and renders only that tail's
  blocks, counted by `Doc.rendered`, the document it ends with describes
  the whole render, a kept heading's fold grows over the appended blocks,
  and no byte before `Doc.firstChanged` changes; and `reply.md` streamed
  from an empty render through one unfinished paragraph, each append
  rendering only its tail's blocks from a first changed offset of 0, ending
  with the whole render; `markdownRichTextChecks`, `stream.md`'s document
  lowered to the core's rich-text description (`Doc.richText`): its
  description's text, spans, links, folds and indents unchanged, and its
  blocks' stops at offsets of the whole text; `markdownReplyChecks`, a
  reply recorded from a Claude Code session (`agent-reply.md`): its exact
  text, its paragraph in `text.prose`, its rust fence's rows in
  `text.code-block` and not prose with its keyword and function in their
  syntax faces, its table three rows of two cells with the header's in
  `text.table-header`, and its link's target its URL;
- `markdownViewChecks`: the one core call that renders Markdown into a
  generated buffer (`Editor/Markdown/View.lean`), on the stepped loop over
  the models, the syntax tree model answering the fixtures' canned layers:
  one `renderMarkdown` of `view.md` sets the buffer's text, spans, links
  and folds to its description's and keeps the document, the next scene
  draws them, the rendered heading's face resolves larger than the body's,
  and each refusal leaves the buffer as it was, `renderMarkdown`'s and
  `appendMarkdown`'s (a tail with no parse, an absent buffer, one never
  rendered) alike, a rendered buffer holding its document's rich-text
  description (`Doc.richText`) in all six parts, and a `setRichText` over a
  rendered buffer dropping its document, so an append is refused
  `notRendered`; `markdownTableViewChecks`, a
  rendered table's stops at its measured columns, on the buffer and its
  view, and a table after other blocks at its cells' offsets in the whole
  text; `markdownAppendChecks`, `appendMarkdown` rendering only the tail's
  blocks, rewriting no byte before the first changed offset, ending with
  the whole render's text, spans, links and stops (a relative link in a later
  chunk resolved against the first render's root), and keeping a toggled
  fold of the prefix folded; and a reply appended to an empty render, one
  unfinished paragraph then the rest, ending with the text, spans, links
  and stops a whole render of `reply.md` puts; `markdownDocumentChecks`,
  the two calls that render and extend a document without writing a
  buffer, `renderDocument` answering the document `renderMarkdown` keeps
  and `appendDocument` after each of the stream's chunks the one
  `appendMarkdown` keeps, each refused `parse` for a text with no answer,
  and the documents a buffer keeps by key: one found under its key, a
  second kept beside it, a key dropped alone, none dropped by a
  `spliceRichText`, a `setRichText` or a `renderMarkdown`, and a keep on an
  absent buffer refused `noSuchBuffer`; `markdownIndentViewChecks`,
  `lists.md` rendered into a buffer with its description's indents on the
  buffer and its view, and, laid out by the display model under the scene
  published, a wrapped nested item continuing under its text and every row
  of a wrapped nested quote 32 points in;
- `fencedChecks`: a language server's markdown as a float's text
  (`Editor/Markdown/Fenced.lean`), the rule hover's float and a session at
  point's documentation float share: a tilde fence and a backtick fence,
  one of four closed only by four, an unclosed fence, up to three spaces
  of indent, two blocks and an empty line inside a fence, their lines in
  `text.code-block` and the fences dropped, blank lines at the ends
  dropped, blank text empty, and markdown with no fence kept verbatim;
- `richTextChecks`: the rich-text description (`Editor/RichText.lean`),
  pure: `shift` moving every offset of every part and no placeholder's own
  span, `append` placing the second's parts past the first's text,
  `textCut` cutting a held text at the start, at its own end when it is
  shorter or at the description's when that is, and the prefix rule's
  text half `BufferId.setRichText` edits a buffer by, and
  `replaceFrom`'s prefix rule: the held text and each held part that lies
  before the start kept, a part crossing the start and an empty part at it
  taken from the description, a held fold whose key a taken fold has
  dropped, the folds ordered by start, a start of 0 giving the description,
  and the end of both texts keeping the held parts that end there; and
  `splice`'s rule: the text the held bytes before the start, the piece's
  and the held bytes from the stop, each part before the start kept, each
  at or after the stop moved by the length change for a longer piece and a
  shorter one, each overlapping the range dropped, the piece's parts moved
  to the start, the spans' draw order kept, a held fold whose key the piece
  declares dropped and the folds ordered by start, a splice at the end over
  no bytes an append, and one from a start to the end `replaceFrom`; and
  the description's command-argument codec (`toArguments`, `take?`,
  `ofArguments?`): every part read back as itself, a link of each target, a
  command's arguments of every kind and a wrap indent of each continuation
  among them, a description read off the front of a longer list, and a
  truncated list, an unknown target or continuation and an argument left
  over read as none;
- `gutterCarryChecks`: carrying a buffer's gutter marks through its edits
  (`Editor/Gutter.lean`), and the gutter column in a view's padding;
- `layerChecks`: a buffer's layers (`Editor/Layer.lean`): a span's carry
  across an insertion above it, inside it and a deletion that removes it,
  an empty range mapped after; one mark a row, the higher priority's, a
  multi-row mark cut round a taken row, an empty mark on a taken row
  dropped and list order breaking a tie; a forgotten log drawing nothing;
  and, on the loop's driver, a layer's spans after the buffer's own and
  before a search's matches, carried through an edit, and the gutter's
  column while any layer is set;
- `gutterTrackChecks`: the version-control gutter's reconciler, the core's
  (`Editor/Gutter/Track.lean`), as the pure function it is on states built
  in the test, with the gutter's job names registered and no version-control
  job: a tracked buffer's head fetch and its root's watch, nothing tracked
  with any of the three jobs unregistered, no branch, no file or a file
  outside the root, a detached HEAD tracked, a diff once a head is held, a
  closed buffer's jobs cancelled and its head released, and the paths
  relative to a root;
- `reconcilerChecks`: the packages' reconcilers (`Editor/Reconciler.lean`),
  on the loop's driver over packages installed as a host installs them: a
  reconciler runs once after each publish and sees the step's state; a job
  it starts follows the step's own in the step's starts, and a key it
  cancels is in the step's cancels; a refused one is rolled back alone, its
  job not started, the next still runs and the echo area names it; what it
  changed is in the loop's state and the next scene; and with none
  registered the step is its own;
- `beforeSceneChecks`: the packages' values before the scene
  (`Editor/BeforeScene.lean`), on the loop's driver over packages installed
  as a host installs them: what a value says and changes is in the same
  step's scene, and it sees the text and echo the step left; it runs once
  at each publish, a key release's included; a refused one is rolled back
  alone, the next still runs and the scene names it; a job it starts
  follows the step's own; and with none registered the step is its own;
- `vocabularyChecks`: the vocabulary's extension point
  (`Editor/Vocabulary.lean`, "A motion may be contributed"): a motion a
  package registers is answered by `Extension.values Vocabulary.Motion` in
  registration order, and config's motion of a package's name comes after
  it and is the one chosen by name until a reload drops it;
- `excerptViewedChecks`: what a view shows of a tracked excerpt
  (`Editor/ExcerptView.lean`) and the marking of what was viewed
  (`EditorState.markViewed`, `creditViewed`), on hand-built rows and
  entries; the loop's marking and the face of what was not examined are
  among `excerptDisplayChecks`, on the loop's driver.

What a minor mode contributes for a kind of project is the interface
package `compile-api`'s (`packages/compile-api/`; `docs/design/packages.md`),
and its test driver runs the checks of the vocabulary, of the two extension
points and their hook, of an error format as data, of a contribution's
computed commands and of turning on-modes on
(`CompileApiTest.contributionChecks`, `.compileApiChecks`,
`.formatDataChecks`, `.listingChecks` and `.turnOnModesChecks`), which were
this driver's (`ModelTest.<name>`) while the vocabulary was the core's.

What the compile mode makes of them is checked in its package
(`packages/compile/CompileTest/`): `CompileTest.compileOfferChecks`,
`.compileListedChecks`, `.compileHookChecks`, `.projectFormatChecks`,
`.projectModeChecks` and `.miseTaskChecks`, which were this executable's
until the compile mode moved out of the core, with `.compileChecks`,
`.compileErrorChecks`, `.compileLocationChecks` and
`.compilePackageChecks`.
The working sets are the `working-set` package's (`packages/working-set/`),
and its test driver runs their checks (`WorkingSetTest.workingSetChecks`,
`workingSetRefindChecks`, `workingSetPlaceChecks`, `workingSetRunChecks`
and `workingSetDiskChecks`), which were this driver's while the working
sets were modules of the core.

Session restore is checked in Lean alone too:

- `journalFormatChecks`: a buffer's journal (`Editor/Restore/Journal.lean`),
  pure and over the text model: a log of a header and records round-trips
  through its bytes, a byte that is not UTF-8, a NUL and every width of
  character among them; a torn last line dropped and said; a line of an
  unknown kind or a newer format stops the reading before it; a log with no
  header; and edits read from a text's log and replayed make the text.
- `restoreDocumentChecks`: the session index
  (`Editor/Restore/Document.lean`), pure: the round trip, and format 2's
  with every key it added, a kept place's run and the other jobs' count
  among them; a new file's entry, its file's path with no stamp, written
  and read back, and one with a stamp read as before; a format-1 index as phase 1 wrote it read
  fully; a newer format's keys inside the frame passed over; a format-2
  index stripped to format 1 reading as the same buffers; a store, job,
  frame or workspaces entry that does not parse said; a newer
  format read leniently with each unknown key named; a bad entry skipped; a
  file that is not JSON; which index is restored (the highest run, whatever
  its format, none when it ended) and which are removed or left; the next
  run's number; and the names of indexes and journals.
- `restoreValueChecks`: a plain tree as the session index writes it
  (`Editor/Restore/Value.lean`), pure: every kind round-trips through its
  JSON, rendered and parsed, nested, a record's fields in order and a name
  twice, negative integers and big naturals, a NUL, bytes that are not
  UTF-8 and multi-byte characters; and JSON that is no tree read as none
  (a shipped store kept across a restart is round-tripped by its owner's
  checks: the shell's history by `ShellApiTest.shellApiChecks`, version control's
  reviews by `VersionControlTest.reviewRecordChecks`).
- `restoreFrameChecks`: the frame as the session index records it
  (`Editor/Restore/Frame.lean`), pure and on the text model: its JSON
  round trip over every layout, anchor and a zoomed, named tab, a newer
  key passed over; renumbering; each record `check` refuses; and the
  record of a state of two tabs with splits, a docked window, a float at
  a position and a window elsewhere.
- `restoreWorkspaceChecks`: the workspace table as the index records it
  (`Editor/Restore/Workspaces.lean`), pure: the JSON round trip of each
  identity, location and branch; only cells with a codec, through its
  keep; a restore that meets, migrates, resets and parks; a kept cell met
  into each scope with its loss line (`Workspaces.meetInto`); restore then
  record; and parked cells carried back into their stores.
- `restoreOffsetChecks`: where a recorded spot is put back
  (`Restore.offsetOf`, `Editor/Restore/Indexed.lean`), on the text model: its
  column in bytes, after a multi-byte character, clamped past the row's
  content, moved back from inside a character, and a row past the last.
- `orderFailureChecks`: a journal order's path and failure
  (`Restore.Order.path`, `Restore.Order.failed`, `Editor/Restore.lean`),
  pure: for an append, a remove and a save of a snapshot, its path, and of a
  reply to it, that path and `FileError.describe`'s words for a refusal and
  nothing for a result; and an order the reconciler never makes, no path;
- `journalReconcileChecks`: the journal's reconciler
  (`Editor/Restore.lean`) on the loop's driver over the models with the
  state directory `/state`, each read from the file model, decoded and
  replayed: from an empty state directory the restore makes the journals'
  directory, and typing gives one record per event; a buffer that did not
  move gets none; a save, an undo to the saved state and a close remove the
  journal; the bound and a forgotten log give a new generation; a save
  while modified gives a new header stamp; a new file's buffer, edited,
  gets a header with its path and no stamp; read-only, excerpt and
  minibuffer buffers are never journalled; no state directory journals
  nothing; a leave removes everything and saves the index ended; the index
  write fires once for a burst; every window's place is recorded; the
  index after a split, a tab and a jump carries the frame and the jumps;
  a change of the host's cells is mirrored and written once, and an
  unchanged revision reads nothing; a parked table cell an install
  registers no codec for dropped, said once, and gone from the next index;
  one whose codec refuses its value reset and the loss said; an install
  that settles a deferred mode no config registers as well says both, in
  one sentence, whether the cell is dropped or reset; a reported
  job's start and end each change the jobs listed; the other jobs counted
  are those neither reported nor restarted, whoever registered them; and a
  change of their count alone starts no write, the next write recording
  it.
- `restoreChecks`: restoring a session (`Editor/Restore/Run.lean`) on that
  driver, from what a first loop wrote or a check wrote by hand: buffers,
  texts, line endings, modes and the focused cursor come back; a file
  changed on disk is restored marked, its first edit and its save refused;
  a new file's journal restored holding its path with no stamp, unmarked
  and asked no stat, and a new file's index entry with no journal neither
  reopened nor reported;
  an unmodified file reopened and a gone one said; journals of a run with no
  index, one with no header, and two of one name; the new bases before the
  stale files' removal; the other windows put back with the frame, or,
  from an index with none, their places kept and written again, and never
  taken for a later run's window of the same view id; the
  version rule end to end; a mode only config registers deferred until it
  installs, or said when it does not register it; a cursor after a
  multi-byte character put back where it was; and phase 2's: (a) windows
  and layouts and (b) tabs back as they were up to their ids, (c) the jump
  list: at its end and in its middle with an entry before the index
  dropped, an entry in a kept buffer with no file, one in a file no buffer
  keeps, and one in the file of a buffer restored, held there again, each
  window's C-o and C-i going where the first loop's went, (d) every
  restored buffer marked with no history before the restore, (h) a frame
  refused falling back to phase 1's placement, (i) a
  window of a buffer not kept showing scratch, said, (e) the workspace
  table and (f) its stores, met, never written or parked and claimed, (g)
  a reported job said stopped and the host's count of other jobs said,
  other jobs alone counted, and (j) a package's declared store met with its
  codec; and through `files-api`, a journaled buffer that holds a file run
  through every `FilesApi.Opened` value once, and with no files
  implementation a file to reopen said and not restored.

What a search covers is checked in Lean alone too:

- `searchRootChecks`: what a search covers, the core's
  (`Workspace.searchRoot`, `Editor/SearchRoot.lean`), pure: a location
  given and known, with the text typed after it; given and unknown; a
  workspace that cannot list its files, given and as the buffer's; the
  buffer's workspace; and the command directory of a buffer with none,
  other arguments ignored.

Listing a workspace's files, finding a file's workspace, reaching one and
its modes on markers are the `workspace` package's
(`packages/workspace/`), and its test driver runs their checks
(`WorkspaceTest.workspaceChecks`, `workspaceListerChecks`,
`findFileChecks`, `projectWorkspaceChecks`, `findInProjectChecks`,
`reachChecks`, `workspaceModesChecks`, and the finder's and the mode marker
search's contracts over their models), which were this driver's while the
workspaces were modules of the core.
-/

namespace ModelTest

open Editor

/-- Every check, in the order they run.

The order matters where the process's one pool is measured. `poolChecks` run
first, on a pool nothing has used. Within `runnerChecks`, the check that
counts the threads jobs wait from comes before any check that holds a job in
pure code on a promise: pure code blocked in `Task.get` on a pool thread
makes Lean add a thread to the pool, which a later burst can land on. -/
def checks : List Check :=
  typedPathChecks ++ poolChecks ++ programChecks ++ jobModelChecks ++ snapshotReadChecks ++
    urlOpenerWaitChecks ++
    evaluationWaitChecks ++
    evaluationModelChecks ++
    evaluationContractChecks ++
    protocolChecks ++
    waitChecks ++
    activityChecks ++
    runnerChecks ++
    activityRunnerChecks ++
    rigChecks ++
    protocolContractChecks ++
    flushContractChecks ++
    handleContractChecks ++
    journalContractChecks ++
    pumpContractChecks ++
    schedulerContractChecks ++
    jobFakeChecks ++
    fakeHandOffChecks ++
    syntaxDeliveryChecks ++
    syntaxFakeChecks ++
    queueContractChecks ++
    queueMemoryChecks ++
    waitRoundChecks ++
    restVerdictChecks ++
    untrackedWaitChecks ++
    fixtureDiscoverChecks ++
    fixtureSetupChecks ++
    supportChecks ++
    checkGroupChecks ++
    fixtureCommandLineChecks ++
    tableChecks ++
    ownerChecks ++
    fileRunnerChecks ++
    processChecks ++
    processEnvironmentChecks ++
    environmentLayerChecks ++
    fileWatchModelChecks ++
    fileWatchRunnerChecks ++
    grepModelChecks ++
    grepRunnerChecks ++
    packageServiceChecks ++
    setupChecks ++
    setupHintChecks ++
    registryChecks ++
    registryHintChecks ++
    storeChecks ++
    storeCodecDeclarationChecks ++
    storeCodecChecks ++
    sessionChecks ++
    lakePackageChecks ++
    lakefileChecks ++
    elaboratorContractChecks ++
    elaboratorModelChecks ++
    reloadChecks ++
    reloadHintChecks ++
    packageChecks ++
    extensionChecks ++
    restartChecks ++
    restartHandoverChecks ++
    restartLaunchChecks ++
    windowTallyChecks ++
    windowLoopChecks ++
    windowArgumentChecks ++
    moduleLookupChecks ++
    packageSetFingerprintChecks ++
    packageSetRunningChecks ++
    packageSetEditChecks ++
    packageSetFetchChecks ++
    packageSetBuildChecks ++
    packageLibraryChecks ++
    packageLibraryStagedChecks ++
    headlessCommandLineChecks ++
    executableModeChecks ++
    executableRefusalChecks ++
    versionChecks ++
    windowOptionChecks ++
    windowStartChecks ++
    windowReportChecks ++
    undoTreeChecks ++
    textModelStepChecks ++
    textModelSearchChecks ++
    fileModelChecks ++
    fileRefusalChecks ++
    sceneChecks ++
    modeLineChecks ++
    inputMethodComposingChecks ++
    inputMethodChecks ++
    paddingChecks ++
    faceChecks ++
    displayChecks ++
    frameDisplayChecks ++
    commandPortChecks ++
    registryRequestChecks ++
    controlRequestChecks ++
    watchChecks ++
    clipboardChecks ++
    fuzzyChecks ++
    styleChecks ++
    styleContractChecks ++
    displayContractChecks ++
    completionDisplayChecks ++
    displayStateChecks ++
    syntaxTreeChecks ++
    grammarRegistryChecks ++
    guardChecks ++
    editReachChecks ++
    scrollChecks ++
    blockedScrollChecks ++
    originChecks ++
    wholeLinesChecks ++
    wordChecks ++
    textColumnsChecks ++
    heightChecks ++
    layoutChecks ++
    floatChecks ++
    historyChecks ++
    jumpListChecks ++
    killRingChecks ++
    markRuleChecks ++
    markFollowChecks ++
    stateChecks ++
    killRingStateChecks ++
    tabChecks ++
    restoreFrameStateChecks ++
    displayRuleChecks ++
    stateRequestChecks ++
    loopChecks ++
    commitChecks ++
    inputMethodLoopChecks ++
    keymapChecks ++
    keyNotationChecks ++
    eventPointerChecks ++
    invocationChecks ++
    keyCaptureChecks ++
    exLineChecks ++
    schemeChecks ++
    schemePackageChecks ++
    schemeHintChecks ++
    schemeContractChecks ++
    continuationsContractChecks ++
    keyBindingsContractChecks ++
    dispatchChecks ++
    pressedChecks ++
    modeRecordChecks ++
    modeDescriptionChecks ++
    languageMatchChecks ++
    indentationChecks ++
    grammarAnswerChecks ++
    grammarDeclarationChecks ++
    grammarRegisterChecks ++
    modeRegistryChecks ++
    modeDispatchChecks ++
    modeEnterChecks ++
    dispatchRegistryChecks ++
    highlightFaceChecks ++
    highlightEnterChecks ++
    highlightInjectedChecks ++
    indentRuleChecks ++
    indentOpeningChecks ++
    indentEditChecks ++
    indentLevelChecks ++
    quitChecks ++
    callChecks ++
    orGiveUpChecks ++
    apiStateChecks ++
    richTextCallChecks ++
    richTextAppendChecks ++
    richTextSpliceChecks ++
    richTextTailChecks ++
    insertExcerptChecks ++
    journalFormatChecks ++
    restoreDocumentChecks ++
    restoreOffsetChecks ++
    restoreValueChecks ++
    restoreFrameChecks ++
    restoreWorkspaceChecks ++
    orderFailureChecks ++
    journalReconcileChecks ++
    restoreChecks ++
    driverChecks ++
    promptChecks ++
    candidateChecks ++
    reaskChecks ++
    documentationChecks ++
    laterChecks ++
    completionJobChecks ++
    directoryChecks ++
    insertCandidateChecks ++
    laterLoopChecks ++
    filteringChecks ++
    sourceContractChecks ++
    keyHintSourceChecks ++
    atPointContractChecks ++
    atPointStateChecks ++
    keyHintStateChecks ++
    richTextStateChecks ++
    editableTailStateChecks ++
    atPointLoopChecks ++
    atPointAskChecks ++
    atPointByItselfChecks ++
    jumpChecks ++
    jumpGoChecks ++
    loopFileJobChecks ++
    fileJobChecks ++
    openFilesChecks ++
    dispatchQuitChecks ++
    systemQuitChecks ++
    appearanceChecks ++
    faceVocabularyChecks ++
    searchDecorationChecks ++
    stopChecks ++
    indentChecks ++
    foldViewChecks ++
    linkDecorationChecks ++
    columnsChecks ++
    linkChecks ++
    linkFollowChecks ++
    linkMoveChecks ++
    foldChecks ++
    foldToggleChecks ++
    foldOpenCloseChecks ++
    foldRegenerateChecks ++
    markdownCaseChecks ++
    markdownParseChecks ++
    markdownTargetChecks ++
    markdownProseChecks ++
    markdownHeadingChecks ++
    markdownTableChecks ++
    markdownLinkChecks ++
    markdownFoldChecks ++
    markdownListChecks ++
    markdownIndentChecks ++
    markdownStreamChecks ++
    markdownRichTextChecks ++
    markdownReplyChecks ++
    markdownViewChecks ++
    markdownTableViewChecks ++
    markdownAppendChecks ++
    markdownDocumentChecks ++
    fencedChecks ++
    markdownIndentViewChecks ++
    richTextChecks ++
    viewChecks ++
    floatViewChecks ++
    tabBarChecks ++
    titleChecks ++
    menuChecks ++
    workspaceDataChecks ++
    searchRootChecks ++
    workspaceGitChecks ++
    workspaceStateChecks ++
    modeMarkerChecks ++
    readOnlyChecks ++
    editableTailChecks ++
    excerptBufferChecks ++
    excerptDisplayChecks ++
    excerptViewedChecks ++
    jsonChecks ++
    filesApiChecks ++
    environmentRegistryChecks ++
    environmentApiChecks ++
    gutterCarryChecks ++
    gutterTrackChecks ++
    layerChecks ++
    reconcilerChecks ++
    beforeSceneChecks ++
    vocabularyChecks ++
    boundChecks

end ModelTest

/-- Runs the checks, then the text port's contract against its model, the
job port's contract against its model and against the runner over the fake
clock, the display interface's contract against its model, the watch
port's against its model, the clipboard interface's against its model, the
fuzzy matching interface's against its model, the syntax tree
interface's against its model and the cases of the editor API on the editor's models: exits 0 when all hold,
and 1 after naming on stderr the ones that do not.

It exits explicitly. A check of the job runner that failed may have left a
task that never ends, and returning from `main` would wait for it for ever:
seen once by hand, with a dedicated task in an endless loop. -/
def main : IO UInt32 := do
  let failed :=
    (← ModelTest.failures ModelTest.checks) ++ (← ModelTest.textFailures) ++
      (← ModelTest.adoptFailures) ++
      (← ModelTest.jobModelFailures) ++
      (← ModelTest.snapshotJobFailures) ++
      (← ModelTest.jobRunnerFailures) ++
      (← ModelTest.postFailures) ++
      (← ModelTest.fuzzyJobFailures) ++
      (← ModelTest.urlOpenerJobFailures) ++
      (← ModelTest.evaluationJobFailures) ++
      (← ModelTest.grammarJobFailures) ++
      (← ModelTest.fileFailures) ++
      (← ModelTest.processFailures) ++
      (← ModelTest.fileWatchFailures) ++
      (← ModelTest.caseFailures) ++
      (← ModelTest.displayFailures) ++
      (← ModelTest.watchFailures) ++
      (← ModelTest.clipboardFailures) ++
      (← ModelTest.fuzzyFailures) ++
      (← ModelTest.syntaxTreeFailures) ++
      (← ModelTest.apiCaseFailures)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  unless failed.isEmpty do
    -- A check that failed may have left a task that never ends, and
    -- returning from `main` would wait for it for ever.
    IO.Process.exit 1
  IO.println
      s!"model-test: {ModelTest.checks.length} checks passed, {Editor.TextContract.properties.length + Editor.TextContract.adoptProperties.length + ModelTest.commandProperties.length} properties hold of the text model, {Editor.UndoTreeCases.cases.length} cases of the undo tree hold over it, and {Editor.JobContract.properties.length} properties of the job model and of the job runner over the fake clock, and {Editor.JobContract.postProperties.length} post properties of both, and {Editor.JobContract.snapshotProperties.length} snapshot properties of both, and {Editor.JobContract.fuzzyProperties.length} fuzzy properties of both, and {Editor.JobContract.urlOpenerProperties.length} URL opener properties of both, and {Editor.JobContract.evaluationProperties.length} evaluation properties of both, and {(Editor.JobContract.grammarProperties ModelTest.modelFixture).length} grammar properties of the job model and of the job runner over the fake grammar service, each with the fixture grammar library's table, and {Editor.JobContract.fileProperties.length} file properties of the job model and of the job runner over the fake file service, and {Editor.JobContract.grepProperties.length} search properties of both, and {Editor.JobContract.processProperties.length} process properties of the job model and of the job runner over the fake process service, and {Editor.JobContract.fileWatchProperties.length} watch properties of the job model and of the job runner over the fake watch service; {Editor.FileCases.cases.length} cases across the text port and the job port hold of the two models; {(Editor.DisplayContract.properties { advance := 1, lineHeight := 1 }).length} properties of the display interface hold of its model in cells of {ModelTest.displayCells.length} sizes; {Editor.WatchContract.properties.length} properties of the watch port hold of its model; {Editor.ClipboardContract.properties.length} properties of the clipboard interface hold of its model; {Editor.FuzzyContract.properties.length} properties of the fuzzy matching interface hold of its model; {Editor.SyntaxTreeContract.properties.length} properties of the syntax tree interface hold of its model; {Editor.ApiCases.cases.length} cases of the editor API hold of the editor's models"
  (← IO.getStdout).flush
  IO.Process.exit 0
