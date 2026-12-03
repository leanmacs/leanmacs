import Editor.Api
import Editor.Command
import Editor.Command.Call
import Editor.Command.Dispatch
import Editor.Command.Model
import Editor.Completion
import Editor.Completion.AtPoint
import Editor.Completion.AtPointContract
import Editor.Completion.Candidate
import Editor.Completion.Display
import Editor.Completion.Later
import Editor.Display.Model
import Editor.DisplayRules
import Editor.Event
import Editor.Ex.Line
import Editor.File
import Editor.GeneratedView
import Editor.InputScheme
import Editor.Invocation
import Editor.Job
import Editor.Language
import Editor.Loop
import Editor.Loop.Driver
import Editor.Mode
import Editor.Program
import Editor.Scene
import Editor.State
import Editor.Test.Editing
import Editor.Test.Keys
import Editor.Test.Listings
import Editor.Test.Models
import Editor.Text
import Editor.Text.Model
import Editor.Workspace

/-!
# Model tests: support: AtPoint

The fixture of the checks of completion at point: the at-point sources and the
drivers over the bar fixture they run on (`barState`, `Editor/Test/Editing.lean`),
of whatever scheme a check hands them, the contract's runner of at-point
sources, and what a scene and the state show of a session at point. Shared by
several test modules under `ModelTest/Editor/`; it holds no checks of its own.

Its drivers complete at point through the kit's at-point package
(`Editor.Test.AtPoint.package`, which the keys a check hands them register) and the
sources written here, the one that answers later among them (`laterSource`,
over the job model's `Completion.Later.batches`), so nothing of the package
that ships is asked. That package is the default package `at-point`
(`packages/at-point/`), whose own tests have their own copy of what they
need of this module (`AtPointTest/Support/Words.lean`).
-/

namespace ModelTest

open Editor
open Editor.Test

/-- The contract's runner of at-point sources on the editor's models
(`Completion.AtPointContract.Runner`): the at-point source asked at
`offset`, on `occasion`, from the one window of a state of one buffer over a
text holding `text` (`barState`), dispatched with no registry. `some` with
what it answered and whether the editor state and the texts the store holds
were left as they were; `none` when it was refused, or the fixture could not
be made. -/
def atPointRunner : Completion.AtPointContract.Runner := fun text offset occasion atPoint =>
  match (TextM.lift (barState text offset)).runModel editorModel with
  | (.error _, _) => none
  | (.ok start, model) =>
    let asking : EditorM (Guarded (Option Completion.Region) × EditorState) :=
      (atPoint.ask { view := ⟨0⟩, offset, occasion }).dispatched {} start
    match asking.runModel model with
    | (.ok (.finished answer, after), left) =>
      some (answer, after == start && left.texts.contents == model.texts.contents)
    | _ => none

/-- The at-point source `line` of the loop checks: the region from the start
of the cursor's line to the cursor, read from the text, completed from the
source `say`. -/
def lineAtPoint (sources : List Completion.Named := [.source "say"]) : Completion.AtPoint :=
  { name := "line"
    ask := fun spot => do
      let .ok target ← spot.view.target | return none
      let start ← target.buffer.text.motion .lineStart spot.offset
      return some { start, stop := spot.offset, sources } }

/-- The at-point source `last2` of the loop checks: the two bytes before the
cursor, or from the text's start, completed from the source `alphas`. -/
def lastTwoAtPoint : Completion.AtPoint :=
  .fixed "last2" fun spot =>
    some { start := spot.offset - 2, stop := spot.offset, sources := [.source "alphas"] }

/-- The job of the source `later`. -/
def laterJob : String :=
  "later"

/-- What the job of the source `later` answers, whatever it is asked: two
batches, `alpha` and `beta`, then `alpine`. -/
def laterBatches : Array (Array Completion.Candidate) :=
  #[#[.ofText "alpha", .ofText "beta"], #[.ofText "alpine"]]

/-- The completion source `later` of the loop checks: it answers later, from
its job (`laterJob`, the job model's `Completion.Later.batches` over
`laterBatches`), is asked once, and reads the open buffers' texts, so the
command that asks takes a snapshot of each. -/
def laterSource : Completion.Source :=
  { name := "later", category := "later", candidates := fun _ => pure #[]
    later := some { job := laterJob, reask := .never, readsTexts := true } }

/-- The at-point source `later` of the loop checks: the run of word
characters before the cursor on its line (`wordCharacter`), completed from
the source `later`, asked by itself after a pause of 240 ms and on each of
`triggers`. -/
def laterAtPoint (triggers : List Char := []) : Completion.AtPoint :=
  { name := "later", pause := some 240, triggers
    ask := fun spot => do
      let .ok target ← spot.view.target | return none
      let text := target.buffer.text
      let lineStart ← text.motion .lineStart spot.offset
      let line ← text.slice lineStart spot.offset
      let word := String.ofList (line.toList.reverse.takeWhile wordCharacter).reverse
      return some
          { start := spot.offset - word.utf8ByteSize, stop := spot.offset
            sources := [.source laterSource.name] } }

/-- The markdown documentation of `alpha`, of the source `documented`: a
sentence, then a fenced signature. -/
def alphaMarkdown : String :=
  "Alpha.\n```lean\nalpha : Nat\n```"

/-- The plain documentation of `alpaca`, of the source `documented`: a line
of 400 `x`s, wider than half of any frame the checks draw. -/
def alpacaPlain : String :=
  String.ofList (List.replicate 400 'x')

/-- The completion source `documented` of the documentation float's checks:
`alpha`, with markdown documentation (`alphaMarkdown`); `alto`, with plain
documentation; `alpine`, with none; and `alpaca`, with plain documentation
of one long line (`alpacaPlain`). -/
def documentedSource : Completion.Source :=
  .fixed "documented" "documented"
    #[{ text := "alpha", documentation := some (.markdown alphaMarkdown) },
      { text := "alto", documentation := some (.plain "Alto, plain.") }, { text := "alpine" },
      { text := "alpaca", documentation := some (.plain alpacaPlain) }]

