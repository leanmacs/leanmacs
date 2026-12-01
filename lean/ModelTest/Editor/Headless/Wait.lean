import Editor.Headless.Wait
import ModelTest.Check

/-!
# Model tests: `Editor/Headless/Wait.lean`

The model tests of a driver's wait's round judgement (`Round.judge`), the
one both drivers' waits call, the real host's and a stepped one's:
`waitRoundChecks`; and of a stepped host's wait over its fakes, judged at
their rest (`Rest.judge`): `restVerdictChecks`; and of the untracked block on a
watched value (`Watched.blockWhile`) over a fake and over the real host's
published progress (`Published`): `untrackedWaitChecks`. The root module
`ModelTest` runs them; its module doc says what they show.
-/

namespace ModelTest

open Editor
open Editor.Headless

/-- A round of a `join` that found a job still running, the count at 1 at
the epoch it began with, a minute left before its guard: each check changes
what it is about. -/
def busyRound : Round :=
  { busy := true, tracked := true, before := { running := 1, epoch := 4 },
    now := { running := 1, epoch := 4 }, due := false, remaining := 60000, still := some .working,
    hung := .busy }

/-- The checks of a wait's round judgement, each a pure verdict. -/
def waitRoundChecks : List Check :=
  [{  name := "a round whose wait is no longer busy is settled, whatever else it found"
      run := do
        let done : Round := { busyRound with busy := false }
        return Round.judge done == .answer .settled &&
            Round.judge
                { done with
                  now := { running := 0, epoch := 9 }, remaining := 0 } ==
              .answer .settled &&
            Round.judge { done with tracked := false } == .answer .settled },
    { name :=
        "a busy round at idle, the count 0 at the epoch it began with and no fake-clock wait due, answers the wait's idle outcome"
      run := do
        let idle : Round :=
          { busyRound with
            before := { running := 0, epoch := 4 }, now := { running := 0, epoch := 4 } }
        return Round.judge idle == .answer .working &&
            Round.judge { idle with still := some .ended } == .answer .ended &&
            Round.judge { idle with remaining := 0 } == .answer .working },
    { name :=
        "a busy round at idle whose wait has no idle outcome, a settle's, blocks until its guard, then hangs"
      run := do
        let idle : Round :=
          { busyRound with
            before := { running := 0, epoch := 4 }, now := { running := 0, epoch := 4 },
            still := none, hung := .reloading }
        return Round.judge idle == .block 4 &&
            Round.judge { idle with remaining := 0 } == .hang .reloading },
    { name :=
        "a busy round with the count 0 but moved since it began, or 0 with a fake-clock wait due, goes round again, even at its guard"
      run := do
        let moved : Round :=
          { busyRound with
            before := { running := 1, epoch := 4 }, now := { running := 0, epoch := 5 } }
        let due : Round :=
          { busyRound with
            before := { running := 0, epoch := 4 }, now := { running := 0, epoch := 4 },
            due := true }
        return Round.judge moved == .again && Round.judge { moved with remaining := 0 } == .again &&
            Round.judge due == .again &&
            Round.judge { due with still := none } == .again },
    { name :=
        "a busy round with work still running blocks on the count's next change after the epoch it read, and at its guard hangs with the wait's hang outcome"
      run := do
        let moved : Round := { busyRound with now := { running := 2, epoch := 7 } }
        return Round.judge busyRound == .block 4 && Round.judge moved == .block 7 &&
            Round.judge { busyRound with remaining := 0 } == .hang .busy },
    { name :=
        "a busy round of a host that keeps no count is never idle and never goes round again: it blocks, then hangs at its guard"
      run := do
        let untracked : Round :=
          { busyRound with
            tracked := false, before := { running := 0, epoch := 0 },
            now := { running := 0, epoch := 0 } }
        return Round.judge untracked == .block 0 &&
            Round.judge { untracked with now := { running := 0, epoch := 3 } } == .block 3 &&
            Round.judge { untracked with remaining := 0 } == .hang .busy }]

/-- A rest of a `join` with a job still running and nothing off the
caller's thread, a minute left before its guard: each check changes what it
is about. -/
def busyRest : Rest :=
  { busy := true, offThread := false, remaining := 60000, still := some .working, hung := .busy }

