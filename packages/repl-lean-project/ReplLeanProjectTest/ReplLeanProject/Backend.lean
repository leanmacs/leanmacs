import Editor.Config.Packages
import Editor.Job.Model
import ReplLeanProject.Backend
import ReplLeanProject.Compiled
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Backend.lean` and `ReplLeanProject/Compiled.lean`

`packageChecks`: what the package registers, the backend `lean-project`
and its fields, the commands that start and kill a session's child and
the job that owns it, and the service; and the starts the backend refuses
before it asks anything of the service, run on the job port's model: a
resume, a context that is not a directory, and a directory under no
lakefile. The backend over a scripted repl is the linked test's
(`ReplLeanProjectTest.Linked.backendChecks`).
-/

namespace ReplLeanProjectTest

open Editor
open ReplLeanProject

/-- The backends `package` registers at repl-api's point. -/
def backendsOf (package : Package) : Array ReplApi.Backend :=
  package.registered.extensions.filterMap fun (key, value) =>
    if key == TypeName.typeName ReplApi.Backend then value.get? ReplApi.Backend else none

/-- What `backend.start start` answers on the job port's model over `files`,
in words. -/
def startedIn (start : ReplApi.Start) (files : FileModel := {}) : String :=
  match (JobM.runModel (backend.start start) { files }).1 with
  | .finished (.ok started) => s!"session {started.session}"
  | .finished (.error refusal) => refusal.describe
  | .failed message => s!"failed {message}"
  | .cancelled => "cancelled"

/-- The checks of the package's registration and of the starts refused. -/
def packageChecks : List Check :=
  [{  name :=
        "repl-mode phase 9: the package registers the backend lean-project: language lean, started in a directory, no minor mode, no completion triggers, no URL command"
      run := do
        let backends := backendsOf ReplLeanProject.package
        saw
            (backends.map (·.name) == #[backendName] &&
              backends.all fun backend =>
                backend.language == "lean" && backend.startsIn == .directory &&
                  backend.minorMode.isNone &&
                  backend.completionTriggers.isEmpty &&
                  backend.urlCommand.isNone)
            s!"{backends.map (·.name)}" },
    { name :=
        "repl-mode phase 10: the backend lean-project serves the source buffers in or below a directory that holds a lakefile, by the names its own search looks for"
      run := do
        let serves := (backendsOf ReplLeanProject.package).map (·.serves)
        saw (serves == #[some (.marked Lakefile.names)]) (repr serves).pretty },
    { name :=
        "repl-mode phase 9: the package registers the commands repl-lean-project-start and repl-lean-project-kill and the job repl-lean-project-child, brings the service repl-lean-project, and binds no key and names no ex command"
      run := do
        let registered := ReplLeanProject.package.registered
        let commands := registered.commands.map (·.name)
        let jobs := registered.jobs.map (·.name)
        saw
            (commands == #[startName, killName] && jobs == #[childJob] &&
              ReplLeanProject.package.leanServices.map (·.name) == #[serviceName] &&
              registered.bindings.isEmpty &&
              registered.ex.isEmpty)
            s!"{commands}, {jobs}" },
    { name :=
        "repl-mode phase 9: a start naming an id to resume is refused, as the backend resumes none"
      run := do
        let said := startedIn { context := .directory "/work/p", resume := some "earlier" }
        saw (said == (ReplApi.Refusal.cannotResume "earlier").describe) said },
    { name :=
        "repl-mode phase 9: a start in the editor or a workspace is refused, as the backend starts in a directory"
      run := do
        let editor := startedIn { context := .editor }
        let workspace := startedIn { context := .workspace "/work/p" }
        let words := (ReplApi.Refusal.refused notADirectory).describe
        saw (editor == words && workspace == words) s!"{editor} {workspace}" },
    { name := "repl-mode phase 9: a start in a directory under no lakefile is refused naming it"
      run := do
        let said :=
          startedIn { context := .directory "/work/q" } (({} : FileModel).withDirectory "/work/q")
        saw (said == (ReplApi.Refusal.refused (Lakefile.noLakefile "/work/q")).describe) said }]

end ReplLeanProjectTest
