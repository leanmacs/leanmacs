import BuffersApiTest.Fake
import Editor.Extension
import Editor.InputScheme.Test
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import FilesApiTest.Fake
import ProjectApiTest.Fake
import TransientApi
import VcApi
import VcApiTest.Fake
import VersionControl.Commit
import VersionControl.CommitTransient
import VersionControl.Compiled
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/CommitTransient.lean`

The model tests of the commit transient: `commitTransientChecks`. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows. The transient is opened from the status buffer with
`transient-api`'s fake (`TransientApiTest.fake`), which captures the status
buffer's window's keys and runs a suffix there, so no implementation package
is imported. Its driver is this module's, its one user; its keys
(`transientKeys`) are the support's, shared with the remote transients'
checks.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The id of the commit under `HEAD` in `transientRepository`. -/
def baseCommitId : String :=
  "b0b1b2b3b4b5b6b7"

/-- `HEAD`'s message in `transientRepository`: a subject and a body. -/
def headFullMessage : String :=
  "Amended subject\n\nIts body, kept.\n"

/-- The repository of the commit transient checks: `HEAD`, whose message has
a body, over `baseCommitId`, whose message is `Base commit`, and
`src/a.lean`, which the driver opens, staged. -/
def transientRepository : VersionControl.Model.Repository :=
  { committed := #[("src/a.lean", "one\n")], index := #[("src/a.lean", .file "two\n")]
    worktree := #[("src/a.lean", "two\n")]
    commits :=
      #[(baseCommitId, { files := #[("src/a.lean", "zero\n")], message := "Base commit\n" })]
    parents := #[baseCommitId], headMessage := headFullMessage }

/-- An unborn repository with `src/a.lean` staged. -/
def unbornTransientRepository : VersionControl.Model.Repository :=
  { index := #[("src/a.lean", .file "two\n")], worktree := #[("src/a.lean", "two\n")] }

/-- The commits the checks expect git to be asked for, each its own command
line on the job model. -/
def transientWrites : Array VersionControl.Request :=
  #[.commit {}, .commit { flags.signoff := true }, .commit { kind := .amend },
    .commit { kind := .reword }, .commit { kind := .extend },
    .commit { kind := .fixup baseCommitId }, .commit { kind := .squash baseCommitId },
    .commit { author := some "b <b@example.com>" }, .commit { flags.all := true },
    .commit { flags.allowEmpty := true }, .commit { flags.noVerify := true },
    .commit { flags := { all := true, allowEmpty := true, noVerify := true, signoff := true } },
    .commit { kind := .fixup "HEAD~1" }]

/-- The driver of the commit transient checks over `repository`: the status
buffer's driver (`statusDriverOf`), its git answering `transientWrites`,
with every job of the version-control registrations, `transientKeys`, and
the extension points answered as version control's package registers them,
so `vc-commit-transient` is the transient of its name; `src/a.lean` opened
and the status shown, settled. Its recent read and its read of `HEAD`'s
message run over `reads`, the version-control model of `repository` by
default. -/
def transientStart (repository : VersionControl.Model.Repository := transientRepository)
    (reads : String → System.FilePath → VersionControl.Handler := fun _ _ =>
      VersionControl.Model.readHandler repository) :
    Option TestDriver :=
  (statusDriverOf repository transientWrites #[] stagingJobs transientKeys reads).map fun driver =>
    let driver :=
      { driver with
        keys :=
          withExtensionsOf driver.keys
            #[openAttachPackage, FilesApiTest.fake, BuffersApiTest.fake,
              ProjectApiTest.fakeWith openFound, VersionControl.package] }
    settledAfter (settledAfter driver "C-o a") "C-v s"

/-- What git was fed in `driver`: each command and its input. -/
def fedOf (driver : TestDriver) : Array (Process.Command × ByteArray) :=
  driver.jobs.processes.fed

/-- The checks of the commit transient (`VersionControl/CommitTransient.lean`)
on the status buffer's driver with `transient-api`'s fake. -/
def commitTransientChecks : List Check :=
  [{  name :=
        "criterion: the localleader c in the status buffer opens the commit transient: the focused window's keys are captured for vc-commit-transient and no git command runs; the mode's c is vc-commit-transient, and the transient at the point is commitTransient, with nothing wrong with it"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let opened := settledAfter start "C-c c"
            let state := opened.loop.state
            let registry := hostedRegistry #[VersionControl.package]
            (state.captureFor? state.frame.focused).map (·.label) ==
                some VersionControl.commitTransientName &&
              gitStarted opened == gitStarted start &&
              VersionControl.mode.locals.contains ("c", VersionControl.commitTransientName) &&
              hostedAsked registry
                  (Extension.named TransientApi.Transient (·.name) "vc-commit-transient") ==
                some (some VersionControl.commitTransient) &&
              VersionControl.commitTransient.problem? == none },
    { name :=
        "criterion: commit chosen in the commit transient with --signoff toggled opens a message buffer of an empty line and the help block, focused, and its accept feeds git commit --file=- --cleanup=strip --signoff the buffer's text; with no switch it feeds the plain commit"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let opened := settledAfter start "C-c c - s c"
            let accepted := settledAfter opened "C-v m C-v y"
            let plain := settledAfter (settledAfter start "C-c c c") "C-v m C-v y"
            (showingFocused opened).map (·.buffer.name) == some messageBufferName &&
              (namedText opened messageBufferName).map (·.startsWith "\n# Press ") == some true &&
              fedOf opened == #[] &&
              fedOf accepted ==
                #[(gitCommitWith #["--file=-", "--cleanup=strip", "--signoff"],
                    stagingMessage.toUTF8)] &&
              echoOf accepted == some "vc-commit: committed Subject line" &&
              fedOf plain == #[(gitCommitRun, stagingMessage.toUTF8)] },
    { name :=
        "criterion: under keys whose localleader is C-c, a new message buffer's help block names the mode's C-c c for vc-commit-accept and C-c k for vc-commit-abort, beside the global keys bound to them"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let lines :=
              ((namedText (settledAfter start "C-c c c") messageBufferName).map
                    (·.splitOn "\n")).getD
                []
            lines.contains "# Press C-c c or C-v y to commit (vc-commit-accept)." &&
              lines.contains "# Press C-c k or C-v q to abort (vc-commit-abort)." },
    { name :=
        "each of the switches - a, - e and - n toggled alone before commit sends its own argument, --all, --allow-empty or --no-verify, and the four together send all four, in the order git is run with"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let fedWith (switches : String) :=
              fedOf (settledAfter (settledAfter start s!"C-c c {switches} c") "C-v m C-v y")
            let commitWith (arguments : Array String) :=
              #[(gitCommitWith (#["--file=-", "--cleanup=strip"] ++ arguments),
                  stagingMessage.toUTF8)]
            [("- a", #["--all"]), ("- e", #["--allow-empty"]), ("- n", #["--no-verify"]),
                  ("- a - e - n - s", #["--all", "--allow-empty", "--no-verify", "--signoff"])].all
              fun (switches, arguments) => fedWith switches == commitWith arguments },
    { name :=
        "criterion: amend opens the message buffer filled with HEAD's full message, subject and body, an empty line and the help block listing the staged files, and starts no commit until its accept, which feeds git commit --amend --file=- --cleanup=strip the buffer's text, its # lines dropped"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let opened := settledAfter start "C-c c a"
            let accepted := settledAfter opened "C-v y"
            let text := (namedText opened messageBufferName).getD ""
            (showingFocused opened).map (·.buffer.name) == some messageBufferName &&
              text.startsWith (headFullMessage ++ "\n# Press ") &&
              (text.splitOn "\n").contains "#\tmodified:   src/a.lean" &&
              (showingFocused opened).bind (·.cursors) == some #[⟨0, 0⟩] &&
              fedOf opened == #[] &&
              !opened.pending.any (·.name == VersionControl.commitJob) &&
              fedOf accepted ==
                #[(gitCommitWith #["--amend", "--file=-", "--cleanup=strip"],
                    (headFullMessage ++ "\n").toUTF8)] &&
              echoOf accepted == some "vc-commit: amended HEAD: Amended subject" &&
              (accepted.loop.state.findBuffer messageBufferName).isNone },
    { name :=
        "criterion: extend starts the commit job at once, with no message read and no message buffer, and it feeds git commit --amend --no-edit --cleanup=verbatim nothing"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let (pressed, _) := fedTo start (presses "C-c c e")
            let settled := settledOn pressed []
            pressed.pending.any (·.name == VersionControl.commitJob) &&
              !pressed.pending.any (·.name == VersionControl.commitMessageJob) &&
              (pressed.loop.state.findBuffer messageBufferName).isNone &&
              fedOf settled ==
                #[(gitCommitWith #["--amend", "--no-edit", "--cleanup=verbatim"], .empty)] &&
              echoOf settled == some "vc-commit: extended HEAD" },
    { name :=
        "criterion: amend, extend and reword on an unborn branch are refused with a message, start no job and open no message buffer"
      run :=
        pure <|
          match transientStart unbornTransientRepository with
          | none => false
          | some start =>
            [("a", VersionControl.amendName), ("e", VersionControl.extendName),
                  ("w", VersionControl.rewordName)].all
              fun (key, name) =>
                let refused := settledAfter start s!"C-c c {key}"
                echoOf refused == some s!"{name}: r@main has no commit yet" &&
                refused.next == start.next &&
                refused.pending.isEmpty &&
                (refused.loop.state.findBuffer messageBufferName).isNone },
    { name :=
        "reword fills the message buffer with HEAD's message and the help block, which says the index is not committed and lists no file, and its accept feeds git commit --amend --only --file=- --cleanup=strip the text as edited"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let opened := settledAfter start "C-c c w"
            let accepted := settledAfter opened "C-v n C-v y"
            let text := (namedText opened messageBufferName).getD ""
            text.startsWith (headFullMessage ++ "\n# Press ") &&
              (text.splitOn "\n").contains
                "# Rewording HEAD: its tree is kept, the index is not committed." &&
              !(text.splitOn "\n").any (·.startsWith "#\t") &&
              fedOf accepted ==
                #[(gitCommitWith #["--amend", "--only", "--file=-", "--cleanup=strip"],
                    "edited\n".toUTF8)] &&
              echoOf accepted == some "vc-commit: reworded HEAD: edited" },
    { name :=
        "vc-commit asked while a reword's message buffer is shown rewrites its help block for a new commit: the staged files listed, the reword's line gone, HEAD's message kept above one block"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let reshown := settledAfter (settledAfter start "C-c c w") "C-v c"
            let text := (namedText reshown messageBufferName).getD ""
            let lines := text.splitOn "\n"
            text.startsWith (headFullMessage ++ "\n# Press ") &&
              lines.contains "#\tmodified:   src/a.lean" &&
              !lines.contains "# Rewording HEAD: its tree is kept, the index is not committed." &&
              (lines.filter (·.startsWith "# Press ")).length == 2 },
    { name :=
        "commit asked again with --all while its message buffer is kept rewrites its help block to list a tracked file's unstaged change too, the text typed above it kept"
      run :=
        pure <|
          let repository :=
            { transientRepository with
              committed := #[("src/a.lean", "one\n"), ("src/u.lean", "u\n")]
              index := #[("src/a.lean", .file "two\n"), ("src/u.lean", .file "u\n")]
              worktree := #[("src/a.lean", "two\n"), ("src/u.lean", "changed\n")] }
          match transientStart repository with
          | none => false
          | some start =>
            let typed := settledAfter (settledAfter start "C-c c c") "C-v i"
            let plain := (namedText typed messageBufferName).getD ""
            let reshown := settledAfter (settledAfter typed "C-v s") "C-c c - a c"
            let text := (namedText reshown messageBufferName).getD ""
            let lines := text.splitOn "\n"
            !(plain.splitOn "\n").contains "#\tmodified:   src/u.lean" &&
              (showingFocused reshown).map (·.buffer.name) == some messageBufferName &&
              text.startsWith "Subject line\n" &&
              lines.contains "#\tmodified:   src/a.lean" &&
              lines.contains "#\tmodified:   src/u.lean" &&
              (lines.filter (·.startsWith "# Press ")).length == 2 },
    { name :=
        "fixup with the cursor on a commit row of Recent commits commits a fixup of that commit at once: git commit --fixup=<its id> --no-edit, fed nothing"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let fixed := settledAfter start "C-r 5 C-c c f"
            namedText start statusBufferName ==
                some
                  ("r@main: on main\nStaged changes (1)\n  modified: src/a.lean\n" ++
                    "Recent commits\n  head Amended subject\n  b0b1b2b3 Base commit\n") &&
              fedOf fixed ==
                #[(gitCommitWith #[s!"--fixup={baseCommitId}", "--no-edit"], .empty)] &&
              echoOf fixed == some "vc-commit: committed a fixup of b0b1b2b3" },
    { name :=
        "fixup elsewhere asks Fixup: with the recent commits' rows as candidates, and an accepted short id commits a fixup of that commit's full id"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let asked := settledAfter start "C-r 2 C-c c f"
            let candidates :=
              (asked.loop.state.prompt.map fun shown => shown.candidates.all.map (·.text)).getD #[]
            let fixed := settledOn asked ([.commit "b0b1b2b3"] ++ presses "C-p y")
            asked.loop.state.prompt.map (·.label) == some "Fixup: " &&
              candidates == #["head Amended subject", "b0b1b2b3 Base commit"] &&
              fedOf asked == #[] &&
              fedOf fixed ==
                #[(gitCommitWith #[s!"--fixup={baseCommitId}", "--no-edit"], .empty)] },
    { name :=
        "squash with the cursor on a commit row of Recent commits commits a squash of that commit at once: git commit --squash=<its id> --no-edit, fed nothing, said as committed a squash of <id8>"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let squashed := settledAfter start "C-r 5 C-c c s"
            fedOf squashed ==
                #[(gitCommitWith #[s!"--squash={baseCommitId}", "--no-edit"], .empty)] &&
              echoOf squashed == some "vc-commit: committed a squash of b0b1b2b3" },
    { name :=
        "squash elsewhere asks Squash: with the recent commits' rows as candidates, and an accepted short id commits a squash of that commit's full id"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let asked := settledAfter start "C-r 2 C-c c s"
            let candidates :=
              (asked.loop.state.prompt.map fun shown => shown.candidates.all.map (·.text)).getD #[]
            let squashed := settledOn asked ([.commit "b0b1b2b3"] ++ presses "C-p y")
            asked.loop.state.prompt.map (·.label) == some "Squash: " &&
              candidates == #["head Amended subject", "b0b1b2b3 Base commit"] &&
              fedOf asked == #[] &&
              fedOf squashed ==
                #[(gitCommitWith #[s!"--squash={baseCommitId}", "--no-edit"], .empty)] &&
              echoOf squashed == some "vc-commit: committed a squash of b0b1b2b3" },
    { name :=
        "an author answered for --author= through the prompt reaches the commit as --author=b <b@example.com>; a malformed author is said, and nothing opens or starts"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let asked := settledAfter start "C-c c - A"
            let authored :=
              settledAfter
                (settledOn asked ([.commit "b <b@example.com>"] ++ presses "C-p y" ++ presses "c"))
                "C-v m C-v y"
            let malformed :=
              settledOn (settledAfter start "C-c c - A")
                ([.commit "b"] ++ presses "C-p y" ++ presses "c")
            asked.loop.state.prompt.map (·.label) == some "Author: " &&
              fedOf authored ==
                #[(gitCommitWith #["--file=-", "--cleanup=strip", "--author=b <b@example.com>"],
                    stagingMessage.toUTF8)] &&
              echoOf malformed == some "vc-commit: b is not Name <email>" &&
              (malformed.loop.state.findBuffer messageBufferName).isNone &&
              malformed.pending.isEmpty },
    { name :=
        "fixup and squash on an unborn branch are refused with a message, start no job and ask nothing"
      run :=
        pure <|
          match transientStart unbornTransientRepository with
          | none => false
          | some start =>
            [("f", VersionControl.fixupName), ("s", VersionControl.squashName)].all
              fun (key, name) =>
                let refused := settledAfter start s!"C-c c {key}"
                echoOf refused == some s!"{name}: r@main has no commit yet" &&
                refused.next == start.next &&
                refused.pending.isEmpty &&
                refused.loop.state.prompt.isNone },
    { name :=
        "fixup with no recent commits read says no recent commit to pick, asks nothing and starts no job"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .log .. => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler transientRepository request
        pure <|
          match transientStart (reads := reads) with
          | none => false
          | some start =>
            let refused := settledAfter start "C-c c f"
            echoOf refused == some "vc-commit-fixup: no recent commit to pick" &&
              refused.loop.state.prompt.isNone &&
              refused.pending.isEmpty &&
              fedOf refused == #[] },
    { name := "an empty answer to Fixup: says nothing picked and starts no commit"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let asked := settledAfter start "C-r 2 C-c c f"
            let answered := settledAfter asked "C-p y"
            asked.loop.state.prompt.map (·.label) == some "Fixup: " &&
              echoOf answered == some "vc-commit-fixup: nothing picked" &&
              answered.pending.isEmpty &&
              fedOf answered == #[] },
    { name :=
        "an answer to Fixup: that begins no recent commit's id is its first word, a revision as typed, and commits a fixup of it; a dashed one is said and starts no commit"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let asked := settledAfter start "C-r 2 C-c c f"
            let typed := settledOn asked ([.commit "HEAD~1 and more"] ++ presses "C-p y")
            let dashed := settledOn asked ([.commit "-x"] ++ presses "C-p y")
            fedOf typed == #[(gitCommitWith #["--fixup=HEAD~1", "--no-edit"], .empty)] &&
              echoOf typed == some "vc-commit: committed a fixup of HEAD~1" &&
              echoOf dashed == some "vc-commit-fixup: -x starts with -" &&
              dashed.pending.isEmpty &&
              fedOf dashed == #[] },
    { name :=
        "extend pressed while a commit is in flight says a commit is running and starts no second commit"
      run :=
        pure <|
          match transientStart with
          | none => false
          | some start =>
            let (pressed, _) := fedTo start (presses "C-c c e")
            let (again, _) := fedTo pressed (presses "C-c c e")
            echoOf again == some "vc-commit-extend: a commit is running" &&
              fedOf (settledOn again []) ==
                #[(gitCommitWith #["--amend", "--no-edit", "--cleanup=verbatim"], .empty)] },
    { name :=
        "amend whose read of HEAD's message is refused says the refusal and opens no message buffer"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .fullMessage .. => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler transientRepository request
        pure <|
          match transientStart (reads := reads) with
          | none => false
          | some start =>
            let refused := settledAfter start "C-c c a"
            echoOf refused ==
                some
                  s!"vc-commit-amend: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              (refused.loop.state.findBuffer messageBufferName).isNone &&
              fedOf refused == #[] }]

end VersionControlTest
