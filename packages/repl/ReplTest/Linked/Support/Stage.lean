import BuffersApiTest.Fake
import Editor.Api
import Editor.File.Model
import Editor.Folds
import Editor.InputScheme.Test
import Editor.Jumps
import Editor.Links
import Editor.SyntaxTree.Model
import Editor.Test.AtPoint
import Editor.Test.Editing
import Editor.Test.Ex
import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import Editor.Test.Markdown
import Editor.Test.Minibuffer
import Editor.Test.Workspace
import FilesApiTest.Fake
import Repl.Compiled
import ReplApiTest.Fake.Service
import ReplApiTest.ReplApi.Backend
import ReplTest.Check

/-!
# Linked tests' support: the stepped stage of a REPL

What the linked checks of `Repl.lean` share (`ReplTest/Linked/Repl.lean`):
a host stepped on the check's thread over a stepped stage whose package
service `repl-fake` is `repl-api`'s fake (`withRepl`), hosting the backends
`fake-lean` (started in the editor) and `fake-agent` (started in a
workspace), each playing the script the check names; the packages it is
handed (`stagePackages`), the check's own package among them
(`probePackage`); and the helpers a check types, steps and reads with.

The stage's host is handed the core's test kit's ex line, minibuffer and
attach stand-in (a buffer that takes in a file gets the workspace at
`/work/example`), `files-api`'s fake, `buffers-api`'s fake (whose
`close-buffer` runs the hook `BuffersApi.Closing`), `repl`'s package,
repl-api's test package that registers the two fake backends
(`ReplApiTest.twoBackends`), the core's links and folds modes and their
commands (`Links.setup`, `Folds.setup`, as the default set's
`link-commands` and `fold-commands` register them), a check's own extra
packages, and then the check's own package. Its file fake holds
`/work/example/lakefile.lean`, empty, and `/work/example/src/v.rs`, five
rows. With `markdown`, its syntax tree is the fake syntax service over the
model with the test grammars and the core's Markdown fixtures' canned
answers (`Editor.Test.Markdown.canned`), so an item of a fixture's text
renders as the core renders it; without it every Markdown parse is
refused, and an item is drawn as its source. It is modelled on acp's stage
(`packages/acp/AcpTest/Linked/Support/Stage.lean`), which this package may
not import.

Beside repl-api's scripts, four of the checks' own: `lines`, whose turn
streams one row a step, `long`, whose turn's output is more rows than a
sized view shows, `exits`, whose session ends with its first turn, and
`slashes`, which completes `/`.

The completion checks hand two more packages as extras
(`completionPackages`): the core's test kit's at-point package and
`atPointProbePackage`, whose `self-insert` types a printable key's
character and whose `test-at-point-probe` says the session at point.

A turn is stepped from the check's thread (`stepTurn`): the fake releases
the session's next held beat, the stage's fake clock is moved past the
session job's pause after its last batch (`Repl.batchPause`), and the host
is stepped to rest. It waits on events, never on time.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The workspace's root. -/
def root : String :=
  "/work/example"

/-- The file a workspace check opens: a marker of the workspace. -/
def opened : String :=
  "/work/example/lakefile.lean"

/-- The words of a command's text argument, split at spaces. -/
def wordsOf (call : Call) : List String :=
  match call.arguments with
  | .str text :: _ => (text.splitOn " ").filter (!·.isEmpty)
  | _ => []

/-- A text's rows as a probe says them: ` | ` between two. -/
def rowsText (text : String) : String :=
  " | ".intercalate (text.splitOn "\n")

/-- The check's command that says, in the echo area, the focused buffer's
generated part, its rows ` | ` between two: `transcript: <rows>`. -/
def transcriptProbe : String :=
  "test-probe-transcript"

/-- The check's command that says, in the echo area, the focused buffer's
input region: `input: from <generated part's end>, text [<region>], head
<bytes into the region, or before <bytes before it>>`. -/
def inputProbe : String :=
  "test-probe-input"

