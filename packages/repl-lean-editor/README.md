# repl-lean-editor

A default package: the REPL backend `lean-editor`, which evaluates Lean
inside the editor's own interpreter, on an environment of the config in
force, through the core's evaluation port (`Editor/Evaluation.lean`).

Its design record is the section "The Lean editor backend" of
[repl.md](../../docs/design/repl.md).

Its `lake test` runs a session's pure rules (`sessionChecks`).
