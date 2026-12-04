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

It registers the three commands (`KillRing.lean`) under the names the
interface package `kill-ring-api` declares (`KillRingApi.names`), in that
order. It binds no key: a scheme binds them (evil's insert state binds
`C-k` to `kill-line`), and config may. It does not write the clipboard.
-/

namespace Editor.KillCommands

/-- The package `kill-ring`: `kill-line`, `kill-region` and
`kill-ring-save`. -/
def package : Package :=
  { name := "kill-ring"
    setup := do
      commandWith KillRingApi.killLineName killLine
      commandWith KillRingApi.killRegionName killRegion
      commandWith KillRingApi.killRingSaveName killRingSave }

end Editor.KillCommands
