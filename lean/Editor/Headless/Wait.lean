import Editor.Bound
import Editor.Job.Activity

/-!
# A driver's wait, judged

What a driver's wait for its host came to (`Wait`), and the verdict of each
of its rounds (`Round.judge`), one for both drivers: the real host's wait
(`Host.waitWhile`, `Editor/Headless.lean`), which posts a marker and waits
for the loop's thread to answer it, and a stepped host's
(`Stepped.waitWhile`, `Editor/Headless/Stepped.lean`), which drains its
queue on its caller's thread. Each driver brings its loop up to date in its
own way, reads what the round found into a `Round` (through
`Wait.Kind.judge`, `Editor/Headless.lean`), and acts on the verdict: only
how a round reaches the loop and what a block waits on differ between
them, so the two waits cannot come to mean different things. What each
kind of wait waits for, a settle's, a join's or an advance's, is said once
too, beside the progress it reads (`Wait.Kind`, `Editor/Headless.lean`).

The verdict, once the loop is up to date:

- the wait is no longer busy: it is over, `settled`;
- the host is **idle**: it keeps a count (`Job.Activity.tracked`), the
  count is 0 at the epoch the round began with
  (`Job.Activity.Seen.idleSince`), and the fake clock, if the host has one,
  holds no wait that is due. Nothing left can run, so nothing can end what
  the wait is for: it is answered with the wait's idle outcome (`still`), when
  it has one. A wait with none, a `settle`'s, goes on, for what only its
  guard can end;
- the count is 0 but moved during the round, or 0 with a fake-clock wait
  due: another round at once, which says whether the host is idle now;
- otherwise the wait's guard has run out, a hang (`hung`), or it blocks on
  work still running: on the count's next change after the epoch it read,
  and on what else its driver wakes it with.

A host that keeps no count is never idle and never goes round again at
once.

## At the rest of a stepped host's fakes

A stepped host whose collaborators are the fakes its driver steps
(`Stepped.Work`, `Editor/Headless/Stepped.lean`) is judged otherwise, and
never by the activity count: its driver runs rounds, each draining the
queue through the turn and then stepping the fakes until none can run,
until a round moves nothing. That is the **rest**, and what it found is a
`Rest`, judged by `Rest.judge`:

- the wait is no longer busy: `settled`;
- busy with a reload in flight (`offThread`), the one piece of work that
  runs off the driver's thread (the real elaborator, on the reload's own
  task): a block on the queue's next push, the reload's wake-up
  (`blockOnReload`), or, once the wait's guard has run out, the hang
  (`hung`), said once;
