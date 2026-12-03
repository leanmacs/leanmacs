import Editor.Api
import Editor.Job

/-!
# Sources that answer later

A completion source (`Editor/Completion.lean`) that cannot answer before the
next key, a file list over a large project, a project search or a language
server, answers from a job (`Editor/Job.lean`), in batches, as they come.

## How it answers

- **The source says so** (`Source.later`, a `Completion.Later`): the name of
  the registered job that answers, and when it is asked again
  (`Completion.Reask`). Its `candidates` are never run: `prompt` records it
  and starts nothing (`Editor/Api.lean`, "Prompts"), and the prompt holds it
  as an asking source (`Completion.Asking`, `Editor/State.lean`, "Prompts").
- **The loop starts its job**, after the publish that follows the asking
  step (`Loop.completionJobs`, `Editor/Loop.lean`, "Prompts"), under the key
  `completion <view> <source>`, with an order (`Order`): the prompt's view,
  the source's index among the asking ones, the generation of the ask, the
  query and a pause. The query carries the place and the context the
  prompt was asked with (`Query.place`, `Query.context`), so a job can
  read what the command that opened the prompt chose.
- **A job that throws says why** (`answering`): it finishes with the
  command that marks its source done and says `<source>: <message>` in the
  echo area (`StateRequest.sourceFailed`). A stale job's failure is
  silent.
- **The job posts its batches** (`answering`): each is a `post` of the
  command `minibuffer-candidates` (`candidatesCommand`) with the batch as
  plain arguments (`batchArguments`), so batches arrive in order, between
  events, before the job's end, and a cancelled job's are dropped, all as
  any post is. The command takes the batch into the prompt
  (`StateRequest.addCandidates`), and the scene after it lists it. The
  job's own command marks the source done (`StateRequest.sourceAnswered`).
- **A generation is the ask a batch belongs to.** A source that depends on
  the text (`Reask.afterPause`) is asked again when the text it was asked
  with is not the typed text: the previous job is cancelled, and a job of the
  next generation starts with the typed text, after the pause. A batch of
  an older generation is dropped. What the source answered stays listed
  until the new generation's first batch, or its end. A source asked again
  by the part of the text before a separator (`Reask.beforeLast`, a
  directory) is asked again at once when that part changes, and its answer
  for another part is not listed (`Reask.answers`). A source whose answer
  may be incomplete (`Reask.whileIncomplete`, a language server) is asked
  again as `afterPause` is, but only while its last answer said it was
  incomplete (`Asking.incomplete`, set by `StateRequest.sourceAnswered`);
  after a complete one its candidates are matched as the text changes.
- **A source answered on the editor thread** (`handing`): a source whose
  ask must be ordered with the editor thread's own work, as a language
  server's must follow every change of the document sent before it, has a
  job that only waits the order's pause and finishes with a command that
  hands the order on (`hand`). That command starts the ask, and whatever
  answers it later answers the source through the same requests a job's
  batches and end reach: `StateRequest.addCandidates`, then
  `sourceAnswered` with whether the answer is incomplete. The job marks
  nothing done.
- **Closing the prompt cancels its jobs**, by their keys, at the publish of
  the closing step.

## The model of such a job

`Later.batches` answers the batches it is given in turn, whatever the
query, and `Later.echoing` one batch of one candidate, the query's text with
`!` after it, for tests that see which text was asked. They are made with
`answering` or `handing`, the two ways a source's job is built, so what
they do is what any source's job does; `Later.handed` is the model of a
source answered on the editor thread, whose command answers the query's
text with `!` after it. They are pinned on the job model by
`ModelTest.laterChecks`.

## Where an addition goes

| Addition | Where |
|---|---|
| A new way to ask again | A constructor of `Completion.Reask` and its cases of `Reask.asksAgain`, `pause`, `answers` and `after` (`Editor/Completion/Candidate.lean`) |
| Something more a source's job is handed | A field of `Order`, or of its `Query`, and its argument in `Order.arguments` and `Order.ofArguments?` |
| A source's job | A function given to `answering`, registered with `sourceJob` (`Editor/Setup.lean`) |
| A source answered on the editor thread | A command given to `handing`, registered with `workJob` over `Completion.handing` (`sourceJob` wraps its function in `answering` itself), as the package `lsp` registers `lsp-complete` |

Pinned by `ModelTest.laterChecks`, `completionJobChecks` and
`candidateChecks`, and over the recorder by `ConfigTest.promptChecks`.
-/

namespace Editor.Completion

/-- What a source's job is started with: where its batches go and what it is
asked. -/
structure Order where
  /-- The view of the prompt that asks. -/
  view : ViewId
  /-- The source's index among the prompt's asking sources. -/
  index : Nat
  /-- The generation of the ask. -/
  generation : Nat
  /-- What the source is asked. -/
  query : Query
  /-- How long the job waits before it asks, in milliseconds. -/
  pause : Nat := 0
  deriving DecidableEq, Repr

