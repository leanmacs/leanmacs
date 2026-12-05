import Editor.InputScheme
import Editor.Role

/-!
# The contract of an input scheme

What every input scheme (`Editor/InputScheme.lean`) does, whatever its
grammar, as one list of properties (`properties`). It is published for every
scheme to run: the test scheme (`Editor/InputScheme/Test.lean`) is held to
it by `model-test`, and a scheme that ships runs the same list in its own
tests. This module imports only the scheme interface, so the contract never
depends on a scheme.

## How a scheme is run

A scheme's author supplies a `Subject`: the scheme, keymaps for it, a view,
some inputs the author says are complete (`sequences`), each a key sequence
whose last key yields an invocation, one key that goes on with none of
them (`unbound`), and one key that prints and that nothing binds
(`printable`). A property is a pure function of the subject: it steps
the scheme from its initial state and looks at what each key yields and at
the pending keys the scheme reports. Nothing here knows what a binding is.

## The properties

- `hasPrefixes`: some sequence has two keys or more. The properties below
  are about strict prefixes, so without one they would hold with nothing to
  show.
- `strictPrefixEmitsNothing`: no key of a strict prefix of a sequence
  yields an invocation.
- `strictPrefixIsPending`: after a strict prefix, the scheme reports that
  prefix's chords as pending.
- `completeEmits`: the last key of a sequence yields an invocation, and
  nothing is then pending.
- `unboundResets`: after a strict prefix, the unbound key yields nothing
  and leaves nothing pending, and the sequence typed next yields what it
  yields from the initial state.
- `namedCommandRuns`: the unbound key, bound to `scheme.command` of a name
  in a keymap put before the subject's, yields an invocation of the command
  of that name when typed from the initial state, and leaves nothing
  pending. It is what lets a registry bind a key sequence to a command name
  under a scheme whose binding type it does not know.
- `everyRoleHasKey`: every registered role (`Role.registered`) has a key
  sequence, not empty, in the scheme's role table.
- `leaderAndRolesApart`: the leader and the localleader in force by default
  (`InputScheme.leaders`) are not empty, no two roles are on one key
  sequence, and no role's keys begin with the leader or the localleader or
  are a prefix of either. A role key that collided with a suffix under
  either would make one of them unreachable, and no check of one mode can
  see it.
- `modeCommandRuns`: as `namedCommandRuns`, for `scheme.modeCommand`, what
  a key a mode binds (a suffix, a hand-tuned key) is bound to.
- `roleCommandRuns`: as `namedCommandRuns`, for `scheme.roleCommand`, what
  a key a mode fills a role on is bound to.
- `unaskedAnswerYieldsNothing`: an answer to a scheme that asks nothing
  (`InputScheme.answered`), from its initial state and after each strict
  prefix of a complete input, yields nothing and leaves what is pending as
  it was.
- `minibufferTakesText`: once the scheme is told that the view is the
  minibuffer's (`InputScheme.openMinibuffer`), a key that prints and that
  nothing binds (`printable`), typed for that view, yields an invocation
  and leaves nothing pending. So a prompt can be typed into under any
  scheme. The contract says nothing of which invocation: the name of a
  self-insert is the scheme's own.
- `quietKeyKeepsReport`: a key that yields nothing leaves the scheme's
  report of its view (`InputScheme.report`) as it was before the input:
  after each strict prefix of a sequence, and after the unbound key that
  resets it. Whoever runs the scheme reads the report after every key, to
  decide whether a buffer's undo group stays open, so a key that ran no
  command must not begin or end an insert session, nor change what the
  scene shows of the view.
- `invokedKeepsUnknown`: a menu item's invocation of a command name no
  scheme knows (`InputScheme.invoked`), from the initial state, comes back
  as it was, and the scheme's report of the view is as it was. A scheme may
  run a name it knows as something else, as a key bound to it would, but a
  name it does not know is the registry's, and runs as named.
