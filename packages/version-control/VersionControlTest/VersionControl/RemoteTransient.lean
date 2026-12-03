import Editor.Extension
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import TransientApi
import TransientApiTest.Fake
import VcApi
import VcApiTest.Fake
import VersionControl.Compiled
import VersionControl.Remote
import VersionControl.RemoteTransient
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/RemoteTransient.lean`

The model tests of the fetch, pull and push transients:
`remoteTransientChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows. Each transient is opened from the status buffer with
`transient-api`'s fake (`TransientApiTest.fake`), which captures the status
buffer's window's keys and runs a suffix there, so no implementation package
is imported; the driver (`remoteDriverOf`, `remoteStart`) and its
repository are the support's, shared with the remote job's checks
(`VersionControlTest/VersionControl/Remote.lean`).
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The name of the transient the fake holds open in `driver`, if one is. -/
def openTransient (driver : TestDriver) : Option String :=
  (driver.loop.state.workspaces.getUnscoped TransientApiTest.fakeStore).map (·.name)

/-- The git commands `after` started that `before` had not, oldest first. -/
def startedSince (before after : TestDriver) : Array Process.Command :=
  (gitStarted after).extract (gitStarted before).size

/-- The reads a pull or a push to the upstream of `main` runs first. -/
def mainUpstreamReads : Array Process.Command :=
  #[gitRun #["symbolic-ref", "--quiet", "HEAD"],
    gitRun
      #["for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)",
        "refs/heads/main"]]

/-- The description of the suffix of the key `key` of `t`, if it has one. -/
def describedKey (t : TransientApi.Transient) (key : String) : Option String :=
  (t.suffixes.find? (·.key == key)).map (·.description)

/-- The description of the suffix of the key `key` of the transient the
fake holds open in `driver`, as computed. -/
def openedDescription (driver : TestDriver) (key : String) : Option String :=
  (TransientApiTest.openedTransient? driver.loop.state).bind (describedKey · key)