/-- A path of a place as an argument: its text, or `false` for none. -/
def pathArgument : Option System.FilePath → Argument
  | some path => .str path.toString
  | none => .bool false

/-- `order` as the plain arguments a job is started with: the view, the
index, the generation, the query's text and view and the pause, then the
query's place, its directory and its home, each a string or `false` for
none, then its region, its two ends or `false` for none, then how many
arguments its context holds and each of them (`Query.context`), then each
snapshot id of its texts. -/
def Order.arguments (order : Order) : List Argument :=
  let region :=
    match order.query.region with
    | some span => [.nat span.start, .nat span.stop]
    | none => [.bool false]
  [.nat order.view.index, .nat order.index, .nat order.generation, .str order.query.text,
      .nat order.query.view.index, .nat order.pause, pathArgument order.query.place.directory,
      pathArgument order.query.place.home] ++
    region ++
    .nat order.query.context.length :: order.query.context ++
    order.query.texts.toList.map fun snapshot => .nat snapshot.index

/-- The snapshot ids `arguments` hold, each a number; `none` for arguments
that are not all numbers. -/
def snapshotsOfArguments? (arguments : List Argument) : Option (Array SnapshotId) :=
  arguments.toArray.mapM fun
    | .nat index => some ⟨index⟩
    | _ => none

/-- The path of a place an argument holds: its text, or none for `false`;
`none` for an argument that is neither. -/
def pathOfArgument? : Argument → Option (Option System.FilePath)
  | .str path => some (some path)
  | .bool false => some none
  | _ => none

/-- The order `arguments` hold; `none` for arguments that are not one, a
context with fewer arguments than its count says among them. The six
arguments of an order with no place, no region, no context and no texts are
taken too. -/
def Order.ofArguments? : List Argument → Option Order
  | [.nat view, .nat index, .nat generation, .str text, .nat asker, .nat pause] =>
    some { view := ⟨view⟩, index, generation, query := { text, view := ⟨asker⟩ }, pause }
  |
  .nat view ::
      .nat index ::
      .nat generation :: .str text :: .nat asker :: .nat pause :: directory :: home :: rest =>
    do
    let place : Place :=
      { directory := ← pathOfArgument? directory, home := ← pathOfArgument? home }
    let (region, rest) : Option Span × List Argument ←
      match rest with
      | .bool false :: rest =>
        some (none, rest)
      | .nat start :: .nat stop :: rest =>
        some (some { start, stop }, rest)
      | _ =>
        none
    let .nat count :: rest := rest | none
    if rest.length < count then
      none
    let context := rest.take count
    let texts ← snapshotsOfArguments? (rest.drop count)
    return {
        view := ⟨view⟩, index, generation
        query := { text, view := ⟨asker⟩, region, texts, place, context }, pause }
  | _ => none

/-- An optional field of a candidate as an argument: its text, or `false`
for none. -/
def optionalArgument : Option String → Argument
  | some text => .str text
  | none => .bool false

/-- The optional field an argument holds: its text, or none for `false`;
`none` for an argument that is neither. -/
def optionalOfArgument? : Argument → Option (Option String)
  | .str text => some (some text)
  | .bool false => some none
  | _ => none

/-- A candidate's documentation as two arguments: its format, `markdown` or
`plain`, and its text; `false` and `""` for none. -/
def documentationArguments : Option Documentation → List Argument
  | some (.markdown text) => [.str "markdown", .str text]
  | some (.plain text) => [.str "plain", .str text]
  | none => [.bool false, .str ""]

/-- The documentation two arguments hold (`documentationArguments`); `none`
for arguments that are not one. -/
def documentationOfArguments? : Argument → Argument → Option (Option Documentation)
  | .str "markdown", .str text => some (some (.markdown text))
  | .str "plain", .str text => some (some (.plain text))
  | .bool false, .str "" => some none
  | _, _ => none

/-- `candidate` as nine arguments: its text, then its label, annotation,
kind and group, each a string or `false` for none, then whether it is
partial, a `Bool`, then what reveals it when it is hidden, a string or
`false` for none, then its documentation's format, `markdown`, `plain` or
`false` for none, and its text, `""` for none. -/
def Candidate.arguments (candidate : Candidate) : List Argument :=
  [.str candidate.text, optionalArgument candidate.label, optionalArgument candidate.annotation,
      optionalArgument candidate.kind, optionalArgument candidate.group, .bool candidate.isPartial,
      optionalArgument candidate.hiddenUntil] ++
    documentationArguments candidate.documentation