- `continuationsWalk`: what the scheme says can follow a pending prefix
  (`InputScheme.continuations`) agrees with its walk. From the initial
  state it lists nothing. After each strict prefix of a sequence, every key
  it lists as leading to a prefix, typed next, yields nothing and leaves
  that prefix's chords and the key pending. A scheme that lists nothing
  keeps it.
- `keyBindingsWalk`: each key binding the scheme lists for the view from
  its initial state (`InputScheme.keyBindings`), typed from that state,
  yields nothing before its last key and an invocation at its last. So
  what the binding search offers is a sequence the walk completes. A
  scheme that lists nothing keeps it.

- `cursorFacesReported`: every report of the scheme over the contract's
  runs (from its initial state, once the view is the minibuffer's, after a
  menu item's invocation, after each complete input, after each strict
  prefix of one and after the unbound key that resets it) draws the view's
  cursor in the face `cursor` or in a face the scheme lists
  (`InputScheme.cursorFaces`). So what the scheme says of its cursor faces
  cannot drift from what it reports, and the completeness check of a theme
  can read the list in place of the scheme's states.

The contract compares no states: a scheme's state may hold what a reset
must keep, such as its last edit, and the record carries no equality on it.
A reset is seen in the pending keys and in what the scheme does next.

## Where an addition goes

Something every scheme must do is a property here, added to `properties`,
with a scheme in `ModelTest.schemeContractChecks` that breaks it and is
reported. Something one scheme does is that scheme's own test.
-/

namespace Editor.SchemeContract

/-- A scheme, and what its author gives the contract to run it on. -/
structure Subject where
  /-- The scheme. -/
  scheme : InputScheme
  /-- The active keymaps of each view, in precedence order. -/
  maps : ViewId → List (Keymap scheme.Binding)
  /-- The view the keys are for. -/
  view : ViewId
  /-- Inputs the author says are complete: the last key of each yields an
  invocation, typed from the initial state. One of them has two keys or
  more. -/
  sequences : List (List Key)
  /-- A key that goes on with no strict prefix of a sequence. -/
  unbound : Key
  /-- A key that prints (`Key.printed?`) and that no keymap of the subject,
  and none of the scheme's own, binds where the scheme puts the
  minibuffer's view. -/
  printable : Key

/-- One property of an input scheme. -/
structure Property where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- Whether it holds of a subject. -/
  holds : Subject → Bool

/-- The subject's scheme stepped from `state` through `keys`: the state it
is left in, and what each key yielded. -/
def Subject.feedFrom (subject : Subject) (state : subject.scheme.State) (keys : List Key) :
    subject.scheme.State × List (Option Invocation) :=
  subject.scheme.feed subject.maps subject.view state keys

/-- The subject's scheme stepped from its initial state through `keys`. -/
def Subject.feed (subject : Subject) (keys : List Key) :
    subject.scheme.State × List (Option Invocation) :=
  subject.feedFrom subject.scheme.init keys

/-- The strict prefixes of `keys` that are not empty, shortest first. -/
def strictPrefixes (keys : List Key) : List (List Key) :=
  ((List.range keys.length).drop 1).map keys.take

/-- Whether `holds` of every strict prefix of every sequence of the subject,
given the sequence and the prefix. -/
def Subject.allPrefixes (subject : Subject) (holds : List Key → List Key → Bool) : Bool :=
  subject.sequences.all fun sequence => (strictPrefixes sequence).all (holds sequence)

/-- Some sequence has two keys or more, so the properties about strict
prefixes have a prefix to hold of. -/
def hasPrefixes : Property :=
  { name := "the subject has a sequence of two keys or more, so that it has a strict prefix"
    holds := fun subject => subject.sequences.any (·.length ≥ 2) }

/-- No key of a strict prefix of a sequence yields an invocation. -/
def strictPrefixEmitsNothing : Property :=
  { name := "a strict prefix of a complete input yields no invocation"
    holds := fun subject =>
      subject.allPrefixes fun _ typed => (subject.feed typed).2.all (·.isNone) }

