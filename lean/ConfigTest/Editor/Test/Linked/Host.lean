import ConfigTest.Check
import ConfigTest.Support.Configs
import Editor.Headless
import Editor.Job.ProtocolContract
import Editor.Job.Real
import Editor.SyntaxTree.DeliveryContract
import Editor.SyntaxTree.Fake
import Editor.Test.Linked.Host

/-!
# Config tests: `Editor/Test/Linked/Host.lean`

The tests of the stage makers a host check gets its fakes from that no
other check reaches: `stageMakerChecks`. A stepped stage (`Stage.stepped`):
its job runs only on the session's step, every piece, completion and
request on the check's thread; a step leaves a job asleep on the clock
held and the rest quiescent; the loop's end steps a cancelled job that was
never stepped to its end; a check that leaves a completion unstepped fails
at the bracket; a package's Lean service is made over the stepped
completions and its waits complete only on a step; a stepped stage refuses the library's services and a real
host refuses it, and refuses a stage stepped already; a stall is said at
once; the loop's end throws, naming the job, when a cancelled job has not
ended and nothing of the fakes can run; and a session's ask throws a stall
when a restore is in flight and nothing of the fakes can run. A stage's
fake syntax service (`Stage.fakeSyntaxService`) on a stepped host: it is
the host's syntax handler, it learns a text from the stage's published
table, and each step posts a `parsed` event to the stage's memory queue
that the host's loop takes. And `realBracketChecks`: a real host's bracket
of the library's editor queue (`leavingLibraryQueueReal`), over plain
bodies that post to the queue themselves, with no host; the brackets over a
real loop are `ConfigTest/Editor/Test/Linked/Host/Real.lean`'s. The root
module `ConfigTest` runs them; its module doc says what they show.
-/

namespace ConfigTest

open Editor
open Editor.Test.Linked

/-- The last snapshot the stage's published table holds, with its text,
among the first `count` ids; `none` if it holds none of them. -/
def lastPublished (published : SnapshotReader) (count : Nat := 64) :
    IO (Option (SnapshotId × String)) := do
  let mut last := none
  for index in [0:count] do
    let id : SnapshotId := ⟨index⟩
    if let some text← Job.realSnapshots published id then
      last := some (id, text)
  return last

/-- The text `stageMakerChecks` types into the scratch buffer: a json list
of two numbers, which the query captures. -/
def typedJson : String :=
  "[1, 2]"

/-- The scene counts the host said, oldest first: each `published <n>` line
of the stage's output. -/
def publishedCounts {β σ : Type} (stage : Stage β σ) : IO (Array Nat) := do
  return (← stage.output.get).filterMap fun line =>
      match line.splitOn "published " with
      | ["", rest] => rest.toNat?
      | _ => none

