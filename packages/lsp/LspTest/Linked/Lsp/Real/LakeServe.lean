import Editor.Job.Fake
import Editor.Job.Runner
import Editor.RealHost
import Editor.Test.AtPoint
import Editor.Test.Jobs
import Editor.Test.Linked.Host
import Editor.Test.Linked.Jobs
import Editor.Test.Linked.Keys
import Editor.Test.Linked.Services
import Editor.Test.Models
import Lsp.Diagnostics.Shown
import Lsp.Positions
import Lsp.Real
import LspTest.Check
import LspTest.Linked.Support.Scene
import LspTest.Linked.Support.Stage

/-!
# Linked tests: lsp's library on the real `lake serve`

lsp's library, loaded from where the build staged it and reached only
through the glue's table, as the job runner's package service, given the
package services the program's edge builds from lsp's packages
(`Editor.Headless.packageServices Lsp.packages`, which the linked test's
root hands in, as only the root may import the headless host), over the
linked test kit's real services and the completion pump running over their
table. The server is the toolchain's own `lake serve`
(`<sysroot>/bin/lake`, the sysroot the linked test is handed), a real
child of the core's process service that the library takes over through
the package runtime, run as a consumer runs one, through `lsp-api`'s job
wrappers alone.

- **Its project** is a copy of the fixture Lake project checked in at
  `tests/lake-project/` (`lakefile.toml` named `lsp-fixture`,
  `Main.lean`, `def x : Nat := "a"`, one type error on line 0,
  `Eval.lean`, `Hover.lean` and `Complete.lean`, below), in a
  temporary directory of the check's own, its path resolved
  (`IO.FS.realPath`) so the paths the crate sends are the ones the server
  echoes: `lake serve` writes `lake-manifest.json` and `.lake/` into the
  project it serves, so it never serves the one in the repository.
- **The session job** starts the session with `LspApi.Job.start` of a
  server of the language `lean` in that directory, opens `Main.lean` at
  version 1 with its text, and loops on `next`, posting each event, until
  the session's state is `checked` after a diagnostics event of
  `Main.lean`; then it ends the session and loops on `next` until its last
  event.
- **A second check** opens `Eval.lean` (`def three := 1 + 2`, a blank line,
  `#eval three`) the same way: some diagnostics event of it at version 1
  holds one information item whose range starts at line 2, the `#eval`'s,
  and whose message is `3`; that item, converted against the file's text
  (`Lsp.Positions.offsetOf`) and placed by the drawing rule
  (`Lsp.Diagnostics.Shown.layerFor`), is a `diagnostic-info` span on that
  row with one mark there, `i` in `diagnostic-mark.info`; and the session
  ends `shutDown`. The underline's dotted style is the theme's, held by the
  shipped themes' checks.
