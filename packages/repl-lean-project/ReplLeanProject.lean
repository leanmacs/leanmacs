import ReplLeanProject.Lakefile
import ReplLeanProject.Session

/-!
# The Lean project backend

The library of the package `repl-lean-project`: the REPL backend
`lean-project`, which runs leanprover-community/repl as `lake env repl` in
the directory of the nearest lakefile (docs/design/repl.md, "The Lean
project backend"). Its modules:

- `ReplLeanProject/Protocol.lean`: the repl's wire format, pure;
- `ReplLeanProject/Lakefile.lean`: finding the nearest lakefile;
- `ReplLeanProject/Session.lean`: a session's pure rules.
-/