/-- What compiled code hands the stepped stage's checks: the job `load`,
which loads `/stage/a.txt`, and the command `load-it`, which starts it, with
`nappingCompiled`'s job `nap` and command `rest`. -/
def loadingCompiled : Compiled :=
  { nappingCompiled with
    commands :=
      nappingCompiled.commands ++
        #[{ name := "load-it", action := .plain (discard <| startJob "load") }]
    jobs :=
      nappingCompiled.jobs ++
        #[{ name := "load", work := fun _ => ProtocolContract.loader "/stage/a.txt" }] }

/-- The files the stepped stage's checks load from: `/stage/a.txt`. -/
def stageFiles : FileModel :=
  (({} : FileModel).withDirectory "/stage").withFile "/stage/a.txt" "a\n".toUTF8

/-- A stepped stage (`Stage.stepped`) over `loadingCompiled` and
`stageFiles`. -/
def steppedStage (context : Context) : IO (Stage Config.Elaborate.Base Config.Elaborate.Handle) :=
  do
  (← Stage.new context context.elaborator (memorySource []) loadingCompiled).stepped stageFiles

/-- What the counter service of `packageFakeChecks` answers: how many
requests it had answered before. -/
structure Counted where
  /-- The count. -/
  count : Nat
  deriving TypeName

/-- A package's own fake written in the test (`Job.PackageFake`): the service
`counter`, which holds every request it is handed until the check lets them
go (`release`), and then completes them through the stepped services' pump;
with the threads that started and took them. -/
structure CounterFake where
  /-- The waits it holds, oldest first. -/
  held : IO.Ref (Array UInt64)
  /-- The waits let go and not yet taken. -/
  released : IO.Ref (Array UInt64)
  /-- The threads its starts and takes ran on, oldest first. -/
  threads : IO.Ref (Array UInt64)
  /-- How it completes a wait, once the stage has made it. -/
  complete : IO.Ref (UInt64 → BaseIO Unit)

/-- A counter fake holding nothing. -/
def CounterFake.new : BaseIO CounterFake :=
  return {
      held := ← IO.mkRef #[], released := ← IO.mkRef #[], threads := ← IO.mkRef #[]
      complete := ← IO.mkRef fun _ => pure () }

/-- Lets every wait the counter holds go: each is completed as the stage
said, through the stepped services' pump. -/
def CounterFake.release (counter : CounterFake) : IO Unit := do
  let held ← counter.held.modifyGet fun held => (held, #[])
  counter.released.modify (· ++ held)
  let complete ← counter.complete.get
  for id in held do
    complete id

/-- The counter as the stage's package fake. -/
def CounterFake.packageFake (counter : CounterFake) : Job.PackageFake where
  name := "counter"
  make completions answer := do
    counter.complete.set (answer.complete completions)
    return {
        service :=
          { name := "counter"
            start := fun id _ => do
              counter.threads.modify (·.push (← IO.getTID))
              counter.held.modify (·.push id)
              return true
            take := fun id _ => do
              counter.threads.modify (·.push (← IO.getTID))
              counter.released.modify (·.filter (· != id))
              return .ok (.mk ({ count := 1 } : Counted))
            cancel := fun id => do
              counter.held.modify (·.filter (· != id))
              counter.released.modify (·.filter (· != id))
            flush := fun id => answer.complete completions id }
        quiescent := do
          return (← counter.held.get).isEmpty && (← counter.released.get).isEmpty }

/-- The counter as a service a package brings written in Lean
(`PackageService.Maker`): made by the stage over its completer, which it
completes its waits through once the check lets them go. -/
def CounterFake.maker (counter : CounterFake) : PackageService.Maker where
  name := "counter"
  make complete := do
    counter.complete.set complete
    return {
        service :=
          { name := "counter"
            start := fun id _ => do
              counter.threads.modify (·.push (← IO.getTID))
              counter.held.modify (·.push id)
              return true
            take := fun id _ => do
              counter.threads.modify (·.push (← IO.getTID))
              counter.released.modify (·.filter (· != id))
              return .ok (.mk ({ count := 1 } : Counted))
            cancel := fun id => do
              counter.held.modify (·.filter (· != id))
              counter.released.modify (·.filter (· != id))
            flush := complete }
        quiescent := do
          return (← counter.held.get).isEmpty && (← counter.released.get).isEmpty }

/-- The job `count`, which asks the service `counter` and finishes with its
count, and the command `count-it`, which starts it. -/
def countingCompiled : Compiled :=
  { commands := #[{ name := "count-it", action := .plain (discard <| startJob "count") }]
    jobs :=
      #[{ name := "count"
          work := fun _ =>
            Work.of
              (fun _ => PackageService.askAs Counted { service := "counter", operation := "count" })
              fun _ => pure () }] }

