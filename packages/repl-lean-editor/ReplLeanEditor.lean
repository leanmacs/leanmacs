import ReplLeanEditor.EditorPackage

/-!
# The Lean editor backend

The library of the package `repl-lean-editor`: the REPL backend
`lean-editor`, which elaborates each input on an environment of the config
in force, inside the editor's own interpreter, through the core's
evaluation port (`Editor/Evaluation.lean`; docs/design/repl.md, "The Lean
editor backend"). Its modules:

- `ReplLeanEditor/Session.lean`: a session's pure rules;
- `ReplLeanEditor/Service.lean`: the service `repl-lean-editor`, which
  holds every session behind one reference;
- `ReplLeanEditor/Backend.lean`: the backend, its registration and its
  operations;
- `ReplLeanEditor/Evaluate.lean`: an input's evaluation job and its
  program on the editor thread;
- `ReplLeanEditor/Compiled.lean`: the `Package` value;
- `ReplLeanEditor/EditorPackage.lean`: the entry module.
-/