/-- The checks of a stepped wait's verdict at the rest of its fakes, each a
pure verdict, one a branch of `Rest.judge`. -/
def restVerdictChecks : List Check :=
  [{  name := "a rest whose wait is no longer busy is settled, whatever else it found"
      run := do
        let done : Rest := { busyRest with busy := false }
        return Rest.judge done == .answer .settled &&
            Rest.judge
                { done with
                  offThread := true, remaining := 0 } ==
              .answer .settled },
    { name :=
        "a busy rest with a reload in flight blocks on the reload's wake-up, even for a wait with an idle outcome"
      run := do
        let reloading : Rest := { busyRest with offThread := true }
        return Rest.judge reloading == .blockOnReload &&
            Rest.judge
                { reloading with
                  still := none, hung := .reloading } ==
              .blockOnReload },
    { name :=
        "a busy rest with nothing off the thread answers the wait's idle outcome at once, or working for a wait with none, never a hang, even at its guard"
      run := do
        return Rest.judge busyRest == .answer .working &&
            Rest.judge { busyRest with still := some .settled } == .answer .settled &&
            Rest.judge
                { busyRest with
                  still := none, hung := .reloading } ==
              .answer .working &&
            Rest.judge { busyRest with remaining := 0 } == .answer .working },
    { name :=
        "a busy rest blocked on a reload in flight whose guard has run out hangs, with the wait's hang"
      run := do
        let reloading : Rest :=
          { busyRest with
            offThread := true, remaining := 0 }
        return Rest.judge reloading == .hang .busy &&
            Rest.judge { reloading with hung := .reloading } == .hang .reloading }]

/-! ## A block on a watched value

The untracked block (`Watched.blockWhile`) and the real host's published
progress (`Published.watched`) are held to one contract
(`watchedProperties`): the same properties run over a hand-written fake of
`Watched` and over `Published`, each through a probe that records every
read and every arm. -/

/-- A watched value under test: the `Watched` a block runs on, and how a
check publishes to it. The value is whether the block's wait is busy. -/
structure WatchedSource where
  /-- What the block watches. -/
  watched : Watched Bool
  /-- Publishes a value: the epoch moves, and a wait for the next change
  wakes. -/
  publish : Bool → IO Unit

