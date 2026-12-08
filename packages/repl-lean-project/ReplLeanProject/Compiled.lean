import Editor.Extension
import Editor.Package
import Editor.Setup
import ReplApi.Backend
import ReplLeanProject.Backend
import ReplLeanProject.Child
import ReplLeanProject.Service

/-!
# The `repl-lean-project` package

What a host registers for the Lean project backend: the package
`repl-lean-project` (`ReplLeanProject.package`), which the entry module
`ReplLeanProject/EditorPackage.lean` lists. Its `setup` registers the
backend `lean-project` at repl-api's point `ReplApi.Backend`
(`ReplLeanProject/Backend.lean`), the commands `repl-lean-project-start`
and `repl-lean-project-kill` its order jobs post, and the job
`repl-lean-project-child` that owns a session's child
(`ReplLeanProject/Child.lean`). It brings the service `repl-lean-project`
written in Lean (`Package.leanServices`, `ReplLeanProject/Service.lean`),
which each host makes over its runner's completions. It binds no key and
names no ex command: the REPL's own do (`packages/repl`).
-/

namespace ReplLeanProject

open Editor

/-- The package `repl-lean-project` (the module docs). -/
def package : Package :=
  { name := "repl-lean-project"
    setup := do
      Extension.add backend
      commandWith startName startCommand
      commandWith killName killCommand
      workJob childJob fun arguments => Work.of (fun _ => pumpWork arguments) fun _ => pure ()
    leanServices := #[Service.maker] }

end ReplLeanProject
