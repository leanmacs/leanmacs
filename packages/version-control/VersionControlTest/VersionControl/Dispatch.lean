import BuffersApiTest.Fake
import Editor.Config.Packages
import Editor.Extension
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Shell
import Editor.Test.Workspace
import FilesApiTest.Fake
import ProjectApiTest.Fake
import TransientApi
import TransientApiTest.Fake
import VersionControl.Compiled
import VersionControl.Dispatch
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/Dispatch.lean`

The model tests of `vc-dispatch`: `dispatchChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows. The transient is opened with `transient-api`'s fake
(`TransientApiTest.fake`), which captures the status buffer's window's keys
and runs a suffix there, so no implementation package is imported.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The repository of the dispatch checks: `a.txt` changed and not staged,
`b.txt` untracked, and `src/a.lean`, which the driver opens, clean. -/
def dispatchRepository : VersionControl.Model.Repository :=
  { committed := #[("a.txt", "one\n"), ("src/a.lean", "a\n")]
    index := #[("a.txt", .file "one\n"), ("src/a.lean", .file "a\n")]
    worktree := #[("a.txt", "one\ntwo\n"), ("b.txt", "new\n"), ("src/a.lean", "a\n")] }

/-- The keys of the status buffer checks (`statusKeys`) with the commands of
`transient-api`'s fake too. -/
def dispatchingKeys : Loop.Keys TestScheme.scheme :=
  let keys :=
    dispatchKeys statusBindings
      (statusCommands ++ dispatchedOf TransientApiTest.fake.registered.commands)
  { statusKeys with command? := keys.command? }

/-- The driver of the dispatch checks: the status buffer's driver over
`dispatchRepository` (`statusDriverOf`), its git answering a stage, an
unstage and a discard of `a.txt`, with the fake's commands and the
extension points answered as version control's package registers them too,
so `vc-dispatch` is the transient of its name; `src/a.lean` opened, the
status shown, and the cursor on `a.txt`'s row, the fifth. -/
def dispatchStart : Option TestDriver :=
  (statusDriverOf dispatchRepository
        #[.stage #["a.txt"], .unstage #["a.txt"], .discard (.files #["a.txt"])] (keys :=
        dispatchingKeys)).map
    fun driver =>
      let driver :=
      { driver with
        keys :=
          withExtensionsOf driver.keys
            #[openAttachPackage, FilesApiTest.fake, BuffersApiTest.fake,
              ProjectApiTest.fakeWith openFound, VersionControl.package] }
      settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 4"

/-- `driver` once the command `name` has run directly, as a step of its
own, every job settled. -/
def ranDirectly (driver : TestDriver) (name : String) : TestDriver :=
  settledOn (driver.stepped (driver.loop.invoke driver.handed (invoke name))).1 []

/-- What the equivalence compares of `driver`: the git commands started in
`/r`, each buffer's name and text, the focused window's buffer, the open
prompt's label, the echo area, and the transient `transient-api`'s fake
holds open. -/
def comparedOf (driver : TestDriver) :
    Array Process.Command ×
      List (Option (String × Option String)) ×
      Option BufferId × Option String × String × Option String :=
  let state := driver.loop.state
  (gitStarted driver,
    (List.range state.buffers.size).map
      (fun index =>
        (state.buffer? ⟨index⟩).map fun buffer => (buffer.name, bufferText driver ⟨index⟩)),
    (showingFocused driver).map (·.id), state.prompt.map (·.label), state.echo,
    (state.workspaces.getUnscoped TransientApiTest.fakeStore).map (·.name))

