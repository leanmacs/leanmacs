import TransientApi
import VersionControl.Log
import VersionControl.Status

/-!
# `vc-dispatch`: the status buffer's commands in a transient

magit's dispatch transient (`magit-dispatch`, on `h` and `?`), as the first
user of the interface package `transient-api`
(`docs/design/keymaps-and-modes.md`, "Transients (built)"): `dispatch`, a
transient named `vc-dispatch` with no infixes, whose suffixes are the
commands the status buffer already has. Each suffix runs its command in the
window the transient was opened from, with no arguments, so it does what the
same command does run directly; the three of the group Remote open the
fetch, pull and push transients (`VersionControl/RemoteTransient.lean`) as
the status buffer's `f`, `F` and `P` do, and the two of the group Branch
open the branch and stash transients as the status buffer's `b` and `z` do.
The package defines it with
`TransientApi.define` (`VersionControl/Compiled.lean`), and the status
buffer's mode puts it on its leader suffix `?` (`VersionControl/Status.lean`,
"The mode").

The keys are single letters inside the transient, magit's where they are
free:

| Group | Key | Command | Why the key |
|---|---|---|---|
| Status | `s` | `vc-status-stage` | magit's stage, and the status buffer's suffix |
| Status | `u` | `vc-status-unstage` | magit's unstage, and the status buffer's suffix |
| Status | `x` | `vc-status-discard` | the status buffer's discard (magit's `k` is a motion here) |
| Status | `g` | `vc-status-refresh` | magit's refresh |
| Open | `c` | `vc-commit` | magit's commit |
| Open | `l` | `vc-log` | magit's log |
| Open | `w` | `vc-worktrees` | the status buffer's worktree list (magit's `Z`) |
| Remote | `f` | `vc-fetch-transient` | magit's fetch, and the status buffer's suffix |
| Remote | `F` | `vc-pull-transient` | magit's pull, and the status buffer's suffix |
| Remote | `P` | `vc-push-transient` | magit's push, and the status buffer's suffix |
| Branch | `b` | `vc-branch-transient` | magit's branch, and the status buffer's suffix |
| Branch | `z` | `vc-stash-transient` | magit's stash (magit's `Z` is its worktrees), and the status buffer's suffix |

Pinned by `VersionControlTest.dispatchChecks`.
-/

namespace Editor.VersionControl

open TransientApi

/-- The `vc-dispatch` transient (the module docs). -/
def dispatch : Transient :=
  { name := dispatchName, title := "Version control"
    groups :=
      #[{ title := "Status"
          suffixes :=
            #[{ key := "s", description := "Stage", command := stageName },
              { key := "u", description := "Unstage", command := unstageName },
              { key := "x", description := "Discard", command := discardName },
              { key := "g", description := "Refresh", command := refreshName }] },
        { title := "Open"
          suffixes :=
            #[{ key := "c", description := "Commit", command := commitName },
              { key := "l", description := "Log", command := logName },
              { key := "w", description := "Worktrees", command := worktreesName }] },
        { title := "Remote"
          suffixes :=
            #[{ key := "f", description := "Fetch", command := fetchTransientName },
              { key := "F", description := "Pull", command := pullTransientName },
              { key := "P", description := "Push", command := pushTransientName }] },
        { title := "Branch"
          suffixes :=
            #[{ key := "b", description := "Branch", command := branchTransientName },
              { key := "z", description := "Stash", command := stashTransientName }] }] }

end Editor.VersionControl
