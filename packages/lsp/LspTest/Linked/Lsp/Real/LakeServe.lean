import Editor.Job.Fake
import Editor.Job.Runner
import Editor.RealHost
import Editor.Test.Jobs
import Editor.Test.Linked.Jobs
import Editor.Test.Linked.Services
import Editor.Test.Models
import Lsp.Diagnostics.Shown
import Lsp.Hover
import Lsp.Positions
import Lsp.Real
import LspTest.Check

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
  `Eval.lean` and `Hover.lean`, below), in a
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
- **A third check** opens `Hover.lean` (`def total : Nat := Array.foldl (·
  + ·) 0 #[1, 2, 3]`) the same way (`lakeHoverWork`) and, once it is
  checked, asks a hover at line 0, character 27, inside `foldl`, posts the
  hover's number and loops until its answer, posted as `hovered <request>
  <contents>`: the answer is not empty; the float's text rule
  (`Lsp.Hover.floatText`) puts bytes holding `Array.foldl` and `(init : β)`,
  its signature, under its `text.code-block` spans, whatever the width at
  which Lean wraps it; and the session ends `shutDown`. With the stepped
  check of `K` over the fake's answer in the same shape, it meets
  phase 8's criterion on the real server at `floatText`.
- **What must hold** of the first: the start answers the encoding UTF-16, which Lean's
  server leaves to the protocol's default; some diagnostics event of
  `Main.lean` at version 1 holds one diagnostic, an error, whose range
  starts at line 0; the session's last event is `ended .shutDown`, so the
  server exited 0 after `exit`; and once the job has ended, the runner's
  flushes of the service `lsp` and of the process service complete, so
  the library and the process service have finished what was handed to
  them.

Each wait is on an event (the job's outcome, a flush's end), the kit's
patience a hang guard. What the crate makes of each message is pinned by
its fixtures (`rust/tests/replay.rs`), which reproduce this server's shapes;
this check shows the crate and the server the toolchain ships agree.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.LspTest.Linked.Lsp.Real.LakeServe : Editor.WiringSet :=
  .wiring "lsp's library on the real lake serve, through the process service"
    "only the real server shows that the crate's exchange, notices and reading of lake serve's diagnostics, $/lean/fileProgress and hovers agree with the server the toolchain ships"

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
  ["lakefile.toml", "Main.lean", "Eval.lean", "Hover.lean"]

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

/-- A hover event's contents in a few words, as the session job posts them
after the event: `hovered <request> <contents>`, the contents' line breaks
as `\n`. -/
def lakeHovered : LspApi.Event → Array String
  | .hover request _ contents _ => #[s!"hovered {request} {contents.replace "\n" "\\n"}"]
  | _ => #[]

/-- The contents the words of a hover event of `request` say
(`lakeHovered`), if they say them. -/
def lakeHoveredOf (request : Nat) (words : String) : Option String := do
  let head := s!"hovered {request} "
  guard (words.startsWith head)
  return (words.drop head.length).toString.replace "\\n" "\n"

/-- Whether `event` is the answer to the hover `request`. -/
def isHoverOf (request : Nat) : LspApi.Event → Bool
  | .hover of .. => of == request
  | _ => false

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
        for words in lakeItems event ++ lakeHovered event do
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

/-- The session job of the hover: `lakeWork`, which, once the document is
checked, asks the hover of `path` at `position`, posts `asked <request>`,
and loops until the answer of that number. -/
def lakeHoverWork (server : LspApi.Server) (directory path text : String)
    (position : LspApi.Position) : JobM Bool :=
  lakeWork server directory path text fun session => do
    match ← LspApi.Job.hover session path position with
    | .error refusal =>
      lakeRecord s!"refused {refusal.describe}"
      return false
    | .ok asked =>
      lakeRecord s!"asked {asked.request}"
      let (answered, _) ← (lakeUntil session (·.any (isHoverOf asked.request)) 1024).run #[]
      return answered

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

/-- The checks of the crate on the real `lake serve` under `sysroot`, over
`services`, whose pump is running, and the package services `packages`: the
edge's for lsp's packages (`Editor.Headless.packageServices`), which the
linked test's root hands in. -/
def lakeServeChecks (sysroot : String) (services : Editor.Test.Linked.Services)
    (packages : Job.PackageServices) : List Check :=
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
              packages, recorder := recorder.recorder }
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
              packages, recorder := recorder.recorder }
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
        "a session on the real lake serve answers a hover on Array.foldl with its signature, which lsp floats in text.code-block"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.processes]) fun temporary => do
          let directory ← copyProject temporary
          let path := s!"{directory}/Hover.lean"
          let text ← IO.FS.readFile path
          let recorder ← Job.FakeRecorder.new
          let runner : Job.Services :=
            { services.jobs with
              packages, recorder := recorder.recorder }
          let words ← IO.mkRef #[]
          -- Inside `foldl`, which starts at character 25 of `def total : Nat
          -- := Array.foldl …`, ASCII up to there.
          let session ←
            Job.spawn runner
                (reporting fun _ =>
                  lakeHoverWork (lakeServer sysroot) directory path text
                    { line := 0, character := 27 })
                (pure ()) (posted := lakePosts words)
          let ended ← lakeEndedOf session
          let words ← words.get
          let request :=
            words.findSome? fun (said : String) =>
              if said.startsWith "asked " then (said.drop 6).toString.toNat? else none
          let contents :=
            (request.bind fun number => words.findSome? (lakeHoveredOf number)).getD ""
          -- The real server's answer through the float's text rule: the bytes
          -- under its code spans hold the signature, whatever the width at
          -- which Lean wraps it.
          let (floated, spans) := Lsp.Hover.floatText contents
          let code :=
            "\n".intercalate
              (spans.toList.map fun span =>
                (String.fromUTF8? (floated.toUTF8.extract span.start span.stop)).getD "")
          let holds (part : String) : Bool := (code.splitOn part).length > 1
          let shutDown := words.back? == some s!"ended {repr LspApi.Stop.shutDown}"
          saw
              (ended == .finished true && !contents.isEmpty &&
                spans.all (·.face == Lsp.Hover.codeFace) &&
                holds "Array.foldl" &&
                holds "(init : β)" &&
                shutDown)
              s!"ended {repr ended}, posts {words}, code {code.quote}" }]

end LspTest.Linked
