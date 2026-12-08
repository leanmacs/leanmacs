# repl

A default package: the REPL. One REPL buffer for every backend registered
at [`repl-api`](../repl-api/)'s point `ReplApi.Backend`, so every language
or agent the editor talks to is read and typed to the same way.

- `repl [backend]` opens the REPL of a backend, asking for one with no
  name. A backend's sessions start in the editor, in a directory or in the
  focused buffer's workspace, as the backend says; its buffer is named
  `*repl: <backend>*`, or `*repl: <backend> <directory's name>*`, and opening it
  again shows the same buffer.
- The buffer shows the transcript, each sent input as a `> ` row and its
  output under it, then the input region after the marker `> `, which is
  edited as any text is. `RET` in the region, or `repl-send` (localleader
  `s`), sends it; `RET` elsewhere goes back to it.
- The localleader's `c` interrupts the turn in flight, `r` restarts the
  session, `l` clears the transcript, `P` and `N` walk the backend's
  history of sent inputs, kept across a restart of the editor, `t` and `T`
  move to the next and previous turn (also `C-n` and `C-p` under the Vim
  scheme), and `i` goes to the input region.
- Markdown items are rendered and rich items drawn with their faces, folds
  and command spans, which the core's folds and links modes toggle and
  follow; a change rewrites only the items it changed.
- In a source buffer a backend serves (a Lean file, for the Lean
  backends), the localleader's `r`, `l` and `d` send the region, the line
  and the top-level declaration at point to the REPL that serves it: a
  config file's to the editor's own Lean, a project's file to its project's
  REPL, starting one with no prompt when none runs.
- After a send from the input region the cursor lands on the first line of
  the turn's output and holds there while more output streams, so the reply
  is read from the top; a view whose cursor is in the input region follows
  the newest output instead.

Its design record, with the rules settled for it, is in
[repl.md](../../docs/design/repl.md). It registers no backend: a backend
package does, at `ReplApi.Backend`.

## Its source, in reading order

1. [`lakefile.toml`](lakefile.toml): the Lake package `repl`. It requires
   the core, `editor-core`, by path (`../../lean`), and the interface
   packages `repl-api`, `buffers-api` and `evil-api`, declares the library
   `Repl`, the test library `ReplTest` and the test driver `repl-test`,
   and turns every Lean linter on with warnings as errors.
2. [`Repl/EditorPackage.lean`](Repl/EditorPackage.lean): the entry module.
3. [`Repl/Compiled.lean`](Repl/Compiled.lean): the `Package` value,
   `Repl.package`, named `repl`, and its `setup`.
4. [`Repl.lean`](Repl.lean): the commands, the jobs and the mode, over the
   core's API and the backend point.
5. The pure modules the commands are decided by:
   [`Repl/Input.lean`](Repl/Input.lean) (the input region),
   [`Repl/History.lean`](Repl/History.lean) (the history and its walk),
   [`Repl/Transcript.lean`](Repl/Transcript.lean) (what the buffer shows),
   [`Repl/Render.lean`](Repl/Render.lean) (how it is drawn, piece by
   piece), [`Repl/Redraw.lean`](Repl/Redraw.lean) (which pieces a change
   rewrites, and the record of what the buffer shows),
   [`Repl/Navigate.lean`](Repl/Navigate.lean) (the turn keys),
   [`Repl/Generated/Follow.lean`](Repl/Generated/Follow.lean) (where the
   views go around a write), [`Repl/Landing.lean`](Repl/Landing.lean)
   (where a send lands the cursor) and [`Repl/Record.lean`](Repl/Record.lean)
   (a REPL's record, every transition of it, and its store); and
   [`Repl/Generated.lean`](Repl/Generated.lean), which applies the writes
   and places the views, and [`Repl/Rendered.lean`](Repl/Rendered.lean),
   which renders Markdown items and keeps their documents.
6. Send to the REPL: [`Repl/Send.lean`](Repl/Send.lean), the send
   commands, their route job and the mode `repl-source`, decided by the
   pure [`Repl/Route.lean`](Repl/Route.lean) (where a send goes) and
   [`Repl/Source.lean`](Repl/Source.lean) (the region and the declaration
   at point).

## Its tests

`lake test` runs `ReplTest/Model.lean`: the pure modules' checks, each in
the module that mirrors it under `ReplTest/`, and the mode's keys under the
Vim scheme's name and the test scheme (`modeChecks`). The linked test,
`ReplTest/Linked.lean`, runs the buffer on a stepped stage over
`repl-api`'s fake backend: opening, sending and streaming, interrupt and
the refusals, the history across a restart, the turn keys, the landing and
follow rules on a sized frame, a selection across writes, two backends at
once, clear, restart and closing the buffer (`replChecks`), completion at
point (`completionChecks`), Markdown items rendered (`renderedChecks`), and
item-by-item writes, folds and command spans (`redrawChecks`), and the
send commands from source buffers (`sendChecks`).

The buffer under the real Vim scheme, with every package of a set around
it, is the fixture set's: the fixture package
[`repl-fakes`](../../tests/packages/repl-fakes/) registers the fake
backends, and its fixture `tests/headless/vim-transcript` presses `j`, `k`,
`C-n`, `C-p`, `v`, a motion and `y` in the transcript while a reply streams
and after it ends.
