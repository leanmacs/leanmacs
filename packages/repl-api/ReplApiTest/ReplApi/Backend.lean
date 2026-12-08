import Editor.Extension
import Editor.Package
import Editor.Setup
import Editor.Test.Hosted
import ReplApi.Backend
import ReplApiTest.Check
import ReplApiTest.Fake.Service

/-!
# Model tests: `ReplApi/Backend.lean`

`backendChecks`: the backend point, a choice by name, registered from a
test package's `setup` as a host installs packages (`hostedRegistry`) and
read as the loop runs a command (`hostedAsked`): the registry lists both
of `twoBackends`' backends with their names, languages, contexts and
minor modes, in order; `named` finds each by its name; config's backend of
a package's name is listed once, in the package's place, with config's
value; nothing is listed with no package; the pure `list` and
`choose` agree on arrays built by hand; a backend's `urlCommand` is
kept by the registry and the choice; a registration serves no source
buffer by default (`serves`), and the place it names is kept; and the
config directory comes first in the order the REPL tries places
(`Place.precedence`); and a marked place's paths (`Place.markerPaths`) are
each marker in order from the start up to `/`, nearest first, a trailing
separator dropped, `/` with one a marker and a start that is not absolute
with none. The backends are the fake's
(`Fake.backend`), as the REPL's own tests register them. The test driver's
root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open Editor
open Editor.Test
open ReplApi

/-- A fake backend of Lean, started in the editor, with no minor mode. -/
def fakeLean : Registration :=
  { name := "fake-lean", language := "lean", startsIn := .editor }

