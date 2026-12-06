import Editor.Restore
import Editor.Test.Restore
import ReplTest.Linked.Support.Stage

/-!
# Linked tests' support: a restart over the journal's fake

Two stepped hosts in turn over one file model, as acp's
`AcpTest/Linked/Support/Restart.lean` runs them, which this package may not
import, so written here: each host is `withRepl`'s stage with the state
directory `/state`, its session and journals directories, the session
journal the recording fake (`Stage.recordingJournal`) and the core's
stand-in of the `restore` package (`Editor.Test.Restore.package`) among the
extra packages; at its end the file fake's model is written back, so the
next host over it starts from what this one left, as a restart does.
`stepIndexed` steps a host until it has written the session index.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApiTest

/-- The state directory of the hosts across a restart. -/
def restartState : System.FilePath :=
  "/state"

/-- `model` with the directories a session under `restartState` is kept
in. -/
def stateModel (model : FileModel) : FileModel :=
  ((model.withDirectory restartState).withDirectory
        (Restore.sessionDirectory restartState)).withDirectory
    (Restore.journalsDirectory restartState)

/-- Runs `check` against a host stepped on the check's thread, as
`withRepl`'s, whose fake files hold what `model` holds and the state
directory, whose session journal is the recording fake, and with the
restore package's stand-in; once it has ended, `model` holds what its fake
files held then (the module docs). -/
def withStateHost (context : HostContext) (script : Fake.Script) (model : IO.Ref FileModel)
    (check : Session → Fake → IO Bool) : IO Bool := do
  let fake ← Fake.new #[(fakeLean.name, script), (fakeAgent.name, Fake.echo)]
  let stage ←
    Stage.new context context.elaborator (memorySource [])
        { packages := stagePackages #[Editor.Test.Restore.package] }
  let stage ← stage.stepped (stateModel (← model.get)) {} (packageFakes := #[fake.packageFake])
  let (stage, _) ← stage.recordingJournal restartState
  let some fakes := stage.fakes | return false
  let held ← onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake
  model.set (← fakes.services.files.model)
  return held

/-- Steps the session until the host has written the session index: stepped
to rest, and while the host says the index is being written, the write's
delay moved past on the stage's clock and stepped again. Whether it is
written. -/
partial def stepIndexed (session : Session) : IO Bool := do
  session.step
  unless (← session.drive.progress).indexing do
    return true
  let some deadline ← session.clock.nextDeadline | return false
  session.clock.advance (deadline - (← session.clock.now))
  stepIndexed session

end ReplTest.Linked
