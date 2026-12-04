import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.Key.Notation
import Editor.Setup

/-!
# The interface package `transient-api`

The interface package of transients (`docs/design/extension-points.md`,
"Three layers"; `docs/design/keymaps-and-modes.md`, "Transients (built)"):
the contract between the default package `transient-menu`, which implements
it, and every package that defines a transient, `version-control`'s
`vc-dispatch` the first. A transient is magit's: a prefix key opens a menu
whose infixes, switches (`--amend`), options (`--author=`) and choices
(one of a list of values), are set before a suffix runs a command with
them.

## Its role among the three layers

- **This package** declares the data a transient is (`Transient`, its
  `Group`s, `Infix`es and `Suffix`es, all plain strings, the
  `Condition`s its rows apply under, and its tree
  codec, `Transient.encode`), the extension point that data is registered
  at, the point of the part computed when it opens (`Provider`, what it
  computes a `Provided`), the arguments codec (`Chosen`), the names it
  reaches (`openName`, `recomputeName`), the keys every transient reserves
  (`quitKeys`, `saveKeys`, `helpKeys`), the rule every implementation
  computes a transient by (`Transient.computeIn`, `Transient.refreshIn`,
  `Chosen.keptFor`), and `define`, the setup operation a defining package
  runs. It registers nothing itself. Its test library publishes a fake
  (`TransientApiTest.fake`) and the contract every implementation runs
  (`TransientApiTest.contractChecks`).
- **The implementation**, `transient-menu`, registers `transient-open` and
  `transient-recompute`: it draws the menu in a float, takes its keys,
  keeps the values chosen, redraws when a provider's read lands and runs
  the suffixes.
- **The core** adds one mechanism no package can build, the key capture
  (`Editor/KeyCapture.lean`): while the menu's view is focused, every key is
  looked up in the menu's keymap alone.

## The points are choices by name

`Transient` is a choice (`Extension.named`): the latest value of a name is
the transient, so a value config registers under a package's transient's
name replaces the package's. `Transient.choose` is that choice, pure.

`Provider` is a choice by name too, and a transient names the provider that
computes it (`Transient.provider`), none by default. So a config that
registers its own transient under a package's name replaces the provider
with it: config's transient names none, and the package's provider no
longer applies, whether config used `define` or `Extension.add`. A config
that wants the package's provider names it (`provider := some "<name>"`).

## `define`

`define t` is a setup operation the defining package runs, as `compile-api`'s
`compileContribution` is: it refuses a malformed transient
(`Transient.problem?`), registers `t` at the point, and registers a command
under `t.name` that runs `transient-open` by name with `t.name` as its one
argument. So the prefix key is an ordinary binding, or a mode's suffix, to
the command of the transient's name. With no implementation registered, the
command says so. `define t (provider := some p)` also registers `p` under
`t.name` at the point `Provider`, and registers `t` naming it.

## The computed part

A transient is plain data, so config can replace it and an implementation
can keep and compare it. What depends on the editor's state when it opens
(a row's description, a group's title, the values it opens with) is
computed by its provider, not held as a function in the transient: a
function could not be compared or kept, and config could replace it only
as an opaque value.

- **At the opening**, the implementation computes the transient in the
  window it was opened from (`Transient.computeIn`): the provider's
  `compute` reads the state as it is and does not wait. What it computes
  (`Provided`) is a whole transient, its name and provider forced back to
  the declaration's, and the values to open with when the implementation
  remembers none (`Provided.initial`). A provider named but not registered,
  or a computed transient that is malformed, is said
  (`transient-open: <problem>`) and nothing opens. A transient that names
  no provider opens as declared.
- **A slow read** never holds the opening: the menu opens at once, its keys
  captured, and only then is the provider's `refresh` run
  (`Transient.refreshIn`), which starts any read as a job. A command may not
  wait in this editor, and keys typed before a waiting menu opened would
  reach the origin buffer. The read's continuation writes what it read and
  runs `recompute` with the transient's name.
- **A recompute** (`transient-recompute`, `recomputeName`) of the transient
  open computes it again in its origin and redraws it, keeping the values
  chosen that it still declares (`Chosen.keptFor`); the provider's initial
  values are not applied again. A read that lands while a prompt asked
  from the transient is open recomputes it at the latest once the prompt
  closes, answered or cancelled. Of a transient that is not open it does
  nothing and says nothing: a read that lands after the menu closed is
  ordinary.
- **Words for a value.** A provider can attach words to a value it
  computes: the infix it returns carries a `Label` for that value
  (`Infix.labels`), and `Provided.initial` sets the value. An option's row
  shows the words of the value chosen (`Infix.label?`, the first label of
  that value) in place of `--option=<value>`, and an unset option's row its
  `placeholder`, if any. The words are found by the value, so what is shown
  always matches what is handed on: a value typed over them that no label
  names shows as `--option=<value>`. A switch's labels and placeholder are
  not shown.

## Choices and candidates

- **A choice** (`Infix.Kind.choice`) is one value from a list: its
  `candidates`, in order. It is handed on as an option is,
  `--choice=<value>` when set and nothing when unset, so `Chosen`'s codec
  and every suffix decode it with `optionValue?`. Option and choice are
  the `valued` kinds (`Infix.Kind.valued`), and `Chosen` and the
  implementations branch on that, not on each kind.
- **An option may name candidates too**: its prompt completes from them
  and still accepts any text.
- **Their words are the infix's labels.** A candidate is a value only; the
  words for `v` are `Infix.label? v`, so one mechanism covers the row, the
  completion list and a typed value. In completion the words go beside the
  candidate, as its annotation (`Infix.completionCandidates`), never in
  place of its text, since the text is what is matched and handed on.
