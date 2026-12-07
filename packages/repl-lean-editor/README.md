# repl-lean-editor

A default package: the REPL backend `lean-editor`, which evaluates Lean
inside the editor's own interpreter, on an environment of the config in
force, through the core's evaluation port (`Editor/Evaluation.lean`).

Its design record is the section "The Lean editor backend" of
[repl.md](../../docs/design/repl.md).

Its `lake test` runs a session's pure rules (`sessionChecks`), the
service that holds the sessions (`serviceChecks`), repl-api's contract
over a pure driver of the backend, the service's state and the
evaluation port's model (`contractChecks`), and what the package
registers (`packageChecks`).

Its linked test, `ReplLeanEditorTest/Linked.lean`, runs the backend on a
stepped stage over the real elaborator and the real evaluation adapter:
repl-api's contract (`contractChecks`), the evaluations an input comes to
(`backendChecks`), and a config reload under a session (`reloadChecks`).

Its headless fixture, `tests/headless/editor-environment`, opens a REPL
of `lean-editor` under the real Vim scheme, run stepped by the fixture
set's harness: an input sees its config's declaration, and an `EditorM`
term reads the focused buffer's name.
