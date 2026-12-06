import ReplApiTest.Contract

/-!
# The fake backend: its pure model and its scripts

A scripted REPL backend in memory, published for other packages' tests
(docs/design/repl.md, "The fake"). Its rules are one pure state machine
(`Fake.State`), which its package service (`ReplApiTest/Fake/Service.lean`)
holds behind a reference and the contract drives directly here
(`Fake.driver`).

- **A script** (`Fake.Script`) says what the backend sends: before a fresh
  session's first input (`opening`), a resumed session's history first
  (`history`, none for an id it cannot resume), the beats of each input's
  turn (`onInput`), what an interrupt of a turn in flight and a stop send
  in place of the beats still held, and its completions. The fake plays a
  script verbatim and validates nothing, so a flawed backend for the
  contract's own tests is just a flawed script.
- **Beats**: an input's first beat is queued when the input is taken, and
  each later one when the test steps the session (`State.step`; the
  driver's `advance`), so a turn ends only when the test lets it. Every
  turn of the scripts here has at least two beats.
- **A session** queues its events until a `next` takes them
  (`State.take`): all of them, or a refusal as `ended` once its end has
  been taken, or nothing when it would wait, which the pure driver calls an
  error, never a hang. Once its end is queued it takes no order.
- **A query** (`State.ask`) leaves the state as it was.

The scripts: `echo`, an output item of the input, which answers no
completion; `fails`, an error item, a diagnostic and the turn failed;
`streams`, a plain output item and three appends; `markdown`, a Markdown
item streamed in chunks; `replaces`, a note replaced by its id; `rich`, an
item of rich content, a fold with its placeholder, a face span and a span
that runs `fake-run` with arguments, replaced by its id with its status
changed; `resumable`, whose history replays an input item and an output
item and whose opening sends a title; `completing`, which completes `#ev`;
three flawed ones, `appendsUnknown`, `afterEnd` and `outsideTurn`, each
breaking one rule of the protocol; and two flawed ones that keep the
protocol but break a property of the contract, `interruptCompletes`, whose
interrupt ends the turn `completed`, and `resumesAnything`, which resumes an
id it never gave. Each has its scenario (`Fake.scenario`).
-/

namespace ReplApiTest.Fake

open ReplApi

/-- The events a session sends at once, on one step. -/
abbrev Beat :=
  Array Event

/-- What a scripted backend sends. -/
structure Script where
  /-- What a fresh session sends before its first input. -/
  opening : Array Event := #[]
  /-- The history a resumed session replays first, by the id it is resumed
  by; none for an id it cannot resume. -/
  history : String → Option (Array Event) := fun _ => none
  /-- The id a session can later be resumed by, which its start answers. -/
  resumeId : Option String := none
  /-- The beats of the turn of the input `text`, the `turn`-th, from 1: the
  first queued when the input is taken, each later one on a step. -/
  onInput : (turn : Nat) → (text : String) → List Beat
  /-- What an interrupt of a turn in flight sends, in place of the beats
  still held. -/
  onInterrupt : Array Event := #[.turnEnded .interrupted]
  /-- What a stop sends: in place of the beats still held, after what an
  interrupt would send while a turn is in flight. -/
  onStop : Array Event := #[.ended .stopped]
  /-- The completions of a text at an offset, or none. -/
  complete : String → Nat → Option Completion := fun _ _ => none

/-- One session of the fake. -/
structure Session where
  /-- Its number, which every request names. -/
  number : Nat
  /-- Its events not yet taken, oldest first. -/
  queue : Array Event := #[]
  /-- The beats of the turn in flight not yet released. -/
  held : List Beat := []
  /-- The inputs taken. -/
  turns : Nat := 0
  /-- Whether its end is queued. -/
  ended : Bool := false
  /-- Whether its end has been taken. -/
  endTaken : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- What the fake holds: its sessions, the first's first. -/
structure State where
  /-- Every session started, oldest first. -/
  sessions : Array Session := #[]
  deriving DecidableEq, Repr, Inhabited

namespace Session

/-- `session` with `events` queued: ended once one is the session's end. -/
def queued (session : Session) (events : Array Event) : Session :=
  { session with
    queue := session.queue ++ events
    ended :=
      session.ended ||
        events.any fun
          | .ended _ => true
          | _ => false }

/-- `session` with its next held beat queued, if it holds one. -/
def released (session : Session) : Session :=
  match session.held with
  | [] => session
  | beat :: rest => { session.queued beat with held := rest }

end Session

namespace State

/-- The session `number`, if the fake started it. -/
def session? (state : State) (number : Nat) : Option Session :=
  state.sessions.find? (·.number == number)

/-- `state` with `session` in place of the one of its number. -/
def put (state : State) (session : Session) : State :=
  { state with
    sessions :=
      state.sessions.map fun held => if held.number == session.number then session else held }

/-- Starts a session of `script` with `start`: the session and the state
after, or why there is none. A resumed session queues its history, then the
opening. -/
def start (script : Script) (start : Start) (state : State) : Except Refusal Started × State :=
  let begin (events : Array Event) :=
    let number := state.sessions.size + 1
    (.ok { session := number, resumeId := script.resumeId },
      { state with sessions := state.sessions.push (Session.queued { number } events) })
  match start.resume with
  | none => begin script.opening
  | some id =>
    match script.history id with
    | none => (.error (.cannotResume id), state)
    | some history => begin (history ++ script.opening)

/-- Hands the session `number` the order `order`, as `script` answers it:
the reply and the state after. -/
def order (script : Script) (number : Nat) (order : Order) (state : State) :
    Except Refusal Unit × State :=
  match state.session? number with
  | none => (.error (.noSession number), state)
  | some session =>
    if session.ended then (.error .ended, state)
    else
      match order with
      | .input text =>
        if !session.held.isEmpty then (.error (.refused "a turn is in flight"), state)
        else
          let turn := session.turns + 1
          let after :=
            { session with
              turns := turn, held := script.onInput turn text }
          (.ok (), state.put after.released)
      | .interrupt =>
        if session.held.isEmpty then (.ok (), state)
        else (.ok (), state.put { session.queued script.onInterrupt with held := [] })
      | .stop =>
        let interrupted :=
          if session.held.isEmpty then session
          else { session.queued script.onInterrupt with held := [] }
        (.ok (), state.put (interrupted.queued script.onStop))

/-- Releases the session `number`'s next held beat. -/
def step (number : Nat) (state : State) : State :=
  match state.session? number with
  | none => state
  | some session => state.put session.released

/-- What a `next` of the session `number` takes: its queued events, a
refusal, or none when it would wait; and the state after. -/
def take (number : Nat) (state : State) : Option (Except Refusal Batch) × State :=
  match state.session? number with
  | none => (some (.error (.noSession number)), state)
  | some session =>
    if !session.queue.isEmpty then
      (some (.ok { events := session.queue }),
        state.put
          { session with
            queue := #[], endTaken := session.ended })
    else if session.endTaken then (some (.error .ended), state) else (none, state)

/-- What `script` answers the query `query` of the session `number`; the
state is left as it was. -/
def ask (script : Script) (number : Nat) (state : State) :
    (query : Query) → Except Refusal query.Reply
  | .complete text offset =>
    match state.session? number with
    | none => .error (.noSession number)
    | some session => if session.endTaken then .error .ended else .ok (script.complete text offset)

end State

/-- The contract's driver over `script`'s pure model: a `next` that would
wait is an error, never a hang. -/
def driver (script : Script) : Contract.Driver (StateT State (Except String)) where
  start start := modifyGet (State.start script start)
  next number := do
    match ← modifyGet (State.take number) with
    | some reply =>
      return reply
    | none =>
      throw s!"the session {number} would wait: nothing is queued and it has not ended"
  order number order := modifyGet (State.order script number order)
  ask number query := return (← get).ask script number query
  advance number := modify (State.step number)

/-- A program on the pure model run from a fake that holds nothing. -/
def run {α : Type} (program : StateT State (Except String) α) : Except String α :=
  program.run' {}

/-- An item `id` of the kind `kind` and plain `text`. -/
def plainItem (id : String) (kind : Kind) (text : String) : Item :=
  { id, kind, content := .plain text }

/-- `echo`: an input's turn adds the output item `out-<turn>` of its text,
and ends on the next step. It answers no completion and cannot resume. -/
def echo : Script where
  onInput turn text :=
    [#[.turnStarted, .add (plainItem s!"out-{turn}" .output text)], #[.turnEnded .completed]]

/-- `fails`: an input's turn adds an error item, then a diagnostic at line 1,
column 0, then ends failed. -/
def fails : Script where
  onInput turn _ :=
    [#[.turnStarted, .add (plainItem s!"err-{turn}" .error "unknown identifier 'x'")],
      #[.add (plainItem s!"diag-{turn}" (.diagnostic 1 0) "unknown identifier")],
      #[.turnEnded (.failed "the evaluation failed")]]

/-- `streams`: an input's turn adds an empty plain output item and appends to
it three times, one append a step. -/
def streams : Script where
  onInput turn _ :=
    let id := s!"out-{turn}"
    [#[.turnStarted, .add (plainItem id .output "")], #[.append id "one "], #[.append id "two "],
      #[.append id "three", .turnEnded .completed]]

/-- `markdown`: an input's turn adds a Markdown result item and streams its
source in chunks. -/
def markdown : Script where
  onInput turn _ :=
    let id := s!"md-{turn}"
    [#[.turnStarted, .add { id, kind := .result, content := .markdown "# Re" }],
      #[.append id "sult\n\n"], #[.append id "- **one**\n", .turnEnded .completed]]

/-- `replaces`: an input's turn adds the note `note-<turn>`, `running`, and a
later beat replaces it by its id, `done`. -/
def replaces : Script where
  onInput turn _ :=
    let id := s!"note-{turn}"
    [#[.turnStarted, .add (plainItem id .note "running")], #[.replace (plainItem id .note "done")],
      #[.turnEnded .completed]]

/-- The rich content of the tool call `call-<turn>` in the status `status`:
its title in a face, its output folded behind the placeholder
`fake-run (folded)`, and a span over the title whose target runs
`fake-run` with the call's id and `2`. -/
def richCall (turn : Nat) (status : String) : Editor.RichText :=
  let title := s!"fake-run {status}"
  { text := s!"{title}\noutput\n"
    spans := #[{ start := 0, stop := title.utf8ByteSize, face := ⟨"repl.title"⟩ }]
    folds :=
      #[{ start := title.utf8ByteSize + 1, stop := title.utf8ByteSize + 8, key := s!"call-{turn}"
          text := "fake-run (folded)", folded := true }]
    links :=
      #[{ start := 0, stop := title.utf8ByteSize
          target :=
            .command { command := "fake-run", arguments := [.str s!"call-{turn}", .nat 2] } }] }

/-- `rich`: an input's turn adds the tool call `call-<turn>`, `pending`, of
rich content (`richCall`), and a later beat replaces it by its id,
`completed`. -/
def rich : Script where
  onInput turn _ :=
    let id := s!"call-{turn}"
    [#[.turnStarted, .add { id, kind := .note, content := .rich (richCall turn "pending") }],
      #[.replace { id, kind := .note, content := .rich (richCall turn "completed") }],
      #[.turnEnded .completed]]

/-- The id `resumable` gives its sessions and holds the history of. -/
def resumableId : String :=
  "fake-session-1"

/-- The history `resumable` holds of `fake-session-1`: the input `1 + 1` and
its output `2`. -/
def resumedHistory : Array Event :=
  #[.add (plainItem "in-0" .input "1 + 1"), .add (plainItem "out-0" .output "2")]

/-- `resumable`: `echo`, whose sessions can be resumed by
`fake-session-1`, which replays `resumedHistory`, and whose opening sends a
status of a title. -/
def resumable : Script :=
  { echo with
    opening := #[.status #[{ name := "title", value := "Fake session" }]]
    history := fun id => if id == resumableId then some resumedHistory else none
    resumeId := some resumableId }

/-- The candidates `completing` gives for `#ev` at offset 3. -/
def evCandidates : Completion :=
  {
    candidates :=
      #[{ start := 0, stop := 3, text := "#eval", label := some "#eval"
          annotation := some "evaluates a term" },
        { start := 0, stop := 3, text := "#eval!", label := some "#eval!"
          annotation := some "evaluates a term with sorry" }] }

/-- `completing`: `echo`, which completes `#ev` at offset 3 with two
candidates, and any other text with none. -/
def completing : Script :=
  { echo with
    complete := fun text offset =>
      if text == "#ev" && offset == 3 then some evCandidates else some { candidates := #[] } }

/-- Flawed, `appendsUnknown`: an input's turn appends to an id it never
added. -/
def appendsUnknown : Script where
  onInput _ _ := [#[.turnStarted, .append "nobody" "x"], #[.turnEnded .completed]]

/-- Flawed, `afterEnd`: `echo`, whose stop sends the end and then an item. -/
def afterEnd : Script :=
  { echo with onStop := #[.ended .stopped, .add (plainItem "late" .note "after the end")] }

/-- Flawed, `outsideTurn`: `echo`, whose turn's last beat adds an item after
the turn's end. -/
def outsideTurn : Script where
  onInput turn text :=
    [#[.turnStarted, .add (plainItem s!"out-{turn}" .output text)],
      #[.turnEnded .completed, .add (plainItem s!"late-{turn}" .note "outside")]]

/-- Flawed, `interruptCompletes`: `echo`, whose interrupt of a turn in
flight ends it `completed`, as a backend that ignores the interrupt and lets
the turn run out would. -/
def interruptCompletes : Script :=
  { echo with onInterrupt := #[.turnEnded .completed] }

/-- Flawed, `resumesAnything`: `resumable`, which resumes any id at all,
with no history for one it never gave. -/
def resumesAnything : Script :=
  { resumable with history := fun id => some (if id == resumableId then resumedHistory else #[]) }

/-- The contract's scenario for `script`: started in the editor, the inputs
`1 + 1` and `2 + 2`, the interruptible input `slow`, the completion of `#ev`
at offset 3, and the script's resume id. Every turn of a script here holds
at least two beats, so `slow`'s is in flight after its first batch. -/
def scenario (script : Script) : Contract.Scenario :=
  { context := .editor, inputs := ("1 + 1", "2 + 2"), interruptible := "slow"
    query := .complete "#ev" 3, resumable := script.resumeId }

/-- The contract's failures on `script`'s pure model, from its scenario. -/
def failures (script : Script) : List String :=
  Contract.failures (driver script) run (scenario script)

end ReplApiTest.Fake