/-- The check's command that says, in the echo area, the byte the focused
view's cursor's head is at: `head: <offset>`. -/
def headProbe : String :=
  "test-probe-head"

/-- The check's command that says, in the echo area, the focused view's
scroll: `scroll: top <row>:<column>, rows <k>, end shown <true|false>,
cursor <row>`, as acp's stage says it, the transcript's last row the one
that holds its last byte. -/
def scrollProbe : String :=
  "test-probe-scroll"

/-- The check's command that puts the focused view's cursor at the start of
the row its word names; for `input`, at the text's end, the region's; for
`marker`, on the marker's last byte. -/
def cursorToRow : String :=
  "test-cursor-to-row"

/-- The check's command that places the focused view's scroll anchor at the
start of the row its word names. -/
def scrollTo : String :=
  "test-scroll-to"

/-- The check's command that sets the focused view's selection to one
range, from the byte its first word names, the anchor, to the byte its
second names, the head: what `v` and a motion leave under the Vim
scheme, which the stage does not run. The real Vim scheme's `v`, motions
and `y` over a REPL buffer are the fixture set's fixture
`tests/packages/repl-fakes/tests/headless/vim-transcript`. -/
def selectName : String :=
  "test-select"

/-- The check's command that says, in the echo area, the focused view's
selection's primary range and the text between its ends, the head's byte
included, as a yank of a visual selection takes it: `selection:
<anchor>-<head> [<rows>]`. -/
def selectionProbe : String :=
  "test-probe-selection"

/-- The check's command that says, in the echo area, the key sequences that
reach a `repl-` command in the focused view, each `<keys> <command>`,
sorted: `keys: <bindings>`. -/
def keysProbe : String :=
  "test-probe-keys"

/-- The check's command that says, in the echo area, the history of the
backend its word names: `history: <inputs>`, ` | ` between two. -/
def historyProbe : String :=
  "test-probe-history"

/-- The check's command that says, in the echo area, each REPL's buffer's
name, major mode and backend, in the order they were opened: `repls:
<name> <mode> <backend>`, `; ` between two. -/
def replsProbe : String :=
  "test-probe-repls"

/-- The check's command that splits the focused window, the new window
showing the same buffer and focused. -/
def splitName : String :=
  "test-split"

/-- The check's command that focuses the other window showing the focused
window's buffer. -/
def otherName : String :=
  "test-other-window"