/-- The checks of the fetch, pull and push transients
(`VersionControl/RemoteTransient.lean`) on the status buffer's driver with
`transient-api`'s fake, and of their pure helpers. -/
def remoteTransientChecks : List Check :=
  [{  name :=
        "the push and pull transients computed from a record with the upstream origin/main describe u as origin/main, and the fetch transient as its remote, origin; with no upstream each u keeps upstream"
      run :=
        pure <|
          let upstream : VersionControl.Upstream :=
            { name := "origin/main", remote := some "origin", branch := "main" }
          let record : VersionControl.StatusRecord := { upstream := some upstream }
          describedKey (VersionControl.pushProvided record) "u" == some "origin/main" &&
            describedKey (VersionControl.pullProvided record) "u" == some "origin/main" &&
            describedKey (VersionControl.fetchProvided record) "u" == some "origin" &&
            [VersionControl.pushProvided {}, VersionControl.pullProvided {},
                  VersionControl.fetchProvided {}].all
              (describedKey · "u" == some "upstream") },
    { name :=
        "criterion 5: from a file buffer of /r whose status buffer was never opened, vc-push-transient's u reads upstream before the repository read lands and origin/main after it, and u then pushes main to origin/main"
      run :=
        match fileStart with
        | none => pure false
        | some start =>
          let opened := (fedTo start (presses "C-v P")).1
          let landed := settledOn opened []
          let pushed := settledAfter landed "u"
          saw
            (openTransient opened == some VersionControl.pushTransientName &&
              openedDescription opened "u" == some "upstream" &&
              openedDescription landed "u" == some "origin/main" &&
              (startedSince landed pushed).contains pushRun &&
              echoOf pushed == some "vc-push: pushed main to origin/main")
            s!"{openedDescription opened "u"} {openedDescription landed "u"} {repr (startedSince landed pushed)} {echoOf pushed}" },
    { name :=
        "criterion 11: from the status buffer of a branch with an unpushed commit, the localleader P opens the push transient and runs only the repository read; push to upstream reads the branch and its upstream and pushes main to main of origin, said, and the status read after it shows no Unpushed section, the branch even with its upstream"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c P"
          let pushed := settledAfter opened "u"
          let before := (namedText start statusBufferName).getD ""
          let after := (namedText pushed statusBufferName).getD ""
          let since := startedSince opened pushed
          saw
            ((before.splitOn "Unpushed to origin/main (1)\n  l1 l1\n").length == 2 &&
              openTransient opened == some VersionControl.pushTransientName &&
              startedSince start opened == repositoryReadRuns &&
              since.extract 0 3 == mainUpstreamReads.push pushRun &&
              (since.extract 3).contains (gitRun VersionControl.Git.statusArguments) &&
              after ==
                "r@main: on main\nUpstream: origin/main, ahead 0, behind 0\nno changes\n" ++
                  "Recent commits\n  l1 l1\n  head head\n" &&
              (pushed.loop.state.workspaces.get VersionControl.statusStore
                  (.local "/r")).unpushed.isEmpty &&
              echoOf pushed == some "vc-push: pushed main to origin/main")
            s!"{repr before} {repr after} {repr since} {echoOf pushed}" },
    { name :=
        "criterion 12: push to upstream with --force-with-lease toggled sends a push carrying it; push elsewhere with --set-upstream toggled, answered origin/feature, sends a push to refs/heads/feature carrying it; with no switch neither is there"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let leased := settledAfter start "C-c P - f u"
          let asked := settledAfter start "C-c P - u e"
          let elsewhere := settledOn asked ([.commit "origin/feature"] ++ presses "C-p y")
          let plainAsked := settledAfter start "C-c P e"
          let plain := settledOn plainAsked ([.commit "origin/feature"] ++ presses "C-p y")
          saw
            ((startedSince start leased).contains (pushRun #["--force-with-lease"]) &&
              !(startedSince start leased).contains pushRun &&
              asked.loop.state.prompt.map (·.label) == some "Push to: " &&
              startedSince asked elsewhere ==
                #[gitRun #["symbolic-ref", "--quiet", "HEAD"],
                    pushRun #["--set-upstream"] "feature"] ++
                  (startedSince asked elsewhere).extract 2 &&
              (startedSince plainAsked plain).extract 0 2 ==
                #[gitRun #["symbolic-ref", "--quiet", "HEAD"], pushRun #[] "feature"] &&
              echoOf elsewhere == some "vc-push: pushed main to origin/feature")
            s!"{repr (startedSince start leased)} {repr (startedSince asked elsewhere)} {echoOf elsewhere}" },
    { name :=
        "criterion 13: the localleader f opens the fetch transient and runs only the repository read; fetch from upstream, with the remotes mirror and origin and the upstream origin/main, fetches origin alone"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c f"
          let fetched := settledAfter opened "u"
          let since := startedSince opened fetched
          saw
            (openTransient opened == some VersionControl.fetchTransientName &&
              startedSince start opened == repositoryReadRuns &&
              since[0]? == some (gitNetworkRun #["fetch", "origin"]) &&
              !since.contains (gitNetworkRun #["fetch", "mirror"]) &&
              !since.contains (gitNetworkRun #["fetch", "--all"]) &&
              echoOf fetched == some "vc-fetch: fetched origin")
            s!"{repr since} {echoOf fetched}" },
    { name :=
        "criterion 14: the localleader F opens the pull transient; pull with --rebase toggled reads the branch and its upstream and sends a pull carrying --rebase; without it the pull is --no-rebase --ff-only"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c F"
          let rebased := settledAfter opened "- r u"
          let plain := settledAfter opened "u"
          saw
            (openTransient opened == some VersionControl.pullTransientName &&
              (startedSince opened rebased).extract 0 3 ==
                mainUpstreamReads.push
                  (gitNetworkRun #["pull", "--rebase", "origin", "refs/heads/main"]) &&
              (startedSince opened plain).extract 0 3 ==
                mainUpstreamReads.push
                  (gitNetworkRun
                    #["pull", "--no-rebase", "--ff-only", "origin", "refs/heads/main"]) &&
              echoOf plain == some "vc-pull: pulled origin/main")
            s!"{repr (startedSince opened rebased)} {echoOf plain}" },
    { name :=
        "fetch all fetches every remote, and fetch elsewhere asks Fetch from: with the remotes' names, fetching the answer's first word; an empty answer says nothing picked and runs nothing"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c f"
          let all := settledAfter opened "a"
          let asked := settledAfter start "C-c f e"
          let candidates :=
            (asked.loop.state.prompt.map fun shown => shown.candidates.all.map (·.text)).getD #[]
          let picked := settledOn asked ([.commit "mirror and more"] ++ presses "C-p y")
          let empty := settledAfter asked "C-p y"
          saw
            ((startedSince opened all)[0]? == some (gitNetworkRun #["fetch", "--all"]) &&
              echoOf all == some "vc-fetch: fetched every remote" &&
              asked.loop.state.prompt.map (·.label) == some "Fetch from: " &&
              candidates == #["mirror", "origin"] &&
              (startedSince asked picked)[0]? == some (gitNetworkRun #["fetch", "mirror"]) &&
              echoOf empty == some "vc-fetch-elsewhere: nothing picked" &&
              startedSince asked empty == #[])
            s!"{repr candidates} {repr (startedSince asked picked)} {echoOf empty}" },
    { name :=
        "push elsewhere offers each remote-tracking branch and the checked-out branch on each remote lacking it; an answer that names no remote is said and starts nothing"
      run :=
        let repository :=
          { remoteRepository with tracking := #[("origin/dev", "head"), ("origin/main", "head")] }
        match remoteStart repository with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-c P e"
          let candidates :=
            (asked.loop.state.prompt.map fun shown => shown.candidates.all.map (·.text)).getD #[]
          let nowhere := settledOn asked ([.commit "nowhere/x"] ++ presses "C-p y")
          saw
            (candidates == #["mirror/main", "origin/dev", "origin/main"] &&
              echoOf nowhere == some "vc-push-elsewhere: nowhere/x names no remote" &&
              startedSince asked nowhere == #[])
            s!"{repr candidates} {echoOf nowhere}" },
    { name :=
        "fetch from upstream fetches the remote the upstream's configuration names, never one its name only starts with: origin's team/main, among the remotes origin and origin/team, fetches origin; a local branch named origin/topic is not on a remote, though origin is one"
      run :=
        let prefixed :=
          { remoteRepository with
            remotes := #[("mirror", "r"), ("origin", "r"), ("origin/team", "r")]
            tracking := #[("mirror/main", "head"), ("origin/team/main", "head")]
            upstreams := #[("main", "origin", "team/main")] }
        let local_ :=
          { remoteRepository with
            branches := #[("origin/topic", "head")], upstreams := #[("main", ".", "origin/topic")] }
        match remoteStart prefixed, remoteStart local_ with
        | some prefixedStart, some localStart =>
          let prefixedOpened := settledAfter prefixedStart "C-c f"
          let localOpened := settledAfter localStart "C-c f"
          let fetched := settledAfter prefixedOpened "u"
          let refused := settledAfter localOpened "u"
          let since := startedSince prefixedOpened fetched
          saw
            (since[0]? == some (gitNetworkRun #["fetch", "origin"]) &&
              echoOf fetched == some "vc-fetch: fetched origin" &&
              echoOf refused == some "vc-fetch-upstream: origin/topic is not on a remote" &&
              startedSince localOpened refused == #[])
            s!"{repr since} {echoOf fetched} {echoOf refused}"
        | _, _ => pure false },
    { name :=
        "with no upstream, fetch, pull and push to upstream each say so and start no job; push to upstream points at push elsewhere with --set-upstream"
      run :=
        match remoteStart { remoteRepository with upstreams := #[] } with
        | none => pure false
        | some start =>
          let fetchOpened := settledAfter start "C-c f"
          let pullOpened := settledAfter start "C-c F"
          let pushOpened := settledAfter start "C-c P"
          let fetched := settledAfter fetchOpened "u"
          let pulled := settledAfter pullOpened "u"
          let pushed := settledAfter pushOpened "u"
          saw
            (echoOf fetched == some "vc-fetch-upstream: r@main has no upstream" &&
              echoOf pulled == some "vc-pull-upstream: r@main has no upstream" &&
              echoOf pushed ==
                some
                  "vc-push-upstream: r@main has no upstream; push elsewhere with --set-upstream" &&
              startedSince fetchOpened fetched == #[] &&
              startedSince pullOpened pulled == #[] &&
              startedSince pushOpened pushed == #[])
            s!"{echoOf fetched} {echoOf pulled} {echoOf pushed}" },
    { name :=
        "a second fetch before the first settles replaces it: one remote job pending, the second's; a push in between does not cancel a fetch"
      run :=
        pure <|
          match remoteStart with
          | none => false
          | some start =>
            let (twice, _) := fedTo start (presses "C-c f u C-c f u")
            let (mixed, _) := fedTo start (presses "C-c f u C-c P u")
            let remoteJobs (driver : TestDriver) :=
              driver.pending.filter (·.name == VersionControl.remoteJob)
            (remoteJobs twice).size == 1 &&
              (remoteJobs twice).map (·.id) == #[((twice.pending.map (·.id)).foldl max 0)] &&
              ((startedSince start twice).filter (· == gitNetworkRun #["fetch", "origin"])).size ==
                2 &&
              (remoteJobs mixed).size == 2 },
    { name :=
        "a target splits at the longest remote name, none when it names no remote or no branch"
      run :=
        pure <|
          let remotes : Array VersionControl.Remote :=
            #[{ name := "origin" }, { name := "team" }, { name := "team/one" }]
          VersionControl.splitTarget? remotes "team/one/feature/x" ==
              some { remote := "team/one", branch := "feature/x" } &&
            VersionControl.splitTarget? remotes "team/dev" ==
              some { remote := "team", branch := "dev" } &&
            VersionControl.splitTarget? remotes "nowhere/x" == none &&
            VersionControl.splitTarget? remotes "origin/" == none &&
            VersionControl.pushCandidates #[{ name := "o", branches := #["main"] }, { name := "m" }]
                (some "main") ==
              #["o/main", "m/main"] },
    { name :=
        "the transients at the point are fetchTransient, pullTransient and pushTransient, each naming its provider, registered under its name, and with nothing wrong, on the mode's f, F and P"
      run :=
        pure <|
          let registry := hostedRegistry #[VersionControl.package]
          [VersionControl.fetchTransient, VersionControl.pullTransient,
                  VersionControl.pushTransient].all
              (fun transient =>
                hostedAsked registry
                      (Extension.named TransientApi.Transient (·.name) transient.name) ==
                    some (some { transient with provider := some transient.name }) &&
                  hostedAsked registry
                      ((·.map (·.name)) <$>
                        Extension.named TransientApi.Provider (·.name) transient.name) ==
                    some (some transient.name) &&
                  transient.problem? == none) &&
            VersionControl.mode.locals.contains ("f", VersionControl.fetchTransientName) &&
            VersionControl.mode.locals.contains ("F", VersionControl.pullTransientName) &&
            VersionControl.mode.locals.contains ("P", VersionControl.pushTransientName) }]

end VersionControlTest