- **How a choice is set** is its `pick`: `cycle` on its key, read with
  `complete`ion, or `auto`, which leaves it to the implementation's
  threshold (`Infix.cycles`, handed the implementation's limit).
- **Cycling** (`Chosen.cycle`) goes unset, `c₀`, …, `cₙ`, unset: after the
  last it wraps to unset, as magit's choices do and as the core's choice
  of a candidate treats "nothing chosen" as one stop of the round, and
  because a short choice is never read through a prompt, so unset is the
  only way to clear it. A value it no longer offers goes to `c₀`.
- **Completion** asks through the core's prompt with one given source of
  the candidates (`Infix.sources`, category `transient-value`), starting at
  the value. An answer a choice does not offer is refused
  (`Infix.accepts`): said by the implementation, and `Chosen.set` leaves
  the value as it was, so the pure layer never holds an off-list value. The
  empty answer unsets.
- **A choice with no candidates** is not malformed, since a provider may
  find none: its key says so and changes nothing. An infix that offers the
  empty value, or a value twice, is malformed (`Transient.problem?`).
- **A provider computes candidates** as it computes words: it returns the
  infix with `candidates` (and `labels`) filled, and may set the opening
  value in `Provided.initial`. A value chosen survives a recompute while
  the infix is still declared, even one the new list no longer offers.

## Conditional rows

- **A row applies only sometimes** when it declares a `condition`
  (`Infix.condition`, `Suffix.condition`; none by default, and a row with
  none always applies). A `Condition` names an infix by its key and tests
  it: `set` holds while a switch is on or an option or a choice has any
  value, `equals v` while an option or a choice is set to exactly `v`. The
  condition is data, not a function, so a transient can still be compared,
  kept and replaced by config. A condition on the editor's state is the
  provider's: it decides which rows exist.
- **Evaluated in one pass** (`Transient.applying`), over the infixes in
  declaration order. A chain counts a row that does not apply as unset:
  a condition on an infix that does not apply does not hold, whatever that
  infix's value, since what is not handed on must not switch other rows on
  either.
- **A condition names an earlier infix.** An infix's condition names an
  infix declared before it, across groups; a suffix's any infix. Every
  edge points backwards, so conditions chain but never form a cycle, and
  the pass needs no fuel. A controlling row comes before the rows it
  controls, as a launcher reads anyway. `Transient.problem?` refuses a
  condition on no infix, on its own row, on a later infix, on a switch
  having a value, or on the empty value, which means unset. `equals v` on
  a choice that does not offer `v` is no problem: a provider may not offer
  it this time.
- **Hidden or inactive** is the condition's `unmet`: a row whose condition
  does not hold is not drawn (`hide`, the default) or drawn inactive
  (`inactive`, magit's `:inapt-if`). `Transient.infixShown` and
  `Transient.suffixShown` say which, so every implementation that draws
  agrees.
- **The key of a row that does not apply** stays bound, and runs nothing:
  the menu stays open and nothing changes. The implementation says why, so
  a key the user can see on an inactive row is not called unbound.
- **A value is kept but not handed.** The value of a row that does not
  apply stays in `Chosen`, and its row shows it again once it applies, so
  cycling a controlling choice round loses nothing typed. A suffix is
  handed only the arguments of the rows that apply (`Chosen.handed`), so it
  never gets an argument for a setting the user cannot see. An answer to a
  prompt that lands after its row stopped applying (a recompute changing
  the conditions under the prompt) is still set: it was asked while the
  row applied, and is kept like any other value.

## The arguments protocol

A suffix's command is handed the arguments chosen of the infixes that apply
(`Chosen.handed`) as its call's arguments
(`Call.arguments`), each a string, in the order the infixes are declared:
`--switch` for a switch that is on, `--option=<value>` for an option that
is set, `--choice=<value>` for a choice that is set, nothing for one that
is off or unset. An option's words and
placeholder never reach `Chosen`: a labelled value is handed on as
`--option=<value>`, and its prompt starts at the value. Nothing is held in
global state. `Chosen` is the codec: a defining package's suffix decodes its call
with `Chosen.ofCall`, `Chosen.switchOn` and `Chosen.optionValue?`.

## The reserved keys

Every transient reserves four keys, so no infix or suffix may use one:

- `<Escape>` and `q` close a transient without running anything
  (`quitKeys`).
- `C-x C-s` (`saveKeys`, magit's) saves the values chosen; what saving
  keeps, and for how long, is the implementation's.
- `?` (`helpKeys`, magit's) shows the rows' long descriptions (`help`);
  how, and how it is hidden again, is the implementation's.

No infix or suffix may use a save or help key, a prefix of one (`C-x`), or
a key that begins with one (`C-x C-s a`, `? a`): an implementation's key
capture cannot hold both a key and a longer key it begins. A key whose
later stroke is one (`- ?`) is allowed. Keys are key strings (`Key.parse`):
magit's `-s` is the two strokes `- s`.

## Staying open and help

- **A stay-open suffix** (`Suffix.stayOpen`, off by default) runs its
  command as any suffix does, with the arguments chosen of the infixes
  that apply, in the window the transient was opened from, and leaves the
  transient open, its keys captured and its values kept. It suits a
  command a user repeats with the same values, or one whose effect the
  menu should show. What the menu redraws after it is the implementation's.
  A stay-open suffix whose command opens another transient leaves only
  that one open, as a closing suffix's does.
- **A long description** (`Infix.help`, `Suffix.help`, none by default) is
  the row's words beyond its `description`, shown only in the
  implementation's help mode (the help key).

## The contract

What consumers rely on, held by `TransientApiTest.contractChecks` over the
fake and over every implementation: `transient-open` and each defined
transient's command are registered, `transient-recompute` among them; once
a transient is open the focused window's keys are captured, and a key the transient does not define runs
nothing and keeps it open; a suffix runs its command with exactly the
arguments chosen, in the window the transient was opened from, and leaves
no capture with the focus back on that window; a switch toggled is handed
as its argument, an option answered as `--option=<value>`; a quit key runs
nothing, leaves no capture and gives the focus back, and the transient
opened again starts with the values it started with before that opening;
opening a name no
transient is registered under captures nothing and says so; a transient
with a provider opens with the rows and initial values its provider
computed from the origin window's state, one without opens as declared,
a provider's read that lands while it is open recomputes its rows and
keeps the values chosen, under a prompt asked from it at the latest once
the prompt is cancelled, and one that lands after it closed does nothing,
says nothing and leaves a transient opened since as it was; a recompute
that computes a malformed transient is said
(`transient-recompute: <problem>`) and keeps the transient open as it was,
and opening a transient whose provider nobody registered says so
(`transient-open: <problem>`) and captures nothing; an option whose value
its provider computed with words to show is handed to a suffix as
`--option=<value>`, not its words, its prompt starts at the value, and a
value typed over it is handed to a suffix as typed; a choice's key that
cycles sets its first candidate from unset, each next after, and unsets it
after the last, opening no prompt; a choice set is handed to a suffix as
`--choice=<value>`, in the order the infixes are declared; and a choice
whose candidates its provider computed offers exactly them when the
transient opens; the key of a row that does not apply runs nothing and
keeps the transient open, and works again once its condition holds; a
suffix run while a row that is set does not apply is handed to its command
without that row's argument, which is handed again once the row applies; a
stay-open suffix runs its command with the arguments chosen in the window
the transient was opened from and leaves the transient open, its keys
captured and its values kept, handed to the next suffix; and a suffix
whose command opens another transient, closing or stay-open, leaves only
that transient open with its own capture, its suffix running in the first
transient's origin, and quitting it gives the focus back to the first
transient's origin.
How the menu
is drawn, and what is remembered, is the implementation's, pinned by its
own tests.

## Where an addition goes

| Addition | Where |
|---|---|
| A new kind of infix | A variant of `Infix.Kind`, its case in `Chosen` (what it hands as an argument) and in every implementation's rendering |
| A field every transient declares | A field of `Transient` (or `Group`, `Infix`, `Suffix`) with a default, so no defining package changes |
| A behaviour consumers rely on | A sentence of the contract (`TransientApiTest/Contract.lean`) and of "The contract" above |
| A name another package reaches | A constant here, and in `names` |
| A part computed when it opens | A provider (`Provider`) the transient names; what it computes is a `Provided` |
| Words for a value, or for an unset option | A `Label` in the infix's `labels`, or its `placeholder`; drawn by each implementation |
| Values to pick from | `candidates` of a choice or option, and how a choice is picked, its `pick`; the threshold is each implementation's |
| Values kept across sessions | The implementation's store, with its codec; nothing here |
| A row that applies only sometimes | Its `condition`, on an earlier infix's value; a condition on the editor's state is the provider's |
| A new test of a condition | A variant of `Condition.Test`, its case in `Condition.holdsOver` and its codec |
| A suffix that keeps the menu open | `Suffix.stayOpen`; what the menu redraws is each implementation's |
| A row's longer description | its `help`, drawn in each implementation's help mode |
| A key reserved in every transient | a constant list here, refused by `problem?`, bound by each implementation |

Pinned by `TransientApiTest.transientApiChecks`.
-/

namespace TransientApi

open Editor

/-- What kind of infix an infix is. -/
inductive Infix.Kind where
  /-- On or off: handed as its argument when on. -/
  | switch
  /-- A value read through the prompt: handed as its argument followed by
  the value when set. -/
  | option
  /-- One of the infix's candidates: by cycling on its key or read with
  completion, handed as its argument followed by the value when set. -/
  | choice
  deriving DecidableEq, Repr

/-- Whether an infix of `kind` is handed on as its argument followed by a
value (`<argument><value>`): an option and a choice; a switch is handed as
its argument alone. -/
def Infix.Kind.valued : Infix.Kind → Bool
  | .switch => false
  | .option => true
  | .choice => true

/-- How a choice is set ("Choices and candidates", in the module docs):
ignored for a switch and an option. -/
inductive Infix.Pick where
  /-- As the implementation's threshold says: cycling for a short list,
  completion for a long one. -/
  | auto
  /-- By cycling on its key, whatever the list's length. -/
  | cycle
  /-- Read with completion, whatever the list's length. -/
  | complete
  deriving DecidableEq, Repr

/-- The words an option's row shows for one value ("Words for a value", in
the module docs): shown while the option is set to `value`, which is still
what a suffix is handed. -/
structure Label where
  /-- The value the words are for. -/
  value : String
  /-- The words shown in place of `--option=<value>`. -/
  text : String
  deriving DecidableEq, Repr

/-- What a condition tests of the infix it names ("Conditional rows", in
the module docs). -/
inductive Condition.Test where
  /-- The infix is set: a switch on, an option or a choice set to any
  value. -/
  | set
  /-- The infix, an option or a choice, is set to exactly this value. -/
  | equals (value : String)
  deriving DecidableEq, Repr

/-- What a row whose condition does not hold is. -/
inductive Condition.Unmet where
  /-- Not drawn. -/
  | hide
  /-- Drawn inactive. -/
  | inactive
  deriving DecidableEq, Repr

/-- When a row applies: while the infix of key `key`, declared before it,
passes `test` ("Conditional rows", in the module docs). -/
structure Condition where
  /-- The key of the infix it tests. -/
  key : String
  /-- What it tests of that infix; that it is set by default. -/
  test : Condition.Test := .set
  /-- What the row is while the condition does not hold; hidden by
  default. -/
  unmet : Condition.Unmet := .hide
  deriving DecidableEq, Repr

/-- An argument a transient sets before a suffix runs. -/
structure Infix where
  /-- Its key string, within the transient. -/
  key : String
  /-- What the menu says it is. -/
  description : String
  /-- The argument: `--switch` for a switch, `--option=` for an option, its
  value written after it. -/
  argument : String
  /-- A switch, an option or a choice. -/
  kind : Infix.Kind
  /-- An option's or a choice's words for its values, keyed by value: the
  first label of the value chosen is shown in place of `--option=<value>`.
  None by default; a switch's are not shown. -/
  labels : Array Label := #[]
  /-- The words an option's or a choice's row shows while it is unset, in
  place of `--option=`. None by default; a switch's is not shown. -/
  placeholder : Option String := none
  /-- The values, in order: for a choice those it can be set to, for an
  option those its prompt completes from. None by default; a switch's are
  not used. Their words are the infix's `labels`. -/
  candidates : Array String := #[]
  /-- How a choice is set; `auto` by default. Ignored for a switch and an
  option. -/
  pick : Infix.Pick := .auto
  /-- When the row applies; always by default. -/
  condition : Option Condition := none
  /-- The row's long description, shown only in an implementation's help
  mode; none by default. -/
  help : Option String := none
  deriving DecidableEq, Repr

/-- The words `declared` shows for `value`: the text of its first label of
that value; none when no label names it. -/
def Infix.label? (declared : Infix) (value : String) : Option String :=
  (declared.labels.find? (·.value == value)).map (·.text)

/-- Whether `declared` is a choice set by cycling on its key with an
implementation whose threshold is `limit`: forced by `pick := .cycle`,
refused by `.complete`, and with `.auto` when it has at most `limit`
candidates. A switch or an option never cycles. -/
def Infix.cycles (declared : Infix) (limit : Nat) : Bool :=
  declared.kind == .choice &&
    match declared.pick with
    | .cycle => true
    | .complete => false
    | .auto => declared.candidates.size ≤ limit

/-- Whether `declared` may be set to `value`: anything for a switch or an
option; for a choice, the empty value, which unsets it, or one of its
candidates. -/
def Infix.accepts (declared : Infix) (value : String) : Bool :=
  declared.kind != .choice || value.isEmpty || declared.candidates.contains value

/-- The category of the source an infix's prompt completes from. -/
def transientValueCategory : String :=
  "transient-value"

/-- What `declared`'s prompt completes from: each candidate, in order, its
text the value and its words (`Infix.label?`) as its annotation, so what is
matched and handed on is the value. -/
def Infix.completionCandidates (declared : Infix) : Array Completion.Candidate :=
  declared.candidates.map fun value => { text := value, annotation := declared.label? value }

/-- The sources `declared`'s prompt is asked with: none when it has no
candidates, otherwise one source, given, of its completion candidates, named
by its description. -/
def Infix.sources (declared : Infix) : List Completion.SourceRef :=
  if declared.candidates.isEmpty then []
  else
    [.given
        (Completion.Source.fixed declared.description transientValueCategory
          declared.completionCandidates)]

/-- A command a transient runs with the arguments chosen. -/
structure Suffix where
  /-- Its key string, within the transient. -/
  key : String
  /-- What the menu says it does. -/
  description : String
  /-- The name of the command it runs. -/
  command : String
  /-- When the row applies; always by default. -/
  condition : Option Condition := none
  /-- Whether the transient stays open after its command runs ("Staying
  open and help", in the module docs); it closes by default. -/
  stayOpen : Bool := false
  /-- The row's long description, shown only in an implementation's help
  mode; none by default. -/
  help : Option String := none
  deriving DecidableEq, Repr

/-- A titled group of a transient's infixes and suffixes. -/
structure Group where
  /-- The group's title. -/
  title : String
  /-- Its infixes, in order. -/
  infixes : Array Infix := #[]
  /-- Its suffixes, in order. -/
  suffixes : Array Suffix := #[]
  deriving DecidableEq, Repr

/-- A transient: its name, which its command is registered under, its title
and its groups. The extension point, a choice by name. -/
structure Transient where
  /-- Its name, which its command is registered under. -/
  name : String
  /-- The menu's title. -/
  title : String
  /-- Its groups, in order. -/
  groups : Array Group := #[]
  /-- The name of the provider (`Provider`) that computes its rows when it
  opens; none for a transient that opens as declared. -/
  provider : Option String := none
  deriving DecidableEq, Repr, TypeName

/-- The transient's infixes, every group's in order. -/
def Transient.infixes (t : Transient) : Array Infix :=
  t.groups.flatMap (·.infixes)

/-- The transient's suffixes, every group's in order. -/
def Transient.suffixes (t : Transient) : Array Suffix :=
  t.groups.flatMap (·.suffixes)

/-- The arguments chosen in a transient: each a string, in the order its
infixes are declared ("The arguments protocol", in the module docs). -/
structure Chosen where
  /-- The arguments, in declaration order. -/
  arguments : Array String := #[]
  deriving DecidableEq, Repr

namespace Chosen

/-- Whether `argument`, chosen, belongs to `infix`: is a switch's argument,
or begins with an option's or a choice's (`Infix.Kind.valued`). -/
def belongsTo (declared : Infix) (argument : String) : Bool :=
  if declared.kind.valued then argument.startsWith declared.argument
  else argument == declared.argument

/-- What each infix of `t` is chosen with, in declaration order: its
argument, written out, or none. -/
def slots (chosen : Chosen) (t : Transient) : Array (Option String) :=
  t.infixes.map fun declared => chosen.arguments.find? (belongsTo declared)

/-- The arguments `slots` holds, in order. -/
def ofSlots (slots : Array (Option String)) : Chosen :=
  { arguments := slots.filterMap id }

/-- The values carried to `t`, recomputed, from `chosen`: those its infixes
still declare, in its order. -/
def keptFor (chosen : Chosen) (t : Transient) : Chosen :=
  ofSlots (chosen.slots t)

/-- `chosen` with the switch `i` of `t` turned on if it was off, and off if
it was on; as it was for an index that is no switch's. -/
def toggle (chosen : Chosen) (t : Transient) (i : Nat) : Chosen :=
  match t.infixes[i]? with
  | some declared =>
    if declared.kind == .switch then
      let slots := chosen.slots t
      ofSlots (slots.set! i (if (slots[i]?).join.isSome then none else some declared.argument))
    else chosen
  | none => chosen

/-- `chosen` with the option or choice `i` of `t` set to `value`, or unset
for the empty value; as it was for an index that is no option's or
choice's, and for a value a choice does not offer (`Infix.accepts`). -/
def set (chosen : Chosen) (t : Transient) (i : Nat) (value : String) : Chosen :=
  match t.infixes[i]? with
  | some declared =>
    if declared.kind.valued && declared.accepts value then
      ofSlots
        ((chosen.slots t).set! i
          (if value.isEmpty then none else some (declared.argument ++ value)))
    else chosen
  | none => chosen

/-- What the infix `i` of `t` is chosen with: a switch's argument when it is
on, an option's or a choice's value when it is set; none when it is off or
unset. -/
def value? (chosen : Chosen) (t : Transient) (i : Nat) : Option String := do
  let declared ← t.infixes[i]?
  let argument ← (chosen.slots t)[i]?.join
  if declared.kind.valued then
    some (argument.drop declared.argument.length).toString
  else
    some argument

/-- `chosen` with the choice `i` of `t` moved one step round its candidates
(`Infix.candidates`, `c₀ … cₙ`): unset to `c₀`, `cₖ` to `cₖ₊₁`, `cₙ` to
unset, and a value it does not offer to `c₀` ("Choices and candidates", in
the module docs). As it was for a choice with no candidates and for an
index that is no choice's. -/
def cycle (chosen : Chosen) (t : Transient) (i : Nat) : Chosen :=
  match t.infixes[i]? with
  | some declared =>
    if declared.kind == .choice && !declared.candidates.isEmpty then
      let next :=
        match chosen.value? t i with
        | none => declared.candidates[0]?
        | some value =>
          match declared.candidates.findIdx? (· == value) with
          | some k => declared.candidates[k + 1]?
          | none => declared.candidates[0]?
      ofSlots ((chosen.slots t).set! i (next.map (declared.argument ++ ·)))
    else chosen
  | none => chosen

/-- The arguments as a call's, each a string, in order. -/
def callArguments (chosen : Chosen) : List Argument :=
  chosen.arguments.toList.map .str

/-- The arguments a suffix's call was handed: its string arguments, in
order. -/
def ofCall (call : Call) : Chosen :=
  {
    arguments :=
      call.arguments.toArray.filterMap fun
        | .str text => some text
        | _ => none }

/-- Whether the switch `argument` was handed on to `call`. -/
def switchOn (call : Call) (argument : String) : Bool :=
  (ofCall call).arguments.contains argument

/-- The value the option `argument` (`--option=`) was handed to `call`
with, if it was set. -/
def optionValue? (call : Call) (argument : String) : Option String :=
  ((ofCall call).arguments.find? (·.startsWith argument)).map fun given =>
    (given.drop argument.length).toString

end Chosen

/-- Whether `c` holds in `t` with `chosen`, `applying` saying which of the
infixes declared before the row apply: the infix of its key applies and
passes its test, `set` when it is on or has any value, `equals v` when it
is an option or a choice set to exactly `v`. An infix that does not apply
counts as unset, and so does a key no infix before the row has. -/
def Condition.holdsOver (c : Condition) (t : Transient) (chosen : Chosen) (applying : Array Bool) :
    Bool :=
  match t.infixes.findIdx? (·.key == c.key) with
  | none => false
  | some j =>
    applying[j]? == some true &&
      match c.test, t.infixes[j]? with
      | .set, _ => (chosen.value? t j).isSome
      | .equals value, some declared => declared.kind.valued && chosen.value? t j == some value
      | .equals _, none => false

/-- Whether each infix of `t` applies with `chosen`, in declaration order:
one with no condition always, one with a condition while it holds over the
infixes before it. -/
def Transient.applying (t : Transient) (chosen : Chosen) : Array Bool :=
  t.infixes.foldl
    (fun applying declared =>
      applying.push (declared.condition.all (·.holdsOver t chosen applying)))
    #[]

/-- Whether the infix `i` of `t` applies with `chosen`; false for an index of
no infix. -/
def Transient.infixApplies (t : Transient) (chosen : Chosen) (i : Nat) : Bool :=
  (t.applying chosen)[i]?.getD false

/-- Whether the suffix `i` of `t` applies with `chosen`; false for an index
of no suffix. -/
def Transient.suffixApplies (t : Transient) (chosen : Chosen) (i : Nat) : Bool :=
  match t.suffixes[i]? with
  | some suffix => suffix.condition.all (·.holdsOver t chosen (t.applying chosen))
  | none => false

/-- Whether the infix `i` of `t` is drawn with `chosen`: it applies, or its
condition says to draw it inactive. -/
def Transient.infixShown (t : Transient) (chosen : Chosen) (i : Nat) : Bool :=
  t.infixApplies chosen i ||
    ((t.infixes[i]?.bind (·.condition)).map (·.unmet == .inactive)).getD false

/-- Whether the suffix `i` of `t` is drawn with `chosen`: it applies, or its
condition says to draw it inactive. -/
def Transient.suffixShown (t : Transient) (chosen : Chosen) (i : Nat) : Bool :=
  t.suffixApplies chosen i ||
    ((t.suffixes[i]?.bind (·.condition)).map (·.unmet == .inactive)).getD false

/-- What a suffix of `t` is handed of `chosen`: the arguments of the infixes
that apply, in declaration order. The values of those that do not stay in
`chosen`. -/
def Chosen.handed (chosen : Chosen) (t : Transient) : Chosen :=
  let applying := t.applying chosen
  Chosen.ofSlots
    ((chosen.slots t).mapIdx fun i slot => if applying[i]?.getD false then slot else none)

/-- The keys that close a transient without running anything: no infix or
suffix may use one. -/
def quitKeys : List String :=
  ["<Escape>", "q"]

/-- The keys that save a transient's values ("The reserved keys", in the
module docs): no infix or suffix may use one, a prefix of one, or one that
begins with one. What saving does is the implementation's. -/
def saveKeys : List String :=
  ["C-x C-s"]

/-- The keys that show a transient's help ("The reserved keys", in the
module docs): no infix or suffix may use one, a prefix of one, or one that
begins with one. What help shows is the implementation's. -/
def helpKeys : List String :=
  ["?"]

/-- The keys `text` names, as chords; none when it is refused. -/
def chordsOf (text : String) : List Key :=
  match Key.parse text with
  | .ok keys => keys.map Key.chord
  | .error _ => []

/-- The first key of `chords`, each a key string and its chords, whose
chords a later one has too. -/
def usedTwice? : List (String × List Key) → Option String
  | [] => none
  | (key, keyChords) :: rest => if rest.any (·.2 == keyChords) then some key else usedTwice? rest

/-- The first value `values` holds twice, if one is. -/
def offeredTwice? : List String → Option String
  | [] => none
  | value :: rest => if rest.contains value then some value else offeredTwice? rest

/-- What is wrong with `t`, if anything: the first of an empty name, a key
that is not keys or names none, a key used twice, a key that is a strict
prefix of another key, a quit key used as an infix or suffix key, a save
key, a prefix of one or a key that begins with one used as one, the same
of a help key, an infix
that offers the empty value, which means unset, among its candidates, and
one that offers a value twice; then, over the infixes in order and then
the suffixes, a condition ("Conditional rows", in the module docs) on a
key that is no infix's, an infix's on itself or on an infix declared after
it, one testing a switch for a value, and one testing for the empty value.
An infix with no candidates is not a problem, nor is a condition on a value
a choice does not offer. -/
def Transient.problem? (t : Transient) : Option String :=
  Id.run do
    if t.name.isEmpty then
      return some "a transient has no name"
    let keys := (t.infixes.map (·.key) ++ t.suffixes.map (·.key)).toList
    for key in keys do
      match Key.parse key with
      | .error reason =>
        return some s!"{t.name}: the key `{key}` is not keys: {reason}"
      | .ok [] =>
        return some s!"{t.name}: a key string names no keys"
      | .ok _ =>
        pure ()
    let chords := keys.map fun key => (key, chordsOf key)
    if let some key := usedTwice? chords then
      return some s!"{t.name}: the key `{key}` is used twice"
    for (key, keyChords) in chords do
      for (other, otherChords) in chords do
        if keyChords.length < otherChords.length && keyChords.isPrefixOf otherChords then
          return some s!"{t.name}: the key `{key}` is a prefix of the key `{other}`"
    let quits := quitKeys.map chordsOf
    for (key, keyChords) in chords do
      if quits.contains keyChords then
        return some s!"{t.name}: the key `{key}` closes a transient and cannot be bound in one"
    let saves := saveKeys.map chordsOf
    for (key, keyChords) in chords do
      if saves.any fun save => keyChords.isPrefixOf save || save.isPrefixOf keyChords then
        return some
            s!"{t.name}: the key `{key}` saves a transient's values and cannot be bound in one"
    let helps := helpKeys.map chordsOf
    for (key, keyChords) in chords do
      if helps.any fun help => keyChords.isPrefixOf help || help.isPrefixOf keyChords then
        return some
            s!"{t.name}: the key `{key}` shows a transient's help and cannot be bound in one"
    for declared in t.infixes do
      if declared.candidates.contains "" then
        return some s!"{t.name}: the infix `{declared.key}` offers an empty value"
      if let some value := offeredTwice? declared.candidates.toList then
        return some s!"{t.name}: the infix `{declared.key}` offers the value `{value}` twice"
    let infixes := t.infixes
    let testProblem? (row key : String) (c : Condition) : Option String :=
      match c.test with
      | .equals value =>
        if (infixes.find? (·.key == c.key)).any (·.kind == .switch) then
          some s!"{t.name}: the {row} `{key}` is conditioned on the switch `{c.key}` having a value"
        else
          if value.isEmpty then
            some s!"{t.name}: the {row} `{key}` is conditioned on `{c.key}` having the empty value"
          else none
      | .set => none
    for (declared, i) in infixes.toList.zipIdx do
      let some c := declared.condition | continue
      match infixes.findIdx? (·.key == c.key) with
      | none =>
        return some
            s!"{t.name}: the infix `{declared.key}` is conditioned on `{c.key}`, which is no infix"
      | some j =>
        if j == i then
          return some s!"{t.name}: the infix `{declared.key}` is conditioned on itself"
        if j > i then
          return some
              s!"{t.name}: the infix `{declared.key}` is conditioned on `{c.key}`, declared after it"
      if let some problem := testProblem? "infix" declared.key c then
        return some problem
    for suffix in t.suffixes do
      let some c := suffix.condition | continue
      unless infixes.any (·.key == c.key) do
        return some
            s!"{t.name}: the suffix `{suffix.key}` is conditioned on `{c.key}`, which is no infix"
      if let some problem := testProblem? "suffix" suffix.key c then
        return some problem
    return none

/-- The transient of `name` among `values`, in registration order: the
latest, the choice `Extension.named` makes. -/
def Transient.choose (values : Array Transient) (name : String) : Option Transient :=
  values.findRev? (·.name == name)

/-- What a provider computes when a transient opens: the transient to show
(its rows, descriptions and titles) and the values it opens with when
nothing is remembered ("The computed part", in the module docs). -/
structure Provided where
  /-- The transient to show. -/
  transient : Transient
  /-- The values it opens with when nothing is remembered. -/
  initial : Chosen := {}
  deriving DecidableEq, Repr

/-- The extension point of the computed part, a choice by name
(`Extension.named Provider (·.name)`): what computes a transient's rows when
it opens, named by the transient (`Transient.provider`). -/
structure Provider where
  /-- Its name, which a transient names it by. -/
  name : String
  /-- Run in the origin window (the call's target) at the opening and at
  each recompute, handed the declared transient: it reads the state and does
  not wait. -/
  compute : Call → Transient → EditorM Provided
  /-- Run once when the menu has opened, in the origin window: starts any
  slow read, whose continuation runs `TransientApi.recompute`. -/
  refresh : Call → EditorM Unit := fun _ => pure ()
  deriving TypeName

/-- What `t` opens as, computed in the window of `call`: the declaration with
no values when it names no provider; otherwise what its provider computed
(`Provider.compute`), its name and provider forced back to `t`'s. A provider
named but not registered, and a computed transient that is malformed
(`Transient.problem?`), are refused with the problem. -/
def Transient.computeIn (t : Transient) (call : Call) : EditorM (Except String Provided) := do
  let some wanted := t.provider | return .ok { transient := t }
  let some provider ←
    Extension.named Provider (·.name)
        wanted | return .error s!"{t.name}: no provider named {wanted}"
  let provided ← provider.compute call t
  let transient :=
    { provided.transient with
      name := t.name, provider := t.provider }
  if let some problem := transient.problem? then
    return .error problem
  return .ok { provided with transient }

/-- Runs the refresh of the provider `t` names (`Provider.refresh`), in the
window of `call`; nothing when it names none, or one not registered. -/
def Transient.refreshIn (t : Transient) (call : Call) : EditorM Unit := do
  let some wanted := t.provider | return
  let some provider ← Extension.named Provider (·.name) wanted | return
  provider.refresh call

/-- The tree of `kind`. -/
def Infix.Kind.encode : Infix.Kind → Value
  | .switch => .str "switch"
  | .option => .str "option"
  | .choice => .str "choice"

/-- The kind a tree stands for. -/
def Infix.Kind.decode? : Value → Option Infix.Kind
  | .str "switch" => some .switch
  | .str "option" => some .option
  | .str "choice" => some .choice
  | _ => none

/-- The tree of `pick`. -/
def Infix.Pick.encode : Infix.Pick → Value
  | .auto => .str "auto"
  | .cycle => .str "cycle"
  | .complete => .str "complete"

/-- The way of picking a tree stands for. -/
def Infix.Pick.decode? : Value → Option Infix.Pick
  | .str "auto" => some .auto
  | .str "cycle" => some .cycle
  | .str "complete" => some .complete
  | _ => none

/-- The tree of `test`. -/
def Condition.Test.encode : Condition.Test → Value
  | .set => .str "set"
  | .equals value => .record [("equals", .str value)]

/-- The test a tree stands for. -/
def Condition.Test.decode? : Value → Option Condition.Test
  | .str "set" => some .set
  | .record [("equals", .str value)] => some (.equals value)
  | _ => none

/-- The tree of `unmet`. -/
def Condition.Unmet.encode : Condition.Unmet → Value
  | .hide => .str "hide"
  | .inactive => .str "inactive"

/-- What a row whose condition does not hold is, as a tree stands for. -/
def Condition.Unmet.decode? : Value → Option Condition.Unmet
  | .str "hide" => some .hide
  | .str "inactive" => some .inactive
  | _ => none

/-- The tree of `condition`, `.null` for none. -/
def Condition.encode : Option Condition → Value
  | none => .null
  | some c => .record [("key", .str c.key), ("test", c.test.encode), ("unmet", c.unmet.encode)]

/-- The condition a tree stands for: `some none` for `.null`, none for a
tree of another shape. -/
def Condition.decode? : Value → Option (Option Condition)
  | .null => some none
  | .record [("key", .str key), ("test", test), ("unmet", unmet)] => do
    let test ← Condition.Test.decode? test
    let unmet ← Condition.Unmet.decode? unmet
    return some { key, test, unmet }
  | _ => none

/-- The tree of `label`. -/
def Label.encode (label : Label) : Value :=
  .record [("value", .str label.value), ("text", .str label.text)]

/-- The label a tree stands for. -/
def Label.decode? : Value → Option Label
  | .record [("value", .str value), ("text", .str text)] => some { value, text }
  | _ => none

/-- The tree of a row's long description, `.null` for none. -/
def helpTree : Option String → Value
  | some text => .str text
  | none => .null

/-- The long description a tree stands for: `some none` for `.null`, none
for a tree of another shape. -/
def helpOf? : Value → Option (Option String)
  | .str text => some (some text)
  | .null => some none
  | _ => none

/-- The tree of `declared`. -/
def Infix.encode (declared : Infix) : Value :=
  .record
    [("key", .str declared.key), ("description", .str declared.description),
      ("argument", .str declared.argument), ("kind", declared.kind.encode),
      ("labels", .list (declared.labels.toList.map Label.encode)),
      ("placeholder",
        match declared.placeholder with
        | some placeholder => .str placeholder
        | none => .null),
      ("candidates", .list (declared.candidates.toList.map Value.str)),
      ("pick", declared.pick.encode), ("condition", Condition.encode declared.condition),
      ("help", helpTree declared.help)]

/-- The infix a tree stands for. -/
def Infix.decode? : Value → Option Infix
  |
  .record
      [("key", .str key), ("description", .str description), ("argument", .str argument),
        ("kind", kind), ("labels", .list labels), ("placeholder", given),
        ("candidates", .list candidates), ("pick", pick), ("condition", condition),
        ("help", help)] =>
    do
    let kind ← Infix.Kind.decode? kind
    let labels ← labels.toArray.mapM Label.decode?
    let placeholder ←
      match given with
      | .str placeholder =>
        some (some placeholder)
      | .null =>
        some none
      | _ =>
        none
    let candidates ←
      candidates.toArray.mapM fun
          | .str value => some value
          | _ => none
    let pick ← Infix.Pick.decode? pick
    let condition ← Condition.decode? condition
    let help ← helpOf? help
    pure
        { key, description, argument, kind, labels, placeholder, candidates, pick, condition, help }
  | _ => none

/-- The tree of `suffix`. -/
def Suffix.encode (suffix : Suffix) : Value :=
  .record
    [("key", .str suffix.key), ("description", .str suffix.description),
      ("command", .str suffix.command), ("condition", Condition.encode suffix.condition),
      ("stayOpen", .bool suffix.stayOpen), ("help", helpTree suffix.help)]

/-- The suffix a tree stands for. -/
def Suffix.decode? : Value → Option Suffix
  |
  .record
      [("key", .str key), ("description", .str description), ("command", .str command),
        ("condition", condition), ("stayOpen", .bool stayOpen), ("help", help)] =>
    do
    let condition ← Condition.decode? condition
    let help ← helpOf? help
    return { key, description, command, condition, stayOpen, help }
  | _ => none

/-- The tree of `group`. -/
def Group.encode (group : Group) : Value :=
  .record
    [("title", .str group.title), ("infixes", .list (group.infixes.toList.map Infix.encode)),
      ("suffixes", .list (group.suffixes.toList.map Suffix.encode))]

/-- The group a tree stands for. -/
def Group.decode? : Value → Option Group
  | .record [("title", .str title), ("infixes", .list infixes), ("suffixes", .list suffixes)] => do
    let infixes ← infixes.toArray.mapM Infix.decode?
    let suffixes ← suffixes.toArray.mapM Suffix.decode?
    return { title, infixes, suffixes }
  | _ => none

/-- The tree of `t`, for an implementation's store that keeps the transient
it computed. -/
def Transient.encode (t : Transient) : Value :=
  .record
    [("name", .str t.name), ("title", .str t.title),
      ("groups", .list (t.groups.toList.map Group.encode)),
      ("provider",
        match t.provider with
        | some provider => .str provider
        | none => .null)]

/-- The transient a tree stands for; none for a tree of another shape. -/
def Transient.decode? : Value → Option Transient
  |
  .record
      [("name", .str name), ("title", .str title), ("groups", .list groups), ("provider", given)] =>
    do
    let groups ← groups.toArray.mapM Group.decode?
    let provider ←
      match given with
      | .str provider =>
        some (some provider)
      | .null =>
        some none
      | _ =>
        none
    return { name, title, groups, provider }
  | _ => none

/-- The name of the command that opens a transient: handed the transient's
name as its one argument. The implementation registers it. -/
def openName : String :=
  "transient-open"

/-- The name of the command that recomputes a transient that is open: handed
the transient's name as its one argument, it recomputes the transient in its
origin and redraws it, when that transient is open, and does nothing and
says nothing otherwise. The implementation registers it. -/
def recomputeName : String :=
  "transient-recompute"

/-- Every name this interface declares: the names an implementation must
register, which the contract check holds it to. -/
def names : Array String :=
  #[openName, recomputeName]

/-- Recomputes the transient `name` if it is open (`recomputeName`), run in
the focused window: what a provider's read runs when it lands. -/
def recompute (name : String) : EditorM Unit := do
  let some target := (← editorState).focusedTarget? | return
  discard <| runCommand recomputeName { target, arguments := [.str name] }

/-- Defines the transient `t` ("`define`", in the module docs): refuses the
`setup` with what is wrong with `t`, if anything; otherwise registers `t` at
the point and a command under `t.name` that runs `transient-open` with
`t.name`, or says there is no implementation. With a `provider`, it also
registers the provider under `t.name` at the point `Provider`, and `t`
naming it. -/
def define (t : Transient) (provider : Option Provider := none) : SetupM Unit := do
  if let some problem := t.problem? then
    throw problem
  match provider with
  | some provider =>
    Extension.add { provider with name := t.name }
    Extension.add { t with provider := some t.name }
  | none =>
    Extension.add t
  commandWith t.name fun call => do
      unless ← runCommand openName { call with arguments := [.str t.name] } do
        message s!"{t.name}: no transient implementation"

end TransientApi
