# Vendored: Lean's abbreviations file

Upstream's files, unmodified: they are never edited here, only replaced by
a newer copy of upstream. The register of vendored copies is
[`vendor/README.md`](../../../vendor/README.md).

- **What**: `abbreviations.json`, the abbreviations file of the Lean 4 VS
  Code extension's unicode input: one JSON object of 1,865 string members,
  each an abbreviation (typed after the leader `\`) and its translation. 26
  translations hold the cursor marker `$CURSOR`, each once. The package
  [`lean-input`](../) reads it at build time and registers it as the input
  method `lean`.
- **Upstream**: <https://github.com/leanprover/vscode-lean4>, path
  `lean4-unicode-input/src/abbreviations.json`, commit
  `dead846a035f42dc13beb7619ac779538e6ddf6e` (2026-09-30, "Missing
  superscripts and subscripts (#797)"), the latest commit that touches the
  file. The same commit is the Lean constant
  `LeanInput.Abbreviations.commit`.
- **SHA-256** of `abbreviations.json` (37,039 bytes):
  `fa5e317d4d481c8bf12d6438e489376931c18438dd0a68af3683a4cb9e92b5b0`.
- **Licence**: Apache-2.0; `LICENSE` is `lean4-unicode-input/LICENSE` at
  the same commit. The repository has no NOTICE file.

## Updating it

Fetch both files at the new commit, check them, and set
`LeanInput.Abbreviations.commit` (`../LeanInput/Abbreviations.lean`) and the
commit, date and SHA-256 above to the new ones:

```sh
SHA=<commit>
curl -fsSL -o packages/lean-input/upstream/abbreviations.json \
  https://raw.githubusercontent.com/leanprover/vscode-lean4/$SHA/lean4-unicode-input/src/abbreviations.json
curl -fsSL -o packages/lean-input/upstream/LICENSE \
  https://raw.githubusercontent.com/leanprover/vscode-lean4/$SHA/lean4-unicode-input/LICENSE
shasum -a 256 packages/lean-input/upstream/abbreviations.json
```

Lake does not track a file `include_str` reads: editing `commit` changes the
module that holds the `include_str`, so Lake rebuilds it and every module
that imports it. Then run the package's tests (`lake test` in
`packages/lean-input`), which check every entry of the new file against the
registered table, and update the count of members their checks pin.