- busy with nothing off the thread: nothing left can run, so the wait's
  idle outcome (`still`) at once, or `working` for a wait with none (a
  `settle`'s), and never a hang.

`Rest` has no field for the count, so the verdict cannot read it.

## A block on a watched value

A host that keeps no count (the window mode's) blocks on its progress
instead, which it reads as a watched value (`Watched`): the value with the
epoch it was read at, and a wait for the next change. `Watched.blockWhile`
blocks until what the wait is for no longer holds of the value, the loop
ends or the guard runs out.

This module imports nothing that imports `Editor.Ffi`, so the model
tests pin both verdicts (`ModelTest/Editor/Headless/Wait.lean`).
-/

namespace Editor.Headless

/-- What a driver's wait for the editor thread came to. -/
inductive Wait where
  /-- The editor thread has handled everything sent so far, and what the wait
  was for is over: no reload is running, for a `settle`, and no job, for a
  `join`. -/
  | settled
  /-- A hang: the wait reached its guard with the editor thread up to date
  and a reload still running. -/
  | reloading
  /-- The wait found the host idle (`Round.judge`) with what it was for
  still not over: for a `join`, a job still running that nothing left to
  run could end. Not a hang: nothing would change however long it waited. -/
  | working
  /-- A hang: the wait reached its guard before the editor thread had
  handled everything sent to it: it is still inside an event. -/
  | unanswered
  /-- The editor thread's loop has ended: a command quit the editor, or the
  window was asked to close. Nothing more will be handled. -/
  | ended
  /-- A hang: a `join` or an `advance` reached its guard with the host not
  idle, work still running that could end what it waits for. -/
  | busy
  deriving DecidableEq, Repr

/-- What one round of a wait found, once its driver had the loop up to
date: what the round's verdict is made of (`Round.judge`). -/
structure Round where
  /-- Whether what the wait waits for still holds of the loop's progress. -/
  busy : Bool
  /-- Whether the host keeps an activity count (`Job.Activity.tracked`). -/
  tracked : Bool
  /-- The count and its epoch as the round began, before the loop was
  brought up to date. -/
  before : Job.Activity.Seen
  /-- The count and its epoch once it was. -/
  now : Job.Activity.Seen
  /-- Whether the host's fake clock, if it has one, holds a wait that is
  due now. -/
  due : Bool
  /-- How many milliseconds are left before the wait's guard. -/
  remaining : Nat
  /-- What the wait answers once the host is idle with it still busy, if
  it answers anything then: `working` for a join's, a stall for an
  advance's, none for a settle's. -/
  still : Option Wait
  /-- What the wait answers at its guard: the hang. -/
  hung : Wait

/-- What a round of a wait comes to (`Round.judge`). -/
inductive Round.Verdict where
  /-- The wait is over and answers this: `settled`, or its idle outcome. -/
  | answer (wait : Wait)
  /-- Another round at once: the count moved, or a fake-clock wait is due. -/
  | again
  /-- The wait's guard ran out: it says the hang once and answers this. -/
  | hang (wait : Wait)
  /-- Work is still running: the wait blocks until the count changes after
  `since`, or its driver wakes it otherwise, and then goes round again. -/
  | block (since : Nat)
  deriving DecidableEq, Repr

/-- The verdict of a wait's round (the module docs). -/
def Round.judge (round : Round) : Round.Verdict :=
  if !round.busy then .answer .settled
  else
    let idle := round.tracked && round.before.idleSince round.now && !round.due
    match idle, round.still with
    | true, some still => .answer still
    | _, _ =>
      if round.tracked && !idle && round.now.running == 0 then .again
      else if round.remaining == 0 then .hang round.hung else .block round.now.epoch

/-- What a stepped host's wait over its fakes found at their rest (the
module docs, "At the rest of a stepped host's fakes"): what its verdict
(`Rest.judge`) is made of. It has no activity count. -/
structure Rest where
  /-- Whether what the wait waits for still holds of the loop's progress. -/
  busy : Bool
  /-- Whether a reload is in flight, its elaboration on a task of its own:
  the one piece of work off the driver's thread (`Progress.reloading`). -/
  offThread : Bool
  /-- How many milliseconds are left before the wait's guard. -/
  remaining : Nat
  /-- What the wait answers at rest with it still busy and nothing off the
  thread: `working` for a join's, a stall for an advance's, none for a
  settle's, which then answers `working`. -/
  still : Option Wait
  /-- What the wait answers once its guard has run out on a block: the
  hang. -/
  hung : Wait

/-- What a stepped wait's rest comes to (`Rest.judge`). -/
inductive Rest.Verdict where
  /-- The wait is over and answers this. -/
  | answer (wait : Wait)
  /-- The wait's guard ran out on a reload in flight: it says the hang once
  and answers this. -/
  | hang (wait : Wait)
  /-- A reload is in flight: the wait blocks on the queue's next push, the
  reload's wake-up, and then goes to rest again. -/
  | blockOnReload
  deriving DecidableEq, Repr

/-- The verdict of a stepped wait at the rest of its fakes (the module
docs, "At the rest of a stepped host's fakes"). -/
def Rest.judge (rest : Rest) : Rest.Verdict :=
  if !rest.busy then .answer .settled
  else
    if rest.offThread then if rest.remaining == 0 then .hang rest.hung else .blockOnReload
    else .answer (rest.still.getD .working)

/-! ## A watched value, and the block on it

A value one thread publishes and another waits on, such as a real host's
progress, is watched through a `Watched`: the value with the epoch it was
read at, and a wait for the first change after an epoch. A wait on a host
that keeps no activity count blocks on it (`Watched.blockWhile`). -/

/-- A value one thread publishes and another watches. -/
structure Watched (α : Type) where
  /-- The value and its epoch, read in one step. -/
  seen : IO (α × Nat)
  /-- A task that ends at the first change after `epoch`, or at once if the
  epoch has already moved past it. -/
  changedSince : Nat → BaseIO (Task Unit)

/-- What ended a block on a watched value (`Watched.blockWhile`). -/
inductive Unblocked where
  /-- What the wait was for no longer holds of the value. -/
  | notBusy
  /-- The task the block was also waiting on (the loop's) has ended. -/
  | ended
  /-- The block's guard ran out first. -/
  | guard
  deriving DecidableEq, Repr

/-- The poll of a block on a watched value: what the block is for is looked
at again each millisecond, until the guard (follow-up
window-mode-waits-poll-progress). -/
def untrackedPoll : RealTime :=
  .under "the poll of a wait on a host that keeps no count" 1

/-- Blocks while `busy` holds of `watched`'s value, from `epoch`, the epoch
of the reading the caller judged busy: until it no longer holds
(`notBusy`), `ended` has ended (`ended`), or the guard of `deadline` has
run out (`guard`). -/
def Watched.blockWhile {α : Type} (watched : Watched α) (epoch : Nat) (busy : α → IO Bool)
    (ended : Task Unit) (deadline : HangGuard.Deadline) : IO Unblocked := do
  let _ := epoch
  repeat
    if ← IO.hasFinished ended then
      return .ended
    let (value, _) ← watched.seen
    unless ← busy value do
      return .notBusy
    if ← deadline.expired then
      return .guard
    RealTime.sleep untrackedPoll
  return .ended

end Editor.Headless
