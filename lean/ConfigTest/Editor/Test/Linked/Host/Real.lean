import ConfigTest.Editor.Headless
import ConfigTest.Editor.Test.Linked.Host
import Editor.RealHost

/-!
# Config tests: the linked kit's real-host brackets, over a real loop thread

A module of the wiring set (`AGENTS.md`, "Deterministic concurrency in
tests"; `docs/dev-practices/real-thread-checks.md`), beside the mirror of
`Editor/Test/Linked/Host.lean`, which keeps its stepped checks and the
checks of the queue's bracket over plain bodies (`realBracketChecks`): the
real host's adapter has no module of its own (rule 3 of
`real-thread-checks.md`).

**The real adapter.** The linked kit's real-host brackets (`hostingReal`,
`onRealStage`) over the library's editor queue. **Why a real thread.** The
library's editor queue is shared by every real host of the process, and
only a real loop thread pulls it: what a real host leaves there is what the
next real host would take.

`realHostQueueChecks`, each with what pins the ordering it touches:
- a real host whose loop's end cancels its job leaves the library's editor
  queue empty when its bracket returns, and the next real host starts on it
  with nothing of the first: the loop's end waits for every job it
  cancelled (`Running.wind`, the stage's `endCancelled`;
  `ModelTest.activityRunnerChecks`, and `ConfigTest.protocolContractChecks`'
  "a stepped host's loop's end waits for the jobs cancelled before it"), so
  the job's wake-up is on the queue when the loop has ended, and the check
  sees the bracket take it; how the bracket judges what it takes is
  `realBracketChecks`';
- a real host's bracket started with an event of another source on the
  queue fails at once, naming it, and starts no loop: wiring only, the
  bracket's start before the host's (`realBracketChecks` pins the refusal
  itself).
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.ConfigTest.Editor.Test.Linked.Host.Real : Editor.WiringSet :=
  .wiring
    "the linked kit's real-host brackets (hostingReal, onRealStage) over the library's editor queue"
    "the library's editor queue is shared by every real host of the process, and only a real loop thread pulls it"

namespace ConfigTest

open Editor
open Editor.Test.Linked

/-- The checks of the real-host brackets over the library's editor queue (this module's doc says what pins each). -/
def realHostQueueChecks (context : Context) : List Check :=
  [{  name :=
        "a real host whose loop's end cancels its job leaves the library's editor queue empty when its bracket returns, and the next real host starts on it with nothing of the first"
      run := do
        let first ← Stage.new context context.elaborator (memorySource []) { jobs := #[countJob] }
        -- The job sleeps on the stage's fake clock, which nothing moves: the
        -- loop's end cancels it, and its wake-up is posted under the
        -- stage's `jobs` id, with the job's id, before the loop has ended.
        -- The bracket hands back what it took, so the check sees that the
        -- first host did leave its wake-up there for the bracket to take.
        let (firstHeld, taken) ←
          leavingLibraryQueueReal (hostSources first.collaborators) <|
              Headless.withHost first.collaborators (guard := hangGuard) (grace := some hangGuard)
                fun host => do
                host.send (.spawn "count")
                host.settle hangGuard
        let woke :=
          (taken.map fun event => (event.source.id, event.code)).contains
            (first.collaborators.jobs, 1)
        let left ← takeLibraryQueue
        let second ← Stage.new context context.elaborator (memorySource [])
        let secondHeld ← onRealStage second fun _ _ => pure true
        saw (firstHeld && woke && left.isEmpty && secondHeld)
            s!"the first host held {firstHeld}; its bracket took {taken.map describeQueued} (the first host's job's wake-up is under {first.collaborators.jobs}, code 1: taken {woke}); the queue then held {left.map describeQueued}; the second host held {secondHeld}" },
    { name :=
        "a real host's bracket started with an event of another source on the library's editor queue fails at once, naming it, starts no loop, and leaves the queue empty"
      run := do
        let stage ← Stage.new context context.elaborator (memorySource [])
        let left ← context.ids.modifyGet fun next => (next, next + 1)
        unless ← Ffi.postEvent .editor left 7 "left by another check" do
          return ← saw false "the library's editor queue refused the post"
        let before ← context.realLoops.get
        let refused ←
          try
            discard <| onRealStage stage fun _ _ => pure true
            pure none
          catch error =>
            pure (some (toString error))
        let after ← context.realLoops.get
        let queue ← takeLibraryQueue
        let named :=
          match refused with
          | some why =>
            (why.splitOn s!" {left} ").length > 1 &&
              (why.splitOn "left by another check").length > 1
          | none => false
        saw (named && after == before && queue.isEmpty)
            s!"refused={refused} real loops {before} then {after}; the queue then held {queue.map describeQueued}" }]

end ConfigTest