/-- The checks of a package's own fake on a stepped stage
(`Job.PackageFake`, `Stage.stepped`). -/
def packageFakeChecks (context : Context) : List Check :=
  [{  name :=
        "a stage stepped with a package's own fake hands the runner its service: a job's request to it is held until the check lets it go, completes only on the session's step, all on the check's thread, and the stage is not quiescent while the fake holds it"
      run := do
        let counter ← CounterFake.new
        let stage ←
          (← Stage.new context context.elaborator (memorySource []) countingCompiled).stepped
              (packageFakes := #[counter.packageFake])
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        let thread ← IO.getTID
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            session.ask [.run "count-it"]
            session.step
            let heldAtRest := (← counter.held.get).size
            let busy := !(← fakes.services.quiescent)
            let unquiet ← fakes.unquiet
            let before ← session.output.get
            counter.release
            let dueBeforeStep := !(← fakes.services.pump.quiescent)
            session.step
            let after ← session.output.get
            let threads ← counter.threads.get
            let finished ← fakes.services.pump.finishedThreads
            saw
                (heldAtRest == 1 && busy && unquiet.any (·.startsWith "the package fake counter") &&
                  !before.contains "job 1 count: ok" &&
                  dueBeforeStep &&
                  after.contains "job 1 count: ok" &&
                  threads.size == 2 &&
                  threads.all (· == thread) &&
                  finished.all (· == thread) &&
                  (← fakes.services.quiescent))
                s!"held {heldAtRest} at rest, busy {busy}, unquiet {unquiet}, due before the step {dueBeforeStep}; output {before} then {after}; the counter on {threads}, completions on {finished}, the check on {thread}" }]

/-- The checks of a service a package brings written in Lean
(`Package.leanServices`) on a stepped stage (`Stage.stepped`). -/
def leanServiceChecks (context : Context) : List Check :=
  [{  name :=
        "a stage stepped over a package that brings a Lean service makes it over the stepped completions: a job's request it parks completes only on the session's step once released, all on the check's thread, and the stage is not quiescent while the service holds the wait"
      run := do
        let counter ← CounterFake.new
        let stage ←
          (←
                Stage.new context context.elaborator (memorySource [])
                    { countingCompiled with
                      packages :=
                        #[{ name := "counting", setup := pure (),
                            leanServices := #[counter.maker] }] }).stepped
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        let thread ← IO.getTID
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            session.ask [.run "count-it"]
            session.step
            let heldAtRest := (← counter.held.get).size
            let busy := !(← fakes.services.quiescent)
            let unquiet ← fakes.unquiet
            let before ← session.output.get
            counter.release
            let dueBeforeStep := !(← fakes.services.pump.quiescent)
            let owed := !(← fakes.services.quiescent)
            session.step
            let after ← session.output.get
            let threads ← counter.threads.get
            let finished ← fakes.services.pump.finishedThreads
            saw
                (heldAtRest == 1 && busy &&
                  unquiet.any (·.startsWith "the package service counter") &&
                  !before.contains "job 1 count: ok" &&
                  dueBeforeStep &&
                  owed &&
                  after.contains "job 1 count: ok" &&
                  threads.size == 2 &&
                  threads.all (· == thread) &&
                  finished.all (· == thread) &&
                  (← fakes.services.quiescent))
                s!"held {heldAtRest} at rest, busy {busy}, unquiet {unquiet}, due before the step {dueBeforeStep}; output {before} then {after}; the counter on {threads}, completions on {finished}, the check on {thread}" }]

/-- The checks of a stepped stage (`Stage.stepped`) and its session's
steps. -/
def steppedStageChecks (context : Context) : List Check :=
  [{  name :=
        "a stepped stage's job runs only on the session's step: asked, its start is held in the fake scheduler and nothing is loaded; stepped to rest, it has loaded and ended, and every piece of its code, its completion, its request and its line are on the check's thread"
      run := do
        let stage ← steppedStage context
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        let thread ← IO.getTID
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            session.ask [.run "load-it"]
            let held ← fakes.services.scheduler.size
            let startedBefore := (← fakes.services.files.started).size
            let before ← session.output.get
            session.step
            let after ← session.output.get
            let pieces ← fakes.services.scheduler.ranThreads
            let finished ← fakes.services.pump.finishedThreads
            let starts ← fakes.services.files.startThreads
            let lines ← session.threads.get
            saw
                (held == 1 && startedBefore == 0 && !before.contains "job 1 load: ok" &&
                  after.contains "job 1 load: ok" &&
                  !pieces.isEmpty &&
                  pieces.all (· == thread) &&
                  !finished.isEmpty &&
                  finished.all (· == thread) &&
                  starts == #[thread] &&
                  lines.all (· == thread) &&
                  (← fakes.services.quiescent))
                s!"held {held} pieces and {startedBefore} loads before the step; output {before} then {after}; pieces on {pieces}, completions on {finished}, loads on {starts}, lines on {lines}, the check on {thread}" },
    { name :=
        "a stepped session's step leaves a job asleep on the fake clock held, with nothing due and its line not printed; once the check moves the clock, a step ends it"
      run := do
        let stage ← steppedStage context
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            session.ask [.run "rest"]
            session.step
            let asleep :=
              (← session.clock.waiting) == 1 && (← fakes.services.scheduler.size) == 1 &&
                (← fakes.services.pump.quiescent) &&
                !(← session.output.get).contains "job 1 nap: ok"
            session.clock.advance 10
            session.step
            saw
                (asleep && (← session.output.get).contains "job 1 nap: ok" &&
                  (← fakes.services.quiescent))
                s!"asleep {asleep}; output {← session.output.get}" },
    { name :=
        "a stepped stage's loop's end steps a job it cancelled that was never stepped to its end, on the check's thread, and leaves its fakes quiescent"
      run := do
        let stage ← steppedStage context
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        let held ← IO.mkRef 0
        let held' := held
        let ended ←
          onStage stage fun drive stage => do
              let session := Session.ofStage drive "/" stage
              session.ask [.run "rest"]
              held'.set (← fakes.services.scheduler.size)
              return true
        let ran ← fakes.services.scheduler.ranThreads
        saw
            (ended && (← held.get) == 1 && ran == #[← IO.getTID] && (← fakes.services.quiescent) &&
              (← stage.clock.waiting) == 0)
            s!"the bracket said {ended}; {← held.get} pieces held at the end; the end ran pieces on {ran}" },
    { name :=
        "a stepped stage's bracket fails a check that left a completion unstepped: the load's completion still due once the loop's end has stepped its cancelled job"
      run := do
        let stage ← steppedStage context
        let some fakes := stage.fakes | saw false "the stepped stage has no fakes"
        let outcome ←
          try
            discard <|
                onStage stage fun drive stage => do
                  let session := Session.ofStage drive "/" stage
                  session.ask [.run "load-it"]
                  -- The job's start alone: its load is started and its
                  -- completion handed to the pump, which is not stepped.
                  discard <| fakes.services.scheduler.step
                  return true
            pure "the bracket returned"
          catch error =>
            pure (toString error)
        saw ((outcome.splitOn "the fake pump holds 1 due completions").length == 2)
            s!"the bracket said: {outcome}" },
    { name := "a stepped stage refuses a stage that is stepped already, saying so"
      run := do
        let stage ← steppedStage context
        let said ←
          try
            discard <| stage.stepped
            pure "it was stepped again"
          catch error =>
            pure (toString error)
        saw (said == "the stage is stepped already") s!"Stage.stepped of a stepped stage: {said}" },
    { name :=
        "a stepped stage's loop's end throws, naming the job, when a job it cancelled has not ended and nothing of the stage's fakes can run"
      run := do
        let stage ← steppedStage context
        -- A job the end is handed that nothing of the fakes can end: the
        -- task of a promise the check holds and never resolves.
        let never : IO.Promise Unit ← IO.Promise.new
        let said ←
          try
            stage.collaborators.endCancelled #[never.result?.map (sync := true) fun _ => ()]
            pure "the end returned"
          catch error =>
            pure (toString error)
        let unresolved := !(← never.isResolved)
        saw
            (unresolved &&
              said ==
                "the loop's end cancelled 1 jobs, and the job 1 of them had not ended when nothing of the stepped host's fakes could run")
            s!"the end said: {said}" },
    { name :=
        "a stepped session's ask throws a stall when a restore is in flight and nothing of the stage's fakes can run: the restore asleep on the fake clock, which only the check moves"
      run := do
        let compiled : Compiled :=
          {
            jobs :=
              #[{ name := Restore.restoreJob
                  work := fun _ => Work.of (fun _ => sleep 10) fun _ => pure () }] }
        let stage ← (← Stage.new context context.elaborator (memorySource []) compiled).stepped
        let stage :=
          { stage with
            collaborators := { stage.collaborators with stateDirectory := some "/state" } }
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            let said ←
              try
                session.ask [.restore none]
                pure "the ask returned"
              catch error =>
                pure (toString error)
            let asleep := (← session.clock.waiting) == 1
            -- The check moves the clock past the restore's sleep and steps it
            -- to its end, so the bracket's settle finds no restore in flight.
            session.clock.advance 10
            session.step
            let ended := !(← session.drive.progress).restoring
            saw
                (said ==
                    "a stall: a restore is in flight and nothing of the stepped stage's fakes can run" &&
                  asleep &&
                  ended)
                s!"the ask said: {said}; the restore asleep on the clock {asleep}, ended once it was moved {ended}" },
    { name :=
        "a stepped session's stepUntil answers false at once on a stall: nothing it steps can move its output to what it waits for"
      run := do
        let stage ← steppedStage context
        onStage stage fun drive stage => do
            let session := Session.ofStage drive "/" stage
            let reached ← session.stepUntil (·.contains "never printed")
            saw (!reached) "stepUntil reached a line no one prints" }]

/-- The checks of the stage makers no other check reaches. -/
def stageMakerChecks (context : Context) : List Check :=
  steppedStageChecks context ++ packageFakeChecks context ++ leanServiceChecks context ++
    [{  name :=
          "a stage's fake syntax service is the host's syntax handler: it learns the text the host published of what was typed, from the stage's table, refuses its captures as not parsed until the check steps it, and its step posts one `parsed` event to the stage's memory queue, which the stepped host's loop takes and answers with one scene"
        run := do
          let stage ←
            Stage.new context context.elaborator (memorySource [])
                {
                  commands :=
                    #[{ name := "type-json"
                        action :=
                          .call fun call => do
                            discard <| call.target.window.id.insertAtSelections typedJson }] }
          let (stage, fake) ← stage.fakeSyntaxService
          let thread ← IO.getTID
          onStage stage fun drive stage => do
              drive.send (.run "type-json")
              unless ← drive.settle hangGuard do
                return false
              let some (snapshot, text) ←
                lastPublished
                    stage.collaborators.published.reader | saw false "no snapshot published once the host had run a command"
              let handler ← stage.collaborators.syntaxTree stage.collaborators.published.reader
              let .ok () ←
                (SyntaxTree.attach snapshot "json").runWith
                    handler | saw false s!"the attach of {repr snapshot} was refused"
              let learnt := (← fake.state.get).model.text? snapshot
              let .ok compiled ←
                (SyntaxTree.compile "json" SyntaxDeliveryContract.query).runWith
                    handler | saw false "the query was refused"
              let captures := fun () =>
                (SyntaxTree.captures snapshot compiled 0 text.utf8ByteSize).runWith handler
              let before ← captures ()
              -- The count three times, each request settled before the
              -- next, the step between the second and the third: the step
              -- posts its event to the memory queue before the third request,
              -- so the settle after that request drains both. What the event
              -- published is the second difference less the first, each
              -- holding a request's scene and a settle's.
              drive.send .published
              unless ← drive.settle hangGuard do
                return false
              drive.send .published
              unless ← drive.settle hangGuard do
                return false
              let stepped ← fake.step
              drive.send .published
              unless ← drive.settle hangGuard do
                return false
              let after ← captures ()
              let counts ← publishedCounts stage
              let scenes :=
                match counts.toList.reverse with
                | c :: b :: a :: _ => some ((c : Int) - b - (b - a))
                | _ => none
              let posts ← fake.postThreads
              let requests ← fake.requestThreads
              saw
                  (text == typedJson && learnt == some text &&
                    SyntaxDeliveryContract.same before (.error .notParsed) &&
                    stepped &&
                    SyntaxDeliveryContract.same after (SyntaxDeliveryContract.modelAnswer text) &&
                    scenes == some 1 &&
                    posts == #[thread] &&
                    requests.all (· == thread) &&
                    (← fake.quiescent))
                  s!"learnt {learnt} of the published {text}; captures before the step {SyntaxDeliveryContract.shown before}, after {SyntaxDeliveryContract.shown after}; stepped {stepped}; scene counts {counts}; posts on {posts}, requests on {requests}, the check's thread {thread}" }]