/-- After a strict prefix, the scheme reports that prefix's chords as
pending. -/
def strictPrefixIsPending : Property :=
  { name := "after a strict prefix of a complete input, the scheme reports its keys as pending"
    holds := fun subject =>
      subject.allPrefixes fun _ typed =>
        subject.scheme.pending (subject.feed typed).1 == typed.map Key.chord }

/-- The last key of a sequence yields an invocation, and nothing is then
pending. -/
def completeEmits : Property :=
  { name :=
      "the last key of a complete input yields an invocation, and the scheme then reports no pending keys"
    holds := fun subject =>
      subject.sequences.all fun sequence =>
        let (state, yields) := subject.feed sequence
        (yields.getLast?.join).isSome && (subject.scheme.pending state).isEmpty }

/-- After a strict prefix, the unbound key yields nothing and leaves nothing
pending, and the sequence typed next yields what it yields from the initial
state. -/
def unboundResets : Property :=
  { name :=
      "an unbound key after a strict prefix yields no invocation and leaves no pending keys, and the input typed next yields what it yields from the initial state"
    holds := fun subject =>
      subject.allPrefixes fun sequence typed =>
        let (state, yields) := subject.feed (typed ++ [subject.unbound])
        yields.getLast? == some none && (subject.scheme.pending state).isEmpty &&
          (subject.feedFrom state sequence).2 == (subject.feed sequence).2 }

/-- The command name `namedCommandRuns` binds a key to. No scheme knows
it. -/
def namedCommand : String :=
  "contract-named-command"

/-- With the unbound key bound to `scheme.command` of a name in a keymap put
before the subject's, that key, typed from the initial state, yields an
invocation of the command of that name and leaves nothing pending. -/
def namedCommandRuns : Property :=
  { name :=
      "a key bound to what the scheme says runs a named command yields an invocation of the command of that name, and the scheme then reports no pending keys"
    holds := fun subject =>
      let bound : Keymap subject.scheme.Binding :=
        Keymap.ofList [([subject.unbound], subject.scheme.command namedCommand)]
      let (state, yielded) :=
        subject.scheme.step (fun view => bound :: subject.maps view) subject.view
          subject.scheme.init subject.unbound
      yielded.map (·.command) == some namedCommand && (subject.scheme.pending state).isEmpty }

/-- Every registered role has a key in the scheme's role table: a row, on a
sequence that is not empty. -/
def everyRoleHasKey : Property :=
  { name := "every registered role has a key in the scheme's role table"
    holds := fun subject =>
      Role.registered.all fun role =>
        match subject.scheme.roleKey role with
        | some keys => !keys.isEmpty
        | none => false }

/-- The leader and the localleader in force by default are not empty, no
two rows of the role table are on one key sequence, and no role's keys
begin with the leader or the localleader or are a prefix of either. A role
key that collided with a suffix under either would make one of them
unreachable. -/
def leaderAndRolesApart : Property :=
  { name :=
      "the scheme has a leader and a localleader, no two roles are on one key sequence, and no role's keys begin with the leader or the localleader or begin either"
    holds := fun subject =>
      let leaders := subject.scheme.leaders
      let prefixes := [leaders.leader.map Key.chord, leaders.localLeader.map Key.chord]
      let sequences :=
        (subject.scheme.roles.map fun (_, keys) => keys.map Key.chord).filter (!·.isEmpty)
      prefixes.all (!·.isEmpty) && sequences.eraseDups.length == sequences.length &&
        sequences.all fun keys =>
          prefixes.all fun leader => !leader.isPrefixOf keys && !keys.isPrefixOf leader }

