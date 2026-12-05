import Editor.Command
import Editor.InputScheme
import Editor.Key.Notation
import Editor.Mode.SyntaxTree
import Editor.Role

/-!
# Modes

A mode is a record: a name, an optional parent, the roles it fills, its
local commands under suffixes, its hand-tuned keys for schemes it names, and
what runs when it becomes a buffer's major mode (`Mode`;
`docs/design/keymaps-and-modes.md`, "Modes"). It names no scheme's binding
type, so it works under any scheme: each scheme says once where the roles
and the suffixes go (`InputScheme.roles`, `InputScheme.localLeader`), and
the mode's keymaps for a scheme are made from that (`Mode.keymaps`). A
top-level key it names is one it tunes for a scheme by the scheme's name
(`Mode.tuned`), which binds nothing under any other scheme.

## The record

- **Commands are named by `String`**, as everywhere in the registry: a
  role's command and a suffix's are looked up when the key runs.
- **A role is a `Role`** (`Editor/Role.lean`). A mode may name one that is
  not registered, which `Mode.check` reports.
- **A suffix is a key string**, as every binding table is (`bindKey`,
  `Vim.Default`), so one written twice is visible, and suffixes are
  compared as parsed chords (`TAB` and `<Tab>` are one suffix). A string
  that does not parse binds nothing and is reported.
- **A hand-tuned key is a key string for one scheme** (`Mode.Tuning`):
  a tuning names the scheme by its `InputScheme.name` and gives key strings
  and command names, so no scheme's binding type appears in the mode.
  Within one scheme's tuning, keys are compared as parsed chords, as
  suffixes are, and a string that does not parse binds nothing and is
  reported.
- **No owner.** The owner is on the registry's entry
  (`Config.ModeEntry`), as for commands and key bindings, so `setup`
  cannot choose it.