/-- Runs `body` under `leavingLibraryQueueReal own`, and answers its result
or the error it threw, with what the queue holds afterwards, taken off it. -/
def bracketed {α : Type} (own : Ffi.Event → Bool) (body : IO α) :
    IO (Except String (α × Array Ffi.Event) × Array Ffi.Event) := do
  let outcome ←
    try
      pure (.ok (← leavingLibraryQueueReal own body))
    catch error =>
      pure (.error (toString error))
  return (outcome, ← takeLibraryQueue)

/-- The checks of the real host's bracket of the library's editor queue
(`leavingLibraryQueueReal`), each with a plain body that posts to the queue
itself (`Ffi.postEvent`) and starts no host: nothing else pulls the queue
while a config-test check runs, so what each posts is on it until the
bracket takes it. Each source id is a fresh one of the harness's
(`HostContext.ids`), which no host has posted under. -/
def realBracketChecks (context : Context) : List Check :=
  let freshId : IO UInt64 := context.ids.modifyGet fun next => (next, next + 1)
  [{  name :=
        "a real host's bracket that finds an event on the library's editor queue as it starts throws at once, naming the event, runs nothing of its body, and leaves the queue empty"
      run := do
        let left ← freshId
        unless ← Ffi.postEvent .editor left 7 "left by another check" do
          return ← saw false "the library's editor queue refused the post"
        let ran ← IO.mkRef false
        let (outcome, after) ← bracketed (fun _ => true) (ran.set true)
        let ran ← ran.get
        let named :=
          match outcome with
          | .error why =>
            (why.splitOn s!" {left} ").length > 1 &&
              (why.splitOn "left by another check").length > 1
          | .ok _ => false
        saw (named && !ran && after.isEmpty)
            s!"outcome {match outcome with | .error why => why | .ok _ => "returned"}; the body ran {ran}; the queue then held {after.map describeQueued}" },
    { name :=
        "a real host's bracket whose body leaves an event of another source on the library's editor queue throws, naming that event, and leaves the queue empty"
      run := do
        let own ← freshId
        let other ← freshId
        let (outcome, after) ←
          bracketed (·.source.id == own) do
              discard <| Ffi.postEvent .editor own 1 "the host's own"
              discard <| Ffi.postEvent .editor other 2 "another source's"
        let named :=
          match outcome with
          | .error why =>
            (why.splitOn s!" {other} ").length > 1 && (why.splitOn "another source's").length > 1
          | .ok _ => false
        saw (named && after.isEmpty)
            s!"outcome {match outcome with | .error why => why | .ok _ => "returned"}; the queue then held {after.map describeQueued}" },
    { name :=
        "a real host's bracket whose body leaves only events of its own sources on the library's editor queue returns the body's result with those events, oldest first, and leaves the queue empty"
      run := do
        let own ← freshId
        let (outcome, after) ←
          bracketed (·.source.id == own) do
              discard <| Ffi.postEvent .editor own 1 "first"
              discard <| Ffi.postEvent .editor own 2 "second"
              return 42
        let returned :=
          match outcome with
          | .ok (value, taken) =>
            value == 42 &&
              taken.map (fun event => (event.source.id, event.code, event.text)) ==
                #[(own, 1, "first"), (own, 2, "second")]
          | .error _ => false
        saw (returned && after.isEmpty)
            s!"outcome {match outcome with | .error why => why | .ok (value, taken) => s!"{value} with {taken.map describeQueued}"}; the queue then held {after.map describeQueued}" },
    { name :=
        "a real host's bracket whose body throws takes what the body left on the library's editor queue and then throws the body's own error"
      run := do
        let own ← freshId
        let (outcome, after) ←
          bracketed (α := Unit) (·.source.id == own) do
              discard <| Ffi.postEvent .editor own 1 "before the throw"
              throw (IO.userError "the body's own error")
        let rethrown :=
          match outcome with
          | .error why => why == "the body's own error"
          | .ok _ => false
        saw (rethrown && after.isEmpty)
            s!"outcome {match outcome with | .error why => why | .ok _ => "returned"}; the queue then held {after.map describeQueued}" }]

end ConfigTest
