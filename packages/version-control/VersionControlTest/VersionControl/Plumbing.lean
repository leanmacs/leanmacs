import VcApi
import VersionControl.Plumbing
import VersionControlTest.Check
import VersionControlTest.Git.Model

/-!
# Model tests: `VersionControl/Plumbing.lean`

The model tests of `VersionControl/Plumbing.lean`:
`versionControlPlumbingChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows.
-/

namespace VersionControlTest

open Editor

/-- What `git worktree list --porcelain -z` printed in `/d/r`, a main
checkout on `main` with three linked worktrees, made in a directory written
here `/d`: `git init r; cd r; echo a > a.txt; git add -A; g commit -m head;
git branch b; git branch feature/x`, then `git worktree add ../b-wt b; git
worktree add --detach "../a wt"; git worktree add ../gone -b gone; git
worktree lock ../b-wt --reason kept; rm -rf ../gone`. git lists the linked
ones by their administrative directories' names. -/
def worktreeListMixed : String :=
  "worktree /d/r\x00HEAD a655a818d91215d2e13ebd735265b112d61e150d\x00branch refs/heads/main\x00\x00" ++
    "worktree /d/a wt\x00HEAD a655a818d91215d2e13ebd735265b112d61e150d\x00detached\x00\x00" ++
    "worktree /d/gone\x00HEAD a655a818d91215d2e13ebd735265b112d61e150d\x00branch refs/heads/gone\x00prunable gitdir file points to non-existent location\x00\x00" ++
    "worktree /d/b-wt\x00HEAD a655a818d91215d2e13ebd735265b112d61e150d\x00branch refs/heads/b\x00locked kept\x00\x00"

/-- What `git worktree list --porcelain -z` printed in a bare repository
with one linked worktree: `git clone --bare r bare.git; cd bare.git; git
worktree add ../from-bare main`, in `/d`. -/
def worktreeListBare : String :=
  "worktree /d/bare.git\x00bare\x00\x00" ++
    "worktree /d/from-bare\x00HEAD a655a818d91215d2e13ebd735265b112d61e150d\x00branch refs/heads/main\x00\x00"

/-- What `git log --walk-reflogs --no-show-signature --no-color -z
--format=%H%x00%gs refs/stash --` printed: `git init d; cd d; echo a >
a.txt; git add -A; g commit -m head`, then `echo b > a.txt; git stash push
--quiet`, `echo c > a.txt; git stash push --quiet --message="two<LF>lines"`
and `echo é > a.txt; git stash push --quiet --message=héllo`. -/
def stashListThree : String :=
  "9a1040d3984bb20935ce5988b9b2ad6316ffcb10\x00On main: héllo\x00" ++
    "9bc4aecf8bed654959c289eebc1df9dba6ac52f9\x00On main: two lines\x00" ++
    "9632397e0bdbe0b1a478b6fefee1bb126e644393\x00WIP on main: a655a81 head\x00"

/-- What `git for-each-ref --format=%(refname) refs/heads/` printed in
`worktreeListMixed`'s repository. -/
def branchRefs : String :=
  "refs/heads/b\nrefs/heads/feature/x\nrefs/heads/gone\nrefs/heads/main\n"

/-- What `git diff-tree -r -z --no-renames <base> <next>` printed: `git init
sub` holding a commit, then `git init d; cd d`, `m.txt`, `d.txt`, `t.txt`,
`x.sh`, `with space.txt` and `héllo.txt` written and committed as `base`;
then `m.txt`, `with space.txt` and `héllo.txt` changed, `git rm d.txt`,
`a.txt` written, `t.txt` made a link to `m.txt`, `chmod +x x.sh`, `git
submodule add ../sub sub`, and all committed as `next`. -/
def rawDiffMixed : String :=
  ":000000 100644 0000000000000000000000000000000000000000 8688a8ca6cf509b12d9b25114e11207f53ac3fd1 A\x00.gitmodules\x00" ++
    ":000000 100644 0000000000000000000000000000000000000000 78981922613b2afb6025042ff6bd878ac1994e85 A\x00a.txt\x00" ++
    ":100644 000000 4bcfe98e640c8284511312660fb8709b0afa888e 0000000000000000000000000000000000000000 D\x00d.txt\x00" ++
    ":100644 100644 6e9f0da13f19b444ec3a9c3d6e795ad35c0554a2 c48b5634fe43460805dc0ca67824bbb970dd4b04 M\x00héllo.txt\x00" ++
    ":100644 100644 28ce6a8b26aa170e1de65536fe8abe1832bd3242 08bb2331e777f431177c40df6841c0034f89fb58 M\x00m.txt\x00" ++
    ":000000 160000 0000000000000000000000000000000000000000 99b40b2607860a2c0bd8347079713da7ea949dd3 A\x00sub\x00" ++
    ":100644 120000 718f4d2ff533cf8ead8d3556cf43912bd245fbc4 347bda8b202a5db796d1fe649680232fde0f6c3a T\x00t.txt\x00" ++
    ":100644 100644 f05367e3b20ebba4db1ac176615bde75d2fc1638 ae138b0b5c6ef541479c06869a3cc2fc78dc7350 M\x00with space.txt\x00" ++
    ":100644 100755 587be6b4c3f93f93c489c0111bba5596147a26cb 587be6b4c3f93f93c489c0111bba5596147a26cb M\x00x.sh\x00"

/-- What `git cat-file --batch` printed fed two ids, a line each: the blob of
`line\nwith\0nul\n` and the empty blob. -/
def batchTwo : ByteArray :=
  "b15bec5cc12be2d6c08c29b7fb19d58f8af19499 blob 14\nline\nwith".toUTF8 ++ ByteArray.mk #[0] ++
    "nul\n\ne69de29bb2d1d6434b8b29ae775ad8c2e48c5391 blob 0\n\n".toUTF8

/-- What `git remote` printed in `porcelainTracking`'s repository once `git
remote add empty ../nowhere.git` and `git remote add team/one
../remote.git` were run, a branch `feature/x` pushed to `remote.git` from
its clone, and `git fetch team/one` run. -/
def remoteNames : String :=
  "empty\norigin\nteam/one\n"

/-- What `git for-each-ref --format=%(refname) refs/remotes/` printed in
the same repository: each remote's `HEAD`, which a fetch makes, among the
branches. -/
def remoteRefs : String :=
  "refs/remotes/origin/HEAD\nrefs/remotes/origin/main\nrefs/remotes/team/one/HEAD\n" ++
    "refs/remotes/team/one/feature/x\nrefs/remotes/team/one/main\n"

/-- The checks of the readers of git's plumbing
(`VersionControl/Plumbing.lean`), on the fixtures. -/
def versionControlPlumbingChecks : List Check :=
  let raw (status oldMode newMode oldId newId path : String) : VersionControl.Plumbing.RawChange :=
    { oldMode, newMode, oldId, newId, status, path }
  let zero := VersionControl.Model.Repository.zeros
  let one := "1" ++ (zero.drop 1).toString
  [{  name :=
        "a worktree list reads as the main worktree first, then the linked ones in path order, each with its branch, a detached one as detached, a path with a space whole, locked and prunable ones kept"
      run :=
        pure <|
          (VersionControl.Plumbing.parseWorktrees worktreeListMixed.toUTF8).toOption ==
            some
              #[{ path := "/d/r", head := .branch "main" },
                { path := "/d/a wt", head := .detached },
                { path := "/d/b-wt", head := .branch "b" },
                { path := "/d/gone", head := .branch "gone" }] },
    { name := "a bare main repository is no worktree: only its linked worktree is listed"
      run :=
        pure <|
          (VersionControl.Plumbing.parseWorktrees worktreeListBare.toUTF8).toOption ==
            some #[{ path := "/d/from-bare", head := .branch "main" }] },
    { name :=
        "a worktree record that does not start with its path, or names no head, is refused, and so is no record"
      run :=
        pure <|
          VersionControl.Plumbing.parseWorktrees "HEAD 0\x00detached\x00\x00".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseWorktrees "worktree /d/r\x00HEAD 0\x00\x00".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseWorktrees ByteArray.empty matches .error _ },
    { name := "the branches read as their names, refs/heads/ stripped, one with / whole"
      run :=
        pure <|
          (VersionControl.Plumbing.parseBranches branchRefs.toUTF8).toOption ==
              some #["b", "feature/x", "gone", "main"] &&
            (VersionControl.Plumbing.parseBranches ByteArray.empty).toOption == some #[] &&
            VersionControl.Plumbing.parseBranches "refs/tags/v1\n".toUTF8 matches .error _ },
    { name :=
        "a raw diff reads as each change's modes, ids, status and path: added, deleted, modified, a gitlink, a type change, a path with a space and a non-ASCII path; a change of mode alone is dropped"
      run :=
        pure <|
          (VersionControl.Plumbing.parseRawDiff rawDiffMixed.toUTF8).toOption ==
            some
              #[raw "A" "000000" "100644" zero "8688a8ca6cf509b12d9b25114e11207f53ac3fd1"
                  ".gitmodules",
                raw "A" "000000" "100644" zero "78981922613b2afb6025042ff6bd878ac1994e85" "a.txt",
                raw "D" "100644" "000000" "4bcfe98e640c8284511312660fb8709b0afa888e" zero "d.txt",
                raw "M" "100644" "100644" "6e9f0da13f19b444ec3a9c3d6e795ad35c0554a2"
                  "c48b5634fe43460805dc0ca67824bbb970dd4b04" "héllo.txt",
                raw "M" "100644" "100644" "28ce6a8b26aa170e1de65536fe8abe1832bd3242"
                  "08bb2331e777f431177c40df6841c0034f89fb58" "m.txt",
                raw "A" "000000" "160000" zero "99b40b2607860a2c0bd8347079713da7ea949dd3" "sub",
                raw "T" "100644" "120000" "718f4d2ff533cf8ead8d3556cf43912bd245fbc4"
                  "347bda8b202a5db796d1fe649680232fde0f6c3a" "t.txt",
                raw "M" "100644" "100644" "f05367e3b20ebba4db1ac176615bde75d2fc1638"
                  "ae138b0b5c6ef541479c06869a3cc2fc78dc7350" "with space.txt"] },
    { name :=
        "a raw diff with a change that names no path, a rename's two paths, or too few fields is refused; no change at all is none"
      run :=
        pure <|
          VersionControl.Plumbing.parseRawDiff s!":100644 100644 {zero} {one} M\x00".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseRawDiff
                s!":100644 100644 {zero} {one} R100\x00a\x00b\x00".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseRawDiff ":100644 M\x00a\x00".toUTF8 matches .error _ &&
            (VersionControl.Plumbing.parseRawDiff ByteArray.empty).toOption == some #[] },
    { name :=
        "a batch reads each blob by its size, one holding a line feed and a NUL whole, and an empty one empty"
      run :=
        pure <|
          (VersionControl.Plumbing.parseBatch batchTwo).toOption ==
            some
              #[("b15bec5cc12be2d6c08c29b7fb19d58f8af19499",
                  "line\nwith".toUTF8 ++ ByteArray.mk #[0] ++ "nul\n".toUTF8),
                ("e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", ByteArray.empty)] },
    { name :=
        "the remotes read in byte order, each with its branches: a remote whose name holds a / takes its own refs, a branch with a / is whole, HEAD is left out, and a remote with no branch has none"
      run :=
        pure <|
          (VersionControl.Plumbing.parseRemotes remoteNames.toUTF8 remoteRefs.toUTF8).toOption ==
            some
              #[{ name := "empty" }, { name := "origin", branches := #["main"] },
                { name := "team/one", branches := #["feature/x", "main"] }] },
    { name := "a remote-tracking ref outside refs/remotes/ is refused"
      run :=
        pure <|
          VersionControl.Plumbing.parseRemotes "origin\n".toUTF8 "refs/heads/main\n".toUTF8 matches
            .error _ },
    { name :=
        "an upstream reads as git printed it: a remote and its merged ref, a local branch's under ., none as a NUL alone, and an unborn branch as nothing; a line with one half or no NUL, and two lines, are refused"
      run :=
        pure <|
          let read (printed : String) :=
            (VersionControl.Plumbing.parseUpstream printed.toUTF8).toOption
          read "origin\x00refs/heads/main\n" == some (.at "origin" "refs/heads/main") &&
            read ".\x00refs/heads/loc\n" == some (.at "." "refs/heads/loc") &&
            read "\x00\n" == some .none &&
            read "" == some .unborn &&
            read "origin\x00\n" == none &&
            read "origin\n" == none &&
            read "a\x00b\nc\x00d\n" == none },
    { name :=
        "a branch's configured upstream reads its own keys alone, exactly: its last remote and first merged ref, another branch's keys and one named like it ignored, nothing for no keys; output that is not UTF-8 is refused"
      run :=
        pure <|
          let read (branch printed : String) :=
            (VersionControl.Plumbing.parseBranchConfig branch printed.toUTF8).toOption
          let printed :=
            "branch.main.remote\norigin\x00branch.main.merge\nrefs/heads/main\x00" ++
              "branch.team/main.remote\norigin/team\x00branch.team/main.merge\nrefs/heads/x\x00" ++
              "branch.main.merge\nrefs/heads/second\x00branch.main.remote\nup\x00" ++
              "branch.mainline.remote\nother\x00branch.mainline.merge\nrefs/heads/m\x00"
          read "main" printed == some (some ("up", "refs/heads/main")) &&
            read "team/main" printed == some (some ("origin/team", "refs/heads/x")) &&
            read "loc" "branch.loc.remote\n.\x00branch.loc.merge\nrefs/heads/base\x00" ==
              some (some (".", "refs/heads/base")) &&
            read "main" "branch.main.merge\nrefs/heads/main\x00" == some none &&
            read "main" "" == some none &&
            read "ma.n" printed == some none &&
            (VersionControl.Plumbing.parseBranchConfig "main" (ByteArray.mk #[0xff, 0])).toOption ==
              none },
    { name :=
        "the branches take each local branch's upstream from the configuration, refs/heads/ dropped, a branch whose name holds / among them, a configured branch with no ref passed over, a branch with none having none; a configuration that is not UTF-8 is refused"
      run :=
        pure <|
          let config :=
            "branch.main.remote\norigin\x00branch.main.merge\nrefs/heads/main\x00" ++
              "branch.team/x.remote\n.\x00branch.team/x.merge\nrefs/heads/main\x00" ++
              "branch.gone.remote\norigin\x00branch.gone.merge\nrefs/heads/gone\x00"
          let remotes : Array VersionControl.Remote :=
            #[{ name := "origin", branches := #["main"] }]
          (VersionControl.Plumbing.branchesOf #["main", "side", "team/x"] config.toUTF8
                  remotes).toOption ==
              some
                { locals :=
                    #[{ name := "main", upstream := some ⟨"origin", "main"⟩ }, { name := "side" },
                      { name := "team/x", upstream := some ⟨".", "main"⟩ }]
                  remotes } &&
            (VersionControl.Plumbing.branchesOf #["main"] (ByteArray.mk #[0xff, 0]) #[]).toOption ==
              none },
    { name :=
        "a batch naming an id missing, an object that is not a blob, or content cut short is refused"
      run :=
        pure <|
          VersionControl.Plumbing.parseBatch
                "0123456789012345678901234567890123456789 missing\n".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseBatch s!"{zero} tree 0\n\n".toUTF8 matches .error _ &&
            VersionControl.Plumbing.parseBatch s!"{zero} blob 9\nshort\n".toUTF8 matches .error _ },
    { name :=
        "the stash list is each stash, newest first, its id and its message, a message whose lines git joined and one past ASCII among them"
      run :=
        pure <|
          (VersionControl.Plumbing.parseStashes stashListThree.toUTF8).toOption ==
            some
              #[{ id := "9a1040d3984bb20935ce5988b9b2ad6316ffcb10", message := "On main: héllo" },
                { id := "9bc4aecf8bed654959c289eebc1df9dba6ac52f9",
                  message := "On main: two lines" },
                { id := "9632397e0bdbe0b1a478b6fefee1bb126e644393"
                  message := "WIP on main: a655a81 head" }] },
    { name :=
        "a stash list of an odd count of fields or with an empty id is refused, and nothing is no stash"
      run :=
        pure <|
          VersionControl.Plumbing.parseStashes "abc\x00On main: x\x00def\x00".toUTF8 matches
              .error _ &&
            VersionControl.Plumbing.parseStashes "\x00On main: x\x00".toUTF8 matches .error _ &&
            (VersionControl.Plumbing.parseStashes ByteArray.empty).toOption == some #[] }]

end VersionControlTest