- **`syntaxTree` is how the mode's text is parsed and drawn**
  (`Mode.SyntaxTree`): a grammar of the library's syntax service, the
  source of the highlights query (none: the grammar's shipped one),
  config's mapping of capture names to faces, over the shipped default
  (`Editor/Highlight.lean`), and the sources of the injections, text
  objects and indents queries (each none: the grammar's shipped one). A derived mode with none takes the nearest one
  of its lineage (`Mode.syntaxTreeOf`).
- **`syntaxTreeOfLanguage` takes the tree of the buffer's language**
  (`Editor/Language.lean`) in place of one of the mode's own: the `code`
  mode's. In a lineage, the nearest mode that has its own tree, or takes the
  language's and the buffer has one, says (`Mode.syntaxTreeOf`), so a
  config mode derived from `code` with its own tree wins, and one with none
  takes the language's. When the mode becomes a buffer's
  major mode, the loop attaches and highlights the buffer's text before
  the lineage's on-enter actions run (`Editor/Command/Dispatch.lean`). It
  is not called `syntax`, which is a keyword of Lean's.
- **`onEnter` runs when the mode becomes a buffer's major mode**, with the
  view it was set through, once. A command asks for the mode
  (`ViewId.setMajorMode`, `Editor/Api.lean`), and the loop that runs the
  command runs the action inside it (`Editor/Command/Dispatch.lean`, which
  refuses with a `ModeRefusal`, `Editor/State.lean`): the action's requests
  are guarded and rolled back with the command, and its state requests are
  answered from the state the command had reached, in which the mode is
  already the buffer's. It also runs, before the derived mode's, when a
  mode derived from this one becomes the major mode: the on-enter of each
  mode of the new major mode's lineage runs, root first. So the buffer's
  major mode, as it runs, may be a mode derived from this one. It is a
  plain `EditorM` program, and cannot write a store. One that is refused
  refuses the command that set the mode.

## Something every mode entry does

`Mode.Entered` is an extension point (`Editor/Extension.lean`) for what a
package does each time any mode becomes a buffer's major mode, Emacs's
`after-change-major-mode-hook`. It is a hook: the loop runs every value,
in registration order, once per entry, with the buffer's id, after the
lineage's on-enter actions, inside the command that set the mode
(`Editor/Command/Dispatch.lean`), so its requests are guarded and rolled
back with the command. Setting the major mode the buffer already has runs
none, and so does a refused one. The buffer's id is given whether or not a
window shows it. The input methods' package decides a buffer's method
here (`packages/input-methods/InputMethods.lean`).

## A mode's keymaps for a scheme

`Mode.keymaps scheme mode` is two keymaps, in precedence order: the mode's
hand-tuned keys for the scheme (`Mode.tuned`, the tunings that name
`InputScheme.name`; none for a nameless scheme), then the mode's roles and
suffixes, each role at the scheme's key for it (`InputScheme.roleKey`) and
each suffix under the localleader. A role is bound to what the scheme says
a role's key is bound to (`InputScheme.roleCommand`), and a suffix and a
tuned key to what it says a mode's key is bound to
(`InputScheme.modeCommand`): a role's key is one the scheme's own states
bind too, so the scheme may keep it out of states where it must not
replace theirs (the Vim scheme's visual states), while a suffix under the
localleader still holds there. A role the
scheme's table lacks, an unreadable suffix and an unreadable tuned key bind
nothing. So a tuned key wins over a role on the same keys. A role or a suffix the mode describes (`roleDescs`,
`localDescs`, side tables so a mode's literal need not change) carries its
description on its binding, for the key hints.

The localleader is the one in force: the leaders it is given, which the
registry resolves from config's and the scheme's
(`Config.Registry.leaders`), and by default the scheme's own
(`InputScheme.leaders`). A suffix is keys typed after it, so a suffix
written with `<leader>` is not keys and is reported (`unreadableSuffix`).

## What a mode cannot mean

`Mode.problems` is what is wrong with a mode under any scheme: a role that
is not registered, a suffix used twice (reported once), a suffix that is
not keys or names none, a hand-tuned key used twice within one scheme's
tuning (reported once), and a hand-tuned key that is not keys or names none.
The same key tuned for two schemes is no problem. `Mode.check mode scheme`
adds what needs a scheme: a hand-tuned key of the mode for the scheme that
the scheme's own keymaps (`InputScheme.defaults`) bind exactly, which it
shadows. A tuned key that is
a strict prefix of one of theirs is not reported (the open question
"Unreachable bindings"). `Mode.Problem.describe` says each as a sentence.

## Where an addition goes

| Addition | Where |
|---|---|
| A new kind of key a mode declares | A field of `Mode`, and its keymap in `Mode.keymaps` |
| A mode's bare keys for a scheme | A `Mode.Tuning` in its `tuned`, naming the scheme's `InputScheme.name` |
| Something more a mode says of how its text is parsed or drawn | A field of `Mode.SyntaxTree`, and what setting the mode does with it in `Editor/Highlight.lean` |
| A new role | `Editor/Role.lean`; nothing here |
| Something every mode entry does, from a package | A value at `Mode.Entered` |
| A new mistake a mode can make | A variant of `Mode.Problem`, its sentence in `describe`, and its case in `problems` (or in `check`, when it needs a scheme) |

Pinned by `ModelTest.modeRecordChecks`, on the test scheme; `Mode.Entered`
by `ModelTest.modeEnterChecks`.
-/

namespace Editor

/-- A mode's hand-tuned keys for one scheme ("The record", in the module
docs): the scheme's name (`InputScheme.name`), and each key string with the
name of the command it runs. -/
structure Mode.Tuning where
  /-- The name of the scheme the keys are for. -/
  scheme : String
  /-- Each key string, and the name of the command its key runs. -/
  keys : List (String × String)
  deriving DecidableEq, Repr

/-- A mode: what it is called, what it derives from, the roles it fills,
its local commands, its hand-tuned keys for schemes it names, how its text
is parsed and drawn, and what runs when it becomes a buffer's major mode.
No scheme's binding type appears in it. -/
structure Mode where
  /-- Its name, by which a buffer holds it and the registry finds it. -/
  name : String
  /-- The name of the mode it derives from, if any: a role or a suffix this
  mode does not fill falls to it. -/
  parent : Option String := none
  /-- The roles it fills: each role, and the name of the command the
  role's key runs. -/
  roles : List (Role × String) := []
  /-- Its local commands: each suffix, as a key string typed after the
  localleader, and the name of the command it runs. -/
  locals : List (String × String) := []
  /-- Descriptions of the roles it fills, for the key hints: each role, and
  the label of its key. -/
  roleDescs : List (Role × String) := []
  /-- Descriptions of its suffixes, for the key hints: each suffix, as a key
  string, and its label. A suffix is matched as parsed chords, as
  `Mode.suffixes` compares suffixes. -/
  localDescs : List (String × String) := []
  /-- Its hand-tuned keys, each tuning for the scheme it names: under that
  scheme they are consulted ahead of its roles and suffixes. -/
  tuned : List Mode.Tuning := []
  /-- How its text is parsed and drawn, if it says: none for a mode of
  plain text, or one that takes its parent's (`Mode.syntaxTreeOf`). -/
  syntaxTree : Option Mode.SyntaxTree := none
  /-- Whether the mode's text is parsed and drawn as its buffer's language
  says (`Editor/Language.lean`): the `code` mode's, and none other that
  ships. Its own `syntaxTree`, when it has one, wins over it. -/
  syntaxTreeOfLanguage : Bool := false
  /-- The names of its at-point sources (`Editor/Completion/AtPoint.lean`),
  in order: what completion at point asks in a buffer of the mode, after
  config's and compiled code's uses for it (`Config.Registry.atPointNames`).
  A name is looked up when a key asks, so it may name a source config
  defines. -/
  atPoint : List String := []
  /-- What runs, given the view, when the mode becomes a buffer's major
  mode, and also, before the derived mode's own, when a mode derived from
  this one does (the loop runs the lineage's, root first, inside the
  command that set the mode): the buffer's major mode may then be the
  derived one. -/
  onEnter : ViewId → EditorM Unit := fun _ => pure ()

/-- What runs each time a mode becomes a buffer's major mode, from a
package: a value registered at this extension point (`Editor/Extension.lean`,
`Extension.add`), Emacs's `after-change-major-mode-hook` ("Something every
mode entry does", in the module docs). It is a hook: every value runs, in
registration order. -/
structure Mode.Entered where
  /-- Who registered it, for a reader. -/
  name : String
  /-- What runs, given the buffer whose major mode was set. -/
  run : BufferId → EditorM Unit
  deriving TypeName

namespace Mode

/-- How the text of a mode whose lineage is `lineage`, root first, is
parsed and drawn, in a buffer whose language's tree is `language`: the
nearest of its modes (the last) that says, by its own `syntaxTree`, or by
taking the language's (`syntaxTreeOfLanguage`) when there is one; none when
none does. -/
def syntaxTreeOf (lineage : List Mode) (language : Option Mode.SyntaxTree := none) :
    Option Mode.SyntaxTree :=
  lineage.reverse.findSome? fun mode =>
    mode.syntaxTree <|> if mode.syntaxTreeOfLanguage then language else none

/-- The keys the key string `text` names, as chords; none when `Key.parse`
refuses it or it names no keys. The one decision of what a mode's key
string means (`parseKeyed`, `unreadableKeyed`). -/
def keysOf? (text : String) : Option (List Key) :=
  match Key.parse text with
  | .ok [] | .error _ => none
  | .ok keys => some keys

/-- The entries of `entries`, each a key string and a command's name, whose
key strings are keys (`keysOf?`), as chords, each with its command's name,
in order. -/
def parseKeyed (entries : List (String × String)) : List (List Key × String) :=
  entries.filterMap fun (text, command) => (keysOf? text).map (·, command)

/-- The key strings of `entries` that are not keys (`keysOf?`), in order:
those `parseKeyed` leaves out. -/
def unreadableKeyed (entries : List (String × String)) : List String :=
  entries.filterMap fun (text, _) => if (keysOf? text).isNone then some text else none

/-- The suffixes that are keys, as chords, each with its command's name, in
order. A string `Key.parse` refuses, or one that names no keys, is left
out. -/
def suffixes (mode : Mode) : List (List Key × String) :=
  parseKeyed mode.locals

/-- The key strings of `tuning` that are not keys: those `Key.parse`
refuses, and those that name none. -/
def Tuning.unreadable (tuning : Tuning) : List String :=
  unreadableKeyed tuning.keys

/-- The keys of `tuning` that are keys, as chords, each with its command's
name, in order. -/
def Tuning.parsed (tuning : Tuning) : List (List Key × String) :=
  parseKeyed tuning.keys

/-- The hand-tuned keys of `mode` for `scheme`: those of each tuning that
names the scheme's name, as chords, each with its command's name, in the
mode's order. None for a nameless scheme. -/
def tunedFor (mode : Mode) (scheme : InputScheme) : List (List Key × String) :=
  if scheme.name.isEmpty then []
  else (mode.tuned.filter (·.scheme == scheme.name)).flatMap Tuning.parsed

/-- The keymaps of `mode` for `scheme`, in precedence order: the mode's
hand-tuned keys for the scheme, then the mode's roles, each at the scheme's
key for it, and its suffixes, each under the localleader of `leaders`, the
scheme's own by default. A role is bound to `scheme.roleCommand` of the
command's name, a suffix and a tuned key to `scheme.modeCommand`. Each role and suffix carries its description (`roleDescs`,
`localDescs`), if it has one. -/
def keymaps (scheme : InputScheme) (mode : Mode) (leaders : Key.Leaders := scheme.leaders) :
    List (Keymap scheme.Binding) :=
  let roleDesc (role : Role) : Option String := (mode.roleDescs.find? (·.1 == role)).map (·.2)
  let localDesc (keys : List Key) : Option String :=
    (mode.localDescs.find? fun (text, _) => (Key.parse text).toOption == some keys).map (·.2)
  let roles :=
    mode.roles.filterMap fun (role, command) =>
      (scheme.roleKey role).map fun keys => (keys, scheme.roleCommand command, roleDesc role)
  let suffixes :=
    mode.suffixes.map fun (keys, command) =>
      (leaders.localLeader ++ keys, scheme.modeCommand command, localDesc keys)
  let tuned := (mode.tunedFor scheme).map fun (keys, command) => (keys, scheme.modeCommand command)
  [Keymap.ofList tuned, Keymap.ofDescribed (roles ++ suffixes)]

/-- What a mode cannot mean. -/
inductive Problem where
  /-- It fills a role the core does not register. -/
  | unregisteredRole (role : Role)
  /-- It uses this suffix, as chords, more than once. -/
  | duplicateSuffix (keys : List Key)
  /-- This suffix is not keys: `Key.parse` refuses it, or it names none. -/
  | unreadableSuffix (text : String)
  /-- The mode tunes this key sequence for the scheme by hand, and the
  scheme's own keymaps bind exactly that sequence. -/
  | shadowsScheme (keys : List Key)
  /-- Its hand-tuned key string for the scheme of this name is not keys:
  `Key.parse` refuses it, or it names none. -/
  | unreadableTuned (scheme text : String)
  /-- It tunes this key sequence, as chords, more than once for the scheme
  of this name. -/
  | duplicateTuned (scheme : String) (keys : List Key)
  deriving DecidableEq, Repr

/-- The problem, as a sentence that names what is wrong. -/
def Problem.describe : Problem → String
  | .unregisteredRole role => s!"the role `{role.name}` is not registered"
  | .duplicateSuffix keys => s!"the suffix `{Key.notations keys}` is used twice"
  | .unreadableSuffix text => s!"the suffix `{text}` is not keys"
  | .shadowsScheme keys =>
    s!"the hand-tuned key `{Key.notations keys}` shadows a binding of the scheme"
  | .unreadableTuned scheme text =>
    s!"the hand-tuned key `{text}` for the scheme `{scheme}` is not keys"
  | .duplicateTuned scheme keys =>
    s!"the hand-tuned key `{Key.notations keys}` for the scheme `{scheme}` is used twice"

/-- What `mode` cannot mean under any scheme: the roles it fills that are not
registered, then the suffixes it uses more than once, each once, compared
as chords, then the suffixes that are not keys, each in order; then, for
each scheme it tunes keys for, in order of its first tuning, the keys tuned
more than once for it, each once, compared as chords, then the tuned key
strings that are not keys, each in order. -/
def problems (mode : Mode) : List Problem :=
  let unregistered :=
    (mode.roles.filter fun (role, _) => !Role.registered.contains role).map fun (role, _) =>
      Problem.unregisteredRole role
  let suffixes := mode.suffixes.map (·.1)
  let duplicates :=
    (suffixes.eraseDups.filter fun keys => suffixes.count keys > 1).map Problem.duplicateSuffix
  let unreadable := (unreadableKeyed mode.locals).map Problem.unreadableSuffix
  let tuned :=
    (mode.tuned.map (·.scheme)).eraseDups.flatMap fun name =>
      let tunings := mode.tuned.filter (·.scheme == name)
      let keys := (tunings.flatMap Tuning.parsed).map (·.1)
      let duplicates :=
        (keys.eraseDups.filter fun chord => keys.count chord > 1).map (Problem.duplicateTuned name)
      duplicates ++ (tunings.flatMap Tuning.unreadable).map (Problem.unreadableTuned name)
  unregistered ++ duplicates ++ unreadable ++ tuned

/-- What `mode` cannot mean under `scheme`: its `problems`, then each
hand-tuned key of the mode for the scheme that the scheme's own keymaps
(`InputScheme.defaults`) bind exactly. A tuned key that is a strict prefix
of one of theirs is not reported. -/
def check (mode : Mode) (scheme : InputScheme) : List Problem :=
  mode.problems ++
    (mode.tunedFor scheme).filterMap fun (keys, _) =>
      match Keymap.resolve scheme.defaults keys with
      | .bound _ => some (.shadowsScheme keys)
      | _ => none

end Mode

end Editor