/-- The checks of `vc-dispatch` (`VersionControl/Dispatch.lean`). -/
def dispatchChecks : List Check :=
  [{  name :=
        "vc-dispatch is the transient of its name at the point once the package version-control is installed, its suffixes running exactly stage, unstage, discard, refresh, commit, log, worktrees, the fetch, pull and push transients and the branch and stash transients, its keys distinct and nothing wrong with it"
      run :=
        pure <|
          let registry := hostedRegistry #[VersionControl.package]
          let chosen :=
            hostedAsked registry (Extension.named TransientApi.Transient (·.name) "vc-dispatch")
          chosen == some (some VersionControl.dispatch) &&
            VersionControl.dispatch.suffixes.map (·.command) ==
              #["vc-status-stage", "vc-status-unstage", "vc-status-discard", "vc-status-refresh",
                "vc-commit", "vc-log", "vc-worktrees", "vc-fetch-transient", "vc-pull-transient",
                "vc-push-transient", "vc-branch-transient", "vc-stash-transient"] &&
            VersionControl.dispatch.suffixes.map (·.key) ==
              #["s", "u", "x", "g", "c", "l", "w", "f", "F", "P", "b", "z"] &&
            VersionControl.dispatch.infixes.isEmpty &&
            VersionControl.dispatch.problem? == none },
    { name :=
        "the package registers vc-dispatch right after vc-status-parent, and the mode vc-status binds its leader suffix ? to it"
      run :=
        pure <|
          let names := VersionControl.package.registered.commands.map (·.name)
          let parent := names.findIdx? (· == VersionControl.parentName)
          let dispatch := names.findIdx? (· == VersionControl.dispatchName)
          parent.map (· + 1) == dispatch && dispatch.isSome &&
            VersionControl.mode.locals.contains ("?", VersionControl.dispatchName) },
    { name :=
        "each suffix of vc-dispatch, pressed in the status buffer, does what its command does run directly: the same git commands, the same buffers and texts, the same focused buffer, the same prompt, the same echo and the same transient open, none for the seven commands and the fetch, pull, push, branch or stash transient for f, F, P, b and z"
      run :=
        pure <|
          match dispatchStart with
          | some start =>
            let opens :=
              [("f", VersionControl.fetchTransientName), ("F", VersionControl.pullTransientName),
                ("P", VersionControl.pushTransientName), ("b", VersionControl.branchTransientName),
                ("z", VersionControl.stashTransientName)]
            VersionControl.dispatch.suffixes.all fun suffix =>
              let pressed := settledAfter start s!"C-c ? {suffix.key}"
              let opened := (opens.find? (·.1 == suffix.key)).map (·.2)
              comparedOf pressed == comparedOf (ranDirectly start suffix.command) &&
                (comparedOf pressed).2.2.2.2.2 == opened &&
                (pressed.loop.state.captureFor? pressed.loop.state.frame.focused).map (·.label) ==
                  opened
          | none => false },
    { name :=
        "b and z pressed in vc-dispatch open vc-branch-transient and vc-stash-transient, in the status buffer's window, and start no git command"
      run :=
        pure <|
          match dispatchStart with
          | some start =>
            [("b", VersionControl.branchTransientName),
                  ("z", VersionControl.stashTransientName)].all
              fun (key, name) =>
                let pressed := settledAfter start s!"C-c ? {key}"
                (comparedOf pressed).2.2.2.2.2 == some name &&
                (pressed.loop.state.captureFor? pressed.loop.state.frame.focused).map (·.label) ==
                  some name &&
                gitStarted pressed == gitStarted start
          | none => false },
    { name :=
        "stage pressed through vc-dispatch on a.txt's row runs git add of a.txt alone, after the status read, and no write of b.txt"
      run :=
        pure <|
          match dispatchStart with
          | some start =>
            let pressed := settledAfter start "C-c ? s"
            let started := gitStarted pressed
            let statusRead := gitRun VersionControl.Git.statusArguments
            let added := gitRun (VersionControl.Git.stageArguments #["a.txt"])
            started.contains added && started[0]? == some statusRead &&
              !started.any (·.arguments.contains "b.txt") &&
              (gitStarted start).all (· != added)
          | none => false }]

end VersionControlTest
