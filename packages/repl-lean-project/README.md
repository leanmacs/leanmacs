# repl-lean-project

A default package: the REPL backend `lean-project`, which runs
[leanprover-community/repl](https://github.com/leanprover-community/repl)
as `lake env repl` in the directory of the nearest lakefile, as a
streaming child of the process service.

Its design record is the section "The Lean project backend" of
[repl.md](../../docs/design/repl.md).

Its `lake test` runs the repl's wire format (`protocolChecks`),
finding the nearest lakefile (`lakefileChecks`), a session's pure
rules (`sessionChecks`), the service that holds the sessions
(`serviceChecks`), and what the package registers (`packageChecks`).

Its linked test, `ReplLeanProjectTest/Linked.lean`, runs the backend on
stepped stages over the file and process fakes, its children a scripted
repl (`ReplLeanProjectTest/Support/Replies.lean`): where a session's child
starts, the env carried from input to input, an error as a diagnostic,
and a project with no repl (`backendChecks`). No check runs a real repl.
