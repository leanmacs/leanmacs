import Editor.Test.AtPoint
import Editor.Test.Linked.Host
import Editor.Test.Linked.Keys
import LspApiTest.Fake
import LspTest.Check
import LspTest.Linked.Support.Stage

/-!
# Linked tests: completion at point

Completion at point from the session's server (`Lsp/Completion.lean`,
`Lsp/Completion/Listed.lean`, the job `lsp-complete` and the reconciler's
resolve in `Lsp/Session.lean`), through the headless host stepped on the
check's thread over `lsp-api`'s fake answering as `completing` does
(`completedItems`: `foldl`, a function with a detail and markdown
documentation, `forM`, a method with a detail and plain documentation, and
`forIn`, with neither), on the stage of `LspTest/Linked/Support/Stage.lean`,
under the test scheme. Each check is handed the kit's at-point package
(`Editor.Test.AtPoint.package`), whose `at-point-complete` it runs as a
request with no argument, and the stage's `atPointProbePackage`, whose
`test-at-point-probe` says the session at point and whose
`test-at-point-choose-<text>` moves its choice, both with no prompt, since
a prompt closes the session; a printable key types its character there and
`<ArrowLeft>` moves the cursor.

- **AC1**: `at-point-complete` after `Array.fo` asks the server once, at
  0:17, and lists its three items with their kinds' words (`function`,
  `method`), their details as annotations and their documentation.
- **AC2**: an answer that arrives after the cursor moved, inside the region
  and not at its end, lists nothing: the session is still open, with
  nothing listed, once the server was asked and before its answer is
  taken, and the answer is taken and dropped. With no move the same steps
  list it, so it is the move that drops it.
- **AC3**: typing `.` asks the server by itself, at 0:15, with no key of
  completion pressed: a session of the at-point source `lsp` opens,
  silent, listing the answer.
- **AC9**: after an incomplete answer, typing `l` asks again, at 0:18; after
  a complete one it does not, and the listing narrows to `foldl`.
- **The region asked over**: after an incomplete answer, typing `-`, which
  no identifier holds, into the region (`throughDash`) keeps the session
  open and asks again over the session's own region, from its start, so
  the answer is listed: the ask and the verdict read the same region.
- **The resolve**: choosing a candidate with no documentation asks its
  resolve once and fills it in; choosing one with documentation asks
  nothing, and choosing the first again asks nothing more.
