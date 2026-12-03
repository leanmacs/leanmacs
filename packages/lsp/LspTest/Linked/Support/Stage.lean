import BuffersApiTest.Fake
import Editor.Api
import Editor.Extension
import Editor.File.Model
import Editor.Floating
import Editor.Gutter.Track
import Editor.Jumps
import Editor.Language
import Editor.Marks
import Editor.Process.Model
import Editor.Test.Editing
import Editor.Test.Ex
import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import Editor.Test.Minibuffer
import Editor.Test.Workspace
import Editor.Vocabulary
import FilesApiTest.Fake
import Lsp.Float
import Lsp.Lean
import Lsp.Reported
import Lsp.Session
import LspApiTest.Fake
import LspTest.Check
import LspTest.Support.Hover

/-!
# Linked tests' support: the stepped stage of language sessions

What the linked checks of `Lsp/Session.lean`, of the diagnostics shown, of
getting to them, of the hover and of completion at point stand on
(`LspTest/Linked/Lsp/Session.lean`, `LspTest/Linked/Lsp/Diagnostics.lean`,
`LspTest/Linked/Lsp/Navigation.lean`, `LspTest/Linked/Lsp/Hover.lean`,
`LspTest/Linked/Lsp/Completion.lean`): a
host stepped on the check's thread
over a stepped stage whose service `lsp` is `lsp-api`'s fake and whose
servers' children are the stage's process fake, paused for ever
(`withSessions`); the packages it is handed (`stagePackages`), the check's
own package among them (`probePackage`); and the helpers a check types,
steps and reads with.

