import Editor.Package
import Editor.Setup
import KillRing
import KillRingApi

/-!
# The `kill-ring` package

What a host registers for the kill commands: the package `kill-ring`
(`Editor.KillCommands.package`), which the entry module
`KillRing/EditorPackage.lean` lists. A host registers it for the owner
`kill-ring` when its loop starts, before any config (the core's
`lean/Editor/Config/Packages.lean`).

It registers the five commands (`KillRing.lean`), the three kills and then
`yank` and `yank-pop`, under the names the interface package
`kill-ring-api` declares (`KillRingApi.names`), in that order. It binds no
key: a scheme binds them (evil's insert state binds `C-k` to `kill-line`,
`C-y` to `yank` and `M-y` to `yank-pop`), and config may. It does not write
the clipboard.
-/

namespace Editor.KillCommands

/-- The package `kill-ring`: `kill-line`, `kill-region`, `kill-ring-save`,
`yank` and `yank-pop`. -/
def package : Package :=
  { name := "kill-ring"
    setup := do
      commandWith KillRingApi.killLineName killLine
      commandWith KillRingApi.killRegionName killRegion
      commandWith KillRingApi.killRingSaveName killRingSave
      commandWith KillRingApi.yankName yank
      commandWith KillRingApi.yankPopName yankPop }

end Editor.KillCommands
