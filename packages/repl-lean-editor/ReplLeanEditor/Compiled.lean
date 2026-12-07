import Editor.Extension
import Editor.Package
import Editor.Setup
import ReplApi.Backend
import ReplLeanEditor.Backend
import ReplLeanEditor.Evaluate
import ReplLeanEditor.Service

/-!
# The `repl-lean-editor` package

What a host registers for the Lean editor backend: the package
`repl-lean-editor` (`ReplLeanEditor.package`), which the entry module
`ReplLeanEditor/EditorPackage.lean` lists. Its `setup` registers the
backend `lean-editor` at repl-api's point `ReplApi.Backend`
(`ReplLeanEditor/Backend.lean`), the command `repl-lean-evaluate` its
order job posts an input's evaluation to, and the two jobs that command
and the evaluation's handler start, `repl-lean-evaluate` and
`repl-lean-result` (`ReplLeanEditor/Evaluate.lean`). It brings the service
`repl-lean-editor` written in Lean (`Package.leanServices`,
`ReplLeanEditor/Service.lean`), which each host makes over its runner's
completions. It binds no key and names no ex command: the REPL's own do
(`packages/repl`).
-/

namespace ReplLeanEditor

open Editor

/-- The package `repl-lean-editor` (the module docs). -/
def package : Package :=
  { name := "repl-lean-editor"
    setup := do
      Extension.add backend
      commandWith evaluateName evaluateCommand
      workJob evaluateJob fun arguments => Work.of (fun _ => evaluateWork arguments) evaluateHandler
      workJob resultJob fun arguments => Work.of (fun _ => resultWork arguments) fun _ => pure ()
    leanServices := #[Service.maker] }

end ReplLeanEditor