/-- The fake: the value, its epoch and every wait armed on it, each woken by
the next publish. It keeps a list of waiters where `Published` keeps at most
one, so the two are two implementations of the port. -/
def fakeWatched : IO WatchedSource := do
  let state ← IO.mkRef ((true, 0, #[]) : Bool × Nat × Array (IO.Promise Unit))
  return {
      watched :=
        { seen := do
            let (value, epoch, _) ← state.get
            return (value, epoch)
          changedSince := fun since => do
            let fresh ← IO.Promise.new
            let armed ←
              state.modifyGet fun (value, epoch, waiters) =>
                  if epoch != since then (false, (value, epoch, waiters))
                  else (true, (value, epoch, waiters.push fresh))
            if armed then
              return fresh.result?.map (sync := true) fun _ => ()
            return Task.pure () }
      publish := fun value => do
        let waiters ← state.modifyGet fun (_, epoch, waiters) => (waiters, (value, epoch + 1, #[]))
        for waiter in waiters do
          waiter.resolve () }

/-- `Published` as a source: the real host's progress, over a value. -/
def publishedWatched : IO WatchedSource := do
  let published ← Published.new true
  return { watched := published.watched, publish := fun value => published.publish value }

/-- How many epochs a probe follows: an arm at an epoch below this resolves
its promise in `Probe.armed`. -/
def probeEpochs : Nat :=
  16

/-- A source watched through a recorder: every read with the epoch it
returned, every arm with its epoch, a promise for each epoch resolved by an
arm at it, and one resolved by a read at an epoch no publish had moved past
the epoch last known (`known`: the block's start, then each read's). -/
structure Probe where
  /-- The source. -/
  source : WatchedSource
  /-- The epochs the reads returned, in order. -/
  reads : IO.Ref (Array Nat)
  /-- The epochs the arms were at, in order. -/
  arms : IO.Ref (Array Nat)
  /-- The epoch last known. -/
  known : IO.Ref Nat
  /-- Resolved by a read at an epoch no publish has moved past `known`. -/
  staleRead : IO.Promise Unit
  /-- Resolved, for each epoch below `probeEpochs`, by an arm at it. -/
  armed : Array (IO.Promise Unit)

/-- A probe over `source` that knows the epoch `known`. -/
def Probe.over (source : WatchedSource) (known : Nat) : IO Probe := do
  let mut armed := #[]
  for _ in [0:probeEpochs] do
    armed := armed.push (← IO.Promise.new)
  return {
      source, reads := ← IO.mkRef #[], arms := ← IO.mkRef #[], known := ← IO.mkRef known
      staleRead := ← IO.Promise.new, armed }

/-- What the block watches through the probe: the source's value, each read
and arm recorded. -/
def Probe.watched (probe : Probe) : Watched Bool :=
  { seen := do
      let (value, epoch) ← probe.source.watched.seen
      probe.reads.modify (·.push epoch)
      let known ← probe.known.modifyGet fun known => (known, epoch)
      if epoch <= known then
        probe.staleRead.resolve ()
      return (value, epoch)
    changedSince := fun epoch => do
      probe.arms.modify (·.push epoch)
      if let some armed := probe.armed[epoch]? then
        armed.resolve ()
      probe.source.watched.changedSince epoch }

/-- Whether the block armed at `epoch` before any stale read, waited for on
whichever comes first, under a hang guard on the arm. -/
def Probe.armedFirst (probe : Probe) (epoch : Nat) : IO Bool := do
  let some armed := probe.armed[epoch]? | return false
  let first : IO.Promise Bool ← IO.Promise.new
  discard <| BaseIO.mapTask (fun _ => first.resolve true) armed.result? (sync := true)
  discard <| BaseIO.mapTask (fun _ => first.resolve false) probe.staleRead.result? (sync := true)
  let came ← (HangGuard.on s!"the block's arm at epoch {epoch}" 130000).within first.result?
  return came == some (some true) && !(← probe.staleRead.isResolved)

/-- A block of the probe's from `epoch` while the value is true, on a
dedicated task, with the end it also waits on, which the check resolves once
it is done, and its guard `guard`: by default far longer than any check. -/
def Probe.block (probe : Probe) (epoch : Nat)
    (guard : HangGuard := HangGuard.on "the block's end, once its value is not busy" 130000) :
    IO (Task (Except IO.Error Unblocked) × IO.Promise Unit) := do
  let ended : IO.Promise Unit ← IO.Promise.new
  let deadline ← guard.deadline
  let block ←
    IO.asTask (prio := .dedicated)
        (probe.watched.blockWhile epoch pure (ended.result?.map (sync := true) fun _ => ())
          deadline)
  return (block, ended)

/-- What a block came to, waited for under a hang guard on its answer, and
then its end let go so that no block outlives its check. -/
def Probe.answer (block : Task (Except IO.Error Unblocked)) (ended : IO.Promise Unit) :
    IO (Option Unblocked) := do
  let answer ← (HangGuard.on "the block's answer" 130000).within block
  ended.resolve ()
  discard <| IO.wait block
  return answer.bind (·.toOption)

/-- The contract of a watched value and the block on it, over the source
`make` builds; `what` names the source. -/
def watchedProperties (what : String) (make : IO WatchedSource) : List Check :=
  [{  name := s!"{what}: a publish wakes a wait armed for the next change"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        let changed ← source.watched.changedSince epoch
        let before ← IO.hasFinished changed
        source.publish true
        let woke ← (HangGuard.on "the wait's wake on the publish" 130000).within changed
        return !before && woke.isSome },
    { name := s!"{what}: a wait armed at an epoch that has already moved ends at once"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        source.publish true
        IO.hasFinished (← source.watched.changedSince epoch) },
    { name := s!"{what}: the untracked block reads the value only when its epoch has changed"
      run := do
        let source ← make
        for _ in [0:4] do
          source.publish true
        let probe ← Probe.over source 4
        let (block, ended) ← probe.block 4
        let first ← probe.armedFirst 4
        source.publish true
        let second ← probe.armedFirst 5
        source.publish false
        let answer ← Probe.answer block ended
        return first && second && answer == some .notBusy && (← probe.reads.get) == #[5, 6] &&
            (← probe.arms.get) == #[4, 5] },
    { name :=
        s!"{what}: a publish made while the untracked block is armed wakes it with no time passing"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        let probe ← Probe.over source epoch
        let (block, ended) ← probe.block epoch
        let armed ← probe.armedFirst epoch
        source.publish false
        let answer ← Probe.answer block ended
        return armed && answer == some .notBusy },
    { name :=
        s!"{what}: a publish between the reading a round judged and its block is not missed: the block goes on from that reading's epoch"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        source.publish false
        let probe ← Probe.over source epoch
        let (block, ended) ← probe.block epoch
        let answer ← Probe.answer block ended
        return answer == some .notBusy && (← probe.reads.get) == #[epoch + 1] },
    { name :=
        s!"{what}: a block armed at its epoch ends when the loop ends, with no publish and no read"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        let probe ← Probe.over source epoch
        let (block, ended) ← probe.block epoch
        let armed ← probe.armedFirst epoch
        ended.resolve ()
        let answer ← Probe.answer block ended
        return armed && answer == some .ended && (← probe.reads.get) == #[] },
    { name := s!"{what}: a block whose guard has already run out answers the guard, with no read"
      run := do
        let source ← make
        let (_, epoch) ← source.watched.seen
        let probe ← Probe.over source epoch
        let (block, ended) ←
          probe.block epoch (HangGuard.held "a block's guard, run out before the block begins" 0)
        let answer ← Probe.answer block ended
        return answer == some .guard && (← probe.reads.get) == #[] }]

/-- The checks of the untracked block and of the real host's published
progress, one contract over the fake and over `Published`. -/
def untrackedWaitChecks : List Check :=
  watchedProperties "the fake watched value" fakeWatched ++
    watchedProperties "the published value" publishedWatched

end ModelTest