/-- With the unbound key bound to `scheme.modeCommand` of a name in a keymap
put before the subject's, that key, typed from the initial state, yields an
invocation of the command of that name and leaves nothing pending. -/
def modeCommandRuns : Property :=
  { name :=
      "a key bound to what the scheme says a mode's key is bound to yields an invocation of the command of that name, and the scheme then reports no pending keys"
    holds := fun subject =>
      let bound : Keymap subject.scheme.Binding :=
        Keymap.ofList [([subject.unbound], subject.scheme.modeCommand namedCommand)]
      let (state, yielded) :=
        subject.scheme.step (fun view => bound :: subject.maps view) subject.view
          subject.scheme.init subject.unbound
      yielded.map (·.command) == some namedCommand && (subject.scheme.pending state).isEmpty }

/-- With the unbound key bound to `scheme.roleCommand` of a name in a keymap
put before the subject's, that key, typed from the initial state, yields an
invocation of the command of that name and leaves nothing pending. -/
def roleCommandRuns : Property :=
  { name :=
      "a key bound to what the scheme says a role's key is bound to yields an invocation of the command of that name, and the scheme then reports no pending keys"
    holds := fun subject =>
      let bound : Keymap subject.scheme.Binding :=
        Keymap.ofList [([subject.unbound], subject.scheme.roleCommand namedCommand)]
      let (state, yielded) :=
        subject.scheme.step (fun view => bound :: subject.maps view) subject.view
          subject.scheme.init subject.unbound
      yielded.map (·.command) == some namedCommand && (subject.scheme.pending state).isEmpty }

/-- Once the scheme is told that the subject's view is the minibuffer's
(`InputScheme.openMinibuffer`, from the initial state), the key that
prints, typed for that view, yields an invocation and leaves nothing
pending. Which invocation is the scheme's own: the name of a self-insert is
not the contract's. -/
def minibufferTakesText : Property :=
  { name :=
      "once the scheme is told a view is the minibuffer's, a key that prints and that nothing binds, typed for that view, yields an invocation, and the scheme then reports no pending keys"
    holds := fun subject =>
      let told := subject.scheme.openMinibuffer subject.view subject.scheme.init
      let (state, yielded) := subject.scheme.step subject.maps subject.view told subject.printable
      yielded.isSome && (subject.scheme.pending state).isEmpty }

/-- A key that yields nothing leaves the scheme's report of the subject's
view (`InputScheme.report`) as it was before the input: after each strict
prefix of a sequence, and after the unbound key that resets it. -/
def quietKeyKeepsReport : Property :=
  { name :=
      "a key that yields nothing leaves the scheme's report of its view as it was: after a strict prefix of a complete input, and after the unbound key that resets it"
    holds := fun subject =>
      let before := subject.scheme.report subject.scheme.init subject.view
      subject.allPrefixes fun _ typed =>
        subject.scheme.report (subject.feed typed).1 subject.view == before &&
          subject.scheme.report (subject.feed (typed ++ [subject.unbound])).1 subject.view ==
            before }

/-- An answer to a scheme that asks nothing yields nothing and leaves what is
pending as it was (`InputScheme.answered`): from the scheme's initial state
and after each strict prefix of a complete input, none of which asks. -/
def unaskedAnswerYieldsNothing : Property :=
  { name :=
      "an answer to a scheme that is asking nothing yields nothing and leaves what is pending as it was"
    holds := fun subject =>
      subject.allPrefixes fun _ typed =>
        let state := (subject.feed typed).1
        let (answered, yielded) := subject.scheme.answered subject.view "x" state
        yielded.isNone && subject.scheme.pending answered == subject.scheme.pending state }

/-- A menu item's invocation of `namedCommand`, a name no scheme knows, from
the initial state (`InputScheme.invoked`), comes back as it was, and the
scheme's report of the subject's view is as it was. -/
def invokedKeepsUnknown : Property :=
  { name :=
      "a menu item's invocation of a command name the scheme does not know comes back as it was, and the scheme's report of its view is as it was"
    holds := fun subject =>
      let invocation : Invocation := { command := namedCommand }
      let (state, invoked) := subject.scheme.invoked subject.view subject.scheme.init invocation
      invoked == invocation &&
        subject.scheme.report state subject.view ==
          subject.scheme.report subject.scheme.init subject.view }