/-- The completion sources the loop checks complete from, by name. -/
def atPointSources : List Completion.Source :=
  [.ofTexts "say" "say" #["say hello", "say hi"], .ofTexts "pick" "pick" #["wq", "w"],
    .ofTexts "alphas" "alpha" #["alpha", "alpine"], .ofTexts "threes" "three" #["a1", "a2", "a3"],
    laterSource, documentedSource]

/-- The at-point source `documented` of the documentation float's checks:
the two bytes before the cursor, or from the text's start, completed from
the source `documented`. -/
def documentedAtPoint : Completion.AtPoint :=
  .fixed "documented" fun spot =>
    some { start := spot.offset - 2, stop := spot.offset, sources := [.source "documented"] }

/-- What a step of the at-point checks is handed: `handed`, told that a
buffer's chain is `chain`, that the at-point sources are `atPoints` and
`also`, and that the sources are `sources`, by name and by category; its
listings matched and shown by the style and the display written for the
core's tests (`marking`, `windowed`), a session's by `handed`'s at-point
display when it has one. -/
def atPointHandedOver {scheme : InputScheme} (handed : Loop.Keys scheme)
    (sources : List Completion.Source) (also : List Completion.AtPoint) (chain : Array String)
    (atPoints : List Completion.AtPoint) : Loop.Keys scheme :=
  { handed with
    matching := markingMatching
    displaying := { windowedDisplaying with atPoint := handed.displaying.atPoint }
    registered :=
      { handed.registered with
        atPoint := fun name => (atPoints ++ also).find? (·.name == name)
        atPointNames := fun _ _ => chain
        sources := fun name => sources.find? (·.name == name)
        categorySources := fun category =>
          (sources.filter (·.category == category)).toArray.map (·.name) } }

/-- What a step of the at-point loop checks is handed: `atPointHandedOver`
the sources `atPointSources`, with the at-point source `later` beside
`atPoints`. -/
def atPointHanded {scheme : InputScheme} (handed : Loop.Keys scheme) (chain : Array String)
    (atPoints : List Completion.AtPoint) : Loop.Keys scheme :=
  atPointHandedOver handed atPointSources [laterAtPoint] chain atPoints

/-- A driver of the at-point checks over the fixture `fixture`
(`barState`), handed `handed`, with the jobs `jobs` registered, in a frame
of `size`. -/
def atPointDriverOver {scheme : InputScheme} (handed : Loop.Keys scheme)
    (jobs : String → Option (List Argument → Work)) (fixture : String) (size : Size := ⟨640, 480⟩) :
    Option (Loop.Driver scheme) :=
  let (contents, head) := barred fixture
  let start : TextM EditorState := do
    let state ← barState contents head
    return { state with frame := { state.frame with size } }
  (Loop.Driver.over handed jobs start editorModel).toOption

/-- A driver of the at-point loop checks over the fixture `fixture`
(`barState`), handed `atPointHanded handed chain atPoints`, with the job
`later` registered, in a frame of `size`. -/
def atPointDriverUnder {scheme : InputScheme} (handed : Loop.Keys scheme) (fixture : String)
    (chain : Array String) (atPoints : List Completion.AtPoint) (size : Size := ⟨640, 480⟩) :
    Option (Loop.Driver scheme) :=
  let jobs (name : String) : Option (List Argument → Work) :=
    if name == laterJob then some (Completion.Later.batches laterBatches) else none
  atPointDriverOver (atPointHanded handed chain atPoints) jobs fixture size

/-- Whether the last scene `driver` published shows the candidate list's
view. -/
def listShown {scheme : InputScheme} (driver : Loop.Driver scheme) : Bool :=
  match driver.loop.state.candidateList, driver.model.display.scenes.back? with
  | some drawn, some scene => scene.views.any (·.id == drawn.view)
  | _, _ => false

