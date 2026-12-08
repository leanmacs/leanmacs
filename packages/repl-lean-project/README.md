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
repl (`ReplLeanProjectTest/Support/Replies.lean`): repl-api's contract
(`contractChecks`), where a session's child starts, the env carried from
input to input, an error as a diagnostic, and a project with no repl
(`backendChecks`), an interrupt's reset onto a new child and a stop's kill
(`childChecks`), and a ready child that exits, or whose read or write
fails, partway through a turn (`lostChecks`). No check runs a real repl.

Its headless fixture, `tests/headless/project-eval`, opens a file of a
fixture Lake project and a REPL of `lean-project` in it, run stepped by
the fixture set's harness (`ReplLeanProjectTest/FixtureSupport.lean`),
its `lake env repl` playing the replies a real one printed: `import
Fixture`, then `#eval foo`, sent with `RET`, shows `42` as output. How
those replies were recorded, and when to record them again, is "The real
repl" in [repl.md](../../docs/design/repl.md).