The stage's host is handed the core's test kit's ex line and minibuffer,
`files-api`'s fake (whose open records the language the registry's table
chooses), `buffers-api`'s fake (whose `close-buffer` closes the focused
buffer), then a check's own packages to register first, then the packages
the root hands in, `lsp`'s, with its crate's service dropped (a stepped
stage's package services are its fakes), then a check's own extra
packages, then the check's own package. It imports no
implementation package's module but `lsp`'s own library.

The scripts more than one module uses are here too: `unchecked`, a server
that never finishes a check, and the diagnostics' `quiet`, `severities`
and `evalShape`, each of whose open of `shownFile` publishes its items and
whose changes publish nothing; `navigation`, whose opens of `shownFile`,
`otherFile` and `notesFile` publish out of order and whose changes publish
nothing; `hovering`, the hover's, `quiet` with nothing published, whose
hover of row 0 of `shownFile` or `arrowsFile` answers `foldlHover`
(`LspTest/Support/Hover.lean`, a Lean-shaped answer) and every other
hover nothing; `completing` and `completingIncomplete`, the completion
checks', `quiet` with nothing published, whose every completion answers
`completedItems`, complete or incomplete, and whose resolve of an item
answers `<label> resolved.`; and `crash`, a server's exit 1. So are the
helpers the checks of the diagnostics shown, of getting to them, of the
hover and of completion share: `openShown`, `goto` and `exSettled`, and
`atPointProbe` and `atPointFloats`.

The completion checks hand one more package as an extra
(`atPointProbePackage`): the kit's `self-insert` and `edit-left` with
`<ArrowLeft>` on it, `test-at-point-probe`, which says the session at
point (`atPointWords`), `test-at-point-floats`, which says its list's and
its documentation's floats, whether they lie side by side and the
documentation's text (`atPointFloatsWords`), and
`test-at-point-choose-<text>`, which moves its choice to the candidate of
that text, each run with no prompt, which would close the session; and the major mode `code` given to every file
opened, as the files feature gives it, which the kit's opener does not.

The file model holds a Lake project at `/work/example`, among its files
`Shown.lean`, six rows of eleven bytes for the diagnostics' checks,
`Complete.lean` and `Dot.lean` for the completion checks, a file under no
root at `/scratch/Loose.lean`, and a TOML project at `/work/toml`; the
process fake runs `lake serve` in `/work/example` and `taplo lsp stdio` in
`/work/toml`, each paused for ever, as a server lives until it is ended.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- The Lake project's root. -/
def root : String :=
  "/work/example"

/-- The Lake project's main file: `lsp-api`'s contract's document. -/
def mainFile : String :=
  Contract.document

/-- A second file of the Lake project. -/
def otherFile : String :=
  "/work/example/Other.lean"

/-- A file of the Lake project whose one line holds `→`, `×` and `·`. -/
def arrowsFile : String :=
  "/work/example/Arrows.lean"

/-- The text of `arrowsFile`: `·` is at byte 13, and 10 code units in. -/
def arrowsText : String :=
  "a → b × c · d\n"

/-- A file of the Lake project whose rows give the diagnostics' checks room:
six rows of eleven bytes, so row `r` starts at `11 * r`, the last an
`#eval`. -/
def shownFile : String :=
  "/work/example/Shown.lean"

/-- The text of `shownFile`. -/
def shownText : String :=
  "def a := 1\ndef b := 2\ndef c := 3\ndef d := 4\ndef e := 5\n#eval 1+2\n"

/-- A file of the Lake project whose one line ends in `Array.fo`, the
completion checks' identifier: its region is 15 to 17, row 0, characters
15 to 17. -/
def completeFile : String :=
  "/work/example/Complete.lean"

/-- A file of the Lake project whose one line ends in `Array`, where the
completion checks type `.`, at 14. -/
def dotFile : String :=
  "/work/example/Dot.lean"

/-- A file under no root. -/
def looseFile : String :=
  "/scratch/Loose.lean"

/-- The TOML project's root. -/
def tomlRoot : String :=
  "/work/toml"

/-- The TOML project's file. -/
def notesFile : String :=
  "/work/toml/notes.toml"

/-- A server of TOML's, `taplo lsp stdio`, rooted at `taplo.toml`: what a
config adds for a new language. -/
def tomlServer : Server :=
  { language := "toml", program := "taplo", arguments := #["lsp", "stdio"]
    root := { markers := #["taplo.toml"] } }

/-- A package that registers `tomlServer`, after `lsp`'s, as config's is. -/
def tomlPackage : Package :=
  { name := "lsp-test-toml", setup := Extension.add tomlServer }

/-- A server's child, as the stage's process fake runs it: exactly the
command the session job starts, paused for ever. -/
def childOf (command : Process.Command) : Process.StreamScript :=
  { command, steps := #[.pause 1000000000] }

/-- `lake serve`'s child in the Lake project. -/
def leanChild : Process.StreamScript :=
  childOf (Lsp.leanServer.command root)

/-- `taplo lsp stdio`'s child in the TOML project. -/
def tomlChild : Process.StreamScript :=
  childOf (tomlServer.command tomlRoot)

/-- The file fake's model (the module docs). -/
def files : FileModel :=
  let directories : List System.FilePath := ["/", "/work", root, "/scratch", tomlRoot]
  let model := directories.foldl FileModel.withDirectory {}
  [((root ++ "/lakefile.toml" : String), ""), (mainFile, Contract.text),
        (otherFile, "def y := 2\n"), (arrowsFile, arrowsText), (shownFile, shownText),
        (completeFile, "def y := Array.fo\n"), (dotFile, "def z := Array\n"),
        (looseFile, "def z := 3\n"), ((tomlRoot ++ "/taplo.toml" : String), ""),
        (notesFile, "a = 1\n")].foldl
    (fun model (path, text) => model.withFile path text.toUTF8) model

/-- The name of the check's command that inserts text, as one transaction, in
the focused buffer: its words are the row, the byte column and the text. -/
def insertName : String :=
  "test-insert"

/-- The name of the check's command that says, in the echo area, the focused
buffer's values `lsp-session` and `lsp-diagnostics`. -/
def probeName : String :=
  "test-probe"

/-- The name of the check's command that cancels the session job of the
language and the root its words name. -/
def cancelName : String :=
  "test-cancel-session"

/-- The name of the check's command that does nothing: run as an invocation,
it clears the echo area. -/
def noopName : String :=
  "test-noop"

/-- The name of the check's command that inserts as `test-insert` does, then
forgets the focused buffer's edit log up to its revision now, in the same
command: so the publish after it finds the log refusing the patch since the
last version sent. -/
def insertForgottenName : String :=
  "test-insert-forgotten"

/-- The name of the check's command that releases the snapshot of the last
version sent of the focused buffer's document. -/
def releaseSentName : String :=
  "test-release-sent"

/-- The name of the check's command that puts the focused window's cursor at
the offset its word names. -/
def gotoName : String :=
  "test-goto"

/-- The name of the check's command that puts the focused window's cursor at
the offset its first word names, then says the rest in the echo area. -/
def gotoSayName : String :=
  "test-goto-say"

/-- The name of the check's command that gives the focused buffer a
version-control layer holding one `~` mark over the offsets its two words
name, at the text's revision now. -/
def vcMarkName : String :=
  "test-vc-mark"

/-- The name of the check's command that says, in the echo area, whether a
buffer called `*lsp-float*` is there, the focused buffer's minor modes, and
whether a float is kept. -/
def floatProbeName : String :=
  "test-float-probe"

/-- The name of the check's command that takes the focused buffer's
language away, so its document leaves its session at the next publish. -/
def noLanguageName : String :=
  "test-no-language"

/-- The name of the check's command that says, in the echo area, the focused
window's buffer, its cursor's offset and its jump list. -/
def whereName : String :=
  "test-where"

/-- The name of the check's command that says, in the echo area, the lines
of the buffer of the name its word names, or of the focused buffer with
none. -/
def textName : String :=
  "test-text"

/-- The name of the check's command that gives the focused buffer the
workspace rooted at the directory its word names. -/
def workspaceName : String :=
  "test-workspace"

/-- The name of the check's command that moves the focused window's cursor
by the vocabulary motion its first word names, with the count its second
word names if it has one: it stands in for an input scheme's move command
(`moveBy`). -/
def moveName : String :=
  "test-move"

/-- The name of the check's command that moves as `test-move` does, but
for a cell cursor off the line break, as evil's normal state's is: the
motion is told that resting rule, and the cursor is rested by it
(`moveBy`). -/
def moveNormalName : String :=
  "test-move-normal"

/-- What `test-move` says of a name no motion registered has. -/
def noMotion (name : String) : String :=
  s!"{moveName}: no motion {name}"

/-- What the `Saved` value of `stampPackage` inserts at the start of the
buffer saved. -/
def stampText : String :=
  "-- saved\n"

/-- A package whose `Saved` value inserts `stampText` at the start of the
buffer it is handed: registered before `lsp`, it runs before lsp's in the
save's own command, so lsp's meets an edit no publish has synced. -/
def stampPackage : Package :=
  { name := "lsp-test-stamp"
    setup :=
      Extension.add
        ({  name := "lsp-test-stamp"
            saved := fun id => do
              let some held := (← editorState).buffer? id | return
              held.text.replaceRange 0 0 stampText } :
          FilesApi.Saved) }

/-- The words of a command's text argument, split at spaces. -/
def wordsOf (call : Call) : List String :=
  match call.arguments with
  | .str text :: _ => (text.splitOn " ").filter fun (word : String) => !word.isEmpty
  | _ => []

/-- What `test-probe` says of a report's item. -/
def itemLine (item : Lsp.Reported.Item) : String :=
  s!"{item.start}-{item.stop} {Lsp.Reported.severityWord item.severity} {item.message}"

/-- Inserts in the call's buffer the text its words name at their row and
byte column, as one transaction, and hands back the buffer's text; none,
inserting nothing, when the words are not a row, a column and a text. -/
def insertWords (call : Call) : EditorM (Option TextId) := do
  match wordsOf call with
  | [row, column, text] =>
    let some row := row.toNat? | return none
    let some column := column.toNat? | return none
    let target := call.target.buffer.text
    let offset ← target.offsetOf ⟨row, column⟩
    target.replaceRange offset offset text
    return some target
  | _ =>
    message "insert: give a row, a column and a text"
    return none

/-- Puts the call's window's cursor at the offset `word` names, keeping its
selection's shape; whether it did. -/
def gotoWord (call : Call) (word : String) : EditorM Bool := do
  let some offset := word.toNat? | return false
  let selection ← call.target.selection
  call.target.select
      { selection with
        ranges := #[⟨offset, offset⟩], primary := 0 }
  return true

/-- Moves the call's window's cursor by the motion registered at the
vocabulary's point under the call's first word (`Extension.named`), with
the count its second word names, standing in for an input scheme's move
command under the resting rule `rest`, without its selection's shape or
its wanted column: the motion's target is asked from the window's primary
head, told `rest`, a jump that did not fail is recorded first
(`Jumps.record`), the cursor is put at the target rested by `rest`
(`Vocabulary.rested`, `Jumps.placeCursor`), the window keeps no wanted
column, and what the motion hands back to say is said. A name no motion
has says `noMotion`. -/
def moveBy (rest : Vocabulary.Rest) (call : Call) : EditorM Unit := do
  let name :: words := wordsOf call | message (noMotion "")
  let some motion ← Extension.named Vocabulary.Motion (·.name) name | message (noMotion name)
  let view := call.target.window.id
  let selection ← call.target.selection
  let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
  let count := words.head?.bind String.toNat?
  let text := call.target.buffer.text
  let to ← motion.target text { head, view, buffer := call.target.window.buffer, count, rest }
  if motion.jumps && !to.failed then
    Jumps.record view
  Jumps.placeCursor view (← Vocabulary.rested rest text to.head)
  discard <| view.setWanted none
  if let some said := to.said then
    message said

/-- The check's own package: the languages `lean` and `toml` (the core's
data, so the kit's opener records them); `test-insert <row> <column>
<text>`; `test-insert-forgotten <row> <column> <text>`; `test-release-sent`;
`test-probe`, which says `probe: session <language> <root> <state>
<words>; diagnostics <revision> [<item>, …]; revision <n>`, each `-` when
the buffer holds none, and the revision the buffer's text is at now; `test-cancel-session <language> <root>`; `test-noop`;
`test-goto <offset>`; `test-goto-say <offset> <text>`; `test-vc-mark
<start> <stop>`; `test-no-language`; `test-float-probe`, which says `float-probe: buffer
<yes or no>; minors [<mode>, …]; kept <yes or no>; at <view> <offset>;
beside <yes or no>`, of the first float anchored at a position, or `at -`
with none; `test-where`, which says `where: <buffer> <offset>; jumps
[<buffer>:<offset>, …]`, the focused window's buffer's name, its cursor
and its jump list's entries, each its buffer's name and its marker's
offset (a file's entry as `<path>:<row>`);
`test-text [<name>]`, which says `text: ` and the lines of the buffer of
that name, or of the focused buffer, joined by ` | `; `test-workspace
<root>`, which gives the focused buffer the workspace rooted at `<root>`,
recorded as a workspace of the editor's so `workspaceOf?` finds it (`Editor.Test.attachAt`); and
`test-move <motion> [<count>]`, which moves by a vocabulary motion
(`moveBy`), and `test-move-normal <motion> [<count>]`, which moves by it as
a cell cursor off the line break does; each of the last four an ex name
too. -/
def probePackage : Package :=
  { name := "lsp-test"
    setup := do
      defineLanguage Language.lean
      defineLanguage Language.toml
      commandWith insertName fun call => discard <| insertWords call
      exCommand insertName insertName (takes := .text)
      commandWith insertForgottenName fun call => do
          let some target ← insertWords call | return
          target.forget (← target.revision)
      exCommand insertForgottenName insertForgottenName (takes := .text)
      commandWith releaseSentName fun call => do
          let buffer := call.target.window.buffer.index
          for record in (← Lsp.Session.followed).sessions do
            let some document := record.document? buffer | continue
            let some last := document.sent.back? | continue
            ((SnapshotId.mk last.snapshot).release : EditorM Unit)
      commandWith probeName fun call => do
          let id := call.target.window.buffer
          let session :=
            match
              (← BufferId.value? id Lsp.Session.Status.localName).bind
                Lsp.Session.Status.decode with
            | some status =>
              s!"{status.language} {status.root} {status.state} {status.words.getD "-"}"
            | none => "-"
          let diagnostics :=
            match (← BufferId.value? id Lsp.Reported.localName).bind Lsp.Reported.decode with
            | some reported => s!"{reported.revision} {reported.items.toList.map itemLine}"
            | none => "-"
          let revision ← call.target.buffer.text.revision
          message s!"probe: session {session}; diagnostics {diagnostics}; revision {revision}"
      commandWith cancelName fun call => do
          let [language, root] := wordsOf call | return
          cancelJob (Lsp.Session.sessionKey { language, root })
      exCommand cancelName cancelName (takes := .text)
      commandWith noopName fun _ => pure ()
      commandWith gotoName fun call => do
          let [word] := wordsOf call | return
          discard <| gotoWord call word
      exCommand gotoName gotoName (takes := .text)
      commandWith gotoSayName fun call => do
          let word :: said := wordsOf call | return
          if ← gotoWord call word then
            message (" ".intercalate said)
      exCommand gotoSayName gotoSayName (takes := .text)
      commandWith vcMarkName fun call => do
          let [start, stop] := (wordsOf call).map String.toNat! | return
          let revision ← call.target.buffer.text.revision
          discard <|
              call.target.window.buffer.setLayer Gutter.versionControlOwner
                (some
                  { owner := Gutter.versionControlOwner, revision
                    priority := Gutter.versionControlPriority
                    marks := #[{ start, stop, text := "~", face := ⟨"diff.changed"⟩ }] })
      exCommand vcMarkName vcMarkName (takes := .text)
      commandWith noLanguageName fun call => discard <| call.target.window.buffer.setLanguage none
      commandWith whereName fun call => do
          let selection ← call.target.selection
          let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
          let state ← editorState
          let entries ←
            call.target.window.jumps.list.entries.mapM fun (place : Place) =>
                match place with
                | .held buffer marker => do
                  let name := ((state.buffer? buffer).map (·.name)).getD "-"
                  return s!"{name}:{← Marks.offsetOf marker}"
                | .file path row _ => return s!"{path}:{row}"
          message s!"where: {call.target.buffer.name} {head}; jumps {entries.toList}"
      commandWith textName fun call => do
          let state ← editorState
          let named :=
            (wordsOf call).head?.bind fun name => (state.findBuffer name).bind state.buffer?
          let text := (named.map (·.text)).getD call.target.buffer.text
          let all ← text.slice 0 (← text.byteLength)
          message s!"text: {" | ".intercalate (all.splitOn "\n")}"
      exCommand textName textName (takes := .text)
      commandWith workspaceName fun call => do
          let [root] := wordsOf call | return
          let id := call.target.window.buffer
          let some file := ((← editorState).buffer? id).bind (·.file) | return
          attachAt (Workspace.Found.ofMarker root) id file.path
      exCommand workspaceName workspaceName (takes := .text)
      commandWith moveName (moveBy .anywhere)
      exCommand moveName moveName (takes := .text)
      commandWith moveNormalName (moveBy .offLineBreak)
      exCommand moveNormalName moveNormalName (takes := .text)
      commandWith floatProbeName fun call => do
          let state ← editorState
          let yes (holds : Bool) : String := if holds then "yes" else "no"
          let buffer := (state.findBuffer Lsp.Float.bufferName).isSome
          let kept := (state.workspaces.getUnscoped Lsp.Float.store).isSome
          -- The first float's anchor, and whether its rectangle is the one
          -- beside its spot in the tiled area.
          let anchored ←
            match state.frame.floats[0]? with
            | some float =>
              match float.anchor with
              | .position view marker =>
                let offset ←
                  match ← call.target.buffer.text.marker marker with
                  | .anchor anchor =>
                    pure (toString anchor.offset)
                  | _ =>
                    pure "-"
                let beside :=
                  float.spot.isSome &&
                    state.rect? float.view ==
                      float.spot.map (Floating.beside float.share · state.tiled)
                pure s!"at {view.index} {offset}; beside {yes beside}"
              | _ =>
                pure "at -"
            | none =>
              pure "at -"
          message
              s!"float-probe: buffer {yes buffer}; minors {call.target.buffer.minors.toList}; kept {yes kept}; {anchored}" }

/-- The name of the check's command that says, in the echo area, the session
at point (`atPointWords`). -/
def atPointProbeName : String :=
  "test-at-point-probe"

/-- The name of the check's command that moves the choice of the session at
point down until the candidate whose text is `text` is chosen
(`chooseText`): a name of its own for each text, so a check runs it with no
argument and no prompt, which would close the session. -/
def chooseName (text : String) : String :=
  s!"test-at-point-choose-{text}"

/-- The texts a choose command is registered for (`chooseName`). -/
def chosenTexts : List String :=
  ["foldl", "forIn"]

/-- The name of the check's command that says, in the echo area, the floats
of the session at point (`atPointFloatsWords`). -/
def atPointFloatsName : String :=
  "test-at-point-floats"

/-- Whether the rectangles `list` and `documentation` lie side by side: they
share no pixel, and an edge of one lies on the opposite edge of the other. -/
def besideOf (list documentation : Rect) : Bool :=
  let apart :=
    list.x + list.width ≤ documentation.x || documentation.x + documentation.width ≤ list.x ||
      list.y + list.height ≤ documentation.y ||
      documentation.y + documentation.height ≤ list.y
  let touching :=
    list.x + list.width == documentation.x || documentation.x + documentation.width == list.x ||
      list.y + list.height == documentation.y ||
      documentation.y + documentation.height == list.y
  apart && touching

/-- What `test-at-point-floats` says of the floats of the session at point
in `state`: `floats: list <x,y wxh or ->; documentation <x,y wxh or ->;
beside <yes or no>; text <the documentation view's content, quoted, or
->>`, from the list's rectangle (`EditorState.candidateListRect?`), the
documentation's (`EditorState.documentationRect?`) and its view's content
(`EditorState.documentationView`) while it is placed; `beside` is
`besideOf` of the two, `no` without both. -/
def atPointFloatsWords (state : EditorState) : String :=
  let words (rect : Option Rect) : String :=
    (rect.map fun rect => s!"{rect.x},{rect.y} {rect.width}x{rect.height}").getD "-"
  let list := state.candidateListRect?
  let documentation := state.documentationRect?
  let beside :=
    match list, documentation with
    | some list, some documentation => besideOf list documentation
    | _, _ => false
  let text :=
    if documentation.isSome then (state.documentationView.map (·.content.quote)).getD "-" else "-"
  s!"floats: list {words list}; documentation {words documentation}; beside {if beside then "yes" else "no"}; text {text}"

/-- What the probe says of a documentation: its format and its length in
characters, or `-` for none. -/
def documentationWords : Option Editor.Completion.Documentation → String
  | some (.markdown text) => s!"markdown {text.length}"
  | some (.plain text) => s!"plain {text.length}"
  | none => "-"

/-- What the probe says of a candidate: its text, kind, annotation and
documentation (`documentationWords`), each `-` when it has none, joined by
`|`. -/
def candidateWords (candidate : Editor.Completion.Candidate) : String :=
  s!"{candidate.text}|{candidate.kind.getD "-"}|{candidate.annotation.getD "-"}|{documentationWords candidate.documentation}"

/-- The chosen candidate of the session at point `session`, if one is. -/
def chosenOf (session : AtPointSession) : Option Editor.Completion.Candidate :=
  (session.candidates.chosen.bind (session.candidates.listed[·]?)).map (·.candidate)

/-- What `test-at-point-probe` says of the session at point: `at-point:
none` with none open; otherwise `at-point: source <name>; silent <yes or
no>; rows [<candidate>, …]; chosen <candidate or ->`, each candidate its
listed row's (`candidateWords`); then, for a check's failure to say,
`; asking [<source> <done or asking>, …]; candidates <n>; kept <next>
asked <ticket or -> delivered <ticket of <items> or ->`, the sources
asked, how many candidates they answered, and what lsp keeps of its
completions (`kept`). -/
def atPointWords (atPoint : Option AtPointSession) (kept : Lsp.Completion.Kept) : String :=
  match atPoint with
  | none => "at-point: none"
  | some session =>
    let rows := session.candidates.listed.toList.map (candidateWords ·.candidate)
    let chosen := ((chosenOf session).map candidateWords).getD "-"
    let silent := if session.silent then "yes" else "no"
    let asking :=
      session.candidates.asking.toList.map fun asking =>
        s!"{asking.source} {if asking.done then "done" else "asking"}"
    let ticket (of : Option Nat) : String := (of.map toString).getD "-"
    let delivered :=
      match kept.delivered with
      | some delivered => s!"{delivered.ticket} of {delivered.items.size}"
      | none => "-"
    s!"at-point: source {session.source}; silent {silent}; rows {rows}; chosen {chosen}; asking {asking}; candidates {session.candidates.all.size}; kept {kept.next} asked {ticket (kept.asked.map (·.ticket))} delivered {delivered}"

/-- `test-at-point-choose-<text>`: moves the choice down
(`previewAtPoint .next`) until the chosen candidate's text is `text`, or
the listing has been gone round once. -/
def chooseText (text : String) (_ : Call) : EditorM Unit := do
  let some session := (← editorState).atPoint | return
  for _ in [0:session.candidates.listed.size + 1] do
    let some now := (← editorState).atPoint | return
    if ((chosenOf now).map (·.text)) == some text then
      return
    discard <| previewAtPoint .next

/-- The check's package of completion at point, which the completion checks
hand as an extra package beside the kit's at-point package
(`Editor.Test.AtPoint.package`): the kit's `self-insert` and `edit-left`
(`Editor.Test.editingCommands`), so a printable key types its character
under the test scheme and `<ArrowLeft>` moves the cursor with no prompt;
`test-at-point-probe` (`atPointWords`); `test-at-point-floats`
(`atPointFloatsWords`); a `test-at-point-choose-<text>`
for each of `chosenTexts` (`chooseText`); and, standing in for the files
feature and the package `languages`, the major mode `code` defined and
given to every file opened (a `FilesApi.Opened` value), so a buffer asks
the at-point source `lsp` through its use in `code`. -/
def atPointProbePackage : Package :=
  { name := "lsp-test-at-point"
    setup := do
      for (name, run) in
        editingCommands.filter (·.1 ∈ [(TestScheme.selfInsert "").command, "edit-left"]) do
        commandWith name run
      bindKey "<ArrowLeft>" "edit-left"
      commandWith atPointProbeName fun _ => do
          message (atPointWords (← editorState).atPoint (← Lsp.Completion.Listed.kept))
      commandWith atPointFloatsName fun _ => do
          message (atPointFloatsWords (← editorState))
      for text in chosenTexts do
        commandWith (chooseName text) (chooseText text)
      -- The files feature gives a file of a language the major mode `code`,
      -- which the package `languages` defines; the kit's opener, which
      -- `files-api`'s fake runs, sets no mode. So, as they do, `code` is
      -- defined and every file opened takes it (each file these checks
      -- open has a language), and the at-point source lsp is asked through
      -- its use in `code`, as in the editor.
      defineMode Language.codeMode
      Extension.add
          ({  name := "lsp-test-code"
              opened := fun buffer _ => discard <| buffer.setMajorMode Language.codeName } :
            FilesApi.Opened) }

/-- The packages a stage's host is handed (the module docs): `first` before
`packages`, and `extra` after them; `files-api`'s fake with no `Files`
value when `filesApi` is false, so that a caller of the interface finds no
implementation while files still open. -/
def stagePackages (packages : Array Package) (extra : Array Package := #[])
    (first : Array Package := #[]) (filesApi : Bool := true) : Array Package :=
  let files :=
    if filesApi then FilesApiTest.fake
    else { FilesApiTest.fake with setup := FilesApiTest.fakeSetup (implements := false) }
  #[exLinePackage, Minibuffer.package, files, BuffersApiTest.fake] ++ first ++
    packages.map (fun package => { package with services := #[] }) ++
    extra ++
    #[probePackage]

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with no config, handed `stagePackages
packages extra first filesApi`, whose service `lsp` is a fake over `script` and whose
servers' children are `streams`, by default `leanChild` and `tomlChild`: a
command with none is refused by the process fake, as a program that is not
there is. With `filesApi` false no `Files` value implements `files-api`.
`check` is handed the session, the fake and the stage's fakes. -/
def withSessions (context : HostContext) (packages : Array Package) (script : Fake.Script)
    (check : Session → Fake → Stage.Fakes → IO Bool) (extra : Array Package := #[])
    (first : Array Package := #[]) (streams : Array Process.StreamScript := #[leanChild, tomlChild])
    (filesApi : Bool := true) : IO Bool := do
  let fake ← Fake.new script
  let stage ←
    Stage.new context context.elaborator (memorySource [])
        { packages := stagePackages packages extra first filesApi }
  let stage ← stage.stepped files { streams } (packageFakes := #[fake.packageFake])
  let some fakes := stage.fakes | return false
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake fakes

/-- Types `line` on the kit's ex line: the command `ex` asks, `line` is
committed into the minibuffer and the accept key pressed. Sends the
requests and waits for nothing. -/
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

/-- Steps the session to rest, advances the clock by the session job's
pause, and steps it to rest again: every batch taken and handled, and the
session job parked on its next `next`. -/
def settled (session : Session) : IO Unit := do
  session.step
  session.clock.advance Lsp.Session.batchPause
  session.step

/-- Opens `path` in the focused window and settles (`settled`). -/
def opened (session : Session) (path : String) : IO Unit := do
  session.ask [.open path]
  settled session

/-- The echo area's text after `test-probe`. -/
def probe (session : Session) : IO String := do
  session.ask [.run probeName]
  session.echo

/-- Whether the echo area's text `echo` says `text`. -/
def says (echo text : String) : Bool :=
  (echo.splitOn text).length > 1

/-- The echo area's text after `lsp-sessions`. -/
def sessionsSaid (session : Session) : IO String := do
  session.ask [.run Lsp.Session.sessionsName]
  session.echo

/-- The requests the fake was handed, but for the `next`s. -/
def requestsOf (fake : Fake) : IO (Array Request) := do
  return (← fake.log).filterMap fun (request, _, _) =>
      match request with
      | .next _ => none
      | request => some request

/-- The commands the stage's process fake was asked to start as streaming
children. -/
def streamedCommands (fakes : Stage.Fakes) : IO (Array Process.Command) := do
  return (← fakes.services.processes.started).filterMap fun (_, request) =>
      match request with
      | .start command _ => some command
      | _ => none

/-- The children the stage's process fake killed, by id. -/
def killedChildren (fakes : Stage.Fakes) : IO (Array UInt64) := do
  return (← fakes.services.processes.log).filterMap fun (order, _) =>
      match order with
      | .kill id => some id
      | _ => none

/-- Whether the trace of the fake's session `number` replays on the
protocol's model with no violation. -/
def replays (fake : Fake) (number : Nat := 1) : IO Bool := do
  return (Protocol.replay (← fake.trace number)).toOption.isSome

/-- The changes the fake was handed for `path`, each with its version. -/
def changesSent (fake : Fake) (path : String) : IO (Array (Nat × Array LspApi.Change)) := do
  return (← requestsOf fake).filterMap fun request =>
      match request with
      | .send _ (.change of version changes) => if of == path then some (version, changes) else none
      | _ => none

/-- A server that never finishes a check: an open or a change gives only
`checking`. -/
def unchecked : Fake.Script :=
  { Fake.canonical with
    onOpen := fun _ _ _ => [.state .checking]
    onChange := fun _ _ _ => [.state .checking] }

/-- A diagnostic of `severity` on row `line` from column `start` up to
`stop`, saying `message`. -/
def diagnosticOn (line start stop : Nat) (severity : Severity) (message : String) : Diagnostic :=
  { range := { start := { line, character := start }, stop := { line, character := stop } }
    severity, message }

/-- The canonical script, but for `shownFile`, whose open publishes `items`
at the open's version, and each of whose changes publishes nothing. -/
def quiet (items : Array Diagnostic) : Fake.Script :=
  { Fake.canonical with
    onOpen := fun path version text =>
      if path == shownFile then
        [.state .checking, .publish path (some version) items, .state .checked]
      else Fake.canonical.onOpen path version text
    onChange := fun path version changes =>
      if path == shownFile then [.state .checking, .state .checked]
      else Fake.canonical.onChange path version changes }

/-- The diagnostics `severities` publishes of `shownFile`: on row 1, an
error over `b := ` (bytes 15..20), a four-line warning over `def b `
(11..17), which overlaps it, and a hint over `2` (20..21); a warning on
row 3 (37..38) and an information on row 4 (48..49). -/
def severityItems : Array Diagnostic :=
  #[diagnosticOn 1 4 9 .error "type mismatch",
    diagnosticOn 1 0 6 .warning "w one\nw two\nw three\nw four", diagnosticOn 1 9 10 .hint "a hint",
    diagnosticOn 3 4 5 .warning "unused d", diagnosticOn 4 4 5 .information "e is 5"]

/-- The script whose open of `shownFile` publishes `severityItems`. -/
def severities : Fake.Script :=
  quiet severityItems

/-- The script whose open of `shownFile` publishes an `#eval`'s value as the
real server does: an information `3` over `#eval` on row 5 (bytes 55..60). -/
def evalShape : Fake.Script :=
  quiet #[diagnosticOn 5 0 5 .information "3"]

/-- The hover's script: `quiet` with nothing published, whose hover of row 0
of `shownFile` or `arrowsFile` answers `foldlHover`, and every other hover
nothing. -/
def hovering : Fake.Script :=
  { quiet #[] with
    onHover := fun path position =>
      if position.line == 0 && (path == shownFile || path == arrowsFile) then (foldlHover, none)
      else ("", none) }

/-- The items `completing` answers: `foldl`, a function, its detail and
markdown documentation; `forM`, a method, its detail and plain
documentation; and `forIn`, with no kind, detail or documentation. -/
def completedItems : Array LspApi.Completion.Item :=
  #[{ label := "foldl", kind := LspApi.Completion.Kind.ofNumber? 3, detail := some "Array α → β"
      documentation := some (.markdown "Folds *left*."), text := "foldl" },
    { label := "forM", kind := LspApi.Completion.Kind.ofNumber? 2, detail := some "m PUnit"
      documentation := some (.plain "Runs."), text := "forM" },
    { label := "forIn", text := "forIn" }]

/-- The completion checks' script: `quiet` with nothing published, each
completion answered with `completedItems`, complete unless `incomplete`,
and each resolve of an item with markdown documentation naming its label,
`<label> resolved.`. -/
def completing (incomplete : Bool := false) : Fake.Script :=
  { quiet #[] with
    onComplete := fun _ _ => { incomplete, items := completedItems }
    onResolve := fun item => some (.markdown s!"{item.label} resolved.") }

/-- The script `completing` whose every answer says it is incomplete. -/
def completingIncomplete : Fake.Script :=
  completing (incomplete := true)

/-- The echo area's text after `test-at-point-probe`, its quotes kept. -/
def atPointProbe (session : Session) : IO String := do
  session.ask [.run atPointProbeName]
  session.echo

/-- The echo area's text after `test-at-point-floats`, its quotes kept. -/
def atPointFloats (session : Session) : IO String := do
  session.ask [.run atPointFloatsName]
  session.echo

/-- What `atPointFloats` holds of a documentation view whose content is
`content`: `text <content quoted>`, escaped as the echo area's own quotes
escape it, since the echo is kept quoted. -/
def floatsText (content : String) : String :=
  String.ofList ((s!"text {content.quote}").quote.toList.drop 1).dropLast

/-- The server of the session `number` crashes, exiting 1, and the session
settles. -/
def crash (session : Session) (fake : Fake) (number : Nat) : IO Unit := do
  fake.serverSends number [.exit 1]
  settled session
  settled session

/-- The diagnostics `navigation` publishes of `shownFile`, out of order: a
warning on row 2 (bytes 26..27), an error on row 4 (48..49), an error on
row 0 (4..5) and an information on row 3 (37..38). -/
def navigationItems : Array Diagnostic :=
  #[diagnosticOn 2 4 5 .warning "unused c", diagnosticOn 4 4 5 .error "bad e",
    diagnosticOn 0 4 5 .error "bad a", diagnosticOn 3 4 5 .information "d is 4"]

/-- The script whose opens publish, at the open's version, `navigationItems`
of `shownFile`, an error on row 0 (4..5) of `otherFile` and an error on row
0 (0..1) of `notesFile`, and each of whose changes publishes nothing. -/
def navigation : Fake.Script :=
  let items (path : String) : Option (Array Diagnostic) :=
    if path == shownFile then some navigationItems
    else
      if path == otherFile then some #[diagnosticOn 0 4 5 .error "bad y"]
      else if path == notesFile then some #[diagnosticOn 0 0 1 .error "bad a key"] else none
  { Fake.canonical with
    onOpen := fun path version text =>
      match items path with
      | some published =>
        [.state .checking, .publish path (some version) published, .state .checked]
      | none => Fake.canonical.onOpen path version text
    onChange := fun _ _ _ => [.state .checking, .state .checked] }

/-- The frame's width and height the diagnostics' checks size it to. -/
def shownFrame : Nat × Nat :=
  (1200, 900)

/-- Sizes the frame (`shownFrame`), reloads, opens `shownFile` and settles. -/
def openShown (session : Session) : IO Unit := do
  session.resize shownFrame.1 shownFrame.2
  session.ask [.reload]
  opened session shownFile

/-- Moves the focused window's cursor to `offset` with `test-goto`, and
settles. -/
def goto (session : Session) (offset : Nat) : IO Bool := do
  unless ← exStepped session s!"{gotoName} {offset}" do
    return false
  settled session
  return true

/-- Runs `line` on the ex line and settles. -/
def exSettled (session : Session) (line : String) : IO Bool := do
  unless ← exStepped session line do
    return false
  settled session
  return true

end LspTest.Linked
