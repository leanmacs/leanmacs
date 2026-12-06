import BuffersApi
import Editor.Config.Packages
import Editor.Role
import Editor.Test.Keys
import EvilApi
import Repl.Compiled
import Repl.History
import ReplTest.Check
import ReplTest.Support.Vim

/-!
# Model tests: `Repl.lean` and `Repl/Compiled.lean`

`modeChecks`: the mode `repl` and what the package registers, pure. The
mode fills `activate` alone, neither item role, so the Vim scheme's `j` and
`k` stay its line motions; its localleader suffixes are `s c r l P N t T i`,
each described; its one tuning is for the Vim scheme, `C-n` and `C-p` to
the turn keys. Under `vimNamed` (`ReplTest/Support/Vim.lean`) `C-n` and
`C-p` yield the turn commands with nothing pending, `j` and `k` reach the
stand-in line motions, and each suffix after the localleader yields its
command; under the plain test scheme `C-n` and `C-p` yield no REPL command.
The package registers the history's codec, keeping a history's tree whole,
and neither the records' nor the walk's; its two jobs; its five ex names;
and the closing hook. The test driver's root, `ReplTest/Model.lean`, runs
them.
-/

namespace ReplTest

open Editor
open Editor.Test

/-- The localleader suffixes of the mode, each with its command. -/
def suffixes : List (String × String) :=
  [("s", Repl.sendName), ("c", Repl.interruptName), ("r", Repl.restartName), ("l", Repl.clearName),
    ("P", Repl.previousInputName), ("N", Repl.nextInputName), ("t", Repl.nextTurnName),
    ("T", Repl.previousTurnName), ("i", Repl.gotoInputName)]

/-- The checks of the mode and the package's registrations. -/
def modeChecks : List Check :=
  [{  name :=
        "the REPL mode fills activate alone, neither next-item nor previous-item, so Vim's j and k stay its line motions"
      run := do
        saw
            (Repl.mode.roles == [(Role.activate, Repl.activateName)] &&
              Repl.mode.roleDescs.map (·.1) == [Role.activate])
            s!"{Repl.mode.roles.map (·.2)}" },
    { name := "its localleader suffixes are s c r l P N t T i, each with a description"
      run := do
        saw
            (Repl.mode.locals == suffixes && Repl.mode.localDescs.map (·.1) == suffixes.map (·.1) &&
              Repl.mode.localDescs.all (!·.2.isEmpty))
            s!"{Repl.mode.locals}" },
    { name :=
        "its one tuning is for the Vim scheme: C-n to repl-next-turn and C-p to repl-previous-turn"
      run := do
        saw
            (Repl.mode.tuned ==
              [{  scheme := EvilApi.schemeName
                  keys := [("C-n", Repl.nextTurnName), ("C-p", Repl.previousTurnName)] }])
            s!"{repr Repl.mode.tuned}" },
    { name :=
        "under the Vim scheme's name, C-n and C-p in a REPL buffer yield repl-next-turn and repl-previous-turn and leave nothing pending"
      run := do
        match replDriver vimNamed with
        | none =>
          saw false "no driver"
        | some driver =>
          let next := yieldedIn driver "C-n"
          let previous := yieldedIn driver "C-p"
          saw
              (next == ([some (invoke Repl.nextTurnName)], []) &&
                previous == ([some (invoke Repl.previousTurnName)], []))
              s!"{repr next} {repr previous}" },
    { name :=
        "under the Vim scheme's name, j and k in a REPL buffer reach Vim's own line motions (a stand-in), so no REPL keymap takes them"
      run := do
        match replDriver vimNamed with
        | none =>
          saw false "no driver"
        | some driver =>
          let down := yieldedIn driver "j"
          let up := yieldedIn driver "k"
          saw (down == ([some (invoke "row-down")], []) && up == ([some (invoke "row-up")], []))
              s!"{repr down} {repr up}" },
    { name :=
        "under the Vim scheme's name, each localleader suffix in a REPL buffer yields its command and leaves nothing pending"
      run := do
        match replDriver vimNamed with
        | none =>
          saw false "no driver"
        | some driver =>
          let yielded :=
            suffixes.map fun (suffix, command) =>
              (command, yieldedIn.yieldedOf driver (vimNamed.leaders.localLeader ++ keys suffix))
          saw
              (yielded.all fun (command, yields, pending) =>
                yields.getLast? == some (some (invoke command)) && yields.dropLast.all (·.isNone) &&
                  pending.isEmpty)
              s!"{repr yielded}" },
    { name :=
        "under the plain test scheme, C-n and C-p in a REPL buffer yield no REPL command, so the Vim tuning does not leak"
      run := do
        match replDriver TestScheme.scheme with
        | none =>
          saw false "no driver"
        | some driver =>
          let yields := (yieldedIn driver "C-n").1 ++ (yieldedIn driver "C-p").1
          saw
              (yields.all fun yield =>
                !(yield.any fun invocation => invocation.command.startsWith "repl-"))
              s!"{repr yields}" },
    { name :=
        "the package registers the history's codec, which keeps a history's tree whole, and neither the records' nor the walk's"
      run := do
        let codecs := Repl.package.registered.codecs
        let history := codecs.find? (·.name == Repl.History.historyStore.name)
        let tree := Repl.History.historyStore.encode (Repl.History.recorded #[] "fake-lean" "1 + 1")
        saw
            (history.any (fun codec => codec.keep tree == some tree) &&
              !codecs.any (·.name == Repl.store.name) &&
              !codecs.any (·.name == Repl.History.walkStore.name))
            s!"{codecs.map (·.name)}" },
    { name := "the package registers the jobs repl-session and repl-order"
      run := do
        let jobs := Repl.package.registered.jobs.map (·.name)
        saw (jobs == #[Repl.sessionJob, Repl.orderJob]) s!"{jobs}" },
    { name :=
        "the package's ex names are repl, repl-send, repl-interrupt, repl-restart and repl-clear"
      run := do
        let names := Repl.package.registered.ex.map (·.name)
        saw (names == #["repl", "repl-send", "repl-interrupt", "repl-restart", "repl-clear"])
            s!"{names}" },
    { name := "the package registers its closing hook at BuffersApi.Closing"
      run := do
        let hooks :=
          Repl.package.registered.extensions.filterMap fun (key, value) =>
            if key == TypeName.typeName BuffersApi.Closing then value.get? BuffersApi.Closing
            else none
        saw (hooks.map (·.name) == #["repl"]) s!"{hooks.size}" }]

end ReplTest