/-- What the scheme says can follow a pending prefix agrees with its walk:
from the initial state it lists nothing, and after each strict prefix of a
sequence every key it lists as leading to a prefix, typed next, yields
nothing and leaves that prefix's chords and the key pending. -/
def continuationsWalk : Property :=
  { name :=
      "the scheme lists nothing that can follow at rest, and each key it lists as leading to a prefix after a strict prefix of a complete input, typed next, yields no invocation and leaves the keys so far pending"
    holds := fun subject =>
      let listed (state : subject.scheme.State) :=
        subject.scheme.continuations subject.maps (fun _ => none) subject.view state
      (listed subject.scheme.init).isEmpty &&
        subject.allPrefixes fun _ typed =>
          let state := (subject.feed typed).1
          (listed state).all fun c =>
            match c.next with
            | .prefix .. =>
              let (next, yields) := subject.feedFrom state [c.key]
              yields == [none] &&
                subject.scheme.pending next == typed.map Key.chord ++ [c.key.chord]
            | .bound .. => true }

/-- Each key binding the scheme lists for the subject's view from its
initial state, typed from that state, yields nothing before its last key and
an invocation at its last. -/
def keyBindingsWalk : Property :=
  { name :=
      "each key binding the scheme lists from rest, typed from rest, yields no invocation before its last key and one at its last"
    holds := fun subject =>
      (subject.scheme.keyBindings subject.maps subject.view subject.scheme.init).all fun entry =>
        let yields := (subject.feed entry.keys).2
        !yields.isEmpty && yields.dropLast.all (·.isNone) && (yields.getLast?.join).isSome }

/-- Every report of the scheme over the contract's runs draws the subject's
view's cursor in the face `cursor` or in a face the scheme lists
(`InputScheme.cursorFaces`): from the initial state, once the view is the
minibuffer's, after a menu item's invocation of `namedCommand`, after each
sequence, after each strict prefix of one, and after the unbound key that
resets it. -/
def cursorFacesReported : Property :=
  { name :=
      "every report of the scheme draws its view's cursor in the face cursor or in a face the scheme lists as one it draws a cursor in"
    holds := fun subject =>
      let listed (state : subject.scheme.State) : Bool :=
        let face := (subject.scheme.report state subject.view).cursor.face
        face == ⟨"cursor"⟩ || subject.scheme.cursorFaces.contains face
      listed subject.scheme.init &&
        listed (subject.scheme.openMinibuffer subject.view subject.scheme.init) &&
        listed
          (subject.scheme.invoked subject.view subject.scheme.init { command := namedCommand }).1 &&
        subject.sequences.all (fun sequence => listed (subject.feed sequence).1) &&
        subject.allPrefixes fun _ typed =>
          listed (subject.feed typed).1 && listed (subject.feed (typed ++ [subject.unbound])).1 }

/-- Every property of the contract. -/
def properties : List Property :=
  [hasPrefixes, strictPrefixEmitsNothing, strictPrefixIsPending, completeEmits, unboundResets,
    namedCommandRuns, everyRoleHasKey, leaderAndRolesApart, modeCommandRuns, roleCommandRuns,
    minibufferTakesText, quietKeyKeepsReport, unaskedAnswerYieldsNothing, invokedKeepsUnknown,
    continuationsWalk, keyBindingsWalk, cursorFacesReported]

/-- The names of the properties that do not hold of `subject`; none when the
scheme keeps the contract. -/
def failures (subject : Subject) : List String :=
  (properties.filter (!·.holds subject)).map (·.name)

/-- Whether exactly the properties `expected` of the contract do not hold of
`subject`: what a scheme's tests ask of a variant of it written to break
one property, so that the property is seen to report it and no other
does. -/
def failsOnly (subject : Subject) (expected : List Property) : Bool :=
  failures subject == expected.map (·.name) &&
    properties.all fun property => property.holds subject != expected.any (·.name == property.name)

end Editor.SchemeContract
