# lean-input

A default package: Lean's abbreviation table as the input method `lean`,
shown as `λ`. With it on, `\to` then Space commits `→`, `\la` `λ`, `\.` `·`,
`\x` `×`, and `\<>` commits `⟨⟩` with the cursor between the brackets. It is
the abbreviations file of the Lean 4 VS Code extension, so it is what Lean
users already type: every entry keeps upstream's translation, so `\l` is
`←` and `λ` is `\la`, `\lam` or `\fun`.

It registers one value at `input-methods-api`'s extension point
`InputMethodsApi.Method`, and one at `InputMethodsApi.Activation`, the
table's entry that turns `lean` on in buffers of the language `lean`, and
nothing else: no command and no segment. So a `.lean` file opens with the
method on, and so does a prompt opened from it: `/` then `\to` searches
for `→`. The engine and `toggle-input-method` are the package
[`input-methods`](../input-methods/)'s. The default set requires this
package last, so `lean` is the latest method registered, the one
`toggle-input-method` turns on with no config in a buffer the table says
nothing of. Config adds to it and overrides its entries:

```lean
inputMethodAbbrev "lean" "\\N" "ℕ"
```

and turns the Lean entry off:

```lean
noInputMethodIn (.language "lean")
```

Its design record is in
[keymaps-and-modes.md](../../docs/design/keymaps-and-modes.md), "Input
methods".

## The file is data

The table is upstream's file, vendored byte for byte in
[`upstream/`](upstream/) at a pinned commit, with its licence and a note of
the commit and how to update it. It is read at build time with
`include_str` and parsed with the core's `Editor.Json` when the module is
initialised, not translated into a Lean literal: a bump is a file
replacement and a new commit constant, with no regeneration step, and an
1,865-entry literal would be slow to elaborate. A Lake build step would add
a target for no gain.

Upstream's key `+ ` holds a space and cannot be typed: Space ends a match
before it could extend one.

## Its source, in reading order

1. [`lakefile.toml`](lakefile.toml): the Lake package `lean-input`. It
   requires the core, `editor-core`, by path (`../../lean`), and the
   interface package `input-methods-api` (`../input-methods-api`), declares
   the library `LeanInput`, the test library `LeanInputTest` and the test
   driver `lean-input-test`, and turns every Lean linter on with warnings
   as errors.
2. [`LeanInput/EditorPackage.lean`](LeanInput/EditorPackage.lean): the entry
   module, which the package-set build reads.
3. [`LeanInput/Compiled.lean`](LeanInput/Compiled.lean): the `Package`
   value, `LeanInput.package`, named `lean-input`, which registers the
   method and the table's entry.
4. [`LeanInput.lean`](LeanInput.lean): the method, its leader, and how the
   file becomes its entries.
5. [`LeanInput/Abbreviations.lean`](LeanInput/Abbreviations.lean): the
   vendored file, read with `include_str`, and its commit.

## Its tests

`lake test` runs `LeanInputTest/Model.lean`: how a file becomes entries
(`leanInputChecks`); every entry of the vendored file in the registered
table, the abbreviations above, and config's additions and overrides
(`abbreviationsChecks`); and what the package registers
(`leanInputPackageChecks`). The headless fixtures under
[`tests/headless/`](tests/headless/) run the package with evil, the Vim
scheme, on the default set's harness: `lean-symbols` (`\to`, `\la`, `\.`,
`\x` and `\l`), `lean-brackets` (`\<>` and the cursor), `lean-config`
(config's override and addition), `abbrev-refused` (a config entry with
empty keys rejects the reload, with a diagnostic naming it), `lean-on` (a
Lean buffer starts with `lean` on, a Rust buffer with none), `lean-search`
(`/` from a Lean buffer composes `\to` and finds each `→`),
`lean-prompt-off` (a prompt from a buffer toggled off types `\to`) and
`activation-config` (config's entries for Markdown and Lean buffers). Those
four open checked-in files, which `LeanInputTest/FixtureSupport.lean`
copies to `@DIR@`.
