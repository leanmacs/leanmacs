import BuffersApi
import Editor.Test.Linked.Host
import FilesApi
import Lsp.Lean
import LspApiTest.Fake
import LspTest.Check
import LspTest.Linked.Support.Stage
import LspTest.Support.Changes

/-!
# Linked tests: `Lsp/Session.lean`

The language sessions through the headless host stepped on the check's
thread (`Editor.Test.Linked.Stage.stepped`), its service `lsp-api`'s fake
(`LspApiTest.Fake`, handed the stage as a package's own fake) and the
servers' children the stage's process fake, paused for ever: so every
job's code, every request and every completion runs on a step of the
check's, and the clock moves only when the check advances it. The stage,
its packages and the helpers the checks type and read with are
`LspTest/Linked/Support/Stage.lean`'s. Each check opens files of the Lake
project at `/work/example` and steps to rest, advancing the clock by the
session job's pause (`settled`).

- **AC1**: showing a `.lean` buffer under a Lake root starts one `lake
  serve` for the root, a second buffer reuses it, and a file under no root
  starts nothing.
- **AC2**: the session's start comes before the buffer's open, which the
  fake's model takes while running.
- **AC3**: each edit sends one change, its version one more, its edits in
  UTF-16 code units, which a server's applying gives the buffer's text; a
  `full` server is sent the whole text.
- **AC4**: a diagnostic over `·` arrives at the byte offset of `·`, in the
  revision of the version reported.
- **AC5 and AC6**: the last close sends the document's close and then the
  end, and once it is done the child has ended and nothing is followed.
- **AC7**: cancelling a session's job ends its child and withdraws its
  `next`.
- **AC8**: a crash restarts the session, and `checked` resets the count.
- **AC9**: a third crash in a row stops the session, said once.
- **AC10**: a later registration for a new language starts its own
  command for that language's buffers.
- **A save**: the saved buffer's document is sent its save, after the
  change of an edit no publish has synced, made by a `Saved` value
  registered before lsp's, and of the buffer saved alone.
- **A refused child**: a session whose server's program cannot be started
  is tried once and stopped at once, why said once; a buffer of a language
  no server is registered for starts nothing.
- **A refused patch**: an edit whose patch the edit log refuses, or whose
  last version's snapshot is gone, is sent as one whole text.
- **lsp-restart**: a stopped session restarts with its documents reopened
  and its count at 0; a running one's run and child are ended and a new
  run started; a starting one's old run, whose start the service took
  before the restart, is ignored and its child ended; no session is said.

None is of the wiring set: the root runs them in a plain group.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- The canonical script, with a `full` server. -/
def fullScript : Fake.Script :=
  { Fake.canonical with sync := .full }

/-- A diagnostic over `·` in `arrowsFile`, at its UTF-16 columns. -/
def middleDot : Diagnostic :=
  { range := { start := { line := 0, character := 10 }, stop := { line := 0, character := 11 } }
    message := "middle dot" }

/-- The canonical script, whose open of `arrowsFile` publishes `middleDot`. -/
def arrowsScript : Fake.Script :=
  { Fake.canonical with
    onOpen := fun path version text =>
      if path == arrowsFile then
        [.state .checking, .publish path (some version) #[middleDot], .state .checked]
      else Fake.canonical.onOpen path version text }

/-- Whether `request` is a start of a session in `at` of `language`. -/
def startsIn (directory language : String) : Request → Bool
  | .start _ root of => root == directory && of == language
  | _ => false

/-- The starts the fake was handed. -/
def startsOf (fake : Fake) : IO (Array Request) := do
  return (← requestsOf fake).filter (· matches .start ..)

/-- The texts of `arrowsFile` after each of the three edits of AC3. -/
def editedArrows : List String :=
  ["xa → b × c · d\n", "xa →y b × c · d\n", "zxa →y b × c · d\n"]

/-- Opens `arrowsFile` and makes AC3's three edits, each settled: `x` at its
start, `y` right after `→`, and `z` at its start. -/
def editArrows (session : Session) : IO Bool := do
  session.ask [.reload]
  opened session arrowsFile
  for (row, column, text) in [(0, 0, "x"), (0, 6, "y"), (0, 0, "z")] do
    unless ← exStepped session s!"{insertName} {row} {column} {text}" do
      return false
    settled session
  return true

/-- The reason the echo area says when the session of the Lake project stops
because `lake` cannot be started, up to the process fake's own words. -/
def childRefused : String :=
  s!"lsp: the lean server for {root} stopped: the program or the directory is not there"

/-- Opens `arrowsFile`, then runs `before` and, as the ex line, `line`, each
settled: the changes sent for `arrowsFile`, or none when the line was not
handled. -/
def editArrowsOnce (session : Session) (fake : Fake) (before : IO Unit) (line : String) :
    IO (Option (Array (Nat × Array LspApi.Change))) := do
  session.ask [.reload]
  opened session arrowsFile
  before
  unless ← exStepped session line do
    return none
  settled session
  return some (← changesSent fake arrowsFile)

/-- Whether `request` is an open of `path` at version 1 in the fake's
session `number`. -/
def opensIn (number : Nat) (path : String) : Request → Bool
  | .send of (Notice.open opened 1 _) => of == number && opened == path
  | _ => false

/-- Steps the stage piece by piece, the host's queue drained before each,
until the fake has been handed `count` starts: so what the job that asked
the last start posts once its start completes is not yet taken. Whether it
got there before nothing could move. -/
def stepToStarts (session : Session) (fake : Fake) (fakes : Stage.Fakes) (count : Nat) : IO Bool :=
  do
  for _ in [0:100000] do
    if (← startsOf fake).size ≥ count then
      return true
    unless ← session.handled do
      return false
    unless ← fakes.stepWork do
      if (← fakes.memory.size) == 0 then
        return false
  return false

/-- The checks of the language sessions through the stepped host, over
`packages`, the packages the root hands in (`Lsp.packages`). -/
def sessionChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC1: showing a .lean buffer under a Lake root starts one lake serve for the root, a second buffer of the root reuses it, and a file under no root starts nothing"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session mainFile
          opened session otherFile
          let streamed ← streamedCommands fakes
          let starts ← startsOf fake
          let opens :=
            (← requestsOf fake).filterMap fun request =>
              match request with
              | .send 1 (Notice.open path 1 _) => some path
              | _ => none
          opened session looseFile
          let streamedAfter ← streamedCommands fakes
          let startsAfter ← startsOf fake
          let sessions ← sessionsSaid session
          saw
              (streamed == #[Lsp.leanServer.command root] && starts.size == 1 &&
                starts.all (startsIn root "lean") &&
                opens == #[mainFile, otherFile] &&
                streamedAfter == streamed &&
                startsAfter.size == 1 &&
                says sessions s!"lsp-sessions: lean {root} checked (2 buffers)")
              s!"streamed {repr streamed}; starts {repr starts}; opens {opens}; after {repr streamedAfter}; sessions {sessions}" },
    { name :=
        "AC2: showing a buffer sends the session's start and then the buffer's open, which the fake's model takes while running"
      run :=
        withSessions context packages Fake.canonical fun session fake _ => do
          session.ask [.reload]
          opened session mainFile
          let requests ← requestsOf fake
          let openStage :=
            (← fake.log).findSome? fun (request, state, _) =>
              match request with
              | .send _ (.open ..) => some state.stage
              | _ => none
          let replayed ← replays fake
          let shape :=
            match requests.toList with
            | [.start _ directory "lean", .send 1 (Notice.open path 1 text)] =>
              directory == root && path == mainFile && text == Contract.text
            | _ => false
          saw (shape && openStage == some .running && replayed)
              s!"requests {repr requests}; stage {repr openStage}; replayed {replayed}" },
    { name :=
        "AC3: each edit sends one change, its version one more, of edits in UTF-16 code units, which a server's applying in sequence makes the buffer's text"
      run :=
        withSessions context packages Fake.canonical fun session fake _ => do
          unless ← editArrows session do
            return false
          let changes ← changesSent fake arrowsFile
          let texts :=
            (changes.foldl
                (fun (text, applied) (_, list) =>
                  let next := applyChanges .utf16 text list
                  (next, applied.push next))
                (arrowsText, (#[] : Array String))).2
          let replayed ← replays fake
          saw
              (changes.map (·.1) == #[2, 3, 4] &&
                changes.all (fun (_, list) => !list.isEmpty && list.all (· matches .edit ..)) &&
                texts.toList == editedArrows &&
                (changes[1]?.map (·.2)) ==
                  some
                    #[.edit
                        { start := { line := 0, character := 4 },
                          stop := { line := 0, character := 4 } }
                        "y"] &&
                replayed)
              s!"changes {repr changes}; texts {texts}" },
    { name := "AC3: a full server is sent each change as one whole text, the buffer's"
      run :=
        withSessions context packages fullScript fun session fake _ => do
          unless ← editArrows session do
            return false
          let changes ← changesSent fake arrowsFile
          saw
              (changes.map (·.1) == #[2, 3, 4] &&
                (changes.map (·.2)).toList == editedArrows.map fun text => #[.whole text])
              s!"changes {repr changes}" },
    { name :=
        "AC4: a diagnostic over · in a line holding →, × and ·, at its UTF-16 columns, arrives at the byte offset of ·, in the revision of the version reported"
      run :=
        withSessions context packages arrowsScript fun session _ _ => do
          session.ask [.reload]
          opened session arrowsFile
          let probed ← probe session
          saw
              (says probed "diagnostics 0 [13-15 error middle dot]; revision 0" &&
                says probed s!"session lean {root} checked -")
              s!"probe {probed}" },
    { name :=
        "AC5 and AC6: closing a session's last buffer sends its close and then the session's end, and once the close is done the session's child has ended and nothing is followed"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session mainFile
          let killedBefore ← killedChildren fakes
          session.ask [.run BuffersApi.closeName]
          settled session
          let requests ← requestsOf fake
          let tail := requests.extract (requests.size - 2) requests.size
          let replayed ← replays fake
          let killed ← killedChildren fakes
          let model ← fakes.services.processes.model
          let quiescent ← fake.quiescent
          let sessions ← sessionsSaid session
          saw
              (tail == #[.send 1 (.close mainFile), Request.end 1] && replayed &&
                killedBefore.isEmpty &&
                killed.size == 1 &&
                model.killed == #[leanChild.command] &&
                model.children.isEmpty &&
                quiescent &&
                says sessions "lsp-sessions: none")
              s!"requests {repr requests}; replayed {replayed}; killed {killed}; model killed {repr model.killed}; quiescent {quiescent}; sessions {sessions}" },
    { name := "AC7: cancelling a session's job ends its child and withdraws its next"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session mainFile
          let parked := !(← fake.quiescent)
          unless ← exStepped session s!"{cancelName} lean {root}" do
            return false
          let killed ← killedChildren fakes
          let model ← fakes.services.processes.model
          let quiescent ← fake.quiescent
          saw
              (parked && killed.size == 1 && model.killed == #[leanChild.command] &&
                model.children.isEmpty &&
                quiescent)
              s!"parked {parked}; killed {killed}; model killed {repr model.killed}; quiescent {quiescent}" },
    { name :=
        "AC8: a session whose child crashes is restarted: a second start in the root, the buffer opened again at version 1, and the first child ended"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session mainFile
          crash session fake 1
          let starts ← startsOf fake
          let reopened :=
            (← requestsOf fake).any fun request =>
              match request with
              | .send 2 (Notice.open path 1 _) => path == mainFile
              | _ => false
          let streamed ← streamedCommands fakes
          let model ← fakes.services.processes.model
          saw
              (starts.size == 2 && starts.all (startsIn root "lean") && reopened &&
                streamed == #[leanChild.command, leanChild.command] &&
                model.killed == #[leanChild.command] &&
                model.children.size == 1)
              s!"starts {repr starts}; reopened {reopened}; streamed {repr streamed}; killed {repr model.killed}" },
    { name :=
        "AC8: reaching checked resets the crash count, so three crashes each checked between start a fourth run"
      run :=
        withSessions context packages Fake.canonical fun session fake _ => do
          session.ask [.reload]
          opened session mainFile
          for number in [1, 2, 3] do
            crash session fake number
          let starts ← startsOf fake
          let probed ← probe session
          saw (starts.size == 4 && says probed s!"session lean {root} checked -")
              s!"starts {repr starts}; probe {probed}" },
    { name :=
        "AC9: after a third crash in a row the session stays stopped, and the echo area shows why exactly once"
      run :=
        withSessions context packages unchecked fun session fake _ => do
          session.ask [.reload]
          opened session mainFile
          crash session fake 1
          crash session fake 2
          fake.serverSends 3 [.exit 1]
          session.step
          let reason := s!"lsp: the lean server for {root} stopped: the language server exited 1"
          let said ← session.echo
          settled session
          let starts ← startsOf fake
          let toThird (requests : Array Request) : Nat :=
            (requests.filter fun request => request matches .send 3 _).size
          let sentThird := toThird (← requestsOf fake)
          let probed ← probe session
          -- Every later scene: a command that clears the echo area, a
          -- second buffer of the root, an edit, and the clock moving.
          session.ask [.run noopName]
          let cleared ← session.echo
          opened session otherFile
          let afterOpen ← session.echo
          unless ← exStepped session s!"{insertName} 0 0 x" do
            return false
          let afterEdit ← session.echo
          session.clock.advance 1000
          session.step
          let afterClock ← session.echo
          let startsAfter ← startsOf fake
          let sentThirdAfter := toThird (← requestsOf fake)
          let otherProbe ← probe session
          saw
              ((said.splitOn reason).length == 2 && starts.size == 3 &&
                says probed s!"session lean {root} stopped the language server exited 1" &&
                !says cleared reason &&
                !says afterOpen reason &&
                !says afterEdit reason &&
                !says afterClock reason &&
                startsAfter.size == 3 &&
                sentThirdAfter == sentThird &&
                says otherProbe s!"session lean {root} stopped the language server exited 1")
              s!"said {said}; starts {repr starts}; probe {probed}; cleared {cleared}; after open {afterOpen}; after edit {afterEdit}; after clock {afterClock}; starts after {startsAfter.size}; sent {sentThird} then {sentThirdAfter}; other {otherProbe}" },
    { name :=
        "AC10: a later registration of a server for a new language starts its own command, in its own root, for that language's buffers"
      run :=
        withSessions context packages Fake.canonical (extra := #[tomlPackage])
          fun session fake fakes => do
          session.ask [.reload]
          opened session notesFile
          let streamed ← streamedCommands fakes
          let starts ← startsOf fake
          let sessions ← sessionsSaid session
          saw
              (streamed == #[tomlChild.command] && starts.size == 1 &&
                starts.all (startsIn tomlRoot "toml") &&
                says sessions s!"lsp-sessions: toml {tomlRoot} checked (1 buffer)")
              s!"streamed {repr streamed}; starts {repr starts}; sessions {sessions}" },
    { name :=
        "A save sends the saved document's save after the change of an edit no publish has synced, made by a Saved value registered before lsp's, and for the buffer saved alone of a session of two"
      run :=
        withSessions context packages Fake.canonical (first := #[stampPackage])
          fun session fake _ => do
          session.ask [.reload]
          opened session otherFile
          opened session mainFile
          session.ask [.run FilesApi.saveName]
          settled session
          let requests ← requestsOf fake
          let tail := requests.extract (requests.size - 2) requests.size
          let stamped : LspApi.Change :=
            .edit { start := { line := 0, character := 0 }, stop := { line := 0, character := 0 } }
              stampText
          let saves := requests.filter fun request => request matches .send _ (.save _)
          let replayed ← replays fake
          saw
              (tail == #[.send 1 (.change mainFile 2 #[stamped]), .send 1 (.save mainFile)] &&
                saves.size == 1 &&
                replayed)
              s!"requests {repr requests}; replayed {replayed}" },
    { name :=
        "A session whose server's program cannot be started is tried once and stopped at once, and the echo area says why exactly once"
      run :=
        withSessions context packages Fake.canonical (streams := #[tomlChild])
          fun session fake fakes => do
          session.ask [.reload, .open mainFile]
          session.step
          let said ← session.echo
          settled session
          let probed ← probe session
          session.ask [.run noopName]
          let cleared ← session.echo
          opened session otherFile
          let afterOpen ← session.echo
          session.clock.advance 1000
          session.step
          let afterClock ← session.echo
          let streamed ← streamedCommands fakes
          let requests ← requestsOf fake
          let otherProbe ← probe session
          saw
              ((said.splitOn childRefused).length == 2 && streamed == #[leanChild.command] &&
                requests.isEmpty &&
                says probed
                  s!"session lean {root} stopped the program or the directory is not there" &&
                !says cleared childRefused &&
                !says afterOpen childRefused &&
                !says afterClock childRefused &&
                says otherProbe s!"session lean {root} stopped")
              s!"said {said}; streamed {repr streamed}; requests {repr requests}; probe {probed}; cleared {cleared}; after open {afterOpen}; after clock {afterClock}; other {otherProbe}" },
    { name :=
        "A buffer of a language no server is registered for, under a root another server's markers name, starts nothing"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session s!"{root}/lakefile.toml"
          let streamed ← streamedCommands fakes
          let requests ← requestsOf fake
          let probed ← probe session
          let sessions ← sessionsSaid session
          saw
              (streamed.isEmpty && requests.isEmpty && says probed "probe: session -;" &&
                says sessions "lsp-sessions: none")
              s!"streamed {repr streamed}; requests {repr requests}; probe {probed}; sessions {sessions}" },
    { name :=
        "An edit whose patch the edit log refuses, forgotten, is sent as one whole text, the buffer's"
      run :=
        withSessions context packages Fake.canonical fun session fake _ => do
          let some changes ←
            editArrowsOnce session fake (pure ()) s!"{insertForgottenName} 0 0 x" | return false
          let replayed ← replays fake
          saw (changes == #[(2, #[.whole "xa → b × c · d\n"])] && replayed)
              s!"changes {repr changes}; replayed {replayed}" },
    { name :=
        "An edit whose last version's snapshot is gone is sent as one whole text, the buffer's"
      run :=
        withSessions context packages Fake.canonical fun session fake _ => do
          let some changes ←
            editArrowsOnce session fake (session.ask [.run releaseSentName])
                s!"{insertName} 0 0 x" | return false
          let replayed ← replays fake
          saw (changes == #[(2, #[.whole "xa → b × c · d\n"])] && replayed)
              s!"changes {repr changes}; replayed {replayed}" },
    { name :=
        "lsp-restart: a stopped session restarts, its documents reopened at version 1, and its crash count starts at 0"
      run :=
        withSessions context packages unchecked fun session fake _ => do
          session.ask [.reload]
          opened session mainFile
          opened session otherFile
          crash session fake 1
          crash session fake 2
          fake.serverSends 3 [.exit 1]
          settled session
          let stopped ← probe session
          unless ← exStepped session Lsp.Session.restartName do
            return false
          settled session
          let starts ← startsOf fake
          let requests ← requestsOf fake
          let reopened := [mainFile, otherFile].all fun path => requests.any (opensIn 4 path)
          let probed ← probe session
          crash session fake 4
          crash session fake 5
          let crashed ← probe session
          let startsCrashed ← startsOf fake
          fake.serverSends 6 [.exit 1]
          settled session
          let said ← session.echo
          let startsAfter ← startsOf fake
          saw
              (says stopped s!"session lean {root} stopped" && starts.size == 4 &&
                starts.all (startsIn root "lean") &&
                reopened &&
                says probed s!"session lean {root} checking -" &&
                startsCrashed.size == 6 &&
                !says crashed "stopped" &&
                says said
                  s!"lsp: the lean server for {root} stopped: the language server exited 1" &&
                startsAfter.size == 6)
              s!"stopped {stopped}; starts {repr starts}; reopened {reopened}; probe {probed}; crashed {crashed}; starts crashed {startsCrashed.size}; said {said}; starts after {startsAfter.size}" },
    { name :=
        "lsp-restart: a running session's run is ended, its child with it, and a new run started that reopens its document"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session mainFile
          let toFirst (requests : Array Request) : Nat :=
            (requests.filter fun request => request matches .send 1 _ | .end 1).size
          let sentFirst := toFirst (← requestsOf fake)
          unless ← exStepped session Lsp.Session.restartName do
            return false
          let said ← session.echo
          settled session
          let starts ← startsOf fake
          let requests ← requestsOf fake
          let streamed ← streamedCommands fakes
          let model ← fakes.services.processes.model
          let probed ← probe session
          saw
              (starts.size == 2 && starts.all (startsIn root "lean") &&
                streamed == #[leanChild.command, leanChild.command] &&
                model.killed == #[leanChild.command] &&
                model.children.size == 1 &&
                requests.any (opensIn 2 mainFile) &&
                toFirst requests == sentFirst &&
                says probed s!"session lean {root} checked -" &&
                says said s!"lsp-restart: restarting the lean server for {root}")
              s!"starts {repr starts}; requests {repr requests}; streamed {repr streamed}; killed {repr model.killed}; probe {probed}; said {said}" },
    { name :=
        "lsp-restart: a starting session, whose start the service took, is ended and a new run started, the old run's start ignored"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload, .open mainFile]
          unless ← stepToStarts session fake fakes 1 do
            return false
          sendEx session Lsp.Session.restartName
          unless ← session.handled do
            return false
          session.step
          settled session
          let starts ← startsOf fake
          let requests ← requestsOf fake
          let streamed ← streamedCommands fakes
          let model ← fakes.services.processes.model
          let probed ← probe session
          saw
              (starts.size == 2 && starts.all (startsIn root "lean") &&
                (requests.filter (opensIn 2 mainFile)).size == 1 &&
                !requests.any (opensIn 1 mainFile) &&
                streamed == #[leanChild.command, leanChild.command] &&
                model.killed == #[leanChild.command] &&
                says probed s!"session lean {root} checked -")
              s!"starts {repr starts}; requests {repr requests}; streamed {repr streamed}; killed {repr model.killed}; probe {probed}" },
    { name := "lsp-restart: a buffer with no session says so, and starts nothing"
      run :=
        withSessions context packages Fake.canonical fun session fake fakes => do
          session.ask [.reload]
          opened session looseFile
          unless ← exStepped session Lsp.Session.restartName do
            return false
          let said ← session.echo
          let starts ← startsOf fake
          let streamed ← streamedCommands fakes
          saw
              (says said "lsp-restart: no language server for this buffer" && starts.isEmpty &&
                streamed.isEmpty)
              s!"said {said}; starts {repr starts}; streamed {repr streamed}" }]

end LspTest.Linked