- **The documentation float**: choosing `foldl` shows its markdown in a
  float beside the list (the stage's `test-at-point-floats`), and choosing
  `forIn`, documented only by its resolve, shows the resolve's text once
  settled: the lsp-to-core path of completion-at-cursor phase 5 with no
  real server.
- **A completion no server will answer** (`Completion.Listed.unanswered`),
  each with the session job asleep, no `next` parked (`openedAsleep`): a
  server whose exit waits in the fake behind nothing, so the completion is
  sent and the session's end taken before its answer, answers it with
  nothing at the end (`endedCommand`); and a server that exits at once
  (`Fake.exits`), so the send is refused while the end still waits,
  answers it with nothing at the refusal (`sentCommand`). Either way the
  session at point closes, saying `no completions`, rather than wait.
- **A completion handed after its session ended** (`hand`'s fallback):
  the server's exit wakes the parked `next`, and the session job posts the
  end behind the ask, so the ask finds the session started and its order
  is handed once the restart is under way: the server is asked nothing and
  the session at point closes, saying `no completions`. `completeOrder`'s
  none, the other fallback, cannot be reached here: `hand` has checked the
  session at point and the started session holding its document, and a
  started session's documents are opened and synced just before.

None is of the wiring set: the root runs them in a plain group.
-/

namespace LspTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open LspApi
open LspApiTest

/-- The completions the fake was asked, each as its path, line and
character. -/
def completesAsked (fake : Fake) : IO (Array (String × Nat × Nat)) := do
  return (← requestsOf fake).filterMap fun request =>
      match request with
      | .complete _ _ path position => some (path, position.line, position.character)
      | _ => none

/-- The resolves the fake was asked, each as its completion's ticket and its
item. -/
def resolvesAsked (fake : Fake) : IO (Array (Nat × Nat)) := do
  return (← requestsOf fake).filterMap fun request =>
      match request with
      | .resolve _ _ completion item => some (completion, item)
      | _ => none

/-- Whether the fake's trace holds the response to a completion it was
asked. -/
def completionAnswered (fake : Fake) : IO Bool := do
  let trace ← fake.trace
  return trace.any fun action =>
      match action with
      | .request id (.completion _) => trace.contains (.respond id)
      | _ => false

/-- The packages a completion check hands as extra: the kit's at-point
package and the stage's at-point probe. -/
def completionPackages : Array Package :=
  #[Editor.Test.AtPoint.package, atPointProbePackage]

/-- Runs `check` on the stage over `script`, with `completionPackages`. -/
def withCompletion (context : HostContext) (packages : Array Package) (script : Fake.Script)
    (check : Session → Fake → IO Bool) : IO Bool :=
  withSessions context packages script (extra := completionPackages) fun session fake _ =>
    check session fake

/-- Opens `completeFile`, puts the cursor after `Array.fo`, at 17, runs
`at-point-complete` and settles. -/
def completedAfterFo (session : Session) : IO Bool := do
  openShown session
  opened session completeFile
  unless ← goto session 17 do
    return false
  session.ask [.run Editor.Test.AtPoint.completeName]
  settled session
  return true

/-- The row `test-at-point-probe` says of `foldl`, `forM` and `forIn` as
`completing` answers them. -/
def foldlRow : String :=
  "foldl|function|Array α → β|markdown 13"

/-- The row of `forM`. -/
def forMRow : String :=
  "forM|method|m PUnit|plain 5"

/-- The row of `forIn`. -/
def forInRow : String :=
  "forIn|-|-|-"

/-- AC2's steps, the cursor moved by `<ArrowLeft>` when `move`: the file
opened and stepped with no pause, so the session job sleeps after its
batch; the cursor after `Array.fo`; `at-point-complete` run and stepped,
so the server is asked and its answer waits in the fake for the session
job's next `next`; then the move; the probe then; and the probe once
settled, the answer taken. With the completions the fake was asked
between. -/
def lateAnswer (session : Session) (fake : Fake) (move : Bool) :
    IO (Option (Array (String × Nat × Nat) × String × String)) := do
  openShown session
  session.ask [.open completeFile]
  session.step
  unless ← exStepped session s!"{gotoName} 17" do
    return none
  session.ask [.run Editor.Test.AtPoint.completeName]
  session.step
  let asked ← completesAsked fake
  if move then
    session.pressKeys (keysOf "<ArrowLeft>")
  let before ← atPointProbe session
  settled session
  let after ← atPointProbe session
  return some (asked, before, after)

/-- Opens `completeFile` and steps it with no pause, so the session job
sleeps after its batch with no `next` parked, and puts the cursor after
`Array.fo`. -/
def openedAsleep (session : Session) : IO Bool := do
  openShown session
  session.ask [.open completeFile]
  session.step
  exStepped session s!"{gotoName} 17"

/-- What a check of a completion left unanswered reads, once stepped: the
completions the fake was asked, the echo area's text, the probe, and
`lsp-sessions`. -/
def unansweredReads (session : Session) (fake : Fake) :
    IO (Array (String × Nat × Nat) × String × String × String) := do
  let asked ← completesAsked fake
  let echo ← session.echo
  let probed ← atPointProbe session
  let sessions ← sessionsSaid session
  return (asked, echo, probed, sessions)

/-- An item whose text is `text`, with no kind, detail or documentation. -/
def plainItem (text : String) : LspApi.Completion.Item :=
  { label := text, text }

/-- The script whose completion at 0:17, after `Array.fo`, answers `fo-x`,
incomplete, so typing asks again, and whose every other completion answers
`fo-y`, complete: so typing `-`, which no identifier holds, keeps the
session open, its text `fo-` matching `fo-x`, and asks again from the
cursor past the identifier. -/
def throughDash : Fake.Script :=
  { completingIncomplete with
    onComplete := fun _ position =>
      if position.character == 17 then { incomplete := true, items := #[plainItem "fo-x"] }
      else { items := #[plainItem "fo-y"] } }

/-- The checks of completion at point through the stepped host, over
`packages`, the packages the root hands in (`Lsp.packages`). -/
def completionShownChecks (context : HostContext) (packages : Array Package) : List Check :=
  [{  name :=
        "AC1: at-point-complete after Array.fo asks the server once at 0:17 and lists its items with their kinds' words, their details as annotations and their documentation"
      run :=
        withCompletion context packages (completing) fun session fake => do
          unless ← completedAfterFo session do
            return false
          let asked ← completesAsked fake
          let probed ← atPointProbe session
          saw
              (asked == #[(completeFile, 0, 17)] && says probed "source lsp; silent no" &&
                says probed foldlRow &&
                says probed forMRow &&
                says probed forInRow &&
                says probed "chosen -")
              s!"asked {asked}; probe {probed}" },
    { name :=
        "AC2: an answer that arrives after the cursor moved inside the region lists nothing; with no move the same steps list it"
      run :=
        withCompletion context packages (completing) fun session fake => do
          let some (asked, before, after) ← lateAnswer session fake true | return false
          let answered ← completionAnswered fake
          saw
              (asked == #[(completeFile, 0, 17)] && says before "source lsp" &&
                says before "rows []" &&
                answered &&
                !says after foldlRow)
              s!"asked {asked}; before {before}; after {after}; answered {answered}" },
    { name := "AC2: with no move, the same steps list the answer once it is taken"
      run :=
        withCompletion context packages (completing) fun session fake => do
          let some (asked, before, after) ← lateAnswer session fake false | return false
          saw
              (asked == #[(completeFile, 0, 17)] && says before "source lsp" &&
                says before "rows []" &&
                says after foldlRow)
              s!"asked {asked}; before {before}; after {after}" },
    { name :=
        "AC3: typing . asks the server by itself at 0:15, no key of completion pressed, and a silent session of lsp lists the answer"
      run :=
        withCompletion context packages (completing) fun session fake => do
          openShown session
          opened session dotFile
          unless ← goto session 14 do
            return false
          session.pressKeys (keysOf ".")
          settled session
          let asked ← completesAsked fake
          let probed ← atPointProbe session
          saw
              (asked == #[(dotFile, 0, 15)] && says probed "source lsp; silent yes" &&
                says probed foldlRow)
              s!"asked {asked}; probe {probed}" },
    { name := "AC9: after an incomplete answer, typing l asks the server again, at 0:18"
      run :=
        withCompletion context packages completingIncomplete fun session fake => do
          unless ← completedAfterFo session do
            return false
          session.pressKeys (keysOf "l")
          settled session
          let asked ← completesAsked fake
          let probed ← atPointProbe session
          saw
              (asked == #[(completeFile, 0, 17), (completeFile, 0, 18)] && says probed foldlRow &&
                !says probed forMRow)
              s!"asked {asked}; probe {probed}" },
    { name :=
        "after an incomplete answer, a - typed into the region, which no identifier holds, asks again over the session's region, from its start, and its answer is listed"
      run :=
        withCompletion context packages throughDash fun session fake => do
          unless ← completedAfterFo session do
            return false
          let first ← atPointProbe session
          session.pressKeys (keysOf "-")
          settled session
          let asked ← completesAsked fake
          let probed ← atPointProbe session
          saw
              (says first "rows [fo-x|-|-|-]" &&
                asked == #[(completeFile, 0, 17), (completeFile, 0, 18)] &&
                says probed "source lsp; silent no" &&
                says probed "rows [fo-y|-|-|-]")
              s!"first {first}; asked {asked}; probe {probed}" },
    { name :=
        "AC9: after a complete answer, typing l asks nothing more, and the listing narrows to foldl"
      run :=
        withCompletion context packages (completing) fun session fake => do
          unless ← completedAfterFo session do
            return false
          session.pressKeys (keysOf "l")
          settled session
          let asked ← completesAsked fake
          let probed ← atPointProbe session
          saw (asked == #[(completeFile, 0, 17)] && says probed s!"rows [{foldlRow}]")
              s!"asked {asked}; probe {probed}" },
    { name :=
        "choosing a candidate with no documentation asks its resolve once and fills it in; choosing one with documentation asks nothing, nor choosing the first again"
      run :=
        withCompletion context packages (completing) fun session fake => do
          unless ← completedAfterFo session do
            return false
          let choose (text : String) : IO String := do
            session.ask [.run (chooseName text)]
            settled session
            atPointProbe session
          let forIn ← choose "forIn"
          let once ← resolvesAsked fake
          let foldl ← choose "foldl"
          let again ← choose "forIn"
          let resolves ← resolvesAsked fake
          saw
              (once == #[(1, 2)] && says forIn "chosen forIn|-|-|markdown 15" &&
                says foldl s!"chosen {foldlRow}" &&
                says again "chosen forIn|-|-|markdown 15" &&
                resolves == once)
              s!"resolves {once} then {resolves}; {forIn}; {foldl}; {again}" },
    { name :=
        "choosing a candidate with documentation shows it in a float beside the list, and choosing one documented only by its resolve shows that once settled"
      run :=
        withCompletion context packages (completing) fun session _ => do
          unless ← completedAfterFo session do
            return false
          let choose (text : String) : IO String := do
            session.ask [.run (chooseName text)]
            settled session
            atPointFloats session
          let foldl ← choose "foldl"
          let forIn ← choose "forIn"
          saw
              (says foldl "beside yes" && says foldl (floatsText "Folds *left*.") &&
                says forIn "beside yes" &&
                says forIn (floatsText "forIn resolved."))
              s!"{foldl}; {forIn}" },
    { name :=
        "a session that ends while its completion is asked and not answered answers it with nothing: the session at point closes, saying no completions, and waits for no answer"
      run :=
        withCompletion context packages (completing) fun session fake => do
          unless ← openedAsleep session do
            return false
          fake.serverSends 1 [.exit 1]
          session.ask [.run Editor.Test.AtPoint.completeName]
          session.step
          let waiting ← atPointProbe session
          settled session
          let (asked, echo, probed, _) ← unansweredReads session fake
          let answered ← completionAnswered fake
          saw
              (asked == #[(completeFile, 0, 17)] && says waiting "asking [lsp asking]" &&
                !answered &&
                says echo Editor.Completion.AtPoint.noCompletions &&
                says probed "at-point: none")
              s!"asked {asked}; waiting {waiting}; answered {answered}; echo {echo}; probe {probed}" },
    { name :=
        "a refused send answers the completion it held with nothing before the session's end is taken: the session at point closes, saying no completions"
      run :=
        withCompletion context packages (completing) fun session fake => do
          unless ← openedAsleep session do
            return false
          fake.exits 1 1
          session.ask [.run Editor.Test.AtPoint.completeName]
          session.step
          let (asked, echo, probed, sessions) ← unansweredReads session fake
          saw
              (asked == #[(completeFile, 0, 17)] &&
                says echo Editor.Completion.AtPoint.noCompletions &&
                says probed "at-point: none" &&
                says sessions "lean /work/example checked")
              s!"asked {asked}; echo {echo}; probe {probed}; sessions {sessions}" },
    { name :=
        "a completion handed once its session ended, before the restarted one started, asks nothing and answers the source with nothing"
      run :=
        withSessions context packages (completing) (extra := completionPackages)
          fun session fake fakes => do
          openShown session
          opened session completeFile
          unless ← goto session 17 do
            return false
          -- The parked `next` is woken with the session's end, which the
          -- session job posts behind the ask: so the ask finds the session
          -- started, and its order is handed once the end is taken.
          fake.serverSends 1 [.exit 1]
          session.send (.run Editor.Test.AtPoint.completeName)
          while ← fakes.stepWork do
            pure ()
          session.step
          let (asked, echo, probed, sessions) ← unansweredReads session fake
          saw
              (asked.isEmpty && says echo Editor.Completion.AtPoint.noCompletions &&
                says probed "at-point: none")
              s!"asked {asked}; echo {echo}; probe {probed}; sessions {sessions}" }]

end LspTest.Linked
