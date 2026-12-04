# kill-ring

A default package: Emacs's kill commands, over the core's kill ring.

- `kill-line` kills from the cursor to the end of the line, or, with only
  blanks left there, the blanks and the line break; with a count it kills
  through that many line breaks.
- `kill-region` kills the view's selection, as the input scheme reports
  it: a visual state's selection, or, for a scheme without states, a
  non-empty range.
- `kill-ring-save` puts the selection on the ring and leaves the text and
  the selection as they are.
- `yank` inserts the entry yanking reads at the cursor, leaving the cursor
  after it, as Emacs's `C-y` does.
- `yank-pop`, directly after a `yank` or another `yank-pop`, replaces the
  text just inserted with the entry one older, wrapping from the oldest to
  the newest, each as an undo step of its own; after any other command it
  changes nothing and says why in the echo area. Where the yanked text is
  is kept as a value of the buffer's, `kill-ring-yanked`.

A kill pushes an entry labelled `kill-ring.kill`, which none of evil's
numbered or small-delete registers reads. A kill that directly follows
another adds to the newest entry instead, at its end for a kill forward
and at its start for one backward, as Emacs's `kill-append` does: two
`C-k` in a row leave one entry, the line and then its line break.

It implements the interface package
[`kill-ring-api`](../kill-ring-api/), which declares the five names and
which of them count as a kill: the three kills, not `yank` or `yank-pop`.
It binds no key: evil's insert state binds `C-k` to `kill-line`, `C-y` to
`yank` and `M-y` to `yank-pop`, and `kill-region` and `kill-ring-save` are
run by name, through the command prompt or a binding of config's. It does
not read or write the clipboard. Its design record is in
[keymaps-and-modes.md](../../docs/design/keymaps-and-modes.md),
"Registers", and the departures from Emacs are in the module docs of
`KillRing.lean`.

## Its source, in reading order

1. [`lakefile.toml`](lakefile.toml): the Lake package `kill-ring`. It
   requires the core, `editor-core`, by path (`../../lean`), and the
   interface package `kill-ring-api` (`../kill-ring-api`), declares the
   library `KillRing`, the test library `KillRingTest` and the test driver
   `kill-ring-test`, and turns every Lean linter on with warnings as
   errors.
2. [`KillRing/EditorPackage.lean`](KillRing/EditorPackage.lean): the entry
   module. It imports `KillRing.Compiled`, and so the whole library and
   its interface, which is what config sees of the package.
3. [`KillRing/Compiled.lean`](KillRing/Compiled.lean): the `Package`
   value, `Editor.KillCommands.package`, named `kill-ring`. Its `setup`
   registers the five commands.
4. [`KillRing.lean`](KillRing.lean): the commands, over the core's API
   (`lean/Editor/Api.lean`, "The kill ring"), with the rules they follow
   and where they depart from Emacs.

## Its tests

`lake test` runs `KillRingTest/Model.lean`: the kill commands on the kit's
editing driver over the test scheme (`killRingChecks`), `yank` and
`yank-pop` on the same driver (`yankChecks`), and the package against
`kill-ring-api`'s contract (`killRingPackageChecks`). The headless
fixtures under [`tests/headless/kills`](tests/headless/kills/) run the
package with evil, the Vim scheme, on the set's harness: `C-k` in the
middle of a line and at its end, two `C-k` in a row, `C-k` around a
motion, and `kill-region` and `kill-ring-save` by name over a visual
selection, `kill-region` also through the command prompt (`line`,
`append`, `motion`, `region`, `save`); `C-k` and then `C-y`, and a line
killed with two `C-k` put back by `C-y` (`yank`); three kills, `C-y` and
`M-y` until it wraps, and one undo after it (`pop`); a line deleted with
`d d` reached by `M-y` after a kill (`deleted`); and `M-y` refused after a
typed character and after a move (`refused`).
