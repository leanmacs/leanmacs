import ReplApi.Event
import ReplApi.Session
import ReplLeanProject.Protocol

/-!
# A session of the Lean project backend, as pure rules

One REPL session of the backend `lean-project` (docs/design/repl.md, "The
Lean project backend"): the directory of its lakefile, the epoch of its
child (from 1, one more at each restart), whether that child is starting,
ready or gone, the env of its last successful input, its turn in flight
with whether the child has been handed it, whether it ended, and the events
it has queued. Each transition below is one request of the service
(`ReplLeanProject/Service.lean`), and none touches a process: the job that
owns the child (`ReplLeanProject/Child.lean`) tells the session what the
child did. What a transition hands back for its caller to do is a `Step`.

- **An input** starts its turn at once (`turnStarted`), so an input's first
  batch is its turn's start alone, and is held for the child; one while a
  turn is in flight is refused.
- **The child's take** (`take`), its job's long poll: `done` once the
  session has ended or the epoch is not the session's; the held input's
  command when the child is ready and has not been handed it, with the env
  of the last successful input, none for the first (so it may `import`);
  otherwise it waits.
- **All or nothing** (`answered`): an answer whose messages hold no error
  ends its turn `completed` and its env becomes the session's; one with an
  error ends it `failed` (`didNotElaborate`) and the env is kept. Each
  `info` message is an output item, each warning or error a diagnostic at
  its line and column, in order. The repl's refusal and a block that is not
  a reply are an error item, and the turn ends `failed`, the env kept. An
  answer of an earlier epoch, or with no turn handed to the child, is
  dropped.
- **A child that fails** (`childFailed`) ends the session, with no restart:
  before it was ready, with words naming the directory and saying to add the
  repl (`didNotStart`); after, with the words it ended with (`lost`). The
  words are an error item of the turn in flight, which ends `failed`, or of
  the session before its first turn; between later turns, where the
  protocol allows no item, they are the end's words alone.
- **An interrupt** with a turn in flight resets the session: the turn's last
  item is a note that the environment was reset (`resetNote`), the turn
  ends `interrupted`, the epoch goes up by one, the child is starting, the
  env is none, and the step says to start the child of the new epoch; the
  job that owns the old child is cancelled by that start. With no turn in
  flight it changes nothing.
- **A stop** ends a turn in flight `interrupted`, then the session
  (`ended stopped`), and the step says to kill the child. Nothing after it
  starts a child: `begin` and `take` of any epoch answer `done`.

Item ids are `<turn>/<n>`, `n` from 1 in each turn; an item before the first
turn is of turn 0.

Pinned by `ReplLeanProjectTest.sessionChecks`.
-/

namespace ReplLeanProject

open ReplApi (Event Refusal)

/-- Where a session's child is. -/
inductive ChildState where
  /-- Started, and its probe not yet answered. -/
  | starting
  /-- Its probe was answered: it takes commands. -/
  | ready
  /-- It failed, and the session ended. -/
  | gone
  deriving DecidableEq, Repr, Inhabited

/-- A session's turn in flight. -/
structure Turn where
  /-- Its number, from 1. -/
  number : Nat
  /-- The input it answers. -/
  input : String
  /-- Whether the child has been handed its command. -/
  handed : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- What a transition hands its caller to do. -/
structure Step where
  /-- Start the child of this epoch, in this directory. -/
  start : Option (Nat × String) := none
  /-- Kill the session's child. -/
  kill : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- What the child's take answers. -/
inductive Taken where
  /-- The child's job is done: the session ended, or the epoch is not its. -/
  | done
  /-- Write this command, and read its answer. -/
  | command (line : String)
  deriving DecidableEq, Repr, Inhabited

/-- How a turn whose input did not elaborate ends. -/
def didNotElaborate : String :=
  "the input did not elaborate; the session's environment is unchanged"

/-- The note an interrupted turn ends with: the environment was reset in
`directory`. -/
def resetNote (directory : String) : String :=
  s!"the environment was reset: a new lake env repl was started in {directory}, so earlier definitions and imports are gone"

/-- Why a session ended whose child failed before it was ready, in
`directory`, for `words`. -/
def didNotStart (directory words : String) : String :=
  s!"lean-project: lake env repl did not start in {directory}: {words}. Add the repl (leanprover-community/repl, at the tag of this project's Lean toolchain) to the requires of {directory}'s lakefile and build it; nothing is installed or fetched for you."

/-- Why a session ended whose ready child ended, in `directory`, for
`words`. -/
def lost (directory words : String) : String :=
  s!"lean-project: the repl in {directory} ended: {words}"

/-- One session's state. -/
structure Session where
  /-- The backend's number for it. -/
  number : Nat
  /-- The directory of its lakefile, where its child runs. -/
  directory : String
  /-- The epoch of its child: 1, and one more at each restart. -/
  epoch : Nat := 1
  /-- Where its child is. -/
  child : ChildState := .starting
  /-- The env of its last successful input; none at first and after a
  reset. -/
  env : Option Nat := none
  /-- How many turns it has started. -/
  turns : Nat := 0
  /-- The turn in flight: started, and not ended. -/
  live : Option Turn := none
  /-- The items added in the turn in flight, or before the first turn. -/
  items : Nat := 0
  /-- The events queued for the next `next`, oldest first. -/
  queue : Array Event := #[]
  /-- Whether it has ended. -/
  ended : Bool := false
  deriving DecidableEq, Repr, Inhabited

namespace Session

/-- A fresh session `number`, whose child runs in `directory`. -/
def new (number : Nat) (directory : String) : Session :=
  { number, directory }

/-- Whether `epoch` is the epoch of `session`'s child, which has not ended. -/
def current (session : Session) (epoch : Nat) : Bool :=
  !session.ended && epoch == session.epoch

/-- `session` with an item of `kind` holding `text` added to the turn in
flight, or before the first turn. -/
def item (session : Session) (kind : ReplApi.Kind) (text : String) : Session :=
  let turn := (session.live.map (·.number)).getD session.turns
  let items := session.items + 1
  { session with
    items,
    queue := session.queue.push (.add { id := s!"{turn}/{items}", kind, content := .plain text }) }

/-- `session` with the turn in flight ended `ending`. -/
def endTurn (session : Session) (ending : ReplApi.TurnEnding) : Session :=
  if session.live.isNone then session
  else
    { session with
      live := none, items := 0, queue := session.queue.push (.turnEnded ending) }

/-- `session` given the input `text`: its turn started, and the input held
for the child; or why it is refused. -/
def input (session : Session) (text : String) : Except Refusal Session :=
  if session.ended then .error .ended
  else
    if session.live.isSome then .error (.refused "a turn is in flight")
    else
      let turn := session.turns + 1
      .ok
        { session with
          turns := turn, live := some { number := turn, input := text }, items := 0
          queue := session.queue.push .turnStarted }

/-- The directory the child of `epoch` starts in, or none when that child is
not to start: the session ended, or the epoch is not its. -/
def begin (session : Session) (epoch : Nat) : Option String :=
  if session.current epoch then some session.directory else none

/-- `session` when the child of `epoch` answered its probe. -/
def ready (session : Session) (epoch : Nat) : Session :=
  if session.current epoch then { session with child := .ready } else session

/-- The child of `epoch`'s take: what it answers now, with `session` after
it, or none when it waits. -/
def take (session : Session) (epoch : Nat) : Option Taken × Session :=
  if !session.current epoch then (some .done, session)
  else
    match session.live with
    | some turn =>
      if session.child == .ready && !turn.handed then
        (some (.command (Protocol.command turn.input session.env)),
          { session with live := some { turn with handed := true } })
      else (none, session)
    | none => (none, session)

/-- The item a message of an answer is. -/
def messageItem (session : Session) (message : Protocol.Message) : Session :=
  match message.severity with
  | .info => session.item .output message.text
  | .warning | .error => session.item (.diagnostic message.line message.column) message.text

/-- `session` when the child of `epoch` answered the turn it was handed with
`reply`, or with a block that is not a reply, whose words it holds. -/
def answered (session : Session) (epoch : Nat) (reply : Except String Protocol.Reply) : Session :=
  if !session.current epoch then session
  else
    match session.live with
    | some { handed := true, .. } =>
      match reply with
      | .ok (.answered env messages) =>
        let session := messages.foldl messageItem session
        if messages.any (·.severity == .error) then session.endTurn (.failed didNotElaborate)
        else { (session.endTurn .completed) with env := some env }
      | .ok (.refused message) => (session.item .error message).endTurn (.failed message)
      | .error words => (session.item .error words).endTurn (.failed words)
    | _ => session

/-- `session` when the child of `epoch` failed, for `words`: the session
ended with no restart (the module docs). -/
def childFailed (session : Session) (epoch : Nat) (words : String) : Session :=
  if !session.current epoch then session
  else
    let text :=
      if session.child == .ready then lost session.directory words
      else didNotStart session.directory words
    let failed := { session with child := .gone }
    let failed :=
      if session.live.isSome then (failed.item .error text).endTurn (.failed text)
      else if session.turns == 0 then failed.item .error text else failed
    { failed with
      ended := true, queue := failed.queue.push (.ended (.failed text)) }

/-- `session` interrupted: with a turn in flight, the reset note and the
turn's end, and the child of the next epoch to start (the module docs). -/
def interrupt (session : Session) : Session × Step :=
  if session.ended || session.live.isNone then (session, {})
  else
    let reset := (session.item .note (resetNote session.directory)).endTurn .interrupted
    let epoch := session.epoch + 1
    ({ reset with
        epoch, child := .starting, env := none },
      { start := some (epoch, session.directory) })

/-- `session` stopped: a turn in flight ended interrupted, then the session,
and its child to kill. A session already ended changes nothing. -/
def stop (session : Session) : Session × Step :=
  if session.ended then (session, {})
  else
    let session := session.endTurn .interrupted
    ({ session with
        ended := true, queue := session.queue.push (.ended .stopped) },
      { kill := true })

/-- The events queued, and `session` with none. -/
def drain (session : Session) : Array Event × Session :=
  (session.queue, { session with queue := #[] })

end Session

end ReplLeanProject