/-- A fake backend of an agent, started in a workspace, whose buffers get the
minor mode `fake-agent-keys`, completing after `/`. -/
def fakeAgent : Registration :=
  { name := "fake-agent", language := "markdown", startsIn := .workspace
    minorMode := some "fake-agent-keys", completionTriggers := #['/'] }

/-- A test package that registers the two fake backends from its `setup`, in
that order. -/
def twoBackends : Package :=
  { name := "repl-fakes"
    setup := do
      Extension.add (Fake.backend fakeLean)
      Extension.add (Fake.backend fakeAgent) }

/-- Config's backend of the name `fake-lean`, of the language `lean4`. -/
def configLean : Registration :=
  { fakeLean with language := "lean4" }

/-- The registrations a command reading the registered backends answers,
over `registry`. -/
def listedIn (registry : Config.Registry) : Option (Array Registration) :=
  hostedAsked registry ((·.map (·.toRegistration)) <$> Backend.registered)

/-- The registration of the backend a command choosing `name` answers, over
`registry`. -/
def chosenIn (registry : Config.Registry) (name : String) : Option (Option Registration) :=
  hostedAsked registry ((·.map (·.toRegistration)) <$> Backend.named name)

/-- The checks of the backend point. -/
def backendChecks : List Check :=
  [{  name :=
        "a package that registers two backends from its setup has both listed, in order, with their names, languages, contexts and minor modes"
      run := do
        let listed := listedIn (hostedRegistry #[twoBackends])
        saw (listed == some #[fakeLean, fakeAgent]) (repr listed).pretty },
    { name := "a backend is chosen by its name, and a name nobody registered chooses none"
      run := do
        let registry := hostedRegistry #[twoBackends]
        let agent := chosenIn registry "fake-agent"
        let nobody := chosenIn registry "fake-python"
        saw (agent == some (some fakeAgent) && nobody == some none)
            s!"{(repr agent).pretty}, {(repr nobody).pretty}" },
    { name :=
        "config's backend of a package's name is listed once, in the package's place, with config's value, and is the one chosen by that name"
      run := do
        let registry := hostedRegistry #[twoBackends] (Extension.add (Fake.backend configLean))
        let listed := listedIn registry
        let chosen := chosenIn registry "fake-lean"
        saw (listed == some #[configLean, fakeAgent] && chosen == some (some configLean))
            s!"{(repr listed).pretty}, {(repr chosen).pretty}" },
    { name := "with no package, no backend is listed"
      run := do
        let listed := listedIn (hostedRegistry #[])
        saw (listed == some #[]) (repr listed).pretty },
    { name :=
        "the pure listing keeps each name once, at its first place, with its latest value, and the pure choice is the latest of a name"
      run := do
        let fakePython : Registration :=
          { name := "fake-python", language := "python", startsIn := .directory }
        let values :=
          #[fakeLean, fakeAgent, configLean, fakePython, { fakeAgent with minorMode := none }].map
            Fake.backend
        let listed := (Backend.list values).map (·.toRegistration)
        let chosen := (Backend.choose values "fake-agent").map (·.toRegistration)
        let unknown := (Backend.choose values "fake-ruby").map (·.toRegistration)
        saw
            (listed == #[configLean, { fakeAgent with minorMode := none }, fakePython] &&
              chosen == some { fakeAgent with minorMode := none } &&
              unknown == none)
            s!"{(repr listed).pretty}, {(repr chosen).pretty}" },
    { name :=
        "a backend that names the command its URLs run keeps it through the registry and the choice, and one that names none keeps none"
      run := do
        let guarded : Registration :=
          { fakeAgent with
            name := "fake-guarded", urlCommand := some "fake-open-url" }
        let registry := hostedRegistry #[twoBackends] (Extension.add (Fake.backend guarded))
        let chosen := chosenIn registry "fake-guarded"
        let plain := chosenIn registry "fake-agent"
        saw
            ((chosen.bind id).bind (·.urlCommand) == some "fake-open-url" &&
              plain == some (some fakeAgent) &&
              fakeAgent.urlCommand == none)
            s!"{(repr chosen).pretty}, {(repr plain).pretty}" },
    { name :=
        "a registration serves no source buffer by default, and one that names the buffers it serves keeps them through the registry and the choice"
      run := do
        let serving : Registration :=
          { fakeLean with
            name := "fake-serving", serves := some (.marked #["lakefile.lean"]) }
        let registry := hostedRegistry #[twoBackends] (Extension.add (Fake.backend serving))
        let listed := listedIn registry
        let chosen := chosenIn registry "fake-serving"
        saw
            (fakeLean.serves == none && fakeAgent.serves == none &&
              listed == some #[fakeLean, fakeAgent, serving] &&
              chosen == some (some serving))
            s!"{(repr listed).pretty}, {(repr chosen).pretty}" },
    { name :=
        "the config directory comes before any marker in the order the REPL tries the places a backend serves"
      run := do
        let markers := #[#[], #["lakefile.lean"], #["lakefile.lean", "lakefile.toml"]]
        saw
            (markers.all fun held =>
              Place.precedence .configDirectory < Place.precedence (.marked held))
            (repr (markers.map fun held => Place.precedence (.marked held))).pretty },
    { name :=
        "the paths a marker may be at are, for the start and each directory above it up to /, nearest first, each marker in order"
      run := do
        let found := Place.markerPaths "/work/p/src" #["lakefile.lean", "lakefile.toml"]
        saw
            (found ==
              #["/work/p/src/lakefile.lean", "/work/p/src/lakefile.toml", "/work/p/lakefile.lean",
                "/work/p/lakefile.toml", "/work/lakefile.lean", "/work/lakefile.toml",
                "/lakefile.lean", "/lakefile.toml"])
            s!"{found}" },
    { name :=
        "a start with a trailing separator has the marker paths of one without, / has one a marker, and a start that is not absolute has none"
      run := do
        let markers := #["a", "b"]
        let trailing := Place.markerPaths "/work/p/" markers
        let root := Place.markerPaths "/" markers
        let relative := Place.markerPaths "work/p" markers
        saw
            (trailing == Place.markerPaths "/work/p" markers && root == #["/a", "/b"] &&
              relative.isEmpty)
            s!"{trailing} {root} {relative}" }]

end ReplApiTest
