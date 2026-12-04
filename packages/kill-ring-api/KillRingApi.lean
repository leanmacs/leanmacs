/-!
# The interface package `kill-ring-api`

The interface package of the kill commands (`docs/design/extension-points.md`,
"Three layers"): the contract between the default package `kill-ring`, which
implements it, and whatever reaches the kill commands by name. A name another
package reaches is part of the contract a replacement must keep, so it is
declared here, in the interface package, and a reacher names the constant,
never the text ("Reaches by name"). The Vim scheme's insert state binds `C-k`
to `kill-line`, `C-y` to `yank` and `M-y` to `yank-pop`
(`Vim.Default.insertCommands`, `packages/evil/Evil/Vim/Default.lean`), so
`evil` requires this package. It registers no behaviour.

- **`names`** are the commands an implementation registers, in its order:
  the three kills, `kill-line`, `kill-region` and `kill-ring-save`, then
  `yank` and `yank-pop`.
- **`kills`** are the names whose run counts as a kill for the one after it:
  a kill that directly follows one of them adds to the kill ring's newest
  entry instead of pushing a new one (`docs/design/keymaps-and-modes.md`,
  "Registers"). It is kept apart from `names` so that a command declared
  here that is no kill is not one: `yank` and `yank-pop` are declared here
  but are no kills, so a kill right after a yank pushes a new entry.

Its test library publishes a fake (`KillRingApiTest.fake`) and the contract
check every implementation runs (`KillRingApiTest.contractChecks`).
-/

namespace KillRingApi

/-- The name of the command that kills from the cursor to the end of the
line, or the line break at its end. -/
def killLineName : String :=
  "kill-line"

/-- The name of the command that kills the view's selection. -/
def killRegionName : String :=
  "kill-region"

/-- The name of the command that saves the view's selection on the kill
ring without deleting it. -/
def killRingSaveName : String :=
  "kill-ring-save"

/-- The name of the command that inserts the kill ring's entry yanking reads
at the cursor, leaving the cursor after it. -/
def yankName : String :=
  "yank"

/-- The name of the command that, directly after a yank or another
yank-pop, replaces the text it inserted with the entry one older. -/
def yankPopName : String :=
  "yank-pop"

/-- Every name this interface declares: the names an implementation must
register, which the contract check holds it to, in the order the default
package registers them. -/
def names : Array String :=
  #[killLineName, killRegionName, killRingSaveName, yankName, yankPopName]

/-- The names whose run counts as a kill for the one after it, so that a
kill directly after one of them appends to the kill ring's newest entry
(the module docs). -/
def kills : Array String :=
  #[killLineName, killRegionName, killRingSaveName]

end KillRingApi
