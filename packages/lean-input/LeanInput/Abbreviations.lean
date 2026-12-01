/-!
# Lean's abbreviations file, vendored

The abbreviations file of the Lean 4 VS Code extension
(`leanprover/vscode-lean4`, `lean4-unicode-input/src/abbreviations.json`,
Apache-2.0), vendored byte for byte in `upstream/abbreviations.json` at the
commit `commit` (`upstream/README.md`), read at build time (`source`). It is
data, not a Lean literal, so a bump is a file replacement.

## A bump

Replace `upstream/abbreviations.json` and `upstream/LICENSE` with the files
of the new commit, and set `commit` to it. Lake does not track a file
`include_str` reads; editing `commit` changes this module, so Lake rebuilds
it and every module that imports it, and the new file is read.
-/

namespace LeanInput.Abbreviations

/-- The upstream commit the vendored file is of. -/
def commit : String :=
  "dead846a035f42dc13beb7619ac779538e6ddf6e"

/-- The vendored file, read at build time. -/
def source : String :=
  include_str "../upstream/abbreviations.json"

end LeanInput.Abbreviations