/-- The check's own package: its probes and commands (the module docs). -/
def probePackage : Package :=
  { name := "repl-test"
    setup := do
      commandWith transcriptProbe fun call => do
          let text := call.target.buffer.text
          let generated ← text.slice 0 (← call.target.window.buffer.generatedEnd text)
          message s!"transcript: {rowsText generated}"
      commandWith inputProbe fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let start ← id.generatedEnd text
          let region ← text.slice start (← text.byteLength)
          let head ←
            match ← Links.headOf call with
            | some head =>
              pure (if start ≤ head then s!"{head - start}" else s!"before {start - head}")
            | none =>
              pure "none"
          message s!"input: from {start}, text [{rowsText region}], head {head}"
      commandWith headProbe fun call => do
          let head ← Links.headOf call
          message s!"head: {(head.map toString).getD "none"}"
      commandWith scrollProbe fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let (_, transcriptEnd) ← Repl.Generated.followedLines id text Repl.Input.markerBytes
          let last := (transcriptEnd.getD (← text.byteLength)) - 1
          let anchor ← call.target.anchor
          let top ← text.pointOf anchor.offset
          let row ← Repl.Generated.cursorRow call.target.window.id text
          let said ←
            call.target.onArea fun area => do
                let rows ← area.rows anchor.offset
                let lastStart ← area.rowStart last
                let shown := Repl.Generated.Follow.shown (rows.map (·.start)) lastStart
                return s!"scroll: top {top.row}:{top.column}, rows {rows.size}, end shown {shown}, cursor {(row.map toString).getD "none"}"
          message (said.getD "scroll: not laid out")
      commandWith cursorToRow fun call => do
          let id := call.target.window.buffer
          let text := call.target.buffer.text
          let offset ←
            match wordsOf call with
            | ["input"] =>
              text.byteLength
            | ["marker"] =>
              pure ((← id.generatedEnd text) - 1)
            | [word] =>
              text.offsetOf ⟨word.toNat?.getD 0, 0⟩
            | _ =>
              return
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToRow cursorToRow (takes := .text)
      commandWith scrollTo fun call => do
          let [word] := wordsOf call | return
          call.target.scrollTo (← call.target.buffer.text.offsetOf ⟨word.toNat?.getD 0, 0⟩)
      exCommand scrollTo scrollTo (takes := .text)
      commandWith selectName fun call => do
          let some [anchor, head] := (wordsOf call).mapM String.toNat? | return
          let view := call.target.window.id
          if let .ok selection← view.selection then
            discard <|
                view.select
                  { selection with
                    ranges := #[⟨anchor, head⟩], primary := 0 }
      exCommand selectName selectName (takes := .text)
      commandWith selectionProbe fun call => do
          let text := call.target.buffer.text
          let .ok selection ← call.target.window.id.selection | message "selection: none"
          let some range := selection.ranges[selection.primary]? | message "selection: none"
          let stop := min (← text.byteLength) (max range.anchor range.head + 1)
          let covered ← text.slice (min range.anchor range.head) stop
          message s!"selection: {range.anchor}-{range.head} [{rowsText covered}]"
      commandWith keysProbe fun call => do
          let bindings ← keyBindings call.target.window.id
          let said :=
            (bindings.filter (·.command.startsWith "repl-")).map fun binding =>
              s!"{Key.notations binding.keys} {binding.command}"
          message s!"keys: {", ".intercalate (said.qsort (· < ·)).toList}"
      commandWith historyProbe fun call => do
          let [backend] := wordsOf call | message "history: none"
          message s!"history: {" | ".intercalate (← Repl.entries backend).lines.toList}"
      exCommand historyProbe historyProbe (takes := .text)
      commandWith replsProbe fun _ => do
          let state ← editorState
          let said :=
            (← Repl.records).map fun record =>
              let buffer := state.buffer? ⟨record.buffer⟩
              s!"{(buffer.map (·.name)).getD "none"} {((buffer.bind (·.major)).getD "none")} {record.backend}"
          message s!"repls: {"; ".intercalate said.toList}"
      commandWith splitName fun call => do
          if let .ok made← call.target.window.id.split then
            discard <| made.focus
      commandWith otherName fun call => do
          let windows := (← editorState).windows
          if let some other :=
              windows.find? fun window =>
                window.id != call.target.window.id &&
                  window.buffer == call.target.window.buffer then
            discard <| other.id.focus }

/-- `lines`: an input's turn adds the output item `out-<turn>`, `line 1`,
then appends `line 2` and `line 3`, one a step, and ends on the step
after. -/
def lines : Fake.Script where
  onInput turn _ :=
    let id := s!"out-{turn}"
    [#[.turnStarted, .add (Fake.plainItem id .output "line 1\n")], #[.append id "line 2\n"],
      #[.append id "line 3\n"], #[.turnEnded .completed]]

/-- The 30 rows `long`'s output holds. -/
def longOutput : String :=
  String.join ((List.range 30).map fun row => s!"row {row + 1}\n")

/-- `long`: an input's turn adds the output item `out-<turn>` of 30 rows,
more than a sized view shows, and ends on the next step. -/
def long : Fake.Script where
  onInput turn _ :=
    [#[.turnStarted, .add (Fake.plainItem s!"out-{turn}" .output longOutput)],
      #[.turnEnded .completed]]

/-- `exits`: an input's turn adds the output item `out-<turn>` of its text,
and on the next step ends completed and ends its session, as a backend
whose process exits after one evaluation would. -/
def exits : Fake.Script where
  onInput turn text :=
    [#[.turnStarted, .add (Fake.plainItem s!"out-{turn}" .output text)],
      #[.turnEnded .completed, .ended (.exited 1)]]

/-- `slashes`: `echo`, whose completion of `/` at offset 1 answers `/review`
and `/run`, each annotated and replacing the whole of `/`, and of any other
text an empty answer. -/
def slashes : Fake.Script :=
  { Fake.echo with
    complete := fun text offset =>
      if text == "/" && offset == 1 then
        some
          {
            candidates :=
              #[{ start := 0, stop := 1, text := "/review", annotation := some "review a change" },
                { start := 0, stop := 1, text := "/run", annotation := some "run a command" }] }
      else some { candidates := #[] } }

/-- The name of the check's command that says, in the echo area, the session
at point (`atPointWords`). -/
def atPointProbeName : String :=
  "test-at-point-probe"

/-- What `test-at-point-probe` says of the session at point: `at-point: none`
with none open; otherwise `at-point: source <name>; silent <yes or no>;
rows [<text>|<label>|<annotation>, …]`, `-` for a part a row has none of. -/
def atPointWords : Option AtPointSession → String
  | none => "at-point: none"
  | some session =>
    let rows :=
      session.candidates.listed.toList.map fun listed =>
        let candidate := listed.candidate
        s!"{candidate.text}|{candidate.label.getD "-"}|{candidate.annotation.getD "-"}"
    s!"at-point: source {session.source}; silent {if session.silent then "yes" else "no"}; rows {rows}"

/-- The check's package of completion at point, which the completion checks
hand as an extra package beside the kit's at-point package
(`Editor.Test.AtPoint.package`): the kit's `self-insert`
(`Editor.Test.editingCommands`), so a printable key types its character
under the test scheme, and `test-at-point-probe` (`atPointWords`), run
with no prompt, which would close the session. -/
def atPointProbePackage : Package :=
  { name := "repl-test-at-point"
    setup := do
      for (name, run) in editingCommands.filter (·.1 == (TestScheme.selfInsert "").command) do
        commandWith name run
      commandWith atPointProbeName fun _ => do
          message (atPointWords (← editorState).atPoint) }

/-- The packages a completion check hands as extra: the kit's at-point
package and the stage's at-point probe. -/
def completionPackages : Array Package :=
  #[Editor.Test.AtPoint.package, atPointProbePackage]

/-- The links mode and its commands as a package, its `setup` the core's
`Links.setup`, as the default set's `link-commands` registers it. -/
def linksPackage : Package :=
  { name := "test-links", setup := Links.setup }

/-- The folds mode and its command as a package, its `setup` the core's
`Folds.setup`, as the default set's `fold-commands` registers it. -/
def foldsPackage : Package :=
  { name := "test-folds", setup := Folds.setup }

/-- The packages a stage's host is handed (the module docs), with `extra`
before the check's own; with `withBackends` false, no backend is
registered. -/
def stagePackages (extra : Array Package := #[]) (withBackends : Bool := true) : Array Package :=
  #[exLinePackage, Minibuffer.package, FilesApiTest.fake, BuffersApiTest.fake,
      attachPackage (Workspace.Found.ofMarker root), Repl.package] ++
    (if withBackends then #[twoBackends] else #[]) ++
    #[linksPackage, foldsPackage] ++
    extra ++
    #[probePackage]

/-- The path of the source file a Markdown item's `src/v.rs:4` links to. -/
def sourcePath : String :=
  "/work/example/src/v.rs"

/-- The text of `sourcePath` in the file fake's model: five rows. -/
def sourceText : String :=
  "fn one() {}\nfn two() {}\nfn three() {}\nfn view() {}\nfn five() {}\n"

/-- The file fake's model: `/work/example` holding an empty
`lakefile.lean`, and `src/v.rs` holding `sourceText`. -/
def files : FileModel :=
  (((({} : FileModel).withDirectory "/").withDirectory "/work").withDirectory root |>.withFile
          opened .empty).withDirectory
      "/work/example/src" |>.withFile
    sourcePath sourceText.toUTF8

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with no config, handed `stagePackages
extra`, whose package service `repl-fake` is a fake whose `fake-lean` plays
`lean` and whose `fake-agent` plays `agent` (`echo` by default). With
`markdown`, the stage's syntax tree is the fake syntax service over the
core's Markdown fixtures' canned answers (the module docs). `others` are
the scripts of the backends a check registers itself, by name; `files` is
the file fake's model, the stage's own (`files`) unless another is given;
and `config` the host's config directory (`PackageSet.Running.config`),
none unless given. `check` is handed the session and the fake. -/
def withRepl (context : HostContext) (lean : Fake.Script) (check : Session → Fake → IO Bool)
    (agent : Fake.Script := Fake.echo) (extra : Array Package := #[]) (withBackends : Bool := true)
    (markdown : Bool := false) (others : Array (String × Fake.Script) := #[])
    (files : FileModel := files) (config : String := "") : IO Bool := do
  let fake ← Fake.new (#[(fakeLean.name, lean), (fakeAgent.name, agent)] ++ others)
  let stage ←
    Stage.new context context.elaborator (memorySource [])
        { packages := stagePackages extra withBackends }
  let stage :=
    { stage with
      collaborators :=
        { stage.collaborators with packageSet := { stage.collaborators.packageSet with config } } }
  let stage ← stage.stepped files {} (packageFakes := #[fake.packageFake])
  let stage ←
    if markdown then
      pure
          (←
              stage.fakeSyntaxService (model :=
                  { SyntaxTreeModel.withTestGrammars with once := Editor.Test.Markdown.canned })).1
    else
      pure stage
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake

/-- Types `line` on the kit's ex line: the command `ex` asks, `line` is
committed into the minibuffer and the accept key pressed. -/
def sendEx (session : Session) (line : String) : IO Unit := do
  session.send (.run ExLine.name)
  session.commit line
  for key in acceptKeys do
    session.press key

/-- Types `line` on the kit's ex line, drains the host's queue, and steps
the session to rest. -/
def exStepped (session : Session) (line : String) : IO Bool := do
  sendEx session line
  unless ← session.handled do
    return false
  session.step
  return true

/-- The echo area's text, unquoted: the scene line quotes it, a line feed
written `\n` and a quote `\"`. -/
def echoed (session : Session) : IO String := do
  let quoted ← session.echo
  let inner :=
    if quoted.startsWith "\"" && quoted.endsWith "\"" && 2 ≤ quoted.length then
      ((quoted.drop 1).dropEnd 1).toString
    else quoted
  return (inner.replace "\\n" "\n").replace "\\\"" "\""

/-- Types `line` on the kit's ex line, steps the session to rest, and
returns what the echo area then says. -/
def echoAfter (session : Session) (line : String) : IO String := do
  unless ← exStepped session line do
    return "the ex line was not handled"
  echoed session

/-- Runs the command `name` on the focused view, steps to rest, and returns
what the echo area then says. -/
def ranAfter (session : Session) (name : String) : IO String := do
  session.ask [.run name]
  session.step
  echoed session

/-- Whether the echo area's text `echo` says `text`. -/
def says (echo text : String) : Bool :=
  (echo.splitOn text).length > 1

/-- Presses the keys the test scheme puts `role` on, and steps to rest. -/
def pressRole (session : Session) (role : Role) : IO Unit := do
  for key in (TestScheme.scheme.roleKey role).getD [] do
    session.press key
  discard <| session.handled
  session.step

/-- Presses the test scheme's localleader (its leader, `C-c`) and then the
keys `suffix` names, and steps to rest. -/
def pressLocal (session : Session) (suffix : String) : IO Unit := do
  let keys :=
    Key.expand { leader := TestScheme.leader } TestScheme.localLeader ++
      (Key.parse suffix).toOption.getD []
  for key in keys do
    session.press key
  discard <| session.handled
  session.step

/-- Presses the test scheme's localleader and then the keys `suffix` names,
and waits until the host has handled them, running no job: what a key
pressed before a job has run does. -/
def pressLocalUnstepped (session : Session) (suffix : String) : IO Bool := do
  let keys :=
    Key.expand { leader := TestScheme.leader } TestScheme.localLeader ++
      (Key.parse suffix).toOption.getD []
  for key in keys do
    session.press key
  session.handled

/-- Opens the REPL of `backend` through `repl <backend>` and steps to rest:
its session started, its job parked on `next`. The workspace backend's is
opened from the marker file, so its context is the workspace. -/
def openedRepl (session : Session) (backend : String) : IO Bool := do
  if backend == fakeAgent.name then
    session.ask [.reload]
    session.ask [.open opened]
    session.step
  exStepped session s!"{Repl.replName} {backend}"

/-- Puts the cursor at the end of the input region, types `text` there and
steps to rest. -/
def typed (session : Session) (text : String) : IO Bool := do
  unless ← exStepped session s!"{cursorToRow} input" do
    return false
  session.commit text
  discard <| session.handled
  session.step
  return true

/-- Types `text` into the region and sends it with `C-c s`, stepped to
rest. -/
def sent (session : Session) (text : String) : IO Bool := do
  unless ← typed session text do
    return false
  pressLocal session "s"
  return true

/-- Steps the turn of `backend`'s session `session` (the module docs): the
fake releases its next held beat, the stage's clock is moved past the
session job's pause and the host stepped to rest. -/
def stepTurn (session : Session) (fake : Fake) (backend : String := fakeLean.name)
    (number : Nat := 1) : IO Unit := do
  fake.step backend number
  session.clock.advance Repl.batchPause
  session.step

/-- The clock moved past the session job's pause and the host stepped to
rest, with no beat released. -/
def paused (session : Session) : IO Unit := do
  session.clock.advance Repl.batchPause
  session.step

/-- The echo area's text after the probe `name`. -/
def probed (session : Session) (name : String) : IO String := do
  session.ask [.run name]
  echoed session

/-- The focused buffer's generated part, as `test-probe-transcript` says
it. -/
def transcriptOf (session : Session) : IO String :=
  probed session transcriptProbe

/-- The focused buffer's input region, as `test-probe-input` says it. -/
def inputOf (session : Session) : IO String :=
  probed session inputProbe

/-- The byte the focused view's cursor's head is at. -/
def headOf (session : Session) : IO (Option Nat) := do
  let echo ← probed session headProbe
  return (echo.drop "head: ".length).toString.toNat?

/-- The order requests the fake was handed, oldest first. -/
def ordersOf (fake : Fake) : IO (Array Order) := do
  return (← fake.log).filterMap fun
      | .order _ _ order => some order
      | _ => none

/-- The queries the fake was asked, oldest first. -/
def asksOf (fake : Fake) : IO (Array Query) := do
  return (← fake.log).filterMap fun
      | .ask _ _ query => some query
      | _ => none

/-- The number after `label` in `echo`, if any. -/
def numberAfter (echo label : String) : Option Nat :=
  match echo.splitOn label with
  | _ :: rest :: _ => String.toNat? (String.ofList (rest.toList.takeWhile Char.isDigit))
  | _ => none

/-- The top row and column `test-probe-scroll` said, in `echo`. -/
def topIn (echo : String) : String :=
  match echo.splitOn "top " with
  | _ :: rest :: _ => (rest.splitOn ",").headD ""
  | _ => ""

/-- The frame the landing and follow checks size the stage's to: a view of
a few rows. -/
def smallFrame : Nat × Nat :=
  (320, 192)

/-- The stage's frame resized to `smallFrame`, and the host stepped to
rest. -/
def sized (session : Session) : IO Unit := do
  session.resize smallFrame.1 smallFrame.2
  discard <| session.handled
  session.step

end ReplTest.Linked