/-- The candidates `arguments` hold, nine arguments each, after
`gathered`; `none` for arguments that are not candidates. -/
def candidatesOfArguments? (gathered : Array Candidate) : List Argument → Option (Array Candidate)
  | [] => some gathered
  |
  .str text ::
      label ::
      annotation ::
      kind :: group :: .bool isPartial :: hiddenUntil :: format :: documentation :: rest =>
    do
    let candidate : Candidate :=
      { text, label := ← optionalOfArgument? label, annotation := ← optionalOfArgument? annotation
        kind := ← optionalOfArgument? kind, group := ← optionalOfArgument? group, isPartial
        hiddenUntil := ← optionalOfArgument? hiddenUntil
        documentation := ← documentationOfArguments? format documentation }
    candidatesOfArguments? (gathered.push candidate) rest
  | _ => none

/-- A batch of the source `index` of the prompt in `view`, at `generation`,
as the arguments of `minibuffer-candidates`. -/
def batchArguments (view : ViewId) (index generation : Nat) (batch : Array Candidate) :
    List Argument :=
  [.nat view.index, .nat index, .nat generation] ++ batch.toList.flatMap Candidate.arguments

/-- The view, the source's index, the generation and the batch `arguments`
hold; `none` for arguments that are not a batch. -/
def batchOfArguments? : List Argument → Option (ViewId × Nat × Nat × Array Candidate)
  | .nat view :: .nat index :: .nat generation :: rest =>
    (candidatesOfArguments? #[] rest).map fun batch => (⟨view⟩, index, generation, batch)
  | _ => none

/-- The command a source's job posts its batches as: the minibuffer's
(the default package `minibuffer`, `packages/minibuffer/Minibuffer.lean`),
which takes a batch into the open prompt. The interface package
`minibuffer-api` declares the name from this
(`MinibufferApi.candidatesName`). -/
def candidatesCommand : String :=
  "minibuffer-candidates"

/-- A source's job, from `answer`: what it does with a query, given how to
deliver a batch. Started with an order's arguments, it decodes the order
(and fails on arguments that are not one), waits the order's pause when
there is one, runs `answer` with a delivery that posts each batch to
`minibuffer-candidates`, and finishes with the command that marks the
source done. -/
def answering (answer : Query → (Array Candidate → JobM Unit) → JobM Unit)
    (arguments : List Argument) : Work := fun _ => do
  let some order :=
    Order.ofArguments? arguments | throw "a completion source's job was started with no order"
  if order.pause != 0 then
    sleep order.pause
  try
    answer order.query fun batch =>
        post
          { command := candidatesCommand
            arguments := batchArguments order.view order.index order.generation batch }
  catch message =>
    -- A job that throws says why: its command marks the source done and
    -- says the message in the echo area.
    return EditorState.ask (.sourceFailed order.view order.index order.generation message)
  return EditorState.ask (.sourceAnswered order.view order.index order.generation false)

/-- A source's job that hands its order to the editor thread ("A source
answered on the editor thread", in the module docs): started with an
order's arguments, it decodes the order (and fails on arguments that are
not one), waits the order's pause when there is one, and finishes with the
command `hand order`. It posts nothing and marks nothing done: what
answers the order answers the source, through
`StateRequest.addCandidates` and `sourceAnswered`. -/
def handing (hand : Order → EditorM Unit) (arguments : List Argument) : Work := fun _ => do
  let some order :=
    Order.ofArguments? arguments | throw "a completion source's job was started with no order"
  if order.pause != 0 then
    sleep order.pause
  return hand order

/-- The model of a source's job: answers each of `batches` in turn, whatever
it is asked. -/
def Later.batches (batches : Array (Array Candidate)) : List Argument → Work :=
  answering fun _ deliver => batches.forM deliver

/-- The model of a source's job that fails: it answers nothing and throws
`message`, so it finishes with the command that says its source failed. -/
def Later.refusing (message : String) : List Argument → Work :=
  answering fun _ _ => throw message

/-- The model of a source's job that depends on the text: answers one batch,
a candidate of the text it was asked with `!` after it. -/
def Later.echoing : List Argument → Work :=
  answering fun query deliver => deliver #[.ofText (query.text ++ "!")]

/-- The model of a source answered on the editor thread (`handing`): its
command answers one batch, a candidate of the text it was asked with `!`
after it, through `StateRequest.addCandidates`, then marks the source done,
complete (`sourceAnswered`). -/
def Later.handed : List Argument → Work :=
  handing fun order => do
    discard <|
        EditorState.ask
          (.addCandidates order.view order.index order.generation
            #[.ofText (order.query.text ++ "!")])
    EditorState.ask (.sourceAnswered order.view order.index order.generation false)

end Editor.Completion