/-- The rectangle of the candidate list's view in the last scene `driver`
published; none when that scene does not show it. -/
def listRect {scheme : InputScheme} (driver : Loop.Driver scheme) : Option Rect :=
  match driver.loop.state.candidateList, driver.model.display.scenes.back? with
  | some drawn, some scene => (scene.views.find? (·.id == drawn.view)).map (·.rect)
  | _, _ => none

/-- The rectangle of a session at point's documentation view in the last
scene `driver` published; none when that scene does not show it. -/
def documentationRectOf {scheme : InputScheme} (driver : Loop.Driver scheme) : Option Rect :=
  match driver.loop.state.documentationView, driver.model.display.scenes.back? with
  | some drawn, some scene => (scene.views.find? (·.id == drawn.view)).map (·.rect)
  | _, _ => none

/-- What a session at point's documentation view shows in the last scene
`driver` published: its text, as the text model holds it, and its
decorations; none when that scene does not show it. -/
def documentationShownOf {scheme : InputScheme} (driver : Loop.Driver scheme) :
    Option (String × Array Decoration) := do
  let drawn ← driver.loop.state.documentationView
  let scene ← driver.model.display.scenes.back?
  let view ← scene.views.find? (·.id == drawn.view)
  let text ← (driver.model.texts.texts[drawn.text.index]?).join
  return (text.contents, view.decorations)

/-- The texts the candidate list's last sheet shows, of the open session. -/
def sessionRows {scheme : InputScheme} (driver : Loop.Driver scheme) : Array String :=
  (driver.loop.state.atPoint.map fun session => session.sheet.rows.map (·.text)).getD #[]

/-- The open session's choice in `driver`. -/
def sessionChosen {scheme : InputScheme} (driver : Loop.Driver scheme) : Option Nat :=
  driver.loop.state.atPoint.bind (·.candidates.chosen)

/-- The text of the open session's chosen candidate in `driver`. -/
def sessionChosenText {scheme : InputScheme} (driver : Loop.Driver scheme) : Option String :=
  driver.loop.state.atPoint.bind fun session =>
    (session.candidates.chosen.bind (session.candidates.listed[·]?)).map (·.candidate.text)

/-- `driver` fed `C-n` until the open session's chosen candidate is the one
of `text`, at most once round a listing of eight, so a check finds its
step by the candidate's text and not by an index it assumes. -/
def chooseFed {scheme : InputScheme} (driver : Loop.Driver scheme) (text : String) :
    Loop.Driver scheme :=
  (List.range 8).foldl
    (fun driver _ => if sessionChosenText driver == some text then driver else keysFed driver "C-n")
    driver

/-- Whether the text model refuses the marker `id`: given up. -/
def markerGone {scheme : InputScheme} (driver : Loop.Driver scheme) (id : MarkerId) : Bool :=
  match ((id.text.marker id).runModel driver.model.texts).1 with
  | .error .noSuchMarker => true
  | _ => false

/-- `driver` fed a press of each key `text` names, and the steps the feeds
handed back, in order. -/
def atPointSteps {scheme : InputScheme} (driver : Loop.Driver scheme) (text : String) :
    Loop.Driver scheme × Array (Loop.Stepped scheme) :=
  (keys text).foldl
    (fun (driver, steps) key =>
      let (driver, stepped) := driver.feed { event := press key, stamp := 0 }
      (driver, steps ++ stepped.toOption.toArray))
    (driver, #[])

/-- `driver` once every post is delivered and every pending job finished,
oldest first, a post before a job's end; bounded. -/
def atPointDrained {scheme : InputScheme} (driver : Loop.Driver scheme) : Loop.Driver scheme :=
  (List.range 64).foldl
    (fun driver _ =>
      match driver.posting[0]? with
      | some job => (driver.posted job.id).1
      | none =>
        match driver.pending[0]? with
        | some job => (driver.finish job.id).1
        | none => driver)
    driver

/-- What the buffer 0 of `driver` holds in the text model. -/
def atPointText {scheme : InputScheme} (driver : Loop.Driver scheme) : Option String := do
  let buffer ← driver.loop.state.buffer? ⟨0⟩
  (driver.model.texts.texts[buffer.text.index]?).join.map (·.contents)

/-- `driver` after one undo request of the buffer 0 (`BufferId.undo`), made
by a command the loop is handed, which says in the echo area whether there
was a step to undo: `undone` or `nothing to undo`. -/
def atPointUndone {scheme : InputScheme} (driver : Loop.Driver scheme) : Loop.Driver scheme :=
  let undo : EditorM Unit := do
    match ← (⟨0⟩ : BufferId).undo with
    | .ok (some _) =>
      message "undone"
    | _ =>
      message "nothing to undo"
  (driver.stepped (driver.loop.deliver driver.handed "undo" undo)).1

/-- The at-point source `dots` of the trigger checks: an empty region at
the cursor, completed from the source `pick`, asked by itself when `.` is
typed. -/
def dotsAtPoint : Completion.AtPoint :=
  {
    Completion.AtPoint.fixed "dots" fun spot =>
      some { start := spot.offset, stop := spot.offset, sources := [.source "pick"] } with
    triggers := ['.'] }

end ModelTest