- **A third check** is the editor's own path, end to end: a host stepped
  on the check's thread over the stage of
  `LspTest/Linked/Support/Stage.lean`, whose jobs run on Lean's pool over
  the real services (`withLakeHost`: the library's file service, the
  services' timers and process service, and the package services the edge
  builds, so its session is lsp's library on the real `lake serve`), with
  a package registering `lakeServer` after lsp's, so the toolchain's server
  wins. It opens `Hover.lean` (`def total : Nat := Array.foldl (· + ·) 0
  #[1, 2, 3]`), reads the session's state until it is `checked`, puts the
  cursor at byte 27, inside `foldl` (row 0, character 27, ASCII up to
  there), presses `K` and reads the scene until a second view opens:
  `lsp-hover` asked the server, `lsp-events` handed the answer to the
  hover's verdict and the float opened. The float's view holds
  `Array.foldl` and `(init : β)`, its signature, its decorations hold
  `text.code-block`, and the stage's float probe says it is beside the
  cursor. Each read is made again only at a post to the host's queue
  (`lakeShown`), an event, never after a time. It meets phase 8's
  criterion on the real server.
- **A fourth check** is completion at point on the same host, handed the
  kit's at-point package (`Editor.Test.AtPoint.package`) and the stage's
  at-point probe (`atPointProbePackage`) too. It opens `Complete.lean`
  (`def y := Array.fo`), reads the session's state until it is `checked`,
  puts the cursor at byte 17, after `Array.fo`, runs `at-point-complete`,
  and reads the probe until the session at point of the source `lsp`
  lists `foldl` with a kind's word (AC7 of the completion-at-cursor
  roadmap's phase 4). It then runs `test-at-point-choose-foldl`, a request
  with no argument, since a prompt would close the session, and reads the
  probe until the chosen `foldl` holds documentation, which Lean's server
  sends only in its answer to `completionItem/resolve`: the reconciler
  asked it, the server answered, and the answer filled the candidate in
  (AC8). It then reads the stage's floats probe (`test-at-point-floats`)
  with the scene of the same step until the documentation's float lies
  beside the list's and holds the start of `foldl`'s documentation
  (`foldlDocumentationStart`), and a view of that scene other than the
  window's and the list's holds it: the documentation float of
  completion-at-cursor phase 5 (AC7) on the real server. Every ordering it leans on is pinned elsewhere: the stale rule
  and the two steps of delivery on the stepped host over the fake
  (`LspTest/Linked/Lsp/Completion.lean`), the withdrawals by the
  protocol's model (`LspApiTest/Protocol.lean`), and the shapes by the
  fixtures `completion.jsonl` and `resolve.jsonl`.
- **What must hold** of the first: the start answers the encoding UTF-16, which Lean's
  server leaves to the protocol's default; some diagnostics event of
  `Main.lean` at version 1 holds one diagnostic, an error, whose range
  starts at line 0; the session's last event is `ended .shutDown`, so the
  server exited 0 after `exit`; and once the job has ended, the runner's
  flushes of the service `lsp` and of the process service complete, so
  the library and the process service have finished what was handed to
  them.

Each wait is on an event (the job's outcome, a flush's end, a post to the
host's queue), the kit's patience or the host's guard a hang guard. What the crate makes of each message is pinned by
its fixtures (`rust/tests/replay.rs`), which reproduce this server's shapes;
this check shows the crate and the server the toolchain ships agree.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.LspTest.Linked.Lsp.Real.LakeServe : Editor.WiringSet :=
  .wiring "lsp's library on the real lake serve, through the process service"
    "only the real server shows that the crate's exchange, notices and reading of lake serve's diagnostics, $/lean/fileProgress, hovers, completions, their resolves and the documentation float agree with the server the toolchain ships"

namespace LspTest.Linked

open Editor
open Editor.Test

/-- The name of the command the session job posts each event to. -/
def lakeRecordName : String :=
  "lsp-test-record"

/-- Posts `word` to the record command. -/
def lakeRecord (word : String) : JobM Unit :=
  post { command := lakeRecordName, arguments := [.str word] }

/-- The fixture project's files, copied into each check's directory. -/
def projectFiles : List String :=
  ["lakefile.toml", "Main.lean", "Eval.lean", "Hover.lean", "Complete.lean"]

/-- The document the session opens, in the project at `directory`. -/
def mainOf (directory : String) : String :=
  s!"{directory}/Main.lean"

/-- The server the check starts: the toolchain's `lake serve` under
`sysroot`, of the language `lean`. -/
def lakeServer (sysroot : String) : LspApi.Server :=
  { language := "lean", program := s!"{sysroot}/bin/lake", arguments := #["serve"]
    root := { markers := #["lakefile.toml"] } }

/-- An event in a few words, as the session job posts it: a diagnostics
event's path, version, count and its first item's severity and start
line. -/
def lakeSaid : LspApi.Event → String
  | .diagnostics path version _ items =>
    let first :=
      match items[0]? with
      | some item => s!" {repr item.severity} {item.range.start.line}"
      | none => ""
    s!"diagnostics {path} {repr version} {items.size}{first}"
  | .hover request .. => s!"hover {request}"
  | .completion ticket _ answer => s!"completion {ticket} {answer.items.size}"
  | .resolved ticket _ => s!"resolved {ticket}"
  | .state .checking => "state checking"
  | .state .checked => "state checked"
  | .ended why => s!"ended {repr why}"

/-- Each item of a diagnostics event in a few words, as the session job posts
them after the event: `item <path> <version> <severity> <start line>
<start character> <stop line> <stop character> <message>`, the message's
line breaks as `\n`. -/
def lakeItems : LspApi.Event → Array String
  | .diagnostics path version _ items =>
    items.map fun item =>
      let range := item.range
      s!"item {path} {repr version} {Lsp.Reported.severityWord item.severity} {range.start.line} {range.start.character} {range.stop.line} {range.stop.character} {item.message.replace "\n" "\\n"}"
  | _ => #[]

/-- The diagnostic an item's words say (`lakeItems`), of `path` at `version`,
if they say one. -/
def lakeItemOf (path : String) (version : Option Nat) (words : String) : Option LspApi.Diagnostic :=
  do
  let head := s!"item {path} {repr version} "
  guard (words.startsWith head)
  match ((words.drop head.length).toString.splitOn " ") with
  | severity :: startLine :: startCharacter :: stopLine :: stopCharacter :: message =>
    let severity ← Lsp.Reported.severity? severity
    return {
        range :=
          { start := { line := ← startLine.toNat?, character := ← startCharacter.toNat? }
            stop := { line := ← stopLine.toNat?, character := ← stopCharacter.toNat? } }
        severity, message := (" ".intercalate message).replace "\\n" "\n" }
  | _ =>
    none

/-- Whether `event` is a diagnostics event of `path`. -/
def isDiagnosticsOf (path : String) : LspApi.Event → Bool
  | .diagnostics of .. => of == path
  | _ => false

/-- Loops on the session's `next`, posting each event, at most `budget`
times, until `stop` holds of what was seen: whether it did. -/
def lakeUntil (session : Nat) (stop : Array LspApi.Event → Bool) (budget : Nat) :
    StateT (Array LspApi.Event) JobM Bool := do
  for _ in [0:budget] do
    match ← (LspApi.Job.next session : JobM _) with
    | .error refusal =>
      lakeRecord s!"refused {refusal.describe}"
      return false
    | .ok batch =>
      for event in batch.events do
        lakeRecord (lakeSaid event)
        for words in lakeItems event do
          lakeRecord words
      modify (· ++ batch.events)
      if stop (← get) then
        return true
  return false

/-- Whether `seen` holds a diagnostics event of `path` followed, then or
later, by the state `checked`. -/
def checkedAfterDiagnostics (path : String) (seen : Array LspApi.Event) : Bool :=
  match seen.findIdx? (isDiagnosticsOf path) with
  | some index => (seen.extract index seen.size).any (· == .state .checked)
  | none => false

/-- The session job: starts the session of `server` in `directory`, opens
`path` at version 1 with `text`, loops until it is checked after its
diagnostics, runs `checked` on the session, then ends the session and
loops until its last event: whether every step was answered. -/
def lakeWork (server : LspApi.Server) (directory path text : String)
    (checked : Nat → JobM Bool := fun _ => pure true) : JobM Bool := do
  match ← LspApi.Job.start server directory with
  | .error refusal =>
    lakeRecord s!"refused {refusal.describe}"
    return false
  | .ok started =>
    lakeRecord s!"started {repr started.encoding}"
    match ← LspApi.Job.send started.session (.open path 1 text) with
    | .error refusal =>
      lakeRecord s!"refused {refusal.describe}"
      return false
    | .ok _ =>
      let (diagnosed, _) ← (lakeUntil started.session (checkedAfterDiagnostics path) 1024).run #[]
      let after ← checked started.session
      let ended ← LspApi.Job.end started.session
      let (last, _) ← (lakeUntil started.session (·.any (· matches .ended _)) 1024).run #[]
      return diagnosed && after && ended.toOption.isSome && last

/-- What the session job posted, oldest first. -/
def lakePosts (words : IO.Ref (Array String)) (invocation : Invocation) : BaseIO Unit := do
  let [.str word] := invocation.arguments | return
  words.modify (·.push word)

/-- How the job behind `handle` ended, waited for on its outcome, the kit's
patience a hang guard; its value read back. -/
def lakeEndedOf (handle : Job.Handle) : IO (Job.Outcome Bool) := do
  discard <| Editor.Test.Linked.hangGuarded "the session job's end" handle.finishedRan.result?
  match (← handle.outcome?).map texts with
  | some (.finished values) =>
    return .finished (values == #["true"])
  | some (.failed message) =>
    return .failed message
  | _ =>
    return .cancelled

/-- Copies the fixture project `tests/lake-project/`, from the package's
directory, where the linked test runs, into `directory`, and gives the
copy's path resolved. -/
def copyProject (directory : System.FilePath) : IO String := do
  for name in projectFiles do
    IO.FS.writeFile (directory / name)
        (← IO.FS.readFile (("tests" : System.FilePath) / "lake-project" / name))
  return (← IO.FS.realPath directory).toString

/-- A package that registers `lakeServer` under `sysroot`, after lsp's, so
the toolchain's `lake serve` is the server of `lean` its sessions start
(`LspApi.Server.choose`, the latest registered winning). -/
def lakeServerPackage (sysroot : String) : Package :=
  { name := "lsp-test-lake", setup := Extension.add (lakeServer sysroot) }

/-- The mark of `withLakeHost`: it hands a host the library's real
services (`Editor/RealHost.lean`). -/
def withLakeHost.realHost : RealHost :=
  .service

/-- Runs `check` against a host stepped on the check's thread over the
stage of `LspTest/Linked/Support/Stage.lean` (`stagePackages packages
extra`), made over `services`' table of waits, whose pump is running, and
whose jobs run on Lean's pool over real services: the library's file
service over the stage's own snapshots, `services`' timers and process
service, and the package services `crates`, the edge's for lsp's packages.
So a session is lsp's library on a real child. Its clock and watches are
the stage's fakes, which nothing here waits on. -/
def withLakeHost (context : Editor.Test.Linked.HostContext) (services : Editor.Test.Linked.Services)
    (crates : Job.PackageServices) (packages extra : Array Package)
    (check : Editor.Test.Linked.Session → IO Bool) : IO Bool := do
  let stage ←
    Editor.Test.Linked.Stage.new context context.elaborator (Editor.Test.Linked.memorySource [])
        { packages := stagePackages packages extra } (waits := some services.completions)
  let collaborators := stage.collaborators
  let stage :=
    { stage with
      realServices := true
      collaborators :=
        { collaborators with
          services :=
            { collaborators.services with
              timers := services.jobs.timers
              files :=
                Job.realFiles services.completions collaborators.published.reader collaborators.held
              processes := services.jobs.processes, packages := crates } } }
  Editor.Test.Linked.onStage stage fun drive stage =>
      check (Editor.Test.Linked.Session.ofStage drive "/" stage)

/-- A read of the host by `lakeShown`: the requests that ask the host to
print what is read, and what is read of the lines it printed for them. -/
structure LakeRead (α : Type) where
  /-- The requests, sent in order. -/
  requests : List Headless.Request
  /-- What is read of the lines the host printed once they were handled. -/
  extract : Array String → α

/-- The echo area's text in the last scene line of `lines`, quoted as the
scene line has it (as `Session.scene` reads it), or `""` with none. -/
def lakeEcho (lines : Array String) : String :=
  match (lines.filter (·.startsWith "scene ")).back?.map (·.splitOn ", echo padding ") with
  | some (head :: _) =>
    match head.splitOn ", echo " with
    | _ :: rest => ", echo ".intercalate rest
    | [] => ""
  | _ => ""

/-- The echo area's text after the command `name` runs, read by
`lakeShown`. -/
def lakeEchoOf (name : String) : LakeRead String :=
  { requests := [.run name, .scene], extract := lakeEcho }

/-- The scene's view lines, read by `lakeShown`. -/
def lakeViews : LakeRead (Array String) :=
  { requests := [.scene], extract := (·.filter (·.startsWith "view ")) }

/-- What the stage's `test-at-point-floats` says of the session at point's
floats (`atPointFloatsWords`), and the view lines of the scene of the same
step, read by `lakeShown`. -/
def lakeFloats : LakeRead (String × Array String) :=
  { requests := [.run atPointFloatsName, .scene]
    extract := fun lines => (lakeEcho lines, lines.filter (·.startsWith "view ")) }

/-- The start of the documentation of `Array.foldl` the toolchain's server
sends in its answer to `completionItem/resolve`. -/
def foldlDocumentationStart : String :=
  "Folds a function over an array"

/-- Reads `read` of the host stepped on the check's thread over real
services, and again at each post to its queue, until `done` holds of what it
read: whether it did, and what it read last. Each read sends its requests,
waits until the host has handled them, and reads what it printed; the next
is made only once a post has come since the requests were sent, an event,
never after a time; at most `budget` reads.

The wait is armed once the read's requests are on the queue and before they
are handled: a post that lands behind them is handled after them, so what
they printed does not show it, and it ends the wait, so the next read does.
Armed before the requests, the read's own would end it, a read at every
turn; armed after the handling, such a post would be missed and the wait
run to its guard. -/
def lakeShown {α : Type} [Inhabited α] (session : Editor.Test.Linked.Session) (read : LakeRead α)
    (done : α → Bool) (budget : Nat := 100000) : IO (Bool × α) := do
  let some queue := session.queue | return (false, default)
  let mut seen := default
  for _ in [0:budget] do
    let before := (← session.output.get).size
    for request in read.requests do
      session.send request
    let arrived ← queue.arrived
    session.ask []
    seen := read.extract ((← session.output.get).extract before)
    if done seen then
      return (true, seen)
    -- hang guard: the next post to the host's queue since the requests
    -- were sent; only a hang reaches the bound.
    if (← Job.awaitWithin Editor.Test.Linked.hangGuard arrived).isNone then
      return (false, seen)
  return (false, seen)

/-- The checks of the crate on the real `lake serve` under `context`'s
sysroot, over `services`, whose pump is running, the package services
`crates`, the edge's for lsp's packages (`Editor.Headless.packageServices`),
and `packages`, lsp's (`Lsp.packages`), which the linked test's root hands
in. -/
def lakeServeChecks (context : Editor.Test.Linked.HostContext)
    (services : Editor.Test.Linked.Services) (crates : Job.PackageServices)
    (packages : Array Package) : List Check :=
  let sysroot := context.sysroot
  [{  name :=
        "the real crate on lake serve, through the process service: a didOpen of a file with one type error is answered by a diagnostics event holding that error at its line, and the end shuts the server down"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.processes]) fun temporary => do
          let directory ← copyProject temporary
          let path := mainOf directory
          let text ← IO.FS.readFile path
          let recorder ← Job.FakeRecorder.new
          let runner : Job.Services :=
            { services.jobs with
              packages := crates, recorder := recorder.recorder }
          let words ← IO.mkRef #[]
          let session ←
            Job.spawn runner (reporting fun _ => lakeWork (lakeServer sysroot) directory path text)
                (pure ()) (posted := lakePosts words)
          let ended ← lakeEndedOf session
          -- Each flush is waited for on its own end, the kit's patience a
          -- hang guard: the crate and the process service have finished
          -- what was handed to them.
          let crate ←
            Job.awaitWithin Editor.Test.Linked.patience
                (← runner.flushed (.package LspApi.serviceName))
          let processes ← Job.awaitWithin Editor.Test.Linked.patience (← runner.flushed .processes)
          let words ← words.get
          let started := words[0]? == some s!"started {repr LspApi.Encoding.utf16}"
          let error := s!"diagnostics {path} {repr (some 1)} 1 {repr LspApi.Severity.error} 0"
          let diagnosed := words.contains error
          let shutDown := words.back? == some s!"ended {repr LspApi.Stop.shutDown}"
          saw
              (ended == .finished true && started && diagnosed && shutDown &&
                crate == some .completed &&
                processes == some .completed)
              s!"ended {repr ended}, posts {words}, the flushes {repr crate} and {repr processes}" },
    { name :=
        "a session on the real lake serve reports an #eval's value as information on its line, which lsp draws in diagnostic-info with an i mark on that row"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.processes]) fun temporary => do
          let directory ← copyProject temporary
          let path := s!"{directory}/Eval.lean"
          let text ← IO.FS.readFile path
          let recorder ← Job.FakeRecorder.new
          let runner : Job.Services :=
            { services.jobs with
              packages := crates, recorder := recorder.recorder }
          let words ← IO.mkRef #[]
          let session ←
            Job.spawn runner (reporting fun _ => lakeWork (lakeServer sysroot) directory path text)
                (pure ()) (posted := lakePosts words)
          let ended ← lakeEndedOf session
          let words ← words.get
          let items := words.filterMap (lakeItemOf path (some 1))
          let information :=
            items.filter fun item =>
              item.severity == .information && item.range.start.line == 2 &&
                item.message.trimAscii.toString == "3"
          -- The real server's item, converted against the file's text and
          -- placed by the drawing rule.
          let drawn :=
            onTextModel do
              let snapshot ← (← createText text).snapshot
              let converted ←
                information.mapM fun item => do
                    let start ← Lsp.Positions.offsetOf snapshot .utf16 item.range.start
                    let stop ← Lsp.Positions.offsetOf snapshot .utf16 item.range.stop
                    return ({ start, stop, severity := item.severity, message := item.message } :
                        Lsp.Reported.Item)
              Lsp.Diagnostics.Shown.layerFor snapshot { revision := 0, items := converted }
          let rowTwo :=
            ((text.splitOn "\n").take 2).foldl (fun offset line => offset + line.utf8ByteSize + 1) 0
          let shown :=
            drawn.any fun layer =>
              layer.spans.size == 1 &&
                layer.spans.all
                  (fun span => span.face.name == "diagnostic-info" && span.start == rowTwo) &&
                layer.marks.map (fun mark => (mark.text, mark.face.name, mark.start)) ==
                  #[("i", "diagnostic-mark.info", rowTwo)]
          let shutDown := words.back? == some s!"ended {repr LspApi.Stop.shutDown}"
          saw (ended == .finished true && information.size == 1 && shown && shutDown)
              s!"ended {repr ended}, posts {words}, drawn {repr drawn}" },
    { name :=
        "K on Array.foldl, on a host whose session is the real lake serve, floats its signature beside the cursor in text.code-block"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.files, .processes])
          fun temporary => do
          let directory ← copyProject temporary
          let path := s!"{directory}/Hover.lean"
          withLakeHost context services crates packages #[lakeServerPackage sysroot] fun session =>
              do
              session.resize shownFrame.1 shownFrame.2
              session.ask [.reload, .open path]
              let (checked, state) ←
                lakeShown session (lakeEchoOf probeName)
                    (says · s!"session lean {directory} checked")
              unless checked do
                return ← saw false s!"the session was never checked: {state}"
              -- Inside `foldl`, which starts at byte 25 of `def total : Nat :=
              -- Array.foldl …`, ASCII up to there.
              sendEx session s!"{gotoName} 27"
              unless ← session.settle do
                return false
              session.pressKeys (Editor.Test.Linked.keysOf "K")
              let (floated, views) ← lakeShown session lakeViews (·.size == 2)
              let float := views[1]?.getD ""
              let decorations := lineOf (← session.sceneLines) s!"decorations {floatId views}: "
              let probed ← floatProbe session
              saw
                  (floated && says float "Array.foldl" && says float "(init : β)" &&
                    says decorations s!"{Editor.Markdown.Fenced.codeFace.name} " &&
                    says probed "buffer yes; minors [lsp-float]; kept yes; at 0 27; beside yes")
                  s!"state {state}; views {views}; {decorations}; probe {probed}" },
    { name :=
        "at-point-complete after Array.fo, on a host whose session is the real lake serve, lists foldl with a kind, and foldl once chosen gets its documentation and shows it in a float beside the list"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.files, .processes])
          fun temporary => do
          let directory ← copyProject temporary
          let path := s!"{directory}/Complete.lean"
          withLakeHost context services crates packages
              #[lakeServerPackage sysroot, Editor.Test.AtPoint.package, atPointProbePackage]
              fun session => do
              session.resize shownFrame.1 shownFrame.2
              session.ask [.reload, .open path]
              let (checked, state) ←
                lakeShown session (lakeEchoOf probeName)
                    (says · s!"session lean {directory} checked")
              unless checked do
                return ← saw false s!"the session was never checked: {state}"
              -- After `Array.fo`, the end of `def y := Array.fo`.
              sendEx session s!"{gotoName} 17"
              unless ← session.settle do
                return false
              session.ask [.run Editor.Test.AtPoint.completeName]
              -- AC7: `foldl` listed with a kind, the word of one of the
              -- protocol's kinds.
              let (listed, rows) ←
                lakeShown session (lakeEchoOf atPointProbeName) fun probed =>
                    says probed "source lsp" && says probed "foldl|" && !says probed "foldl|-|"
              unless listed do
                return ← saw false s!"foldl was never listed with a kind: {rows}"
              -- AC8: chosen with no prompt, which would close the session,
              -- and its documentation resolved by the server.
              session.ask [.run (chooseName "foldl")]
              let documentedIn (probed : String) : Bool :=
                says probed "chosen foldl|" && !says probed "|-; asking"
              let (documented, chosen) ←
                lakeShown session (lakeEchoOf atPointProbeName) documentedIn
              unless documented && says chosen "|markdown " && !says chosen "|markdown 0;" do
                return ← saw false s!"state {state}; rows {rows}; chosen {chosen}"
              -- Completion-at-cursor phase 5, AC7: the documentation drawn in
              -- a float beside the list's, read with the scene of the same
              -- step, so the view line is of the float the probe placed.
              let (floated, (floats, views)) ←
                lakeShown session lakeFloats fun (floats, _) =>
                    says floats "beside yes" && says floats foldlDocumentationStart
              let documentationView :=
                (views.extract 2 views.size).any (says · foldlDocumentationStart)
              saw (floated && documentationView)
                  s!"state {state}; rows {rows}; chosen {chosen}; floats {floats}; views {views}" }]

end LspTest.Linked
