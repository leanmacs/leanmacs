import ReplLeanProject.EditorPackage

/-!
# The Lean project backend

The library of the package `repl-lean-project`: the REPL backend
`lean-project`, which runs leanprover-community/repl as `lake env repl` in
the directory of the nearest lakefile (docs/design/repl.md, "The Lean
project backend"). Its modules:

- `ReplLeanProject/Protocol.lean`: the repl's wire format, pure;
- `ReplLeanProject/Lakefile.lean`: finding the nearest lakefile;
- `ReplLeanProject/Session.lean`: a session's pure rules;
- `ReplLeanProject/Service.lean`: the service `repl-lean-project`, which
  holds every session behind one reference;
- `ReplLeanProject/Child.lean`: the job that owns a session's child, and
  the command that starts it;
- `ReplLeanProject/Backend.lean`: the backend, its registration and its
  operations;
- `ReplLeanProject/Compiled.lean`: the `Package` value;
- `ReplLeanProject/EditorPackage.lean`: the entry module.
-/
