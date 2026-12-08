# Keymaps and modes

How a key becomes a command, how Vim-style editing is built on that, how
modes contribute keys and behaviour, and how all of it is tested.

Status: partly built. The core's keymaps, input schemes and invocations
are built, in Lean with no port, with the test scheme and the contract
every scheme runs, and so are the Vim scheme's grammar, with its default
states and bindings, modes, and evil's states, motions, operators,
registers, undo and dot repeat, on the editor API:

| Built | Where |
|---|---|
| Keymaps, a key's chord, the walk and its proof | `lean/Editor/Keymap.lean` |
| Key strings, and the strokes `<leader>` and `<localleader>` (`Key.Stroke`, `Key.parseStrokes`, `Key.expand`) | `lean/Editor/Key/Notation.lean` |
| The leader and the localleader: each scheme's (`InputScheme.leader`, `localLeader`, `leaders`), config's (`leaderKey`, `localLeaderKey`), the leaders in force and the keymap of bindings written with them | `lean/Editor/InputScheme.lean`, `lean/Editor/Setup.lean`, `lean/Editor/Config/Registry.lean` (`Registry.leaders`, `Registry.keymap`) |
| A binding that holds only in some of a scheme's states (`bindKey … (states := …)`, `SchemeState`, `InputScheme.stateCommand`, `Vim.Bound.within`, `Vim.Bound.holdsIn`) | `lean/Editor/Setup.lean`, `lean/Editor/InputScheme.lean`, `packages/evil/Evil/Vim.lean`; the Vim scheme's state names in `packages/evil/Evil/Vim/Default.lean` |
| Descriptions on bindings and names of prefixes, for the key hints (`Keymap.descriptions`, `bindKey`'s `desc`, `prefixName`, `Registry.prefixName?`, `Mode.roleDescs`, `Mode.localDescs`, `Vim.Default.keymap`'s `descs`) | `lean/Editor/Keymap.lean`, `lean/Editor/Setup.lean`, `lean/Editor/Config/Registry.lean`, `lean/Editor/Mode.lean`, `packages/evil/Evil/Vim/Default.lean` |
| What can follow a pending prefix, and its agreement with the walk (`Keymap.continuations`, `Keymap.continuationsOver`, `InputScheme.continuations`, `Vim.State.continuations`, `Scene.keyHints`, `Loop.keyHints`) | `lean/Editor/Keymap.lean`, `lean/Editor/InputScheme.lean`, `packages/evil/Evil/Vim.lean`, `lean/Editor/Scene.lean`, `lean/Editor/Loop.lean` |
| Every sequence the walk completes from rest, the bindings that run a command, and pressing a binding's keys (`Keymap.reachableOver`, `InputScheme.keyBindings`, `Vim.State.keyBindings`, `InputScheme.keysName`, `Loop.pressed`, `Loop.keyBindingsIn`) | `lean/Editor/Keymap.lean`, `lean/Editor/InputScheme.lean`, `packages/evil/Evil/Vim.lean`, `lean/Editor/Loop.lean` ("Searching the bindings" below) |
| The key hints shown through the completion display after a delay, and the pending prefix's segment (`Completion.Keys`, `Loop.armedHints`, `Loop.keyHinted`, `EditorState.keyHints`, `keyHintDelay`, `ModeLine.pendingKeys`) | `lean/Editor/Completion/Keys.lean`, `lean/Editor/Loop.lean`, `lean/Editor/State.lean`, `lean/Editor/Setup.lean`, `lean/Editor/ModeLine.lean`, `lean/Editor/Headless.lean` ("The key hints (built)" below) |
| Invocations | `lean/Editor/Invocation.lean` |
| The scheme interface, and what a key prints | `lean/Editor/InputScheme.lean` |
| The test scheme | `lean/Editor/InputScheme/Test.lean` |
| The scheme contract | `lean/Editor/InputScheme/Contract.lean` |
| The Vim scheme's grammar: parts of speech, edits, counts, registers, Vim states, the last change | `packages/evil/Evil/Vim.lean` |
| The Vim scheme's default states and bindings, and the scheme that ships | `packages/evil/Evil/Vim/Default.lean` |
| The loop's one scheme, the keys it steps, running an invocation, rollback and the interrupt | `lean/Editor/Loop.lean` ("The loop runs one scheme" below) |
| What a command is run with: its target, arguments and keys | `lean/Editor/Command/Call.lean` |
| Compiled and config commands and key bindings, by owner, and the keymap of the bindings | `lean/Editor/Config/Registry.lean`, `lean/Editor/Setup.lean` (`bindKey`) |
| The registered roles | `lean/Editor/Role.lean` |
| Each scheme's name, role table, leader and own keymaps, and what a mode's key is bound to | `lean/Editor/InputScheme.lean`; the test scheme's and the Vim scheme's tables in `lean/Editor/InputScheme/Test.lean` and `packages/evil/Evil/Vim/Default.lean` |
| The mode record, a mode's hand-tuned keys for a scheme by its name (`Mode.Tuning`), the keymaps a mode makes for a scheme, `Mode.check` | `lean/Editor/Mode.lean` |
| Modes by owner, a mode's lineage, the active keymaps of a view, setting a major mode through a view and its on-enter action | `lean/Editor/Config/Registry.lean` |
| Defining a mode from `setup`, and its refusals | `lean/Editor/Setup.lean` (`defineMode`), `lean/Editor/Config/Registry.lean` (`Registrations.problem?`) |
| A buffer's major and minor modes, and the state operations that set them | `lean/Editor/State.lean` |
| The language entry, the shipped table, the rule that chooses a path's language, and the `code` mode | `lean/Editor/Language.lean`; a buffer's language in `lean/Editor/State.lean`, chosen when a file opens in `packages/files/Files.lean` |
| The notice a scheme is told when the minibuffer's view opens, and the contract's property that a key that prints is text there | `lean/Editor/InputScheme.lean` (`openMinibuffer`), `lean/Editor/InputScheme/Contract.lean` (`minibufferTakesText`), `lean/Editor/Loop.lean` (`Loop.toldViews`) |
| The minibuffer's mode and its six commands (accept, cancel, the next and the previous candidate, delete backward, and delete to the input's start), and their registrations | The default package `minibuffer` (features-as-packages phase 4): `packages/minibuffer/Minibuffer.lean`, `packages/minibuffer/Minibuffer/Compiled.lean`; their names in its interface package, `packages/minibuffer-api/MinibufferApi.lean` |
| The frame's commands (`toggle-fullscreen`, `minimise-window`) and their compiled bindings `C-s-f` and `s-m` | `packages/frame-commands/FrameCommands.lean`, `packages/frame-commands/FrameCommands/Compiled.lean` |
| The Vim state of the minibuffer's view, and its default keys | `packages/evil/Evil/Vim.lean` (`States.minibuffer`, `State.openMinibuffer`), `packages/evil/Evil/Vim/Default.lean` (`minibufferCommands`) |
| What a scheme reports of a view, and the contract's property that a key that yields nothing leaves it as it was | `lean/Editor/InputScheme.lean` (`InputScheme.Report`, `report`), `lean/Editor/InputScheme/Contract.lean` (`quietKeyKeepsReport`) |
| A Vim state's selection shape, and the Vim scheme's report of a view's state | `packages/evil/Evil/Vim.lean` (`StateRecord.shape`, `State.report`), `packages/evil/Evil/Vim/Default.lean` |
| What the loop does with a report: the scene's cursor and status field, the report a command is told, the first window's shape, insert sessions, and where a committed text is inserted | `lean/Editor/Loop.lean`, `lean/Editor/Command/Call.lean` (`Call.report`) |
| A window's wanted column | `lean/Editor/State.lean` (`Window.wanted`), `lean/Editor/Api.lean` (`ViewId.setWanted`) |
| The vocabulary's motion record, with how an operator takes a motion, and its operator record | `lean/Editor/Vocabulary.lean` |
| Evil: where a cursor rests, the move command, entering a state, the keys that begin an insert, the two that open a line, typed text | `packages/evil/Evil.lean` |
| Evil's fifty motions and their table | `packages/evil/Evil/Motions.lean` |
| The boundaries of paragraphs, sentences and sections that evil's motions and objects walk, and Vim's cursor steps | `packages/evil/Evil/Boundaries.lean` |
| Evil's operators (`d`, `c`, `y`, `=`, the case operators `gU`, `gu` and `g~`, the shift operators `>` and `<`, the format operators `gq` and `gw`, the filter operator `!`, and the join operators of `J` and `gJ`) and their table, what an operator takes, the operate command, and `x` | `packages/evil/Evil/Operators.lean` |
| Evil's registers: the unnamed one and the clipboard's, storing, fetching, and `p` and `P` | `packages/evil/Evil/Registers.lean` |
| Evil's `r` and `~` | `packages/evil/Evil/Characters.lean` |
| Evil's `C-a` and `C-x` | `packages/evil/Evil/Numbers.lean` |
| Evil's undo and redo | `packages/evil/Evil/Undo.lean` |
| Evil's search highlight commands: `:nohlsearch` and `:hlsearch` | `packages/evil/Evil/SearchHighlight.lean` |
| Evil's dot repeat: the repeat command | `packages/evil/Evil/Repeat.lean` |
| Evil's scroll commands: by half a view, by a view, and to the cursor's row | `packages/evil/Evil/Scroll.lean`, over the policy in `lean/Editor/Scroll.lean` |
| What is proved of evil on the text model: `x` then `u` restores the text | `packages/evil/Evil/Theorems.lean`, with `lean/Editor/UndoTree/Theorems.lean` |
| The clipboard port, its model, its contract, and the clipboard of a host with no window | `lean/Editor/Clipboard.lean`, `lean/Editor/Clipboard/Model.lean`, `lean/Editor/Clipboard/Contract.lean`, `lean/Editor/Clipboard/InProcess.lean` |
| Evil's commands as compiled code registers them | `packages/evil/Evil/Compiled.lean` |
| An ex line as data: its name and argument, and an ex binding | `lean/Editor/Ex/Line.lean` |
| Ex bindings by owner, and binding one from `setup` | `lean/Editor/Config/Registry.lean` (`replaceEx`, `ex?`), `lean/Editor/Setup.lean` (`exCommand`) |
| The ex command, and the commands `quit`, `quit-buffer`, `save-and-quit` and `reload-config` | `packages/ex/Ex.lean` |
| The ex line's commands and the files', the ex line's own and the buffers' ex names, as the `ex` package registers them; the compile mode's and version control's ex names are bound by their own packages | `packages/ex/Ex/Compiled.lean`, `packages/compile/Compile/Compiled.lean`, `packages/version-control/VersionControl/Compiled.lean` |

The command loop steps every key press through its one scheme and runs the
invocation it yields, as a command looked up by name in the registry. The
Vim scheme ships, and so does every command a default key names,
compiled into the executable: the motions, the operators `d c y` over a
motion, over lines and over a visual selection, `x p P o O`, `u` and
`C-r`, `.`, `i a I A`, `v V`, `<Escape>`, `:`, typed text, and the scroll
keys `C-d C-u C-f C-b C-e C-y` and `z t`, `z z`, `z b`, `z RET`, `z .`,
`z -`. So with no
config the editor moves, edits, undoes, repeats and scrolls, and `:` opens
the ex command line ("The ex command line"). No default key names a command
that is not registered ("Default bindings"). The system clipboard is
reached through a port defined here, with a model and a contract; the
adapter to a window system's clipboard is the display pipeline's, and a
host with no window keeps a clipboard of its own ("Registers"). One
mode ships, the minibuffer's ("The minibuffer"); the others are built and
tested with the modes their tests define. Of the vocabulary, motions,
operators and the text objects that need no syntax tree are built.
Nothing is measured. The one settled input is the
priority:
Vim-style editing is the scheme that ships and is polished; other schemes
must stay possible without being paid for now.

## Summary

- Key handling is pure core logic, not a port. Only running the chosen
  command touches the editor API.
- The core owns a generic keymap and an **input scheme** interface. Vim's
  grammar (counts, operators, motions) lives in one scheme, not in the core.
- The core also owns the **vocabulary**: motions, operators and text objects
  as registered data, usable by any scheme.
- A mode is a record in a registry. It declares keys in scheme-neutral
  terms (roles and leader suffixes), so a mode works under any scheme
  without per-scheme bindings.
- Hand-tuned keys for one scheme are an opt-in extra: the mode carries
  them, naming the scheme by its name (`Mode.tuned`), so they live beside
  the mode in its package. The standard library writes them for Vim only.

## The pipeline

```
Key ──► step ──► Invocation ──► run : Invocation → EditorM Unit
(data)  (pure)   (data)         (the only part that needs the editor API)
```

- **`Key`** arrives from the Rust event queue as plain data.
- **`step`** is a pure function of the active keymaps, the view the key is
  for, the scheme's state and the key.
- **`Invocation`** is a command name plus plain arguments. It holds no
  closures, so it can be compared, stored and replayed. A registry maps
  command names to `EditorM` actions. As built, the name is a `String`, as
  the registry names a command, and an argument is one of a flat set of
  kinds (`Argument`: a natural number, an integer, a string, a truth
  value), so `Invocation` derives decidable equality. A store's `Value` is
  a nested inductive, for which Lean derives none (the table under
  Keymaps). Whoever runs invocations may widen `Argument`.
- **`run`** looks the command up and runs it against the editor API
  ([lean-runtime.md](lean-runtime.md)), real or model.

Keymaps therefore need no fake. A port is how the core reaches the outside
world, and key lookup never does.

## The core

### Keymaps

A keymap is parametric in what a key is bound to. The core knows only how
to walk prefixes. A keymap is a flat list of bound key sequences, one entry
a sequence and what it is bound to:

```lean
structure Keymap (β : Type) where
  bindings     : List (List Key × β)
  descriptions : List (List Key × String)  -- for the key hints
```

A sequence is a prefix when some binding begins with it and is longer; no
entry stands for a prefix by itself.

**A description is on the entry it describes; a prefix's name is a table
of its own.** A keymap's `descriptions` label bound sequences, at most one
a sequence, each one `bindings` binds: `Keymap.bind … (desc := …)` sets it
with the binding, binding the sequence again without one drops it, and
`Keymap.filter` drops it with its binding. It is not a table keyed by the
keys, because one sequence can be bound differently in two keymaps: normal
state's `C-w` is a prefix and insert state's a binding, and an active
keymap may bind what a state binds. On the entry, the description read is
always that of the binding the walk reaches. A prefix has no entry, so it
cannot carry one: its name is held apart, by the registry, keyed by the
prefix's keys as written and expanded against the leaders in force
(`Registry.prefixName?`), and handed to the query below as a function of
the keys. Keymaps stay flat lists. The owner chose labels on bindings, not
on commands (2026-11-17), so one command bound twice may be described
twice.

Why a flat list, and not a tree of submaps:

- **The list is its own specification.** What is proved of the walk is
  stated over the bindings, not over the internals of a hash table.
- **Equality and `Repr` are derivable**, and no function over a keymap is a
  nested recursion.
- **`Std.Data.HashMap` stays out of the modules config is elaborated on**
  (the root `Editor`).

A lookup is linear in the bindings. Nothing is measured. The list is reached
only through the keymap's own operations, so a hashed map can replace it
behind them if a measurement asks for one.

What the pinned toolchain (`leanprover/lean4:v4.35.0`) makes of the
alternatives, checked with scratch files that are not in the repository (a
declaration being rejected cannot be a `lake test` check). Look again when
the toolchain is bumped:

| Declaration | Lean 4.35.0 |
|---|---|
| `inductive Entry (β) \| bound (b : β) \| submap (m : Std.HashMap String (Entry β))` | Rejected by the kernel: `(kernel) application type mismatch  Std.DHashMap.Raw.WF inner  argument has type  _nested.Std.DHashMap.Raw_3`. A `Std.HashMap` carries a proof that its table is well formed, and a nested occurrence cannot go through it |
| The same through `List (String × Entry β)` | Accepted, and a structurally recursive lookup over it (a `mutual` pair, over the entry and over the list) compiles and runs |
| `deriving DecidableEq` on that nested inductive | Refused: "None of the deriving handlers for class `DecidableEq` applied to `Entry`" |

So a tree of submaps is possible through `List` and not through
`Std.HashMap`, and it would cost derived equality and structural proofs.

#### A key as a binding names it

A key from a window carries its physical code and whether the platform
repeated it, and a shifted letter arrives as the character `A` with shift
held. A binding written `A` or `C-x` must match all of those. `Key.chord`
is the key as a binding names it: no physical key, not repeated, and no
shift when the logical key is a character, which already says it. Shift
stays on a named key, so `S-<Tab>` is a key of its own. `Keymap.bind`
stores chords, the walk takes the chord of the key it is given, and the
keymap's constructor is private, so a keymap holds nothing else. There is
no second key type: a keymap is keyed by `Key`.

#### Lookup through a list of keymaps

The active keymaps are a list in precedence order. For a key sequence
(`Keymap.resolve`):

1. the first keymap that binds exactly that sequence gives its binding;
2. otherwise, if a binding in any keymap begins with the sequence, the
   sequence is pending;
3. otherwise it is unbound.

- **A bound sequence is never also a prefix.** There is no timeout, so a
  longer binding under a bound sequence, in the same keymap or another, is
  not reached. Nothing reports such a binding yet.
- **Pending prefixes merge across keymaps.** A prefix in one keymap and a
  longer binding in another are both walked.
- **An unbound key is dropped with the prefix before it.** It does not
  start a new sequence.

`Keymap.walk` is one key of this: the keys pending and a key in, the keys
still pending and the binding reached out. That an unbound key resets the
pending prefix is proved (`Keymap.walk_unbound`): when no binding of any
keymap in the list begins with the pending keys followed by the key, the
walk leaves nothing pending and gives nothing.

**The Vim scheme walks two tiers** (`Keymap.walkOver specific defaults`,
over `Keymap.resolveOver`): the active keymaps are the specific tier and
the Vim state's keymaps the defaults. A sequence is resolved in the
specific tier first; when a keymap there binds it, or binds a longer
sequence that begins with it, the specific tier decides (its binding, or
pending), and only a sequence it leaves unbound is resolved in the
defaults. Prefixes still merge across the tiers: with `g r` specific and
`g g` a default, `g` is pending, and `g g` is then unbound in the specific
tier and bound in the defaults. The one case this changes from a single
walk over both lists is a specific prefix over a default exact binding,
which the prefix now shadows. The reset is proved for it too
(`Keymap.walkOver_unbound`): when no binding of either tier begins with the
sequence, nothing is pending and nothing is given. `Keymap.resolve` and
`Mode.check`, which resolves over one list, are unchanged.

#### What can follow a pending prefix

The key hints need the keys that can follow a pending prefix, and what each
leads to. `Keymap.continuations maps pending names` lists them for a list
of keymaps, and `Keymap.continuationsOver specific defaults pending names`
for two tiers. Each listed key is a `Keymap.Continuation`: the key, and
either the binding the walk reaches, with the description of the keymap
that binds it (for two tiers, the deciding tier's), or a further prefix,
with its name (`names` of its keys, `none` by default) and how many
bindings under it the walk can reach.

- **Both are one function over the walk's own lookup**, `resolve` or
  `resolveOver`, applied to the pending keys followed by each candidate
  key, so a listed key is what `walk` or `walkOver` computes for it. The
  candidates are the keys that come next in some bound sequence. The query
  reads `bindings` and `descriptions` and adds nothing.
- **The order is the order first seen**: the keymaps in precedence order,
  so the specific tier's keys first, then each keymap's bindings in order.
- **A prefix's count leaves out what the walk cannot reach**: a binding
  under a shorter bound sequence, and one the specific tier hides.
- **Nothing pending lists every first key.** The function makes no
  exception; a scheme that shows hints only while a prefix is pending says
  so itself.

With `g r` bound in an active keymap and `g g` in the Vim state's, the keys
after `g` are `r` and then `g`, both bindings. With `C-w l` bound in an
active keymap over insert state's `C-w`, the only key after `C-w` is `l`:
the active prefix shadows the state's binding, as the walk does, so none of
normal state's keys under `C-w` is listed. With normal state's `C-w h` and
`C-w l` under that same active `C-w l`, the list is `l`, once and the active
binding, and `h`, which the walk reaches in the state's keymaps.

**The list agrees with the walk both ways, and it is proved.** Every key
`continuations` lists, walked after the pending keys, gives what the list
says it leads to (`Keymap.walk_listed`), and a key it leaves out resets the
walk (`Keymap.walk_unlisted`, through `walk_unbound`); the same for two
tiers (`Keymap.walkOver_listed`, `Keymap.walkOver_unlisted`). The theorems
cannot see whether a scheme hands the query the tiers it walks, so the Vim
scheme's agreement over its default states is a `lake test` sweep too
("Who tests what").

#### What the walk reaches

The binding search and the command prompt's annotations need every key
sequence a person can type to reach a binding. `Keymap.reachableOver
specific defaults` lists them over two tiers (`Keymap.Reached`: the keys,
the binding and the deciding tier's description).

- **A sequence is listed when `resolveOver` binds it and every strict
  non-empty prefix of it is pending**, the walk's own lookup from rest, so
  a listed sequence is one the walk completes.
- **Each is listed once, the specific tier's first**, in the order first
  seen through the keymaps.
- **What it leaves out**: a default binding a specific prefix or a
  specific binding shadows, and a binding under a shorter bound sequence.
  A shadowed binding is never listed as runnable.
- **What it says of the lookup is proved** (`Keymap.reachableOver_resolves`):
  each listed sequence resolves to its binding, and each of its strict
  non-empty prefixes is pending. That a scheme's walk agrees once the keys
  are chords is the scheme contract's (`keyBindingsWalk`).

### Input schemes

A scheme is a state machine over keys, packaged with its own state and
binding types:

```lean
structure InputScheme where
  State   : Type
  Binding : Type
  init    : State
  step    : (ViewId → List (Keymap Binding)) → ViewId → State → Key
              → State × Option Invocation
  pending : State → List Key
  command : String → Binding
  -- what a scheme says for modes ("Roles" and "Hand-tuned keys" under Modes)
  name         : String                          := ""  -- what a mode's tuning names it by
  roles        : List (Role × List Key)          := []
  leader       : List Key                        := []
  localLeader  : List Key.Stroke                 := []
  modeCommand  : String → Binding                := command
  roleCommand  : String → Binding                := command
  stateCommand : List String → String → Binding  := fun _ name => command name
  defaults     : List (Keymap Binding)           := []
  -- what a scheme says of one view ("What a scheme reports of a view")
  report      : State → ViewId → InputScheme.Report := fun _ _ => {}
  -- the faces it draws a view's cursor in, other than `cursor`
  cursorFaces : List FaceName := []
  -- notices, each the state once something happened
  closeView      : ViewId → State → State := fun _ s => s
  openMinibuffer : ViewId → State → State := fun _ s => s
  committed      : ViewId → String → State → State := fun _ _ s => s
  -- the answer to a prompt the scheme asked for, and what it completes
  answered : ViewId → String → State → State × Option Invocation := fun _ _ s => (s, none)
  -- what can follow the keymap prefix pending for a view, for the key hints
  continuations : (ViewId → List (Keymap Binding)) → (List Key → Option String)
                    → ViewId → State → List (Keymap.Continuation Binding) := fun _ _ _ _ => []
```

- **The editor's scheme comes from a package of its set.** A Lake package
  whose lakefile declares the keyword `editor-input-scheme` declares
  `scheme : Editor.SchemePackage`, a name and an `InputScheme`, in its
  entry module, and the package-set build hands the hosts the one the set
  supplies, the last when several do (`SchemePackage.chosen?`,
  `lean/Editor/InputScheme.lean`). The hosts take the scheme as an argument
  and name none. The Vim scheme is the default package `evil`'s
  (`packages/evil/`), and an editor whose set supplies no scheme refuses to
  start ([packages.md](packages.md), "Input schemes").
- **`cursorFaces` is what a theme is asked to draw.** It lists the faces
  the scheme draws a view's cursor in, other than `cursor`: the Vim scheme
  lists the cursor face of each of its states. The scheme contract holds
  the list to the scheme's reports (`cursorFacesReported`), and the theme
  completeness check, which is the core's and names no scheme
  (`lean/Editor/Theme/Check.lean`), holds a theme to the vocabulary's
  cursor faces (`Face.cursorNames`), which a scheme's tests hold its list
  to.

- **`continuations` is what can follow a pending prefix**, given the active
  keymaps and the prefix names. Only the scheme knows which of its pending
  keys are a keymap prefix (the Vim scheme's counts and register are not)
  and which tiers it walks, so the core cannot compute it from `pending`.
  It lists nothing at rest, the default, and the contract holds every
  scheme to its walk (`continuationsWalk`). The loop turns the list into
  the scene's key hints (`Loop.keyHints`, `Scene.keyHints`), dropping the
  bindings, which are the scheme's own type: a `KeyHint` is the key as a
  key string and what it leads to. The hints are a Lean-only readout,
  shown once a delay has passed through the completion display chosen for
  the category `key` ("The key hints (built)", below).

- **`answered` is how a scheme is answered.** A key whose edit needs a text
  typed in the minibuffer (Vim's `/`) yields `minibuffer-ask`, which opens
  a prompt whose continuation is the reserved name
  `InputScheme.answerName`. When it is accepted, `Loop.invoke` hands the
  answer to the scheme instead of looking a command up (`Loop.answer`),
  and runs what the scheme yields as it runs a key's invocation, keeping
  or restoring the scheme's state at rest. A scheme that asks nothing
  yields nothing, which the scheme contract holds every scheme to
  (`unaskedAnswerYieldsNothing`); the test scheme keeps the default.
- **`keyBindings` is which key sequences run a command** (built): each a
  `KeyBinding`, the keys as chords, the command's name and the binding's
  description, for every sequence the scheme's walk reaches for a view
  from its state with nothing pending whose binding runs a command by
  name, the specific tier's first. Only the scheme can say it: a binding
  is of its own type, and only the scheme knows which keys it would take
  as something else. It lists nothing by default. The contract holds every
  scheme to its walk (`keyBindingsWalk`): each listed sequence, typed from
  the initial state, yields nothing before its last key and an invocation
  at its last. The test scheme lists `Keymap.reachableOver` of the view's
  keymaps, each invocation's command.
- **`InputScheme.keysName` is a second reserved name** (built), beside
  `answerName`. Its invocation (`InputScheme.keysInvocation`) carries a
  key string. `Loop.invoke` looks no command up for it: `Loop.pressed`
  feeds the keys to the scheme for the focused view from the state at
  rest (`Loop.atRest`), so a pending prefix cannot extend them and the
  Vim scheme still knows each view's state, and runs what they complete
  as `Loop.key` runs a key's, with those keys and the scheme's report
  after them. Keys that complete nothing are said,
  `<keys>: not bound` (`Loop.notBound`). The binding search runs a binding
  this way ("Searching the bindings").

- **`command` is what a key bound to a command name is bound to** under the
  scheme. Config and compiled code bind a key sequence to a command's name
  and never name a scheme's `Binding`; the scheme turns the name into its
  binding (the test scheme's is the invocation of that name with no
  arguments, the Vim scheme's a named command). Completing a sequence bound
  to it yields an invocation of that command.
- **`step` is given the view the key is for**, beside the keymaps as a
  function of the view. A function of the view with no view to apply it to
  would need an ambient focus.
- **`pending` reports the keys of a sequence begun and not completed**, for
  the scene's pending text.
- **The record carries no equality on `State`.** A scheme's state may hold
  what a reset must keep, such as the Vim scheme's last edit for
  dot-repeat. So the scheme contract speaks of a reset through `pending`
  and through what the scheme yields next, not through states. Lean's
  instance search does not find a decidable equality through the
  type-valued field either: a test compares states at the scheme's own
  concrete type.
- The core runs a scheme without knowing its `State`. This is an
  existential package: a record with type-valued fields.
- The state is explicit, not hidden in a closure. A self-referential
  `Key → (Machine × Output)` type is inductive in Lean and has no values
  without `partial`. An explicit `State` also keeps `step` open to proof.
- The active keymaps are a function of the view, passed in. There is no
  ambient "current buffer" (see the principles in
  [overview.md](overview.md)).

#### What a scheme reports of a view

Status: decided 2026-11-14 and built, by the command loop's phase 11
(`lean/Editor/InputScheme.lean`; pinned by `ModelTest.schemeChecks`, and
what the loop does with a report by `loopChecks`, `dispatchReportChecks`,
`dispatchUndoChecks` and `commitChecks`, each with a scheme written in the
test whose report a key switches).

A command cannot learn which Vim state its view is in: the state is in the
scheme's state, which the loop holds at a type it does not know. The scene
cannot either. So the scheme interface has one function for it, and the
loop hands its answer to the command it runs and to the scene:

```lean
report : State → ViewId → InputScheme.Report   -- defaults to the default report
```

| Field of `InputScheme.Report` | Default | Read by |
|---|---|---|
| `cursor : Cursor` | A bar in the face `cursor` | The scene: how the view's cursors are drawn |
| `status : Array StatusField` | None | The mode line's `state` segment, which draws these fields as its badge on the selected window |
| `shape : Shape` | `exclusive` | The first window's selection, and a command that places one |
| `selecting : Bool` | `false` | A command: a motion moves the head and keeps the anchor |
| `session : Bool` | `false` | The loop: the view is in an insert session ("Insert sessions") |
| `takesText : Bool` | `true` | The loop: a committed text is inserted in the view, and a key may go to the buffer's input method ("Input methods") |

- **The defaults are what the loop does with no report**, so a scheme that
  says nothing of a view, as the test scheme does, changes nothing.
- **A command is told the report of its view** (a field of `Call`), in the
  scheme's state after the key: the key that enters a state is the key
  whose command reshapes the selection, and that command must see the
  state it is entering. When the command fails the scheme goes back to its
  state at rest and the editor state to the one before the command, so the
  two cannot disagree.
- **A command no key ran** (one run by its name, a prompt's continuation)
  is told the report in the state the scheme is in.
- **So a command enters no state: a key does.** A scheme's state is
  changed only by its `step`, and under the Vim scheme by a key bound to
  an edit that names a state ("Vim states"). The commands such a key runs
  (`normal`, `visual`, `visual-line`, and the four that begin an insert)
  reshape the selection for the state they are told of, and change
  nothing of the scheme. Run by name, or by a key bound to the name
  alone, which enters no state, each is told of the state the view is
  already in: the view stays in it, the selection is reshaped for it, and
  nothing is said in the echo area (`docs/dev-practices/headless-mode.md`
  has what `run insert` does).
  - **Set aside: a message from the command.** The command is not told
    the name it was run under, one function is registered under three
    names, and no fact of the report says which state a name stands for.
    A message would need evil to match on a state's name or to keep a
    second copy of each record's facts, and "Vim states" has neither.
    That no key ran the command does not decide it either: a key bound
    to the name alone enters no state, and a command of config's run by
    name may call `Evil.enter` with a report of its own.
  - **A state's run table, and a menu item.** A record of the Vim scheme
    may say that in its state a command name is completed as another
    edit (`StateRecord.runs`), which can end a selection or enter a
    state: Copy in a visual state is `"+y`, and Select All enters
    `visual-line`. It holds for a key bound to the name alone, in any
    keymap, and for a menu item that names it: the loop tells the scheme
    of a menu item (`InputScheme.invoked`) and runs what it hands back,
    with the report of the state it hands back, so on macOS, where AppKit
    runs the item for `s-c` before the key reaches the window, the menu
    and the key agree. So a key or a menu item enters a state, and still
    no command does. A name with no entry runs as named, and config's
    binding of the chord to another name wins, since the table looks at
    the name reached.
- **The first window's selection has the reported shape**: the loop starts
  its state with the scheme's report of the first view
  (`Loop.start`, `EditorState.initial`). A window made later takes its
  shape from a window that exists (a split copies the selection, and a
  window shown another buffer keeps its selection's shape), and the
  minibuffer's cursor is exclusive. A view whose shape and state disagree,
  as a split made from a view in another state is, is put right by the
  next evil command, which always places the selection with the reported
  shape.
- **A committed text is inserted only where the report says the view takes
  text** ("Insert sessions").
- **The contract has a property for it** (`quietKeyKeepsReport`): a key
  that yields nothing leaves the report of its view as it was, after a
  strict prefix of a complete input and after the unbound key that resets
  it. The loop decides after every key whether a buffer's undo group stays
  open, and a key that ran no command must not open or end a session. It
  forbids a scheme that changes a view's cursor while an operator is
  pending, which Vim itself does (the open questions).
- **Set aside: the Vim state mirrored in the editor state's window.** It
  would be one fact in two places, kept in step by every command and by
  the rollback.
- **Set aside: the state's facts as arguments of the invocation.** The
  layout of a move's arguments is the grammar's, and a command run by name
  has no such arguments.

#### The test scheme

The simplest scheme there is, published for other modules' tests
(`TestScheme.scheme`) and not shipped:

- A binding is an `Invocation`: completing a sequence yields exactly what
  it is bound to. No `Command` type exists yet, and a command is named by
  its invocation.
- Its state is the pending keys and nothing else, so after a reset its
  state equals its initial state.
- An unbound key with nothing pending yields a self-insert invocation
  (`TestScheme.selfInsert`, with the character as its argument) when the
  key is printable: its logical key is a character, and none of control,
  alt and super is held. Which keys print is one rule for every scheme
  (`Key.printed?`, beside the scheme interface). The name of that
  invocation is the test scheme's own. The shipped self-insert is the Vim
  scheme's (`Vim.selfInsert`, under "Edits" below): it is yielded only in a
  Vim state that inserts text.

### The loop runs one scheme

Status: built (`lean/Editor/Loop.lean`, whose module docs have the detail;
pinned on the models by `ModelTest.dispatchChecks` and through the headless
host by `ConfigTest.dispatchChecks`). The hosts take the scheme as
a parameter; the executable runs the scheme its package set supplies, the
default package `evil`'s `Vim.Default.scheme` in the default set, and the
core's tests the test scheme.

- **One scheme for the editor.** The loop is given its scheme when it
  starts, and the scheme is fixed for the loop's life. The loop holds the
  scheme's state. One view differs from another by its active keymaps,
  which are already a function of the view in `step`, and by what the
  scheme keeps for each view (the Vim scheme's `current`).
- **A scheme is told when a view is closed.** The scheme interface has a
  notice, `closeView`: the scheme's state without what it kept for that
  view. It defaults to changing nothing. After a command that ran to its
  end, the loop tells both states of the scheme it keeps of each view the
  command closed, and the Vim scheme drops the view's entry from `current`
  (pinned by `ModelTest.schemeChecks`, `vimStateChecks` and
  `dispatchChecks`). A view's id is never used again
  (`lean/Editor/State.lean`), so an entry left behind could never have
  come to mean another view; the notice is so that the state does not
  grow with every view that was ever opened. A command that did not run to
  its end closed nothing, and the scheme is told nothing.
- **Why not one a view.** There is one keyboard, and a sequence begun in
  one view is one pending input ("Vim states": the pending edit is one for
  the scheme). A scheme for each view would need a table of states of
  different types and a rule for a prefix that is pending when the focus
  moves. No second scheme ships.
- **A terminal view** takes keys through its keymaps, which modes supply.
- **The minibuffer takes keys as the focused window**, through its
  buffer's mode, under the same scheme: there is no second path for keys.
  A scheme is told when the minibuffer's view opens, by a second notice
  beside `closeView`, `openMinibuffer`, and takes typed text there ("The
  minibuffer", under Modes).
- **The scheme is a parameter of the loop, not a field.** `InputScheme`
  has type-valued fields, so it is in `Type 1`, and a value that flows
  through `EditorM` or `IO` must be in `Type`. So the loop's type is
  `Loop scheme`, and its field for the scheme's state is of type
  `scheme.State`.
- **Which keys are stepped.** A key event is stepped when it is a press (a
  repeat is a press) and its key is not a modifier by itself. A release is
  not stepped. A modifier key by itself is not stepped either: a window
  reports the Shift press before `G`, and stepped it would be an unbound
  key that resets the `d` of `dG`. Which keys those are is one rule for
  every scheme (`Key.isModifier`, beside `Key.printed?`): a named key
  whose W3C `key` value is `Shift`, `Control`, `Alt`, `AltGraph`, `Meta`,
  `Super`, `Hyper`, `CapsLock`, `NumLock`, `ScrollLock`, `Fn`, `FnLock`,
  `Symbol` or `SymbolLock`.
- **The key is for the focused view**, the frame's. The event's text is not
  read: a scheme asks `Key.printed?`.
- **A command that fails after its key entered a state.** The loop keeps
  two states of the scheme: the one after the last key, and the last one in
  which nothing was pending. When the invocation a key yields does not run
  to its end (no such command, a refusal, an interrupt, a command that
  gives up or breaks off), the scheme goes
  back to the second: it is as it was before the first key of the
  sequence. When the invocation runs to its end, or a key yields nothing
  and leaves nothing pending, the second becomes the first.
  - For the Vim scheme this needs no change to the scheme or its
    interface. A failed `cw` leaves the view in the Vim state it was in, a
    failed edit is not the last change, and no prefix is left pending.
  - Keeping the state the key left would leave a view in insert state with
    nothing changed, and make a failed edit what dot repeat replays. Going
    back to the state before the key alone would leave the failed
    sequence's prefix pending.
  - Consequence: a key whose command is not registered echoes
    `<name>: no such command` and the view stays in the state it was in;
    and an operator whose motion fails (`cj` on the last line) gives up,
    or breaks off where the motion moved first (`c3b` that reaches an
    empty first line) or where a find or a search failed without moving
    (`cfz` on a line with no `z`, keeping the find), so the view is not left in insert state and the
    cancelled edit is not the last change ("Operators as built").
- **What a command is run with** (`Call`): the focused window and its
  buffer, the invocation's arguments unchanged, the keys that yielded
  it, which are what the scheme reported as pending before the last key,
  then that key's chord, and what the scheme reports of the focused view
  (`Call.report`, "What a scheme reports of a view"), in its state after
  the key. The count is one of the arguments, where the
  scheme laid it out ("Counts"); `Invocation` has no count field, so a
  command has one answer for its count.
- **The scene shows what the scheme reports of each view**: the view's
  cursor is the report's, and its status line is the report's fields and
  then its buffer's ([text-and-display.md](text-and-display.md),
  "Publishing").
- **The scene shows the pending keys**, as a key string
  (`Key.notations`): empty once a sequence completes and after an unbound
  key. The selected window's status line draws them, first on its right
  side, in the `pending-keys` segment (`ModeLine.pendingKeys`), written
  with the leader's own key (`SPC f`) and with counts, the register and an
  operator among them (`d 2`, `" a`); a row at rest is as it was.
- **A failure is said in the echo area** and the editor keeps running:
  `<name>: no such command`, `<name>: refused: <error>`,
  `<name>: interrupted`, or `<name>: <reason>` for a command that gave up
  or broke off with a reason. The echo is cleared when an invocation runs,
  and not by a key that yields nothing. What the command did is rolled
  back, but for a command that broke off, whose doings stay
  ([concurrency.md](concurrency.md), "Foreground: commands").

#### The key hints (built)

The keys that can follow a pending prefix are shown, after a delay, as a
list through the completion display, as which-key shows them:

- **The delay.** `keyHintDelay 250` in config's `setup` waits 250
  milliseconds; `keyHintDelay 0` shows them at once and
  `keyHintDelay .never` turns them off. A config that sets none has the
  editor's 500 (`Loop.keyHintDelay`), and a reload changes it. A value
  that is not a delay (`keyHintDelay 0.5`) does not elaborate, a delay
  over a minute is refused (`Completion.Keys.keyHintDelayTooLong`, which
  says to write `.never`), and so is setting it twice.
- **It runs from the start of a sequence, and the list then follows the
  walk.** The delay is armed when keys come to be able to follow, and not
  again while some still can: once the hints are shown, a further prefix
  (`SPC f`) lists its keys in the next scene. A sequence that completes,
  an unbound key that resets it, a command that fails and sends the
  scheme back to rest, and a prompt or a session at point that opens all
  withdraw the delay and close the hints (`Loop.armedHints`).
- **A reload mid-sequence reconciles them with no key typed.** The
  publish after an install is the same as a step's (`Loop.publishHinted`):
  a reload that sets `.never` closes hints shown and withdraws a wait; one
  that leaves them wanted keeps the wait, which still runs from the start
  of the sequence; and one that sets a delay again, with the prefix still
  pending, arms a new wait of the whole delay.
- **The delay is a wait on the job clock**, armed and withdrawn per step
  as completion at point's pause is (`Loop.Stepped.hintDelay`,
  `Headless.Running.delayHints`), not a spawned job: it prints nothing,
  takes no job id and no pool thread. When it fires, a step that runs no
  command makes the hints of its generation due
  (`Loop.keyHintsDue`, `EditorState.keyHintsDue`), so one that raced its
  withdrawal changes nothing.
- **The walk has no timeout.** The delay only shows the hints; the keys
  pending stay pending however long they wait (`Keymap.walk_unbound`,
  `walkOver_unbound` are untouched).
- **The `key` source and category.** The hints are the candidates of a
  source of the category `key` (`Completion.Keys.source`): the text is
  the key, the annotation the binding's description, or `+<name> (<count>)`
  for a named prefix and `+prefix (<count>)` for an unnamed one, and the
  kind `binding` or `prefix`. It has filtered already and is asked with no
  typed text, so typing walks the keymaps and never narrows the list. It
  is made per publish from the scheme's continuations and is not
  registered.
- **The display is the one chosen for `key`.** The list is shown by the
  display config chose for the category (`useDisplayFor "key" "<name>"`),
  the minibuffer display by default, as the candidate list's view: above
  the bottom row, with no input row, growing and never shrinking while
  the sequence is pending ([text-and-display.md](text-and-display.md),
  "The candidate list"). A float display is a configuration choice
  (`rdm:task/completion-float-displays`), not code here.
- **Closed while a prompt or a session at point is open**: the candidate
  list's place is theirs then.

Pinned by `ModelTest.keyHintSourceChecks`, `keyHintStateChecks`,
`keyHintLoopChecks`, `driverChecks`, `setupChecks` and the reload's
checks, and by `config-test`'s `keyHintChecks`, on the headless host with
the fake clock and the recorder.

#### A key capture (built)

A key capture takes every key of one view, ahead of the input scheme,
while that view is focused (`lean/Editor/KeyCapture.lean`). It is the one
mechanism the core adds for transients ("Transients (built)", below), and
it names no feature: the menu itself is a package pair.

- **Why the core.** Under the Vim scheme a key the active tier does not bind
  falls through to the Vim state's own tables (`Keymap.walkOver`, "Which
  keymaps a key is looked up in"), so a mode's keymap cannot refuse `j`: it
  would move the cursor in the menu. A mode binds roles, localleader
  suffixes and scheme-tuned keys, never plain letters for every scheme, and
  a prompt category's keymap holds only in the minibuffer. Emacs's transient
  does this with `overriding-terminal-local-map` and a catch-all that warns;
  here the catch-all is the core's echo message.
- **It holds invocations, not a scheme's binding**, so it names no scheme:
  each binding is a key sequence, as chords, and the invocation it runs.
  A package sets one on a view of its own (`ViewId.capture view label
  bindings`, refused as a value for a key string that is not keys, one that
  names none, and a view that is no window), and drops it with
  `releaseCapture`. The state holds at most one (`EditorState.capture`).
- **Walked by the loop before the scheme** (`Loop.key`, `Loop.captured`),
  and before the input method the editor runs ("Input methods"): while a
  capture holds for the focused view, no method composes the key and the
  scheme is not stepped, so
  its state stays at rest: no Vim state changes and no key hints show. A
  bound sequence runs its invocation with the capture's keys; a prefix of
  one is pending, and the scene's pending keys are the capture's
  (`Loop.pending`); any other key is said as `<keys>: not bound in
  <label>` (`KeyCapture.notBound`), and the capture stays. An unbound key
  resets what was pending, `Keymap.walk_unbound`'s reset, proved of the
  capture too (`KeyCapture.walk_unbound`).
- **Read lazily.** A capture holds only while it is the focused view's and
  that view is still a window of the frame (`EditorState.captureFor?`). So
  no close path needs a hook to drop it, and since a view's id is never
  used again, no later window inherits it. While a prompt asked from the
  captured view is focused, the capture does not hold, the minibuffer's
  view being no window of a tab; the focus comes back to the view when the
  prompt closes, and the capture holds again ("Opening and closing a prompt
  is no move", `lean/Editor/State.lean`).
- **Rolled back with the rest**: a command that sets one and then fails
  leaves the capture as it was.

Pinned by `ModelTest.keyCaptureChecks` (the walk), `stateChecks` and
`stateRequestChecks` (set, refused, released, and none once the view is
closed), `apiStateChecks` (`ViewId.capture`'s refusals) and
`keyCaptureLoopChecks` (in the loop: a global binding runs nothing and the
echo says so, a captured binding runs with its keys and the scheme stays at
rest, the pending keys shown, an unfocused view's capture not applying, a
failed command's capture rolled back, and the keys reaching the scheme once
the captured view is closed).

### Vocabulary

Status: motions, operators and text objects are built
(`lean/Editor/Vocabulary.lean`; the objects that ship are in "Text objects
as built").

Motions, operators and text objects are data in the core, separate from
any keymap. The grammar belongs to a scheme; the vocabulary belongs to
everyone. The delete operator and the word motion are the same two values
whether a scheme composes them as `dw`, as select-then-delete, or as one
`kill-word` command.

A motion, as built:

```lean
structure Vocabulary.From where
  head   : Nat                          -- where the cursor is
  count  : Option Nat := none           -- none is not a count of 1
  wanted : Option WantedColumn := none  -- the kept column, when it still holds
  rest   : Vocabulary.Rest := .anywhere -- the rule the caller rests the cursor by

structure Vocabulary.To where
  head    : Nat                          -- the raw target
  wanted  : Option WantedColumn := none  -- the column to keep with the new head
  unmoved : Option WantedColumn := wanted -- the one to keep if the cursor rests where it was
  failed  : Bool := false                -- the motion could not be made

inductive Vocabulary.Reach | exclusive | inclusive | lines

structure Vocabulary.Taken where         -- where a motion leads an operator
  head   : Nat
  reach  : Vocabulary.Reach
  failed : Bool := false

structure Vocabulary.Motion where
  name   : String
  target : TextId → Vocabulary.From → EditorM Vocabulary.To
  reach  : Vocabulary.Reach := .exclusive
  taken  : Bool → TextId → Vocabulary.From → EditorM Vocabulary.Taken  -- `target` with `reach`, by default
```

- **It is not the record this section first sketched** (a `Motion` with a
  line-wise flag and `target : Nat → Cursor → EditorM Cursor`). The name
  `Motion` is the text port's, for its motion primitives; there is no
  position type called `Cursor`, which is the scene's cursor shape and
  face; and a count of none must differ from 1, for `gg` and `G`.
- **A motion answers a raw target**: the position it leads to, not clamped
  to where a cursor may rest. Resting is a rule of the state, applied by
  the command ("Where a cursor rests"), and an operator needs the raw
  target: `dw` on the last word wants the text's end.
- **A motion asks the text, and the display where a column is the
  display's, and changes nothing.** Its target is a command (`EditorM`),
  since the command loop's phase 16: `j` and `k` ask the display for their
  column ("The wanted column"). Until then the type was `TextM`, and a
  motion could not edit the editor state or publish; that is now the
  entry's rule and not the type's. The fourteen entries that ask only the
  text are written over the text port and lift unchanged. Pinned by a
  motion written in a check that asks the display and is run by the move
  command (`evilMotionChecks`).
  - **Set aside: the motion stays `TextM` and the move command asks the
    display.** The motion would answer a line and a flag, and `To`,
    `Taken`, the move command and the operator command would each carry a
    protocol that only `j` and `k` use.
- **The wanted column goes in and comes out as data**: a motion is not
  handed the window. The command hands it the kept column when that still
  holds, and keeps what it hands back ("The wanted column").
- **`unmoved` is a field of its own** because a motion cannot tell that
  it did not move: `l` at a line's last character answers the line break,
  which normal state's resting rule brings back. Only the command knows
  where the cursor came to rest.
- **The table is compiled** (`Evil.motions`, fifty entries under the
  names the default tables bind; "Motions as built"). The move command is
  a function of the table it looks names up in (`Evil.move motions`), so
  the caller supplies the vocabulary. A name with no entry says
  `<name>: no such motion` in the echo area and moves nothing. A call
  that names no motion, which is the command run by its name or called
  with a first argument that is not a string, says
  `move: no motion named (expects a motion's name, then an optional count)`,
  so a malformed call is not taken for a misspelt name.
- **Config can name the table and its entries**: the set's config base
  brings `packages/evil/Evil/Motions.lean`, through the package's entry
  module, and that module names no registry. So a command
  of config's runs the move command over the vocabulary that ships, or
  over that vocabulary with motions of its own added
  (`Evil.move (Evil.motions.push mine)`), without registering anything
  (`EvilTest.Linked.evilChecks`).
- **Registering a motion from `setup`, as built (lsp-diagnostics-runner
  phase 7).** The core's `Vocabulary.Motion` is an extension point
  (`Editor/Vocabulary.lean`, "A motion may be contributed"): a package's
  or config's `setup` registers one with `Extension.add`, kept by owner and
  replaced as a set on a reload, and it is a choice by name, so config's
  motion of a package's name replaces the package's. Its keys are bound
  with `bindMotion keys motion (states) (desc)` (`Editor/Setup.lean`),
  which refuses a key string as `bindKey` does and no keys with
  `motionBoundToNoKeys`; the registry collects it as a `KeyBinding` with
  `motion` set, compared with every other binding for being bound twice and
  never a menu item's key equivalent. What such a key is bound to is the
  scheme's to say (`InputScheme.motion`, none by default, so under the test
  scheme the key is unbound); the Vim scheme binds it to `.mode (.motion
  name)` with no states, which holds where typing is not text, and
  `.within states (.motion name)` with some. The grammar reaches it as a
  plain `Bound.motion`, so the key takes a count, is a waiting operator's
  target and moves in the visual states with nothing new in the grammar.
  Evil's `move` and `operate` commands look a name up in
  `Evil.withContributed (← Extension.values Vocabulary.Motion)`: the
  contributed motions, the latest first, then `Evil.motions`, made when the
  command runs, so a reload's motions hold from the next key, `.` replays
  `d]d` as it replays `dw`, and a contributed motion of a compiled name
  (`word-forward`) runs in its place. A contributed motion may be anything
  a `Motion` says: any reach, a `taken` of its own, a jump, a count, a
  `said`, a failure that cancels an operator, a place elsewhere. **Not
  built:** binding a key to a motion that takes a character or a prompt
  (`Bound.charMotion`, `promptMotion`), contributing an operator or a text
  object, and a contributed motion on insert state's arrow keys, which keep
  `Evil.motions`. lsp's `]d [d ]e [e` are the first
  (`packages/lsp/Lsp/Diagnostics/Motions.lean`;
  [language-servers.md](language-servers.md), "Getting to diagnostics, as
  built"). Pinned by `ModelTest.vocabularyChecks` (the point),
  `ModelTest.setupChecks`, `ModelTest.registryChecks` and
  `ModelTest.schemeChecks` (the binding), `EvilTest.vimGrammarChecks`
  (what the Vim scheme binds such a key to and what the grammar makes of
  it) and `EvilTest.evilContributedChecks` (what evil's commands make of a
  contributed motion, typed alone, counted, wrapping with its `said`,
  failing, under each reach, in visual state, as a jump, repeated, in
  place of a compiled one).
- **A motion says how an operator takes it.** `reach` is one of three:
  up to its target (`exclusive`), through the cell at its target
  (`inclusive`), or the whole lines of both ends (`lines`). `taken` is
  where the motion leads when an operator waits for it, told whether the
  operator puts an insert in place of what it takes: it is `target` with
  `reach` unless the motion says another, which three do (the two word
  motions forward, and `^`). `failed` says the motion could not be made,
  as Vim fails one with nowhere to go; the move command does not read it,
  and an operator that waits for it is given up ("Operators as built").
  Two values could not say Vim's three kinds, and `w` under an operator is
  another walk than `w` alone, which is why this is not the line-wise flag
  first sketched.

An operator, as built:

```lean
inductive Vocabulary.Stretch             -- what an operator acts on
  | cells (extent : Extent) (reach : Vocabulary.Reach)
  | lines (first last : Nat)

structure Vocabulary.Operand where
  stretch  : Vocabulary.Stretch
  head     : Nat          -- the head it was called at
  rest     : Nat          -- where a yank leaves the cursor, before it is rested
  register : String       -- the register the call named
  before   : Selection    -- the selection from before the command
  motion   : Option String := none  -- the motion the operand was taken by

structure Vocabulary.Operator where
  name            : String
  replaces        : Bool := false   -- it puts an insert in place of what it takes
  linesOverBlanks : Bool := false   -- Vi's rule for a deletion over lines holds for it
  act             : Call → Vocabulary.Operand → EditorM Unit
```

- **One command composes an operator with what it acts on**:
  `Evil.operate operators motions`, a function of the two tables it looks
  names up in, as the move command is of one. The Vim scheme's grammar
  already compiles an operator over a motion, over lines and over a visual
  selection to an invocation of `operate` ("Edits"), so the scheme's side
  needed nothing. The command works the stretch out, by Vim's rules, and
  hands it to the operator ("Operators as built").
- **The two flags keep the command from matching on an operator's name.**
  `replaces` is how `cw` differs from `dw`: the motion is told it.
  `linesOverBlanks` is Vi's rule for `d`.
- **The table is compiled** (`Evil.operators`: `delete`, `change`, `yank`).
  Config can name it and call `Evil.operate` with tables of its own, as it
  calls `Evil.move` (`EvilTest.Linked.evilChecks`). Registering an operator
  from `setup` is not built, for the reason a motion's is not.
- **An operator's `act` is a command's body**, so the vocabulary imports
  the editor's port and the call. It still names no scheme and no key.
- **Set aside: one command for each operator.** The grammar yields one
  name, and the three share everything but what they do with a stretch.

### What stays in the core

- Keyboard macros, because they replay keys and work under any scheme.
- The command registry and `run`. Built: commands are registered by name
  and by owner (`Config.Registry`), by each package for the owner named
  after it when the host starts ([lean-runtime.md](lean-runtime.md),
  "Packages") and by config's `setup` for the owner
  `config`. The latest entry of a name is the one an invocation runs
  (`Config.State.command?`), and a reload appends config's after the
  packages', so config's command of a package's command's name runs in
  its place until a reload drops it, and the package's runs again.
- Key bindings, by owner in the same registry (`Registry.bindings`): a key
  sequence and a command name. A reload replaces config's and never a
  package's, so the packages' bindings run when config fails to load.
- Vocabulary. Motions and operators each have a type and a compiled table
  (`Evil.motions`, `Evil.operators`, "Vocabulary" above). Motions are also
  registered by owner at the extension point `Vocabulary.Motion` (entries
  replaced as a set, the latest of a name wins), with their keys bound by
  `bindMotion` ("Registering a motion from `setup`, as built"). Operators
  and text objects are not.
- The role set and the leader convention described under Modes, with each
  scheme's role table and leader as fields of the scheme.

### The pointer press (built)

Status: built by mouse support's phase 2 (`lean/Editor/Event.lean`, "The
pointer as a key"; `lean/Editor/Loop.lean`, "A pointer press").

- **A press of the primary button is a key**, the named key
  `<PrimaryPress>` (`NamedKey.primaryPress`), with the modifiers the
  pointer reports held (`Pointer.key?`), so `C-<PrimaryPress>` is a chord
  of its own. It is no W3C UI Events name, so no keyboard key is it, and it
  is no new kind of logical key: it never travels on the queue as a key.
  Key strings write and read it, so config binds it as any key
  (`bindKey "<PrimaryPress>" "<name>"`). Of the presses only the primary
  button's is a key; releases, drags and the other buttons are none. A
  wheel is two keys of its own ("The wheel (built)", below).
- **It is stepped for the window under the pointer**, not the focused one:
  that window's keymaps, the scheme's state of it, and its report. The
  invocation it yields runs with that window as its target (`Call.target`)
  and the position under the pointer (`Call.pressedAt`), guarded and
  rolled back as every command is. The position is not an argument: a
  scheme's layout of the arguments is its own.
- **The pixel is the floor of each coordinate**, the pixel whose box holds
  the point; a negative or NaN coordinate is in none. The position is the
  one under that pixel in the last scene (`Loop.hitAt`, over
  `Display.positionAt`).
- **The core focuses nothing and moves no cursor for a press**: the command
  bound to it does, as Emacs binds `down-mouse-1` to `mouse-set-point`.
  Another scheme binds it as it likes.
- **Dropped**: a press over no window (the tab bar's view, the candidate
  list's, the minibuffer's, a divider, outside the frame), on a window's
  status row, while a prompt is open, while a key capture holds for the
  focused view, while a restart hands the session over, and over a window
  whose text the last scene named no snapshot of or whose hit the display
  refuses. Each publishes a scene with nothing changed.
- **Whether a key is a press is the same for every scheme**
  (`Key.isPrimaryPress`, `lean/Editor/InputScheme.lean`), as whether it
  prints is.

### The wheel (built)

Status: built by mouse support's phase 3 (`lean/Editor/Event.lean`, "The
pointer as a key"; `lean/Editor/Loop.lean`, "A wheel").

- **A wheel is a key**, `<WheelDown>` when later rows come into view and
  `<WheelUp>` when earlier ones do (`NamedKey.wheelDown`,
  `NamedKey.wheelUp`), with the pointer's modifiers held, so
  `C-<WheelDown>` is a chord of its own, unbound by default. Neither is a
  W3C name nor a new kind of logical key. Config binds each direction on
  its own, as Emacs binds `wheel-down` and `wheel-up`.
- **The sign.** A delta is positive when the content moves right and down
  (`crates/editor-platform/src/lib.rs`), so a positive `y` is `<WheelUp>`
  and a negative one `<WheelDown>`. The OS has applied natural scrolling;
  nothing flips it. Only `y` is read: a horizontal delta turns nothing.
- **The rows.** A mouse's line delta is `round(|y| × rows per notch)` rows,
  at least one. A trackpad's pixel delta is added to a signed remainder
  the loop keeps per window (`Loop.wheel`), and the whole rows of the
  default face's line height (`EditorState.heights.text`, as the last
  publish had the display answer it) are turned; the pixels left are
  kept, and a reversal cancels against them (`WheelDelta.rows`).
- **The remainder** is input state, not editor state: no command reads it
  and rollback does not restore it. Every key event clears it, and so does
  every line delta.
- **Rows per notch** are config's (`wheelRows 1`, `lean/Editor/Setup.lean`),
  3 with none (`Loop.wheelRows`); a package may not set them, 0 and
  setting them twice are refused, and a reload changes them.
- **It is stepped for the window under the pointer**, its status row
  included (the mode line is the window's, as Emacs scrolls a window
  wheeled over its mode line); no position is resolved. The invocation
  runs with that window as its target and the rows in `Call.wheelRows`,
  guarded and rolled back.
- **The core scrolls nothing, focuses nothing and moves no cursor for a
  wheel**: the command bound to it does. Evil's pulls the cursor inside the
  scroll margin (`Scroll.pull`), so the follow before the next scene keeps
  the anchor it placed ("Scrolling as built", "The wheel").
- **Dropped**, as a press is: over no window, while a prompt is open, while
  a key capture holds for the focused view, while a restart hands the
  session over, and a wheel that turns no whole row.
- **Whether a key is a wheel's is the same for every scheme**
  (`Key.isWheel`), and a scheme that binds one reads its rows from the
  call, never from the key.

## The Vim scheme

Status: the grammar is built (`packages/evil/Evil/Vim.lean`, namespace
`Editor.Vim`), with the default states and bindings
(`packages/evil/Evil/Vim/Default.lean`). It is the grammar only: keys
in, an invocation out, in pure Lean on the scheme interface, checked with
no editor API. What its invocations run is evil (`packages/evil/Evil.lean`,
namespace `Editor.Evil`): Vim's states, motions and commands written on
the editor API, which name no key. Of evil, the motions, the four states
and the keys that enter and leave them, and typed text are built (the
sections from "The wanted column" to "Motions as built" below); what an
operator does to a text is not.

Keys are bound to parts of speech, not to opaque commands. The scheme's
`State` holds the count so far, the operator waiting for a motion, and the
prefix walked so far. One key is `Vim.parse`: the state it leaves, and what
the key parsed to, which is nothing, an `Edit`, or typed text. `Vim.step`
compiles that to an `Invocation`, and `Vim.scheme states` packages it as an
`InputScheme` over a registry of Vim states.

- **Operator-pending needs no separate keymap.** `w` is bound once, as a
  motion. Alone it moves; after `d` it supplies the range. A motion added
  later, by a mode or by config, works with every operator.
- **Dot-repeat is replaying data.** The last `Edit` that changes text is a
  value in the scheme's `State`.
- **Vim states** (normal, insert, visual) are records in a registry, like
  modes, so a state defined in config is not a special case.
- **A state's selection is a shape and ends.** The text store keeps a
  selection as ranges of two offsets with one shape, and says what a shape
  covers: insert state is an exclusive range with equal ends, normal state
  an inclusive one, and the three visual states inclusive, line and block.
  The table, and the cases at a line's last character, an empty line and
  the end of the buffer, are in
  [text-and-display.md](text-and-display.md) ("What a selection covers, and
  how evil maps onto it"). The scheme's own rules are not there: keeping
  the normal-state cursor off the line break ("Where a cursor rests"),
  `curswant` ("The wanted column") and the motions ("Motions as built"),
  which are below, and what an operator does with an extent, which is not
  built.

Keymaps are not indexed by Vim state in their types. That would need a
closed set of states, which conflicts with states being open.

### What a key is bound to

```lean
structure Operator where
  name    : String                  -- its vocabulary name
  changes : Bool := true            -- an edit with it changes text
  enters  : Option String := none   -- the Vim state the view is in after it

structure Command where
  name     : String                  -- the command's name, as the registry names it
  changes  : Bool := false
  enters   : Option String := none
  typed    : Option String := none   -- what it adds to the last change's typed text
  restarts : Option String := none   -- the command the last change restarts as after it

inductive Bound where
  | motion     (name : String)
  | charMotion (name : String)      -- a motion that takes the character the next key names
  | charCommand (command : Command) -- a command that takes the character the next key names
  | promptMotion (name label : String) -- a motion that takes a text typed in the minibuffer
  | operator   (operator : Operator)
  | composed   (operator : Operator) (over : Over) -- an operator and its target on one key: `D` is `d$`
  | textObject (name : String) (lines : Bool := false) -- lines: a line-wise object (`ip`, `ap`)
  | command    (command : Command)
  | register
  | repeat                          -- the repeat key: it yields the last change, to replay
  | mode       (bound : Bound)      -- a binding a mode contributes
```

- **Every part of speech is named by its vocabulary name**, a `String`, so
  the grammar needs no vocabulary entry to exist. An earlier sketch bound a
  key to a `Motion` value; a name replaces it, and the vocabulary is looked
  up when the invocation runs.
- **An operator and a command carry the two facts the grammar needs and
  cannot look up**: whether an edit with it changes text, and which Vim
  state the view is in afterwards. They are data on the binding, not a
  table of names in the scheme. So a state is entered by a command bound in
  a keymap, and `c` enters insert state the same way.
- **A motion needs only its name.** How an operator takes it is the
  vocabulary's, read when the edit runs.
- **`promptMotion`** is a motion that takes a text typed in the
  minibuffer: `/` and `?` ("Motions that ask", under the last change).
- **`charMotion`** is a motion that takes the character the next key names
  as its argument: `f`, `t`, `F` and `T`. The key is kept as typed, so it is
  pending alone, and it folds the count being typed as an operator does.
  The next key is read before counts and keymaps, as the key after the
  register prefix is: a key that prints names the character, a digit
  included, and `TAB` names a tab. It completes the move, or the operator
  waiting over the motion, with that argument. Any other key resets the
  edit begun, as `f<Escape>` does in Vim. `` ` `` and `'` are motions of
  this kind too: the character names a mark ("The jump list and marks").
- **`charCommand`** is a command that takes the character the next key
  names: `m`. It waits as `charMotion` does, and the character completes
  `Edit.run` with it as the argument, compiled first, before the count and
  the register. Typed while an operator waits it resets, as every
  command's key does, and it is the last change only if its command
  changes text (`m` changes none).
- **`composed`** is an operator and what it acts on, bound to one key:
  `D` is `d$`, `C` `c$`, `Y` `yy`, `S` `cc`, `s` `cl` and `X` `dh`. The key
  completes the very `Edit.operate` the two-key spelling completes, with
  the count and the register typed before it, so the count, the register,
  the last change, the state the operator enters and undo are the
  operator's, and no command is new. Over lines the count is the doubled
  operator's, 1 when none was typed, so `Y` is `yy` exactly. Typed while an
  operator waits it resets, as a command's key does (`d D` does nothing).
  `Over` is declared before `Bound` for it.
- **`register`** is the key that begins a register's name (`"`). See
  Registers.
- **`repeat`** is the repeat key (`.`). It is a part of speech and not a
  command's key, because the scheme cannot match on a command's name and a
  command cannot read the scheme: the key yields the last change, with the
  text typed in its insert session, for the command to replay ("The last
  change").

### Edits

```lean
inductive Over where
  | motion (name : String) (argument : Option String := none)
  | textObject (name : String) | lines | selection

inductive Edit where
  | move    (motion : String) (count : Option Nat) (argument : Option String := none)
  | operate (operator : Operator) (over : Over) (count : Option Nat) (register : Option String)
  | run     (command : Command) (count : Option Nat) (register : Option String)
            (argument : Option String := none)   -- the character a `charCommand` was given
  | replay  (change : Edit) (inserted : Option String)   -- the last change, and its typed text, editing keys' marks in it
```

The rules of the grammar:

- A motion alone is a `move`. After an operator it is the operator's
  target.
- A text object after an operator is its target. With no operator waiting,
  in a state where operators act on the selection, it is `Edit.select`,
  which sets the selection to the object and enters the state the record
  names for an object (`StateRecord.objectEnters`), or for an object bound
  line-wise (`Bound.textObject` with `lines`, `StateRecord.lineObjectEnters`);
  elsewhere it is dropped, and the input is reset. The binding's `lines`
  reaches no edit: `Over.textObject` is the object's name alone, and an
  operator takes the span's own reach.
- The operator that is waiting, typed again, acts on lines (`Over.lines`):
  `dd`. "Again" is by name: a different key bound to an operator of the
  waiting one's name doubles it too, which is how `g~~`, `guu` and `gUU`
  are the doubled `g~`, `gu` and `gU` (`Vim.Default.caseOperators`).
- A different operator, a command or the register prefix while an operator
  waits resets the input.
- An unbound key resets the input: no count, no operator, no register and
  no prefix are left. A reset keeps which Vim state each view is in and the
  last change.

An edit compiles to an invocation (`Edit.compile`), and the layout is the
scheme's one rule for it:

| Edit | Invocation |
|---|---|
| `move m c a` | `move`, with `[.str m, .nat c]`, or `[.str m, .str a, .nat c]` when the motion has an argument |
| `operate o over c r` | `operate`, with `[.str o.name, .str kind, .str name, .nat c, .str r]`. Kind and name are `motion` and the motion, `text-object` and the object, `lines` and `""`, `selection` and `""`. A motion's argument, when it has one, is a string right after its name: `[.str o.name, .str "motion", .str m, .str a, .nat c, .str r]` |
| `run cmd c r` | `cmd.name`, with `[.nat c, .str r]`, or `[.str a, .nat c, .str r]` when the command takes a character `a` (`charCommand`) |
| `replay change inserted overwrites` | `repeat`, with `[.bool session, .bool overwrites, .str text, .str command]` and then the change's own arguments: whether the change began an insert session, whether that session overwrote (the record of the state the change entered, `StateRecord.overwrites`), the text typed in it, and the command the change compiles to |

**A motion's argument, when it has one, is the string right after the
motion's name.** So the register stays the last argument of the `operate`
layout, which is the one thing dot repeat reads of a layout ("The last
change"), and a move and an operation over a motion carry the argument in
the same place. The move and operate commands read both layouts: a string
after the name is the argument, and a number the count.

The three command names are constants of the scheme (`Vim.moveCommand`,
`Vim.operateCommand`, `Vim.repeatCommand`), and so is the name typed text
runs (`Vim.selfInsertCommand`). The commands are registered with evil, not
here (`packages/evil/Evil/Compiled.lean`), and all four are built.

- **`pending` is every key of the edit begun**, as chords: counts, the
  register prefix and the operator included, so `d 2` after `d2`. The
  scheme contract requires a strict prefix to be reported key for key, and
  it is what Vim shows.
- **Typed text is a self-insert, and not an edit.** `Vim.selfInsert text`
  is the invocation `self-insert` with `[.str text]`. It is yielded for a
  key that is unbound and prints, typed with no edit begun, for a view
  whose Vim state inserts text; it leaves the scheme's state as it was. In
  any other state such a key yields nothing. An unbound key after a prefix
  is dropped with the prefix, in an inserting state too. The one thing of
  the state it changes is the text kept for the last change, when it is
  typed in the session that change began ("The last change"). In a state
  whose record overwrites (`StateRecord.overwrites`, replace state's) it
  is `Vim.overwrite text` instead, the invocation `replace-self-insert`
  (`Vim.overwriteCommand`) with `[.str text]` ("Replace state").
- **The command it runs is built** (`Evil.selfInsert`, registered under
  `self-insert`): it inserts its first argument, a string, at the head of
  each range of its target's selection, as one transaction that carries
  the selection before and after. What is typed in one insert session is
  one step of the history, which is the loop's rule and not the command's
  ("Insert sessions").

### Counts

- **In the scheme's state**: two fields. `digits` is the count being typed;
  `multiplier` is the product of the counts already completed. A key that
  is not a digit and goes on with the edit (an operator, the register
  prefix) folds `digits` into `multiplier`. The count of the edit is their
  product, with an absent one left out, and none when no digit was typed.
  So `2d3w` is 6, and a count in any position multiplies, with no slot for
  each position.
- **In an edit**: `count : Option Nat`. None is not 1: `G` and `gg` read a
  count as a line number, so `G` and `1G` differ.
- **In the invocation**: `.nat n`, with `.nat 0` for no count. A typed
  count is never 0, since a count cannot begin with `0`. `Argument` has no
  optional kind; whoever runs invocations may widen it.
- **The doubled operator** counts lines, so its edit always has a count:
  `dd` is 1, `3dd` is 3, `2d3d` is 6.
- **What a digit is**: a key whose chord is one digit character with no
  modifier, read as a count when no keymap prefix is being walked and the
  view's Vim state does not insert text. `0` is a digit only while a count
  is being typed; otherwise it is looked up like any key, so `0` can be
  bound to a motion. Digits are not bound in a keymap: the rule for `0`
  needs the count typed so far, which a keymap does not see.

### Registers

- **In the scheme's state**: `register`, the register named for the edit
  being typed, and `awaitsRegister`, set by the key bound to the register
  prefix until the next key names the register.
- **In an edit**: `register : Option String` on `operate` and `run`. A move
  carries none: a register typed before a motion is dropped when the motion
  completes.
- **In the invocation**: `.str name`, with `.str ""` when none was named,
  which is the unnamed register.
- **In a keymap**: `Bound.register`, a fifth thing a key can be bound to
  beside the four parts of speech. The key after it names the register by
  the text it prints; a key that prints nothing resets the input. The
  prefix is refused, and resets, after an operator and when a register is
  already named.
- Which registers exist and what they hold is not the scheme's: it is
  editor state, and built (`lean/Editor/State.lean`,
  `packages/evil/Evil/Registers.lean`):
  - **A register is a text and whether it is line-wise** (`Register`),
    kept by name in the editor state (`EditorState.Remembered.registers`), set by one
    state request (`setRegister`). So a command that sets one and then
    does not run to its end is rolled back to the register it had. The
    table is by name so that a named register is one more name and no new
    request.
  - **The unnamed register's name is the core's** (`Register.unnamedName`,
    `"`), and evil keeps its unnamed register under it (`Evil.unnamed`), so
    `p` puts a text another package's command set there, as acp's
    `agent-copy-code` does (pinned by `EvilTest.evilRegisterChecks`).
  - **The editor also keeps one kill ring**, newest first, of entries
    that are a `Register` and a label (`KillRing.Entry`, its `made`): what
    made the entry, in the pushing package's terms, which the core keeps
    and never reads, compares or branches on
    (`KillRing`, `lean/Editor/KillRing.lean`;
    `EditorState.Remembered.kills`), capped by config's `killRingMax`,
    120 with none (`KillRing.defaultMax`, Emacs's `kill-ring-max`). The
    core's operations are plain and decide no policy: push an entry
    (`pushKill`, dropping the oldest past the cap), add text to the newest
    entry at its start or end (`extendKill`), read an entry a number of
    steps back (`KillRing.entry?`), and move where yanking reads, wrapping
    (`rotateKills`). It is editor state, so a command that does not run to
    its end leaves it as it was.
  - **Evil feeds the ring**: every yank and deletion it stores
    (`Evil.store`) sets the unnamed register and pushes what it took
    onto the ring, labelled by what made it (`Evil.Made`: a yank, a
    numbered deletion, a small deletion, a one-line deletion that is
    both, or a store naming a letter that none of `"0`, `"1` to `"9` and
    `"-` read, `named`), an empty text included, so the unnamed register
    and the newest entry agree after a store, but for one naming an
    uppercase letter onto a register that held a text: the unnamed
    register then holds the whole appended register and the newest entry
    what was taken (below). A put pushes nothing, and neither
    does the visual Paste (`Evil.replace`). Labels that are not evil's (a
    kill another package pushes, the empty label) are read by none of the
    registers below.
  - **The kill commands feed the ring too** (the default package
    `kill-ring`, `packages/kill-ring/KillRing.lean`): `kill-line`,
    `kill-region` and `kill-ring-save`, after Emacs's, under the names
    `kill-ring-api` declares. A kill pushes an entry labelled
    `kill-ring.kill`, which none of evil's registers reads, character-wise
    unless it killed whole lines (a line-shaped region, whose text then
    ends in the buffer's line ending). A line-shaped region is whole lines
    by the core's rule (`TextId.wholeLines`, `lean/Editor/Text.lean`,
    "Whole lines"), the one evil's line-wise operators read, so
    `kill-region` and `Vd` delete and take the same bytes, a CRLF buffer's
    last line included. A kill that directly follows a kill, the last
    command being one of `KillRingApi.kills`, adds to the newest entry
    instead, as Emacs's `kill-append` does: at its end when it deleted
    forward (`kill-line`, a region whose head is after its anchor), at its
    start when it deleted backward. Only the last command's name is read,
    so neither evil's own deletions nor a yank are kills, and a kill run
    through the command prompt never appends, since the prompt's own steps
    are the last command. `kill-region` and `kill-ring-save` read the
    selection as the scheme reports it: in a visual state, or for a scheme
    without states a non-empty exclusive range; anywhere else they give up
    with `no region is selected`. A command cannot end a scheme's state,
    so, run by name in a visual state, `kill-region` leaves the view in
    that state on a collapsed selection, and `kill-ring-save` leaves it in
    that state with the selection unchanged. A kill then writes the
    newest entry to the clipboard, noted, as its last request
    (`KillCommands.syncKill`): the whole entry after an append, so two
    `C-k` in a row leave the line and its line break there. The edit
    comes first, then the ring, then the clipboard, so a kill interrupted
    or given up writes nothing, and one that wrote ran to its end, the
    rule evil's clipboard writes follow (below).
  - **`yank` and `yank-pop` read it back** (the same package, under
    `kill-ring-api`'s names, which are no kills; evil's insert state binds
    `C-y` and `M-y`). `yank` inserts the entry yanking reads
    (`KillRing.yanked?`, Emacs's `(current-kill 0)`) at the head of the
    primary range, the bar after it, and moves nothing; a push or an
    extension sets yanking back to the newest entry, so after `C-y M-y`
    and no kill a `C-y` inserts the entry the pop left it at. Each records
    where its text is as a value the package keeps on the buffer
    (`kill-ring-yanked`, `KillCommands.Yanked`: the view, the text's
    revision after the edit and the range), its own data, rolled back with
    a command that does not run to its end. `yank-pop` runs only when the
    last command is `yank` or `yank-pop`, and otherwise gives up with
    `previous command was not a yank`, changing nothing; it uses the record
    only when it is the call's view's and of the text as it is now, and
    otherwise gives up with `the yanked text has changed since the yank`
    (a job's edit between the two, which sets no last command, is the
    case). It moves yanking one entry older (`rotateKills 1`), wrapping
    from the oldest to the newest, and replaces the range with that entry
    between two undo boundaries, so each `M-y` is an undo step of its own
    and one undo puts back the entry before. On an empty ring `yank` gives
    up with `kill ring is empty`. A line-wise entry is inserted as its
    text at the bar, as Emacs inserts any text. Before it reads the
    ring, `yank` takes in a foreign clipboard text (`KillCommands.takeIn`):
    it reads the clipboard, noted, and a text that is not empty and is not
    the one the clipboard note holds, what the editor last wrote there or
    took in, is pushed as a character-wise entry labelled
    `kill-ring.clipboard` and noted held, so it is inserted and never
    taken in twice. A clipboard text another program wrote is taken in on
    `C-y` even when an evil deletion or yank was pushed after it was
    copied, because evil's `d`, `y`, `x` and `c` do not write the
    clipboard unless they name `"+`; `M-y` then reaches the deletion (a
    departure, kept since the editor cannot tell which came first without
    watching the clipboard). `yank-pop` reads no clipboard. With a clipboard that
    cannot be reached both go on with the ring alone, and the echo area
    says so once, until a noted request is answered again. The departures (no prefix
    argument, no following an edit between yank and pop, only the primary
    range) are in the module docs of `packages/kill-ring/KillRing.lean`.
  - **The loop records the last command that ran to its end**
    (`EditorState.lastCommand`, its name and arguments; `Loop.run`), which
    yank-pop and appending kills read to know what ran just before. A
    command that was rolled back or broke off, a job's delivered command
    and a command run inside another record none.
  - **The names evil knows**: the empty name, which is a call that named
    none, and `"`, which are the unnamed register; `+`, the system
    clipboard; the name a command names the clipboard by when it
    writes it itself (below); and, as built, `"0`, `"1` to `"9` and `"-`,
    read off the kill ring by label (`Evil.lastYank?`,
    `Evil.numberedEntry?`, `Evil.smallDelete?`), and the named registers
    `"a` to `"z`, with `"A` to `"Z` appending (below). Any other name
    (`"!`, `"*`, `"_`, `"=`, `"10`, a letter outside ASCII) gives the
    command up (`Evil.noRegister`), before anything is taken.
  - **`"a` to `"z` and `"A` to `"Z`** are built (`Evil.Named.letter`),
    kept in the editor state under the lowercase letter
    (`Evil.letterRegister`). A lowercase letter replaces its register; an
    uppercase one appends to its lowercase letter's, and onto one never
    set sets it, by Vim's rule (`Evil.appendRegister`): two
    character-wise texts join with nothing between, and when either is
    line-wise the result is line-wise, the old lines then the new, each
    side taken as whole lines. The unnamed register holds the whole letter
    register after the store, as Vim's points to the register last
    written, so after `"ayy`, `j`, `"Ayy`, `p` puts both lines. The ring
    gets what was taken, labelled by `Evil.Made.forLetter`: a named yank
    is not `"0` and a named small deletion not `"-`, both `named`, and a
    numbered deletion is still `"1` (`:help quote0`, `quote1`, `quote-`).
    A put from a letter never set, or holding the empty text, gives up
    with Vim's `E353: Nothing in register a` (`Evil.nothingInRegister`),
    naming the register as typed. Naming a letter never writes the
    clipboard. Pinned by `EvilTest.evilRegisterChecks` and the fixtures
    `packages/evil/tests/headless/registers/named-script`,
    `append-script` and `unset-script`.
  - **`"0` is the newest yank, `"1` to `"9` the newest numbered
    deletions, newest first, and `"-` the newest small deletion**, by
    Vim's numbering rule (`Evil.deletionMade`, `:help quote1`): a deletion
    or change is numbered when it is line-wise, holds a line feed, or was
    made with one of the motions Vim lists (`Evil.numberingMotions`, the
    names `%`, `(`, `)`, `` ` ``, `/`, `?`, `n`, `N`, `{` and `}` are bound
    to), which the operator reads as `Vocabulary.Operand.motion`; small
    when it is within one line; both for a one-line deletion with a listed
    motion. Recorded departures from Vim: a yank or deletion naming `"0`,
    `"1` to `"9` or `"-` acts as one naming no register (Vim writes the
    named register); a store naming `"+` is on the ring too, so `"+yw` is
    also `"0` and `"+dd` also `"1`; and a numbered register past the
    ring's cap is gone; and only a letter register says E353 when it has
    nothing to put, the unnamed register, `"0`, `"1` to `"9`, `"-` and
    the clipboard saying `Evil.nothingToPut` (Vim says E353 for them too).
    Dot repeat stepping `"1p` to `"2p` is not built.
  - **Every yank and every deletion sets the unnamed register**, whatever
    register was named, as Vim's does, and pushes onto the kill ring
    (above).
  - **The clipboard is a port** (`lean/Editor/Clipboard.lean`): two
    requests, read and write, each refused as a value (`unavailable`), a
    pure model, and a contract every implementation runs. It is a sub-port
    of the editor's port ([lean-runtime.md](lean-runtime.md), "The editor's
    port is a composite"). The adapter to a window system's clipboard is
    the display pipeline's. A host with no window keeps a clipboard of its
    own, a cell of the process that answers with the model's rule
    (`lean/Editor/Clipboard/InProcess.lean`), as it has a display
    recorder.
  - **The editor notes its own clipboard requests** (`ClipboardNote`,
    `EditorState.Remembered.clipboard`; `lean/Editor/Api.lean`, "The
    clipboard note"): the text the clipboard held when the editor last
    wrote it or took it in, and whether the last noted request was
    refused. The notes are state requests after the port request, so they
    are rolled back with the command while the clipboard keeps what was
    written, and the core reads them never. Evil's `"+` writes and reads
    are noted (`Clipboard.writeNoted`, `readNoted`), so the kill
    commands' `C-y` reads a text `"+y` wrote as the editor's own and does
    not take it in; evil itself reads no note, and says a refused request
    every time.
  - **A write of the clipboard is not rolled back, so evil writes last.**
    The clipboard is outside the editor. A command that names it edits,
    places its cursor, and then stores, and the write is its last
    request: the guard stops a command before a request and never after
    its last, so a command that wrote the clipboard ran to its end
    ([concurrency.md](concurrency.md), "Foreground: commands"). A write
    that is refused is said in the echo area, and the text is in the
    unnamed register. A yank that took no cell writes nothing.
  - **A command that goes on after a store has the write kept for it.**
    Dot repeat's replay of a change that began an insert session
    (`"+cw`, text, escape, then `.`) inserts the typed text and leaves
    the insert after the change, so the change's store is not the
    replay's last request: an interrupt or a refusal after it would roll
    the text back with the clipboard already written. The replay runs
    such a change under another name for the clipboard
    (`Evil.clipboardLater`, which no key types): a store under it sets
    the unnamed register, keeps the same register under that name in the
    editor state, and asks the clipboard nothing. Once the insert is
    left, the replay writes what was kept (`Evil.writeKept`), as its
    last request. What is kept is editor state, so it is rolled back
    with the command; it is kept apart from the unnamed register so that
    a change that stored nothing writes nothing, and one that stored the
    text the unnamed register already held writes it. Pinned by
    `evilRepeatChecks`, with an interrupt placed before each request of
    a replay in turn.
  - **A text read from the clipboard is line-wise when it ends in a line
    feed**: the clipboard holds a text and no flag.
  - **`p` and `P`** put the register the call names ("Operators as
    built").
- Consequence for the scheme contract: after the register prefix every
  printable key goes on with the input, so the key the Vim scheme gives the
  contract as unbound is a named key.

### The visual selection

- **Not in the scheme's state.** The selection is the view's selection
  marker in the text store, with the shape of the view's Vim state (the
  bullet above). The scheme's state holds only which Vim state each view
  is in.
- **In an edit**: the target `Over.selection`. A state's record says
  whether operators act on the selection (`operatesOnSelection`). In such a
  state an operator key completes an edit at once, `operate o .selection
  count register`, and waits for no motion.
- An edit over the selection ends it: the view enters the state the
  operator names (`c` names insert), or the registry's initial state when
  it names none.
- A motion in a visual state is the same `move` edit as in normal state.
  That it extends the selection is the command's, when the edit runs: the
  move command keeps the range's anchor where the scheme reports the view
  as selecting, and moves the head alone.
- A text object in a visual state is the edit `select o count`
  (`Edit.select`), which compiles to `select-object` and is never the last
  change. The command sets the selection to the object, charwise, and the
  view enters the state the record names for an object
  (`StateRecord.objectEnters`): `visual-line` names `visual`, so `V i w`
  is in `v` ("Text objects as built"). A line-wise object (`ip`, `ap`)
  sets it line-wise, and the view enters the state the record names for
  one (`StateRecord.lineObjectEnters`): `visual` names `visual-line`, so
  `v i p` is in `V`.

**How entering and leaving a visual state changes the selection.**
Decided 2026-11-14 and built, by the command loop's phase 11
(`Evil.enter`, `packages/evil/Evil.lean`; pinned by
`EvilTest.evilStateChecks`). It is the entering rule of "Vim states",
read for the three keys:

- **`v` in normal state changes nothing but the view's state.** The
  selection is already one inclusive range with equal ends, on the cell
  under the cursor. The next motion moves its head and keeps its anchor,
  because the state is one whose operators act on the selection.
- **`V` gives the same two ends the line shape.** The ends are not moved
  to the lines' starts and ends: what a line-shaped range covers is the
  text store's answer, so the columns survive leaving the state, and
  `V` then `v` selects from the first column the cursor was in.
- **`v` in `visual-line` and `V` in `visual` change the shape and keep
  both ends.**
- **`<Escape>`, and the state's own key typed again, collapse the
  selection onto its head**, as one inclusive range with equal ends, which
  is then put where normal state lets a cursor rest ("Where a cursor
  rests").
- **The scene shows it with no further rule**: a view's selection in the
  scene is its window's selection marker, which carries its ranges and its
  shape, and what the ranges cover is the text store's answer. After `v`
  and a motion it is one inclusive range from the starting cell to the
  target cell; after `V` and a motion one line-shaped range that covers
  every line from the starting line to the target line.

### Vim states

```lean
structure StateRecord where
  name                : String
  keymaps             : List (Keymap Bound) := []
  cursor              : CursorShape := .block
  insertsText         : Bool := false   -- an unbound printable key is text, and a digit is not a count
  overwrites          : Bool := false   -- typed text overwrites (replace state), and a replay of a change entering it does
  operatesOnSelection : Bool := false   -- an operator acts on the selection at once
  shape               : Shape := .inclusive  -- the shape of the view's selection
  objectEnters        : Option String := none  -- the state a text object enters
  lineObjectEnters    : Option String := none  -- the state a line-wise text object (`ip`, `ap`) enters

structure States where
  initial    : StateRecord
  others     : List StateRecord := []
  minibuffer : Option String := none      -- the state the minibuffer's view is put in
```

- **The registry always has an initial record**, so looking a state up is
  total (`States.get`), and registering a record replaces one of the same
  name, the initial one included (`States.register`).
- **What the grammar must know of a state is data on its record**, never a
  match on its name, so a state that a test or config registers is not a
  special case. A digit is text exactly where typing is text, so one field
  says both.
- **The scheme is a function of the registry**: `Vim.scheme states` is an
  `InputScheme`. The registry is a value; a reload that changes it builds
  the scheme again, and the scheme's state type does not change.
  Registering a state from `setup` is not built.

**A state's record says the shape of its selection, and entering a state
reshapes the selection by that record.** Decided 2026-11-14 and built, by
the command loop's phase 11 (`StateRecord.shape` and `State.report`,
`packages/evil/Evil/Vim.lean`; `Evil.enter`, `packages/evil/Evil.lean`;
pinned by `vimRegistryChecks`, `vimStateChecks` and `vimDefaultChecks` for
the record and the report, and by `evilStateChecks` and `evilInsertChecks`
for the rule).

- **The record has `shape : Shape := .inclusive`.** The defaults:
  `normal` and `visual` inclusive, `visual-line` line, `insert`, `replace`
  and `minibuffer` exclusive, which is the table
  [text-and-display.md](text-and-display.md) has ("What a selection covers,
  and how evil maps onto it").
- **The entering rule is one for every state**, run by the command the
  entering key names:
  1. The selection takes the record's shape.
  2. Its two ends are kept when the state is one whose operators act on
     the selection (`operatesOnSelection`: the visual states). Otherwise it
     is collapsed onto its head.
  3. When the selection was exclusive and the new shape is not (an insert
     session ends), the head first steps back one cell, and stays where it
     is at the start of its line. This is Vim's escape.
  4. The head is then put where the state lets it rest ("Where a cursor
     rests").
  The anchor, where it is kept, is put where the state lets a cursor rest
  too. Once the selection is collapsed the window keeps no wanted column,
  as Vim's escape resets it ("The wanted column").
- **No command matches a state's name.** The commands that enter `normal`,
  `visual` and `visual-line` are one function (`Evil.enter`), which reads
  the record's facts from the scheme's report of the view ("What a scheme
  reports of a view"). A state that config registers with the block shape
  would be entered by the same function. The four commands that begin an
  insert are that function with the head moved first (`Evil.enterAt`,
  "Insert state").
- **No second field for "a motion extends the selection".** A state whose
  operators act on the selection is a state in which the selection is the
  user's to grow. One field says both, as `insertsText` says both "typing
  is text" and "a digit is not a count".
- **The scheme reports the record**, because nothing outside the scheme
  can read one: the record's cursor shape in the face `cursor.` followed
  by the state's name (`cursor.normal`, `cursor.insert`, `cursor.replace`,
  `cursor.visual`, `cursor.visual-line`, `cursor.minibuffer`), one status field with the
  state's name in capitals in the face `mode-line.state.` followed by the
  state's name (`NORMAL` in `mode-line.state.normal`, `Vim.stateFace`),
  the record's shape, `selecting` from `operatesOnSelection`, and
  `session` and `takesText` both from `insertsText`. The mode line's
  `state` segment draws that field as its badge
  ([text-and-display.md](text-and-display.md), "The scene", as built;
  `lean/Editor/ModeLine.lean`), on the selected window only. So the
  scene's cursor shape and the badge change when the state changes, and
  a view's status line under the Vim scheme on the scratch buffer reads
  `mode-line.state.normal "NORMAL" +8, mode-line.buffer "scratch" +4 |
  mode-line.secondary "1:1" +4, mode-line.secondary "All" +4`.
- **If a state ever needs `selecting`, `session` and `takesText` apart**
  from the two fields they are read off, each becomes a field of the
  record, and the report does not change.

**Where the current Vim state is held**: in the scheme's state, one entry a
view. `current : List (ViewId × String)` is the name of the Vim state of
each view that is not in the registry's initial state. A view with no entry
is in the initial state, and entering the initial state removes the entry,
so the state after a reset in a fresh view equals the scheme's initial
state.

- **In the scheme's state and not in the editor state's window**: `step` is
  pure, and it is the only thing that sees the key that enters a state.
  Held in the editor state, the next key could not be looked up in the new
  state's keymaps without the editor API, and the grammar is tested without
  it.
- **By view and not one for the scheme**: the selection is the window's,
  and its shape must agree with the Vim state, so two windows cannot share
  one. `step` is already given the view.
- **The pending edit and the last change are one for the scheme**, not one
  a view: there is one keyboard. A key for another view goes on with the
  pending edit, and is looked up in the keymaps of its own view and that
  view's state.
- **A name the registry does not have is the initial state**, when it is
  read and when a command enters it, so a registry that loses a state
  strands no view.
- **The minibuffer's view enters the state the registry names for it**
  (`States.minibuffer`), when the scheme is told the view is the
  minibuffer's, and its entry is dropped when the view is closed ("The
  minibuffer", under Modes). With none named the view stays in the initial
  state, where a key that prints is no text, which the scheme contract
  reports.
- **A record has no equality.** It holds keymaps, and a keymap derives
  none, so neither `StateRecord` nor `States` does. The scheme's `State`
  holds names and edits only and has a decidable equality. A check compares
  two records by their fields.
- The scene's cursor shape and status field read the view's state through
  the scheme's report of the view (`Vim.State.report`), which the loop
  asks for when it makes a scene.

### Which keymaps a key is looked up in

For a key for a view whose Vim state has the record `record`, the walk runs
over `maps view` over `record.keymaps` (`Keymap.walkOver`): the active
keymaps passed to `step` are the specific tier, in their own order, and the
state's the defaults. **While an operator waits it runs over `maps view`
over `record.pending`** when the record has pending
keymaps (`StateRecord.pending`, Vim's Operator-pending mode), and over the
state's own otherwise. Normal state's pending keymaps are its own without
`normalCommands` and with `objects` first, so `i` and `a`, which begin an
insert alone, begin a text object after an operator; every other command
key resets there as an unbound key does, which is what it did as a
command.

- **The active keymaps are the specific ones** (the view's modes, the
  user's config) and the state's are the scheme's defaults. A specific
  binding must be able to replace a default, as a mode's role key such as
  `j` in a list buffer has to.
- **It is one walk over two tiers** (`Keymap.walkOver`, "Lookup through a
  list of keymaps" above), so prefixes merge across both lists, and a part
  of speech bound in an active keymap is the same to the grammar as one
  bound in a state's keymap. That is what makes a motion bound after the
  scheme was built work after every operator with no further binding.
- **An active prefix shadows a state's binding of the same keys.** Where
  the active keymaps bind a sequence beginning with keys the state binds
  exactly, the keys are pending and the state's binding is not reached.
  Insert state binds `C-w` to Vim's word delete; a config that binds
  `C-w l` with `bindKey` makes `C-w` a prefix in insert state too, so
  `C-w l` runs its command there and the word delete is not reached. A
  config that binds nothing under `C-w` keeps the word delete. So which
  of the two insert state's `C-w` does is a matter of the bindings a
  config defines, with no switch of its own.
- **Consequence**: an active keymap's binding holds in every Vim state,
  insert included, except a mode's, one under the leader and one given
  states (below); a mode's role key holds in neither insert nor the
  visual states. A binding meant for one state belongs in that state's
  keymaps, or is bound with `states :=`.
- **Where a binding holds is one predicate** (built), `Bound.holdsIn` of
  the record of the view's state. `Vim.parse` leaves the bindings that do
  not hold out of the active keymaps, for every state, through
  `Keymap.filter`, which keeps the bindings a predicate keeps, so the keys
  are walked on to the state's own keymaps.
- **A mode's keys hold only where typing is not text** (built). Without
  that, a buffer whose mode fills a role on `j`, or has a suffix under
  `SPC m`, could not have `j` or a space typed in insert state. Every key a
  mode binds (a role, a suffix) is bound to what the scheme says a mode's
  key is bound to (`InputScheme.modeCommand`, which is `command` unless a
  scheme says otherwise). The Vim scheme's is `Bound.mode (.command { name })`:
  a constructor, "a binding a mode contributes", which the grammar reaches
  as what it wraps, so a mode's motion moves and is an operator's target.
  `.mode` does not hold for a view whose state's record has `insertsText`,
  the field that already says "typing is text" (and "a digit is not a
  count"). A mode's hand-tuned keys for the scheme are bound with
  `modeCommand` too ("Hand-tuned keys"), so they follow the same rule.
- **A mode's role keys hold only where typing is not text and no selection
  is extended** (built; task agent-conversation-visual-selection). A role's
  key is one a state binds too: the Vim table puts `next-item` and
  `previous-item` on `j` and `k`, the line motions. Bound with
  `modeCommand`, a list buffer's `j` ran its command in visual state too,
  so `v j` moved the cursor to the next item and dropped the anchor, and
  code could not be selected by lines in an agent conversation. A role is
  bound to `InputScheme.roleCommand` (`command` by default; `Mode.keymaps`),
  the Vim scheme's `Bound.role (.command { name })`, which holds only where
  the state's record has neither `insertsText` nor `operatesOnSelection`.
  In visual and visual-line, `j`, `k`, `RET`, `TAB`, `m`, `q` and `g r` are
  the state's own keys, as evil-collection binds list-buffer keys in normal
  state only. A suffix under the localleader and a hand-tuned key stay
  `.mode`, so `SPC m …` still runs in visual state. An operator waits in
  normal state, so after `d` a role's key is what a mode's command is
  there (the edit is dropped), not the motion. The scheme contract holds
  `roleCommand` to `roleCommandRuns`.
- **Config's bindings under the leader follow the mode rule** (built). The
  registry binds a binding whose keys, once expanded, begin with the leader
  or the localleader in force to `modeCommand` (`Registry.keymap`), so
  under the Vim scheme `SPC` is still a space in insert state while a config
  binds keys under `<leader>`. Any other binding from config's `bindKey`
  still holds in every state.
- **A binding given states holds only there** (built). `bindKey … (states
  := [.insert])` is bound to `InputScheme.stateCommand`, the Vim scheme's
  `Bound.within states (.command { name })`, which holds only in a state
  whose record's name is one of `states`, whatever the leader rule would
  say, and which the grammar reaches as what it wraps.
- **The key hints are listed from the same tiers** (built).
  `Vim.State.tiers` is the pair `parse` walks, the active keymaps filtered
  by `Bound.holdsIn` over the state's own or pending keymaps, and
  `Vim.State.continuations` lists from it (`Keymap.continuationsOver`), so
  the hints cannot drift from the walk. After an operator they come from
  the pending keymaps. A count, the register prefix or an operator alone
  lists nothing: none is a keymap prefix (`State.walked` is empty).
- **The bindings that run a command are listed from the same tiers**
  (built). `Vim.State.keyBindings` takes `Keymap.reachableOver` of
  `State.tiers` for the view's state with nothing pending, and keeps the
  bindings `Bound.commandName?` names: `.command`, and a `.mode`,
  `.role` or `.within` binding of one. Motions, operators, text objects, the
  register prefix and the repeat key are parts of an edit and run no
  command alone, so they are left out, as is a sequence whose first key
  the state would read as a count digit, which typing cannot reach. A
  mode's binding is not listed where typing is text, since `holdsIn`
  filters it out of the active tier.

### Motions that ask

Status: built, by the daily-driver floor's phase 3
(`packages/evil/Evil/Vim.lean`, "Motions that ask"; pinned by
`vimGrammarChecks` and `evilSearchChecks`).

`/` and `?` are `Bound.promptMotion`: their argument is a pattern typed in
the minibuffer, and a prompt is answered later, so the edit cannot complete
at the key.

1. **At the key** the grammar records the edit that waits
   (`State.asking`: the view, the motion, the operator waiting, the count
   and the register typed), resets the edit begun so the minibuffer's keys
   parse afresh, and yields `minibuffer-ask` with the label (`/` or `?`).
   Nothing is the last change and no state is entered.
2. **`minibuffer-ask`** opens a prompt with that label whose continuation is
   the reserved name `InputScheme.answerName`.
3. **On accept** the loop hands the answer to the scheme
   (`InputScheme.answered`), which completes the waiting edit with the
   answer as the motion's argument, by the rule a key completes one by
   (`State.finish`, for the asking view). So `c/foo RET` enters insert
   state, `.` after `d/foo RET` replays `d/foo` with `foo` (Vim's redo
   buffer holds `d/foo\r`), and a count and a register typed before `/`
   are kept.
4. **Cancel.** `<Escape>` in the minibuffer closes it with no answer. The
   edit waiting is dropped at the next key for a view other than the
   minibuffer's, which the scheme is told when the prompt opens
   (`openMinibuffer`). It is not dropped when the minibuffer's view closes:
   the accept command closes it one step before the answer arrives. A
   reset keeps it. So `d/<Escape>` changes nothing and is no change, as in
   Vim.

In the minibuffer `/` is typed text, as any key that prints is there.

### The last change

`lastChange : Option Edit` in the scheme's state is the last edit that
changed text, as a value: what dot repeat replays.

- An edit replaces it when it changes text: an `operate` whose operator
  has `changes`, a `run` whose command has it, and never a move. So `d2w`
  is the last change, and `w` and `yw` after it leave it as it was.
- A reset keeps it, and so does entering a state. Typed text is not an
  edit and does not replace it.
- It is one for the scheme, not one a view.

**The text typed in the insert session the last change began is kept with
it** (`State.inserted`, and `State.recording`, the view it is being kept
for). Typed text is no edit, so the change alone would not hold it.

- An edit that changes text and enters a state where typing is text sets
  `inserted` to the empty text and `recording` to the key's view. Any
  other edit that changes text sets both to none.
- Text typed in the recording view is added. Text typed in another view,
  the minibuffer's included, is not.
- **A command that changes no text adds what its binding says**
  (`Command.typed`), run in the recording view: insert state's
  `<Backspace>` and `C-w` add the backspace character and `CTRL-W`, so the
  replay runs them again ("Insert state").
- **A command may say what it typed in place of typed text**
  (`EditorState.retyped`, `retype`, `lean/Editor/Api.lean`): backspace
  characters for the cells it removed, then what it inserted. Once the
  command has run to its end the loop tells the scheme each as a committed
  text (`Loop.ranInto`), on both its states, so it is added as typed text
  is; a command that does not run to its end tells nothing. `RET` and
  `TAB` say a line feed and what `TAB` inserted (a tab, or the spaces to
  the next stop of the buffer's indent unit) when they typed it, and a preview of
  completion at point says backspaces for the region and the candidate's
  text, so `.` after `a h e C-n C-n RET <Escape>` inserts what that insert
  left, as Vim's redo buffer holds a completion ("Completion at point").
- **A command can restart the last change** (`Command.restarts`, insert
  state's arrow keys): run in the recording view, it leaves a restart
  waiting (`State.restart`), the command it names as a change that enters
  the view's Vim state, with no count. The next text added in the recording
  view makes that the last change, with that text alone kept for it. Ending
  the recording drops the restart, so with nothing typed after the key the
  last change is as it was. This is Vim's `stop_arrow`, which starts the
  redo again as `i` at the first key after an arrow key.
- **A committed text is typed text here too.** No key printed it, so the
  scheme's `step` never sees it: the scheme interface has a notice,
  `committed`, which the loop makes of both states of the scheme it keeps
  when it inserts a commit, and the Vim scheme adds the text for the
  recording view. Without it `.` after `cw` and a text an input method
  composed would replay the change with that text missing.
- An edit that enters a state for the recording view, and that view being
  closed, end the recording; what was kept stays. A reset keeps both.
- A command that does not run to its end is not the last change and its
  typed text is not kept, with no rule added: the loop puts the scheme
  back in its state at rest.

**The repeat key yields the last change to replay** (`Bound.repeat`,
`Edit.replay`).

- With no last change, and while an operator waits, the key resets and
  yields nothing.
- Otherwise it yields `Edit.replay change inserted overwrites`, which
  compiles to the invocation `repeat` ("Edits"). `overwrites` says whether
  the record of the state the change entered overwrites
  (`StateRecord.overwrites`), read off the registry as data, so a replace
  session is replayed as one ("Replace state"). The scheme hands the change to the
  command in the invocation, since a command cannot read the scheme.
- **A count typed before `.` replaces the change's count**, in what is
  yielded and in the last change, so the repeats after it carry it; with
  none typed the change's own count is used. This is Vim's rule: `dw3.`
  deletes three words and a further `.` three more, and `d2w3.` deletes
  three, not six.
- A replay changes no text and enters no state for the grammar: it does
  not become the last change, and the view stays in the state it is in.
- **Set aside: keeping the last change in the editor state**, set by each
  changing command. `step` is where a typed key is seen, and every command
  anyone writes would have to record itself.
- **Set aside: the repeat key yielding the change's own invocation.** A
  change with an insert session is three things (the change, the text,
  the escape) and a key yields one invocation.

**The repeat command replays the change as one command**
(`Evil.repeat`, `packages/evil/Evil/Repeat.lean`).

- **The change's command is the one the registry holds for its name**,
  as the change's own keys ran it. The repeat command has the loop run
  the command of that name inside itself (`runCommand`,
  [concurrency.md](concurrency.md), "Prompts"), and the loop looks the
  name up as it looks up a key's invocation. The repeat command holds no
  table of commands.
  - So config's command of a name evil registers is what `.` replays: a
    config that registers `operate` again over a vocabulary with an
    operator of its own, or its own `delete-char`, gets that command from
    `.` as from the keys. A command of config's that a scheme's table
    binds as changing text is replayed too.
  - Which commands are changes is the scheme's data (`changes` of a
    `Vim.Command` and of a `Vim.Operator`), and nothing in evil restates
    it.
  - **Set aside: a table of changes in evil**, each name with the function
    registered under it. It was a second place where a name was given a
    command, and it did not know of config's command of the same name: `.`
    ran the shipped function where the key had run config's.
  - **Set aside: a request answered the command.** A command is a program
    over the editor's port, and a reply of that port cannot hold one.
- **A change with no insert session** is run with the repeat's call, with
  the change's arguments in place of the call's.
- **A change with an insert session** is three things in one command: the
  change, told of an exclusive selection that no motion extends, which is
  all a command that begins an insert reads of insert state's report; the
  typed text, replayed at the bar as it was typed (a backspace character
  deletes the cell before the bar, a line feed breaks the line with the
  buffer's line ending, and the rest is inserted); and `Evil.enter`
  with the call's own report, which is normal state's and steps the head
  back as `<Escape>` does.
- **A replace session is replayed over the text** (`R`, or an arrow key's
  restart in replace state, whose replay says it overwrites): once the
  change ran, an empty store of what the session overwrote is started for
  the window (`Evil.beginReplace`), so the replay gives back only what it
  overwrote itself; each run of typed text overwrites as replace state's
  typing does (`Evil.overwrite`), appending at the line's end, and a
  backspace character gives back what it overwrote (`Evil.replaceBackward`).
  `C-w` and a line feed are replayed as in an insert session.
- **It is one command in normal state**, so it is one step of the history
  and is rolled back whole.
- **A change that breaks off breaks the replay off.** A replayed operator
  whose motion fails after it moved leaves the cursor where the motion got
  to and ends the command there, with no typed text inserted, as Vim's `.`
  does ("Operators as built").
- **What is not repeated gives the command up**, with nothing changed: no
  change, which is the command run by its name; a name no command is
  registered under; the repeat command's own name; a change whose command
  asks for a store to be written, which a command run inside another
  cannot; and a change over a visual selection, which Vim repeats over
  the same amount of text from the cursor.
- A count before `.` on a change that begins an insert with a key
  (`i a I A o O`) replaces a count those commands ignore.
- **A yank is not repeated**: its operator changes no text, so it never is
  the last change.

### The wanted column

Status: decided 2026-11-14 and built, by the command loop's phase 11
(`Window.wanted` and `EditorState.setWanted`, `lean/Editor/State.lean`;
`ViewId.setWanted`, `lean/Editor/Api.lean`; read and kept by `Evil.move`,
`packages/evil/Evil.lean`; pinned by `stateChecks`, `stateRequestChecks` and
`apiStateChecks` for the state, and by `evilMotionChecks` for the keys).
Its unit, a display column asked of the display, was decided 2026-11-14
and built by the command loop's phase 16 (`WantedColumn.goal`,
`lean/Editor/State.lean`; `Evil.down`, `Evil.up`, `Evil.unwrapped`,
`packages/evil/Evil/Motions.lean`; pinned by `displayColumnRows` in
`evilMotionChecks`, by three properties of the display contract, and on
the executable by `tests/headless/column`).

The wanted column is the column a view's `j` and `k` aim for, which
survives crossing a shorter line (Vim's `curswant`).

**It is kept on the view's window, in the editor state, with the position
it was kept at.**

- **The field**: `Window.wanted : Option Window.Wanted`, none by default,
  with `Window.Wanted { column : WantedColumn, head : Nat }`. A
  `WantedColumn` is `goal x`, a display column as the display gave it
  ("Where the display column comes from", below), or `lineEnd`, which is
  what `$` leaves so that `j` and `k` then stay at line ends.
- **`head` is the offset the cursor was left at when the column was
  kept.** A vertical motion uses the kept column only when the cursor is
  still at that offset. Anything else that moves the cursor (a horizontal
  motion, an edit, an undo, a command of config's) makes the kept column
  stale with nobody clearing it. That is the reason for the field: a rule
  that every cursor-moving operation clears the column would bind every
  command anyone writes.
- **One state request sets it**, refused for a view with no window, and
  the editor API has the operation over it. Showing another buffer in the
  window clears it, because offsets of one text mean nothing in another,
  and a window a split makes has none.
- **A command reads it from the editor state, when it needs it**, and not
  from the window its call hands it, which is the window as it was when
  the command was called. The move command sets the column, so a command
  of config's that calls it twice with one call would otherwise hand the
  second move the column from before the first. Read from the state, two
  moves in one command are two keys: down and then down across a shorter
  line lands in the column it started in (pinned by `evilMotionChecks`,
  with a command written in the check).
- **It is rolled back with the command**, because it is editor state.
- **Who keeps what** ("Motions as built" has the motions' side):
  - `j` and `k` aim for the kept column, or for the cursor's own column
    when none holds, and keep it. So `j` then `k` across a shorter line
    returns to the column it started in.
  - `$` keeps the line's end, also when it does not move.
  - `h` and `l` keep none when the cursor moves, and what was kept when it
    does not. Vim leaves `curswant` alone when `h` or `l` fails: after `j`
    onto a shorter line, a failed `h` and another `j` return to the first
    column.
  - Every other motion keeps none, also when the cursor does not move
    (`0` at column 0 resets it, as in Vim).
  - Entering a state that collapses the selection keeps none: `<Escape>`
    from insert state and from a visual state, and the keys that begin an
    insert, as Vim's do. Entering a visual state leaves it.
- **It is a display column, as Vim's is.** From `b` in `a⇥b`, `j` onto
  `0123456789` lands on `8`; from `b` in `世b`, on `2`; and where the
  column falls inside a tab or a wide character on the line it goes to,
  the cursor lands on that character. Phase 11 counted cells, which put
  the first on `2`, and pinned that as a departure; phase 16 removed it.
- **Set aside: in the scheme's state.** `step` is pure and never sees what
  a command did, so the scheme cannot know the column.
- **Set aside: in the selection marker.** The store's selection has no
  such field. Adding one is a change to the Rust library and to every
  marker.
- **Set aside: a buffer-local value.** Two windows on one buffer have two
  cursors.
- **What it costs.** An edit made through another window that shifts the
  cursor's offset makes the kept column stale, where Vim would keep it.
  The next `j` then aims for the cursor's own column.

**Where the display column comes from.** The line `j` and `k` go to is the
text port's, by buffer lines, as phase 11 built it. The column on that line
is the display's, asked with the move query the display interface already
has (`Display.linesFrom`), of the text laid out unwrapped. Tab stops and
character widths are layout's, and Lean keeps no copy of layout.

- **Two questions, both a move of no lines** (`Evil.inLine`):
  - the cursor's own x: the query with no goal, from the cursor, whose
    reply passes back the x it would aim for;
  - the position at an x of the line gone to: the query from that line's
    start, which the text port answers, with the x as its goal.
- **The unit of the kept column is that x** (`WantedColumn.goal`): what the
  display passed back, which is pixels from the start of the line laid out
  unwrapped. Lean stores it and hands it back, and does no arithmetic on
  it. The display interface gained no request.
- **Unwrapped, and not at the view's width.** The query's width is
  `Evil.unwrapped`, 2^64: wider than any machine word holds, which the
  display takes for wider than any view. Vim's `curswant` is a column of
  the buffer line whatever the window's width. At the view's width an x is
  counted from the visual row's start, which is wrong on a wrapped line,
  and in a frame of 0 by 0, the headless host's until a script resizes,
  every x is 0. Asked unwrapped, nothing of the view's rectangle is read,
  so `j` and `k` are the same in a view that is not laid out.
- **The line is the text port's, and not `lines := ±n` in one query.**
  Real layout cuts a row longer than 4096 bytes into segments that are
  visual lines at any width, so a move by display lines could stay in the
  row. With the line from the text port the line is always right; on such
  a row only the column degrades, since an x is counted in the segment.
- **What the display model answers**
  ([text-and-display.md](text-and-display.md), "The scene", as built): a
  tab reaches to the next multiple of 8 cells from its line's start, and a
  wide character is two cells, by the model's own list of East Asian
  blocks. An emoji is one cell there. Over real layout a character is as
  wide as its glyph.
- **What the display is held to** (`lean/Editor/Display/Contract.lean`),
  on the model, the recorder and the real binding: a move of no lines that
  is given a goal goes to that x of its row; a width no machine word holds
  wraps no line; and a tab reaches to the next multiple of the query's
  tab width (eight cells for a query that names none, the library's
  default; `j` and `k` ask at the buffer's, "Indentation and tab width").
  The display is asked the buffer's tab width with every question
  (`inLine`, `Scroll.Area.tabWidth`), so the column `j` keeps is the one
  the view draws.
- **What it costs.** Each `j` or `k` that asks takes a snapshot of the
  text round its questions and releases it, with the helper
  `Target.onArea` is built on (`TextId.withSnapshot`,
  `lean/Editor/Command.lean`):

  | | Display requests | Text requests more than phase 11 |
  |---|---|---|
  | The line's end kept (`$` before) | 0 | 0 |
  | A goal kept, which is every `j` or `k` after the first | 1 | 2: the snapshot and its release |
  | No column kept | 2 | 2 |
  | Cannot move, a goal kept | 0 | 0 |
  | Cannot move, none kept | 1 | 2 |

  A count asks no more: the text port goes to the line in one request, so
  `2j` aims for the same x as `jj`. An operator (`dj`, `yk`) hands the
  motion no kept column, so it asks twice. Over real layout the text is
  asked about at a second width, and layout keeps one width for a text:
  unmeasured ([text-and-display.md](text-and-display.md), open questions).
- **Visual states** go through the same motion: the head of `vj` aims for
  the display column. Block-wise columns are not built.
- **`gj` and `gk`** (`next-visual-line`, `previous-visual-line`) move by
  display rows over wrapped lines: they ask the same move query at the
  view's width, over its area (`Target.onArea`), so the x they aim for and
  keep is one of the display row, counted from the row's start. Handed a
  goal they aim for it; handed the line's end or none, for the cursor's own
  x; they keep the x the display passed back. The empty row after a final
  line feed is no row for them, and in a view that is not laid out, or
  shows no row, they go where `j` and `k` go. **A recorded departure**: the
  one wanted column is shared by `j k` and `gj gk`, so on a wrapped line
  alternating them may shift the column, where Vim keeps `curswant` across
  both.
- **Set aside: a new display query by buffer line.** It states the
  question most directly, and the real binding would have to answer it.
  The existing query answers it.
- **Set aside: the text port, with a tab width passed in.** It needs a
  table of widths and a tab width in the text store and in Lean, and gives
  layout two places that answer one question; the display is handed the
  buffer's tab width instead.
- **Departures from Vim that remain**:
  - **A cursor on a tab counts at the tab's first column.** Vim counts it
    at the tab's last: `j` from the tab of `a⇥b` onto `0123456789` lands
    on `7` in Vim and on `1` here. The x the display answers for a
    position is where its character starts, and the column of a
    character's last cell cannot be had without Lean subtracting from an
    x. Pinned by one check of `evilMotionChecks`, named as a departure.
  - **An emoji is one cell on the display model**, and two columns in
    Vim.
  - **Over real layout**, not seen on the model: a tab after a wide
    character stops at a multiple of the tab width in characters, not in
    display columns, and on a row longer than 4096 bytes the column is counted in
    the segment.
  - Whether a cell is a grapheme cluster stays open
    ([text-and-display.md](text-and-display.md)).

### Where a cursor rests

Status: decided 2026-11-14 and built, by the command loop's phase 11
(`Evil.Rest`, `Evil.restOf` and `Evil.rested`, `packages/evil/Evil.lean`;
the rule and `rested` moved to the core's vocabulary,
`Vocabulary.Rest` and `Vocabulary.rested` in `lean/Editor/Vocabulary.lean`,
by lsp-diagnostics-runner phase 7, so a motion told the rule
(`Vocabulary.From.rest`) asks the one evil rests by; `Evil.restOf` reads
which rule holds off the scheme's report;
pinned by `evilRestChecks` from every position of a few small texts, and
by the sweep of `evilMotionChecks`, which runs every motion of the table
from every resting position of the sample texts, with no count and with
counts of 1, 2 and 99, and holds the cursor to a cell that is not the line
break of a line with content).

A motion answers a position, its raw target, which the text port never
clamps. Where the head of a selection may stay after a command is a rule
of the view's state, applied to the raw target. The rule is in Lean, in
the core's vocabulary, and evil picks which one a view's state rests by.
The move and operate commands tell a motion that rule (`From.rest`: the
move command the call's, the operate command that of the state before the
operator's key), so a motion that chooses among places by where the
cursor is, as lsp's `]d` does, compares where the cursor will rest.

| The state's report | Rule | Where the head may rest |
|---|---|---|
| Exclusive shape (insert, the minibuffer) | `anywhere` | Any position, the text's end included |
| Not exclusive, not selecting (normal) | `offLineBreak` | A cell of its line that is not the line break, or the line break of an empty line |
| Not exclusive, selecting (the visual states) | `onCell` | Any cell, a line break included |

For the two rules that are not `anywhere`, in order:

1. An empty text answers 0.
2. An offset at or past the text's length goes to the start of the last
   cell. This keeps the head out of the empty last row of a text that ends
   in a line feed, and never past the last cell.
3. An offset past its row's content (between a carriage return and its
   line feed) goes to where the content ends.
4. For `offLineBreak`, an offset on the line break of a row that has
   content goes back one cell.

- **A line break is a cell in a visual state**, because Vim's cursor may
  be one past the line there: `v$` puts the head on it, and so do `l` at
  the last character and `j` onto a shorter line.
- **The empty last row is not a line for a cursor outside insert state.**
  A text that ends in a line feed has an empty last row with no cell;
  Vim has no such line, since its lines are ended by line breaks and not
  separated by them. `G` goes to the last row that has a cell, `j` stops
  there, and a `w` or an `e` that runs off the text rests on the last
  character, as Vim does on a file.
  - **What differs from Vim**: in insert state the bar can be in the empty
    last row, for example after a line break is inserted at the very end
    of a text. On escape the cursor rests on the last character of the row
    above, where Vim would show a new empty line. It is pinned at the
    resting rule, from the text's length.
  - **Where operators and `o` meet it** (a recorded departure, pinned by
    two checks named as one): when a last line with no final line feed is
    emptied by cells being deleted or changed (`d$` or `dw` on its only
    word, `cc` and escape), and when `o` on such a line is left with
    escape, the text is what Vim writes, and Vim's cursor is on the
    emptied or new line. Here that line is the empty last row, and the
    cursor rests on the line above. It does not show on a text that ends
    in a line feed.
- **A departure**: on a last row with no line feed, a visual-state head
  stops on the last character, where Vim's goes one past. There is no
  cell there for an inclusive range to cover. One evil check pins it,
  named as a departure.
- **Set aside: clamping inside each motion.** An operator needs the raw
  target: `dw` on the last word wants the text's end.

### Insert sessions

Status: decided 2026-11-14 and built, by the command loop's phase 11
(`Loop.sessions`, `Loop.publish` and `EditorState.recordHistories`,
`lean/Editor/Loop.lean`; pinned by `dispatchUndoChecks` with a scheme
written in the test whose keys begin and end a session, and under the Vim
scheme by `evilInsertChecks`).

An insert session is the time a view is in a state where typing is text.
What is edited in its buffer during one session is one step of the
history.
Replace state is such a state (`insertsText`), so `R`, what is typed after
it and `<Escape>` are one step by the same rule, with nothing built for it
("Replace state").

**The loop leaves a buffer's undo group open while a view of it is in a
session.** It closes the group of every other buffer after every event,
as it did for every buffer before: a buffer is held while a window whose
view the scheme reports as in a session (`InputScheme.Report.session`)
shows it, in the scheme's state after the key.

- **A session's boundary is the state change itself.** Escape enters
  normal state; the scene published after its command finds no view of
  the buffer in a session, and the group is closed: one node for
  everything typed. Nothing is set by the command that begins an insert,
  and nothing is cleared by the one that ends it.
- **An arrow key in insert state starts a new undo step, as in Vim 9.1**
  (`:help ins-special-special`: "the changes (inserted or deleted
  characters) before and after these keys can be undone separately"). The
  command closes the buffer's group after a move that moved
  (`BufferId.closeGroup`, which `lean/Editor/Api.lean`'s "Undo" names as
  how a command sets a boundary inside a session itself), so what was
  edited before the key and after it are undone separately. A move that
  fails, left at a line's start or up on the first line, does not break
  the step, as Vim beeps without one. Backspace, Enter and Tab join the
  session's step ("Insert state").
- **An insert that begins with an edit is one step with no further
  rule**: `o` and `O` (a line break, then typed text) and `c` (a deletion,
  then typed text), because the view is in insert state when the scene
  after the command is published. That is Vim's rule, and nothing was
  built for it: one `u` takes the deletion and the typed text back
  together. A `c` over no cell makes no edit, so `cw` at the text's end
  and escape make no step; a `c` that gives up begins no session, since
  the scheme goes back to its state at rest.
- **A command that fails inside a session** is rolled back to the point of
  the open group it began at ([concurrency.md](concurrency.md),
  "Rollback"). The session's earlier text stays pending, and is one step
  with what follows.
- **Anything else that edits the buffer during a session** (a job's
  command, a committed text) joins the session's step.
- **A buffer is modified while its group is open**, so the status line
  shows it during the session.
- **The minibuffer's buffer** is in a session for as long as its prompt is
  open. Its history is given up with it.
- **A view left in insert state holds its buffer's group open**, and
  everything edited there meanwhile is one step. That is Vim's behaviour.
  A save taken inside a session marks a point inside the group, which the
  undo tree's rule for the saved state covers.
- **An undo of a session hands back an exclusive selection**: the one from
  before its first edit, which is insert state's bar, when that edit was
  typed text. Whoever places it gives it the shape of the view's state
  ("Undo and redo").
- **Set aside: commands close their own groups and the loop closes none.**
  Every command anyone writes would have to remember.
- **Set aside: a flag on the buffer that the inserting command sets and
  escape clears.** Every command that begins an insert would have to set
  it, and a command that fails between the two leaves it wrong unless it
  is rolled back with care. The scheme's state already says it.

**A committed text is typed text: it is inserted only where the scheme's
report says the view takes text** (`InputScheme.Report.takesText`,
`Loop.handle`; pinned by `commitChecks` and `evilInsertChecks`).

- Under the Vim scheme that is insert state and the minibuffer; under a
  scheme that says nothing, every view. Elsewhere the committed text is
  dropped, and the preedit is cleared either way.
- **Why.** Normal state's selection is inclusive, and a commit replaces
  what the selection covers: an input method's text in normal state would
  replace the character under the cursor and leave the cursor where the
  resting rule forbids.
- It was not in the phase's description; the alternative is to leave the
  commit as it was (the open questions).
- **The scheme is told of a commit that was inserted**
  (`InputScheme.committed`), in both states of it the loop keeps, and not
  of one that is dropped: it is typed text that no key printed ("The last
  change").

### Input methods

Status: the core's stage built by the unicode-input roadmap's phase 2
(`lean/Editor/InputMethod.lean`, `lean/Editor/InputMethod/Composing.lean`,
`lean/Editor/Loop.lean`, "Input methods"; pinned by
`ModelTest.inputMethodChecks` and `ModelTest.inputMethodLoopChecks`); Lean's
table, config's additions and the cursor marker by its phase 3; which
buffers and prompts start with a method on by its phase 4 (2026-11-29).

An input method the editor runs itself, as Emacs runs a Quail package,
turns a run of typed keys into text (`\to` into `→`). Its keys are seen
before the scheme's, as Emacs's command loop calls `input-method-function`
before it looks a key up.

- **The routing is the core's, and the method is a package's command.** A
  package cannot see a key before the scheme, and a scheme's `step` is pure
  and cannot read an extension point. So the core holds the stage, and a
  package fills it by registering a command under the name the core
  declares, `InputMethod.keyCommand` (`input-method-key`), as completion at
  point's `at-point-triggered` is filled. The command is handed each routed
  key, with the method's name as its argument, and answers with an
  `InputMethod.Outcome` (`InputMethod.compose`): a text to commit, a
  preedit, guidance for the echo area, the method's state to compose with
  next, and whether the key is handed on to the scheme.
- **Which keys go to the method** (`InputMethod.routes?`): a key for the
  focused view whose buffer has a method on, where the scheme reports the
  view takes text (`takesText`: under the Vim scheme, insert state and the
  minibuffer) and has nothing pending, a command is registered under
  `input-method-key`, and the key prints, or the method is composing in the
  view, when every key goes to it. It sits in front of insert state's
  printable keys only: `C-n` with nothing composing still reaches evil and
  completion at point, and with no package that registers the command keys
  reach the scheme as they always have.
- **The loop carries the answer out through the paths it already has**: the
  commit is a committed text (`Loop.commitText`), told to the scheme
  (`InputScheme.committed`), so `.` replays it and an insert session holds
  it in its one undo step with no change to evil; the preedit is the
  state's (`EditorState.preedit`); a key handed on is stepped through the
  scheme in the same step, with one scene.
- **The composition is in the editor state** (`EditorState.composing`,
  opaque to the core), so a rollback, a restart's dropped input and the
  publish's reconciler cover it with no code of their own.
- **The method and the system's input method share the preedit.** A
  system's preedit or commit drops the method's composition first, with
  nothing of it committed; the system turning its composition off leaves
  it; the publish drops it when its view loses the focus, stops taking text
  or is closed, or the buffer's method is turned off.
- **On and off is a buffer-local value** the core names,
  `InputMethod.bufferLocal` (`input-method`): an `InputMethod.Active`
  (the method's name and short name) when on, `Value.null` once turned
  off, and nothing when never set.

**The methods are a package's** (`packages/input-methods`, over the
interface package `packages/input-methods-api`; pinned by
`InputMethodsTest.quailChecks` and `InputMethodsTest.inputMethodsChecks`,
and by the headless fixture `packages/input-methods/tests/headless/quail-repeat`
under the Vim scheme). A method is a value registered at the extension
point `InputMethodsApi.Method`: a name, a short name and a table, each
entry a key sequence, as the text its keys print, with one or more
translations. It is a hook merged by name (`Method.resolve`), so config
extends or overrides a package's method. Each value carries the trie of
its entries (`Method.table`, `InputMethodsApi/Table.lean`), built once,
when the value is made (at a package's registration, or at the config
reload that runs the `setup`), so a key press walks one node per key
character and merges nothing. Resolving layers the values' tries, latest
first (`Method.Resolved`): a lookup is answered by the first layer with an
entry of the keys, and keys extend when any layer has a longer entry,
which is exactly the merge (a later entry of the same keys replaces an
earlier one, new keys join), held to it by a model check. A value with an
empty short name is entries-only: it adds to a method and names none. The
resolved short name is the latest non-empty one, and the toggle's method
(`Method.latest?`) is the latest value's with a non-empty short name, so an
abbreviation in config neither blanks the mode line nor changes what the
toggle turns on. The key command is a thin
adapter: it resolves the method its argument names, decodes what it
composes in the view, makes one call into the pure engine
(`InputMethods.Quail.feed`) and hands the answer to the loop. The argument
is the core's: the loop names the buffer's method, the one it read to
route the key, so which method a key goes to is decided once, in the
core, and the command reads no buffer of its own.

The engine follows Quail's rules, with these fixed where the phase left
them open:

- **Nothing is committed eagerly.** A complete match stays pending until a
  key extends nothing, or `<Space>` or `<Tab>` commits it, so `\to` waits
  for the space.
- **A key that extends nothing** commits the longest complete match among
  the prefixes of the pending keys (its first translation on the page
  shown), and the rest of the pending keys are fed again from nothing: with
  `\a` and `\and`, `\an` then `x` commits `αn` and hands `x` on. If no
  prefix matches, the pending keys are committed as the text they print.
  The new key is then fed after what is left: pending with it if it
  extends it to the start of an entry; otherwise what is left is settled
  in turn and the key is handled afresh, pending if it starts an entry and
  handed on to the scheme otherwise.
- **`<Space>` and `<Tab>`** end a complete match by committing it, and are
  not typed; with no complete match they commit the pending keys as typed
  and are handed on. `<Space>` is the key whose logical key is the
  character `" "`, what a window reports for Space and what `Key.printed?`
  prints, written `SPC` in the notation; `<Tab>` is the named key `Tab`.
- **Candidates** are shown in the echo area when the pending keys' complete
  match has several translations, or has one and also starts a longer
  entry: `<pending> [<page>/<pages>] 1.<t> 2.<t> …`, nine a page
  (`\v [1/1] 1.a 2.b 3.c`). `C-n` and `C-p` move a page and wrap. A digit
  picks from the page shown only where it extends nothing, so every entry
  stays typable (`\_1`). Both act only while candidates are shown: with
  none shown, `C-n`, `C-p` and a digit extend nothing, so with `\to` alone
  `\to` then `1` types `→1`, and `C-n` commits `→` and reaches the scheme.
- **`<Escape>`** drops the pending keys and is handed on, so the scheme
  leaves insert state; **`<Backspace>`** drops the last pending key, and
  with none left the composition ends with nothing deleted.

**A translation may leave the cursor inside it.** A translation's text may
hold the marker `$CURSOR` (`InputMethodsApi.cursorMarker`): committing it
commits the text without the marker and leaves the cursor where the marker
was. The trie holds each text parsed once (`Translation.ofText`: `⟨⟩` with
`back` 1 for `⟨$CURSOR⟩`), so no key press parses a marker; of several
markers the first is the cursor. A method cannot commit the literal text
`$CURSOR`. The engine's answer carries `cursorBack`, the `back` of the
commit's last translation when nothing follows it in the same commit, and
the loop, once the commit is inserted, moves every cursor of the focused
window back by that many characters' bytes (`Loop.leaveCursor`), before any
key handed on is stepped. So `\<>` then `a` types `⟨a⟩`, and `\<>` then
Space leaves `⟨|⟩`. A dropped commit moves nothing. Evil is told of the
committed text alone, so `.` repeats `⟨⟩` without the cursor move, as
Vim's `.` does after a cursor move in insert state; that is recorded here
and not tested.

**Lean's table is a package's** (`packages/lean-input`; pinned by
`LeanInputTest.abbreviationsChecks` and the headless fixtures under
`packages/lean-input/tests/headless`). It vendors the abbreviations file of
the Lean 4 VS Code extension (`leanprover/vscode-lean4`,
`lean4-unicode-input/src/abbreviations.json`, Apache-2.0) at a pinned
commit (`packages/lean-input/upstream/README.md`), reads it at build time
with `include_str` and the core's `Editor.Json`, and registers it as the
method `lean`, shown as `λ`, with the leader `\` in front of every key.
It is data, not a Lean literal, so a bump is a file replacement. The
default set requires it last, so `lean` is the latest method registered,
the one `toggle-input-method` turns on with no config. Every vendored entry
keeps its own translation, so `\l` commits `←` and `λ` is `\la` (or `\lam`,
`\lambda`, `\fun`), as upstream maps them and as Lean users type them.
Upstream's key `+ ` holds a space and cannot be typed: Space ends a match
before it could extend one.

**Config adds and overrides entries** with `inputMethodAbbrev method keys
translation` (`input-methods-api`'s, `InputMethodsApi.lean`): one
entries-only value of the method, its keys the full key sequence, leader
included (`inputMethodAbbrev "lean" "\\N" "ℕ"`). Config's values come
after every package's, so its entry overrides the shipped one of the same
keys, and a later call for the same keys replaces an earlier one. It
refuses the `setup`, and so the reload, with a diagnostic naming the entry
(`the input method abbreviation lean "" "ℕ" is refused: its keys are
empty`), for an empty method name, empty keys, a translation empty once its
marker is removed, and one holding the marker more than once.

**Evil needs no change for `.` and `u`.** A method's commit goes through
the committed-text path, which tells the scheme of it as typed text, so
evil records it for `.` ("The last change"); and it is made inside the
insert session, so it is in the session's one undo step.

**The toggle** (`toggle-input-method`) is Emacs's: it turns on in the
buffer the method the table chooses for it ("Which buffers and prompts
start with a method on", below), else, as `default-input-method`, the
latest method registered with a short name (`Method.latest?`),
saying `input method <name> on`,
or the buffer's method off, saying `input method <name> off`; with none
registered it gives up with `no input method is registered`. Turning off
while composing drops the composition, committing nothing. No key is bound
to it: it is reached by name, from the command prompt or a binding of
config's. The mode line's `input-method` segment shows the method's short
name while one is on.

#### Which buffers and prompts start with a method on

Built by the unicode-input roadmap's phase 4. Lean buffers, and the
prompts opened from them, start with the method `lean` on; config chooses
the rest. Pinned by `InputMethodsApiTest.activationChecks` (the decision),
`InputMethodsTest.inputMethodsChecks` (applying it, on the hosted driver),
`ModelTest.modeEnterChecks` (the hook), the `openPrompt` checks of
`ModelTest.stateChecks` (the prompt), and the headless fixtures
`lean-on`, `lean-search`, `lean-prompt-off` and `activation-config` under
`packages/lean-input/tests/headless`.

- **The table's key is a typed scope, not a mode name.** There is no Lean
  major mode: every buffer with a language has the major mode `code`, and
  a `.lean` file is `code` of the language `lean`. So an entry of the table
  (`InputMethodsApi.Activation`, an extension point of `input-methods-api`)
  is a scope, `.mode m` (a buffer whose major mode is `m`) or `.language l`
  (a buffer whose language is `l`), and the method it turns on there, or
  none. The shipped entry is `lean-input`'s, `.language "lean"` to `lean`.
  A `lean` major mode derived from `code` was set aside: it would change
  every Lean buffer's `major-mode` segment, and one mode serves every
  language. Keying on `.mode "code"` alone would turn the method on in Rust
  buffers.
- **The latest matching entry decides** (`Activation.chosen`): every entry
  is read, in registration order, and the latest whose scope matches the
  buffer gives the answer, its method or none. Config's entries come after
  every package's, so config wins: `inputMethodIn (.language "markdown")
  "lean"` turns `lean` on in Markdown buffers, and `noInputMethodIn
  (.language "lean")` turns none on in Lean buffers, which is how config
  removes the shipped entry. Each refuses the `setup` for an empty name
  (`the input method entry language "" "lean" is refused: its scope names
  nothing`). The whole decision is pure, `Activation.decide`: a toggle's
  value, when the buffer has one, wins, and the chosen name is resolved
  over the registered methods, with the resolved short name.
- **It is decided when the buffer's major mode is entered**, which is "when
  it is first shown" for a file: a file's open records its language and
  then its mode in the command that shows it. The core's hook
  `Mode.Entered` (`lean/Editor/Mode.lean`, Emacs's
  `after-change-major-mode-hook`) runs each value after the lineage's
  on-enter actions, once, with the buffer's id, inside the command; the
  package `input-methods` registers one (`InputMethods.activate`). It
  writes the buffer's `input-method` value only while it was never set: a
  value already there, a toggle's on or off or an earlier decision, wins
  until the buffer is closed, and a later mode change does not decide
  again, as Emacs's `current-input-method` is permanent-local. A decision
  of none writes nothing, so a later mode entry can still decide. Deciding
  lazily on each read was set aside: the routing, the segment and the
  publish are pure and cannot read an extension point.
- **A prompt takes its asker's value.** `EditorState.openPrompt` gives the
  minibuffer's buffer the asking buffer's `input-method` value as it is,
  on, off or none, and no other local. The minibuffer's mode is set
  directly, not through a mode entry, so the table does not override what
  was copied. Every prompt opens this way, the search prompts `/` and `?`
  and the ex line `:` among them, so `/` then `	o` and a key that extends
  nothing searches for `→`. A toggle in the prompt writes the minibuffer's
  buffer, so it lasts while the prompt is open and never reaches the asker.
- **The toggle turns the table's method on first**: off to on, it turns on
  the method the table chooses for the buffer, and only where that is none
  the latest registered. So in a Lean buffer off then on gives `lean`,
  whatever was registered later.
- **Open question: a mode's lineage.** `.mode m` matches the major mode `m`
  alone, not a mode derived from it. No reader needs that yet, and the hook
  would have to be handed the lineage.

### Insert state

Status: built, by the command loop's phase 11 (`packages/evil/Evil.lean`;
pinned by `evilInsertChecks`).

Four commands place the bar, one inserts typed text, and eight keys edit
or move inside the session.

| Key | Command | Where the insert begins |
|---|---|---|
| `i` | `insert` | Before the cursor's cell: the head stays |
| `a` | `append` | After the cursor's cell: one cell on, and not past where the line's content ends, so on an empty line the head stays |
| `I` | `insert-line-start` | At the line's first character that is not a blank, which on a line of blanks only is where the content ends |
| `A` | `append-line-end` | Where the line's content ends, before its line break |

- **Each moves the head and then enters the state** by the entering rule
  ("Vim states"), which collapses the selection to an exclusive bar.
- **Typed text** is `self-insert` ("Edits").
- **`<Escape>` is the entering rule too**: leaving an exclusive selection,
  the head steps back one cell on its line.
- **The minibuffer's typing is served by the same command, with no code of
  its own** ("The minibuffer").
- **`o` and `O` open a line** (`open-below`, `open-above`;
  `Evil.openBelow`, `Evil.openAbove`). `o` inserts the buffer's line
  ending where the cursor's line's content ends, and the new line is after
  it; `O` inserts it at the start of the cursor's line, and the new line
  is before it. Each leaves one range of the shape its call's report says
  on the new line: a bar there, in insert state, when a key that enters
  insert state runs it, and the cursor resting there when it is run by its
  name. The line ending is read from the buffer (`Buffer.lineEnding`), and
  the edit carries the selection from before the command ("Undo and
  redo"). The new line starts at its indent level ("Indenting a new
  line"): `o` inserts the line ending and then the indent, `O` the indent
  and then the line ending, and the bar goes after the indent.
- **Not built: a count before `i a I A o O`.** Vim repeats the inserted
  text. The six commands ignore their count and their register.

The editing keys are named keys or control keys, which print nothing
(`Key.printed?`), so each is a row of `insertCommands`
(`Evil.deleteBackward`, `Evil.deleteWordBackward`, `Evil.newline`,
`Evil.insertTab`, `Evil.insertMove`; Daily-driver floor phase 1, and
`C-w` window-management phase 2). Each follows Vim 9.1 with its default
options:

| Key | Command | Behaviour, as Vim 9.1 documents it |
|---|---|---|
| `<Backspace>` | `insert-delete-backward` | Deletes the character before the bar; a carriage return and line feed, or a character of several bytes, goes whole. At a line's start it joins the line to the one above, and it deletes past where the insert began: `i_<BS>` under `backspace=indent,eol,start`, Vim 9.1's default. At the text's start it deletes nothing |
| `C-w` | `insert-delete-word-backward` | "Delete the word before the cursor" (`i_CTRL-W`): from the later of the line's start and the start of the word before the bar (`previousWordStart .word`) to the bar, so the blanks before the bar and the word before them go, as Vim's `ins_bs` with `BACKSPACE_WORD` does; a run of punctuation is a word; blanks back to the line's start go when no word is before them on the line. At a line's start it joins the line to the one above, as `<Backspace>` does there (`backspace=eol`); at the text's start it deletes nothing |
| `RET` | `at-point-return`, which with no session runs `insert-newline` | Breaks the line at the bar with the buffer's own line ending, as `o` and `O` read it, and starts the new row at its indent level ("Indenting a new line", below): the blanks either side of the bar are replaced, so the row left keeps no trailing blanks and the rest starts at its level, and the bar goes after the indent. With no syntax tree or no indents query it inserts the line ending alone, as before indenting; a text not parsed yet gets the row's own indent. With several ranges it breaks the line at each (`Target.insertLineBreak`), with no indent |
| `TAB` | `at-point-tab`, which with no session runs `insert-tab` | Inserts the buffer's indent unit (`Target.indentation`, `Indent.tabInsertion`): a tab character for a tab unit, Vim's `noexpandtab`; for `.spaces n` the spaces from the bar's column to the next multiple of `n`, Vim's `expandtab` with `softtabstop` equal to `shiftwidth`, a tab before the bar counted to the next multiple of the buffer's tab width. `insert-tab` says what it inserted (`retype`); `at-point-tab` adds nothing of its own |
| `C-SPC`, `C-n`, `C-p` | `at-point-complete`, `at-point-next`, `at-point-previous` | Ask for completion at point ("Completion at point"); with a session open, `C-n` and `C-p` move its choice down and up |
| `S-TAB` | `at-point-backtab` | With a session open, moves its choice up; nothing otherwise |
| `C-g` | `at-point-quit` | Closes the session, leaving the region as it is; with none, runs `keyboard-quit` as `C-g` does in normal state |
| `<ArrowLeft>` | `insert-left` | One cell back, no further than the line's start (`whichwrap=b,s`: no wrap) |
| `<ArrowRight>` | `insert-right` | One cell on, no further than where the line's content ends |
| `<ArrowUp>` | `insert-up` | A line up, at the wanted column, clamped to a shorter line and kept through it; nothing on the first line |
| `<ArrowDown>` | `insert-down` | A line down, the same; nothing on the last line |
| `C-k` | `kill-line` (the default package `kill-ring`, by `kill-ring-api`'s name) | Emacs's `kill-line`, not Vim's (whose `i_CTRL-K` enters a digraph, not built): kills from the bar to the line's end, or, with only blanks left there, the blanks and the line break, a CRLF whole; at the text's end it gives up with `end of buffer`. Two in a row leave one ring entry, the line then its break ("Registers"). It restarts the last change as `i`, as the arrow keys do: a kill of the text after the bar cannot be replayed as typed text. Only the primary cursor's line is killed |
| `C-y` | `yank` (the default package `kill-ring`, by `kill-ring-api`'s name) | Emacs's `yank`, not Vim's (whose `i_CTRL-Y` copies the character above the cursor, not built): inserts the kill ring's entry yanking reads at the bar, the bar after it; on an empty ring it gives up with `kill ring is empty` ("Registers"). It restarts the last change as `i`, as `C-k` does: text a later `M-y` may replace would be replayed wrong. It joins the session's undo step |
| `M-y` | `yank-pop` (the same) | Emacs's `yank-pop`: directly after `C-y` or `M-y`, replaces the text just inserted with the entry one older, wrapping from the oldest to the newest, as an undo step of its own; after any other command it changes nothing and says `previous command was not a yank`. It restarts the last change as `i` |

- **Built: `<Backspace>`, `C-w`, `RET`, `TAB`, `<ArrowLeft>`,
  `<ArrowRight>`, `<ArrowUp>` and `<ArrowDown>` in insert state**, and
  completion at point's `C-SPC`, `C-n`, `C-p`, `S-TAB` and `C-g`, and the
  kill commands' `C-k`, `C-y` and `M-y`. With no
  session `RET` and `TAB` do what they did: their commands run
  `insert-newline` and `insert-tab` by name, so config's commands of those
  names stay reachable from them, and say what they typed (`retype`).
- **`C-SPC` and macOS.** macOS takes `Ctrl-Space` for "Select the previous
  input source" by default, so the app may never see it. Free it in System
  Settings › Keyboard › Keyboard Shortcuts › Input Sources. `C-n` and `C-p`
  ask too, and always reach the editor.
- **An arrow key that moves starts a new undo step** ("Insert sessions");
  the other four join the session's step. So do `C-k` and `C-y`; each
  `M-y` is an undo step of its own, between two boundaries, so one undo
  after several puts back the entry before.
- **`C-w` is the shipped default, and a config can shadow it.** A config
  that binds the window commands under `C-w` with `bindKey` makes `C-w` a
  prefix in insert state, which shadows the word delete ("Which keymaps a
  key is looked up in"); one that does not keeps it ("Extending from
  config").
- **A recorded departure: `C-w` deletes past where the insert began.** Vim
  stops once at the insert's start (`backspace=start`); the session here
  does not keep where the insert began, and `<Backspace>` already deletes
  past it, so `C-w` does too, as under Vim's `nostop`.
- **Each is bound as a command that changes no text for the grammar**, so
  it is not the last change and keeps the recording of the session's typed
  text ("The last change").
- **Dot repeat replays them as Vim 9.1's does** ("The last change", "Dot
  repeat as built"). `<Backspace>`, `C-w`, `RET` and `TAB` are kept in the
  session's typed text, in the order typed (`<Backspace>` and `C-w` by
  their bindings, `Command.typed`: the backspace character and Vim's
  `CTRL-W` character U+0017 (`Vim.wordDeleteTyped`); `RET` and `TAB` by
  what their commands say they typed, `EditorState.retyped`: a line feed
  and the tab or spaces `TAB` inserted, only when they typed them), and `.` runs them again, so it makes the session's
  result: after `i x <BS> y <Esc>` it inserts `y`, a `<Backspace>` past
  where the insert began deletes there too, `C-w` deletes the word before
  the bar, and `RET` is replayed by `RET`'s command (`Evil.newline`), so it
  breaks the line and indents the new row as typing it does. The typed text
  holds no indent, only the line feed, which is Vim's `.` under
  `autoindent`; a line break after typed text inside one replay gets its
  row's own indent, the text not being parsed yet. An arrow key that moved
  restarts the last change as `i` once something is typed after it, with
  the text typed from there on (`Command.restarts`), as
  `ins-special-special` says: "only the last change can be redone and
  always behaves like an 'i' command". Vim restarts at the first key typed
  after the arrow key, not at the arrow key, so with nothing typed after it
  the change is as it was. An arrow key that did not move gives its command
  up (`cannotMove`, said in the echo area where Vim beeps), so the loop puts
  the scheme back in its state from before the key and nothing restarts,
  as Vim's beep restarts nothing.
- **Not built: the other keys of Vim's insert state**: `C-u`, `C-o`,
  `C-r`, `<Home>` and `<End>` do nothing there (the open questions).

#### Indenting a new line

Status: built, by language-modes phase 3 (`packages/evil/Evil.lean`,
`Evil.openingIndent`; `lean/Editor/Indent.lean`, "The opening rule"; pinned
by `indentOpeningChecks`, `indentEditChecks`, `evilIndentChecks`,
`EvilTest.Linked.evilIndentChecks`, `ConfigTest.indentChecks` and
`ContractTest`'s opening table).

`RET`, `o` and `O` ask the level of the new row of the text the user sees,
before the line break (`TextId.openingLevel`), at the offset the line opens
at: the bar for `RET`, where the cursor's line's content ends for `o`, and
the line's start for `O`. That text's tree is the one delivered last: keys
come further apart than an incremental reparse, which is milliseconds, and
the editor thread never waits for a parse. A position in the text before
the break answers the new row's level, so nothing is asked of a revision
that has no tree, and the syntax tree port gains nothing.

| What the opening level is | The new line's whitespace |
|---|---|
| A level | That many of the buffer's indent unit |
| None: inside a multi-line string or block comment | Nothing added |
| Refused `notParsed`: keys faster than a reparse, or a replay | The opening row's own leading whitespace (Vim's `autoindent`) |
| Refused otherwise: no language, a mode with no tree, a language with no indents query | Nothing added: the edit is the one before this phase, byte for byte |

- **`RET` truncates the blanks at the split**: with something added, the
  blanks just before the bar on its row and just after it go, replaced by
  the line ending and the indent (`Indent.breakAt`), as Vim's `open_line`
  does under `autoindent`. The row left keeps no trailing blanks (`RET RET`
  leaves an empty row), and the rest of the line starts at the indent. A
  closing bracket that moves to the new row leads it a level out.
- **One undo step with the session**: `o`/`O` with their indent, and `RET`
  with its, are part of the insert session's one step.
- **Several ranges**: `RET` breaks the line at each with no indent, as
  before; evil makes no multi-range insert today.
- **A recorded departure**: Vim removes an indent left untouched when the
  insert is left (`<Escape>` after `o` with nothing typed). Here the blanks
  stay until `=`, or a `RET` on that row, which replaces them.
- **No electric closing bracket**: typing `}` as a row's first character
  does not re-indent the row, where Vim's `indentkeys` has `0}`; a later
  `=` does.

### Replace state

Status: built, by the vim-edits roadmap's phase 4
(`packages/evil/Evil/Replace.lean`, the state's record and
`replaceCommands` in `packages/evil/Evil/Vim/Default.lean`,
`StateRecord.overwrites` and `Vim.overwrite` in
`packages/evil/Evil/Vim.lean`; pinned by `evilReplaceChecks`,
`vimDefaultChecks`, `vimStateChecks`, `vimEditChecks`, `evilUndoChecks` and
`evilRepeatChecks`).

`R` enters replace state, Vim's Replace mode: what is typed overwrites the
characters under the bar, and `<Backspace>` gives back what it overwrote,
as Vim and evil do. The mode line's badge reads `REPLACE`, in
`mode-line.state.replace` (red in the shipped themes, as lualine's replace
section), and the cursor is an underline in `cursor.replace`, evil's
`hbar`.

| Key | Command | What it does |
|---|---|---|
| `R` (normal state) | `replace-state` (`Evil.replaceState`) | Starts an empty store of what the session overwrites, then enters `replace` with the head where it is, as `i` enters `insert`. It changes text for the grammar, so it begins the last change and its recording |
| Typed text | `replace-self-insert` (`Evil.overwrite`, `Vim.overwriteCommand`) | Before where the line's content ends, replaces the cell under the bar, a character of several bytes or a tab whole, with the character, and records what was there unless the session already recorded that position (the first original wins). Where the line's content ends, before its line break or at the text's end, inserts the character and records it as appended: a line break is never overwritten, whatever line ending the buffer has |
| `<Backspace>` | `replace-delete-backward` (`Evil.replaceBackward`) | Moves the bar back one cell and gives back what the session recorded there: the original character, or, for one appended, deletes it. Where nothing is recorded, before where the session began or across a line break, it only moves, as evil's `evil-replace-backspace` does, so it never joins lines. At the text's start it does nothing |
| Every other key | Insert state's | `<Escape>`, `C-w`, `RET`, `TAB`, the arrow keys, completion at point's keys, a click and the wheel: the state walks `insertCommands` after its own table, shared and not copied |

- **The state is a record like insert's** (`insertsText`, an exclusive
  selection, `insertRuns`), with one more fact, `overwrites`, which is all
  the grammar reads of it: typed text there yields `Vim.overwrite`, and the
  repeat key's replay of a change that entered it says it overwrites
  ("Edits", "The last change").
- **Where what was overwritten is kept.** A command cannot read the scheme
  and the scheme cannot read text, so the session's commands keep it, as a
  buffer's value (`BufferId.setValue`) named `evil-replaced`
  (`Evil.replacedLocal`): the view whose session it is, the revision of
  the text its offsets are of, and for each position typed at, the offset
  where the typed character starts and the text it overwrote, or none for
  one appended. It is evil's `evil-replace-alist`, not Vim's replace stack.
  Being editor state, it is rolled back with a command that does not run
  to its end. Cells after an edit of the session are moved by the edit's
  change in length, so a restore after an arrow key stays on its cell.
- **The store follows every other edit** (`Replaced.followed`): before a
  command of the session reads it, it is carried through what changed in
  the text since its revision, the text's patch
  ([text-and-display.md](text-and-display.md), "The edit log"). A cell
  whose typed character was deleted or replaced is dropped, and the others
  move by the edits before them, text inserted where a cell starts going
  before it.
  So insert state's `RET`, `TAB` and `C-w`, and an edit from another view,
  move the cells after them, and `<Backspace>` over a line break or a tab
  they put in only moves: it never deletes a line break, and never gives a
  character back over one. When the log no longer reaches the store's
  revision, the store's cells are dropped and `<Backspace>` only moves.
  evil's alist holds plain positions, which such an edit leaves stale.
- **A store from an earlier session is inert**: only `R` and the repeat
  command start one, and only replace state's commands read it.
- **`<Escape>` steps back one cell**, by the entering rule, as from insert
  state ("Vim states").
- **One step of the history** ("Insert sessions"): `u` takes the whole
  session back and hands back the cursor from before `R`; `R <Escape>` with
  nothing typed makes no step.
- **`.` replays the session over the text** ("The last change"): the
  typed text overwrites from the cursor, appending past the line's end,
  and a `<Backspace>` gives back what the replay overwrote.
- **Recorded departures from Vim and evil**:
  - A count before `R`, which Vim repeats the typed text by, is ignored.
  - `RET` and `TAB` are insert state's: they insert a line break (indented
    as insert state's `RET` does) and a tab, overwriting nothing, where
    Vim's `RET` in Replace mode replaces no character either but its `TAB`
    overwrites one; `<Backspace>` after `RET` only moves back over the line
    break, as in evil. `C-w` is insert state's: it deletes the word before
    the bar, and what the session overwrote there is not given back.
  - A committed text (an input method's, or completion at point's
    preview) is inserted, not overwritten: the loop inserts a commit
    itself.
  - One store a buffer: a second view's `R` on the same buffer takes it
    over, and the first view's `<Backspace>` then only moves.
  - After an arrow key the restarted change still overwrites when `.`
    replays it, where Vim restarts the redo as `1i`.
  - Only the primary range is edited; evil makes no multi-range insert.

### Motions as built

Status: built, by the command loop's phase 11
(`packages/evil/Evil/Motions.lean`; pinned by `evilMotionChecks`).

Forty-eight motions are vocabulary entries, beside the two mark motions
("The jump list and marks"). Twenty-two are composed from the
text port's motion primitives ([text-and-display.md](text-and-display.md),
"Motion primitives"), the six character finds walk the line's content
in Lean, the six searches ask the text port's `search`, `%` its
`unmatched`, the six by paragraphs, sentences and sections walk
Vim's boundaries (`packages/evil/Evil/Boundaries.lean`, Vim 9.1's
`findpar` and `findsent`) over the text port, and the five by the rows of
the view, `H`, `M`, `L`, `gj` and `gk` (vim-motions phase 3), ask the
display about the view they are made in, through its area
(`Target.onArea`), and the two by folds, `zj` and `zk` (vim-motions phase 5),
read the buffer's foldable ranges ("Fold keys as built"). What a count
means, and what a motion does when it cannot go the whole way, is Vim's:

| Key | Motion | Composed from | Count |
|---|---|---|---|
| `h`, `l` | `left`, `right` | `previousCell`, `nextCell`, stopped at the line's start and at where its content ends | Repeats. Goes as far as the line allows |
| `j`, `k` | `down`, `up` | `rowsDown`, `rowsUp` to the line's start, then the display's position at the wanted column of that line ("The wanted column"); in a buffer with shown folds a folded range is one line, and a line that starts a fold is rested on at the fold's start, its placeholder ([text-and-display.md](text-and-display.md), "Folds, as built") | Rows, a folded range one row. Stops at the last line and at the first; a fold that reaches the last line stops `j` |
| `w`, `b`, `e`, `W`, `B`, `E` | `word-forward`, `word-backward`, `word-end` and the three `bigword` names | `nextWordStart`, `previousWordStart`, `nextWordEnd` of a word or a WORD | Repeats. Stops when the position no longer changes |
| `0` | `line-start` | `lineStart` | None is ever given: a `0` after a digit is part of the count. A count is ignored |
| `^` | `line-first-non-blank` | `lineFirstNonBlank` | Ignored, as Vim documents |
| `$` | `line-end` | `rowsDown (count - 1)`, then `lineEnd` | The end of the line `count - 1` lines below. With fewer lines below it goes to the last line's end. On the last line with a count above 1 it does not move, which is Vim's failed motion |
| `g g`, `G` | `first-line`, `last-line` | `offsetOf` of the row's start, then `lineFirstNonBlank` | The line number, from 1, stopped at the last line. With none: the first line, and the last |
| `g e`, `g E` | `word-end-backward`, `bigword-end-backward` | `previousWordEnd` of a word or a WORD | Repeats. Stops when the position no longer changes; one past the text goes to its start |
| `g _` | `line-last-non-blank` | The line `$` goes to, then the last cell of its content that is not a blank, or the line's start when it has none | As `$`: the line `count - 1` lines below, the last when the text has fewer; on the last line with a count above 1 it does not move |
| `+`, `RET` | `next-line-first-non-blank` | `count` rows down, as `j` steps them (a shown fold one line, and a line that starts one rested on at the fold's start), then `lineFirstNonBlank` | Lines, stopped at the last line. On the last line it does not move |
| `-` | `previous-line-first-non-blank` | The same, up | Lines, stopped at the first line. On the first line it does not move |
| `_` | `lines-first-non-blank` | The same, `count - 1` rows down | This line with none. On the last line with a count above 1 it does not move |
| `\|` | `to-column` | `rowsDown 0 (count - 1)`: the cell `count` of the line, from 1 | The column, in cells, the line's first with none. Past the line's content it goes to where the content ends |
| `f`, `F` | `find-forward`, `find-backward` | The line's content (`slice` from `lineStart` to `lineEnd`), walked from the cursor | The `count`th occurrence of the character after the cursor (before it, for `F`). With fewer in the line it does not move, and fails |
| `t`, `T` | `till-forward`, `till-backward` | The same, then one cell back towards the cursor | As `f` and `F`. With the character right beside the cursor it does not move, and does not fail (Vim's `searchc`) |
| `;`, `,` | `find-again`, `find-again-reverse` | The last find (`EditorState.lastFind`), as it was, and for `,` in the other direction | As the find it runs. With no last find it fails where it is |
| `/{pat}RET`, `?{pat}RET` | `search-forward`, `search-backward` | The text port's `search` ([text-and-display.md](text-and-display.md); the rule is in `lean/Editor/Text.lean`, "Search") | The `count`th match, each step from the last. Every step must find one, and one that wraps still counts |
| `n`, `N` | `search-next`, `search-previous` | The same, of the last search (`EditorState.lastSearch`), in its direction and in the other | As above |
| `*`, `#` | `word-search-forward`, `word-search-backward` | The same, of the word under the cursor as a whole word, searched from the word's start | As above |
| `%` | `matching-bracket` | The first of `( [ { } ] )` on the line at or after the cursor, then the text port's `unmatched` walk to its partner, counting only brackets of its escapedness (`lean/Editor/Text.lean`, "Pairs") | With a count, Vim's `N%`: the first non-blank of the line `(N * lines + 99) / 100`, taken as whole lines. A count above 100 fails |
| `}`, `{` | `paragraph-forward`, `paragraph-backward` | Vim's `findpar`: to the start of the next or previous blank row after a row that is not blank; forward on the last line, to where its content ends. Exclusive, a jump | Repeats, stopped at the text's end or start |
| `)`, `(` | `sentence-forward`, `sentence-backward` | Vim's `findsent`: a sentence ends at `.`, `!` or `?`, any of `) ] " '` after it, then a blank or the line's end; an empty row is a sentence of its own. Exclusive, a jump | Repeats, stopped at the text's end or start |
| `] ]`, `[ [` | `section-forward`, `section-backward` | `findpar` over rows whose first cell is `{`, then the row's first non-blank; under an operator, the row's start. Exclusive, a jump | Repeats, stopped at the text's end or start |
| `H`, `M`, `L` | `window-top`, `window-middle`, `window-bottom` | The rows the view shows from its scroll anchor, a shown fold one row and a wrapped line as many as it wraps to, less the empty row after a final line feed; then the first non-blank of the row's line, not above the first row shown, or a fold's start. Line-wise, a jump | `H` and `L`: rows from the top and from the bottom, 1 with none, stopped at the rows shown. `M` (the middle row, the upper of two) ignores it. The row is no nearer an edge than the scroll margin in force, except at the text's start and end. Where the row continues a line that starts inside the top margin, the next line that starts below it, or the row's start where none does before the bottom margin. In a view not laid out, or that shows no row, they fail |
| `g j`, `g k` | `next-visual-line`, `previous-visual-line` | The display's move query at the view's width, from the cursor, aiming for the wanted column's x ("The wanted column"); `j` and `k`'s target in a view not laid out or that shows no row. Exclusive | Display rows, a shown fold one row. Stopped at the last row and the first, the empty row after a final line feed no row; on the last row or the first they fail |
| `z j`, `z k` | `fold-next`, `fold-previous` | The buffer's foldable ranges (`Fold.nextStart`, `Fold.previousEnd`, `lean/Editor/Fold.lean`): the start of the next fold's first line, or the start of the previous fold's last line, a closed fold one fold and the ranges inside it skipped, an open fold's nested ranges counted, and the previous fold's end on a closed fold its placeholder. Exclusive, no jump, no wanted column, nothing unfolded ("Fold keys as built") | Repeats; a count past the last fold stops at the last one found. With no fold to go to, and in a buffer with none, they fail where they are, saying nothing |

**`H`, `M` and `L`** follow evil's `evil-window-top`, `-middle` and
`-bottom`, which respect `scroll-margin`, and Vim's `H`, `M`, `L` with
`scrolloff`, so the follow before the next scene does not scroll after
them. Recorded departures, each pinned by a row that shows the editor's
behaviour:

| | Vim, evil | Here |
|---|---|---|
| The column | Evil (`evil-start-of-line` nil) and Neovim keep it; Vim under `startofline` goes to the first non-blank | The first non-blank, Vim's documented behaviour, since `dL` and `yH` are line-wise and `z RET` goes there too |
| `scrolloff` under an operator | Vim drops it, so `dL` reaches the last line shown | Kept, as evil's, so `dL` and `L` go to the same row |
| A view whose rows below the top margin, down to the bottom margin, all continue one line | Vim's `cursor_correct` puts the cursor on that line and scrolls | The start of the row the margin leaves, so the anchor stays |
| Onto a closed fold | Leaves it closed | Opens it, as every jump that lands in a folded range does here |

**`%`** (`:help %`): with no bracket on the line at or after the cursor,
and with no partner, it fails where it is and says nothing, as Vim only
beeps; an operator over it gives up. It is inclusive. A bracket after an
odd number of backslashes is escaped and matches only an escaped one,
which is Vim's rule without `cpo-M`. A bracket Vim guesses is quoted is
passed over, as under Vim's default `cpoptions` (without `cpo-%`): the
guess is made a line at a time, and reads the line's double quotes only
when there is an even number of them (`lean/Editor/Text.lean`, "Pairs").
One departure from Vim's default `cpoptions`, recorded and pinned by a row
that shows the editor's behaviour: `/* */` and `#if`, `#else`, `#endif`
are not matched, being a syntax tree's or a plugin's.

**The searches** (`:help /`, `:help n`, `:help star`), under Vim's default
options (`cpoptions` with `c`, `wrapscan`, `magic`, `noignorecase`):

- **The user types Vim's syntax**, a subset of it under `magic`, not the
  regex library's ([rust-library.md](rust-library.md), "Search, as
  built"), so `foo(` and `a|b` are literal, as in Vim. A pattern may cross
  lines (`foo\nbar`, `\_s\+`): the cursor rests on the match's first
  cell, or on its line's last character when the match starts on the line
  break, by the rest rule of the normal state.
- **Each step starts at the head, and a match that starts there is passed
  over**, so `/abab` in `|abababab` goes to `abab|abab`; a match that
  starts at the end of a line that is not empty counts as starting on its
  last character, so `n` moves on from it.
- **A search that wraps says so**: `search hit BOTTOM, continuing at TOP`
  forward, `search hit TOP, continuing at BOTTOM` back, as Vim warns. With
  no match it fails where it is and says `E486: Pattern not found: {pat}`;
  `n` and `N` with no last search say `E35: No previous regular
  expression`; `*` and `#` with no word in the line say `E348: No string
  under cursor`. A motion says these through `Vocabulary.To.said`, and the
  move command says them; under an operator a failure cancels the
  operator with it, as `operate: E486: Pattern not found: x`.
- **An empty pattern is the last search's pattern**, in the new
  direction (`:help last-pattern`). With no last search it is E35.
- **The last search is remembered as data** (`Vocabulary.To.search`,
  `EditorState.lastSearch`), pattern and direction, also when the search
  fails, as Vim keeps the pattern. `n` and `N` keep the last search as it
  was, so `N` does not change the direction, and `n` after `#` goes back. A search under an operator that fails is kept
  too: `d/nomatch` leaves `nomatch` for `n`, the operate command breaking
  off with the cursor where it was, as for the finds ("Operators as
  built").
- **`*` and `#`** search for the first of: the keyword under the cursor,
  the first keyword after it in the line, the run of punctuation under the
  cursor, the first such run after it. A keyword is a run of word
  characters, the text's class (as for `w`), not Vim's `iskeyword` table,
  a recorded departure beyond ASCII. The pattern is the word with
  `\ / . * $ ^ ~ [` escaped, with `\<` before it when it starts with a
  word character and `\>` after it when it ends with one, as Vim's
  `nv_ident` builds it. The search starts from the word's start, as Vim
  moves the cursor there first, so `*` passes over the word under the
  cursor; an operator still takes from the cursor, as Vim's `oap->start`
  is set when the operator key is typed.
- **Under an operator every search is exclusive**, so the two rules for an
  exclusive motion that ends in column 1 apply: `d*` from a line's start to
  the next line's start deletes the line, line-wise.
- **A search that lands inside a folded range unfolds it**, as every jump
  motion that does not fail does (`BufferId.reveal`), and the cursor rests
  on the match's first byte; one that fails unfolds nothing. Matches drawn
  as the last search's never unfold, and an incremental search's preview,
  once built, must not either ([text-and-display.md](text-and-display.md),
  "Folds, as built").
- **Every search is a jump** (`Vocabulary.Motion.jumps`): `/`, `?`, `n`,
  `N`, `*` and `#` record where they start from in the window's jump list
  when they find a match ("The jump list and marks").
- **`:nohlsearch` and the search highlight** (`:help 'hlsearch'`, `:help
  :nohlsearch`; `lean/Editor/State.lean`, "The search highlight";
  `packages/evil/Evil/SearchHighlight.lean`). The last search's matches are
  drawn in `search-match` only while the highlight is on, and it is off by
  default, as Vim 9.1's `nohlsearch` is. Config's `searchHighlight` turns
  it on; a command's choice (`search-highlight-mode`, the ex names
  `hlsearch`, on, and `hlsearch!`, a toggle of what is in effect) decides
  over config until the editor stops. `:noh` (and every spelling to
  `:nohlsearch`, since the ex line does not abbreviate) hides the matches
  until the next search, leaves the setting as it was, works while it is
  off, and says nothing. Any kept search shows them again: `/`, `?`, `n`,
  `N`, `*` and `#`, alone or under an operator, also one that fails with
  E486, as Vim's `do_search` resets `no_hlsearch` first. A `/` cancelled
  with `<Escape>` and a `*` with no word (E348) do not, nor does any other
  motion. Choosing the setting shows them again too, as setting
  `'hlsearch'` does. Pinned by `ModelTest.searchDecorationChecks` (the
  drawing) and `EvilTest.evilSearchHighlightChecks` (the commands and
  searches).
- **Case** (`:help /\c`, `:help 'ignorecase'`, `:help 'smartcase'`;
  `lean/Editor/State.lean`, "The search's case";
  `packages/evil/Evil/SearchOptions.lean`). A search keeps case by
  default, as Vim 9.1's `noignorecase` does. `\c` anywhere in the pattern
  folds and `\C` keeps case, `\c` winning when both appear; otherwise
  `ignorecase` folds, unless `smartcase` is on too and the pattern has an
  upper-case letter (one after `\`, `\_` or `\%` does not count, as in
  Vim's `pat_has_uppercase`). `smartcase` alone does nothing. Folding is
  Unicode simple case folding ([rust-library.md](rust-library.md), "Search,
  as built"). `*` and `#` fold by `ignorecase` and leave `smartcase` aside,
  and so do `n`, `N` and an empty pattern after them, as Vim keeps
  `no_scs` with the pattern. The settings are read when a search runs, so
  `n` after a change uses the new one, and the matches drawn fold as the
  search does. Config's `ignoreCase` and `smartCase` set them; a command's
  choice (`ignore-case-mode`, `smart-case-mode`; the ex names `ignorecase`,
  `noignorecase`, `ignorecase!`, `smartcase`, `nosmartcase`, `smartcase!`)
  decides over config until the editor stops. Pinned by `searchCaseRows`
  in `EvilTest.evilSearchChecks`, `EvilTest.evilSearchOptionsChecks` and
  `ModelTest.searchDecorationChecks`.
- **A recorded departure: the options' spelling.** Vim sets the options
  with `:set hlsearch`, `:set nohlsearch`, `:set hlsearch!`, `:set ic` and
  the like; `:set` is not built, so the ex names are `hlsearch`,
  `hlsearch!`, `ignorecase`, `noignorecase`, `ignorecase!`, `smartcase`,
  `nosmartcase` and `smartcase!`, with no short names (`ic`, `scs`). A
  plain `nohlsearch` is Vim's `:noh`, so it cannot also turn the option
  off: `hlsearch!` from on, or `search-highlight-mode` with `false`, does.
- **The search history** (`:help cmdline-history`, `:help c_<Up>`;
  `lean/Editor/History.lean`; `lean/Editor/State.lean`, "Histories"). `/`
  and `?` share one history of the lines typed (`Prompt.searchHistory`),
  at most 200, oldest dropped. A line is added when it is accepted, also
  when the search fails or runs under an operator, and when it is
  cancelled with `<Escape>`, as Vim adds a line abandoned so; an empty
  line is not, nor are `n` and `N`. A line typed again moves to the
  newest place; one typed after the other separator is another entry. `*`
  and `#` add their pattern (`\<word\>`) with no separator, as Vim's
  `nv_ident` adds it, `#`'s with each `?` escaped: so `* #` leaves one
  entry, and `\<word\>` typed after `/` or `?` is another. In the
  minibuffer `<ArrowUp>` and `<ArrowDown>` recall an older and a newer
  line that starts with the text before the bar, which is taken again
  after an edit while the place in the history is kept; `S-<ArrowUp>`,
  `<PageUp>` and `C-p` recall any older line and `S-<ArrowDown>`,
  `<PageDown>` and `C-n` any newer one. Older than the oldest it stays;
  newer than the newest puts back the text typed. A line recalled after
  the other separator has its separators turned (`?q/r?e` after `/` is
  `q\/r/e`); one `*` or `#` added has the prompt's separator escaped
  where it is not already (`?\/` after `?` is `\?\/`). The history lasts
  until the editor stops: Vim keeps it in viminfo, and keeping it across
  a restart is
  `rdm:task/session-restore-search-history`. Pinned by
  `ModelTest.historyChecks`, `ModelTest.promptChecks` and
  `EvilTest.evilSearchChecks` (`searchHistoryRows`).
- **Offsets and `;`** (`:help search-offset`, `:help //;`;
  `packages/evil/Evil/SearchCommand.lean`, `Evil/Motions.lean`). After a
  closing `/` (`?`): `+N`, `-N` or `N` lines from the match, to that
  line's first column (not its first non-blank), the first and last line
  at most; `e`, `s` or `b` with an optional `[+-]N` or `N` characters from
  the match's last character or its start, a bare sign being 1. A step
  goes over a line break to the next line's start or the line above's last
  character, rests on an empty line, and stops at the text's ends; steps
  are characters, not bytes. As Vim's `do_search`, a character offset is
  first taken from the cursor, so `n` does not stick, and the search starts
  from outside the text when that runs off it; `e` searches by the
  matches' ends, so a match under the cursor counts while its end is
  ahead. `n` and `N` reuse the offset; the empty line keeps the last
  pattern and offset, `//` the pattern with the offset typed after it,
  none when none is; a typed pattern, `*` and `#` set none. Anything after
  the offset but `;` is ignored. `;` and a `/` or `?` run another search
  from where the last one led, with the count each time and its own
  `smartcase`; an empty part is the pattern just set; the line is one
  motion and one jump, and keeps the last part, in the first part's
  direction. A part that fails (`E486`), or `;` followed by neither
  separator (`E386: Expected '?' or '/'  after ';'`), leaves the cursor
  where it was, the last part run kept. The pattern runs to its separator
  past a backslash's next character and a `[…]` collection, and in a `?`
  line `\?` is a literal `?`. Under an operator an `e` in any part makes
  the motion inclusive, a line offset in the last part line-wise, and
  otherwise it is exclusive, with the column-1 rules; `n` takes the reach
  of the offset kept. Departure: an `e` offset on an empty match (`/x*/e`)
  is not pinned. Vim's answer there (`abc` from column 2 lands on column
  1, from column 1 on column 3; `ab⏎cd` from `(1,1)` on `(2,1)`) follows
  how its `searchit` skips empty matches by their end; ours takes an empty
  match's last character to be the one before it. Pinned by
  `EvilTest.evilSearchCommandChecks`, `EvilTest.evilSearchChecks`
  (`searchOffsetRows`, `searchOperatorRows`) and `EvilTest.evilJumpChecks`;
  the search by a match's end and from outside the text by the text port's
  contract (`TextContract.seekAnswers`).
- **Not built**: `incsearch`; `:set`; and `:s`, `:g` and `gn`, which in
  Vim also show hidden matches again.

**The character finds** (`:help f`, `:help t`, `:help ;`):

- **They never leave the line.** A character on the next line is not
  found.
- **The character is the motion's argument** (`Vocabulary.From.argument`),
  the text the next key printed (`Bound.charMotion`, "What a key is bound
  to"). Run with none, by its name, by config or by a sweep, a find fails
  where it is.
- **The find is remembered as data.** `f`, `t`, `F` and `T` hand back the
  find they made (`Vocabulary.To.find`), also when they fail, and the move
  and operate commands keep it (`setLastFind`), as Vim keeps the character
  even when the motion fails, under an operator too: `dfz` on a line with
  no `z` keeps `z` for `;`, the operate command breaking off rather than
  giving up ("Operators as built"). It is global, as Vim's is. `;` and `,` hand
  back none, so `,` does not change the direction kept: `f x , ;` goes
  back and then forward again.
- **A till repeated with a count of 1 passes over the character beside the
  cursor**: Vim's default `cpoptions` has no `;`, so `t x ;` right before
  an `x` goes on to the next `x` (`searchc` sets `stop = FALSE`). With a
  count, as `2;`, the first step does stop at it.
- **Under an operator** `f` and `t` are inclusive and `F` and `T`
  exclusive; `;` and `,` take the reach of the motion they run, so `d,`
  after `t` is exclusive. `dtx` in `|ax` deletes the `a`.

- **The last line** (`Evil.lastLine`) is the last row a cursor may rest
  in outside insert state. It is the row before the empty last row of a
  text that ends in a line feed, and the last row otherwise. So it is row
  0 for the empty text and for a text that is one line feed.
- **A count is bounded by the text**: each motion that repeats stops when
  the position stops changing, and each turn is a request the interrupt
  flag guards, so `99999 w` on a large text can be interrupted.
- `gg` and `G` go to the first non-blank, which is Vim's default
  (`startofline`).
- **The move command** (`Evil.move`, registered under `move`): reads the
  primary range of its target's selection; hands the motion the window's
  wanted column when the range's head is where it was kept; asks the
  motion; rests the raw target by the rule of the call's report ("Where a
  cursor rests"); places one range with the report's shape, whose anchor
  is the old anchor when the report is selecting and the new head
  otherwise; and has the window keep the column the motion handed back,
  with the new head. Placing a marker is no edit, so a motion is no step
  of the history.
- **Several cursors are not built.** No command makes a second range. Each
  evil command reads the primary range and places one range.

**The oracle is Vim's documented behaviour, written out case by case; no
test runs Vim.**

- **The reference** is Vim 9.1's `motion.txt` (left-right motions, up-down
  motions, word motions) and `insert.txt` (`i a I A`), with the options a
  Vim started with no configuration has: `whichwrap=b,s` (so `h` and `l`
  stay on the line), `startofline`, `selection=inclusive`, `virtualedit`
  empty, `iskeyword=@,48-57,_,192-255`.
- **Each expected position is a string written by hand in the check**,
  with the cursor as `|`. For each motion the checks cover what applies to
  it: no count, a count of 1, a count inside the text, and a count past
  what the text has; the last character of a line, and the first; an empty
  line, as the start and as the target; a line of blanks only; the first
  line and the last line; the end of the buffer, with and without a final
  line feed; an empty text, and a text that is one line feed; for the word
  motions a run of punctuation beside a word (`foo.bar`, `foo(bar)`), a run
  of blanks, a line break between words, and leading blanks on the next
  line; a carriage return and line feed as the line break; and for `j`
  and `k` characters of two bytes before the cursor, where the cursor's
  column in cells is not its column in bytes.
- **A key string separates strokes with spaces** ("Key strings"), so a
  count and a two-key motion are written `2 w`, `9 9 G` and `g g`.

The table the checks are written from. `⏎` is a line feed, `␍⏎` a
carriage return and line feed, `⇥` a tab, and `|` the cursor. Each row
was run through Vim 9.1 (patches 1-1752) by hand, outside the suite, and
Vim agreed, except the rows with a carriage return, which Vim reads as
another file format and which follow from the cell, and the rows of
`g e`, `g E`, `g _`, `+`, `RET`, `-`, `_` and `|`, which were written from
Vim's `motion.txt` and evil's `evil-commands.el` and not run through Vim. The checks have more
rows of the same kinds than are listed here.

| Keys | Before | After |
|---|---|---|
| `l` | `a\|bc` | `ab\|c` |
| `l` | `ab\|c`, and `ab\|c⏎def` | unchanged |
| `1 l`, `2 l`, `3 l` | `a\|bc`, `\|abcd`, `\|abcd` | `ab\|c`, `ab\|cd`, `abc\|d` |
| `5 l` | `\|abc` | `ab\|c` |
| `h` | `ab\|c` | `a\|bc` |
| `h` | `\|abc`, and `abc⏎\|def` | unchanged |
| `1 h`, `2 h` | `ab\|c`, `abc\|d` | `a\|bc`, `a\|bcd` |
| `2 h` | `abc⏎de\|fg` | `abc⏎\|defg` |
| `5 h` | `abc⏎de\|f` | `abc⏎\|def` |
| `l` | `\|⏎abc` | unchanged |
| `w` | `foo \|bar baz` | `foo bar \|baz` |
| `w` | `foo \|bar`, and `foo \|bar⏎` | `foo ba\|r` (the last character) |
| `w`, `3 w`, `9 w` | `\|foo.bar  x` | `foo\|.bar  x`, `foo.bar  \|x`, `foo.bar  \|x` |
| `1 w`, `2 w` | `foo \|bar baz`, `\|foo bar baz` | `foo bar \|baz` |
| `9 w` | `\|ab cd ef` | `ab cd e\|f` |
| `w`, `3 w` | `\|foo(bar)` | `foo\|(bar)`, `foo(bar\|)` |
| `w` | `\|foo⏎⏎bar` | `foo⏎\|⏎bar` (stops on the empty line) |
| `w` | `\|foo⏎   ⏎bar` | `foo⏎   ⏎\|bar` (passes a line of blanks) |
| `2 w` | `\|ab cd⏎  ef` | `ab cd⏎  \|ef` |
| `w` | `a⏎\|⏎` | unchanged |
| `e` | `\|foo bar`, `fo\|o bar`, `foo ba\|r` | `fo\|o bar`, `foo ba\|r`, unchanged |
| `e` | `fo\|o⏎⏎bar` | `foo⏎⏎ba\|r` (passes the empty line) |
| `e` | `fo\|o  ` (two trailing blanks) | `foo \| ` (the last blank) |
| `1 e`, `3 e`, `9 e` | `\|a b c d e` | `a \|b c d e`, `a b c \|d e`, `a b c d \|e` |
| `2 e`, `9 e` | `\|ab cd ef` | `ab c\|d ef`, `ab cd e\|f` |
| `e` | `\|foo(bar)`, `fo\|o(bar)`, `foo\|(bar)` | `fo\|o(bar)`, `foo\|(bar)`, `foo(ba\|r)` |
| `b` | `foo b\|ar`, `foo \|bar`, `\|foo bar` | `foo \|bar`, `\|foo bar`, unchanged |
| `b` | `foo⏎⏎\|bar` | `foo⏎\|⏎bar` |
| `1 b` | `foo b\|ar` | `foo \|bar` |
| `2 b`, `9 b` | `foo.bar  \|x` | `foo\|.bar  x`, `\|foo.bar  x` |
| `b`, `3 b` | `foo(bar\|)` | `foo(\|bar)`, `\|foo(bar)` |
| `W` | `\|foo.bar  x` | `foo.bar  \|x` |
| `W`, `1 W`, `2 W`, `3 W`, `9 W` | `\|a.b c.d e.f gh` | `a.b \|c.d e.f gh` twice, `a.b c.d \|e.f gh`, `a.b c.d e.f \|gh`, `a.b c.d e.f g\|h` |
| `2 W` | `\|a.b c.d⏎  e.f gh` | `a.b c.d⏎  \|e.f gh` |
| `W` | `\|foo⏎⏎bar` | `foo⏎\|⏎bar` |
| `B` | `foo.bar  \|x` | `\|foo.bar  x` |
| `B`, `1 B`, `2 B`, `9 B` | `a.b c.d e.f \|gh` | `a.b c.d \|e.f gh` twice, `a.b \|c.d e.f gh`, `\|a.b c.d e.f gh` |
| `2 B` | `a.b c.d e.f g\|h` | `a.b c.d \|e.f gh` |
| `B` | `foo⏎⏎\|bar` | `foo⏎\|⏎bar` |
| `E` | `\|foo.bar  x` | `foo.ba\|r  x` |
| `E`, `1 E`, `2 E`, `9 E` | `\|a.b c.d e.f gh` | `a.\|b c.d e.f gh` twice, `a.b c.\|d e.f gh`, `a.b c.d e.f g\|h` |
| `9 E` | `\|a.b c.d e.f gh⏎` | `a.b c.d e.f g\|h⏎` |
| `E` | `fo\|o⏎⏎bar` | `foo⏎⏎ba\|r` |
| `0` | `  a\|bc` | `\|  abc` |
| `1 0 l` | `\|abcdefghijklmno` | `abcdefghij\|klmno` (the `0` is part of the count) |
| `^`, `3 ^` | `  ab\|c` | `  \|abc` |
| `^` | `\| ⇥ ` (blanks only), and `\| ⇥ ⏎x` | on the last blank |
| `$` | `\|abc⏎def` | `ab\|c⏎def` |
| `1 $`, `2 $`, `3 $` | `\|abc⏎def⏎ghi` | `ab\|c⏎def⏎ghi`, `abc⏎de\|f⏎ghi`, `abc⏎def⏎gh\|i` |
| `2 $` | `\|abc⏎def` | `abc⏎de\|f` |
| `5 $` | `\|abc⏎def⏎` | `abc⏎de\|f⏎` |
| `2 $` | `abc⏎\|def` (the last line), and `abc⏎de\|f⏎` | unchanged |
| `$` | `\|⏎abc` | unchanged |
| `2 $` | `\|abc⏎⏎ghi` | `abc⏎\|⏎ghi` |
| `j` | `abc\|d⏎x⏎abcd` | `abcd⏎\|x⏎abcd` |
| `1 j`, `2 j`, `3 j` | `a\|b⏎cd⏎ef⏎gh⏎ij` | `ab⏎c\|d⏎ef⏎gh⏎ij`, `ab⏎cd⏎e\|f⏎gh⏎ij`, `ab⏎cd⏎ef⏎g\|h⏎ij` |
| `2 j` | `a\|b⏎cd⏎ef⏎gh⏎ij⏎` | `ab⏎cd⏎e\|f⏎gh⏎ij⏎` |
| `1 k`, `2 k` | `ab⏎cd⏎ef⏎g\|h⏎ij` | `ab⏎cd⏎e\|f⏎gh⏎ij`, `ab⏎c\|d⏎ef⏎gh⏎ij` |
| `3 k` | `ab⏎cd⏎ef⏎gh⏎i\|j` | `ab⏎c\|d⏎ef⏎gh⏎ij` |
| `j`, `2 j` | `hé\|llo⏎world`, `é\|bc⏎def⏎ghi` | `héllo⏎wo\|rld`, `ébc⏎def⏎g\|hi` (a character of two bytes before the cursor is one column) |
| `k` | `abcdef⏎éö\|x` | `ab\|cdef⏎éöx` |
| `j k`, `j j` | `hé\|llo⏎x⏎héllo`, `hé\|llo⏎x⏎world` | `hé\|llo⏎x⏎héllo`, `héllo⏎x⏎wo\|rld` (the kept column is not in bytes either) |
| `j`, `k` | `a⇥\|b⏎0123456789`, `0123456789⏎a⇥\|b` | `a⇥b⏎01234567\|89`, `01234567\|89⏎a⇥b` (the display column after a tab, with the evil checks' tab width of 8, `EvilTest.evilIndentation`) |
| `j`, `k` | `世\|b⏎0123456789`, `0123456789⏎世\|b` | `世b⏎01\|23456789`, `01\|23456789⏎世b` (a wide character is two columns) |
| `j` | `0123\|456789⏎a⇥b`, `01\|23456789⏎a世b` | `0123456789⏎a\|⇥b`, `0123456789⏎a\|世b` (a column inside a tab or a wide character lands on it) |
| `j j k k` | `a⇥\|b⏎xy⏎0123456789`, `a世\|b⏎x⏎0123456789` | each as it started |
| `j j` | `abc\|d⏎x⏎abcd` | `abcd⏎x⏎abc\|d` |
| `j k` | the same | `abc\|d⏎x⏎abcd` (the acceptance criterion) |
| `j j` | `abc\|d⏎⏎abcd` | `abcd⏎⏎abc\|d` (across an empty line) |
| `5 j`, and `5 k` from the last line | `abc\|d⏎x⏎abcd` | the last line, and the first, in the same column |
| `j` on the last line, `k` on the first | | unchanged |
| `j` | `ab\|cd⏎xyz⏎` | `abcd⏎xy\|z⏎`, and a second `j` does not move |
| `2 j 2 j`, `j 3 j` | `ab\|cd⏎x⏎abcd⏎y⏎abcd` | `abcd⏎x⏎abcd⏎y⏎ab\|cd` |
| `j 2 j` | the same | `abcd⏎x⏎abcd⏎\|y⏎abcd` |
| `k 2 k`, `k 3 k` | `abcd⏎x⏎abcd⏎y⏎ab\|cd` | `abcd⏎\|x⏎abcd⏎y⏎abcd`, `ab\|cd⏎x⏎abcd⏎y⏎abcd` |
| `j h j`, `j l j` | `abc\|d⏎x⏎abcd` | `abcd⏎x⏎abc\|d` (a failed `h` or `l` keeps the column) |
| `k j` | the same | `abcd⏎\|x⏎abcd` (a failed `k` keeps it too) |
| `j h j` | `abc\|d⏎xy⏎abcd` | `abcd⏎xy⏎\|abcd` (an `h` that moves keeps none) |
| `j 0 j` | `abc\|d⏎⏎abcd` | `abcd⏎⏎\|abcd` |
| `j ^ k`, `j e k` | `abc\|d⏎x⏎abcd` | `\|abcd⏎x⏎abcd`, `abcd⏎\|x⏎abcd` |
| `j w j` | `abc\|d⏎x⏎abcd⏎abcd` | `abcd⏎x⏎abcd⏎\|abcd` |
| `$ j j`, then `k` | `\|abc⏎de⏎abcdef` | `abc⏎de⏎abcde\|f`, then `abc⏎d\|e⏎abcdef` |
| `2 $ k` | `abc⏎\|def` | `ab\|c⏎def` (a `$` that does not move keeps the line's end) |
| `G` | `a\|bcd⏎  xyz⏎` | `abcd⏎  \|xyz⏎` |
| `g g` | `abcd⏎  x\|yz` | `\|abcd⏎  xyz` |
| `1 G`, `2 G`, `3 g g`, `9 9 G` | `a⏎b⏎  c\|c⏎d` | on `a`, on `b`, on the first `c`, on `d` |
| `2 G` | `ab⏎⏎\|cd`, and `ab⏎   ⏎\|cd` | on the empty line, and on the last blank |
| `j G k k` | `abc\|d⏎x⏎abcd` | `\|abcd⏎x⏎abcd` (`G` keeps no column) |
| `g e`, `2 g e`, `9 g e` | `foo bar ba\|z` | `foo ba\|r baz`, `fo\|o bar baz`, `\|foo bar baz` |
| `g e`, `g E` | `foo.ba\|r` | `foo\|.bar`, `\|foo.bar` |
| `g e` | `foo⏎⏎\|bar`, `foo⏎   ⏎b\|ar` | `foo⏎\|⏎bar` (stops on the empty line), `fo\|o⏎   ⏎bar` (passes a line of blanks) |
| `g e` | `\|foo` | unchanged (fails) |
| `g _` | `a\|bc  `, `\|  ` (blanks only) | `ab\|c  `, unchanged |
| `2 g _`, `9 g _` | `\|ab⏎cd  ⏎ef`, `\|ab⏎cd  ⏎` | `ab⏎c\|d  ⏎ef`, `ab⏎c\|d  ⏎` |
| `g _ j` | `a\|bc  ⏎abcdefgh` | `abc  ⏎ab\|cdefgh` (`g _` keeps no column, unlike `$`) |
| `+`, `RET` | `a\|b⏎  cd⏎ef` | `ab⏎  \|cd⏎ef` |
| `2 +`, `9 +` | `\|ab⏎cd⏎  ef` | `ab⏎cd⏎  \|ef` |
| `+` on the last line, `-` on the first | | unchanged |
| `+` | `\|ab⏎   ⏎cd` | `ab⏎  \| ⏎cd` (on the last blank, as `^`) |
| `-`, `2 -` | `  ab⏎c\|d`, `  ab⏎cd⏎e\|f` | `  \|ab⏎cd`, `  \|ab⏎cd⏎ef` |
| `_`, `2 _` | `  ab\|c`, `\|ab⏎  cd` | `  \|abc`, `ab⏎  \|cd` |
| `2 _` | `ab⏎c\|d` (the last line) | unchanged (fails) |
| `\|`, `5 \|`, `9 \|` | `abc\|def`, `abcdef\|g`, `\|abc` | `\|abcdef`, `abcd\|efg`, `ab\|c` |
| `2 \|` | `\|é😀x`, `\|⇥x` | `é\|😀x`, `⇥\|x` (a column is a cell) |
| `j v j`, `j v <Escape> j`, `j i <Escape> j` | `abc\|d⏎x⏎abcd` | `abcd⏎x⏎abc\|d`, then `abcd⏎x⏎\|abcd` twice |
| every motion | the empty text, and the text of one line feed | unchanged, at 0 |
| `h`, `l`, `0`, `^`, `$` | `ab⏎\|⏎cd` (an empty line) | unchanged |
| `j`, `w`, `W`, `G`; `k`, `b`, `B`, `g g`; `e`, `E`, `2 $` | the same | `ab⏎⏎\|cd`; `\|ab⏎⏎cd`; `ab⏎⏎c\|d` |
| `l`, `j`, `w`, `e`, `W`, `E`, `$`, each also with a count of 3 | `ab⏎c\|d`, and `ab⏎c\|d⏎` (the last character) | unchanged |
| `h`, `b`, `B`, `0`, `^`, `G`; `k`; `g g` | the same | `ab⏎\|cd`; `a\|b⏎cd`; `\|ab⏎cd` |
| `k` | `ab␍⏎\|cd` | `\|ab␍⏎cd` |
| `$`, `l` | `a\|b␍⏎cd` | unchanged, on `b` |
| `w`, `b` | `foo \|bar␍⏎baz`, `foo␍⏎\|bar` | `foo bar␍⏎\|baz`, `\|foo␍⏎bar` |
| `i X <Escape>` | `ab\|c` | `ab\|Xc` |
| `i <Escape>` | `a\|bc`, `\|abc` | `\|abc`, unchanged |
| `a X <Escape>` | `a\|bc`, `ab\|c⏎def`, `\|⏎abc` | `ab\|Xc`, `abc\|X⏎def`, `\|X⏎abc` |
| `I X <Escape>` | `  ab\|c`, `\| ⇥ ` | `  \|Xabc`, ` ⇥ \|X` |
| `A X <Escape>` | `a\|bc` | `abc\|X` |
| `v $`, `v l`, `v j` (the head) | `a\|bc⏎def`, `ab\|c⏎def`, `abc\|d⏎x⏎abcd` | on the line break |

**Departures from Vim**, each recorded where it is decided and pinned by
its owner:

- **Word characters outside ASCII.** An em dash, an emoji and CJK text are
  word characters here and classes of their own in Vim: `w` from the start
  of `foo—bar baz` goes to `baz` here and to the dash in Vim. Recorded in
  [text-and-display.md](text-and-display.md), open question "Character
  classes for words outside ASCII". The rule is the text port's, so it is
  pinned there and nowhere else: by the library's own tests and by the
  text contract's word table, on the model and the library. Evil's checks
  use ASCII text for the word motions, and one text with `é` and `ö`, on
  which the two agree. They do not restate the rule: a fix to the table
  must break no evil check.
- **A cursor on a tab aims for the tab's first display column** ("The
  wanted column"). Vim's aims for its last.
- **A visual-state head on a last row with no line feed**, and **the empty
  last row after an insert** ("Where a cursor rests").
- **A count before `i a I A` is ignored** ("Insert state"). Vim repeats
  the insert.
- **`|` counts cells, not screen columns**: a tab or a double-width
  character is one column, where Vim's `|` counts screen columns. The
  display's goal is in pixels (`Display.linesFrom`), so a screen column
  would need a cell width the motion has no port for.
- **`|` keeps no wanted column.** Vim sets `curswant` to the column, so a
  `j` after `5|` aims for column 5 on a longer line; here it aims for the
  column the cursor rests in.
- **`|` counts from 1, as Vim's `[count]|` does, and not from 0 as evil's
  `evil-goto-column` (`move-to-column`) does**, where `5|` goes to the
  sixth character; with no count both go to the line's first. With a
  count past the line `d|` takes through the last character, exclusive to
  where the content ends, as evil's `move-to-column` does; Vim's
  `coladvance` stops on the last character and leaves it.
- **`ge` and `gE` fail only when they start at the text's start**, as
  evil's `evil-backward-word-end` does. Vim's `bckend_word` also fails when
  a count runs out at the text's start, though the cursor has moved there.
  What a word is for them is the text port's, as for `w` and `e`, so the
  open question on word classes outside ASCII
  (rdm:task/word-classes-outside-ascii) applies to them unchanged.
- **`{`, `}`, `(`, `)`, `[[` and `]]` follow evil where it and Vim
  differ** (vim-motions phase 2): a row of blanks only is a paragraph's
  boundary, where Vim's `{` and `}` stop only at an empty row; a count past
  the text stops at the text's start or end and does not fail, where Vim's
  fails when it cannot take the first step; a forward one fails at the last
  line's last cell or past it, and a backward one at offset 0, as evil's
  `evil-signal-at-bob-or-eob`, so `]]` on the last character fails where
  Vim's moves to the line's end; and `)` and `}` at the text's end go to
  where its content ends, so `d)` in the last sentence takes its last
  character, where Vim's `)` stops on it. Each was run through Vim 9.1.1752
  headless.

### Text objects as built

Status: built, by daily-driver-floor phase 4, with the angle brackets and
tags by the vim-motions roadmap's phase 4
(`packages/evil/Evil/Objects.lean`, over the text port's two pair questions,
`lean/Editor/Text.lean`, "Pairs", and the tag scanner
`packages/evil/Evil/XmlTags.lean`; pinned by `evilObjectChecks` and
`evilXmlTagChecks`).

Twenty-four text objects are vocabulary entries (`Vocabulary.TextObject`): a
name and a function from where it is asked (`Within`: the head, the count
and, in a visual state, the anchor) to what it covers (`Span`: a start, a
stop and a reach, Vim's own end and inclusiveness), or none. Each is a
literal port of Vim 9.1's `textobject.c`, and the tags of evil's
`evil-select-xml-tag`:

| Keys | Objects | Composed from | Count | Rule |
|---|---|---|---|---|
| `iw`, `iW` | `inner-word`, `inner-bigword` | Vim's cursor steps (`inc`, `dec`, `incl`, `decl`) and word walks (`fwd_word`, `end_word`, `bck_word`, `bckend_word`, `back_in_line`) over the text port, a cell's class by the text's word class | Each further count adds one word or one run of blanks | The word or the run of blanks under the cursor (`current_word`) |
| `aw`, `aW` | `a-word`, `a-bigword` | The same | Each further count adds a word and its blanks | The word and the blanks after it, or before it when none are after and they are no indent; on blanks, the blanks and the word after |
| `i"`, `i'`, `` i` `` | `inner-double-quote`, `inner-single-quote`, `inner-backquote` | The text port's `quoted` | 2 or more takes the quotes and no blanks | The quoted string round the cursor in its line, without its quotes (`current_quote`) |
| `a"`, `a'`, `` a` `` | `a-double-quote`, `a-single-quote`, `a-backquote` | `quoted`, and the line's cells for the blanks | Ignored | With its quotes and the blanks after it, or before it, indent included, when none are after |
| `i(` `i)` `ib`, `i[` `i]`, `i{` `i}` `iB` | `inner-paren`, `inner-bracket`, `inner-brace` | The text port's `unmatched`: back to the `count`th unmatched opening bracket, or, with none round the cursor, forward to the `count`th next one, and forward to its partner | The `count`th pair out | Between the brackets; from the line after an opening bracket that ends its line; when the closing bracket is at or before its line's first non-blank, up to the start of the line after the last that has content, so an operator takes whole lines (`current_block`) |
| `a(` `a)` `ab`, `a[` `a]`, `a{` `a}` `aB` | `a-paren`, `a-bracket`, `a-brace` | The same | The same | The pair with both brackets |
| `i<` `i>` | `inner-angle` | `unmatched` of the fourth kind of bracket, `<` `>`, as the blocks above | The `count`th pair out | As `i(`, between `<` and `>` (`current_block`) |
| `a<` `a>` | `an-angle` | The same | The same | The pair with both brackets |
| `it` | `inner-tag` | The elements the tag scanner reads from the text's bytes (`scanTags`, `pairTags`, `enclosingTags`) | The `count`th element out; none past them | Between the element's opening and closing tags (`current_tagblock`, `evil-select-xml-tag`); empty for an empty element |
| `at` | `a-tag` | The same | The same | The element with both tags |
| `is` | `inner-sentence` | Vim's `findsent` and cursor steps over the text port (`packages/evil/Evil/Boundaries.lean`) | Each further count adds a sentence or a run of white | The sentence under the cursor; on white between sentences, the white (`current_sent`). Never none: a count past the text stops at its end |
| `as` | `a-sentence` | The same | Each further count adds a sentence and its white | The sentence and the white after it, or before it when none is after; on white, the white and the sentence after it |
| `ip` | `inner-paragraph` | Vim's `linewhite` over the text's rows (`blankRow`), as whole rows | Each further count adds a paragraph or a run of blank rows | The paragraph's rows, or the run of blank rows under the cursor (`current_par`). None when the count runs past the text |
| `ap` | `a-paragraph` | The same | Each further count adds a paragraph and the blank rows after it | The paragraph and the blank rows after it, or before it when none follow; on blank rows, they and the paragraph after them |

- **A row of blanks only is a blank row** for `{`, `}`, `ip` and `ap`, as
  Vim's `linewhite` makes it for the objects and evil's paragraphs make it
  for the motions; Vim's `{` and `}` stop only at an empty row.
- **Under an operator** an object is taken as a motion's target is, from
  the span's start with the span's reach (`packages/evil/Evil/Operators.lean`, "A
  text object under an operator"): Vim's exclusive-linewise rule and Vi's
  rule for a deletion over lines apply, as Vim applies them, so `d i {`
  over lines is line-wise and `d a w` of a word alone on its line takes the
  line. An object that covers no cell first moves the cursor to its start,
  as `d i (` on `f|()` leaves `f(|)`. An object that is not there gives
  the command up, nothing taken.
- **In a visual state** (`v`, `V`) an object's keys are `Edit.select`,
  which runs `select-object`: the selection becomes one charwise range,
  from the span's start to its head, and `V` enters `v`, as Vim's objects
  make a line-wise selection characterwise. A selection of one cell is the
  object under the cursor. A wider one is extended from its head: a word
  object by one more, backward when the head is before the anchor; a block
  object from the selection's low end, and by the next pair out when the
  block found is no bigger. An object that is not there leaves the
  selection and says nothing, as Vim beeps; after `V` the command gives up
  so the view stays in `visual-line`. A sentence object extends a wider
  selection by sentences, as a word object does. `ip` and `ap` are
  line-wise (`:help ap`, "When used in Visual mode it is made linewise"):
  the span's reach is `lines`, the selection becomes one line-wise range,
  and `v` enters `V` (`Bound.textObject` with `lines`,
  `StateRecord.lineObjectEnters`); a selection of more than one line is
  extended from its head by a paragraph, on or back, and made line-wise
  too, as evil makes it (a recorded departure from Vim, below).
- **Blocks search forward** with no pair round the cursor, for every kind,
  and across lines: Vim 9.1's `:help ib` ("If the cursor is not inside a
  () block, then find the next `(`"), which the installed Vim 9.1.1752
  does for `[` and `{` too. An escaped bracket is passed over (`cpo`
  without `M`), and an empty inner block is none in a visual state.
- **Quoted brackets are passed over on the way to a block's closing
  bracket** and not on the way back to its opening one, as Vim 9.1's
  `current_block` walks back with `cpo` set to `%` and forward with the
  default `cpo`: in `(a "b|)" c)`, `d i (` takes `a "b)" c`. A visual
  selection extended to the next pair out walks both ways with the
  default `cpo`, as Vim's does.
- **What a tag is**: an opening tag is `<`, a name (bytes that are no
  blank, `>`, `/` or `<`, the first no `!` or `?`), then `>`, or a blank or
  `/` and attribute text to the first `>` outside a `"..."` or `'...'`
  value, over lines if need be; an opening tag whose last non-blank before
  `>` is `/` closes itself and is skipped; a closing tag is `</`, a name,
  any blanks and `>`. Anything else at a `<` is no tag (`a < b`, `<>`,
  `<!-- -->`, `<!DOCTYPE html>`, `<?xml ...?>`), and a `<` inside a tag's
  quoted value is not read. Comments are not parsed: a tag inside one
  counts, as in evil and Vim.
- **How tags pair**: one walk from the text's start with a stack of open
  tags. A closing tag closes the nearest open tag of its name, compared
  ASCII case-insensitively, and drops the open tags above it, which never
  closed (evil's free openers); one with no open tag of its name is passed
  over (evil's free closing tag).
- **A tag object takes the element round the cursor**: of the elements
  whose outer range holds the cursor's cell, innermost first, the
  `count`th, so a cursor on either tag is in that element; none when the
  count runs past them, and none with no element round the cursor, as
  neither evil nor Vim searches forward for a tag. In a visual state, of
  the elements round the area's low end, the first from the `count`th out
  whose closing tag does not start before the area's last cell, as Vim's
  `current_tagblock`. The count is taken first and the area covered from
  there, not the other way round, so over `<a><b>x|y</b></a>`
  `v l l l l 2 i t` passes `b` by the count and selects `a`'s inside,
  as Vim and evil both do. An inner span no bigger than the area takes the tags
  too, so `v i t i t` selects the element and a third `i t` the one round
  it; an empty inner span is none. Under an operator the span is exclusive
  and taken by the operate command's rules, as every object's.
- **Dot repeat** replays an operator over an object by name, from where
  the cursor is then, with a count typed before `.` in place of the
  change's.
- **Recorded departures**, each pinned by a row that shows the editor's
  behaviour:
  - A quote object over a visual selection wider than one cell is not
    built (Vim's "another string is included"): there is none, and the
    selection is as it was.
  - Word classes beyond ASCII are the text's word class as it stands.
  - A `>` inside a single-quoted attribute value does not end a tag; evil
    reads only double quotes there, and ends `<a t='1>2'>` at its first
    `>`.
  - An unquoted `/` inside an opening tag (`<a href=x/y>`) does not make it
    self-closing; only a `/` last before its `>` does. Evil's `[^"/>]`
    makes such a tag no tag.
  - `<!...>` and `<?...>` are no tags; evil reads them as openers that
    never close, which pair with nothing either way.
  - Tag names pair ASCII case-insensitively (`<B>x</b>`), as Vim's `\c`
    does; evil's walk forward compares names exactly.
  - A count past the elements round the cursor gives up, as Vim's does and
    as this editor's blocks do; evil's `evil-select-block` falls back to
    the innermost element. A visual area that ends past the closing tags
    round its low end is no object either, as in Vim, where evil falls
    back the same way.
  - Tags pair by one walk from the text's start; evil scans from the
    cursor both ways and keeps the tightest pair, which can differ in
    unbalanced text.
  - `d i t` over an element whose closing tag starts a line keeps that
    line's line break: the span stops at the line's start, so the
    operate command takes it up to the line before's end, and
    `<div>\n  text\n</div>` becomes `<div>\n</div>`. Vim and evil take an
    inclusive span through the line break and leave `<div></div>`.
  - In a visual state a third `i t` over `v i t i t` selects the element
    round the one selected, as Vim's does; evil's goes back to the
    innermost element's inside. A tag or block found from a head before
    its anchor is left forward, as Vim leaves it; evil leaves it backward.
  - An empty inner tag span in a visual state is none, as evil's is; Vim
    takes the element with its tags.
  - `i<` is Vim's `current_block`, as the other blocks here; evil's
    `evil-inner-angle` is `evil-select-paren`, whose inner is
    `exclusive-line` and which reads strings and comments by the buffer's
    syntax.
  - `V i p` and `V a p` over a `V` area of one line take the paragraph
    under it, as from `v`; Vim's `current_par` extends such an area by
    one more paragraph (`VIsual_mode == 'V'`).
  - `i p` and `a p` that extend a `v` area of more than one line make it
    line-wise and enter `visual-line`, as evil does: evil's text objects
    change the visual state's type to their own
    (`evil-text-object-change-visual-type`, `t` by default, applied in
    `evil-define-text-object`), and `evil-a-paragraph` and
    `evil-inner-paragraph` are `:type line`. Vim 9.1's `current_par`
    keeps an area it extends charwise, so in a/blank/b/c with the cursor
    on c, `v k a p d` deletes all four lines here and leaves one empty
    line in Vim.

#### The syntax tree's objects

Status: built, by the syntax-tree-sitter roadmap's phase 3
(`packages/evil/Evil/TreeObjects.lean`; pinned by `treeObjectRuleChecks`,
`evilObjectChecks`, `ContractTest`'s rows over `tests/syntax/rust/objects.rs`
and `ConfigTest`'s `v a f`, and `v i f` from a `fn` line, through a host of
the Vim scheme).

Six more entries of `Evil.objects` (which is `Evil.vimObjects`, the
twenty-four above, and these) take their ranges from the syntax tree of a buffer's
text: the captures of the text objects query its major mode keeps
(`Mode.SyntaxTree.textObjects`, the tree's own or its declared grammar's), asked of the
library as plain rows (`SyntaxTree.capturesOf`), the rule Lean's:

| Keys | Objects | Captures read | Rule |
|---|---|---|---|
| `af`, `if` | `a-function`, `inner-function` | `function.outer`, `function.inner` | The function round the cursor; inside, its body |
| `ac`, `ic` | `a-class`, `inner-class` | `class.outer`, `class.inner` | The class round the cursor (a struct, enum, union, trait, impl or mod in Rust); inside, its body |
| `aa`, `ia` | `an-argument`, `inner-argument` | `parameter.inner` | The argument round the cursor, with its separator; alone |

- **The rule** (`TreeObjects.choose`): the nodes of the object's outer
  capture, each range once; those enclosing the selection (`start ≤ low`,
  `high < stop`), smallest first; in a visual state with a selection wider
  than one cell, a node no bigger than the selection passed over for the
  next one out, as block objects do; the `count`th (1 with none typed),
  too few being no object; and for `if` and `ic` the longest inner row
  within the chosen node, asked again over the node's own range so that a
  cursor on a `fn`, a `struct` or a closure's parameters, outside the
  inside, still has it, none being no object (a unit struct, a signature
  with no body).
- **Inside brackets**: an inner range that starts with an opening bracket
  and ends with its partner is Vim's inner block between them
  (`Evil.innerBetween`, which `i{` runs too, factored out of
  `currentBlock`); any other inner range is taken as it is, exclusive (a
  closure whose body is an expression).
- **Outer objects** are the node's range, exclusive. `d af` of a function
  that fills its lines takes them whole, by `d`'s own rule over lines (a
  charwise span from a line's indent to the end of a later line); `c` and
  `y` take it charwise.
- **The separator** of `aa`: a comma after the argument (blanks before it
  allowed) is taken with the blanks after it, line breaks included, up to
  the next non-blank; otherwise a comma before it, blanks and line breaks
  between allowed; otherwise the argument alone.
- **No object** where the syntax tree port refuses: a text with no syntax
  tree, one whose mode keeps no text objects query, and one whose last
  edit's tree is not yet delivered ("A structural question before its
  reparse", `docs/design/README.md`). Under an operator the command gives
  up (`noObjectHere`); in a visual state the selection stays.
- **Open points**: a node found forward when none encloses the cursor, as
  `ib` finds the next pair; `d af` taking whole lines when the function
  fills them under `c` and `y` too; text objects inside injected layers
  (`vaf` in a Markdown fence finds nothing); and a macro or `.` that runs an
  object right after an edit, before its reparse is delivered.
- **Lean's text objects query** (`packages/languages/grammars/queries/lean/textobjects.scm`)
  holds one name, `declaration.outer`, a top-level declaration, which the
  REPL's `repl-send-declaration` reads, not evil: none of the six objects
  above is found in a Lean buffer ([`repl.md`](repl.md), "Send to the
  REPL").

### Operators as built

Status: built, by the command loop's phase 13
(`packages/evil/Evil/Operators.lean`, `packages/evil/Evil/Registers.lean`,
`packages/evil/Evil/Motions.lean`; pinned by `evilOperatorChecks`,
`evilSelectionChecks`, `evilRegisterChecks` and `evilOpenChecks`). `=`
is built by language-modes phase 3 (pinned by `evilIndentChecks` and
`EvilTest.Linked.evilIndentChecks`). The case operators `gU`, `gu` and
`g~` and the shift operators `>` and `<` are built by vim-edits phase 3
(pinned by `evilCaseChecks` and `evilShiftChecks`). The format operators
`gq` and `gw` and the filter operator `!` are built by vim-edits phase 5
(pinned by `evilFillChecks`, `evilFormatChecks` and `evilFilterChecks`).

**The oracle is Vim's documented behaviour, written out case by case; no
test runs Vim.** The reference is Vim 9.1's `motion.txt`, `change.txt`,
`insert.txt` and `repeat.txt`, with the options a Vim started with no
configuration has (`cpoptions=aABceFsz`, `selection=inclusive`,
`startofline`, `noautoindent`). Each expected result is written by hand in
a check: the keys, the text before with the cursor, the text after with
the cursor, the unnamed register and whether it is line-wise. The unnamed
register holds a sentinel before the keys, so a register left as it was
is seen. Every row was run through Vim 9.1 by hand, outside the suite,
when the phase was planned.

- **The operator × motion table** is five situations of 198 cases, each of
  the 22 motions that take no argument under each of `d`, `c`, `y`, `=`,
  `gU`, `gu`, `g~`, `>` and `<`: no
  count; a count of 2; the cursor on an empty line; and the cursor on the
  buffer's last character, on a text that ends in a line feed and on one
  that does not, because the empty last row makes those two cases here.
  Each situation is one text and one cursor, and every motion is run from
  it with each operator (`ModelTest.operatorTable`). A check that reads
  the default tables holds it complete: the pairs of keys each situation's
  rows have are exactly the product of the operators' keys and the
  motions'. The situations' buffer has no language, so every `=` row is
  the indent operator giving up (`Evil.cannotIndent`); what `=` does over
  a motion with indent levels is `evilIndentChecks`'s, and the find,
  search and text-object tables each have `=` rows over a JSON text the
  model's tree indents. The rows of the case, shift, format and filter
  operators, in this table and in the find, search and text-object
  tables, are derived from `y`'s (`EvilTest.derivedFromYank`): they take
  exactly the stretch `y` takes, so a case row maps the text `y`'s
  register holds where `y` left the cursor, or from the cell after the
  cursor when that text starts with a line break that is not at the
  cursor (a stretch that starts at a line's end, the cursor resting on
  the cell before it, as after `g k` to a shorter line), and a shift row
  shifts the rows that text covers by a test rule that holds for indents
  under one unit, as the situations' are; a format row refills those rows
  and a filter row opens the ex line over them. A rule whose premise misstates
  where the stretch starts is corrected in the rule; a derived row the
  editor fails is a difference to write by hand.
- **A sweep beside it** (`ModelTest.operatorSweep`) presses every operator
  key with every motion key, with no count and with a count of 2, from
  every resting position of a few texts: nothing is refused, the cursor
  rests where normal state lets one after `d` and `y`, `y` leaves the
  text, and `u` restores a text that changed, and the cursor. It reads
  the tables, so it covers a key added later.

**What an operator takes** (`Evil.stretch`). `p` is the head and `t` where
the motion's `taken` leads. The rules, in order, each from Vim's
documentation:

| # | Rule | Source |
|---|---|---|
| R1 | A motion that failed cancels the operator, and the cursor is left where the motion got to | Vim cancels the operator; its documents do not say it in one place |
| R2 | Reach `lines`: the stretch is the lines of `p` and `t`, and those between | `motion.txt`, `linewise` |
| R3 | Otherwise it is cells from the lower of `p` and `t` to the higher. Reach `inclusive` takes the cell at the higher end too, unless that end is where its line's content ends | `motion.txt`, `inclusive`, `exclusive` |
| R4 | The stretch stops no later than where the last line's content ends | The empty last row is no line here; Vim cannot address the last line's line feed |
| R5 | Reach `exclusive`, the stretch stops at a line's start, and it starts on an earlier line: when it starts at or before its line's first non-blank, it is the lines from its first to the line before its stop. Otherwise it stops where the line before ends | `motion.txt`, the two exceptions under `exclusive`, and `exclusive-linewise` |
| R6 | For an operator with `linesOverBlanks` (`d`): cells that start at or before their line's first non-blank, stop on a later line, and have only blanks between their stop and that line's end are that many whole lines | `change.txt` under `d` (`cpo-z`, in the default `cpoptions`) |
| R7 | Otherwise the stretch is those cells, with the motion's reach | |

What each motion says of itself:

| Motion | Reach | `taken`, where it is not `target` | Fails |
|---|---|---|---|
| `left`, `right` | exclusive | | Never. `right`'s raw target is the line break at a line's last cell, so `dl` there takes that cell |
| `down`, `up` | lines | | On the last line, and on the first. A count past the text stops at the last line and does not fail |
| `word-forward`, `bigword-forward` | exclusive | The last step stops where its line's content ends, and from an empty line it goes to the next line's start. For an operator that replaces, on a cell that is neither a blank (a space or a tab) nor a line break: the end of the word under the cursor, counted as the first, then `count - 1` word ends on, with reach `inclusive` | Never |
| `word-backward`, `bigword-backward` | exclusive | | When a step is asked of it at offset 0: when it starts there, and when it has come to rest on an empty first line with steps left over, which is a failure after the motion moved |
| `word-end`, `bigword-end` | inclusive | | Never |
| `line-start` | exclusive | | Never |
| `line-first-non-blank` | exclusive | On a line of blanks only, the line's last blank | Never |
| `line-end` | inclusive | | With a count above 1 on the last line |
| `first-line`, `last-line` | lines | | Never |
| `word-end-backward`, `bigword-end-backward` | inclusive | | When it starts at offset 0, as evil's `evil-backward-word-end` signals; one that reaches offset 0 with steps left over has not failed |
| `line-last-non-blank` | inclusive | | As `line-end`: with a count above 1 on the last line |
| `next-line-first-non-blank`, `previous-line-first-non-blank` | lines | | On the last line, and on the first, a fold that reaches either counting as that line. A count past the text stops there and does not fail |
| `lines-first-non-blank` | lines | | With a count above 1 on the last line |
| `to-column` | exclusive | | Never |

- **`cw` is `ce` with one difference**: on a word's last character `cw`
  changes that character, where `ce` goes on to the next word's end. On a
  blank `cw` is `dw`; on an empty line it changes the line. Whether the
  cursor is on a word's last cell is asked of the motions: it is when the
  next word's start is not after the next word's end.
- **`dw` on the last word of a line** takes the word and the blanks after
  it, and not the line break. **`dw` on an empty line deletes the line**:
  the last step goes to the next line's start, and R5 makes it that line.
- **The doubled operator** is the lines from the head's to `count - 1`
  lines below, stopped at the last line.
- **On the last line with a count above 1 the doubled operator gives up**
  (`Evil.noLineBelow`), as Vim cancels it: `2dd`, `2cc`, `2yy`, `d2d` and
  a `dd` replayed there with a count take nothing, leave the register,
  begin no insert and are not the last change.
  - Vim's doubled operator goes down `count - 1` lines first, and going
    down fails on the last line. That is the rule of `j` under an operator
    with a count one less, and `d2$` gives up there for the same reason.
  - It holds in a text of one line and in the empty text, whose one line
    is the last. A count of 1 never fails.
  - Run through Vim 9.1 by hand, outside the suite, when the rule was
    built (`evilOperatorChecks`, `evilRepeatChecks`).
- **A selection** is what it covers: a selection of the line shape is the
  lines of its two ends; any other is what the text port says its range
  covers (`TextId.extents`), with R4 applied and R5 and R6 not, as Vim
  applies neither in Visual mode. A count is ignored.
- **Rows are asked in cells**, and line starts, line ends and cells of the
  motion primitives, so a carriage return and line feed is one line break
  throughout.
- **Set aside: clamping inside the motion.** The move command needs the
  raw target unchanged, and R4 to R6 need both ends.

**What `d`, `c` and `y` do with a stretch** (the three operators' `act`):

| | Cells that are not empty | No cell | Lines |
|---|---|---|---|
| **`d`** | The register is the cells' text. They are deleted. The cursor goes to their start, rested | Nothing is done, and the register is as it was | The register is the lines, line-wise. They are deleted. The cursor goes to the first non-blank of the line now where the first was, or of the last line when there is none |
| **`y`** | The register is the cells' text. The cursor goes to their start, rested | The register is the empty text. The cursor stays | The register is the lines, line-wise. The cursor goes to the operand's `rest`, rested |
| **`c`** | The register is the cells' text. They are deleted. The selection is a bar at their start | Nothing is deleted. The register is as it was, unless the reach is `inclusive`, when it is the empty text. The selection is a bar at the head | The register is the lines, line-wise. The text from the first line's start to where the last line's content ends is deleted, so one line break stays. The selection is a bar at that line's start |

**What `=` does** (`Evil.indent`, the operator `indent`; pinned by
`evilIndentChecks` on the models and `EvilTest.Linked.evilIndentChecks` over the
library's Rust grammar):

- **It acts on whole rows**, as Vim's `=` does: lines from `==` (with a
  count), a linewise motion (`=j`, `=G`, `gg=G`) or `V`; and for cells,
  from a charwise motion, a text object (`=af`) or `v`, the rows of the
  first cell through the last, or the first cell's row for an empty
  stretch.
- **Each row's leading whitespace becomes its level in the buffer's indent
  unit** (`TextId.reindentEdits`, `Indent.reindent`, `lean/Editor/Indent.lean`):
  a blank row's becomes nothing, as Vim's `=` and rustfmt leave one; a row
  whose level is none, inside a multi-line string or block comment, keeps
  its own; a row already right is not touched. The unit is the buffer's
  indentation's (`Target.indentUnit`, through `indentationOf`,
  "Indentation and tab width").
- **One edit, one undo step.** Every row's edit is one transaction that
  carries the selection from before the command
  (`Target.replaceEachCarrying`), so one `u` gives back the text and the
  cursor. With no edit there is no transaction, and only the cursor moves.
- **The cursor** goes to the first non-blank of the first row, rested, as
  Vim's `op_reindent` leaves it. The window keeps no wanted column.
- **No register** is read or written; a register named before `=` is
  taken and ignored, as in Vim.
- **`.` replays it** over the same rows from the cursor, its count
  replaced by one typed before `.`; over a visual selection it is not
  repeated (`notRepeated overSelection`), as for any operator.
- **With no levels to read it gives up** (`Evil.cannotIndent`), having
  changed nothing, and is not the last change: a buffer with no syntax
  tree (`indent: this buffer has no syntax tree`), a tree that keeps no
  indents query (`indent: its language has no indents query`, JSON,
  Markdown and TOML today), or a text whose last edit's tree is not delivered yet
  (`indent: the syntax tree is not parsed yet`).
- **A recorded departure**: Vim's own `=` reads `indentexpr` or `cindent`;
  ours reads the language's indents query, so its levels are the query's.

- **The empty-stretch column is Vim's**, quirks included: `yh` at a line's
  start empties the register, `dh` leaves it, and `c$` on an empty line
  empties it where `ch` and `cl` do not.
- **In an empty text `d` and `c` do nothing to the text or the register**
  (`c` still begins an insert), and `yy` there yanks one line break,
  line-wise.
- **`rest`** is the lower of the head and the motion's target for a motion
  (so `yk` and `ygg` move the cursor up and `yj` and `yG` leave it), the
  head for the doubled operator, and for a selection the stretch's start
  for cells; for lines, the start of the anchor's line when the head is
  not before the anchor, and the head otherwise.
- **A line-wise register's text** is the lines from the first line's start
  through the last line's line break, and the buffer's line ending is
  added when the last line has none. This and the line-wise deletion's
  rule below are the core's, of any scheme (`TextId.wholeLines`,
  `lean/Editor/Text.lean`, "Whole lines"), and pinned there
  (`ModelTest.wholeLinesChecks`); evil and the kill commands both read
  them.
- **The window keeps no wanted column after an operator.**
- **`c` begins an insert only when a key that enters insert state runs
  it.** It leaves one range of the shape its call's report says. Run by
  its name in normal state it deletes and the cursor rests there.

**The text's last line.** A text that ends in a line feed has an empty
last row, which is no line ("Where a cursor rests"). Three consequences,
each with one rule:

- **Cells never take the last line's line feed** (R4). Without it `de` on
  the last word of `ab⏎` would leave `a` with no final line feed.
- **A line-wise deletion leaves the text ending the way it ended.** The
  lines go from the first line's start through the last line's line
  break. When the last of them is the text's last line and has no line
  break, the line break before the first goes instead, so `dd` on the
  last line of `a⏎b` leaves `a`, and on `a⏎b⏎` leaves `a⏎`. Deleting
  every line leaves the empty text.
- **A put below the last line of a text with no final line feed** puts the
  buffer's line ending and then the register's lines without their last
  line break, so `yyp` on `ab` leaves `ab⏎ab`. The line break left out is
  the whole one, a carriage return and line feed included, and the one put
  first is the buffer's: both are pinned on a buffer whose lines end in a
  carriage return and line feed, for the unnamed register and for a text
  read from the clipboard.

**A motion that fails cancels the operator** (`Evil.cannotMove`). Vim
cancels the operator: nothing is deleted or yanked, the register is as it
was, `c` begins no insert, the edit is not what `.` repeats, and the
cursor is where the motion got to. Here, either way, the scheme goes back
to its state at rest, so the view is not in insert state and the last
change is what it was ([concurrency.md](concurrency.md), "Foreground:
commands"):

- **Where the motion did not move, the command gives up** and the loop
  rolls it back: `dj` on the last line, `dk` on the first, `d2$` on the
  last line, `db` at the text's start. When the motion handed back a find
  or a search to keep, the command breaks off instead, with the cursor
  and the wanted column as they were, so the find or the pattern is kept
  as Vim keeps it: `dfz` on a line with no `z` leaves `z` for `;`, and
  `d/nomatch` leaves `nomatch` for `n`. Nothing else has changed by then,
  so nothing else is kept.
- **Where the motion moved before it failed, the command places the
  cursor and breaks off**, which rolls nothing back. A counted `b` or `B`
  that comes to rest on an empty first line with steps left over fails
  there, and Vim leaves the cursor on that line: `d3b` on the `c` of
  `⏎ab cd` leaves the cursor on the empty first line and the text and the
  register as they were. The cursor is one range of the shape the
  selection had before the command, rested as normal state rests one, and
  the window keeps no wanted column. They are the only motions that ship
  that fail after moving. A replayed change breaks its replay off the
  same way ("The last change").
- **What does not fail**, as in Vim: `dh` at a line's start, `dl` on an
  empty line, `d0` and `d^` where the cursor is, and `dw` and `de` at the
  text's end take no cell or the last cell. With a count they cannot go
  the whole way of, `w W e E` take what there is, `h` and `l` the cells
  the line has, `j` and `k` stop at the last line and at the first, and
  `$` at the last line's end.
- **How it was verified.** The rows of `b B` that fail after moving, of
  each other motion with a count past what the text has, and of `.` after
  a cancelled operator were run through Vim 9.1 by hand, outside the
  suite, when the review of the phase was answered; the editor's results
  for the same rows are pinned by `evilOperatorChecks` and
  `evilRepeatChecks`.

**`x`, `p`, `P` and the single-key edits.**

- **`x` is `dl`** (`Evil.deleteChar`): the operate command's own path,
  with the operator `delete` over the motion `right`, the call's count and
  register. It has no rule of its own.
- **`p` and `P` put a register** (`Evil.put`): the unnamed one, or the
  clipboard's text ("Registers"). Char-wise, `P` inserts at the head and
  `p` after the cursor's cell, or at the head on an empty line; the
  cursor goes to the last cell put when the text holds no line break, and
  to the first cell put when it holds one. Line-wise, `P` inserts the
  lines at the start of the cursor's line and `p` at the start of the
  next; the cursor goes to the first non-blank of the first line put.
  The text is put `count` times. A register that holds nothing, a
  clipboard that holds no text and one that is refused each give the
  command up. A put in place of a visual selection is the operator
  `replace`, which the Edit menu's Paste runs there: it fetches the
  register first, puts its text in place of the selection, and sets the
  unnamed register to the replaced text without `store`, so that text
  never reaches the clipboard. The visual tables do not bind `p` and `P`
  to it. A line-wise text put in place of a character-wise selection goes
  in as it is, where Vim would split the line.
- **`D`, `C`, `Y`, `S`, `s` and `X` are `d$`, `c$`, `yy`, `cc`, `cl` and
  `dh`** (`Bound.composed`, "What a key is bound to"), with no rule of
  their own, so the counts follow from the composition as in Vim and evil:
  `3D` is `d3$`, to the end of the line two below, and gives up past the
  last line as `d2$` does; `3Y` is `3yy`, `3S` `3cc`; `3s` is `c3l` and
  `3X` `d3h`, each stopped at the line's end or start, and `X` at a line's
  start deletes nothing and leaves the register.
- **`r` replaces the cells under the cursor** (`Evil.replaceChar`,
  `replace-char`, `packages/evil/Evil/Characters.lean`): bound with
  `Bound.charCommand`, it replaces `count` cells, 1 with no count, with the
  character the next key names, in one edit, and the cursor rests on the
  last one replaced. With fewer cells before the line's end, an empty line
  included, it gives up and nothing changes, as Vim's fails. The register
  named is ignored, as Vim's `r` takes none. A line break is never
  replaced.
- **`~` toggles the case of the cells under the cursor and advances**
  (`Evil.invertChar`, `invert-char`): `count` cells, 1 with no count,
  stopped at the line's end, so a count past the line toggles what there
  is, and the cursor rests past them, or on the line's last cell. On an
  empty line it gives up.
- **`J` and `gJ` join lines** (`Evil.join`, `Evil.joinRaw`, the operators
  `join` and `join-raw`, `packages/evil/Evil/Operators.lean`): bound with
  `Bound.composed` over lines, as evil's `evil-join` is an operator over
  `evil-line`, so the count, `.` and `u` follow from the composition. They
  join the cursor's line and `count - 1` below, at least two lines, so `J`
  and `2J` are one; a count past the text stops at the last line. `J`
  drops the next line's leading blanks and puts one space at the join
  (`Evil.joinSeparator`, Vim's `do_join`), none when the line joined so
  far is empty or ends in a blank, when the next line is empty or
  blank-only, or when its text starts with `)`. `gJ` takes the line
  breaks only. A CRLF line break goes whole. All the joins are one edit,
  so one `u`; the cursor goes to the last join, on the space put or the
  first character the last line brought, rested. No register is read or
  written. On the last line, with no line below, they give up (`no line
  below`) and nothing changes.
- **`gU`, `gu` and `g~` map the case of what they take** (`Evil.casing`,
  the operators `upcase`, `downcase` and `invert-case`, over
  `Evil.upcase`, `Evil.downcase` and `Evil.invertCase`): cells as they
  are, and lines from the first's start to where the last's content ends,
  so line breaks, CRLF ones included, are untouched. The cursor goes to
  the stretch's start, rested, which for lines is the first line's start,
  as evil's `evil-upcase` over lines moves point to the beginning. The
  edit is made only when the text changed and carries the selection from
  before, so one `u` gives it back. No register is read or written. The
  doubled forms are `gUU`, `guu` and `g~~`, and `gUgU`, `gugu` and
  `g~g~`: `U`, `u` and `~` are bound to the same operators in normal
  state's pending keymaps (`Vim.Default.caseOperators`), and the grammar
  doubles any operator key that names the waiting operator ("Edits"). In
  the visual states the one-key forms `U`, `u` and `~` act on the
  selection and return to normal state.
- **`>` and `<` shift lines** (`Evil.shifting`, the operators
  `shift-right` and `shift-left`): each row the stretch touches, as `=`
  takes them, gets one level of the buffer's indent unit more or less
  (`Target.indentUnit`, the unit `=` reads). The leading blanks' width in
  columns, a tab going to the next multiple of the buffer's tab width
  (`Target.tabWidth`, the one the view draws it at), is rounded to a whole level and moved one
  level (`Evil.shiftedIndent`, evil's `evil-shift-round`), and written in
  the unit: spaces, or tabs for a tab unit, so a mixed indent is
  rewritten. A blank row is emptied. All the rows' edits are one edit, so
  one `u`; the cursor goes to the first row's first non-blank, rested, as
  Vim's `op_shift` leaves it. No register is read or written and nothing
  gives up for want of a syntax tree. Counts follow from the stretch:
  `3>>` shifts three lines, `>3j` four, and `2>>` on the last line gives
  up as `2dd` does. In the visual states `>` and `<` shift the rows the
  selection touches and return to normal state.
- **`gq` and `gw` refill lines** (`Evil.formatting`, the operators
  `format` and `format-keep`; the rule is `Evil.fill`,
  `packages/evil/Evil/Fill.lean`): the rows the stretch touches, as `=`
  takes them, are split into paragraphs, runs of rows that are not blank,
  and each paragraph's words are packed greedily, one space apart, into
  lines no wider than the text width, every line starting with the
  paragraph's first row's indent; blank rows are kept as they are, and a
  word wider than the width stands alone, unbroken. The text width is
  `evil-api`'s package setting `EvilApi.textWidth` (config's
  `EvilApi.textWidth 72`), read at the extension point
  `EvilApi.TextWidth` by `Evil.Fill.width`; with none, or 0, it is 79.
  Each row ends at its own line break, a line feed with the carriage
  return before it, if any, as the text model reads rows, so a text mixing
  LF and CRLF splits at each (`Evil.textRows`). When a fill changes the
  text, every row in the range is rejoined with the buffer's line ending,
  as every line break evil writes is, blank rows included, so a break of
  the other kind anywhere in the range becomes the buffer's; a fill that
  changes nothing leaves every break as it is. A last line with
  no line break keeps none. One edit, so one `u`, made only when the text
  changed; no register is read or written. `gq` leaves the cursor on the
  first non-blank of the last refilled row (evil's `evil-fill-and-move`);
  `gw` leaves it on the character it was on (`evil-fill`'s
  `save-excursion`), and one on a blank row on the same column of that
  row, which the fill keeps as it is; one in the indent of any
  paragraph's first row (the range's first, or one after a blank row),
  which the fill keeps, on the same column of the row that paragraph
  starts on; one on any other blank of a row with words, or its line
  break, on the space the fill leaves after the word before it, or on
  that word's last character when the word ends its line, so trailing
  blanks and blanks between words stay on their row, and the indent of a
  paragraph's later row, which the fill removes, goes to the row that
  word ends on. `gqq`, `gqgq`, `gwgw` and their counts are the doubled
  forms; `q` is the second key of `gqq` through a pending-only table,
  `formatOperators`.
- **`!` opens the ex line to filter lines** (`Evil.filter`, the operator
  `filter`): it changes no text, rests the cursor at the first row's
  start, and asks `ex` for its line with the rows' range and `!` already
  typed (`ExApi.asking`): `4,6!`, or `4!` for one row. A command typed
  there and accepted runs the ex line's range filter (`:{range}!cmd`,
  `shell-api`'s `shell-filter`). `!!` and `3!!` are the doubled forms.
- **`C-a` and `C-x` add to the number at or after the cursor**
  (`Evil.incrementNumber`, `Evil.decrementNumber`, `increment-number`,
  `decrement-number`, `packages/evil/Evil/Numbers.lean`; the rule is
  `Evil.addToNumber`): Vim's `CTRL-A` and `CTRL-X` with `nrformats`
  holding `hex` alone. Evil binds neither; evil users have them from
  evil-numbers. The number is found on the cursor's line only: first
  back from the head over hex digits, and if that lands on the `x` or `X`
  of `0x` followed by a hex digit, that hex number; otherwise forward from
  the head to the first decimal digit and back over the digits before it,
  so a head inside a number takes all of it. A number wholly before the
  head is not found, and no line is crossed. Digits that start `0x` or
  `0X` and a hex digit are hex, so a head on the `0` or before it finds
  `0xff`; `0x` with no hex digit after it is the decimal `0`. A `-` right
  before a decimal's first digit is its sign, whatever precedes it, and a
  head on the `-` finds the number; hex is unsigned and a `-` before `0x`
  is left. The count, 1 with none, is added by `C-a` and taken by `C-x`:
  decimal as an unbounded integer that adds or drops its `-` across zero,
  hex as an unsigned 64-bit value that wraps, a hex number longer than 64
  bits read as the largest. When the number's first digit is `0`, every
  hex number and a decimal such as `007`, its digit count is kept with
  leading zeros (`007` to `008`, `0x00ff` to `0x0100`); a decimal not
  starting with `0` is not padded. Hex keeps its `x` or `X`, and its
  letters take the case of the last letter of the number as it was, its
  `x` or `X` included (`0xFE` to `0xFF`, `0X9` to `0XA`). The number and
  its sign are replaced in one edit carrying the selection from before,
  so one `u` gives it back with the cursor, and `.` replays it with its
  count; the cursor rests on the result's last digit. The line is read to
  where its content ends, so a CRLF line break is never part of it. With
  no number it gives up (`Evil.noNumber`) and nothing changes. The
  register named is ignored.
- **Deferred**: `r` then `RET`, which splits the line in Vim, resets here
  as `r <Escape>` does, since the key names no character; `~` as an
  operator under `tildeop`; and these keys in the visual states, where
  evil's `D`, `C`, `Y`, `S`, `X`, `r`, `J` and `gJ` act on the
  selection's lines or the selection; the visual tables do not bind them.
  The visual `~` is the case operator `g~` over the selection.
  `J`'s removal of comment leaders (`formatoptions` `j`) and `:join`.
  Octal, binary and alphabetic numbers for `C-a` and `C-x`, and the
  visual `C-a`, `C-x`, `g C-a` and `g C-x`.

**Departures from Vim that the checks name**, beside those of "Motions as
built":

- **A cursor cannot rest in the empty last row** ("Where a cursor rests"):
  after cells of a last line with no final line feed are emptied, and
  after `o` and escape there.
- **A count before `o` and `O` is ignored**, as one before `i a I A` is.
- **What `u` does to the cursor** ("Undo and redo").
- **A change over a visual selection is not repeated** ("The last
  change").
- **`~`, `g~`, `gu` and `gU` map ASCII letters only** (`Evil.invertCase`,
  `Evil.upcase`, `Evil.downcase`): Lean's `Char.toUpper` and
  `Char.toLower` in the pinned toolchain know no other, so a letter
  outside ASCII is left as it is where Vim and evil would map it. Task
  `evil-unicode-case`.
- **No special casing**: `gU` on `ß` leaves it, where Vim gives `SS`
  under some locales and evil's `upcase` does.
- **`<` and `>` round to the unit**, as evil's `evil-shift-round` does by
  default: `>>` on two spaces with a unit of four gives four, and `<<`
  gives none. Vim's default `noshiftround` keeps the remainder, giving six
  and leaving the two spaces' remainder.
- **A whitespace-only line is emptied by `>` and `<`**, as evil does
  without `preserve-empty`; Vim shifts it.
- **A count before a visual `>` or `<` is ignored**, as a count before any
  operator on a selection is: `v3>` shifts once, where Vim and evil shift
  three times.
- **The white space at a join is Vim's, not evil's**: evil's `join-line`
  runs `fixup-whitespace`, which collapses the first line's trailing
  blanks to one space and adds none after an opening bracket. Here, as in
  Vim, trailing blanks are kept with no space after them, and a space goes
  after `(`.
- **`J` on the last line gives up** with "no line below", where evil does
  nothing silently (Vim beeps).
- **`joinspaces` is not honoured**: one space after a `.`, as in evil.
- **`C-a` and `C-x` do not clamp a decimal** at Vim's 64-bit limits:
  `18446744073709551615` plus 1 is `18446744073709551616`.
- **`C-a` and `C-x` do not read `0b`** although Vim's default `nrformats`
  holds `bin`: `0b101` plus 1 is `1b101`, where Vim gives `0b110`.
- **`C-a` and `C-x` keep the leading zeros' width** as Vim does, where
  evil-numbers drops the padding by default; evil itself binds neither
  key.
- **`gww` is not bound**: in the pending keymaps `w` is the word motion,
  so `g w w` is `gw` over a word, which refills that word's row. `gwgw`
  and `2gwgw` are bound; `gqq` is, since `q` means nothing while an
  operator waits.
- **`!` writes its range as absolute line numbers** (`4,6!`), where Vim
  writes `.,.+2!` from normal state and `'<,'>!` from a visual one: the ex
  line's parser has no offsets and no marks as addresses. The numbers
  name the same lines.
- **`.` does not repeat a filter**: `!` changes no text itself, so it is
  not the last change, where Vim's `.` repeats it.
- **What `gq` and `gw` fill by is simpler than Vim's and evil's**: one
  space between words always (no `joinspaces`, no
  `sentence-end-double-space`); every line takes the paragraph's first
  row's indent (no adaptive fill from the second row); a character is one
  column, wide characters not measured; and comment leaders are not
  recognised, comment-aware filling being deferred.
- **The text width defaults to 79**, Vim's width when `textwidth` is 0 on
  an 80-column screen, where evil's `fill-column` defaults to Emacs's 70.
- **`gqap`, `gwap` and `!ip` are checked over a paragraph by the paragraph
  objects**, by rows written by hand in `evilFormatChecks` and
  `evilFilterChecks`, and the same stretch by `2j`, `V j j` and the doubled
  forms with a count; the rows derived from `y`'s give `gq`, `gw` and `!`
  their rows over every text object, `ap` and `ip` among them.

### Undo and redo

Status: built, by the command loop's phase 13
(`packages/evil/Evil/Undo.lean`, `Target.replaceCarrying` in
`lean/Editor/Api.lean`; pinned by `evilUndoChecks`, and the API's
operation by a case of `lean/Editor/Api/Cases.lean`).

- **Every edit of evil's carries the selection from before the command.**
  One primitive, `Target.replaceCarrying extent s before after`: one
  transaction by the user that replaces one extent and carries both
  selections. `before` is the selection as it was when the command was
  called, read once from the window's marker, and not a bar the command
  has since placed. `after` is where the command leaves the cursor,
  before it is rested, in the shape of the call's report; a transaction
  carries it, so it is worked out before the edit.
- **`u`** (`Evil.undo`) undoes up to `count` steps of the buffer's
  history and stops at the first that finds nothing. It then places one
  range of the report's shape on the head of the selection the last step
  handed back, rested by the report's rule. So it restores the text and
  the cursor from before the change.
- **`C-r`** (`Evil.redo`) redoes the same way, and places what is handed
  back by the entering rule ("Vim states"): a selection handed back in
  the exclusive shape, which is the bar an insert session ended with,
  steps back one cell on its line before it rests, as escape does. So
  `C-r` after an undone `cw`, text and escape leaves the cursor where
  escape left it.
- **Why an undo does not step back.** The selection before a step that
  began in insert state is the bar the insert began at, and the cell
  after that bar is the one the cursor was on.
- **After a restore** a buffer's history starts at the restore: undo
  trees are not kept across a restart (session-restore phase 2, decision
  1), and a buffer the restore made or reopened is marked
  (`Buffer.historyRestored`). `u` at its root says `nothing to undo: no
  history before the restore` (`Evil.nothingBeforeRestore`) in place of
  `nothing to undo`, so the user knows the history was there before.
- **One step is what the loop closed**: a command in normal state, and a
  whole insert session ("Insert sessions"). With no step to take the
  command says so in the echo area and changes nothing.
- **A step whose edits carried no selection** hands none back, and the
  cursor rests where the window's marker is.
- **In an excerpt buffer** `u` and `C-r` take one step in each source buffer
  the step edited, which hands no selection back, so the cursor rests where
  the window's marker moved; when a source buffer moved on since, they say
  `<source> changed since` and change nothing; when a source buffer was
  closed since, they say `<source> was closed; its edits cannot be undone
  or redone here` and drop that source from the step, so the next `u` or
  `C-r` reaches what is left
  ([text-and-display.md](text-and-display.md), "As built: editing through
  excerpts").
- **The window keeps no wanted column** after either.
- **This is the phase's rule and not Vim's.** Vim leaves the cursor at the
  start of the changed text (`ddu` from the middle of a line leaves it in
  column 0). The checks of `u` are not compared with Vim.
- **Proved on the text model**: `x` then `u` restores the text
  ("Theorems").

### Scrolling as built

Status: built, by the command loop's phase 15
(`packages/evil/Evil/Scroll.lean`, over the policy in
`lean/Editor/Scroll.lean` and `Target.anchor`, `Target.scrollTo` and
`Target.onArea` in `lean/Editor/Api.lean`; pinned by `evilScrollChecks` and
`scrollChecks`, by three cases of `lean/Editor/Api/Cases.lean`, and by the
headless fixture `tests/headless/view`). How a view follows its cursor
between commands is the loop's
([text-and-display.md](text-and-display.md), "Views as built").

Everything here is tested on the display model, which lays text out in
cells of one size. A view is asked about with
its height less its bottom row, as tall as the display answers
(`EditorState.bottomRow`).

- **`C-d` and `C-u`** (`Evil.scroll .half`) move the view's scroll anchor
  and its cursor by the same number of visual rows.
  - **How many**: the count, when one was typed; otherwise half the rows
    the view fits, and at least one.
  - **The anchor going down** moves that many rows, and no further than
    where the text's last row is the last row shown; it never moves up.
    **Going up** it stops at the text's first row.
  - **The cursor** moves that many rows and keeps its x
    (`Display.linesFrom` with no goal), stops at the text's first and last
    row, and is rested by the rule of the view's state ("Where a cursor
    rests"), as a motion's target is. In a visual state the selection's
    other end stays, so the key extends the selection. The window then
    keeps no wanted column.
  - **In a text that ends in a line feed** the display lays out an empty
    row after the last line. A cursor the move leaves there, in a state
    where no cursor rests there, goes one row back up at the same x. So
    the cursor ends on the last line in its column, and the empty row is
    the last row shown.
  - **At the text's end** `C-d` moves the anchor until the text's last row
    is the last row shown, then the cursor alone, until it is on the last
    line. There it changes nothing and says nothing. `C-u` at the start is
    the same, upwards.
- **`C-f` and `C-b`** (`Evil.scroll .page`) are the same command with the
  rows the view fits, times the count when one was typed.
- **`z t`, `z z` and `z b`** (`Evil.scrollLineTo`) place the anchor so that
  the cursor's row is the first row shown, the middle one or the last, and
  change nothing else: not the text, the selection or the wanted column.
  - **The middle** is the middle row of those the view fits, the upper of
    two when it fits an even number.
  - **In a view that shows its whole text `z z` shows it from its first
    row**, wherever the cursor is: no row that fits is scrolled out of
    sight. `z b` does the same there, and `z t` shows from the cursor's
    row.
  - They ignore their count and their register.
  - **At the text's start** the anchor stops at the first row, so a cursor
    near the start cannot be put in the middle or at the bottom. **At its
    end** `z t` and `z z` show past the text's end.
  - They work from the rows the view fits, not the rows it shows, so `G`,
    `z t`, `z b` comes back to the view `G` left.
- **After each the cursor is among the rows shown**: where the anchor and
  the cursor did not move the same rows, the loop's follow holds it at the
  next scene.
- **None reads the scroll margin.** The follow at the next scene applies
  it, so `z t` with a margin of two leaves two rows above the cursor's
  row.
- **`z RET`, `z .` and `z -`** (`Evil.scrollLineToFirstNonBlank`) are
  `z t`, `z z` and `z b` that first put the cursor on its line's first
  non-blank, or on the start of the shown fold that covers its line, rested
  by the state's rule, with a visual selection's other end kept and no
  wanted column; the anchor is then placed from the new head, so on a
  wrapped line the line's first row is the one placed. They ignore their
  count.
- **`C-e` and `C-y`** (`Evil.scrollLines`, `scroll-line-down` and
  `scroll-line-up`) move the anchor alone by the count's rows, 1 with none,
  by the wheel's rule below (`scrollAnchor`): a cursor still shown with the
  scroll margin keeps its place, its selection and its wanted column; one
  the scroll leaves outside the margin is pulled to the nearest row that
  holds it.
- **A view that shows no row is left alone**: the twelve change nothing and
  say nothing. That is every headless run that does not resize its frame.
- **They are commands and not motions**, so an operator's key before one
  is dropped: `d C-d` deletes nothing. They change no text, so none is the
  last change and `.` does not replay one.
- **A command that does not run to its end leaves the anchor and the
  selection as they were**: the loop keeps and restores both markers. One
  that is interrupted leaves the snapshot it took of its text
  (`Target.onArea`).

Where this departs from Vim. The Vim column is its documentation
(`scroll.txt`, `'scroll'`, `'scrolloff'`, `'startofline'`) as remembered:
it was not read again for this, and no check runs Vim.

| | Vim | Here |
|---|---|---|
| The unit of `C-d`, `C-u`, `C-f`, `C-b` | Lines of the buffer | Visual rows, so a wrapped line is scrolled through row by row |
| A count before `C-d` | Sets the `scroll` option, which later `C-d` and `C-u` use | Is the rows of this one command |
| The column after `C-d` | The first non-blank, under `startofline`, which Vim sets and Neovim does not | Kept, as Neovim's default |
| `C-d` on the last line, `C-u` on the first | Beeps | Nothing |
| A text shorter than its view | Moves the cursor half the window's height | Half the text's rows: how many rows fit a view that is not full is not asked |
| A text that ends in a line feed | No row after the last line | The empty row the display lays out after it is the last row shown |
| `C-f` and `C-b` | Keep two lines of the page before in view and put the cursor on the new page's first line | The anchor moves a whole view and the cursor keeps its row of the view |
| A count before `z t`, `z z`, `z b`, `z RET`, `z .`, `z -` | A line number | Ignored |
| `z -` on a wrapped line | The line's last screen row at the bottom | Its first row, where the cursor rests |
| `C-e` at the text's end | Scrolls on until the last line is the first line shown | Stops where the text's last row is the last row shown, as `C-d` does |
| The cursor `C-e` and `C-y` pull | Keeps `curswant` | Its own x, as the wheel's; no wanted column kept after a pull |
| After a far jump | Centres the cursor's line | The least movement: the cursor is at the edge it came in by |

**The wheel.** Built by mouse support's phase 3
(`packages/evil/Evil/Scroll.lean`, "Scrolling by the wheel"; pinned by
`EvilTest.evilScrollChecks`, `ModelTest.scrollChecks` and
`tests/headless/wheel/`). `<WheelDown>` and `<WheelUp>` run
`wheel-scroll-down` and `wheel-scroll-up` (`Evil.wheelScroll`) on the
window under the pointer, by the rows the wheel turned (`Call.wheelRows`),
which need not be the focused window, and the focus stays.

- **The anchor alone moves**, by the scroll-by-rows rule (`Scroll.down`,
  `Scroll.up`): no further than where the text's last row is the last row
  shown going down, nor than its first row going up. Where it stays,
  nothing changes and nothing is said.
- **The cursor is pulled only where the scroll leaves it outside the scroll
  margin**: to the nearest row that holds the margin in force, row `m` of
  the rows shown for a cursor too high and row `size - 1 - m` for one too
  low, at its own x (`Scroll.pull`, `lean/Editor/Scroll.lean`, "Pulling the
  cursor after a scroll"). The pull shares the follow's reading of the
  margin in force (`Scroll.held`), so the follow before the next scene
  keeps the anchor the wheel placed. The pulled position is rested by the
  report's rule; in a visual state the selection extends, as `C-d` does
  there; the window then keeps no wanted column. A cursor not pulled keeps
  its selection and wanted column.
- **Its rows are the call's**: a count and a register are ignored, and the
  grammar resets the edit begun before a wheel, so `d` then a wheel
  cancels the `d`. Run by name, with no wheel, it gives up (`wheel-scroll-down:
  no wheel turn to scroll by`).
- **Insert state restarts the last change** at a wheel, as at an arrow key.

| | Vim | Here |
|---|---|---|
| The unit | Lines of the buffer, three a notch (`'mousescroll'`) | Visual rows, three a notch unless config sets `wheelRows` |
| The pulled cursor's column | `curswant` | Its own x; no wanted column kept after a pull |
| Insert state | Restarts the change only when the cursor moved | Restarts it always: a binding cannot depend on whether the cursor moved |
| A trackpad | Its pixel deltas, as the GUI reports them | Whole rows of the default face's line height, the part row kept until a key or a line wheel |

`C-e` and `C-y` share it: the same command with the count for its rows.

Not built: `z^` and `z+`; `zh`, `zl` and horizontal wheel scrolling;
`C-e` in insert state (Vim's copy from the line below; insert state's
`C-y` is Emacs's `yank`, "Insert state"); smooth scrolling, which would need an
anchor finer than a row; `scrolljump` and `sidescroll`.

### Fold keys as built

Status: built, by the vim-motions roadmap's phase 5 (the commands in
`lean/Editor/Folds.lean` over the lookups in `lean/Editor/Fold.lean`,
registered by the package `fold-commands`; the keys in
`packages/evil/Evil/Vim/Default.lean`'s `foldCommands` and, for `z j` and
`z k`, the motions `fold-next` and `fold-previous` of
`packages/evil/Evil/Motions.lean`; pinned by `ModelTest.foldChecks`,
`foldOpenCloseChecks`, `FoldCommandsTest.foldCommandsChecks`,
`EvilTest.foldMotionChecks` and `vimDefaultFoldChecks`). Which ranges a
buffer can fold is its owner's ([text-and-display.md](text-and-display.md),
"Folds, as built"); nothing derives folds for a plain file buffer yet, so
there every key here answers that there is no fold.

Each acts on the ranges whose rows hold the cursor's row, outermost first:

| Key | Command | Acts on | State and cursor | Nothing to do | No range at the cursor |
|---|---|---|---|---|---|
| `z a` | `fold-toggle` | An open when one is folded, otherwise a close (`Fold.toggleTarget`) | As the open or the close | n/a | The buffer's own `toggle`, or `fold-toggle: no fold at the cursor` |
| `z o` | `fold-open` | The outermost folded one (`Fold.openTarget`) | Unfolded; the cursor stays | Every one open: no change, nothing said | `fold-open: no fold at the cursor` |
| `z c` | `fold-close` | The innermost open one outside the outermost folded one, or the innermost when none is folded (`Fold.closeTarget`), so `z c` on a closed fold closes the one round it | Folded; the cursor to its first line's start, its placeholder | The outermost folded: no change, nothing said | `fold-close: no fold at the cursor` |
| `z R` | `fold-open-all` | Every range of the buffer | All unfolded; the cursor stays | | In a buffer with none: `fold-open-all: no fold in the buffer` |
| `z M` | `fold-close-all` | Every range of the buffer | All folded; the cursor to the start of the shown fold that then holds its row, if one does | | In a buffer with none: `fold-close-all: no fold in the buffer` |

None touches the text. `z j` and `z k` are motions ("Motions as built"):
they count every range whose first line no other closed fold holds, so a
closed fold is one and the ranges inside it are skipped, go to the start
of the next fold's first line, or of the previous fold's last line, shown
on the placeholder of the closed fold that holds it, and repeat a count,
stopping at the last fold found. They are exclusive, so `d z j` from a
line's start takes whole lines up to the fold, by the exclusive rule at a
line's start (`:help exclusive-linewise`).

**The binding route.** The core declares the five names (`Folds.names`)
and holds every decision; the package `fold-commands` registers them; the
Vim scheme binds `z a`, `z o`, `z c`, `z R` and `z M` to the names in
normal state alone (`Vim.Default.foldCommands`), as it binds the window
commands' names. They are not roles: a role has one key in a scheme (so
`z a` could not share `toggle` with `TAB`), open and close have no second
user in an unrelated mode ("Roles"), and a role key is live only where the
folds mode is, where Vim's keys answer in every buffer. So `z a` reaches
`fold-toggle` in every buffer, and in a list buffer with no foldable range
falls through to its own `toggle`, as evil-collection's magit `za` toggles
a section. With `fold-commands` left out the keys say there is no such
command, as `C-w s` does without `window-commands`. `z` stays a prefix
shared with `scrollCommands`.

Recorded departures, each pinned by a check that shows the editor's
behaviour:

| | Vim, evil | Here |
|---|---|---|
| `z o`, `z c`, `z a` in a visual state | Vim acts on every fold in the selected lines | Unbound in the visual states: the `z` prefix resets |
| A count before a fold command | `z o` opens that many levels; `z M` and `z R` set `foldlevel` | Ignored |
| `z O`, `z C`, `z A`, `z r`, `z m` and the other fold keys (`z v`, `z x`, `z n`, `z N`, `z i`, `z d`, `z E`, `z f`, `z F`, `[z`, `]z`) | Built in Vim (evil binds `z O`, `z r`, `z m` among them) | Not built: nested levels and fold creation are later work |
| `z j`, `z k` and the jump list | Vim's `foldMoveTo` sets the previous context mark | No jump: a jump here unfolds a folded range it lands in, which would defeat a closed fold counting as one, so `C-o` after one goes back past it |
| `z k` onto a closed fold | Vim lands on the fold's last line, inside it, so `d z k` takes from that line | Lands on the fold's placeholder, its first line's start, where a cursor in a closed fold rests anyway, so `d z k` takes the fold whole |
| The motion type of `z j` and `z k` under an operator | Vim leaves the operator's motion type as the last motion left it (charwise exclusive in a fresh one) | Always exclusive |

Evil binds no `z j` or `z k`, so for those Vim 9.1 is the bar; evil's
`z o`, `z c` and `z a` agree with the table above.

### Window commands as built

Status: built, by window management's phases 2, 3 and 4
(`packages/window-commands/WindowCommands.lean`, `packages/window-commands/WindowCommands/Compiled.lean`;
pinned by `windowCommandChecks`, and over the recorder by
`tests/headless/manual-splits`, `insert-window-keys`,
`insert-word-delete`, `edge-sidebar` and `float-rule`).

The window commands split, close, focus and arrange the frame's windows
over the editor API's window requests ([text-and-display.md](text-and-display.md),
"Views as built"). Each acts on its call's window, never on the frame's
focus; reads a count from its call's first `.nat` argument, as this scheme
lays one out, 0 for none; and gives up with what its refusal says
(`LayoutRefusal.describe`), so closing the last window says
`window-close: the last window cannot be closed` in the echo area. They are
registered by the `window-commands` package, which both hosts are handed
(`packages/window-commands/WindowCommands/Compiled.lean`).

The Vim scheme binds them under `C-w` in normal state (`windowKeys`, the
table `windowCommands`):

| Keys (normal state) | Command | Vim 9.1 |
|---|---|---|
| `C-w s`, `C-w S`, `C-w C-s` | `window-split` | `CTRL-W s` |
| `C-w v`, `C-w C-v` | `window-split-vertically` | `CTRL-W v` |
| `C-w C-n` | `window-new` | `CTRL-W n` (`C-w n` is tmux's tab key) |
| `C-w C-c` | `window-close` | `CTRL-W c` (`C-w c` is tmux's tab key) |
| `C-w q`, `C-w C-q` | `window-quit` | `CTRL-W q` |
| `C-w o`, `C-w C-o` | `window-only` | `CTRL-W o` |
| `C-w h`, `C-w C-h`, `C-w <ArrowLeft>`, `C-w <Backspace>` | `window-focus-left` | `CTRL-W h` |
| `C-w j`, `C-w C-j`, `C-w <ArrowDown>` | `window-focus-down` | `CTRL-W j` |
| `C-w k`, `C-w C-k`, `C-w <ArrowUp>` | `window-focus-up` | `CTRL-W k` |
| `C-w l`, `C-w C-l`, `C-w <ArrowRight>` | `window-focus-right` | `CTRL-W l` |
| `C-w C-w` | `window-focus-next` | `CTRL-W w` (`C-w w` is tmux's tab key) |
| `C-w W` | `window-focus-previous` | `CTRL-W W` |
| `C-w t`, `C-w C-t` | `window-focus-top` | `CTRL-W t` |
| `C-w b`, `C-w C-b` | `window-focus-bottom` | `CTRL-W b` |
| `C-w C-p` | `window-focus-last` | `CTRL-W p` (`C-w p` is tmux's tab key) |
| `C-w x`, `C-w C-x` | `window-exchange` | `CTRL-W x` |
| `C-w r`, `C-w C-r` | `window-rotate` | `CTRL-W r` |
| `C-w R` | `window-rotate-back` | `CTRL-W R` |
| `C-w =` | `window-balance` | `CTRL-W =` |
| `C-w +`, `C-w -` | `window-taller`, `window-shorter` | `CTRL-W +`, `CTRL-W -` |
| `C-w >`, `C-w <` | `window-wider`, `window-narrower` | `CTRL-W >`, `CTRL-W <` |
| `C-w z` | `window-zoom` | Displaces `CTRL-W z` (close the preview window; there are no preview windows here). tmux's zoom key |
| `C-w m`, `C-w M` | `window-promote`, `window-demote` | None: Vim binds no `CTRL-W m` or `M` |
| `C-w ,`, `C-w .` | `window-main-more`, `window-main-fewer` | None: xmonad's `M-,` and `M-.` |
| `C-w H`, `C-w J`, `C-w K`, `C-w L` | `window-edge-left`, `window-edge-bottom`, `window-edge-top`, `window-edge-right` | `CTRL-W H`: "Move the current window to be at the far left, using the full height of the screen", and `J`, `K`, `L` the same at the bottom, the top and the right. Here the window is docked at that edge of an edge layout, which is the far side at the full extent of the tiled area (window management's phase 3) |
| `C-w F` | `window-float` | Displaces `CTRL-W F` (split and edit the file under the cursor at its line number), which is not built. The capital of the family that moves a window (`H J K L`), and the letter is a mnemonic; xmonad's `sink` (`mod-t`) is the prior art for moving a float back into the tiles (window management's phase 4) |

- **`C-w n`, `C-w p`, `C-w c` and `C-w w` are tmux's tab keys**
  (`tabKeys`, "Tab commands as built", below). The Vim commands they
  displace keep their control spellings, as `edmacs` did.
- **Normal state only, by default.** Insert state's `C-w` is Vim's word
  delete ("Insert state"); a config that binds the table with `bindKey`
  has the commands in every state ("Extending from config"). The visual
  states are deferred: what a selection does when the focus leaves its
  window is a question of its own. The minibuffer's `c_CTRL-W` stays
  unbuilt.
- **What each does.** `window-split` and `window-split-vertically` split
  with the new window before the source (above, left: Vim's
  `nosplitbelow` and `nosplitright`) and focus it. `window-new` is that
  split showing a new empty buffer with no file, Vim's `:new`.
  `window-close` closes the window; `window-quit` closes it, or on the
  last window runs `quit`, as Vim's `:quit` quits Vim. `window-only`
  closes every other window, and says `already only one window` when
  there is none. The focus commands focus the window that way (from the
  rectangles the layout gave), the next or previous of the list with
  wrap, the first or last, and the last focused, and do nothing at an
  edge, as Vim is silent there; `window-focus-last` with no last window
  gives up, where Vim beeps. The rest are `ViewId.arrange` with their
  change; resize and main's count take the count as steps, 1 for none,
  and exchange takes it as the Nth window.
- **A window docked at an edge is a window** (window management's phase
  3). The focus commands reach it, by direction and in the frame's order,
  the tiles then the docked windows; `C-w C-c` closes it, and the strip
  goes with the last window docked there; `C-w m` promotes it into the
  tiles as main. `window-only` from a tile closes every other window, the
  docked ones too, as Vim's `:only` does, and from a docked window it is
  refused (`atEdge`: "a window at an edge cannot be the only window"), as
  Emacs refuses a side window as the only window.
- **`C-w H`, `J`, `K` and `L` move a window between an edge and the
  tiles** (`Arrange.edge`): a tile is docked at that edge, a window docked
  at another edge moves there, and a window already docked there goes
  back to the end of the tiled list. Recorded departures: Vim restructures
  its frames under any layout, and here the key is refused when the layout
  has no such edge, the echo area saying
  `window-edge-left: the layout has no left edge`; and on a window already
  at that edge the key moves it back into the tiles, where Vim does
  nothing. The last tile is refused (`lastTile`). Vim's `CTRL-W H` as tree
  surgery under manual splits with no edge is not built.
- **`C-w F` moves a window between the tiles and the floating layer**
  (`Arrange.float`, window management's phase 4): a tile or a docked
  window floats, pinned, anchored to the frame, centred in the tiled area
  at 60 by 50 percent, on top of the floats, and keeps the focus; a float
  goes back to the end of the tiled list, the stack, as a window opened in
  the stack is placed. The last tile is refused, the echo area saying
  `window-float: the last tiled window cannot leave the tiles`.
- **A float is a window too** (phase 4). `C-w C-w`, `W`, `t` and `b` walk
  the tiles, the docked windows, then the floats, so `C-w b` reaches the
  top float; `C-w h/j/k/l` never land on a float, which overlaps the
  tiles, and from a float step from its rectangle; `C-w C-c` and `C-w q`
  close it, and the focus goes to the window focused before it, else main;
  `C-w m` makes it main and `C-w H` docks it; `C-w <`, `>`, `+` and `-`
  step its share. `C-w s`, `v`, `x`, `r`, `R`, `M` and `C-w o` from a
  float are refused (`floating`: "a floating window is not in the layout").
  `C-w o` from a tile closes every other window, the floats first, so a
  transient float that closes with the tile it is anchored to does not
  stop it. A transient float also closes when the focus moves from it, or
  from the window it was opened from, to another window. A transient's
  menu float closes on `<Escape>` and `q`, which its key capture binds
  ("Transients (built)"); no key closes another transient float by
  itself, and none changes the stacking order.

The Vim 9.1 behaviours pinned (`:help windows`, with the defaults
`nosplitbelow`, `nosplitright`, `equalalways`, `eadirection=both`), each by
key under the manual split layout:

| Key → command | Vim 9.1 says | Pinned |
|---|---|---|
| `C-w s` | "Split current window in two. The result is two viewports on the same file"; the new window above; `'equalalways'` | Two windows on one buffer with equal markers at first, the new one above and focused, equal heights; three from one window at 640×464 give four rows of 116 |
| `C-w v` | The same, vertically: the new window on the left, widths equalized | The new window left and focused; twice gives three columns equal to a pixel; under a column split the heights do not change |
| `C-w C-n` | "Create a new window and start editing an empty file in it" | A new window above, focused, on a new empty buffer with no file; the old window keeps its buffer |
| `C-w C-c` | "Close the current window"; E444 on the only window; `'equalalways'` after closing | The window leaves the list and the tree, its column equal again; the last window refused, with the reason in the echo area |
| `C-w q` | "Quit current window, like :quit", which quits Vim on the last window | Closes like `C-w C-c`; on the last window asks the editor to quit |
| `C-w o` | "Make the current window the only one on the screen" | One window left, the one it ran in, over the tiled area |
| `C-w h/j/k/l` | "Move cursor to Nth window left of [below, above, right of] current one" | In a 2×2 grid and a column beside a row: each direction reaches the neighbour, a count goes as far as it can, an edge changes nothing |
| `C-w C-w`, `C-w W` | Next and previous, wrapping; "with count: go to Nth window (windows are numbered from top-left to bottom-right)" | The tree's order, wrapping both ways, and the Nth with a count |
| `C-w t`, `C-w b` | "top-left window", "bottom-right window" | The first and the last of the numbering |
| `C-w C-p` | "Go to previous (last accessed) window" | After `C-w s` back to the window split, and again forth; with none, refused in the echo area |
| `C-w =` | "Make all windows (almost) equally high and wide" | Every split back to its slot counts |

Checked but no criterion: `C-w x`, on the list and the focus, and `C-w r`
and `C-w R` over a single row of windows, where Vim's rule and this one
agree. Promote, demote, rotate and zoom are pinned under master-and-stack.

**Recorded departures**, not pinned against Vim: exchange and rotate are
not limited to the current row or column, and Vim's E443 is not
reproduced; resize moves in 5 percent steps, not lines or columns; `C-w =`
reads no `winheight` or `winwidth`; `equalalways` balances every window,
where Vim leaves larger ones alone; and focus by direction measures from
the window's top-left corner, not the cursor ("Open questions").

### The jump list and marks

**Across a restart** (session-restore phase 2, decision 9) each window's
jump list and previous-context mark are kept in the session index with
its place, each entry as a place in characters: the kept buffer's key, or
a file's path, with its row and column, as `Jumps.detach` writes one. A
restore holds an entry of a kept buffer by a new anchor marker, makes a
path's a file place, attached once the buffer of that path is restored
(`Jumps.attach`), and drops an entry of a buffer that is not kept and has
no file, as `detach` drops it; the list's index moves back past each entry
dropped before it. Marks are not restored
(rdm:task/session-restore-marks-and-registers).

Vim 9.1's jump list and marks (`:help jumplist`, `:help jump-motions`,
`:help mark-motions`), as `mark.c`'s `setpcmark`, `cleanup_jumplist`,
`movemark`, `getmark_buf_fnum` and `mark_adjust`, and `undo.c`'s
`u_undoredo`, implement them. The list's rules are
plain data (`lean/Editor/JumpList.lean`); where the places are is editor
state (`lean/Editor/State.lean`, "The jump list and marks"); the decisions
over places are `lean/Editor/Jumps.lean`'s, and going to a closed file's
place `lean/Editor/Jumps/Go.lean`'s; the rules by which marks follow line
deletions and undo are `lean/Editor/Marks.lean`'s, run by the loop
(`lean/Editor/Marks/Follow.lean`); the keys are evil's
(`packages/evil/Evil/Jumps.lean`, `packages/evil/Evil/Marks.lean`).

**Places are markers.** A jump list's entry, a mark and the
previous-context mark are anchor markers of a buffer's text
([text-and-display.md](text-and-display.md), "Who holds what"), with the
bias `after`, so they follow every edit made before them, and a line
broken or opened right at one carries it down with its line, as Vim's
`mark_col_adjust` carries a mark when a line is split before it. A buffer
that is closed releases its text and its markers, so the places held in
it are first **detached** into its file's path, row and column in
characters; going to one visits the file, and once a buffer holds that
file again they are held by its markers again. A closed buffer with no
file has its places dropped.

**The jump motions** record the place the cursor starts from when they do
not fail, with an operator or without (`Vocabulary.Motion.jumps`): `G`,
`gg`, `/`, `?`, `n`, `N`, `*`, `#`, `%`, `` ` `` and `'`, and the package
`lsp`'s contributed motions `]d`, `[d`, `]e` and `[e`, as Neovim's `]d` is
in the jump list ([language-servers.md](language-servers.md), "Getting to
diagnostics, as built"). `gg`, `*` and `#`
are not in `:help jump-motions`' list, and Vim 9.1's `nv_goto` and
`normal_search` set the previous-context mark for them all the same. So do
the commands that start editing another file: opening a file
(`open-file`, the `find-file-*` commands and compile's visits, all through
`Files.open` and `Files.visit`) and `switch-buffer`. `(`, `)`, `{`, `}`,
`[[` and `]]` are jump motions too (vim-motions phase 2), with an
operator or without, and record nothing when they fail. So are `H`, `M`
and `L` (vim-motions phase 3), which fail, and record nothing, only in a
view that is not laid out or shows no row. `:s` and `:tag` are not built,
and whoever builds one sets `jumps` on its entry.

**The jump list**, one per window, of at most 100 entries:

- **Record** (`setpcmark`): the cursor's place is the window's
  previous-context mark and the list's last entry, the oldest dropped past
  100, and the index one past the end. Nothing is removed then.
- **Check** (`checkpcmark`): a jump motion that leaves the cursor on the
  place it recorded, with an operator or without, gives the window back
  the previous-context mark it had before, so `G` on the last line, `gg`
  on the first and `` `a `` with `a` under the cursor leave `''` where it
  was; the entry the record appended stays in the list. `m'` and ``m` ``
  set the mark all the same (`Jumps.checkPrevious`).
- **Clean up** (`cleanup_jumplist`), at the start of every `C-o` and
  `C-i`: an entry is dropped when a later entry has the same buffer, or
  file, and the same line, read from the markers then, so entries that
  edits brought onto one line are one. The index goes with its entry, and
  one past the end stays one past the end.
- **`C-o` and `C-i`** (`movemark`, −count and +count, 1 by default; `TAB`
  is `C-i`'s other spelling): a step that lands outside the list does
  nothing and says nothing (Vim beeps). From one past the end, the first
  step after a jump, the cursor's place is recorded first and the step is
  taken from the entry before it. The step goes to the entry's exact line
  and column, showing its buffer in the window, or visiting its file; the
  index moves at once, before the file is loaded, and the visit records no
  jump of its own.
- **A split copies the list** to the new window, which then moves through
  its own.
- `:help jumplist`'s worked example is pinned step by step on the pure
  list (`ModelTest.jumpListChecks`) and, scaled to eight lines, by keys
  (`EvilTest.evilJumpChecks`).

**Marks:**

- **`m{a-z}`** sets a mark of the buffer, **`m{A-Z}`** a global mark, which
  remembers its buffer and, through it, its file, and **`m'`** and
  **`` m` ``** the previous-context mark, which is a record of a jump and so
  also appends to the jump list. Setting a mark is no jump. Any other
  character says `E191: Argument must be a letter or forward/backward
  quote`.
- **`` `{x} ``** goes to the mark's exact position, exclusive under an
  operator, and **`'{x}`** to its line's first non-blank, line-wise under
  an operator. Both are jumps, with an operator or without, so **`''`**
  and **``` `` ```**, which go to the previous-context mark, go back and
  forth between two places.
- **A mark not set** says `E20: Mark not set`, and **a character that names
  no mark** `E78: Unknown mark`. The motion fails, so an operator waiting
  for it is given up with the message.
- **A global mark in another buffer**: with no operator, the window shows
  that buffer, or visits the closed buffer's file, the cursor goes to the
  mark, and one jump is recorded. Under an operator the motion fails with
  E20, as `getmark_buf_fnum` gives no line there.
- **A mark motion reads the marks of the window it is made in** and of the
  buffer that window shows (`Vocabulary.From.view`, `From.buffer`), which
  need not be the focused window, nor the only buffer over its text.
- **A buffer's mark whose line is deleted is erased** (`mark_adjust`):
  `m a`, `dd` and `` `a `` says E20. A global mark is not: it stays on the
  line that takes the deleted line's place, as Vim's uppercase marks do
  (`one_adjust_nodel`; `:help mark-motions`, "The line number of the mark
  remains correct, even if you insert/delete lines"). Its column is not
  kept, a recorded departure (below). A line is
  deleted when one edit takes its row with its line break and either
  started before the row or stops at a row's start, as `dd` does; or, for
  the last row, takes it with the line break before it, as `dd` on the
  last line does. So the first line of `3cc`, and of a charwise delete
  from a line's start into a later line, keeps its marks, as Vim's
  `op_change` and `op_delete` truncate that line and delete only the lines
  after it. The linewise delete and change decide about the marks of
  their lines themselves, which the edit alone cannot tell apart from a
  change, and the edit's shape decides nothing for those marks
  (`Jumps.deleteRows`): the delete erases the marks of all its lines, so
  `dd` on a buffer's only line erases its mark, as Vim's does; the change
  erases those of its lines after the first and keeps the first's,
  recording them as decided (`Marks.History.decided`), so `cc` on the
  only line keeps its mark, `3cc` erases the marks of its lines after the
  first, and `m a`, `cj` on a line above an empty one, whose edit stops at
  that line's start as `dd`'s does, and `` `a `` lands on the changed
  line, as in Vim. A deletion of part of
  the line keeps the mark at the column the deletion left. The loop reads each mark's line once an event has been
  handled and compares it with what the next event changed
  (`Editor/Marks.lean`, `Editor/Marks/Follow.lean`).
- **Undo and redo put the lowercase marks back** (`u_undoredo`): each step
  of the undo tree keeps the buffer's lowercase marks from before it, by
  row and column, and an undo or a redo across the step sets those marks
  again while the step keeps the marks from before the move. So `m a`,
  `dd`, `u` and `` `a `` lands on the mark's line and column, and `C-r`
  erases it again. A counted undo or redo (`2u`, `3 C-r`) does this step
  by step, as `u_undoredo` does: each step erases the marks of the lines
  it deletes, puts back what its step kept, and leaves the step the marks
  the step before left (`BufferId.followMarks`, run by each undo and redo
  step). Global marks are not put back, as in Vim.

**Not built**, outside `m`, `` ` `` and `'`: `:jumps` and `:keepjumps`;
`jumpoptions=stack`; and `g;` and `g,`, the change list. What `m`, `` ` ``
and `'` do in Vim 9.1 and do not do here is a recorded departure (below).

**Recorded departures**, where the editor differs from Vim on purpose for
now. Each is pinned by a check of what the editor does today, named
`recorded departure (task <slug>)` (`EvilTest.evilMarkChecks`, and
`ModelTest.dispatchRollbackChecks` for the rollback), so a fix that
matches Vim changes that check deliberately:

- **Outside the linewise delete and change, a line's marks are erased by
  the edit alone**, where Vim asks which command made it. An edit that
  takes a line from its start to the start of a later line is `dd`'s, so
  it erases the line's marks: a backspace or `C-w` at the start of a line
  that joins away the empty line above it erases that empty line's mark,
  and so does a charwise delete from a line's start through its line
  break (`v j $ d`); Vim keeps both on the joined line. And a redo erases
  by the edit it redoes, so redoing `3cc` keeps a mark of its last line on
  the line left, where Vim's `u_undoredo` erases it. Task
  `marks-erase-by-command-not-edit-shape`.
- **Text typed right at a place is typed before it**: the bias `after`
  that carries a place down with a line broken at it also moves it past a
  character typed at it, where Vim leaves a mark's column as it was. Task
  `marks-typed-text-at-mark-keeps-column`.
- **A buffer's lowercase marks go when the buffer is closed**, where Vim
  keeps them, since `:bd` does not wipe the buffer: `m a`, the buffer
  closed and its file opened again leave `` `a `` saying E20. Task
  `marks-lowercase-survive-buffer-close`.
- **The previous-context mark is a place with its buffer**: `''` after a
  jump into another buffer goes back to that buffer, as a global mark
  does. Vim's `w_pcmark` is a position of the current buffer. Task
  `pcmark-is-current-buffer-position`.
- **A place inside a range a command deleted is not put back** when the
  command is rolled back: the deletion collapses it to the range's start,
  and the text the rollback puts back there is inserted before it, so it
  ends at the end of that text. The loop restores the windows' selection
  and scroll markers alone ([concurrency.md](concurrency.md), "Rollback").
  Task `places-restore-on-rollback`.
- **A global mark whose line is deleted keeps its line but not its
  column**: its marker stays where the deletion left it, the start of the
  line that takes the deleted line's place, so on `ab`, `c|d`, `ef`,
  `m A`, `dd` and `` `A `` lands on column 0 of `ef`, where Vim's
  `one_adjust_nodel` changes only the mark's line number and keeps its
  column (`e|f`). And `dd` on the last line collapses the marker onto the
  end of the line above. Task `global-mark-keeps-column-on-line-delete`.
- **The numbered marks `'0` to `'9` are not built**: `` `0 `` and `'0`
  say E78, where Vim's go to the file of the numbered mark that viminfo or
  shada kept, or say E20 when it is not set. Task
  `marks-numbered-file-marks`.
- **The change marks `` `[ `` and `` `] `` are not built**: after `yw`
  they say E78, where Vim's go to the start and end of the text last
  changed or yanked, and `m[` says E191, where Vim's sets the mark. Task
  `marks-change-and-yank-marks`.
- **The visual marks `` `< `` and `` `> `` are not built**: after a
  selection is left they say E78, where Vim's go to the start and end of
  the last selection, and `m<` says E191, where Vim's sets the mark. Task
  `marks-visual-marks`.
- **The marks `` `. `` and `` `^ `` are not built**: after an insert they
  say E78, where Vim's go to where the last change was made and where
  insert state was last left. Task `marks-last-change-and-insert-marks`.
- **The mark `` `" `` is not built**: it says E78, where Vim's goes to
  the cursor's place when the buffer was last left. Task
  `marks-last-exit-mark`.
- **The sentence and paragraph marks `` `( ``, `` `) ``, `` `{ `` and
  `` `} `` are not built**: they and their `'` forms say E78, where Vim's
  go to the start and end of the current sentence and paragraph. Task
  `marks-sentence-and-paragraph-marks`.
- **`m` is not bound in the visual states**: `v m a`, `<Escape>` and
  `` `a `` says E20, and so does the same from `V`, where Vim's `nv_mark`
  sets the mark at the cursor there too. Task `marks-set-in-visual-state`.
- **`:marks` and `:delmarks` are not built**: no ex name of either ships,
  so the ex line says `marks: not an ex command` and `delmarks: not an ex
  command` (`Ex.unknown`), where Vim's list the marks and delete those
  named. Task `marks-ex-commands`.
- **`g'` and ``g` `` are not bound**: after `m a` and `G`, `g'a` goes
  nowhere and the `a` appends, where Vim's go to the mark as `'` and
  `` ` `` do but record no jump. Task `marks-go-without-jump`.
- **`]'`, `['`, ``]` `` and ``[` `` are not bound**: with marks set on
  the lines around the cursor each leaves the cursor where it was, where
  Vim's go to the next or previous lowercase mark, at its line's first
  non-blank or its exact position. Task `marks-next-previous-lowercase`.
- **`:mark` and `:k` are not built**: the ex line says `mark: not an ex
  command` and `k: not an ex command` (`Ex.unknown`), where Vim's set the
  mark named at the cursor's line. Task `marks-ex-set-mark`.
- **`:lockmarks` and `:keepmarks` are not built**: the ex line says
  `lockmarks: not an ex command` and `keepmarks: not an ex command`, and
  the command after it is not run, where Vim's run it with the marks left
  where they were (`:lockmarks`) or kept on their lines when lines are
  filtered (`:keepmarks`). Task `marks-lockmarks-keepmarks`.
- **Marks are not kept across restarts**: global marks live in the
  session's state alone (`EditorState.Remembered.globalMarks`), which the
  editor starts empty and never writes out, where Vim keeps the uppercase
  and numbered marks in viminfo or shada. Task
  `marks-persist-across-restarts`.

### Tab commands as built

Status: built, by window management's phase 5
(`packages/tab-commands/TabCommands.lean`, `packages/tab-commands/TabCommands/Compiled.lean`;
pinned by `tabCommandChecks`, and over the recorder by
`tests/headless/tabs`).

A tab is a whole arrangement of windows, as a tmux window is
([text-and-display.md](text-and-display.md), "Views as built", "Tabs").
The tab commands open, close, select, rename and move tabs over the editor
API (`ViewId.newTab`, `changeTab`). **Each acts on the tab of its call's
window** (`TabCommands.tabOf`), never on the tab in view, as the window
commands act on their call's window, so a config that runs `tab-close` on
a hidden tab's window closes that tab; the minibuffer's view, which a
prompt's continuation may be called with, is the window of no tab, and
there it is the tab in view. Each reads a count from its call's first
`.nat` argument and gives up with what its refusal says, so
`tab-close: the last tab cannot be closed` and
`tab-select-5: there is no tab 5`. They are registered by the
`tab-commands` package, which both hosts are handed. Tabs are numbered from 1.

The Vim scheme binds them under `C-w` in normal state with tmux's keys, the
table `edmacs` settled on (`tabKeys`, the table `tabCommands`):

| Keys (normal state) | Command | What it does |
|---|---|---|
| `C-w n` | `tab-next` | The next tab, wrapping; with a count N, tab N (Vim's `{count}gt`) |
| `C-w p` | `tab-previous` | The previous tab, wrapping; with a count N, N tabs back, wrapping (Vim's `{count}gT`) |
| `C-w c` | `tab-new` | A new tab right after this one, showing this window's buffer (Emacs's `tab-bar-new-tab-choice` default), brought into view |
| `C-w &` | `tab-close` | Closes the tab and every window of it; the last tab is refused |
| `C-w w` | `tab-switch` | Asks for a tab through the minibuffer, labelled `Tab: `, its candidates `"{n} {label}"`; an answer is a candidate exactly, then a tab's label, then a number, then the first candidate the style of the category `tab` matches it with, the first the prompt lists (the fuzzy matcher's best by default) |
| `C-w 1` … `C-w 9` | `tab-select-1` … `tab-select-9` | The tab of that number, refused when there is none (tmux's `select-window -t :=n`) |

- **`tab-rename` and `tab-move-right`, `tab-move-left` have no default
  key**, as the owner chose; a config binds them (`bindKey "C-c r"
  "tab-rename"`). `tab-rename` with a string names the tab, an empty one
  going back to the generated label; otherwise it asks, labelled
  `Rename tab: `, with the name given as the initial text. The moves move
  the tab one place, or by the count, clamped at the ends.
- **A digit after `C-w` is a key, not a count**: binding `C-w 1` to
  `C-w 9` settles phase 2's deferred count after `CTRL-W` for good. A
  digit at the start of a sequence is still a count ("Counts").
- **A tab's label** is the name it was given, or its focused window's
  buffer's name, the selected view's for the tab in view, so an open
  prompt does not relabel it: Vim's tab label and Emacs's
  `tab-bar-tab-name-current`.
- **The tab in view does not change while a prompt is open**
  (`promptOpen`), so the prompt's asker stays a window of the tab in view.
- **Recorded departures and deferrals**: `:close` on a tab's last window
  does not close the tab (the last window is refused with `onlyWindow`);
  `C-w T`, `gt`, `gT` on their Vim keys and the ex names `:tabnew`,
  `:tabclose`, `:tabnext`, `:tabprevious` and `:tabmove` are not built;
  nor is moving a window to another tab, or selecting a tab by clicking
  its chip in the tab bar.

### Clicks as built

Status: built by mouse support's phase 2
(`packages/evil/Evil/Pointer.lean`, `packages/evil/Evil/Vim.lean`,
`packages/evil/Evil/Vim/Default.lean`). The default tables bind
`<PrimaryPress>` ("The pointer press (built)", under The core) in normal,
insert and the two visual states to evil's `pointer-set-cursor`, which
focuses the window clicked and rests its cursor at the click by the
report's rule (`Evil.settle`). The rules come from what each binding says
and the resting rule, never from a state's name:

- **Normal state**: the binding enters no state; the cursor rests off the
  line break, so a click past a line's end lands on its last character,
  and one on an empty line at its start.
- **Insert state**: the binding enters no state and restarts the last
  change as `i` (`Command.restarts`), as the arrow keys do (Vim 9.1's
  `ins-special-special`). The selection is exclusive, so a click past a
  line's end stays after its last character. Text typed after the click
  is what `.` replays, not the text from before it, as Vim does after a
  click in insert mode.
- **The visual states**: the binding enters `normal`, so the selection
  ends there, one cell at the click.
- **The edit begun is reset before a press is walked** (`Vim.parse`,
  `Key.isPrimaryPress`): the count, the register, the operator waiting, a
  prefix, and a motion or command waiting for its character. So `d` then a
  click cancels the `d` and places the cursor, and `3` then a click
  cancels the count. The click as an operator's motion (Vim's
  `d<LeftMouse>`) is not built.
- **A click is no jump and keeps no wanted column**: it records nothing in
  the jump list, and clears the window's wanted column
  (`ViewId.setWanted none`), as Vim's click resets `curswant` to the
  clicked column. It changes no text, so it is never the last change.
- **A click on a fold's placeholder** lands on the fold's start, which is
  what the display answers there, and leaves the fold folded.
- **Replace state** binds the press as insert state does, through the
  table the two share (`insertCommands`, walked after `replaceCommands`;
  "Replace state"): it enters no state, so the view stays in replace state,
  and restarts the last change, which still enters `replace`.
- **The minibuffer's state binds no press**: the loop drops a press while a
  prompt is open.
- **Run with no press** (by name, from a key string, from the command
  prompt), `pointer-set-cursor` gives up with `no pointer press to place
  the cursor at`, and nothing changes.

### Default bindings

`Vim.Default` holds the scheme's default keys as data: tables of key string
and `Bound`, the keymaps made from them, the five state records, and
`Vim.Default.scheme`, the scheme that ships. The package's entry module, a
module of the set's config base, brings it, so
config sees `Vim.Bound`. The grammar's module names no key.

The names in the tables are the vocabulary names and command names that
the motions, operators and commands are registered under. A name is
changed in its row and in its registration together. No grammar check names
a default, so renaming one breaks none.

A table may be given descriptions for the key hints: `Vim.Default.keymap
table descs` describes each row by the row of `descs`, a key string and a
label, whose key string parses to the same chords. They are a side table,
so no row of a table changes. No table that ships has any yet; the starter
leader map (the leader-and-key-hints roadmap's phase 3) writes the first.

Which names have something behind them:

| Names | State |
|---|---|
| The forty-six motion keys of `motions` | Built: entries of `Evil.motions`, run by the command `move`. One check presses every key of the table and holds that none says `no such motion`, without restating either table |
| `insert`, `append`, `insert-line-start`, `append-line-end`; `visual`, `visual-line`; `normal` | Built and registered (the `evil` package) |
| `self-insert`, which no table names: typed text | Built and registered |
| `minibuffer-accept`, `minibuffer-cancel`, `minibuffer-next`, `minibuffer-previous`, `minibuffer-insert`, `minibuffer-delete-backward`, `minibuffer-delete-to-start`, `minibuffer-history-older`, `minibuffer-history-newer` | Built and registered (the `minibuffer` package) |
| `insert-delete-backward`, `insert-delete-word-backward`, `insert-newline`, `insert-tab`, `insert-left`, `insert-right`, `insert-up`, `insert-down` | Built and registered (the `evil` package; "Insert state") |
| The operators (`delete`, `change`, `yank`, `indent`, `join`, `join-raw`, `upcase`, `downcase`, `invert-case`, `shift-right`, `shift-left`, `format`, `format-keep`, `filter`; `g q`, `g w` and `!` bind the last three; `d`, `c`, `y` and `=` bind the first four, `J` and `g J` bind `join` and `join-raw` through `Bound.composed`, `g U`, `g u` and `g ~`, and in the visual states and after the operator `U`, `u` and `~`, bind the case operators, and `>` and `<` the shift operators) | Built: entries of `Evil.operators`, run by the command `operate`, which is registered (the `evil` package) |
| The thirty text objects of `objects` | Built: entries of `Evil.objects`, Vim's twenty-four and the syntax tree's six, run by the command `operate` after an operator and by `select-object` in a visual state, both registered (the `evil` package; "Text objects as built") |
| `open-below`, `open-above`, `delete-char`, `put-after`, `put-before`, `undo`, `redo` | Built and registered (the `evil` package) |
| `replace-char`, `invert-char` | Built and registered (the `evil` package, `packages/evil/Evil/Characters.lean`; "Operators as built") |
| `increment-number`, `decrement-number` | Built and registered (the `evil` package, `packages/evil/Evil/Numbers.lean`; "Operators as built") |
| `replace-state`, `replace-delete-backward`; `replace-self-insert`, which no table names: typed text in replace state | Built and registered (the `evil` package, `packages/evil/Evil/Replace.lean`; "Replace state") |
| `repeat`, which no table names: the repeat key's invocation | Built and registered |
| The register prefix's registers | The unnamed register, the clipboard's (`+`), `"0`, `"1` to `"9`, `"-`, and `"a` to `"z` with `"A` to `"Z` appending are built; any other name gives the command up |
| `ex` | Built and registered (the `ex` package): `:` opens the ex command line ("The ex command line"). The key hands the command a count and a register, which it does not read |
| `execute-command`, which no table names | Built and registered (the `execute-command` package; "Running a command by name"). The scheme binds no key to it (the owner, 2026-11-17); the default config binds `SPC :` |
| `search-bindings`, which no table names | Built and registered (the `binding-search` package; "Searching the bindings"). The scheme binds no key to it, as for `execute-command`; the default config binds `SPC ?` |
| `find-file-in-workspace`, `find-file-in-project`, `project-buffer-switch` and `project-switch`, which no table names | Built and registered (the `workspace` package). The scheme binds no key to them, as for `execute-command`; the default config binds `SPC p f` and `SPC SPC` to `find-file-in-workspace`, `SPC p p` to `project-switch`, `SPC p w` to `find-file-in-project` and `SPC p b` to `project-buffer-switch`. Compiled code binds `C-t`, `C-s` and `C-v` in the prompt category `project` alone, `project-switch`'s prompt, to `project-switch-tab`, `project-switch-split` and `project-switch-split-vertically`, which open the chosen project's file in a new tab or a split (project-switching phase 4; [projects.md](projects.md), "Switching projects: `project-switch`") |
| `project-search`, `project-search-symbol` and `project-search-visit`, which no table names | Built and registered (the `project-search` package, `packages/project-search/ProjectSearch/Run.lean`). The scheme binds no key to the first two; the default config binds `SPC s p` and `SPC /` to `project-search` and `SPC *` to `project-search-symbol`. The results buffer's mode, `project-search`, binds its activate role (`RET` in normal state) to `project-search-visit` |
| `working-set-add`, `working-set-open`, `working-set-visit`, `working-set-remove`, `working-set-note` and `working-set-refresh`, which no table names | Built and registered (the `working-set` package, `packages/working-set/WorkingSet/Run.lean`). The scheme binds no key to them; the default config binds `SPC k a` to `working-set-add` and `SPC k o` and `SPC RET` to `working-set-open`. A set's buffer's mode, `working-set`, binds its activate role (`RET` in normal state) to `working-set-visit`, its refresh role to `working-set-refresh`, and its locals `d` and `n` (after the localleader, `SPC m`) to `working-set-remove` and `working-set-note` |
| `find-file-in-another-workspace`, which no table names | Built and registered (the `workspace` package). Compiled code binds `C-x C-d` to it in the prompt category `workspace-file` (the `workspace` package), not in a state's table, so it holds in the `minibuffer` state while the workspace finder is open and nowhere else ("The minibuffer", under Modes) |
| `keyboard-quit` | Built and registered (the `shell` package): `C-g` in normal state cancels the `:!` or filter running in the focused buffer's workspace, and says `<line>: interrupted`, or `Quit` with nothing running ("The ex command line"). `C-g` is also the interrupt key, which lowers the flag before the key is stepped ([concurrency.md](concurrency.md), "Interrupt") |
| `scroll-down`, `scroll-up`, `scroll-page-down`, `scroll-page-up`; `scroll-line-to-top`, `scroll-line-to-center`, `scroll-line-to-bottom`; `scroll-line-to-top-first-non-blank`, `scroll-line-to-center-first-non-blank`, `scroll-line-to-bottom-first-non-blank`; `scroll-line-down`, `scroll-line-up` | Built and registered (the `evil` package; "Scrolling as built"). The names are evil's own for these commands, without its prefix |
| The window commands `windowKeys` names: `window-split`, `window-split-vertically`, `window-new`, `window-close`, `window-quit`, `window-only`, `window-focus-left`, `-down`, `-up`, `-right`, `window-focus-next`, `-previous`, `-top`, `-bottom`, `-last`, `window-exchange`, `window-rotate`, `window-rotate-back`, `window-balance`, `window-taller`, `window-shorter`, `window-wider`, `window-narrower`, `window-zoom`, `window-promote`, `window-demote`, `window-main-more`, `window-main-fewer`, `window-edge-left`, `-bottom`, `-top`, `-right`, `window-float` | Built and registered (the `window-commands` package, `packages/window-commands/WindowCommands.lean`; "Window commands as built") |
| The tab commands `tabKeys` names: `tab-next`, `tab-previous`, `tab-new`, `tab-close`, `tab-switch`, `tab-select-1` … `tab-select-9`; and `tab-rename`, `tab-move-right`, `tab-move-left`, with no key | Built and registered (the `tab-commands` package, `packages/tab-commands/TabCommands.lean`; "Tab commands as built") |
| `jump-backward`, `jump-forward`, `set-mark` | Built and registered (the `evil` package; "The jump list and marks") |
| `search-highlight-mode`, `hide-search-highlight`, which no key names | Built and registered (the `evil` package, `packages/evil/Evil/SearchHighlight.lean`), reached by the ex names `hlsearch`, `hlsearch!` and `noh` … `nohlsearch` ("Motions as built") |
| The fold commands `foldCommands` names: `fold-toggle`, `fold-open`, `fold-close`, `fold-open-all`, `fold-close-all`, bound to `z a`, `z o`, `z c`, `z R` and `z M` | Built and registered (the `fold-commands` package, `packages/fold-commands/FoldCommands.lean`), under the names the core declares (`Folds.names`, `lean/Editor/Folds.lean`), which the table names; `fold-toggle` is also the folds mode's `toggle` role, on `TAB` ("Fold keys as built") |
| `pointer-set-cursor`, bound to `<PrimaryPress>` | Built and registered (the `evil` package, `packages/evil/Evil/Pointer.lean`; "Clicks as built") |
| `wheel-scroll-down`, `wheel-scroll-up`, bound to `<WheelDown>` and `<WheelUp>` | Built and registered (the `evil` package, `packages/evil/Evil/Scroll.lean`; "Scrolling as built", "The wheel") |
| The motions `diagnostic-next`, `diagnostic-previous`, `diagnostic-next-error` and `diagnostic-previous-error`, which no table names, and `diagnostics-list` | Built and contributed by the opt-in package `lsp` (`packages/lsp/Lsp/Diagnostics/Motions.lean`, `Listed.lean`). `lsp` binds `] d`, `[ d`, `] e` and `[ e` to the motions itself with `bindMotion`, in no states, so under the Vim scheme they hold where typing is not text and take a count and an operator ("Registering a motion from `setup`, as built"); `]` and `[` begin no binding of the scheme's tables. The default config binds `SPC c x` to `diagnostics-list` ([language-servers.md](language-servers.md), "Getting to diagnostics, as built") |
| `lsp-hover`, which no table names | Built and registered by the opt-in package `lsp` (`packages/lsp/Lsp/Session.lean`, `Lsp/Hover.lean`). `lsp` binds `K` in normal state to it itself, Vim's keyword lookup, so with `lsp` `K` floats the language server's hover beside the cursor; without it `K` stays unbound in normal state, since no table names it ([language-servers.md](language-servers.md), "The type under the cursor, as built") |
| `clipboard-cut`, `clipboard-copy`, `clipboard-paste`, `select-all`, which the run tables name and the Edit menu's items and `s-x`, `s-c`, `s-v`, `s-a` run | Built and registered (the `evil` package, `packages/evil/Evil/Clipboard.lean`), under the names the core gives the Edit menu's clipboard items (`Clipboard.cutName` and the other three, `lean/Editor/Clipboard.lean`), which the menu names; the operator `replace`, which `visualRuns` names, is an entry of `Evil.operators` that no key binds |

| Table | Keys |
|---|---|
| `motions` | `h` left, `j` down, `k` up, `l` right, `w` word-forward, `b` word-backward, `e` word-end, `W` bigword-forward, `B` bigword-backward, `E` bigword-end, `0` line-start, `^` line-first-non-blank, `$` line-end, `g g` first-line, `G` last-line; `f` find-forward, `F` find-backward, `t` till-forward, `T` till-backward, each a motion that takes the character the next key names (`Bound.charMotion`); `;` find-again, `,` find-again-reverse; `n` search-next, `N` search-previous, `*` word-search-forward, `#` word-search-backward, `%` matching-bracket; `` ` `` mark-exact, `'` mark-line, each a motion that takes the character the next key names, a mark; `g e` word-end-backward, `g E` bigword-end-backward, `g _` line-last-non-blank, `+` and `RET` next-line-first-non-blank, `-` previous-line-first-non-blank, `_` lines-first-non-blank, `\|` to-column |
| `objects` | `i w` inner-word, `a w` a-word, `i W` inner-bigword, `a W` a-bigword, `i "` `a "`, `i '` `a '`, `` i ` `` `` a ` `` the quote objects, `i (` `i )` `i b` inner-paren, `a (` `a )` `a b` a-paren, `i [` `i ]` inner-bracket, `a [` `a ]` a-bracket, `i {` `i }` `i B` inner-brace, `a {` `a }` `a B` a-brace, `i <` `i >` inner-angle, `a <` `a >` an-angle, `i t` inner-tag, `a t` a-tag, `i s` inner-sentence, `a s` a-sentence, `i p` inner-paragraph, `a p` a-paragraph (line-wise), `a f` a-function, `i f` inner-function, `a c` a-class, `i c` inner-class, `a a` an-argument, `i a` inner-argument: in normal state's pending keymaps, read only while an operator waits, and in both visual states' keymaps |
| `operators` | `d` delete, `c` change (enters insert), `y` yank (changes no text), `=` indent, `g ~` invert-case, `g u` downcase, `g U` upcase, `>` shift-right, `<` shift-left, `g q` format, `g w` format-keep, `!` filter (changes no text); `q` after `g q` is `formatOperators`' (pending keymaps only) |
| `caseOperators` | `~` invert-case, `u` downcase, `U` upcase, the same operators as `g ~`, `g u` and `g U`: in both visual states' keymaps, and in normal state's pending keymaps, where they are the second key of `g~~`, `guu` and `gUU`; not in normal state's own, where `~` is invert-char and `u` undo |
| `normalCommands` | `i` insert, `a` append, `I` insert-line-start, `A` append-line-end, `o` open-below, `O` open-above (each enters insert and changes text); `x` delete-char, `p` put-after, `P` put-before, `~` invert-char, `C-a` increment-number, `C-x` decrement-number (each changes text); `r` replace-char, a command that takes the character the next key names (`Bound.charCommand`) and changes text; `R` replace-state (enters replace and changes text); `D`, `C`, `Y`, `S`, `s` and `X`, each an operator and its target bound to one key (`Bound.composed`): `d$`, `c$`, `yy`, `cc`, `cl` and `dh`; `J` join and `g J` join-raw, operators composed over lines like `Y` and `S`; `u` undo, `C-r` redo, `:` ex, `C-g` keyboard-quit, `C-o` jump-backward, `C-i` and `TAB` jump-forward; `m` set-mark, a command that takes the character the next key names (`Bound.charCommand`); `.` the repeat key, a part of speech of its own (`Bound.repeat`); `v` visual, `V` visual-line (each enters that state); `"` the register prefix; `<PrimaryPress>` pointer-set-cursor (enters no state) |
| `insertCommands` | `<Escape>` normal (enters normal); `<Backspace>` insert-delete-backward, `C-w` insert-delete-word-backward, `RET` at-point-return, `TAB` at-point-tab, `<ArrowLeft>` insert-left, `<ArrowRight>` insert-right, `<ArrowUp>` insert-up, `<ArrowDown>` insert-down, `C-SPC` at-point-complete, `C-n` at-point-next, `C-p` at-point-previous, `S-TAB` at-point-backtab, `C-g` at-point-quit, `<PrimaryPress>` pointer-set-cursor, `<WheelDown>` wheel-scroll-down, `<WheelUp>` wheel-scroll-up, `C-k` kill-line, `C-y` yank and `M-y` yank-pop, each of which restarts the last change as `i` as the arrow keys do (each enters no state, and none is a change dot repeat replays) |
| `replaceCommands` | `<Backspace>` replace-delete-backward (enters no state; adds the backspace character to the recording, as insert state's does). Replace state walks `insertCommands` after it, so every other key is insert state's |
| `visualCommands` | `<Escape>` and `v` normal, `V` visual-line, `"`, `<PrimaryPress>` pointer-set-cursor (enters normal) |
| `visualLineCommands` | `<Escape>` and `V` normal, `v` visual, `"`, `<PrimaryPress>` pointer-set-cursor (enters normal) |
| `minibufferCommands` | `RET` minibuffer-accept, `<Escape>` minibuffer-cancel, `TAB` minibuffer-insert, `C-n` minibuffer-next, `C-p` minibuffer-previous (`S-TAB` is not bound), `<Backspace>` minibuffer-delete-backward, which deletes the character before the bar and, on an empty minibuffer, cancels the prompt as Vim's `<BS>` does, `C-u` minibuffer-delete-to-start, which deletes from the bar to the input's start (each enters no state, and none is a change dot repeat replays); `<ArrowLeft>` the motion left, `<ArrowRight>` the motion right; `<ArrowUp>` minibuffer-history-older and `<ArrowDown>` minibuffer-history-newer, which recall from the prompt's history with the text before the bar as a prefix, and `S-<ArrowUp>`/`<PageUp>` minibuffer-previous and `S-<ArrowDown>`/`<PageDown>` minibuffer-next, which recall without it in a prompt that lists no candidates, as `C-p` and `C-n` do there ("The searches", the search history) |
| `scrollCommands` | `C-d` scroll-down, `C-u` scroll-up, `C-f` scroll-page-down, `C-b` scroll-page-up, `z t` scroll-line-to-top, `z z` scroll-line-to-center, `z b` scroll-line-to-bottom, `z RET` scroll-line-to-top-first-non-blank, `z .` scroll-line-to-center-first-non-blank, `z -` scroll-line-to-bottom-first-non-blank, `C-e` scroll-line-down, `C-y` scroll-line-up, `<WheelDown>` wheel-scroll-down, `<WheelUp>` wheel-scroll-up (each changes no text and enters no state) |
| `windowCommands` | `windowKeys` as normal state's table, each key running its window command, which changes no text and enters no state: the table under "Window commands as built", `C-w H`, `J`, `K` and `L` among them (window management's phase 3), and `C-w F` (phase 4). It is not in normal state's pending keymaps, so `d C-w s` resets |
| `tabCommands` | `tabKeys` as normal state's table, tmux's tab keys under `C-w`, each running its tab command, which changes no text and enters no state: the table under "Tab commands as built" (window management's phase 5) |

The run tables (`StateRecord.runs`), which say what a command name is
completed as in a state, for a key bound to the name and a menu item that
names it ("So a command enters no state: a key does"):

| Table | Runs |
|---|---|
| `normalRuns` | `clipboard-paste` as `"+P`; `select-all` as itself, entering `visual-line` |
| `insertRuns` | `select-all` as in normal state |
| `visualRuns`, of both visual states | `clipboard-copy` as `"+y`, `clipboard-cut` as `"+d`, `clipboard-paste` as the operator `replace` from `+`, each over the selection, and `select-all` as in normal state |

| State | Keymaps, in precedence order | Cursor | Selection | The grammar reads |
|---|---|---|---|---|
| `normal`, the initial state | `normalCommands`, `windowCommands`, `tabCommands`, `scrollCommands`, `foldCommands`, `operators`, `motions`; while an operator waits, `objects`, `scrollCommands`, `operators`, `caseOperators`, `formatOperators`, `motions` | Block | Inclusive | |
| `insert` | `insertCommands` | Bar | Exclusive | Typing is text |
| `replace` | `replaceCommands`, `insertCommands` | Underline, evil's `hbar` | Exclusive | Typing is text, and overwrites (`replace-self-insert`) |
| `visual` | `visualCommands`, `scrollCommands`, `operators`, `caseOperators`, `motions`, `objects` | Block | Inclusive | Operators act on the selection, and a line-wise text object (`i p`, `a p`) enters `visual-line` (`lineObjectEnters`) |
| `visual-line` | `visualLineCommands`, `scrollCommands`, `operators`, `caseOperators`, `motions`, `objects` | Block | Line | Operators act on the selection, and a text object that is not line-wise enters `visual` (`objectEnters`) |
| `minibuffer`, the state of the minibuffer's view | `minibufferCommands` | Bar | Exclusive | Typing is text |

**The scroll keys are in normal state and the two visual states**, and not
in `insert` or `minibuffer`: there `C-d` and `C-u` are Vim's editing keys,
and `z` is text. `C-u` is built in `minibuffer`, where it deletes to the
input's start; `C-d` is built in neither, nor `C-u` in `insert`. `z` begins three sequences and is
bound to nothing itself, so in those three states it is a prefix: a `z`
followed by a key that completes none of them runs nothing. None of the
four control keys is the interrupt key, `C-g`, which normal state binds
to `keyboard-quit`.

No key enters `minibuffer`: the registry names it as the state of the
minibuffer's view (`states.minibuffer`), and the scheme puts a view in it
when it is told the view is the minibuffer's ("The minibuffer", under
Modes, which says why it is a state of its own and why its two keys are in
its table).

A key string in a table that `Key.parse` refuses binds nothing, which a
check catches: each table's keymap has as many bindings as the table has
rows.

`Vim.Default` also holds the role table (`roles`), the leader (`leader`,
`SPC`), the localleader (`localLeader`, `<leader> m`, read with
`Key.parseStrokes`), as key strings (the table under "Roles"), and the names of its six states as
config names them for a binding (`SchemeState.normal`, `.insert`,
`.replace`, `.visual`, `.visualLine`, `.minibuffer`), which the records of `states`
take their names from. A role whose string is refused is on no key, which
the scheme contract reports.

## Other schemes

| Scheme | `Binding` | `State` |
|---|---|---|
| Vim | `Vim.Bound`: a part of speech, or the register prefix | Each view's Vim state, the keys typed, the count, the register, the pending operator, the prefix, the last change |
| Emacs-style | `Command` | Prefix, universal argument |
| Selection-first (Kakoune, Helix) | `Command` | Count, prefix |
| CUA | `Command` | None |

Only the Vim scheme ships. A trivial second scheme, the test scheme, is
published for tests to keep the interface honest (see "The test scheme"
and Testing).

## Modes

Status: built (`lean/Editor/Role.lean`, `lean/Editor/Mode.lean`, the
registry's modes in `lean/Editor/Config/Registry.lean`, a buffer's modes in
`lean/Editor/State.lean`; the module docs have the detail). Three modes
ship: the minibuffer's ("The minibuffer"), `compilation` ("The compile
mode, as built") and `code` ("Languages and the code mode").

A mode is a value in a registry keyed by name. It is not a type class,
because instances resolve at elaboration time and the active mode is chosen
at runtime. It is not a closed inductive, because config must be able to
add modes.

```lean
structure Mode where
  name       : String
  parent     : Option String := none                -- derived modes
  roles      : List (Role × String) := []           -- role, command name
  locals     : List (String × String) := []         -- suffix as a key string, command name
  tuned      : List Mode.Tuning := []                -- hand-tuned keys, each tuning for one scheme
  syntaxTree : Option Mode.SyntaxTree := none       -- how its text is parsed and drawn
  syntaxTreeOfLanguage : Bool := false              -- or as its buffer's language says
  onEnter    : ViewId → EditorM Unit := fun _ => pure ()

structure Mode.Tuning where
  scheme : String                                    -- the scheme's name (`InputScheme.name`)
  keys   : List (String × String)                    -- key string, command name

structure Mode.SyntaxTree where
  grammar     : String                               -- the library's grammar: rust, json, markdown, toml, lean
  highlights  : Option String := none                -- query source; none: drawn plain
  captures    : List (String × Option FaceName) := [] -- config's capture faces, over the shipped default
  injections  : Option String := none                -- injections query source; none: no injections
  textObjects : Option String := none                -- text objects query source; none: none
  indents     : Option String := none                -- indents query source; none: none
```

- **`syntaxTree` says how the mode's text is parsed and drawn**: a grammar
  of the library's syntax service, the highlights query's source, config's
  mapping of capture names to faces over the shipped default
  (`lean/Editor/Highlight.lean`), and the sources of the injections, text
  objects and indents queries. A language's tree gets the sources its
  declared grammar's directory holds (`Language.Grammar.treeOf`, "Declared
  grammars" below); a source still none is no query of its kind, since the
  library compiles in no grammar and ships no query (a tree with no
  highlights is drawn plain, `Highlight.noHighlights` said); an empty
  source captures nothing, which turns that part off too. It is not
  called `syntax`, which is a keyword of Lean's. A derived mode with none
  takes the nearest of its lineage (`Mode.syntaxTreeOf`). Config writes it
  in `defineMode`; there is no other registry API.
- **`syntaxTreeOfLanguage` takes the tree of the buffer's language** in
  place of one of the mode's own: the `code` mode's ("Languages and the
  code mode"). In a lineage the nearest mode that has its own tree, or
  takes the language's and the buffer has one, says.
- **`Mode.Entered` is what every mode entry does, from a package**: an
  extension point of the core (`lean/Editor/Mode.lean`), Emacs's
  `after-change-major-mode-hook`. Each value runs once, with the buffer's
  id, after the lineage's on-enter actions, inside the command that set the
  mode (`lean/Editor/Command/Dispatch.lean`), so its requests are guarded
  and rolled back with the command. The input methods decide a buffer's
  method there ("Which buffers and prompts start with a method on").

No scheme's `Binding` type appears in `Mode`. A mode cannot name the
binding type of a scheme it has never heard of, and it does not need to. A
top-level key appears only as a key string the mode tunes for one scheme,
which it names by the scheme's name (`tuned`, "Hand-tuned keys"): under
any other scheme it binds nothing.

- **Commands are named by `String`**, as everywhere in the registry: a
  role's command and a suffix's are looked up when the key runs.
- **A suffix is a key string**, as every binding table in the repository
  is (`bindKey`, `Vim.Default`), so a suffix written twice is visible (a
  `Keymap` would merge it), and suffixes are compared as parsed chords
  (`TAB` and `<Tab>` are one suffix). A string can fail to parse, so
  `Mode.check` reports an unreadable suffix too.
- **A hand-tuned key is a key string too** (`Mode.Tuning`: the scheme's
  name, then key strings and command names), compared as parsed chords
  within one scheme's tuning, so a key tuned twice for a scheme and an
  unreadable one are reported as a suffix's are.
- **The owner is on the registry entry** (`Config.ModeEntry { owner, mode
  }`), as for commands, jobs and key bindings, not on the record: `setup`
  cannot choose its owner, and a reload replaces an owner's modes
  (`Registry.replaceModes`).
- **`setup` refuses** a mode name defined twice, and a mode with a problem
  that needs no scheme (an unregistered role, a suffix used twice, an
  unreadable suffix, a hand-tuned key used twice for one scheme, an
  unreadable hand-tuned key), with a message naming the mode and the problem: the
  same rule as a key sequence bound twice. Shadowing needs a scheme, which
  the registry does not know, so only `Mode.check` reports it.

### How a mode declares keys

| What the mode needs | How it is declared | Cost per scheme |
|---|---|---|
| Text editing in its buffers | Vocabulary only: motions and text objects. The scheme's grammar does the rest | None |
| Standard actions: next and previous item, activate, quit, refresh, toggle, mark | The mode fills named **roles**. Each scheme maps roles to keys once | One table per scheme |
| Mode-specific commands | The mode picks a mnemonic suffix. The scheme supplies the prefix (`<localleader>` in Vim) | None |
| Hand-tuned top-level keys | Key strings and command names on the mode, under the scheme's name (`Mode.tuned`) | Per mode and per scheme, opt-in |
| Completion at point in its buffers | The mode lists the names of its at-point sources (`Mode.atPoint`), after config's and compiled code's uses for it ("Completion at point") | None |

- **Roles** are registered names, an open set curated by the core.
- **Hand-tuned keys** live on the mode record, each tuning naming its
  scheme, so they sit beside the mode in its package. The standard library
  writes them for Vim only.

### Roles

Built (`Role.registered`; the tables are `TestScheme.roles` and
`Vim.Default.roles`, with the leaders beside them).

**The set** is nine roles, the ones the table below names. The first
seven, `next-item`, `previous-item`, `activate`, `quit`, `refresh`,
`toggle` and `mark`, are the actions list-like special buffers share (what
evil-collection rebinds most). The last two, `next-link` and
`previous-link`, move between a buffer's links (`Editor/Link.lean`): they
recur in every generated buffer with links, whatever its mode, filled by
the links mode, whose keymaps go first where a buffer has links ("Active
keymaps", "The links mode"). No other action has two unrelated users yet.
`toggle` is also taken by the folds mode (`lean/Editor/Folds.lean`), whose
keymaps go after the links mode's where a buffer has foldable ranges: there
it folds or unfolds the section under the cursor, and off every range runs
the buffer's own `toggle` ("Active keymaps", "The folds mode"). Opening,
closing, opening all and closing all folds are no roles: they have no
second user in an unrelated mode, so the Vim scheme binds their names
directly (`z o`, `z c`, `z R`, `z M`, and `z a` for `fold-toggle`; "Fold
keys as built").

**The rule for adding a role.** A role is a standard action that recurs,
with one meaning, in modes that have nothing else in common. An action of
one mode, or of one family of related modes, is a leader suffix (or lives
on a parent mode). Roles are curated by the core: config cannot add one,
and a mode that names a role that is not registered is reported by
`Mode.check` and refused by `setup`. Adding a role is one core commit: its
name in `Role.registered`, and a row in the role table of every scheme in
the repository (the Vim scheme's and the test scheme's). The scheme
contract fails a scheme without the row. Renaming or removing a role
changes every mode that fills it.

- **A role is a name** (`structure Role where name : String`), with a
  constant for each registered role and `Role.registered`. The set is open
  to the core, and a mode may name a role that is not registered, which
  `Mode.check` must be able to report; a closed inductive could not
  represent that mistake.
- **Each scheme's role table, leader and localleader are fields of
  `InputScheme`** (`roles : List (Role × List Key)`, `leader : List Key`,
  `localLeader : List Key.Stroke`), so the scheme contract and a mode's
  keymaps read them without knowing the scheme. The localleader is written
  over the leader, so it may begin with `<leader>`; `InputScheme.leaders`
  resolves the two in force as chords, given config's in place of the
  scheme's.

| Role | Test scheme | Vim scheme |
|---|---|---|
| `next-item` | `C-n` | `j` |
| `previous-item` | `C-p` | `k` |
| `activate` | `RET` | `RET` |
| `quit` | `C-q` | `q` |
| `refresh` | `<F5>` | `g r` |
| `toggle` | `TAB` | `TAB` |
| `mark` | `C-SPC` | `m` |
| `next-link` | `M-n` | `] l` |
| `previous-link` | `M-p` | `[ l` |
| **leader** | `C-c` | `SPC` |
| **localleader** | `C-c` (`<leader>`) | `SPC m` (`<leader> m`) |

- **The test scheme's keys print nothing**, so none is ever a self-insert,
  and `C-c` is Emacs's prefix for a mode's keys. Its localleader is the
  leader itself, so a mode's suffixes are under `C-c`.
- **The Vim scheme's are evil-collection's usual keys for list buffers.**
  `j` and `k` replace the motions only in buffers whose modes fill those
  roles, which is the design's intent; `g r` merges with the `g g` prefix.
  The link roles are on `] l` and `[ l`, vim-unimpaired's keys for the
  location list; no default state binds `]` or `[`, and `TAB` stays
  `toggle`'s, which folds take: the folds mode fills it with `fold-toggle`
  in a buffer with foldable ranges.
- **The Vim scheme's leader is `SPC` and its localleader `SPC m`**, Doom
  Emacs's. `SPC` begins no binding of any default state, so a sequence
  under it reaches nothing of the scheme's; neither leader holds where
  typing is text, so `SPC` is still a space in insert state ("Which keymaps
  a key is looked up in"). The role `mark` is on `m`, which neither leader
  begins with. A config that sets the leader moves the localleader with it:
  `leaderKey "\\"` puts a mode's suffixes under `\ m`.
- **The scheme contract has three properties for modes**: every registered role has
  a key (`everyRoleHasKey`); the leader and the localleader in force by
  default are not empty, no two roles share a key sequence, and no role's
  keys begin with either or are a prefix of either (`leaderAndRolesApart`),
  since a role key that collided with a suffix under one would make one of
  them unreachable, which no check of one mode can see; and the key bound
  to what the scheme says a mode's key is bound to
  (`modeCommand`) of a name yields an invocation of that name and leaves
  nothing pending (`modeCommandRuns`), as `namedCommandRuns` does for
  `command`.

**A mode's keymaps** (`Mode.keymaps scheme mode`). A mode makes, for a
scheme, a keymap of its hand-tuned keys for the scheme's name (below), then one of its roles and
suffixes: each role it fills bound at the scheme's key for the role, and
each suffix bound at the localleader followed by the suffix, each to
`scheme.modeCommand` of the command's name. The localleader is the one in
force: the registry passes the leaders config set, or the scheme's
(`Mode.keymaps scheme mode leaders`, `Registry.modeKeymaps`), so a reload
that sets another leader moves every mode's suffixes. A role the scheme's
table lacks, an unreadable suffix and an unreadable tuned key bind nothing; a suffix written with
`<leader>` is unreadable. A mode may describe its roles and suffixes for
the key hints (`roleDescs : List (Role × String)`, `localDescs : List
(String × String)`, a suffix matched as parsed chords, so `TAB` is
described by `<Tab>`): side tables, so no existing `roles` or `locals`
literal changes, and `Mode.keymaps` puts each description on its binding.

### Hand-tuned keys

Built (`Mode.tuned`, `Mode.Tuning`, `InputScheme.name`,
`InputScheme.defaults`, `Mode.check`). A hand-tuned key is a bare key a
mode gives one scheme in place of a role or a suffix: evil-collection's
`s` to stage in magit's status buffer is the model.

**Where a package's bare keys for a scheme live: on the mode.** A mode
carries a list of tunings (`tuned : List Mode.Tuning`), each naming the
scheme it is for by the scheme's name (`InputScheme.name`) and giving key
strings and command names, as its suffixes do. So a package's bare keys
sit beside the mode they serve, in the package that defines it, and that
package's tests see them. Under a scheme, `Mode.keymaps` puts the keys of
the tunings that name the scheme's name first, in a keymap of their own,
each bound to `scheme.modeCommand` of its command, then the roles and
suffixes. So a tuned key wins over a role on the same keys, and under the
Vim scheme it is a `.mode` binding: it holds where typing is not text, and
in insert state it is typed text.

- **The first user is `vc-status`** under `vim`: the version-control
  package tunes evil-collection-magit's fourteen status-buffer keys (`s`
  stages, `u` unstages, `x` discards, and the rest;
  `VersionControl.vimKeys`, [version-control.md](version-control.md),
  "Bare keys under the Vim scheme"), beside the mode, and pins them in its
  own checks (`statusVimKeyChecks`). The other vc buffers, the agent's and
  rdm's can add a `Mode.Tuning` the same way.
- **The second is `repl`** under `vim`: `C-n` and `C-p` move to the next
  and previous turn in a REPL buffer, where normal and visual state bind
  neither, pinned in its own checks (`ReplTest.modeChecks`; "The REPL
  mode, as built", below).
- **A scheme's name** is `InputScheme.name`, empty by default. The Vim
  scheme's is `EvilApi.schemeName` (`vim`), declared in the interface
  package `evil-api`, so a package that tunes keys for Vim requires that
  interface and names the constant ("Reaches by name",
  `extension-points.md`); the scheme package evil supplies takes the same
  name. The test scheme's is `test`.
- **A scheme of another name, or a nameless one, binds none of them.** A
  mode's Vim keys do not leak into an Emacs-style scheme, which can be
  given its own `Mode.Tuning` later (magit's own table, for one).
- **What a mode cannot mean** grows two problems that need no scheme
  (`Mode.problems`, so `defineMode` refuses them as it does a suffix's): a
  key tuned twice for one scheme, compared as chords
  (`duplicateTuned`), and a key string that is not keys
  (`unreadableTuned`). The same key tuned for two schemes is no problem.
- **A tuned key shadows a scheme binding** when the scheme's own keymaps
  (`InputScheme.defaults`; the Vim scheme's are every state's keymaps) bind
  exactly the same sequence (`Keymap.resolve scheme.defaults keys` is
  bound). `Mode.check` reports it, for the tunings that name the scheme. A
  tuned key that is a strict prefix of a default stays under the open
  question "Unreachable bindings". In a read-only buffer the shadow is
  the point: a status buffer's `u` unstages rather than undoes. So the
  report is expected there, and it is not a refusal. No gate step runs
  `Mode.check` on a package's mode under the Vim scheme: no module can see
  both the package and evil, an implementation package.
- **Why the mode and not the scheme's table.** The scheme used to hold the
  table (`InputScheme.tuned`, a mode's name and a binding of the scheme's
  type), and the Vim scheme's was empty. A key there would have named the
  mode and its commands by string from evil, so evil would have had to
  require each mode's interface package to name them as constants, and
  the mode's own tests could never see its keys, since evil is an
  implementation package. A scheme is a static value, chosen before any
  `setup` runs, so no package could add to its table either. Keeping one
  mechanism, the scheme's table was removed.
- **Config** tunes a mode's keys in `defineMode` with no other API, and the
  refusals above apply.

### A buffer's modes

Built (`EditorState.setMajorMode`, `addMinorMode`, `removeMinorMode`; the
requests over them, `lean/Editor/State/Request.lean`; and the operations a
command calls, `ViewId.setMajorMode`, `BufferId.addMinorMode` and
`BufferId.removeMinorMode`, `lean/Editor/Api.lean`). A buffer has one major
mode, or none (`Buffer.major : Option String`), and minor modes
(`Buffer.minors`, the one added last first). They are names: a buffer can
hold a name no registered mode has (a reload may drop it), which
contributes nothing.

- **Pure state operations** set the major mode and add or remove a minor
  mode, shaped like `removeWindow`. Setting the major mode says whether the
  mode became the major mode; it did not when the buffer already had it.
  Adding a minor mode already there, and removing one not there, change
  nothing.
- **A command sets a mode by a request.** The request names the mode: it
  is plain data, and cannot hold the mode or its `onEnter`, which is a
  program over the port the request belongs to. So the loop that runs the
  command answers it with what it is told of the registry
  (`Loop.Registered`, made by the host from the registry as it is at that
  step; `lean/Editor/Command/Dispatch.lean`).
- **`onEnter` runs when a mode becomes a buffer's major mode**, with the
  view it was set through, once, inside the command that asked. Setting the
  major mode the buffer already has changes nothing and runs nothing. For a
  derived mode the actions of its lineage run root first, each once, as
  Emacs's derived modes run their parent's body first. Setting a name no
  registered mode has is refused (`noSuchMode`), after a view with no
  window (`noSuchWindow`), each with nothing changed and nothing run; the
  pure operation takes any name and refuses only a buffer there is none of
  (`noSuchBuffer`).
- **An on-enter action is part of the command.** Its program is put before
  the rest of the command's, so its requests are guarded against the
  interrupt and rolled back with the command, and its own state requests
  are answered from the state the command had reached, in which the mode
  is already the buffer's. An action that is refused refuses the command.
  Phase 7 ran the actions from a registry operation that was handed the
  state and handed it back; that operation is gone, because an action's
  own state requests would have been answered from a state it could not
  see.
- **A major mode with a syntax tree is highlighted.** When the mode that
  became the major mode, or the nearest of its lineage, has a syntax tree,
  the loop runs `Highlight.enter` before the on-enter actions, inside the
  command: with a snapshot of the buffer's text it attaches the text with
  the grammar, compiles the tree's highlights query, and has the library draw the text with each capture in the
  face `Highlight.faceOf` gives (the capture's own entry, else its first
  component's, else none; config's mapping over the shipped
  `syntax.<capture>` default), then releases the query, which the library's
  highlighter keeps. A refusal of the syntax tree port is said in the echo
  area, ``highlights: `<mode>`: <refusal>``, and stops those steps: the
  mode is set and the command is not refused, so a query of config's that
  does not compile keeps no buffer out of its mode. The text is detached
  first, so it is drawn plain, as the echo area says: a refused attach
  replaces nothing, and an attach with the grammar the text already has
  keeps its highlighter, so without it the mode before would still be
  drawn. A tree that names no highlights query runs none of these steps:
  the text is detached and ``highlights: `<mode>`: <Highlight.noHighlights>``
  said. After highlights
  that succeeded, four more steps, each from the tree's own source, a tree
  that names none of a kind skipping its step: the text's injections (compiled, `inject`ed, released); a language
  for each grammar the library has (its highlights, the mode's own for its
  grammar, in the faces of the mode's mapping, so config's capture faces
  reach embedded code, and its injections; names are grammar names, an
  alias names nothing); and the text objects and indents queries, each kept
  as its kind (`keep`). A refusal in one of these stops that step alone and
  is said under the mode's name, ``injections: `<mode>`: …``,
  ``text objects: `<mode>`: …`` or ``indents: `<mode>`: …``; the
  highlights stay and the text is not detached. When a mode with no
  syntax tree replaces one with a syntax tree, the text is detached, which
  drops its highlights; when neither has one, the port is asked nothing.
  What the port did is not undone on rollback, as the clipboard is not.
- **The buffer's language is read too.** Both lineages, the old and the
  new, are read with the tree of the buffer's language
  (`Mode.syntaxTreeOf lineage language`, the entry looked up by the
  buffer's `language` in the loop's table), which a mode that takes the
  language's gives. Opening a file chooses its language and sets `code`
  ("Languages and the code mode").
- **Adding a minor mode runs no action** yet (left open).
- **Minor modes turned on by markers.** A compile contribution
  (`packages/compile-api/CompileApi.lean`; "The compile mode, as built")
  names marker files. When a buffer's file opens and its workspace is
  known, the job `find-mode-markers` looks for every registered
  contribution's markers from the file's directory up to and including the
  workspace's root, never above it, or in the directory alone for a file
  with no workspace ([projects.md](projects.md), "A buffer's workspace").
  Each mode with a marker there is added as a minor mode, its root the
  directory of its nearest marker, or of its farthest for an outermost
  mode (`cargo-mode`). The buffer keeps its on-modes as the
  local `marker-modes`, nearest root first and, at one root, in
  registration order; they are added so that `Buffer.minors` lists the
  nearest first, so its keymap wins as its command is `compile`'s default.
  It happens once, when the file opens; a reload's contributions apply to
  files opened after it. With no contribution registered no job starts;
  every host ships three, so every file's open starts it. A mode that
  computes its commands checks its listing as it turns on.
  A mode turned on so needs no `Mode` record: one registered under its
  name contributes its keys as any minor mode's do.

Pinned by `ModelTest.modeEnterChecks`, through the loop,
`ModelTest.apiStateChecks`, and, for a syntax tree,
`ModelTest.highlightFaceChecks` and `ModelTest.highlightEnterChecks`, and
`ConfigTest`'s check that a job's command setting such a mode reaches the
host's syntax tree.

### Languages and the code mode

Status: built by `language-modes` phase 2 (`lean/Editor/Language.lean`;
the module docs have the detail). A buffer's language is chosen from its
file name, and one generic major mode, `code`, parses and draws its text
as the language says. There is no mode per language.

```lean
inductive Language.Pattern where
  | name (fileName : String)        -- the exact base name: Cargo.lock
  | extension (extension : String)  -- rs for *.rs

structure Language where
  name       : String                -- how a buffer records it, and how config overrides it
  patterns   : List Language.Pattern
  syntaxTree : Mode.SyntaxTree       -- a grammar and the overrides a mode takes
  indentUnit : Option Language.IndentUnit := none  -- spaces n, or tab; none leaves it to config
  tabWidth   : Option Nat := none                  -- columns a tab reaches to; none leaves it to config
```

`Language.IndentUnit` is a module of its own,
`lean/Editor/Language/IndentUnit.lean`, which imports nothing, so the state
requests can name it (`Language → Mode → Command → State.Request` would
otherwise be a cycle).

- **The shipped table** (`Language.shipped`) is `rust` (`*.rs`, four
  spaces), `json` (`*.json`, two), `markdown` (`*.md`, two), `toml`
  (`*.toml` and `Cargo.lock`, two) and `lean` (`*.lean`, `lakefile.lean`
  included, two), each parsed with the grammar of its name and its shipped
  queries. Each is a named definition, so config writes
  `{ Language.rust with … }`. `toml` draws its booleans, a capture the face
  vocabulary has no face for, as constants; a TOML file with another name
  (`uv.lock`) is one line of config. `lean` draws its booleans as
  constants, its characters as strings and its namespaces as modules, three
  captures the vocabulary has no face for.
- **The languages beyond the core's table** are the default package
  `languages`' (`packages/languages/Languages/Grammars.lean`, its package
  `languages-grammars`), which no core test reads: `yaml`, and since the
  shipped-grammars-package roadmap's phase 5 `java`, `swift`, `ruby`
  (with `Gemfile` and `Rakefile`), `python`, `javascript` (with `.jsx`),
  `typescript`, `tsx`, `c` (with `.h`), `cpp` and `clojure` (whose grammar
  is `clojure_orchard`, the name its library exports). Each maps its
  query's captures as the core's entries do, `variable` to no face where
  the query starts with a catch-all identifier pattern, so the earliest
  pattern's rule lets the closer captures draw
  ([rust-library.md](rust-library.md), "Highlights, as built"); the
  package's README lists each language's files and grammar.
- **The rule is pure and the core's** (`Language.forPath`). The table is in
  precedence order: config's entries, in the order config defined them,
  then the shipped ones config did not replace by name
  (`Language.over`; the registry's `languageTable`). The first entry with
  an exact base-name pattern of the path's base name wins; else the first
  with an extension pattern the base name ends in after a dot, with
  something before it; else none. So a base name beats an extension, and
  config's entry beats a shipped one of equal pattern. Patterns are typed
  and case-sensitive; one that is empty or holds `/` is refused by
  `setup`.
- **`code`** (`Language.codeMode`) has no tree of its own and
  `syntaxTreeOfLanguage` set, so highlighting, injections, text objects
  and indents come from the buffer's language. It fills no role and has no
  local command; a user's minor mode for a language is an ordinary minor
  mode.
- **A buffer records its language by name** (`Buffer.language`,
  `BufferId.setLanguage`), as it records its major mode: the entry is
  looked up in the loop's table when a mode is entered, so a reload's
  entry of that name is the one used next. An already-highlighted buffer
  is not highlighted again by a reload.
- **Opening a file** (`Files.takeIn`): once the new buffer is shown, the
  path's language is asked (`languageOf`, answered from the loop's table).
  For one, the buffer records it and is set to `code`, so the mode's entry
  attaches and highlights the text inside the open's command. For none,
  nothing is recorded and no mode is set, as before languages. A path a
  buffer already holds is shown and nothing is chosen again. The minor
  modes the file's markers turn on ("A buffer's modes") come after, in the
  command of the `find-mode-markers` job the open starts. Setting a major
  mode leaves the minor modes alone and adding a minor mode leaves the
  major mode alone, so a `.rs` file under a `Cargo.toml` ends in `code`,
  with its language, and with `cargo-mode` on (pinned in parts: the
  language and `code` by the files' `languageOpenChecks`, the minor modes
  by the workspace's `workspaceModesChecks`, and that each leaves the other
  alone by the core's mode checks of the editor state; the compile mode's
  `compileHookChecks` run on stand-ins for the files and the workspace).
- **A config mode with its own tree wins when the user sets it**: it never
  looks at the language. One derived from `code` with no tree takes the
  language's.
- **A grammar config declares** (`defineGrammar`,
  `lean/Editor/Language/Grammar.lean`, roadmap `syntax-runtime-grammars`
  phase 4) is loaded from a native library at run time, as every grammar
  is (the library compiles in none; the default package `languages` ships
  the shipped languages' grammars the same way), and a language names it
  by name: entries need no new field.

  ```lean
  def setup : SetupM Unit := do
    defineGrammar "python" "/opt/grammars/libtree-sitter-python.dylib"
    defineLanguage { name := "python", patterns := [.extension "py"], syntaxTree := { grammar := "python" } }
  ```

  - *Defaults and the name rule.* The symbol defaults to
    `tree_sitter_<name>` and the query directory to `queries/` in the
    library's own directory, holding the query files directly; a
    declaration may give either, and a reparse policy (`whole` when it
    gives none). Its symbol must register its declared name
    (`GrammarSource.name symbol == name`), so another symbol is one
    without the `tree_sitter_` prefix: one name end to end, which languages
    name, an override replaces and the echo area says, with no change to the
    registration's port. A declaration whose symbol registers another
    name, a library or query directory that is not absolute, and a name
    declared twice refuse the `setup`. A declaration is held by owner in
    the registry (`Registry.grammars`), config's over a package's by name.
  - *The query files* are `highlights.scm`, `injections.scm`,
    `indents.scm` and `textobjects.scm`, the names nvim-treesitter and
    Helix use, and `rendered.scm` and `rendered-injections.scm`, this
    repository's, which a rendered Markdown view parses with
    (`Markdown.languagesOf`), read from the query directory and filled into
    the language's tree where the entry gives no source of its own: the
    entry's own override wins over a file. A missing file ships no query of
    its kind.
  - *Injected languages.* The declared queries also fill an injected
    language's tree, by grammar name (`Language.Grammar.injectedTreeOf`):
    the tree of the first language entry naming the grammar, or the bare
    grammar when none does, resolved as a buffer's is, the entry's own
    source winning over a file. So a Markdown fence of a config-declared
    or package-shipped grammar is drawn with the queries read from its
    directory; one of a grammar still awaiting its answer, or refused and no
    longer listed, gives no language. A language whose entry gives its own
    highlights uses them for its injections too. A Markdown buffer
    highlighted before the answers arrive is injected into again by the
    job's command (`Highlight.reinject`), its own parse and highlights
    kept, so its fences then take the answered queries.
  - *The order.* Each install whose grammar table is not empty starts the
    core's job `register-grammars` for its config generation, owned by
    `config`, after cancelling the old config's jobs
    (`lean/Editor/Language/Grammar/Register.lean`). The job registers each
    declaration and reads its query files; its command records the answers
    in the editor state, stamped with the generation, highlights every
    open buffer of a declared grammar's language again (detaching first,
    so an overridden grammar's buffer gets the new parser), injects into
    every other highlighted buffer again so that its fences take the
    answers, and says the refusals last. A buffer whose mode is set while the job runs is drawn
    plain, with nothing attached and nothing said, until the command
    highlights it; answers of an older generation are never read
    (`Language.Grammar.treeOf`), and an older generation's command, should
    one run, does nothing over a later generation's answers. The editor
    thread waits for none of it.
  - *The startup moment.* Every grammar is a declared one, the shipped
    languages' too (`languages-grammars`), so every editor registers its
    grammars at startup, through the job of its first install, or, with
    no config to load or a first reload that is rejected, the job of the
    packages' grammars alone (`Config.Event.withoutConfig`,
    `lean/Editor/Config/Reload.lean`): a file
    opened before the job's command runs (the window mode's file on its
    command line, say) is drawn plain for that moment, then highlighted by
    the command; a Markdown buffer's fences of a declared grammar are
    highlighted then too. This is accepted (the shipped-grammars-package
    roadmap's phase 4), and pinned by
    `ModelTest.grammarRegisterChecks`: the Markdown buffer opened before the
    command, and a `.rs` buffer of an editor started with no config, and of
    one whose first reload is rejected.
  - *Overrides and refusals.* A declaration named as a grammar registered
    before (a package's, say) replaces it for buffers highlighted after the
    registration. A refusal is said in the echo area,
    ``grammar `<name>`: <why>, so <what stays>``: "the grammar registered
    before stays", when the library still lists the name, which it does
    only once something registered it (its buffers keep the
    queries read at that registration, which the answers keep for each
    name this process registered), or "its languages have no syntax tree"
    (the buffer stays open as plain text). A query file
    that cannot be read for another reason than being missing is said too,
    with its path.
  - *Limits.* A declaration a later reload drops stays registered in the
    library until the editor restarts (the library has no unregister); its
    languages fall back as `treeOf` says. The declared queries fill only
    the language's tree and an injected language's, not a mode's own tree
    that names the grammar.
- **Indentation and tab width.** A buffer has two settings
  (`Language.Indentation`, `lean/Editor/Language/IndentUnit.lean`): its
  indent unit, one level of indentation, spaces `n` or a tab; and its tab
  width, the columns a tab character reaches to. Each is resolved on its
  own (`Language.Indentation.resolve`), the first that sets it winning:
  1. the buffer's own setting (`Buffer.indentation`), set by the commands
     `set-tab-width` and `set-indent-unit` of the default package `buffers`
     (`packages/buffers/Buffers/Indentation.lean`; `BufferId.setIndentation`),
     which ask with a prompt when called with nothing and change no other
     buffer;
  2. the buffer's language's entry (`Language.indentUnit`,
     `Language.tabWidth`), config's entry first;
  3. config's default (`defaultIndentUnit`, `defaultTabWidth`,
     `lean/Editor/Setup.lean`), each config-only and set at most once;
  4. the shipped default, two spaces and a tab width of 2
     (`Language.Indentation.shipped`): two spaces is what most of the
     shipped languages' own style guides indent by, and a tab width equal
     to the unit draws a tab the width of one level.
  A command reads the result through `Target.indentation` (`indentationOf`
  asks the loop for a language's, `Loop.Registered.indentationOf`); the
  loop hands each view its buffer's tab width (`View.tabWidth`,
  `Loop.Registered.indentationOfBuffer`), so the display draws a tab and
  answers every question at it.
  - The shipped languages that set four spaces are `rust` in the core's
    table, and `yaml`, `java`, `swift`, `python`, `c` and `cpp` in the
    `languages` package's; every other shipped entry sets two. None sets a
    tab width, so a tab is drawn at config's or the shipped width.
  - Insert state's `TAB` inserts the unit padded to the next stop: a tab
    for a tab unit, and for `.spaces n` the spaces from the bar's column to
    the next multiple of `n` (`Indent.tabInsertion`).
  - `=`, `>`, `<` and the commands that open a line write the unit;
    evil's shift and fill count a tab at the tab width.
  - A tab width of 0 is refused wherever it is set: by config
    (`problems`), by the command, and by the display (a view or a query of
    width 0 is malformed).
  - Not built: keeping a buffer's own setting across a restore, an ex form
    (`:set ts=4 sw=2 et`), detecting the indentation of a file's contents
    or `.editorconfig`, and a tab in a measured run or a block's text
    drawn at a view's width (both at the library's 8).
- Not built: setting a language on a buffer with no file by command;
  comment tokens; a formatter; indents queries for JSON, Markdown, TOML
  and Lean, whose buffers' `=` says there is none.

Pinned by `ModelTest.languageMatchChecks` (the rule and the table, pure),
`ModelTest.modeRecordChecks` (`code`'s tree), `FilesTest.languageOpenChecks`
(opening on the models, over the model's one grammar, `json`), and
`FilesTest.Linked.languageChecks` (Rust, JSON, Markdown, TOML and Lean, a
`.toml` file and `Cargo.lock`, a `.lean` file and `lakefile.lean`, and
config's override of Rust's query, through the host and the real syntax
binding), and `ContractTest`'s checks that a TOML text is drawn by the real
display with its keys, string and brackets in their faces' colours, and a
Lean text with its keyword, string and comment in theirs. A declared
grammar is pinned by `ModelTest.grammarDeclarationChecks` (the defaults,
the problems and `treeOf`, pure), `ModelTest.setupChecks` and
`ConfigTest.grammarSetupChecks` (a declaration as config writes it),
`ModelTest.reloadChecks` (the registry and the reducer's effect),
`ModelTest.modeEnterChecks` (the resolution and highlighting again),
`ModelTest.grammarRegisterChecks` (the job and its command, through the
loop's driver), `ConfigTest.reloadEchoChecks` (the host's start of the
job, and the next install's cancel of it) and `ContractTest.grammarDeclarationChecks` (the fixture grammar
library declared, registered, read and drawn over the real library).

### Why this shape

Emacs modes are written against Emacs keys, so Vim bindings are retrofitted
mode by mode; `evil-collection` is that retrofit, maintained by hand. Here
no mode is written against any scheme's keys, so there is nothing to
retrofit. Most of what the retrofit does (`j`, `k`, `RET` and `q` in
list-like buffers) is the roles row, which is one table.

Costs accepted:

- **Roles are a lowest common denominator.** A mode whose actions do not
  fit is pushed to leader keys, which are slower to type, or to hand-tuned
  keys.
- **Schemes other than Vim are second-class in special buffers.** They work
  through the first three rows and are less tailored until someone tunes
  them.
- **Authors must think in roles, not keys.** The types encourage this and
  cannot force it, since hand-tuned keys exist.

### Active keymaps

One pure function resolves what is active for a view, in precedence order:

```lean
def Config.Registry.activeMaps (registry : Registry) (scheme : InputScheme)
    (state : EditorState) (view : ViewId) : List (Keymap scheme.Binding)
-- the open prompt's category, then the links mode where the buffer has links,
-- then the folds mode where it has foldable ranges, then minor modes, then the
-- major mode, then global
```

As built. The global keymap is every owner's key bindings
(`Config.Registry.keymap`), oldest entry first, so of two owners that bind
one sequence the later wins. Under the Vim scheme the state's keymaps are
walked after the active ones ("Which keymaps a key is looked up in").

- **A key capture is above every tier**: while one holds for the focused
  view, its keys are walked in the capture alone, and none of the active
  keymaps nor the Vim state's tables is consulted ("A key capture
  (built)").
- **A mode's lineage** is the mode, then its parent, and so on, stopping at
  a name with no registered mode or one already in the lineage (so a cycle
  ends), bounded by the registry's size.
- **The keymaps of a mode** are, for each mode of its lineage, nearest
  first: its tuned keymap, then its role-and-suffix keymap. So a derived
  mode's own role wins, and a role it does not fill falls to its parent;
  the same for suffixes.
- **`activeMaps`** is each minor mode's keymaps, the minor added last
  first, then the major mode's, then the global keymap (every owner's key
  bindings in no prompt category). A view with no window has the global
  keymap alone.
- **The links mode** comes before the minor modes in a view whose buffer
  has links (`Buffer.links`; `text-and-display.md`, "Followable spans, as
  built"): the keymaps of the mode registered as `Links.modeName`
  (`links`), after a prompt's category keymap. It fills `activate`,
  `next-link` and `previous-link` (`lean/Editor/Links.lean`), so on a link
  following takes precedence over a mode's own `activate`. Off a link
  `link-follow` falls back to the buffer's own: it asks the registry which
  command the buffer's modes fill `activate` with
  (`RegistryRequest.roleCommand`, answered by `Registry.roleCommand` in
  the same order, minor modes first, each lineage nearest first, never
  the links mode) and runs it inside itself. With no mode of that name
  registered, the package `link-commands` left out, it contributes
  nothing and every mode behaves as before. Built by the rich text
  display roadmap's phase 3.
- **The folds mode** comes after the links mode and before the minor modes
  in a view whose buffer has foldable ranges (`Buffer.folds`;
  `text-and-display.md`, "Folds, as built"): the keymaps of the mode
  registered as `Folds.modeName` (`folds`). It fills `toggle` with
  `fold-toggle` (`lean/Editor/Folds.lean`), which folds or unfolds the
  section under the cursor and, off every foldable range, runs the command
  the buffer's own modes fill `toggle` with (`RegistryRequest.roleCommand`,
  which never asks the folds mode either), guarded against calling itself.
  A buffer with no foldable range, such as `version-control`'s status
  buffer, keeps its own `toggle`. acp's conversation declares each tool
  call a foldable range (agent-chat-interface phase 3), so `toggle` there
  is this mode's and its major mode fills only `activate`. `toggle` stays
  the folds mode's only role; the Vim scheme's `z` fold keys are scheme
  bindings of the core's fold names, which answer in every buffer ("Fold
  keys as built"). With the package `fold-commands` left out it contributes
  nothing. Built by the rich text
  display roadmap's phase 4.
- **A prompt category's keymap comes first** for the open prompt's
  minibuffer view, when the prompt has a category
  (`Prompt.candidates.category`): `Registry.categoryKeymap`, every owner's
  bindings given that category (`KeyBinding.category`), bound by the same
  leader and states rules as the global keymap's, oldest first, so
  config's binding of a sequence is over compiled code's. Those bindings
  are in no other keymap, and the menu bar never shows them. It is a
  keymap of its own, not a minor mode per category, because under the Vim
  scheme a mode's key does not hold where typing is text, which is the
  minibuffer state, while a plain command binding of the active tier does,
  ahead of the state's own table ("Which keymaps a key is looked up in").
  An at-point session's candidates are not a prompt and get none. Built by
  project navigation's phase 4 (`lean/Editor/Config/Registry.lean`).
- **The loop computes them from its own state.** The active keymaps depend
  on the buffers' modes, which only the loop's state holds, so the loop's
  `Keys.maps` is a function of the editor state and the view, which the
  loop applies to its own state (`Loop.key`), and the host supplies the
  registry's `activeMaps` for each event (`Headless.Running.keys`): a
  reload's modes and bindings hold from the next key.

### Per-mode state

Each mode wants state of its own type. Compiled modes use ordinary typed
fields. Modes defined in config use the store from
[lean-runtime.md](lean-runtime.md): a named cell with an encoding and a
version, which survives a reload that changes the type.

As built, with nothing new for it:

- **A compiled mode's state is a typed field** where the editor state's
  "Where a new field goes" table puts it (a field of `Buffer` for state of
  one buffer's mode, of `EditorState` for one per editor). The one mode
  that ships, the minibuffer's, keeps none of its own: the open prompt is
  a field of `EditorState`.
- **A config mode uses the store as built**: a `Store α` declared in the
  same `setup`, whose commands (`Store.command`) fill its roles and
  suffixes. Per-buffer state of a config mode is a buffer-local value
  (`BufferId.setValue`, `BufferId.value?`: a plain tree under a name, which
  a reload leaves where it is), or is kept inside its store's value.
  `ConfigTest.modeChecks` runs a config mode's role on a store command.
- **An `onEnter` is a plain `EditorM` program** and cannot write a store.
  It can set a buffer-local value, since that is a request of the editor's
  port.

### The minibuffer

**Where it is drawn** (since the display pipeline's last phase). The
minibuffer's place is the frame's bottom strip, outside the area the
window layout tiles, and always takes the frame's bottom row, as tall as the display's `message` height: with no
prompt open the scene's echo is drawn there, and while a prompt is open
the place takes the input row above it too and, above that, the rows of
the prompt's candidate list (`tallest·text + text + message`): the list's
view on top, then the minibuffer's view, which fills the input row and
the bottom row, and the prompt replaces the message in the bottom row.
The list's part grows and never shrinks while the prompt is open:
`Prompt.tallest` is the most rows any sheet has shown since it opened,
capped at the display's rows, after vertico's default `vertico-resize`
(grow-only). So typing that cuts the matches leaves the strip as tall as
it has been, with blank rows under the list. The windows above give the
height up while the prompt is open and get it back when it closes, at the
closing step's own scene. A frame too short for the strip cuts the list
before the input. Opening a prompt clears the echo, as Vim does, so once
the prompt closes the row is empty until a command says something.

Status: decided 2026-11-14 and built, by the command loop's phase 10
(`lean/Editor/Minibuffer.lean` and `lean/Editor/Minibuffer/Compiled.lean`
for the mode and its commands, which the features-as-packages roadmap's
phase 4 moved into the default package `minibuffer`, now
`packages/minibuffer/Minibuffer.lean` and
`packages/minibuffer/Minibuffer/Compiled.lean`; `lean/Editor/InputScheme.lean`,
`lean/Editor/InputScheme/Contract.lean` and `lean/Editor/Loop.lean` for
the notice; `packages/evil/Evil/Vim.lean` and
`packages/evil/Evil/Vim/Default.lean` for the Vim state; the module
docs have the detail). How a command waits for a prompt's answer, and what
accept and cancel do, is in [concurrency.md](concurrency.md), "Prompts".

While a prompt is open the minibuffer is a buffer shown in a window of its
own, and that window has the focus.

- **There is no second path for keys.** The loop steps every key for the
  focused view, and while a prompt is open that is the minibuffer's view.
  The active keymaps of that view are its prompt category's, when the
  prompt has one, then its buffer's modes' and then the global keymap
  ("Active keymaps").
- **"Its own keymap" is a compiled major mode**, `minibuffer`
  (`Minibuffer.mode`), which fills four roles: `activate` with the command
  `minibuffer-accept`, `quit` with `minibuffer-cancel`, and `next-item`
  and `previous-item` with the two commands that move through a prompt's
  candidates ("A prompt's sources", below). So any scheme
  has an accept key and a cancel key from its role table, with no binding
  written for the scheme, which is what roles are for. Under the test
  scheme they are the keys of those two roles. With no prompt open each
  command says so in the echo area and does nothing else.
- **The buffer is made with the mode**: opening the prompt sets the name
  (`Prompt.mode`, `lean/Editor/State.lean`). No on-enter action runs, and
  the mode has none. A host that was not handed the mode has a minibuffer
  whose mode contributes nothing; the executable is handed the commands
  and the mode as the `minibuffer` package, the default package of that
  name (`packages/minibuffer/Minibuffer/Compiled.lean`), registered for
  the owner `minibuffer`, so they hold when config fails to load and a
  reload does not replace them. An editor built from a set without it
  opens a prompt that nothing answers: `<Enter>` there says
  `minibuffer-accept: no such command` ([packages.md](packages.md),
  "Dropping `minibuffer` leaves prompts that nothing answers"). The
  core's tests run on the test kit's own minibuffer
  (`lean/Editor/Test/Minibuffer.lean`), under the same names.
- **A prompt does not capture the keyboard.** A command may focus another
  window while the prompt is open; keys then go there, and the prompt
  waits. A binding of the global keymap holds in the minibuffer's view as
  in any view.
- **A prompt category may have keys of its own**: a binding given the
  category (`bindKey … (category := some "<category>")`,
  `KeyBinding.category`) holds in the minibuffer of a prompt of that
  category alone, ahead of every other keymap there ("Active keymaps").
  Compiled code binds one: `C-x C-d` runs `find-file-in-another-workspace`
  in the category `workspace-file`, the escape from the workspace finder
  to the project's workspaces with the text typed so far
  ([projects.md](projects.md), "Stepping out of the finder"), described
  `Find in another workspace`.
  - **Prior art.** Doom Emacs's vertico module binds `consult-dir` to
    `C-x C-d` in `vertico-map`, the minibuffer's keymap while a vertico
    prompt is open: from inside a file prompt, pick another directory,
    projects among its sources, and go on finding there.
  - **Not consult's narrowing keys.** Consult narrows with `<` and a
    letter (`consult-narrow-key`); those keys print, so they are text in
    the Vim scheme's `minibuffer` state.
  - **Free under the Vim scheme.** Neither `C-x` nor `C-d` is in
    `minibufferCommands` or in any compiled or default config binding.
    Vim's own command line gives `C-x` no meaning, and `C-d` (which lists
    matches there, not built here) takes nothing as the second stroke.
    Bound in the category alone, `C-x` stays unbound in every other prompt
    and buffer.

**A scheme is told when the minibuffer's view opens, and every scheme
takes text there.**

- **A second notice**, beside `closeView`: `openMinibuffer`, the scheme's
  state with what the scheme keeps for a view that is the minibuffer's. It
  defaults to changing nothing.
- **The loop tells it** after a command that ran to its end left a prompt
  open that was not open before it, for both states of the scheme it keeps
  (the one after the last key and the one at rest), after it has told them
  of the views the command closed. A command that did not run to its end
  opened nothing, and the scheme is told nothing.
- **What the scheme kept is forgotten by the notice that exists**: closing
  the prompt closes the view, and the loop tells `closeView`.
- **The scheme contract has a property for it**, `minibufferTakesText`:
  after the scheme is told a view is the minibuffer's, a key that prints
  and that nothing binds, typed for that view, yields an invocation and
  leaves nothing pending. The contract's subject supplies that key
  (`Subject.printable`). The contract says nothing of which invocation:
  the name of a self-insert is the scheme's own. The test scheme keeps it
  with no notice of its own, since it yields a self-insert in every view.
- **A notice for the minibuffer alone**, and not a general one with a kind
  of view: there is one kind of view a scheme must treat apart today. A
  terminal view can widen it when it exists.
- **The edit begun is not reset by the notice.** A prompt opened by a
  key's command opens with nothing pending. One opened from the background
  while a sequence is pending finds the scheme mid-sequence, and the next
  key goes on with it, as a key for another view does today.

**Under the Vim scheme the minibuffer's view is in a Vim state of its
own.**

- **The registry names the state** (`Vim.States.minibuffer`, a name or
  none). Told that a view is the minibuffer's, the Vim scheme enters that
  state for the view, as an edit that names a state enters it, so a name
  the registry does not have is the initial state. With none the view
  stays in the initial state. Nothing matches on a state's name.
- **The default registry has a fifth state, `minibuffer`**: typing is
  text (so a digit is text too), the cursor is a bar, and its one keymap
  (`Vim.Default.minibufferCommands`) binds `RET` to `minibuffer-accept`
  and `<Escape>` to `minibuffer-cancel`, four keys to the commands
  that move through a prompt's candidates, and the editing keys: `<Backspace>`
  to `minibuffer-delete-backward`, `<ArrowLeft>` and `<ArrowRight>` to the
  motions `left` and `right` (Vim's `c_<Left>` and `c_<Right>`), which stop
  at the input's start and its end, and `C-u` to
  `minibuffer-delete-to-start` (Vim's `c_CTRL-U`), which deletes from the
  bar to the input's start, keeps what is after it, and never cancels the
  prompt. This is Vim's own command-line mode. The one editing key of
  Vim's command line not built is `C-w`.
- **Why a state of its own and not `insert`.** In `insert`, `<Escape>`
  enters normal state and `RET` is bound to nothing, so answering would
  take `<Escape>` and then a key of normal state.
- **Why the accept and cancel keys are in the state's table.** The view's
  state inserts text, so the mode's role keys do not hold there ("Which
  keymaps a key is looked up in"), and the Vim key for `quit` is `q`,
  which must be text. A binding meant for one state belongs in that
  state's keymaps. The mode still fills the roles, for any scheme whose
  role keys hold where it types.
- **How the per-view state is made and forgotten.** It is an entry of
  `current`, made by the notice and dropped by `closeView` when the prompt
  closes. The asking view's Vim state is its own entry and does not
  change.
- **The interrupt key is not bound there**, as it is not in Vim's command
  line.

**The minibuffer's typing is insert state's command, with no code of its
own.** The minibuffer's view is in the Vim state `minibuffer`, where
typing is text, so a key that prints yields `self-insert`; the loop runs
it with the focused window as its target, which is the minibuffer's
window. So a key types into a prompt, and `RET` answers with what was
typed. A committed text is inserted there too, since the view takes text.
The minibuffer's buffer is in an insert session for as long as its prompt
is open, so its history has one step for the whole prompt, and is given
up with it.

Pinned by `EvilTest.evilInsertChecks` (a key typed into a prompt, under
the Vim scheme), `ModelTest.promptChecks` (the mode and its commands, on the
models and the test scheme, with the accept key and the cancel key read
from its role table), `dispatchMinibufferNoticeChecks` (the notice in the
loop), `schemeContractChecks` and `vimContractChecks` (the property),
`vimStateChecks` and `vimDefaultChecks` (the Vim state, on the registry
written for the checks and on the defaults), `ConfigTest.promptChecks`
(through the headless host, with the test scheme), and the fixture
`tests/headless/prompt`, which is where a key is typed into the minibuffer
and `<Enter>` and `<Escape>` are pressed, under the Vim scheme the
executable runs.

**A prompt's sources** (candidates built by the command loop's phase 14;
sources by completion's phase 1). A prompt may be asked with candidates,
records the answer may be chosen from, and they come from completion
sources ([concurrency.md](concurrency.md), "Prompts", has when they are
asked and what accepting gives).

- **A source** (`lean/Editor/Completion.lean`) is a name, a category and a
  function from a query to candidates. The query
  (`lean/Editor/Completion/Candidate.lean`) is the text typed so far, the
  view the prompt was asked from, and the place names are read from
  (`Query.place`, `Completion.Place`: the asking view's directory,
  `EditorState.directoryOf`, and the home directory, which a host sets
  when it knows it), filled where `prompt` and `completeAtPoint` make the
  query and carried to a later source's job by its order; a later field
  is added to it, never a new type. A command may give `prompt` the place
  itself, and a context (`Query.context`), plain arguments its sources
  read: `find-file-in-workspace` gives the workspace's root and the
  command that lists its files ([projects.md](projects.md),
  "`find-file-in-workspace`"). A candidate is the text accepting it
  gives, and an optional label, annotation, kind, group and documentation
  (`Candidate.documentation`, markdown or plain text, which a language
  server's items carry; completion-at-cursor's phase 4); it may be
  partial (`Candidate.isPartial`: accepting it goes into it, as a
  directory is gone into, and keeps the prompt open), and hidden until
  the typed text reveals it (`Candidate.hiddenUntil`, below). The function
  is a program over the editor's port: it may read the state and a text,
  and has no `IO`. It reads and does not write, which the sources'
  contract holds every source to (`lean/Editor/Completion/Contract.lean`).
  The interface has a pure model (`Source.fixed`, `Source.ofTexts`) and a
  fake (`lean/Editor/Completion/Fake.lean`).
- **Sources are registered by name**, in the registry config and compiled
  code share, by owner and replaced as a set, as themes are
  (`lean/Editor/Config/Registry.lean`, "Sources"). The latest entry of a
  name is the one found, so config's source of a compiled source's name is
  used in its place until a reload drops it. Config registers one with
  `defineSource` (`lean/Editor/Setup.lean`); a `setup` that defines a name
  twice is refused with `the completion source <name> is registered twice`
  (`Registrations.sourceTwice`), as a second registration of any name is.
- **A prompt is asked with a list of sources**, each given as a value
  (`.given source`), by name (`.named name`) or as a category
  (`.category category defaults`, below):
  `prompt label continuation initial (sources := …)`. A source given is
  run by `prompt`; a named one is run by the loop that runs the asking
  command, which looks the name up (`ControlRequest.askSource`), since a
  request cannot carry a program over the port it is part of. A name no
  source is registered under refuses the prompt, as a value,
  `noSuchSource`, with no text made.
- **The prompt holds the candidates of every source, in the sources'
  order, each in its source's group**: a candidate with no group of its
  own takes its source's name (`Candidate.inGroup`). Matching is the
  loop's, over the candidates' texts, by the prompt's style ("A prompt's
  matching styles", below). A source that declares it has filtered already
  (`Source.filtered`) has its candidates kept apart and listed after the
  matches, as it gave them, none dropped, the style marking the ranges it
  matches. A source a command filters, a lister's output fed to fzf with
  the typed text as an argument, is one ([concurrency.md](concurrency.md),
  "Prompts": sources a command filters).
- **A prompt may ask for a category.** `.category c defaults`
  (`SourceRef.ofCategory c` for none) is answered by every source
  registered in `c`, compiled and config alike. `prompt` asks the loop for
  the names once (`RegistryRequest.categorySources`, answered from
  `Config.Registry.sourcesIn`): the names whose latest entry is of `c`,
  each once, in the order the name was first registered. Compiled entries
  come before config's, so this is registration order across owners. Each
  default is then asked by name where a source of its name is registered
  in `c`, so config's source of a shipped name replaces it in its place,
  and as itself otherwise; the category's other sources follow the
  defaults, in that order. A category with no source and no defaults asks
  nothing: the prompt opens with no candidates and is not refused. The
  defaults exist for hosts handed no registered sources, the model
  drivers and most config-test hosts among them, which list what a
  shipped prompt lists by running its defaults by value. A default whose
  name is registered only in another category is not replaced: the
  category's listing decides. The request carries names, never a program,
  as `askSource` does.
- **A source that answers now answers inside the asking command**: each
  is asked once, with the initial text, after the refusals that make
  nothing and before the minibuffer's text is made. Its state requests
  are answered from the state the asking command reached, and a refusal
  refuses the asking command, which is rolled back like any. A source is
  never run in the publish: one that depends on the text answers later,
  from a job asked again as the text changes (next bullet), so no refusal
  or interrupt of config's code inside a scene has to mean anything.
- **A source may answer later** (completion's phase 3,
  `lean/Editor/Completion/Later.lean`). `Source.later` names the
  registered job that answers and when it is asked again
  (`Completion.Reask`: `never`, asked once with the initial text and then
  matched as the text changes, or `afterPause ms`, asked again whenever
  the text it was asked with is not the typed text, the previous job
  cancelled and the new one waiting `ms` first, or `whileIncomplete ms`,
  asked again so only while its last answer said it was incomplete
  (`Asking.incomplete`, set by `sourceAnswered` from the job's end), as
  the language server's completion is, and matched as the text changes
  after a complete one). `Source.answeringLater`
  builds one; config registers its job with `sourceJob name answer`
  (`answer` is given the query and a way to deliver a batch) and the
  source with `defineSource`. `prompt` runs none of it: it records the
  source as asking (`Completion.Asking`), refuses the prompt with
  `noSuchJob` when no job is registered under the name, and starts
  nothing. After the publish the loop's reconciler
  (`Loop.completionJobs`) starts the job under
  `completion <view> <source>` with an order (the prompt's view, the
  source's index, the generation of the ask, the query and the pause). The
  job posts each batch to `minibuffer-candidates` (`Completion.answering`):
  batches arrive in order, between events, before the job's end, and a
  cancelled job's are dropped, as any post is. A batch of an older
  generation (a stale job's) is dropped by the state. **A later source's
  candidates are listed after those of sources that answered now**, in the
  references' order among themselves, and **a text-dependent source keeps
  its previous answer listed until its new job's first batch** (or its
  end); a choice survives a batch, kept on its candidate. A reload cancels
  config's source jobs with config's other jobs, and the listing keeps what
  came.
- **A source may be answered on the editor thread** (completion-at-cursor's
  phase 4, `Completion.handing`): its job, registered with `workJob`, only
  waits the order's pause and finishes with a command that hands the order
  on, so the ask is ordered with the editor thread's own work, as a
  language server's completion must follow every change of the document
  sent before it. Whatever answers the order later answers the source
  through the requests a job's batches and end reach
  (`StateRequest.addCandidates`, then `sourceAnswered` with whether the
  answer is incomplete), and can document a candidate it answered after the
  fact (`documentCandidate`, by the source's index and generation and the
  candidate's position: the answer and each listed entry equal to it gain
  the documentation, the choice kept, a stale generation changing nothing),
  which a language server's resolve does for the chosen candidate
  (`Candidates.chosenOrigin?`; [language-servers.md](language-servers.md),
  "Completions at point, as built").
- **The match off the editor thread.** A prompt with more candidates to
  match than `Loop.inlineMatches` (250, set by the prompt benchmark) is
  matched by a match job of the loop's own, on Lean's task pool, spawned
  under `completion-match <view>` **under the owner of the style it runs**
  (`Completion.Matching.ownerFor`): so an install cancels a match of
  config's style with config's other jobs, and the first scene after the
  install, which reconciles too (`Headless.Running.publish`), spawns a new
  one with the new style, since a match stamped with an older config
  generation is no longer in flight. At most one match is in flight; its
  delivery lists for the text it was spawned with, and the delivery's
  scene spawns the next for the latest text. A match whose listing came
  back current while it ran, as when a key is typed and undone, is no
  longer in flight: its job is cancelled, so it never replaces that
  listing or the choice in it. A key never waits on it, and the listing
  arrives a moment after the key (concurrency.md, "Prompts").
- **Closing cancels.** Accepting or cancelling a prompt cancels its
  sources' jobs and its match, by the keys the loop recorded for it
  (`EditorState.completionKeys`), at the publish of the closing step.
- **The shipped prompts ask by category**, with their own sources as the
  defaults. `ex` asks for `ex-line` with `Ex.historySource` (`ex-history`)
  and `Ex.namesSource` (`ex-names`), in that order, so it lists the `:!`
  history and then the bound names as before; `switch-buffer` for
  `buffer` with `Buffers.source` (`buffers`); `tab-switch` for `tab` with
  `TabCommands.source` (`tabs`); `load-theme` for `theme` with
  `Themes.source` (`themes`); `execute-command` for `command` with
  `ExecuteCommand.source` (`commands`); `search-bindings` for `binding`
  with `BindingSearch.source` (`bindings`). Each is registered compiled under its name
  in its category, in that order, so on the executable's hosts the
  defaults' places are registration order. So config adds candidates to a
  shipped prompt by registering a source in its category, after the
  shipped ones, and replaces a shipped source by registering one under
  its name; a host that registered nothing lists what it listed before.
  The compile prompts ask with model sources of the lists they made
  (`compile-history`, `compile-commands`), by value and not registered:
  what they list is the asking command's scope.
- **A display draws them** (completion's phase 4,
  `lean/Editor/Completion/Display.lean`, and the displays that ship in the
  default package `completion`, `packages/completion/Completion/Displays.lean`,
  since the features-as-packages roadmap's phase 4).
  - **The interface.** A display is a name and a pure function from what
    it is shown (`Showing`: the whole listing, each candidate with its
    matched ranges, the choice, where its window started in the last
    scene, whether the listing holds two groups, and the category) to a
    sheet (`Sheet`): its rows, top to bottom, each a text with spans of it
    in faces, and where its window starts now. It reads no state and asks
    no port, so it cannot be refused or interrupted, and the loop runs
    config's display inside the publish, as it runs config's mode-line
    segments. Neither the prompt nor the minibuffer appears in it, so a
    session at point can hand its own candidates to it. Its model is
    `Display.plain` (each candidate's text a row, `"> "` before the chosen
    one), and its contract (`DisplayContract`) holds every display to
    decorations inside their row on character boundaries, no line feed in
    a row, no rows for an empty listing and a window inside the listing.
  - **The core's own display**, `plain` (`Display.unregistered`), the
    model, owned by `compiled` and registered by no package: what a set
    that registers no display draws with ([packages.md](packages.md),
    "What moving the completion, at-point and minibuffer features added to
    the core's API").
  - **The minibuffer display**, `minibuffer`, the default, as the display
    the `completion` package registers first. At most `rows`
    rows (10, `Completion.Displays.rows`, as vertico's `vertico-count` and
    ivy's `ivy-height`), the best match at the top, one candidate a row in
    the listing's order: the candidates the typed text matches, in the
    order of the prompt's style, then those a filtered source passed, in
    its order, highlighted where the style matches them.
    Under the fuzzy style, the default, a candidate that is the typed text
    is first. A row is the candidate's label, or its text, the whole row
    in `minibuffer.candidate`, or in `minibuffer.chosen` for the chosen
    one ([text-and-display.md](text-and-display.md), "Views as built");
    over it, when it has no label, each matched range in
    `minibuffer.match`. An annotation is drawn in a column: the row's text,
    spaces up to the longest shown text plus 2, counted in characters, and
    the annotation in `minibuffer.annotation`; a row with none has no
    trailing spaces. Counted in characters is exact under the shipped
    monospace default face; align-to stops in pixels are not built
    ([text-and-display.md](text-and-display.md), "Text is the only layout
    engine"). While the listing holds two groups and the display has two
    rows or more, a header row, the group's name in `minibuffer.group`,
    comes before the first candidate shown and before each whose group
    differs from the one above it; headers count toward the rows and a
    header is never the last. The listing keeps the style's order and is
    never regrouped, so a group that comes back gets its header again.
  - **The corfu display**, `corfu`, the `completion` package's display of
    a session at point (completion-at-cursor's phase 2), as Emacs's corfu
    lists. A row is the candidate's kind and a space, when it has one, in
    its family's face (`corfu.kind.function`, `.variable`, `.type`,
    `.module`, `.keyword`, `.text`, or `corfu.kind` for a word of no
    family; `Completion.Displays.kindFaces`, over the LSP kinds' names and
    the files source's words); then its label or text, the matched ranges
    in `corfu.match`; then, with an annotation, two spaces and the
    annotation in `corfu.annotation`. The whole row is in
    `corfu.candidate`, or `corfu.chosen`. The annotations line up in a
    proportional font: a row says where its annotation starts
    (`Completion.Row.alignAt`), and the list's view puts every one at one
    align-to stop past the widest text before one, measured in its faces
    (`Loop.sheetStops`, `Completion.Sheet.alignStops`); the display itself
    reads no width. Its faces set colours alone, so a row measured in them
    is as wide as the float's width measures it. It keeps the minibuffer
    display's window round the choice and draws no group headers. Config
    may choose it for prompts too (`useDisplayFor`).
  - **The window round the choice.** The listing stays the whole listing,
    so the choice moves over all of it. The window starts where it last
    did, at the chosen candidate when that is above it, and later, one at a
    time, headers counted, while the chosen candidate is past the rows
    laid out from it; with nothing chosen it is kept. So moving the choice
    past the last row shown scrolls the list by one. Each publish builds
    text for at most the rows: the listing is handed over and never
    copied.
  - **Config chooses by category, and sets the rows.** Displays are
    registered by name as styles are (`defineDisplay`, `useDisplay`,
    `useDisplayFor`, `lean/Editor/Setup.lean`), resolved by the same rule
    (`Config.Registry.displayEntry`): the category's choice, else the
    default's, else the latest display of the name of the display
    registered first (`minibuffer` in the default set), else the core's
    own. So `defineDisplay (Completion.Displays.minibuffer (rows
    := 15))` replaces the shipped display under its own name and sets the
    rows. A session at point whose category config chose none for is
    shown with the at-point display (`Completion.Displaying.atPointFor`,
    `Config.Registry.atPointDisplayEntry`): config's `useDisplayAtPoint`,
    else a package's `useDisplayAtPoint`, a default as a package's
    `useStyleFor` is (the `completion` package's `corfu` in the default
    set), else the default display; a prompt's display is untouched by it.
    A chosen name nobody registered is reported, and a `setup` that
    defines a display twice or chooses one twice is refused.
  - **The list is a view of its own, not text in the minibuffer's
    buffer.** The whole text of the minibuffer's buffer is the input:
    every minibuffer command, undo, the Vim motions and the answer read
    it, and the text store has no read-only range to keep rows in. So the
    sheet is drawn in a text view over generated text, as the tab bar is
    (`EditorState.candidateList`, `Loop.candidateListView`), at the top of
    the minibuffer's place, directly above the minibuffer's view, with no
    selection, no status field and its anchor at 0. The minibuffer's
    status line is the prompt's label alone. A session at point's sheet
    is drawn in the same view, in a float at its region's start unless
    config chooses the minibuffer's place for it ("Completion at
    point").
  - **Reload.** A display runs only inside the publish, on the editor
    thread, and is looked up from the registry for every step and every
    publish (`Loop.Keys.displaying`), so the scene an install publishes
    already draws with the new config's display. The state keeps only
    what a display answered (`Prompt.sheet`) and where its window started
    (`Candidates.first`), so no code of the old config runs after the
    install, and a display needs no owner stamp.
- **A source asked again by the part of the text before a separator**
  (`Reask.beforeLast`, completion's phase 6), as the file source is by
  the directory part, is asked again at once when that part changes, and
  its answer for another part is not listed (`Reask.answers`, against
  `Asking.answeredFor`, the text its listed answer was asked for, which a
  generation's first batch or its end records). So the scene of the key
  that types a `/` lists nothing of the old directory, and a quick `TAB`
  cannot insert a stale entry. A source that waits for a pause keeps its
  previous answer listed until the next, as phase 3 decided.
- **A source hides candidates as data** (`Candidate.hiddenUntil`): one with
  `some p` is listed only while the typed text after its source's
  separator (`Reask.after`, the whole text for a source with none) starts
  with `p`. The listing's projection (`Candidates.answering`,
  `lean/Editor/State.lean`) leaves the others out wherever a listing is
  made, so a style is handed only what is shown and its contract is
  unchanged; the size that chooses between listing inline and a match job
  counts them as shown, per source, so a key costs the editor thread
  nothing per candidate. The file source hides a dotfile until a `.` is
  typed, from the one read.
- **A source's job that throws says why** (`StateRequest.sourceFailed`):
  it finishes with the command that marks the source done and says
  `<source>: <message>` in the echo area; a stale job's failure is silent.
- **`minibuffer-insert` puts a candidate in the input**, as vertico's
  `TAB` does: the chosen one, or the first listed when nothing is chosen,
  replaces the whole input, the bar at its end, and the prompt stays open
  (`insertCandidate`, `Candidates.toInsert`). A listing for another text
  inserts nothing. It works in every prompt, so any candidate can be
  edited before it is accepted, and a directory gone into.
- **`RET` on a chosen partial candidate goes into it**
  (`Candidates.entered?`, `acceptPrompt`), as Doom's
  `vertico-directory-enter` does; any other answer closes the prompt as
  before. With nothing chosen `RET` answers the typed text.
- **Two commands move a choice through the list**, `minibuffer-next` and
  `minibuffer-previous` (`packages/minibuffer/Minibuffer.lean`).
  - From nothing chosen, next chooses the first and previous the last;
    next from the last and previous from the first choose nothing. So the
    typed text is one stop of the round, as in Vim's wild menu.
  - The minibuffer's text is not changed by a choice. Accepting takes the
    chosen candidate, and the typed text when nothing is chosen; a
    command that takes a typed text as its best match resolves it as the
    prompt listed it ("A prompt's matching styles", below).
  - A change of the text forgets the choice: the next scene lists again.
  - With nothing listed each changes nothing, and with no prompt open
    each says so, as accept and cancel do.
- **The mode fills the roles `next-item` and `previous-item` with them**,
  so any scheme whose role keys hold in the minibuffer has the two keys
  from its role table, as it has the accept key and the cancel key. Under
  the test scheme they are the keys of those roles.
- **Under the Vim scheme the keys are in the minibuffer state's table**,
  for the reason the accept and cancel keys are: the state inserts text,
  and the Vim keys of the two roles are `j` and `k`, which must be text.
  `Vim.Default.minibufferCommands` binds Doom's vertico keys: `C-n` to
  `minibuffer-next`, `C-p` to `minibuffer-previous`, and `TAB` to
  `minibuffer-insert`. `S-TAB` is not bound there.
- **The tab commands ask through it too** (window management's phase 5,
  "Tab commands as built"): `tab-switch` asks labelled `Tab: ` with a
  candidate `"{n} {label}"` for every tab, in order, so `C-w w`, a number
  and `<Enter>` select that tab; `tab-rename` asks labelled `Rename tab: `
  with the tab's name as the initial text, and no candidates.
- **Set aside.** File paths for `open-file` are built (completion's phase
  6, "`open-file` completes file names", below), and so is putting the
  chosen candidate's text into the minibuffer (`minibuffer-insert`).
  Completion at point is built ("Completion at point", below). Deferred
  by phase 6 to rdm tasks: `DEL` after a `/` deleting the whole component
  (`minibuffer-path-keys`), tidying or dimming the input as a restart is
  typed (`minibuffer-path-tidy`), and opening a buffer for a path that
  does not exist (`open-file-new-file`). Of phase 4's display:
  - **Align-to stops in pixels.** Annotations are aligned in characters,
    exact under the monospace default face; a proportional default face
    would misalign them. Align-to stops are built in layout now
    (`docs/design/text-and-display.md`, "Display layers"); moving the
    annotation column onto them is rdm task
    `move-tabs-and-annotations-to-align-stops`.
  - **A view that does not wrap.** A candidate row wider than the strip
    wraps and pushes the last rows below the strip's edge; the fix is a
    view field the scene and layout would carry, which is Rust work.
  - **The chosen face across the whole row.** A decoration covers the
    row's bytes, not the space to its right.
  - **Drawing a candidate's kind**, and **clicking a row**.
  - **A display in a float** (rdm task `completion-float-displays`): the
    interface has no placement.

Pinned by `ModelTest.candidateChecks` (the listing, the scene's candidate
list and the two commands, on the models and the test scheme, with the keys read
from its role table; and the sources: two sources' candidates in their
groups, a named source as a given one, `noSuchSource`, a refused source and
the query a source is asked), `apiStateChecks` (a source run once, refused,
and not run while a prompt is open), `dispatchStateChecks` (a named source
run inside the asking command), `setupChecks` and `registryChecks`
(registration, `sourceTwice`, latest wins), `sourceContractChecks` (the
contract, on the model, the fake and each shipped source),
`vimDefaultChecks` (the four keys of the Vim state),
`ConfigTest.promptChecks` (a source config registers, asked by name,
through the headless host and the real elaborator; and, criterion 5 of
completion's phase 2, a source config registers in `buffer` added to
`switch-buffer` after the shipped one's names, and one under `buffers`
replacing it), `apiStateChecks` again (criterion 6: a category with no
source lists nothing and is not refused), `candidateChecks` again (a
category's defaults, its other sources after them, and a default
replaced by name; a filtered source's candidates after the matches,
marked by the style where it matches them, and a prompt of filtered
sources alone, which asks the style only for those ranges),
`registryChecks` (`sourcesIn`), each default package's own
`<P>Test.<p>PackageChecks` (the sources it registers, each in its
category), and the fixture
`tests/headless/candidates`, whose config registers its source with
`defineSource` and asks for it by name, and which is where `<Tab>` and
`<Enter>` are pressed under the Vim scheme the executable runs, with the
library's matcher. Sources that answer later and the match off the
editor thread (phase 3) are pinned by `ModelTest.laterChecks` (an order
and a batch as arguments, a source's job on the job model,
`minibuffer-candidates`), `completionJobChecks` (the reconciler: a
source asked once, asked again after its pause, closing cancels, a match
spawned under its style's owner, one in flight, one for a batch with the
text unchanged, none for a failed text, one again after an install), `laterLoopChecks` (the phase's four
criteria through the loop on the models, a batch over the limit with the
text unchanged and one that lands while a match runs, a key undone while
its match runs, a match that fails),
`stateRequestChecks` (batches, a source's end, a match's listing and its
failure), `apiStateChecks` and `dispatchStateChecks` (a later source
recorded, never run, `noSuchJob`), `setupChecks` (`sourceJob`),
`registryChecks` (`ownerFor`, and the style and owner read from one
entry), and `ConfigTest.promptChecks` (batches over
the recorder, a config source asked again after its pause, keys over
100,000 candidates handled while the match is held, and a reload that
ends a match of config's style). The displays (phase 4) are pinned by
`ModelTest.displayContractChecks` (the contract, on the model and the
minibuffer display at 0, 1, 3 and 10 rows, and seen to bite),
`completionDisplayChecks` (the minibuffer display's rule, pure),
`displayStateChecks` (the sheet on the prompt, the window round the
choice, the place that grows and never shrinks, the strip's cut),
`candidateChecks` (the list's view through the loop, the window and the
grow-only strip), `tabBarChecks` (the tab bar's strip above the list's),
`faceVocabularyChecks` (the five faces of the list), `setupChecks`,
`registryChecks` and `reloadChecks` (`defineDisplay`, `displayTwice`,
`displayChosenTwice`, the resolution, `unknownDisplays`),
`ConfigTest.promptChecks` (the phase's five criteria through the headless
host and the real elaborator), `CompletionTest.completionPackageChecks`
(the shipped display) and the fixtures `tests/headless/candidates`, `ex`, `mode-line`,
`monocle` and `padding`.

**A prompt's matching styles** (completion's phase 2). Which of a
prompt's candidates the typed text matches, and in what order, is a
style's, chosen by the prompt's category, as Emacs's completion styles
and orderless choose it.

- **The interface** (`lean/Editor/Completion/Style.lean`): a name, and a
  function from the typed text and the candidates' texts to hits
  (`Completion.Hit`): the indices of the candidates that match, in order,
  each with the ranges of its text that matched, as UTF-8 byte offsets
  (`Completion.Span`). It is a program over the fuzzy port alone
  (`lean/Editor/Fuzzy.lean`), not the editor's: it may ask the matcher and
  nothing else, so it cannot read the state, be refused or be interrupted.
  That is why the loop may run config's style inside the publish, as it
  runs config's mode-line segments, without the questions of refusal and
  interruption that keep sources out of it; and why it can run on a pool
  thread against the real matcher, which it does for a long list (phase 3,
  below).
- **A model and a contract.** `Style.keeping name keep` matches the
  candidates `keep` holds of, in their order, with no ranges, and asks the
  matcher nothing. The contract (`lean/Editor/Completion/StyleContract.lean`)
  holds every style to three properties over a table of texts and
  candidates: each index is a candidate's and none is answered twice; each
  range is not empty, lies within its candidate's text on character
  boundaries, and a candidate's ranges are ascending and apart; and the
  empty text lists every candidate. `model-test` runs it against the
  shipped styles and the model, `contract-test` against the fuzzy style
  over the real binding.
- **The core's own style**, `ranked` (`Style.unregistered`), answers what
  `Fuzzy.rank` answers, in its order, with no ranges. It is owned by
  `compiled` and registered by no package: what a set that registers no
  style matches with. The styles below ship in the default package
  `completion` (`packages/completion/Completion/Styles.lean`, since the
  features-as-packages roadmap's phase 4), the first to register a style,
  so `fuzzy` is the default.
- **The fuzzy style** (`Completion.Styles.fuzzy`, the default) answers
  what `Fuzzy.rank` answers, in its order: **the order rule is the fuzzy
  style's now**, a candidate that is the typed text first, then the
  matcher's scores. The rule stays implemented where it was, in the Rust
  ranking and `FuzzyModel.rank`. Its ranges are computed in Lean
  (`Styles.inOrderSpans`): the leftmost in-order occurrence of the text's
  scalar values, the port's own rule, adjacent positions merged into one
  span. The matching library's own alignment is not asked: it may pick
  other positions for a repeated character, and asking it would need a new
  request of the port, its contract, a new result shape across the FFI
  and a decoder. Revisit it when a mismatch a user sees is measured, now
  that phase 4 draws the ranges. **Off the editor thread** (phase 3's decision):
  a list longer than `Loop.inlineMatches` is matched by running the
  prompt's style in a match job on Lean's task pool, its fuzzy requests
  answered by the same stateless call as a request of the job port
  (`JobRequest.fuzzy`). nucleo's own worker was rejected: it could make
  only the fuzzy style asynchronous, while orderless and config's styles
  are Lean programs that would stay on the editor thread; it parses its
  pattern with its own syntax and orders without the port's "the pattern
  itself first" rule; and it would keep a second copy of the candidates
  in Rust behind a polled snapshot, on a rayon pool beside Lean's
  (`rust-library.md`, "Fuzzy matching, as built", has the whole case and
  when to revisit it).
- **The orderless style** (`Completion.Styles.orderless`) splits the text
  at spaces into components, the empty ones dropped. A candidate matches
  when every component occurs in it as a substring, case kept, in any
  order, and no other does; a text with no component matches every
  candidate. The order is the candidates' own. The ranges are each
  component's first occurrence, sorted, overlapping or touching ones
  merged. It asks the matcher nothing.
- **The path style** (`Completion.Styles.path`, completion's phase 6)
  matches a path by its last component with the fuzzy style: the typed
  text's last component (after its last `/`) against each candidate's
  (`Styles.lastComponent`, a trailing `/` not counted, so `notes/` is
  `notes`), each span shifted back onto the candidate's text. The
  directory part is never matched, and a text ending in `/` lists every
  candidate in order. The minibuffer display draws the ranges that fall
  within a label that ends the candidate's text, shifted onto it, so a
  path's last component is drawn with its match.
- **A prompt's category is its first reference's**: the category a
  `.category` reference names, or its first source's, as an Emacs
  completion table has one. A prompt with no source has none. The state
  holds it (`Candidates.category`), and the loop asks the style chosen for
  it (`Loop.Keys.matching`, `Completion.Matching.styleFor`), the default
  for a category with none and for a prompt with no category.
- **Filtered sources pass through.** A source that declares it has
  filtered already (`Source.filtered`) has its candidates held apart
  (`Candidates.passed`) and listed after the style's matches, in the order
  it gave, whatever is typed. It answered for the text it was asked with
  and the matches are for the text typed now, so the matches come first;
  a source that answers now keeps the list it first answered, and one that
  depends on the text answers later and is asked again as it changes.
  None is dropped, but the style still marks them: it is asked for the
  passed candidates too, and each is listed with the ranges of its hit
  where it matches and none where it does not, the hits' order ignored
  (`Candidates.listing`), so a filtered source's candidates are
  highlighted as other prompts' are (project navigation's phase 1). For
  the empty text no style is asked for them. They count toward the size
  that sends a long list to a match job (`Candidates.listingSize`).
- **Config chooses** (`lean/Editor/Setup.lean`): `defineStyle style`
  registers one, `useStyleFor category name` chooses a category's, and
  `useStyle name` the default. The `completion` package registers `fuzzy`,
  `orderless` and `path` (`lean/Editor/Completion/Compiled.lean`).
  A package may give a category a default of its own, with `useStyleFor`
  (`Config.Registry.styleDefaults`,
  set when the host starts and never by an install), as Emacs's
  `completion-category-defaults`: the file prompt's category `file` gets
  `path` from the `files` package. It sits between config's two choices:
  `useStyleFor "file" "fuzzy"` overrides it, and `useStyle "orderless"`
  does not reach it. `find-file-in-workspace`'s category,
  `workspace-file` ([projects.md](projects.md)), has no compiled default
  of either kind: config picks its display with `useDisplayFor
  "workspace-file" …` and its style with `useStyleFor "workspace-file" …`,
  as for any category, and since its source is filtered (fzf has already
  chosen and ordered the candidates) the style only marks the ranges it
  matches. `find-file-in-project`'s category, `project-workspace`, has none
  either; its source is not filtered, so the style chosen for it matches
  the labels as the text changes, and resolves a typed answer on accept.
  Styles are held by owner and replaced as a set, latest entry of a name
  wins; the choices are config's alone, set at each install
  (`Config.Registry.styleChoices`). `Registry.styleEntry` resolves them
  to one style entry per category: the entry of the style chosen for it
  when one is registered under that name, else the compiled default's for
  it, else the chosen default's, else
  the style registered under `fuzzy`, so config's style of that name
  replaces the shipped one as the default too (the compiled one only where
  no style of the name is registered). `Registry.matching` reads both the
  style and its owner from that one entry, so a match job is always
  spawned under the owner of the style it runs. A chosen name no style is
  registered under is reported at install (`Report.unknownStyles`), said
  in the echo area after the segments' sentences
  (`no completion style is registered under <name>`) and on a `style:`
  report line. A `setup` that defines a style name twice is refused
  (`styleTwice`), and so is one that chooses one category's style, or the
  default, twice (`styleChosenTwice`).
- **Looked up for each step, never kept.** The host hands the registry's
  matching with each step's keys (`Headless.keys`), and the loop asks it
  before each scene, so a reload changes the style from the next listing;
  the state holds only the category string, and a listing already made
  stays until the text changes. Above the inline limit the style runs on a
  pool thread, config's included: as in the publish it cannot read the
  state, be refused or be interrupted, and it cannot outlive its config,
  because the match job is config's when the style is and an install
  cancels it.
- **Ranges are drawn in `minibuffer.match`.** Each listed candidate holds
  its ranges (`Completion.Listed`), and the minibuffer display draws them
  over the candidate's row ("A prompt's sources").
- **A typed answer is resolved as it was listed.** Accepting with nothing
  chosen answers the typed text (`Candidates.answer`), and `switch-buffer`
  and `tab-switch` take a text that is no candidate, label or number as
  their best match. They match it with `matchByCategory`
  (`lean/Editor/Api.lean`): one control request,
  `ControlRequest.matchCandidates`, with the category, the text and the
  candidates in the prompt's order, which the loop answers by running the
  style it chooses for that category (`Loop.Registered.matching`, filled
  from `Loop.Keys.matching`). So they take what the prompt lists first
  for the text, under any style, and `b <pattern>` on the ex line does
  the same. The request carries the category and the reply the hits,
  plain data; the decision is the style's, which the listing made too.
  - **Why not accept the first listed candidate instead.** The answer is
    the typed text for every prompt, and the ex line, `open-file` and the
    compile prompts take free text that a candidate must not replace.
    Only the command knows its answer must name a candidate, and its own
    rules come first (`tab-switch` takes a label or a number before a
    match), so the command resolves, with the listing's style.
  - **Under the fuzzy style** the hits are what `Fuzzy.rank` answered
    before, with the one request. `switch-buffer` now matches over the
    prompt's order, the window's own buffer last, so where the window's
    buffer ties another for the best score the other is taken, as the
    prompt lists it first.
  - A candidate a config source adds to `switch-buffer` is no buffer's
    name, so the first listed buffer is taken, passing it over. The
    pure handler (`EditorState.handle`) answers no hit: it knows no
    style.

Pinned by `ModelTest.styleChecks` (the fuzzy style's order and spans, the
orderless style's rule as a property over every short text and candidate
of a small alphabet, the model, and the choice by category),
`styleContractChecks` (the contract on the shipped styles and the model,
seen to bite), `stateChecks` (hits with their ranges, then the passed
candidates), `candidateChecks` (passed candidates in their order, none
dropped, each with the style's ranges where it matches; criterion 3 on the model: orderless for
one category and the fuzzy style for the rest, through the loop; and the
existing listing checks, criterion 1), `setupChecks`, `registryChecks`
and `reloadChecks` (registration, the choice, the report),
`ConfigTest.promptChecks` (criterion 3 through the headless host and the
real elaborator, a style config defines, and a typed text of two
components accepted in `switch-buffer` under orderless showing the first
listed buffer), `tabCommandChecks` (the same of `tab-switch`, on the
model), `dispatchStateChecks` and `stateRequestChecks`
(`matchCandidates`), `CompletionTest.completionPackageChecks`
(the shipped styles) and `ContractTest.styleFailures` (the contract on the
real matcher). The fixtures `tests/headless/candidates`, `ex` and `tabs`
are unchanged: criterion 1 on the executable, under the Vim scheme with
the library's matcher.

Completion's phase 6 (file names in the minibuffer) is pinned by
`ModelTest.typedPathChecks` (a typed path: split, restart, normalize,
tidy, expand, abbreviate), `pathsChecks` (the file source's job on the job
model: its order, batches, hidden names and refusals),
`fileNameChecks` (the file prompt through the loop's driver over the
file model: criteria 1 to 4 on the models, the dotfiles from one read,
`RET` into a directory, relative and `~` names, an unreadable directory,
and the listing off the editor thread), `directoryChecks` (a source asked
again by its directory part, stale and hidden candidates left out of the
listing, a job's failure said), `insertCandidateChecks` (`TAB` and `RET`
under the Vim scheme), `styleChecks` and `styleContractChecks` (the path
style), `completionDisplayChecks` (ranges on a label that ends the text),
`registryChecks` (a category's compiled default), `fileModelChecks` and
the job contract's listing property (`File.list` on the model, the fake and
real files), `FilesTest.Linked.filePromptChecks` (criteria 1, 2, 4, 5 and 6 over
the recorder under the Vim scheme), `FilesTest.filesPackageChecks` and
`CompletionTest.completionPackageChecks` (the shipped file source and its
job, and the shipped style).

### Completion at point

Status: built, by completion's phase 5 (`lean/Editor/Completion/AtPoint.lean`,
`lean/Editor/Completion/Words.lean`, `lean/Editor/AtPoint.lean`,
`lean/Editor/Api.lean` "Completion at point", `lean/Editor/Loop.lean`
"Completion at point"). The features-as-packages roadmap's phase 4 moved
the commands and `words` into the default package `at-point`
(`packages/at-point/AtPoint.lean`, `packages/at-point/AtPoint/Words.lean`,
`packages/at-point/AtPoint/Compiled.lean`, with its names in
`packages/at-point-api/AtPointApi.lean`); the interface, the session and
the loop's part stay in the core, which runs the package's commands by
names it declares (`Completion.AtPoint.triggeredCommand`,
`.pausedCommand`). Typing in a buffer is completed by the prompt's
own sources, styles and displays, asked from a position, as Emacs's
`completion-at-point` asks `completion-at-point-functions`; the keys follow
Doom Emacs's corfu module (owner decisions, 2026-11-17).

- **An at-point source** (`Completion.AtPoint`) is asked with the view, the
  cursor's byte offset and why it is asked (`Spot`, `Occasion`: a key, a
  trigger character, a pause), and answers nothing, or the region to
  replace, which holds the offset, and the sources to complete it from,
  named (`Region`, `Named`): it runs inside the asking command through a
  dispatcher request (`ControlRequest.askAtPoint`), and a reply cannot hold a
  program. It may declare trigger characters and a pause after which it
  asks by itself. Its model is `AtPoint.fixed`, its fake
  `Fake.AtPoint.refusing`, and its contract (`AtPointContract`) holds it to
  a region that holds the offset, on positions, and to reading without
  writing.
- **The chain.** A mode lists its at-point sources (`Mode.atPoint`), and
  config adds uses of one by mode or for every buffer (`useAtPointIn`,
  `useAtPoint`). A buffer's chain (`Config.Registry.atPointNames`) is each
  of its minor modes, the one added last first, then its major mode, each
  with its lineage nearest first, each mode giving config's uses, then
  compiled code's, then its own list; then the uses for every buffer,
  config's then compiled code's; each name once. **The first that answers
  wins**: `completeAtPoint` asks them in order and stops there.
- **A session** (`EditorState.atPoint`, `AtPointSession`) reuses the
  prompt's machinery: its own `Candidates`, `Sheet` and high-water mark,
  reached through one accessor (`EditorState.completing?`), so batches,
  match deliveries and the display reach it by its view with no rule of
  their own. One is open at a time, and none while a prompt is.
- **The region is held by markers**: the start with the bias `before`,
  the end with `after`, so text typed at the end grows it and a preview
  that replaces it whole leaves them round the replacement.
- **The typed text and the preview.** A session opens with nothing
  chosen, whatever opened it. Moving the choice puts the chosen candidate
  in the region (`previewAtPoint`); choosing nothing again puts back what
  was typed. The session keeps the text the user typed (`typed`) and
  matches on that, never on the previewed region. Typing on keeps the
  preview: the region's text, preview and all, becomes what is typed
  (`retakeAtPoint`). While the region holds the chosen candidate's text
  (`AtPointSession.previewing`) the loop draws it in the face
  `completion-preview` (`Loop.atPointPreviewFace`; a single underline in
  the palette's cyan in the built-in theme), as corfu's
  `corfu-preview-current` marks its preview: a decoration of the scene,
  never text, so it never reaches the buffer, its history or a language
  server. Typing in the region, choosing nothing or closing the session
  removes the face (completion-at-cursor's phase 3).
- **The list** is the display's sheet (the at-point display's,
  `corfu` in the default set, chosen with `useDisplayAtPoint`, or the
  category's when config chose one; at most ten rows), its annotations at
  one align-to stop (`Loop.sheetStops`), drawn in a float at the region's start, as
  corfu draws it (completion-at-cursor's phase 1): below the row of the
  region's start, its left edge at that start's column, its rows tall and
  as wide as its widest row, each clamped to the tiled area, and flipped
  above the row when it does not fit below, as hover's float is
  (`Floating.besideSized`, `lean/Editor/Floating.lean`). The float is no
  window: it is the candidate list's view, placed from what the publish
  found, the spot of the session's start marker and the sheet's measured
  width (`AtPointSession.float`, `Loop.atPointSpot`, `Loop.sheetWidth`), so
  it is not focused, cycled or hit. It lives and dies with the session:
  every path that closes the session drops it in the same step, and a
  session that answers no rows, or whose start is not drawn, shows none.
  Nothing is drawn in the minibuffer's place, which stays the bottom row,
  so the windows keep their rows. Config's `atPointPlacement .minibuffer`
  keeps the list in the bottom strip, above the bottom row, with no input
  row, growing and never shrinking while the session is open
  (`docs/design/text-and-display.md`). A prompt's list in a float is set
  aside (rdm task `completion-float-displays`).
- **The documentation** of the chosen candidate is in a second float
  beside the list's, as corfu-popupinfo shows it (completion-at-cursor's
  phase 5): right of the list when it fits there, else left, else below
  or above, whichever has more room, clamped to the area
  (`Floating.besideFloat`, a pure anchor of the floating layer, the list's
  float placed first). Its text is rendered as hover renders a server's,
  by the core's fenced-markdown rule (`Markdown.Fenced.floatText`: code
  fences dropped and their lines in `text.code-block`; plain text as
  written). It follows the choice: each publish re-renders it for the
  candidate chosen, a candidate without documentation shows none, and
  documentation a language server's resolve brings later is drawn at the
  next publish. It is derived from the session
  (`EditorState.documentationRect?`), so every path that closes the
  session closes both floats in the same step. Its size is its content's,
  measured by the display (`Loop.documentationExtent`), its width at most
  half the tiled area's (`atPointDocumentationShare`), so long prose
  wraps; a text taller than the area is cut at its last row. It is shown
  only beside a float: under `atPointPlacement .minibuffer`, or while a
  prompt is open, there is none. It is on by default, as the roadmap
  wants it seen though corfu-popupinfo is opt-in in corfu; config's
  `atPointDocumentation false` turns it off.
- **Closing.** At each publish the session closes when its view is not
  focused or shows another buffer, a prompt opens, insert state is left,
  its markers cannot be read, or the cursor is before the region's start or
  after its end (`Loop.atPointKept`); and once it is listed, when nothing
  more is to come and nothing matches (`Candidates.exhausted`), the echo
  area saying `no completions` when it never showed a row and was asked by
  a key. A session asked by itself, on a trigger or a pause, closes
  silently (`AtPointSession.silent`), as corfu's auto popup does, so a
  pause on a new word says nothing. Its markers are
  given up and its snapshots released.
- **One undo step.** The buffer's group is closed before the first preview
  and again when the session ends, so the previews, the accept and what
  was typed after them are one step, and one undo restores the text from
  before the first preview. `RET` and `C-g` leave the text as it is, as in
  Doom; so does `<Escape>`.
- **Dot repeat** replays the insert as it ended, the previewed text
  included: a preview says it typed backspaces for the region's characters
  and the candidate's text (`retype`; "The last change").
- **The keys** (insert state, `Vim.Default.insertCommands`): `C-SPC`,
  `C-n` and `C-p` ask; with a session open `C-n`/`TAB` move the choice down
  and `C-p`/`S-TAB` up, wrapping through nothing chosen; `RET` accepts the
  chosen candidate, and with nothing chosen closes the session and breaks
  the line; `C-g` closes it. With no session `TAB` and `RET` do what they
  did. The commands are `packages/at-point/AtPoint.lean`'s and work under
  any scheme. In a set without the `at-point` package nothing registers
  them, so `RET`, `TAB` and `C-g` in insert state type nothing and say
  `<name>: no such command` ([packages.md](packages.md), "Dropping
  `at-point` leaves insert state without line feed or tab"; the task
  `at-point-insert-keys`).
- **Triggers and the pause.** A key that typed text asks the chain
  (`Loop.atPointAsks`, pure): a trigger character runs `at-point-triggered`
  as the next step; a source's pause has the host arm a wait on the job
  clock (`Loop.PauseChange`, `Headless.Running.pause`), re-armed at each
  typed key and withdrawn by any other key, so a pause counts from the last
  typed character. Re-arming withdraws each held wait and ends it as
  cancelled in the table of waits. When a wait completes, its event runs
  `at-point-paused`, which asks on the pause when the view is still
  focused and nothing is open. A typed key's own cost is the pure check
  and the restart of one wait: no text request, no job and no job line.
- **`words`** (`Completion.Words`, `packages/at-point/AtPoint/Words.lean`), the source that ships: the words of the
  open buffers, in Vim's `C-n` order, gathered by the job `words` from
  snapshots of the open buffers the asking command took (a job reads a
  snapshot's text with `JobRequest.snapshot`), so gathering never holds a
  key. The at-point source `words` answers the word before the cursor; it
  asks by itself after 240 ms once two characters are typed, as
  `corfu-auto` does, and on a key even with nothing typed, which lists every
  word. The `at-point` package uses it in every buffer
  (`packages/at-point/AtPoint/Compiled.lean`).
- **`lsp`** (completion-at-cursor's phase 4), the opt-in package `lsp`'s
  at-point source, used in the mode `code` and so asked before `words` in
  every buffer with a language: the identifier before the cursor, in a
  buffer a started language session follows, completed from the source
  `lsp`, answered on the editor thread from the server's completion, its
  items' kinds, details and documentation carried, asked by itself after
  `.` and asked again while the server says its answer is incomplete
  ([language-servers.md](language-servers.md), "Completions at point, as
  built").
- **The headless mode's clock is fake** (`docs/dev-practices/headless-mode.md`):
  a pause fires only when a script advances it (`advance 240`).
- **Reload.** At-point sources run only inside commands, looked up through
  `Loop.Registered`, rebuilt for every step, so no old config code runs
  after an install. The pause holds only a view and a number. A session
  holds only data, and one a dropped config source opened keeps working on
  what was collected.
- **Set aside**: Vim's `C-x` submodes; removing a
  compiled use; a per-language word class; `C-SPC` while a session is open
  (Doom's separator insert for orderless); clicking a row; re-arming the
  pause in place of restarting it.
- **Pinned by** `ModelTest.atPointContractChecks`, `wordsChecks`,
  `atPointStateChecks`, `atPointChecks`, `atPointRepeatChecks`,
  `atPointLoopChecks`, `atPointAskChecks`, `atPointByItselfChecks`,
  `registryChecks`, `setupChecks`, `reloadChecks`, `dispatchStateChecks`,
  `stateRequestChecks`, `vimDefaultChecks`, `floatChecks`, `fencedChecks`
  and `documentationChecks`; `ConfigTest.atPointChecks`;
  `AtPointTest.atPointPackageChecks`; and the fixture
  `tests/headless/at-point`.

### The REPL mode, as built

Status: built by repl-mode phase 2, in the default package `repl`
(`packages/repl/Repl.lean`). The major mode `repl` of a REPL buffer fills
the role `activate` (`repl-activate`: send in the input area, back to it
elsewhere) and the localleader's `s`, `c`, `r`, `l`, `P`, `N`, `t`, `T`
and `i`, and tunes `C-n` and `C-p` for the Vim scheme ("Hand-tuned keys",
above). It fills neither item role, so the Vim scheme's `j` and `k` stay
line motions there. Its commands, keys and rules are in
[repl.md](repl.md), "The REPL buffer (phase 2)".

### The compile mode, as built

Status: built by `shell-and-compile` phases 3 to 6, and moved out of the
core into the default package `compile` by the packages roadmap's phase 6
([packages.md](packages.md), "The default package `compile`"):
`packages/compile/Compile.lean`, `packages/compile/Compile/Errors.lean`,
`packages/compile/Compile/Contribution.lean`,
`packages/compile/Compile/Shipped.lean` and
`packages/compile/Compile/Compiled.lean`, over the core's
`lean/Editor/Json.lean` and `packages/workspace/Workspace/Modes.lean`; the module
docs have the detail. Its declarations are still in the namespace
`Editor.Compile`, so config names them as it did (`Compile.cargoMode`). What
a minor mode contributes is the core's vocabulary, in three core modules
the packages roadmap's phase 3 split off, every name unchanged
([packages.md](packages.md), "The interfaces the core owns for the two
features that moved"): the contribution, its named commands, config's project
commands and the hook the loop is told (`packages/compile-api/CompileApi.lean`);
an error format as data (`packages/compile-api/CompileApi/Format.lean`), which the
compile mode's matcher reads output with
(`packages/compile/Compile/Errors.lean`);
and the listing of computed commands
(`packages/compile-api/CompileApi/Listing.lean`). The compile mode's ex names are
bound by its own package (`packages/compile/Compile/Compiled.lean`). An
editor built from a set without the package has none of the commands
below, and answers `:compile` as it answers any ex name nobody bound.
Emacs's `M-x compile`, one per workspace: a build or test command runs as
`/bin/sh -c <line>` and its output arrives in the workspace's compilation
buffer while editing goes on.

- **The scope.** Each command acts on the focused buffer's workspace; a
  buffer with no workspace uses its file's directory, or the editor's
  working directory, as a workspace of its own; a compilation buffer, its
  own scope ([projects.md](projects.md), "A buffer's workspace"). A
  location that cannot run commands refuses `compile` and `recompile`
  before anything is asked or started, and says why.
- **The commands.** `compile` takes the line, or asks for it, `Compile
  command: `, with the scope's last line as the prompt's text (with none,
  the first command the buffer's on-modes offer) and the project's compile
  history as its candidates. `recompile` reruns the
  scope's last line in the directory it ran in, with no prompt.
  `kill-compilation` cancels the scope's run, which kills the child with
  its process group. Starting a run while the scope's own runs asks,
  `Kill the compilation running in <label>? (y or n) `: `y` or `yes`
  kills the old one and empties the buffer, anything else leaves both. The
  ex line ships `compile` (taking the line), `compile-command` (taking
  the command), `recompile`, `kill-compilation`, `next-error` and
  `previous-error`; no global key binds them yet.
- **The buffer** is `*compilation: <label>*`, with the root's parent
  directory in parentheses when that name is taken by another workspace
  of the same label, then the first free name of that. It is found by the
  number its scope keeps, never by its name. Its first line is the header,
  `<label> in <directory>: <line>`; its last, once the run ends,
  `Compilation <how> after <s>.<tenths> s`, with Emacs's words for how:
  `finished`, `exited abnormally with code <n>`, `killed by signal <n>`,
  `killed`, or `stopped: <why>` and `could not start: <why>`. The echo area
  says the same with the label. A buffer made for the run is given the
  major mode `compilation` before it is shown, so a display rule can match
  the mode. It is shown where config's display rules say, for the opener
  `compile` or `recompile` ([text-and-display.md](text-and-display.md),
  "Views as built"): a window that shows it already is reused, so a
  recompile while it is open opens nothing; with no rule that matches, it
  opens in a new window at the end of the tiled list, the stack, and the
  focus stays in the window compile was asked from, as it did when compile
  split that window. A rule that matches keeps its own focus, so
  `displayRule { mode := some "compilation", target := .edge .bottom,
  focus := false }` docks it at the bottom edge with the focus staying
  (decided 2026-11-17).
- **Streaming.** The run is a job keyed by its scope. It reads the child a
  delivery at a time and posts each batch of lines to the editor as it
  comes (`post`, [concurrency.md](concurrency.md), "Getting results
  back"), pausing 50 ms after each, so a fast child is drawn at most twenty
  times a second. Within a delivery, standard output's lines come before
  standard error's: the true interleaving of the two needs them merged in
  the process service, which is not built. A killed or replaced run's late
  output is dropped.
- **Following.** A view whose cursor is on the buffer's last line, or the
  empty row after it, follows: its cursor goes to the start of the new
  last line, and the view scrolls with it. A view whose cursor was moved
  up stays where it is. A restart puts every view's cursor on the header.
- **Read-only.** The buffer is read-only to editing commands
  (`Buffer.readOnly`): an edit gives the command up, `<command>: <name> is
  read-only`, undo included, and a committed text is dropped and said. The
  compile mode writes it inside `BufferId.writing`, Emacs's
  `inhibit-read-only`. The mode line has no read-only mark yet.
- **Error formats** are data (`Compile.Format`): a name, a pattern over
  one output line whose pieces capture the file, the line, the column, the
  severity (error, warning or note) and the message; optionally the
  pattern of a following line that continues a location; and optionally a
  lead, the pattern of the line before a location that gives its severity
  and message, for a tool that prints the location after its message.
  A location found after a lead starts at the lead's row, so it is visited
  from either line, and a lead and its location that arrive in two posts
  give the one location. The message is kept with the location and not
  yet said. Patterns are matched by a small anchored matcher the editor
  owns, not a regex: the search port's regex answers no submatches and its
  model answers literal patterns alone. Three formats ship: `general`,
  `file:line:col: message` and `file:line: message`, with an optional
  severity word, read with every run; `rustc`, cargo's arrow line ` -->
  src/main.rs:4:18` with the `error[E0308]: …` line before it as its lead
  and the snippet under it (`|`, `=` and `:::` lines) continuing it; and
  `lean`, Lake's `error: ./Foo/Bar.lean:12:4: …`, with `warning` and
  `info` (a note), whose columns count from 0. `general` reads none of
  rustc's or Lake's lines.
- **Locations** are found as lines arrive, in each post and at the run's
  end, never in the header or the last line, and kept per workspace in its
  compile record, with the run's directory resolving a relative file
  lexically (`./` dropped, `..` taken). Each location's text, from the
  file through the line or column, is a span of the compilation buffer in
  a face by severity: `compilation.error`, `compilation.warning`,
  `compilation.note`, drawn under the last search's matches
  ([text-and-display.md](text-and-display.md), "Decorations"), and a link
  over the same bytes, drawn in `text.link`, whose target is the command
  `compile-visit` with the workspace's place and the location's index. The
  buffer is built from rich-text descriptions
  ([text-and-display.md](text-and-display.md), "The rich-text description,
  as built"): the header line written alone, and each batch of lines
  appended with its spans and links. A rerun in a workspace resets that
  workspace's list only, and the buffer's spans and links with its text.
- **Stepping.** Each workspace's list has a current location, none at
  first. `next-error` and `previous-error` step through the focused
  buffer's workspace's list, so a buffer of another worktree or project
  steps through its own, and stop with a message at either end; in a
  compilation buffer, `activate` (`compile-goto-error`, `RET`) follows the
  link at the cursor, a location's, to `compile-visit`, which visits it:
  the link's target, not the cursor's row, decides. Off a link, on a
  location's message or a joined continuation row among it, it says
  `compile-goto-error: no location at the cursor` (visiting the nearest
  location before the cursor, as Emacs does, is rdm task
  `compile-goto-error-nearest-location`). Each sets the current location
  and puts the compilation buffer's cursor on the location's first byte,
  its link's start, so `RET` after a step is on the link; for a lead
  format, rustc's, that is the path on the ` -->` line, not the lead's
  row. Moving that cursor by hand changes nothing.
- **Through the links mode.** Where the package `link-commands` is in the
  set, the links mode's keymaps go first in a compilation buffer, which
  has links: `RET` is `link-follow`, which on a location follows the same
  link to `compile-visit`, and off one runs the mode's own `activate`,
  `compile-goto-error`, which says there is no location. `] l` and `[ l`
  (the roles `next-link` and `previous-link`) move between the locations.
  The target is a command, not a file location, because a location target
  would be visited in the compilation buffer's own window and never made
  current.
- **Visiting** opens the location's file (`Files.visit`) and puts the
  cursor on its line and column, the column in characters less the
  format's column base (1 for `general`). From a compilation buffer the
  file is shown in the first other view, or a new one below; `RET` moves
  the focus there, as Emacs's does, and `next-error` asked from the
  compilation buffer keeps it, as `next-error-no-select`. A file that is
  not there is said by Files, and no other cursor moves.
- **Contributions.** A minor mode gives the compile mode what fits a kind
  of project as data (`Compile.Contribution`), registered under the mode's
  name in config (`compileContribution`) or by a package (the `compile`
  package's, `packages/compile/Compile/Compiled.lean`): marker files, named commands (`build`, `test`, each a
  name and a command line, and maybe a directory of its own), error
  formats, whether its root is its outermost marker, and a listing that
  computes more commands.
  The registration order is config's contributions in its order, then the
  packages' config does not register, each mode once, at the place it was
  first registered; config's contribution of a
  package's one's name replaces it whole, and of two packages that
  contribute one mode the later package's is the one used. A contribution
  with no marker and one naming a command twice refuse the `setup`. A
  contribution is a value at an extension point, `Compile.Contribution`,
  which the interface package `compile-api` declares with the operation
  that registers it and the hook that reads it
  (`packages/compile-api/CompileApi.lean`), since the features-as-packages
  roadmap's phase 8; until then it was a constructor of the core's setup
  port. Values at a point are registered one at a time, so one mode's
  contribution registered twice in a `setup` is no longer refused: the
  later is used, as at every choice point.
- **On-modes.** A buffer's markers turn their modes on inside its
  workspace, each with its root ("A buffer's modes"): its nearest marker's
  directory, or, for an outermost mode, the farthest directory within the
  workspace that holds one of its markers. More than one may be on,
  ordered, once their roots are chosen, nearest root first, then by
  registration order. That one order picks the default command and the
  order formats are tried.
- **The shipped modes.** The `compile` package registers three
  contributions (`Compile.shipped`), which config's of the same name
  replaces whole, and which config can build on (`{ Compile.cargoMode with
  … }`):
  - `cargo-mode`: marker `Cargo.toml`, outermost, because cargo prints
    paths relative to the Cargo workspace's root, so in a member crate it
    runs and resolves there; `build`, `test` and `clippy`, as `cargo
    build`, `cargo test` and `cargo clippy`; the `rustc` format.
  - `lake-mode`: marker `lakefile.lean` or `lakefile.toml`; `build` and
    `test`, as `lake build` and `lake test`; the `lean` format.
  - `mise-mode`: marker `mise.toml` or `.mise.toml`; one command a task,
    computed from `mise tasks ls --json` (`mise` by bare name on the
    child's `PATH`): `mise run <task>`, the name quoted for the shell when
    it must be, run in the task's `dir`. No format of its own: a task's
    output is read by the other on-modes' formats and `general`, so `mise
    run test` in a Cargo crate inside a mise project reads rustc's errors
    through `cargo-mode`.
- **Computed commands.** A contribution's listing is a program run in its
  mode's root, whose output it reads into named commands. It runs as a job
  (`compile-list`, `packages/compile-api/CompileApi/Listing.lean`, registered by
  the `workspace` package) when the mode turns on in a buffer, and at each use,
  `compile`'s prompt and `compile-command`, but only when its markers'
  stamps in the root differ from those read before it last ran, or after a
  reload. A use offers what was last listed: the list a changed marker
  gives is offered from the use after the job ends. What it gave is kept
  per workspace, by mode and root (`compile-listings`), so two worktrees
  list their own. A listing that fails offers none of its commands and
  says why once, `<mode> in <root>: <why>`, until the stamps change or a
  reload. Listed commands come after the contribution's own, a listed name
  replacing its own in place.
- **Where and what `compile` runs.** With on-modes, `compile` runs its
  line, typed or default, in the first on-mode's root, which may be below
  the workspace's root (a crate inside a Cargo workspace); its prompt's
  text is the scope's last line, as projectile keeps the last command per
  project, else the first on-mode's first command. The compilation is
  still the workspace's: its buffer and its error list. A run keeps its
  on-modes in its scope's record, so `recompile`, the restart prompt and
  the scan of its output use the modes it started with, and `compile` in
  the compilation buffer uses them too.
- **`compile-command`** prompts `Mode command: ` with every on-mode's named
  commands as candidates, `<name> (<mode>)`, in on-mode order; the answer
  chooses a whole candidate, else the first command of that bare name,
  and its line runs in its mode's root, or the directory the command
  names, with no second prompt. With no
  mode offering a command it says so and asks nothing. It is a command and
  an ex name, bound to no key.
- **Formats in use** are the on-modes' contributions' formats, in on-mode
  order, then `general`, so a line two modes read is the nearest mode's
  location, and a mode's format finds nothing while the mode is off.
- **Project commands.** Config, or a package since the
  features-as-packages roadmap's phase 8, gives one project, by its
  identity, its own named commands and settings for a mode
  (`projectCommands`), config's ranked before the packages'; of two given
  for one project and mode the later is used. They have
  one source, config's latest at their extension point as the hook reads
  it (`Compile.hook`), keyed by identity, and are copied into no
  store: `compile`, `compile-command` and `Compile.projectSettings` read
  them from there, so every worktree of the codebase has them, no other
  project does, and a reload's change is read at once, before any compile.
  A project's command of a name the contribution gives, or its listing
  gave, replaces it in place, and a new name comes after them; they are
  offered only while their mode is on. Settings are read by
  `Compile.projectSettings`; no shipped mode acts on them yet.
- **The mode** `compilation` fills the role `refresh` with `recompile` and
  `activate` with `compile-goto-error`. It leaves `next-item` and
  `previous-item` unfilled, so under the Vim scheme `j` and `k` stay
  motions in a compilation buffer.
- **The run panel** (`packages/compile/Compile/Run.lean`, the
  lsp-diagnostics-runner roadmap's phase 1): a program's run on its input,
  over and over, into `*run*`, docked at the bottom edge. It is a second
  kind of the scope's record (`Compile.Kind`), on compile's job
  (`compile-run`), with its own store, history (`run-history`), job key
  (`run <location>`, so a compile and a run of one workspace run at once)
  and list of locations. `run-command` asks for the workspace's run line,
  `Run command: `, with the run history and the active modes' commands as
  candidates, keeps it and runs it; `run` reruns it from any buffer of the
  workspace, asking only when none is kept; `kill-run` kills it. A run
  while one is going kills the old child before the new one starts, with
  no prompt. A `{day}` in the line is the last run of digits in the
  focused buffer's file name, padded to two digits (`Day3.lean` and
  `2024Day03.lean` give `03`), else the day of the workspace's last run;
  with neither the run is refused, naming `{day}`. The panel's first row is
  its header, `<label>: <line> · <state> · run <n>`, rewritten on output,
  at the end, at a kill and every second while the child runs (the job
  `run-clock`): `running <elapsed>`, then `exit N after <duration>`,
  `signal N after …`, `killed after …`, `stopped after …: <why>` or `could
  not start: <why>`. Standard error lines are drawn in `run.stderr`, and a
  location in either stream is one `next-error` and `RET` reach. With no
  display rule that matches, the panel docks at the bottom edge when the
  layout has one and opens in the stack when it has none (the fallback
  target of `BufferId.display`, `Editor/DisplayRules.lean`). From `*run*`
  or the compilation buffer `next-error` steps that buffer's own list; from
  any other buffer, the list of whichever got the child's output last, as
  Emacs's `next-error-last-buffer` (`Compile.stepKind`). The header shows
  no clock time: task `run-header-wall-clock`.
- **Not built here**: turning a buffer's on-modes on again after a
  reload, make's directory tracking (`Entering directory`), and resolving a
  mise task's output against a directory its commands `cd` to; cargo's
  root by `cargo locate-project --workspace`, for a crate nested in but not
  a member of an outer Cargo workspace; a format of its own for bare
  `lean`'s `file:line:col: error(code):` form, which `general` reads one
  column off; global keys for `next-error` and `previous-error` (such as
  Vim's `]q` and `[q`); a location's message in the echo area;
  replacing an open prompt's candidates when a listing ends;
  `next-error-follow`; and a time limit (a build may run for many minutes;
  `kill-compilation` ends it, and `C-g` does not, as in Emacs).

Pinned, in the package's test driver (`compile-test`,
`packages/compile/CompileTest/Model.lean`), by `CompileTest.compileChecks`,
`compileErrorChecks`, `compileLocationChecks`, `compileHookChecks`,
`projectFormatChecks`, `miseTaskChecks`, `compileListedChecks`,
`compileOfferChecks`, `projectModeChecks`, `compilePackageChecks`,
`compileDayChecks` and `runPanelChecks`, on
the models, through the core's test kit; in the core's `model-test`, by
`ModelTest.jsonChecks`, `modeMarkerChecks` and `readOnlyChecks`, of what
stays the core's, and in `compile-api`'s test driver by
`CompileApiTest.listingChecks`, `contributionChecks` and
`formatDataChecks`, of the vocabulary and the listing, which are that
interface package's since the features-as-packages roadmap's phase 8; by the package's headless fixtures, on the editor built from a
set that holds it: `ex-names`, each of its nine ex names, the run
panel's three among them, reaching its
command, `config`, a real config that overrides a field of a shipped
contribution and builds a format of its own (what the hook makes of such a
config is `compileHookChecks`'), and `shipped-formats`, the shipped modes'
formats reading canned output of cargo, lake and mise into locations; by the mode marker search's contract
(`Workspace.MarkerContract`), on its model and on the job model by
`model-test` and over the real file service by `contract-test`; and, in
the package's linked test (`packages/compile/CompileTest/Linked.lean`),
over the real process service by `CompileTest.compileRunChecks`, with the
fixture `packages/compile/tests/compile/three-lines`;
`CompileTest.projectRunChecks`, on a stepped rig whose process fake answers
the canned output of cargo, lake and mise in
`packages/compile/tests/compile/bin`, over the trees beside them; and by a
compile through a host on a stepped stage, `CompileTest.compileHostChecks`. A host of the core
alone starts with nothing of the compile mode, and `compile` as an ex name
is not bound there, because the core's Lake package registers no package:
the root of the set with no package imports no entry module (a pin of
`ffi-test`, `lake -d ../tests/empty-set query :editorRootImports`), and a
host handed no package starts from a registry that holds nothing
(`ModelTest.packageChecks`, `ConfigTest.hostChecks`). The fixture
`core-ex-names`, which showed it on an editor built without the package,
was retired when evil became a package and that editor lost its input
scheme.

## Transients (built)

magit's operations are reached through transients: a prefix key opens a
menu whose infixes, switches (`--amend`), options (`--author=`) and
choices (one of a list of values), are set before a suffix runs a command
with them. The editor has them as a generic
facility any package can define, built in the magit porcelain's phase 3,
with version control as its first user. `acp` defines `agent-settings`,
the conversation's settings menu, on the conversation mode's localleader
`o` ([agent-hosting.md](agent-hosting.md), "The settings transient, as
built"), and `agent-new`, the launcher of a session
([agent-hosting.md](agent-hosting.md), "The launcher, as built").

- **Three layers** ([extension-points.md](extension-points.md), "Three
  layers"). The interface package `transient-api` declares a transient as
  plain data (`TransientApi.Transient`: a name, a title and groups of
  infixes and suffixes, all strings) at a point that is a choice by name,
  the point of the part computed when it opens (`TransientApi.Provider`,
  also a choice by name), the arguments codec (`TransientApi.Chosen`), the
  names `transient-open` and `transient-recompute` and
  `TransientApi.define`, the setup operation a defining package runs. The
  implementation package `transient-menu` registers both names, draws the
  menu and keeps the values. The core adds the one mechanism no
  package can build, the key capture ("A key capture (built)").
- **Defining one.** `TransientApi.define t` refuses a malformed transient
  (an empty name, a key that is not keys, a key used twice, a key that is
  a prefix of another, a quit key, the save key `C-x C-s`
  (`TransientApi.saveKeys`), a prefix of it (`C-x`) or a key beginning
  with it, the help key `?` (`TransientApi.helpKeys`) or a key beginning
  with it (`? a`; `- ?` is allowed), an infix offering the empty value or a
  value twice, a row's condition on a key that is no infix's, on its own
  row, on an infix declared after it, on a switch having a value or on the
  empty value), registers `t` at the point and a
  command under `t.name` that runs `transient-open` with the name. The
  prefix key is an ordinary binding, or a mode's suffix, to that command.
  `define t (provider := some p)` also registers `p` under `t.name` at the
  point `TransientApi.Provider`, and registers `t` naming it
  (`Transient.provider`).
- **Computed when it opens.** A transient stays plain data, and what
  depends on the editor's state when it opens (a row's description, a
  group's title, the values it opens with) is computed by a provider the
  transient names. The provider's `compute` runs in the origin window,
  handed the declared transient, reads the state as it is and returns a
  whole transient and the values to open with (`TransientApi.Provided`);
  its `refresh` runs once the menu is open and starts any slow read as a
  job. Why this model:
  - *Data, not a function of the state.* A function cannot be compared or
    kept in a store, config could replace it only as an opaque value, and
    every implementation, the fake included, would thread the callback
    through its key handling. With a provider the interface grows by data
    (a field, a record and a name), and what it computes is an ordinary
    `Transient` the implementation keeps, compares and draws.
  - *Named by the transient, not found by its name.* A config that
    registers its own transient under a package's name registers one that
    names no provider (the default), so the package's provider no longer
    applies: config's replacement covers the computed part too, whether it
    used `define` or `Extension.add`. A config that wants the package's
    provider names it (`provider := some "vc-push-transient"`).
  - *Open at once, redraw when a read lands.* `transient-open` never waits:
    it computes the transient over the state as it is, draws it, captures
    its keys, keeps it, and only then runs the provider's `refresh`, whose
    job's continuation writes what it read and runs
    `TransientApi.recompute` with the transient's name. A command may not
    wait in this editor, only a job may; a menu that opened only when a
    read finished would let the prefix's next keys reach the origin buffer
    (`C-c P u` typed quickly would run Vim's undo in the file), and a slow
    or failing read would give no menu at all instead of the declared one.
  - *The recompute* (`transient-recompute`) of the transient open computes
    it again in its origin, keeps the values chosen that it still declares
    (`Chosen.keptFor`), chooses the layout again, rewrites the menu,
    captures the new keys, and, when the menu's number of lines changed,
    closes the float and floats it again as tall as the new menu, focused,
    from the same origin (the core cannot resize a float). While a prompt
    asked from the menu is open it only marks the menu stale: the float the
    prompt was asked from must not be closed under it. `transient-menu`
    registers a value before the scene (`transient-menu-stale`,
    `Editor.BeforeScene`) that recomputes a stale menu at the first publish
    with no prompt open, so the menu is redrawn in the scene of the step
    that closed the prompt, whether it was answered or cancelled. That is
    before an answer's command runs, so the prompt's continuation names its
    option by key, not by its place among the rows, and an answer for an
    option the recompute removed changes nothing. Of a transient that is
    not open it does nothing and says nothing.
  - *Initial values.* A menu opens with the values its last suffix ran
    with in the origin's project, else those saved as its default there,
    else the provider's initial values (`Provided.initial`), which are
    none for a transient with no provider. The first remembered entry the
    project holds for the name wins whole: filtered as "Remembered per
    project, across a restart" says, an entry left empty opens with
    nothing set rather than falling through. A recompute keeps the values chosen and does not apply
    the provider's initial values again; applying them after a read lands
    is left for later.
  A provider named but not registered, or a computed transient that is
  malformed, is said (`transient-open: <problem>`) and nothing opens; a
  recompute that computes a malformed transient is said
  (`transient-recompute: <problem>`) and the menu stays as it was, with
  nothing left waiting.
- **Words for values.** An option's row can show words instead of
  command-line text: an infix's `labels` map a value to the words shown
  for it (`TransientApi.Label`), and its `placeholder` gives the words
  shown while it is unset, both none by default, which draws exactly what
  was drawn before. A provider attaches words to a value it computes by
  returning the infix with a label for that value and setting the value in
  `Provided.initial`. The words are keyed by value and looked up from the
  value chosen (`Infix.label?`, the first label of that value), so what is
  shown always matches what is handed on; nothing stores the words shown.
  They never reach the arguments: a suffix is still handed
  `--option=<value>`, and the option's prompt starts at the value, so the
  user edits what will be handed on. A value typed over the words that no
  label names shows as `--option=<typed>`, since nothing says what words
  it would have; typed back to the labelled value, its words show again.
  A switch's labels and placeholder are not shown.
- **Choices and candidates.** A third kind of infix, a choice
  (`Infix.Kind.choice`), is one value from its `candidates`, an array of
  values; an option may name candidates too, which its prompt completes
  from while still taking any text. A candidate is a value only, and its
  words are the infix's labels. A choice set is handed on as an option is,
  `--choice=<value>`, so no suffix changes. How it is set is its `pick`:
  `cycle` on its key, `complete` through the prompt, or `auto`, which
  `transient-menu` resolves with its threshold, `TransientMenu.cycleLimit`
  (3): a choice of at most 3 candidates cycles, a longer one completes.
  Cycling goes unset, the first, …, the last, unset: unset is a stop of
  the round as in magit and as in the core's choice of a candidate, and it
  is the only way to clear a choice that is never read through the
  prompt. Completion asks through the core's prompt with one given source
  of the candidates (`Infix.sources`), each candidate's words as its
  annotation, beside the text that is matched and handed on. An answer a
  choice does not offer is said
  (`transient-option: <answer> is not one of <description>'s values`) and
  changes nothing, as the core's prompt has no require-match. A choice
  with no candidates, which a provider may compute, says so on its key and
  changes nothing; an infix offering the empty value or a value twice is
  malformed. A provider computes candidates as it computes words. A choice
  is drawn as an option: `--choice=<value>`, its words, or its
  placeholder.
- **Rows that apply only sometimes.** An infix or a suffix may declare a
  `condition` (`TransientApi.Condition`), none by default: it applies only
  while the infix of a key is set (`set`), or has a value (`equals v`). A
  launcher's branch row, for one, applies only while "where" is a new
  worktree. Why this model:
  - *Data, not a function.* A condition names an infix by key and a test,
    so `Transient` keeps its equality, its codec and config's replacement
    by name. A condition on the editor's state is the provider's, which
    decides which rows exist.
  - *On an earlier infix.* An infix's condition names an infix declared
    before it, a suffix's any infix, so conditions chain but never cycle,
    and one pass over the infixes in order evaluates them
    (`Transient.applying`). A chain counts a row that does not apply as
    unset. `define` refuses a condition on no infix, on its own row, on a
    later infix, on a switch having a value, or on the empty value.
  - *Hidden or inactive.* A row whose condition does not hold is not drawn
    (`hide`, the default) or drawn with the text it has when it applies,
    its key, description and argument in `transient.inactive-argument`
    (`inactive`, magit's `:inapt-if`). A group whose rows are all hidden is
    not drawn, title included. The widths of the keys and descriptions stay
    those of every row declared, so a row appearing moves no other.
  - *Its key runs nothing.* The capture still binds every row's key; the
    key of a row that does not apply says
    `transient-infix: <description> does not apply` (or
    `transient-suffix: …`) and changes nothing, the menu open. A message,
    not the core's "not bound", since an inactive row's key is on screen.
  - *Kept but not handed.* A value on a row that does not apply stays in
    the values chosen and shows again once its row applies, so cycling
    "where" round loses no branch typed; a suffix is handed only the
    arguments of the rows that apply (`Chosen.handed`), never one for a
    setting the user cannot see.
- **The arguments travel on the suffix's call.** A suffix's command is
  handed the values chosen of the infixes that apply as its call's
  arguments, strings in the order the infixes are declared: `--switch` for a switch that is on,
  `--option=<value>` for an option that is set. Nothing is global state.
  A suffix decodes them with `Chosen.ofCall`, `switchOn` and
  `optionValue?`.
- **The menu is a transient float docked across the bottom of the
  frame**, as magit's is: the tiled area's full width, its last row on the
  tiled area's last row, and as many rows tall as the menu has lines,
  clamped to the tiled area (`Floating.At.bottom rows`, which the core lays
  out as `Floating.docked`, padded across and not down). It is focused and
  shows a read-only buffer the transient keeps for the session
  (`*transient: <name>*`): the title, then the groups side by side, magit's
  columns (every group's title on one line, then row `i` of every group on
  one line, each group's cell as wide as its widest line and two spaces),
  each infix's key, description and argument, `--switch`, `--option=v`
  or `--option=` (or an option's words for its value, or its placeholder
  while unset), and each suffix's key and description
  (`TransientMenu.draw`). The window the prefix was pressed in is its
  origin. As magit does, the menu tells whether an argument is passed by
  its face, not by its text, and sets its faces as the buffer's spans on
  every write: each key is in `transient.key`, an argument that is passed
  (a switch that is on, a set option's `--option=`) in
  `transient.argument`, one that is not in `transient.inactive-argument`
  (so is an unset option's placeholder), and a set option's value in
  `transient.value` (so are the words for a labelled value), four faces of
  the core's vocabulary (`lean/Editor/Face/Vocabulary.lean`) that every
  shipped theme defines, the two argument faces apart. A config theme that
  gives the two argument faces one colour draws a switch the same on and
  off. A row drawn inactive has its key, description and argument in
  `transient.inactive-argument`, which says "not passed", as its value is
  not.
- **Columns when they fit, stacked otherwise, chosen at the opening and at
  each recompute.** The
  core knows no column width, so `transient-open` writes the columns and
  asks the display whether it lays each line on one row at the float's
  width (`BufferId.fitsAtBottom`); if not, it writes the groups stacked,
  each group's title above its rows. The layout and the float's height
  are kept across redraws for a value while the same rows are drawn: the
  number of lines depends on the groups and the rows drawn, which only a
  row's condition changes. A value that shows or hides a row, like a
  recompute, whose rows may differ, chooses the layout again and, when the
  number of lines changed, places the float again at the new height. An option set to a value wider than the
  frame can make its row wrap and hide the menu's last row until the menu
  is opened again. The float's size share is unused, so `C-w <`, `>`, `+`
  and `-` change nothing it shows. While a prompt asked from it is open,
  the minibuffer's strip shrinks the tiled area and the float is placed
  above the strip by the same rule.
- **Its keys are a key capture of the float.** An infix's key changes the
  values and redraws; a short choice's moves it to its next candidate; an
  option's, or a long choice's, asks for its value through the prompt,
  labelled with its description and completing from its candidates, the
  float kept and the focus back on it once answered. A suffix's key remembers the values, closes the float,
  focuses the window it was opened from and runs the command there with
  the values. A stay-open suffix (`Suffix.stayOpen`, off by default, so
  every existing transient closes as before) remembers the values too, but
  runs its command in the origin by its call's target and keeps the menu
  open and focused: the core's focus rule closes a transient float the
  focus leaves, so the menu cannot hand the focus to the origin and keep
  its float. Once the command has run, the menu is computed again in its
  origin and redrawn with the values kept, the float re-placed if its
  height changed, and the provider's refresh runs again, so the rows show
  what the command did, at once or once the read lands. A command that
  moves the focus closes the float by that rule, and the menu is gone; one
  that opens another transient replaces the menu with it, whose quit gives
  the focus back to the first menu's origin; one that fails rolls the key
  back, the menu as it was. A stay-open command that reads the focused
  window, or asks a prompt, sees the menu, so such a suffix should close.
  `<Escape>` and `q` close the menu and run nothing. `C-x C-s` saves the
  values as the transient's default and keeps the menu open. `?` (magit's)
  turns the help mode on and off: each drawn row with a long description
  (`Infix.help`, `Suffix.help`) is followed by a line of it, indented under
  the descriptions and unfaced, and the float is re-placed at the new
  height; help stays on through a value changed, a recompute and a
  stay-open suffix, and every opening starts with it off. The reserved
  keys are `<Escape>` and `q` (`TransientApi.quitKeys`), `C-x C-s`
  (`TransientApi.saveKeys`) and `?` (`TransientApi.helpKeys`); no row may
  use one, and the menu draws none of them: the help mode shows the rows'
  long descriptions, not the reserved keys. Any other key is said as
  `<keys>: not bound in <name>` and the menu stays, as magit's does. Keys
  are key strings: magit's `-s` is the two strokes `- s`.
- **Remembered per project, across a restart.** The values chosen when a
  suffix ran, every one, those of rows that did not apply included, are
  the values the transient opens with next from a buffer of the same
  project: the project of the origin's workspace, so every worktree of a
  codebase shares them, and the unscoped store for an origin outside any
  workspace. They are in `transient-menu`'s store
  `transient-menu-remembered`, whose codec the package registers
  (`Store.keptAcrossRestart`), so they survive a restart; a tree the store
  cannot decode, or one of another version, resets it to nothing
  remembered, said in the restore's report. `C-x C-s` saves the values
  chosen as the transient's default in that project and forgets its last
  run there, so the default opens next until a suffix runs again. A
  remembered value of an infix the transient no longer declares is
  dropped, and so is a choice's value its candidates, as computed at the
  opening, no longer offer; a provider that offers a choice's candidates
  only once its read lands drops a remembered value of it. Closing with a
  quit key keeps the values from before the menu opened.
- **The first user**, `vc-dispatch`, lists the status buffer's existing
  commands, on the mode's localleader suffix `?`, `SPC m ?` under the Vim
  scheme ([version-control.md](version-control.md), "The dispatch
  transient").
- **The second user**, `vc-commit-transient`, is magit's commit transient
  on the status buffer's localleader suffix `c`, `SPC m c` under the Vim
  scheme: the first with infixes, four switches (`- a` `--all`, `- e`
  `--allow-empty`, `- n` `--no-verify`, `- s` `--signoff`) and an option
  (`- A` `--author=`), which its suffixes read from their call's arguments
  and send as the commit request's data ([version-control.md](version-control.md),
  "The commit transient and the message buffer").
- **The third to fifth users**, `vc-fetch-transient`, `vc-pull-transient`
  and `vc-push-transient`, are magit's fetch, pull and push transients on
  the status buffer's localleader `f`, `F` and `P` and on `vc-dispatch`'s
  group Remote: the pull's switch `--rebase` and the push's
  `--force-with-lease` and `--set-upstream` are fields of the interface's
  specs, handed to the suffixes as arguments, and the suffixes that pick a
  remote or a branch ask through the prompt with the remotes last read as
  candidates. Each has a provider: opened from any buffer of a repository,
  whether or not its status buffer was ever opened, it starts the
  repository read (`vc-repository-read`), which reads the head, the
  upstream, the branches and the remotes into the workspace's record, and
  `u` is then described by the upstream: its remote (`origin`) in the
  fetch transient, its name (`origin/main`) in the pull and push
  transients, `upstream` while there is none
  ([version-control.md](version-control.md), "Fetch, pull and push").
- **The sixth user**, `vc-branch-transient`, is magit's branch transient on
  the status buffer's localleader `b`, `SPC m b` under the Vim scheme, and
  on `vc-dispatch`'s group Branch: it
  has no infixes; its suffixes check out, create, rename and delete a
  branch and set its upstream, each picking a branch through the prompt
  with the branches and remotes last read as candidates, and one
  continuation command serves every prompt and question. Its provider
  starts the repository read too, so opened from a file buffer it offers
  the repository's branches, and titles the group Configure `Configure
  <branch>` on a branch, as magit heads it
  ([version-control.md](version-control.md), "Branches").
- **The seventh user**, `vc-stash-transient`, is magit's stash transient
  on the status buffer's localleader `z`, `SPC m z` under the Vim scheme,
  and on `vc-dispatch`'s group Branch:
  one switch (`- u` `--include-untracked`), three suffixes that save (both,
  the index alone, or both keeping the index), each asking a message
  through the prompt, and three that apply, pop and drop the stash of the
  cursor's row of the Stashes section, the drop confirmed first
  ([version-control.md](version-control.md), "Stashes").
- **Departures from magit.** `vc-dispatch` is on `?` alone, not on `h`,
  which is a motion under the Vim scheme; keys are written in key notation
  (`- s`, not `-s`); the values are text, with no faces of their own.

Pinned by `TransientApiTest.transientApiChecks` (the data, the codec,
its labels, placeholders and conditions included, which rows apply and are
shown and what is handed on, the lookup of an option's words,
`define` with and without a provider, computing a transient, config's
replacement dropping the package's provider, the contract holding of
the fake and failing where it must, a package whose stay-open suffixes
close among them, the reserved help key refused, and the fake's key of a
row that does not apply saying so and changing nothing),
`TransientApiTest.contractChecks` (a stay-open suffix run in the origin
with the menu kept open and its values kept, a suffix, closing or
stay-open, that opens another transient leaving only that one open and its
quit focusing the first one's origin, a
transient with a provider opening on its computed rows and initial values,
the key of a row that does not apply running nothing and a suffix handed
only the arguments of the rows that apply,
one without opening as declared, a read that lands recomputing it, under
a prompt once the prompt is cancelled, one that lands after it closed
doing nothing and saying nothing, a malformed recompute said with the
transient kept, and a provider nobody registered said at opening, and a labelled value handed
on and asked for as its value, over the
fake and `transient-menu`),
`TransientMenuTest.menuChecks` (the menu's text, stacked and as columns,
a labelled value's words and an unset option's placeholder, a switch's
labels and placeholder never shown, hidden and inactive rows, help lines
in either layout, and its row count), `commandChecks` (a stay-open
suffix's menu showing the rows its provider computes from the state the
command left and its float re-placed when their number of lines changed,
said and kept open when its command is registered by no package, rolled
back when the command fails, gone when it moves the focus, marked stale under a prompt its command left open and recomputed
once that prompt is answered or cancelled, and its values opening next
after a quit; the help key showing and
hiding the long descriptions, the float re-placed or redrawn in place,
help kept through a value change and a stay-open suffix and off at the
next opening, and said over a transient with none; opening at the bottom edge as tall as
the menu, as columns where they fit and stacked where they do not,
toggling, asking, a suffix, Escape and `q`, an undefined key, remembering
and reopening, per project and after a simulated restart through the
codec, a remembered choice value no longer offered opening unset, a last
run left empty by that filter opening with nothing set rather than the
saved default or the initial values, the save key's default, a provider's computed rows and initial values, a read that
lands redrawing and re-placing the float, a recompute held under a prompt
and run once the prompt is answered or cancelled, an option answered after
a recompute that moved its row, a malformed recompute leaving the menu and
its record as they were,
remembered values beating the provider's, a provider's labelled
value shown as its words in the float and its placeholder over an empty
origin, and a conditional row shown, hidden and said on its key, the float
re-placed when a choice cycled, a switch toggled or an option answered
shows or hides one, on the loop's driver), `compiledChecks` (the
registrations, the codec among them, and the contract over the package, a
quit remembering nothing included), `ModelTest.floatChecks` and `floatingWindowChecks` (the
bottom placement, full width and clamped), `paddingChecks` (no padding
down), `ApiCases.windowCases` (the anchor and `fitsAtBottom`, on the models
and on the real binding with the display recorder),
`ModelTest.keyCaptureLoopChecks` (the capture in the loop),
and the headless fixture `packages/transient-menu/tests/headless/transient`,
a transient config defines through the interface, driven by its keys on
the default set's editor; `vc-dispatch` by `VersionControlTest.dispatchChecks`
and the fixture `packages/version-control/tests/headless/vc-dispatch`;
`vc-commit-transient` by `VersionControlTest.commitTransientChecks`; the
fetch, pull and push transients by `VersionControlTest.remoteTransientChecks`,
the branch transient by `VersionControlTest.branchTransientChecks`, each
opened from a file buffer too, and the repository read by
`VersionControlTest.repositoryReadChecks`.

## The ex command line

Status: decided 2026-11-14 and built, by the command loop's phase 12
(`lean/Editor/Ex/Line.lean` for a line and a binding as data, which is
the core's; `packages/ex/Ex.lean` for the commands and
`packages/ex/Ex/Compiled.lean` for their registrations and the files',
the ex line's and the buffers' names, in the default package `ex` since
the features-as-packages roadmap's phase 8; the module docs have the
detail). The quit rule and the name `quit` are the core's
(`lean/Editor/Quit.lean`): the loop runs the rule for a window's close
request, and the package registers the command under the name. A feature with ex names of its own binds
them in its own package: the compile mode's
(`packages/compile/Compile/Compiled.lean`, a package outside the core), version control's
(`packages/version-control/VersionControl/Compiled.lean`) and evil's, `:nohlsearch` and
`:hlsearch` (`packages/evil/Evil/Compiled.lean`). How quitting and reloading reach the host is in
[concurrency.md](concurrency.md), "Quit" and "Reload".

The ex line is a prompt whose answer is run as a named ex command. The
command `ex` opens it, and the Vim scheme's default table binds `:` to
that name, so the key opens the line.

**A line is a range, then its first word and the rest, or `!` and a shell
command** (`:!` built by the shell-and-compile roadmap's phase 2,
`packages/shell/Shell.lean`).

- **Parsing** (`Ex.parse`). Leading and trailing ASCII white space is
  dropped. **A range may come first**: `%`, the whole buffer; or one
  address, or two with a comma between, where an address is `.` (the
  cursor's line), `$` (the last line) or a line number. An address left
  out beside the comma is the cursor's line, as in Vim (`,5` is `.,5`).
  White space may follow it. **A line whose first character after the
  range is `!` is the bang form**: the name `!`, and the rest, trimmed, its
  argument. Otherwise the *ex name* is everything up to the first white
  space, and the argument is the rest, with the white space before it
  dropped, kept whole: the spaces inside it are part of it. A line that is
  empty or all white space runs nothing and says nothing, as Vim's does.
- **The argument is one string, handed on unchanged**: `e /tmp/my
  notes.txt` opens that path. Nothing is escaped or expanded.
- **Only a leading `!` starts the bang form**, so `w!`, `e!` and `q!` are still
  names of their own. Vim's rule for a name, a run of letters and then the
  rest (`e#`, `w>>file`), is not built: a name config registers may hold
  a hyphen or a digit after its first character.
- **A name must read back as itself.** `exCommand` refuses a name the ex
  line would not read as that name with no range, no bang and no argument
  (`Ex.reachable`): one that is empty, holds white space, or starts with
  `!`, `%`, `.`, `$`, `,` or a digit.
- **A range before a name** is refused, `<name>: takes no range`: no name
  that ships takes one. A range alone, which in Vim goes to that line,
  says that is not built.
- **Resolving a range** (`Range.resolve`) is the ex command's, against the
  view the line was asked from: `.` is the primary cursor's line and `$`
  the last. A buffer's lines are its rows, but for the empty row after a
  last line feed (`b\nc\na\n` is three lines; the empty text is one).
  Line 0, a range that runs backwards and a line past the end are refused,
  the last as `line 7 is past the end of the buffer (3 lines)`.
- **Set aside: a leading colon or a count.** Neither is dropped: `:w`
  typed on the ex line is the unknown name `:w`. An operator may open the
  line already filled instead (`ExApi.asking`): the Vim scheme's `!` opens
  it holding the stretch's range and `!`.

**`:!cmd` runs a shell command in the focused buffer's workspace**
(`packages/shell/Shell.lean`; [projects.md](projects.md)).

- **What runs**: `/bin/sh -c cmd`, as a job (`shell-run`), so the editor
  stays responsive; not `$SHELL`, so a user's interactive set-up cannot
  change what runs. The environment is the directory's, as every child's
  is.
- **Where**: the workspace's root; with no workspace, the directory of the
  buffer's file; with neither, the editor's working directory, which the
  host set from its own. A workspace whose location cannot run commands
  runs nothing and says so: `!: <label> is <location>, where commands
  cannot run`.
- **For how long**: 30 seconds, or config's `shellTimeLimit`. A run past
  it is killed, its process group with it, and the echo area says
  `<line>: the run did not end within <n> ms and was killed`.
- **What is shown**: one line of output or none, with nothing on standard
  error, goes to the echo area, with ` [exit <n>]` after it when the
  status is not 0; no output says `<line>: no output`. Anything longer, or
  anything on standard error, replaces the text of the workspace's output
  buffer, `*shell output: <workspace label>*`, with standard output, then
  standard error, then a last line `[exit <n>]`, and it is shown where
  config's display rules say for the opener `shell-command`
  ([text-and-display.md](text-and-display.md), "Views as built"): a
  window that shows it already is used, and with no rule that matches it
  opens in a new window at the end of the tiled list, focused, so the
  view the line was asked from keeps its buffer; a rule
  `{ opener := some "shell-command", target := .focused }` shows it in
  that view instead. A second run in that workspace replaces
  its text, as one edit `u` takes back; another workspace has a buffer of
  its own. A buffer outside any workspace uses one editor-wide `*shell
  output*`. A refusal, a program not there or output past 16 MiB among
  them, is said as `<line>: ` and its sentence.
- **One run a workspace**: each runs under its workspace's job key, so a
  second `:!` there while one runs cancels the first, and one elsewhere is
  left alone. **`C-g` cancels it** (`keyboard-quit`, "Default bindings"):
  its child is killed, and the echo area says `<line>: interrupted`.
- **History**: each line run is kept in the project's history, newest
  first, each once, at most 100, so every worktree of a codebase offers the
  same lines; a buffer outside any workspace keeps one editor-wide history.
  The ex prompt's candidates are the history, then the bound ex names, so
  typing `!` lists the earlier lines and the minibuffer's keys choose one.

**`:{range}!cmd` filters the range's lines through the command**, in the
same directory, under the same time limit and job key as `:!`:

- **The child is fed the range's lines**, through the last one's line
  feed, with one line feed added when the buffer's last line has none, and
  then end of file.
- **Its output replaces them as one edit** that one `u` takes back, and
  the echo area says `<n> lines filtered`. When the range had no last line
  feed, one at the end of the output is dropped.
- **A status other than 0, or anything on standard error, changes
  nothing** and says `<line>: exit <n>: <first line of standard error>`.
- **A buffer edited while the child ran is left as it is**: the result is
  dropped, `<line>: dropped: the buffer changed while it ran`. The text's
  revision is the test: Vim, which blocks while the child runs, cannot be
  edited meanwhile.

Where `:!` differs from Vim: `:!!` and `%` in the command are not
expanded; output does not take over the screen, it goes to the echo area or
a buffer; and the time limit is the editor's.

**The ex line's editing keys are the minibuffer's.** It is a prompt, so it
is typed in the minibuffer's view, in the Vim state `minibuffer`, and
`<Backspace>`, `<ArrowLeft>`, `<ArrowRight>` and `C-u` edit it as they edit
any prompt ("The minibuffer"; pinned on both by `evilInsertChecks`).

**The ex line's candidates are the `:!` history of the asking buffer, then
the ex names that are bound** (built by the command loop's phase 14; "A
prompt's candidates", under "The minibuffer"; the history by the
shell-and-compile roadmap's phase 2).

- `ex` asks for its line with the asking buffer's `:!` lines, newest first
  (`Shell.history`), then the bound ex names as the prompt's
  candidates: each name once, in the order they were first bound. A
  command asks for them (`exNames`), and the loop answers from the
  registry as it is when the line is asked for.
- So while a name is typed the scene lists the names it matches, a key of
  the minibuffer chooses one, and accepting runs the chosen name. With the
  names that ship, `e` lists `e`, then `e!` and then `reload`.
- **The typed line is the pattern, whole.** A line with an argument
  matches no name, so nothing is listed, and accepting runs the line as
  typed. A name is completed; an argument is not.
- **Nothing is chosen unless a key chooses it**, so a typed name and the
  accept key run what was typed, as before: `r` and the accept key is the
  unknown name `r`, not `reload`.
- **`open-file` completes file names** (completion's phase 6), as Emacs's
  `find-file` under Doom's vertico does. The prompt starts with the asking
  buffer's directory as its text (`EditorState.directoryOf`: its file's
  directory, else its local workspace's root, else the working directory,
  written with `~` under the home, `TypedPath.directoryText`). It asks the
  sources of the category `file`, the shipped `files` source
  (`lean/Editor/Completion/Paths.lean`) by default, which answers later
  from a job that lists the one directory the text names through the job
  port's file request (`File.list`), asked again when the directory part
  changes (`Reask.beforeLast '/'`), so typing within one directory reads
  it once. Entries are ordered directories first, by name ignoring case,
  a directory's with a trailing `/`, annotated `directory` and partial; a
  name that starts with `.` is listed only once the last component typed
  starts with `.` (`Candidate.hiddenUntil`), from the same read. The
  `path` style matches the last component alone. `TAB` inserts a
  candidate and goes into a directory, and `RET` on a chosen directory
  goes into it. `~`, relative names and the restarts after `//` and `/~/`
  are read as Emacs reads them (`lean/Editor/TypedPath.lean`), in the
  listing, the candidates' text and the answer (`Files.resolve`); `~user`
  is not expanded. A directory that cannot be read lists nothing and the
  echo area says why (`files: cannot list <dir>: <why>`). A path with no
  file whose directory is there opens a new file's empty buffer on `RET`
  and says `new file <path>`; nothing is written until its first save. A
  path whose directory does not exist says `nothing is at the path` on
  `RET`, as before.

**An ex name is a binding to a command's name, held in the registry by
owner.**

- **A binding** (`Ex.Binding`) is the ex name, the name of the command it
  runs, and what the name takes after it (`Ex.Takes`): nothing, or text.
- **The registry has a table of them by owner** (`Registry.ex`), replaced
  as a set (`replaceEx`), and a lookup finds the latest entry of a name
  (`ex?`). So config's `w` runs in place of the compiled one until a
  reload drops it, as for a command. A reload replaces config's ex
  bindings and never the compiled ones. An ex binding is not a command,
  and a reload's report does not count it.
- **The invocation a line runs** (`Binding.invocation?`): with no
  argument, the command with no arguments; with an argument and a name
  that takes text, the command with the argument as its first argument, a
  string, which is where a prompt's answer goes; with an argument and a
  name that takes nothing, none, and the line is refused before anything
  runs.
- **Why a binding and not a second kind of program.** Every way a command
  comes to run names it: a key binding, a role, a prompt's continuation. A
  table of ex programs would be a second set of names for `show`, for the
  reload's report and for "registered twice", and a command an ex name
  runs could not be bound to a key. With a binding, the command a line
  runs is run by the loop like any command: one rollback, one scene, and
  its errors in the echo area under its own name.
- **Why a binding says what it takes.** Without it `w notes.txt` would run
  `save-buffer`, which ignores a string, and save the current file in
  silence. With it the ex line refuses the argument, for every command,
  and no command changes. It is data on the binding, so a later phase
  adds a kind of argument (a file, for completion) with no new mechanism.
- **Set aside: ex names as commands under a prefix** (`:w` registered as
  a command). It needs no table, and puts a second namespace inside the
  first: `show` would list them, and every lookup would build a string.

**The ex line is one command that asks and then runs the answer; the
command an ex name runs is a step of its own.**

- **`ex` asks for its line when it is given none**, as `open-file` asks
  for its path. With a string as its first argument it runs that line.
  With anything else first, or nothing, it asks with a prompt labelled
  `:`, whose continuation is `ex` itself. A key bound to it under the Vim
  scheme hands it a count and a register, so it asks. Handed `false` and
  then a string (`ExApi.asking`), it asks with that string already typed,
  which the Vim scheme's `!` relies on; `ex-api`'s contract holds every
  implementation to it. Where the prompt is
  refused, because one is open, it says so.
- **Running a line**: parse it; hand a bang line to `shell-command`, which
  runs after `ex` as a step of its own; ask which binding the name has; say
  `<name>: not an ex command` for none; say `<name>: takes no argument`
  for an argument the binding does not take; otherwise ask for the
  invocation to be run after this command.
- **A command asks two things of the loop for that**, each a state
  request ([lean-runtime.md](lean-runtime.md), "The editor API"). Which
  binding an ex name has (`exBinding`) is answered by the loop from the
  registry as it is at that step: a command is a program over the
  editor's port and cannot hold the registry. And that an invocation be
  run after it (`invoke`): the bound command is to be a step of its own,
  with its own write and its failure under its own name
  ([concurrency.md](concurrency.md), "Prompts").
- **So one accepted ex line is three steps**: the accept command, `ex`
  with the line, and the bound command, each with a scene. A name bound to
  a command nobody registered says `<command>: no such command`, by the
  loop's rule.
- **An ex command's error goes to the echo area as a command's does**,
  with no rule of its own: a refusal of the bound command is the loop's to
  say, under that command's name, and an unknown ex name is a message of
  `ex`, which ran to its end. The editor goes on.
- **Set aside: running the bound command inside `ex`.** It would be looked
  up before the step's write to a store was written back, and its failure
  would be said under `ex`'s name.

**The names that ship.**

| Ex name | Command | Takes | What it does |
|---|---|---|---|
| `w` | `save-buffer` | Nothing | Saves the buffer of the window the line was asked from |
| `w!` | `save-buffer`, with `true` first | Nothing | Saves it whatever the file on disk now is: "write mine over theirs" |
| `e` | `edit-file` | Text | Opens the path the rest of the line is. With no argument, reloads the window's file (`reload-buffer`), refused while the buffer has unsaved changes; on a buffer with no file it asks for a path, by `open-file`'s own rule |
| `e!` | `edit-file`, with `true` first | Text | As `e`, but with no argument the reload discards unsaved changes as one step `u` undoes: "take theirs" |
| `q` | `quit-buffer` | Nothing | Closes the window's buffer, refused for unsaved changes and for a save in flight; quits the editor when it is the last open buffer |
| `q!` | `quit-buffer`, with `true` first | Nothing | Closes the window's buffer, discarding its changes; on the last open buffer quits at once, discarding unsaved changes and not waiting for a save in flight: the way out of a quit that waits, in place of the system's force quit |
| `wq` | `save-and-quit` | Nothing | Saves, then closes the buffer once written; on the last open buffer, quits once the save has ended |
| `reload` | `reload-config` | Nothing | Reloads the config |
| `b` | `switch-buffer` | Text | Shows the buffer the rest of the line names, exactly or by the first match of the style of the category `buffer` (the fuzzy matcher's by default). With no argument, asks with the open buffers as candidates, by `switch-buffer`'s own rule |
| `ls` | `list-buffers` | Nothing | Shows the buffer list, a text view of the open buffers, most recently used first, with `+` for unsaved changes |
| `bd` | `close-buffer` | Text | Closes the buffer the rest of the line names, or the window's own: refused for a buffer of a file with unsaved changes and for a buffer with a save in flight, and every window that showed it shows the most recently used buffer left |
| `compile` | `compile` | Text | Runs the rest of the line as `/bin/sh -c` in the buffer's workspace, into its compilation buffer ("The compile mode, as built"); with no argument, asks for the line |
| `recompile` | `recompile` | Nothing | Reruns the workspace's last compiled line |
| `kill-compilation` | `kill-compilation` | Nothing | Kills the workspace's compilation in flight |
| `next-error` | `next-error` | Nothing | Visits the next location of the workspace's compilation |
| `previous-error` | `previous-error` | Nothing | Visits the previous location of the workspace's compilation |

Where they differ from Vim:

- **`q` does not refuse for a modified buffer with no file.** Such a
  buffer cannot be saved, and `:w !cmd` is not built, so the rule would
  leave no way to quit once anything was typed in the scratch buffer. It refuses
  while a buffer that holds a file has unsaved changes.
- **`q` closes the current buffer, not the current window, and quits
  only on the last buffer**, as Doom Emacs's evil `:q` does. `wq` saves
  and then closes the buffer once the file is written, and `q!` closes it
  discarding. Only when the buffer closed is the last open one do they go
  on to quit the editor, by the quit rule (`q`, `wq`) or at once,
  discarding (`q!`). Vim's `q` closes the current window and quits on the
  last; no shipped command splits a window, and `C-w q` (`window-quit`)
  is the window's. The close button, Command-Q and the system's quit run
  `quit` and still quit the whole editor.
- **Which buffers count as open**, for the last-buffer test, is
  `buffers-api`'s rule (`BuffersApi.counts`, `BuffersApi.isLast`;
  `packages/buffers-api/BuffersApi.lean`, "Which buffers count as open"):
  an open buffer counts when it holds a file, a new file an open made
  included. The scratch buffer, the buffer list, compilation and shell
  output, version control's views and the minibuffer's do not. A buffer
  is the last when no other open buffer counts. So `q` in the scratch
  buffer with a file's buffer open closes the scratch buffer, and `q` in
  the only file's buffer quits however many special buffers are open.
  It is Doom's "real buffer" rule as it applies here, where no command
  makes a buffer of the person's own with no file but the scratch, and the
  set the quit rule guards.
- **`q` on a buffer that is not the last refuses a save in flight**, as
  `bd` does, with `quit: <name> is being saved; try again when it is
  written`; on the last buffer it waits for the save, by the quit rule.
  Its refusal for unsaved changes is the quit rule's text on either.
- **`e` with no argument reloads as one edit.** Vim reads the current
  file again and loses the undo history; here the file's text comes in as
  one edit made from a line diff, so the cursor and the marks stay where
  the diff kept the text, and `u` takes the reload back. On a buffer with
  no file it asks for a path.
- **`e!`, `w!` and `q!` are names of their own**, bound with a fixed
  argument; only a leading `!` is parsed, as the shell's.
- **`qa` and `qa!` are not bound.** Config can bind them to the
  editor-wide quit: `exCommand "qa" "quit"` and
  `exCommand "qa!" "quit" (arguments := [.bool true])`.
- **`w` takes no file name.** Saving under another name is not built.
- **`reload` is no Vim command**, nor are `compile`, `recompile`,
  `kill-compilation`, `next-error` and `previous-error`, which are
  Emacs's; Vim's `:cnext` and `:cprevious` are not bound.
- **`b <pattern>` takes the first match**, by the style of the category
  `buffer` (the best fuzzy match by default), in the switch prompt's order.
  Vim refuses a pattern that matches more than one buffer.
- **`bd` never refuses a modified buffer with no file**, by `q`'s rule: it
  cannot be saved.
- **`bd` refuses a buffer with a save in flight**, until the save is
  delivered: the save may yet be refused, and the buffer then holds the
  only copy of the edits. `q` refuses it too on a buffer that is not the
  last, and on the last waits for the save.
- **The buffer left after the last `bd` is `scratch`**, empty and with no
  file, the name the initial buffer has. Vim calls it `[No Name]`.
- **A buffer's cursor is not given back.** A window shown a buffer again,
  by `b` or after a `bd`, has its cursor at the buffer's start; Vim gives
  back where the cursor last was in that buffer.

Pinned by `ModelTest.exLineChecks` (the parser, ranges and the binding),
`shellChecks` (`:!` on the models, in the workspaces of a main checkout,
a linked worktree and a directory in none), `ShellTest.Linked.shellChecks`
(over the real process service), `compileChecks` (`:compile` and the
compile mode on the models) and `ExTest.exPackageChecks` (the names
bound),
`registryChecks`, `setupChecks` and `reloadChecks` (ex bindings by owner,
from `setup`, and across an install), `exChecks` (the ex line and the
first names, `q!` among them, and `bufferCommandChecks` the last three, on the loop's driver over the editor's models and the model of
files, with the test scheme), `ExTest.Linked.exChecks` and
`ExTest.Linked.exScriptChecks` (through the headless host, with the real
elaborator and the library's file service), the fixture
`tests/headless/ex`, and the two process checks of the `ffi-test` task,
which run the executable on a real file.

## Running a command by name

`execute-command` (`lean/Editor/ExecuteCommand.lean`) asks `Command: ` for
the name of a registered command and runs the one accepted, as Emacs's
`M-x` does. It reaches a command that has neither a key nor an ex name,
such as `load-theme` in a config that binds nothing.

- **The candidates are every registered command's name**, compiled code's
  and config's, `execute-command` itself and the minibuffer's own commands
  among them, each once: compiled ones first, then config's, in the order
  they were first registered (`Registry.names`). They come from the
  completion source `commands` (`ExecuteCommand.source`) of the category
  `command`, over the registry question `commandNames`, which the loop answers
  from the registry as it is for the step that asks
  (`Loop.Registered.commandNames`, filled by `Registry.registered`). So a
  reload that drops one of config's commands drops it from the next
  prompt; nothing is kept across a reload. Hiding some commands would
  need a command attribute that does not exist.
- **Each candidate is annotated with its keys** (built,
  `ExecuteCommand.annotation`): the key bindings the scheme reaches in the
  asking view, in its state then (the registry question `keyBindings`), whose
  command is the candidate's, each written as a key string and joined by
  `, ` in listing order, then two spaces and the first description among
  them. The default config's `open-file` shows `SPC ., SPC f f  Find
  file`; a command no key reaches has none. The display aligns it in its
  column. The same reverse question `Keymap.keysFor` answers of one keymap
  is asked of the scheme's reachable list instead, so tiers, shadowing and
  which command a Vim binding runs are the walk's, and a shadowed key is
  never shown. The text stays the name, so resolution is unchanged.
- **Accepting runs the command as a key bound to it would**, with
  `invoke`: a step of its own after the prompt's, with the window then
  focused, its store write written back and its failure said under its
  own name. It is given no argument, so a command that asks for its own
  (`load-theme`, `ex`, `switch-buffer`, `open-file`) asks in turn. An
  accepted name is three steps, as an accepted ex line is: the accept,
  `execute-command` with the name, and the named command.
- **The answer is resolved as it was listed**, the rule `switch-buffer`
  and `tab-switch` follow: a name registered exactly is run; otherwise the
  first command the style chosen for `command` lists for the text, so
  accepting a typed fragment with nothing chosen runs the top of the list
  shown. A text nothing matches is said,
  ``execute-command: no command matches `<text>` ``, and nothing runs. An
  empty or blank answer runs nothing and says nothing, as the ex line's
  empty line does.
- **It hard-codes no matching.** Config adds candidates by registering a
  source in `command`, replaces them by registering one under `commands`,
  chooses how they are searched and ordered with
  `useStyleFor "command" …` (fuzzy by default), and how they are shown
  with `useDisplayFor`. Recent-first ordering would be such a source or
  style.
- **Keys**: the Vim scheme binds no key to it (the owner, 2026-11-17). The
  default config binds `SPC :` to it, described `Execute command` ("Extending
  from config").

Pinned by `ModelTest.executeCommandChecks` (the prompt, its candidates and
their annotations, the resolution, a refusal, and a fake style deciding
the order, on the loop's driver over the editor's models),
`dispatchStateChecks` and `registryChecks` (the names the loop is told),
the source's contract on the kit's runner (in `executeCommandChecks`, as
`Editor.Test.sourceHolds`), the headless fixture
`tests/headless/command-prompt` (config's commands listed under its own
style, a command config binds to `SPC f f` shown with `SPC f f`, and
`load-theme` run through the prompt, on the default editor),
`ExecuteCommandTest.executeCommandPackageChecks` (registered by the
package, with its source in `command`) and the headless fixture `tests/headless/default-config`
(`SPC :` under the default config).

## Searching the bindings

`search-bindings` (`lean/Editor/BindingSearch.lean`) asks `Binding: ` for
one of the key bindings reachable in the asking view and runs the one
accepted as its key would, as Embark's `embark-bindings` and Doom's
`SPC h b b` do.

- **What is listed**: every key sequence the walk reaches from rest in
  the view's current state whose binding runs a command by name
  (`InputScheme.keyBindings`, over `Keymap.reachableOver` of the walk's
  own tiers; "What the walk reaches"). A shadowed default binding, and one
  under a shorter bound sequence, are not listed. A Vim part of speech
  (motion, operator, text object, the register prefix, `.`) runs nothing
  alone and has no command to show, so it is not listed, nor is a
  sequence that begins with a count digit.
- **How it reaches the command**: the registry question `keyBindings view`
  (`RegistryRequest`, `Editor/Command/Registry.lean`),
  answered by the loop per step (`Loop.Registered.keyBindings`, filled by
  `Loop.keyBindingsIn` at each of `Loop.run`'s four call sites), in the
  scheme's state the step's report is computed from. It is a function, so
  nothing is listed for a step whose command does not ask. A command a job
  runs is answered none. The prompt's sources are asked once, when it
  opens, in the asking view, so after `SPC ?` the list is normal state's.
- **What a candidate shows**: its text is `<keys>  <command>`, the keys as
  a key string, two spaces and the command's name (`SPC f f  open-file`),
  which is what the style matches and what accepting gives; its
  annotation is the binding's description, which the display aligns; its
  kind is `binding`. Every listed sequence is apart, so every text is.
- **The answer is resolved as it was listed**, the rule `execute-command`
  follows: an exact text wins, else the first binding the style chosen for
  `binding` lists for the text, else
  ``search-bindings: no binding matches `<text>` ``. An empty or blank
  answer runs nothing and says nothing.
- **Accepting runs the binding as its key would.** It invokes the
  reserved keys invocation of its keys (`InputScheme.keysInvocation`), and
  the loop feeds them to the scheme from rest (`Loop.pressed`). So the
  invocation is the scheme's own (under Vim, no count and no register,
  since none was typed), the command is told the binding's keys, and the
  scheme's state changes as the key changes it: `i` accepted enters
  insert state, and a visual state's run table applies. Invoking the
  command by name would do none of this, and would give a Vim-bound
  command no arguments where its key gives two. Keys that no longer
  complete anything, after a reload between listing and accepting, are
  said, `<keys>: not bound`.
- **It hard-codes no matching.** The prompt asks for the sources of the
  category `binding`, with `BindingSearch.source` (`bindings`) as its
  default, so config chooses the style (`useStyleFor "binding" …`), the
  display, and extra or replacement sources.
- **Judgement calls.** Only bindings that run a command are listed. The
  description is the annotation, which styles do not see, so it is not
  searched; making it searchable would mean moving it into the text.
  Accepting feeds the keys rather than invoking the command by name.
- **Keys**: the Vim scheme binds no key to it. The default config binds
  `SPC ?`, described `Search bindings` ("Extending from config").

Pinned by `ModelTest.keymapChecks` (`reachableOver`),
`keyBindingsContractChecks` and the contract over every scheme
(`keyBindingsWalk`), `vimKeyBindingChecks` (what the Vim scheme lists),
`pressedChecks` and `evilInsertChecks` (the reserved keys invocation,
under the test scheme and a scheme written in the test, and under the Vim
scheme), `bindingSearchChecks` (the prompt, its candidates,
accepting, resolution, a refusal and a fake style, on the loop's driver),
`dispatchStateChecks` and `stateRequestChecks` (the request),
the source's contract on the kit's runner (in `bindingSearchChecks`, as
`Editor.Test.sourceHolds`), the headless fixture
`tests/headless/binding-search` (a config binding listed with its keys
and description, and accepting it runs its command, on the default
editor) and the headless fixture `tests/headless/default-config` (`SPC ?`
under the default config).

## Extending from config

- Config registers modes, commands, vocabulary and bindings from `setup`,
  tagged with their owner, as [lean-runtime.md](lean-runtime.md) describes
  for bindings and subscriptions. A reload replaces everything an owner
  registered.
- A binding's keys are written as a key string, which `Key.parse` reads:
  an ordinary function, built, that gives the keys or a refusal that names
  the stroke it could not read.
- Built: `setup` binds a key sequence to a command name with
  `bindKey "C-x C-s" "save"` (`lean/Editor/Setup.lean`). It is refused with
  the parser's message for a string that is not keys, and with its own for
  one that names none; a `setup` that binds one sequence twice is rejected,
  as one that registers a command name twice is. A binding to a name that
  is not registered is accepted: the name is looked up when the key runs.
  It is `bindKey` and not `bind`, which would shadow the monad's `bind` for
  config, which opens `Editor`.
- Built: the leader and the localleader from config. A binding's key
  string may be written with `<leader>` and `<localleader>`
  (`bindKey "<leader> f f" "find"`, "Key strings" below), and `setup` may
  set the keys they stand for with `leaderKey "\\"` and
  `localLeaderKey "<leader> m"`, in place of the scheme's (`SPC` and
  `<leader> m` under the Vim scheme). Each may be set once in a `setup`; a
  leader of no keys or written with a placeholder is refused, and so is a
  localleader of no keys or written with `<localleader>`.
  - **The placeholders are expanded against the leaders in force** when
    the registry makes its keymaps (`Registry.keymap`), which are config's
    or the scheme's, and the registry's change only at an install. So the
    order of the calls inside `setup` does not matter, and a reload with a
    new leader moves every binding written with it and every mode's
    suffix, which is under the localleader. The binding is held as
    written (`KeyBinding.keys : List Key.Stroke`), and a keymap only ever
    holds expanded chords: `Key`, the walk and `Keymap.walk_unbound` know
    of no placeholder, as Vim's own `<Leader>` is replaced when the
    mapping is defined. Changing the leader without a reload is not a goal.
  - **A binding under the leader or the localleader is kept out of insert
    state** by the rule a mode's keys follow ("Which keymaps a key is
    looked up in"), read off its expanded keys, so `SPC` is a space where
    typing is text however the binding was written.
  - **`bindKey … (states := [.insert])` says the scheme's states a binding
    holds in** (`SchemeState`, whose Vim constants are `.normal`,
    `.insert`, `.visual`, `.visualLine` and `.minibuffer`). Given states,
    they replace the leader rule for that binding.
  - **Two bindings of one sequence are refused, however each is written
    and whatever states each names.** The check reads the expanded keys,
    against the leaders in force when the config is built: the ones it
    sets, else the scheme's (`Registrations.problemUnder?`, which
    `Config.build` asks under the host's scheme). So under the Vim scheme
    `<leader> f` with `SPC f`, `<localleader> x` with `<leader> m x`, and
    `<leader> f` with a literal `C-x f` under `leaderKey "C-x"` are each
    refused, with a message that names the keys and both ways they were
    written. Bindings given states apart are no exception: the registry's
    keymap holds a sequence once (`Registry.keymap`, `Keymap.ofList`), so
    the later binding would hide the earlier in every state, not only in
    its own. A sequence bound in some states and something else in others
    is not built.
  - **`bindKey … (category := some "workspace-file")` binds a key in one
    prompt category's keymap**, which holds in the minibuffer of a prompt
    of that category alone, ahead of every other keymap there ("Active
    keymaps"). The duplicate rule is per category: a sequence may be bound
    globally and in a category, or in two categories, and twice in one
    category is refused naming it (`keysWrittenTwiceIn`,
    `keysBoundTwiceIn`). Config's binding of a sequence in a category is
    over compiled code's there, so config can rebind the escape key or
    add another, and a config binding of another key to
    `find-file-in-another-workspace` in `workspace-file` steps out as
    `C-x C-d` does.
  - **Deferred**: a key that reaches the leader from insert state, as
    general.el's `:non-normal-prefix` does.
- Built: labels for the key hints from config. `bindKey "<leader> f f"
  "find" (desc := "Find file")` describes the binding, and `prefixName
  "<leader> f" "file"` names the prefix. Labels are on bindings, not on
  commands (the owner, 2026-11-17).
  - **Both follow the leaders in force.** The description rides on the
    binding (`KeyBinding.desc`) and is put on the registry's keymap with
    it. The name is held by its keys as written (`PrefixName`, by owner)
    and expanded when it is looked up (`Registry.prefixName?`), so a reload
    with a new leader moves it with the bindings.
  - **A reload replaces both**, as it replaces the bindings
    (`Registry.replacePrefixNames` at install): a config that no longer
    names a prefix leaves it unnamed.
  - **Refusals**: `prefixName` refuses a key string that is not keys, with
    the parser's reason, and one that names no keys (`prefixNamedNoKeys`).
    One prefix named twice is refused as written (`prefixNamedTwice`) and
    as expanded under the scheme's leaders (`prefixNamedTwiceAs`, by
    `Registrations.problemUnder?`), as two bindings of one sequence are.
- Built: the default config, `config/default`, which `mise run install`
  puts in `~/.config/leanmacs` when none is there. The Vim scheme itself
  binds nothing under the leader; the starter map is config's (the owner,
  2026-11-17).
  - **The map is `leaderMap`** in the config file `Config/Leader.lean`,
    apart from `setup` in the root, `init.lean`, which imports that file
    and calls it. The editor runs only the root's `setup`, so to use the
    map in a config of one's own, copy `Config/Leader.lean` into it, write
    `import Config.Leader` in its `init.lean` and call `leaderMap` from
    that `setup`.
  - **The keys follow Doom Emacs's `SPC`**, each with a `desc` and each
    prefix named: `SPC .` and `SPC ,` find a file and switch buffer;
    `SPC :` executes a command by name ("Running a command by name");
    `SPC ?` searches the bindings ("Searching the bindings");
    `SPC SPC` finds a file in the buffer's workspace; `SPC p` project
    (`p f` find a file in the workspace, `p p` switch project: pick a
    remembered project and find a file in its most recently used
    workspace, `p w` switch workspace: pick another workspace of the
    project and find a file in it); `SPC s`
    search (`s p` searches the workspace's files for a pattern, as `SPC /`
    does) and `SPC *` searches them for the word under the cursor, into an
    editable excerpt buffer (`project-search`, `project-search-symbol`;
    [text-and-display.md](text-and-display.md), "As built: the search
    results buffer");
    `SPC k` working set (`k a` adds the selection to a named set, `k o`
    opens one, as `SPC RET` does, as an excerpt buffer of its ranges;
    [review-and-navigation.md](review-and-navigation.md), "Working
    sets");
    `SPC r` run (`r c` asks for the workspace's run command and runs it,
    `r r` reruns it from any buffer of the workspace, `r k` kills it, into
    the `*run*` panel docked at the bottom edge, "The compile mode, as
    built", "The run panel"); the default config also chooses a layout with
    a bottom edge, `layout (.edge .bottom 30 Layout.default)`, where the
    panel docks (`config/default/init.lean`);
    `SPC c` code (`c d` floats every diagnostic at the cursor in full,
    beside it, and `c x` lists the workspace's diagnostics in
    `*diagnostics*`: the opt-in package `lsp`'s `diagnostic-show` and
    `diagnostics-list`, which an editor without `lsp` answers
    `<name>: no such command`;
    [language-servers.md](language-servers.md), "Diagnostics shown, as
    built" and "Getting to diagnostics, as built");
    `SPC g` git, the default package `version-control`'s commands that
    act on the focused buffer's workspace (`g g` the status buffer, whose
    localleader keys stage, commit, fetch, pull, push, branch and stash;
    `g c` commit; `g l` log; `g B` the file's blame; `g w` worktrees;
    `g s` and `g u` stage and unstage the hunk at the cursor; `g r` review
    the branch's change, `g R` the change since the last review;
    [version-control.md](version-control.md)). The fetch, pull, push,
    branch and stash transients stay on the status buffer's localleader:
    they read the status buffer's record of the upstream and branches;
    `SPC f` file (`f f` open, `f s` save); `SPC b` buffer (`b`, `i`, `k`,
    `d`, `s`, `r`); `SPC w` window, Vim's `C-w` keys with `n`, `p`, `c`
    and `w` given back their window meanings; `SPC TAB` tab, Doom's
    workspace keys (`.`, `n`, `d`, `r`, `]`, `[`, `1`–`9`), not `SPC t`,
    which is Doom's toggle; and `SPC h t` load theme. Departures from
    Doom: `SPC w o` is `window-only`, as evil's map has it, and this
    editor's layout commands (`z`, `m`, `M`, `,`, `.`, `H J K L`, `F`) sit
    on the letters `C-w` gives them. Keys with no registered command are
    left out. `Config/Leader.lean` holds the full list. Doom labels `SPC :` `M-x`; here it is
    `Execute command`, since a Vim-first editor has no `M-x`. Doom's
    "project" is the repository and its `SPC SPC` and `SPC p f` read
    "Find file in project"; here the finder searches one workspace
    (worktree) of the project, so they read "Find file in workspace".
    `SPC p p` is Doom's "Switch project", over the remembered projects
    (`project-switch`), and moving between the workspaces of one project,
    which Doom has no key for, is `SPC p w`, "Switch workspace"; for the
    same reason
    Doom's `SPC s p`, `SPC /` and `SPC *` ("Search project", "Search
    symbol in project") read "Search workspace" and "Search symbol in
    workspace". `SPC k` (working set: `k a` adds the selection to a
    named set, `k o` opens one) is a prefix Doom leaves free, its letter
    for "keep"; Doom's `SPC RET` is "Jump to bookmark" (`bookmark-jump`),
    the nearest thing it has to a named, kept collection of places, so it
    opens a working set here (checked against Doom's
    `modules/config/default/+evil-bindings.el`, which binds no `SPC k`).
    `SPC r` (run) is a prefix of this editor's own, for the run panel
    (the lsp-diagnostics-runner roadmap's phase 1), not Doom's. `SPC c`
    is Doom's code prefix, and `SPC c d` its key in the sketch of the
    roadmap's phase 6 (Doom's own `SPC c d` jumps to a definition, and
    `SPC c x` lists errors, as it does here). Where `lsp` is installed it
    also binds `<Escape>` in normal state to `lsp-float-close`, as Doom's
    `doom/escape` closes popups; with no float open the key does what any
    invocation does, clearing the echo area. And it binds `]d`, `[d`, `]e`
    and `[e` itself, to its four motions to a diagnostic, as motion keys
    (`bindMotion`), which hold where typing is not text and take a count
    and an operator ("Vocabulary", "Registering a motion from `setup`").
  - **Pinned** by `ConfigTest.defaultConfigChecks`: a reload installs it
    with no diagnostic, `SPC f f` asks for a path to open and, once that
    is cancelled, `SPC :` opens the command prompt and, once that is
    cancelled, `SPC ?` opens the binding search; `SPC p f` and, once that
    is cancelled, `SPC SPC` open the workspace finder and, once that is
    cancelled, `SPC p p` runs `project-switch` and `SPC p w`
    `find-file-in-project`; every binding names a
    registered command, `<leader> :`, `<leader> ?`, `<leader> SPC`,
    `<leader> p f`, `<leader> p p`, `<leader> p w`, `<leader> p b`, `<leader> s p`, `<leader> /` and
    `<leader> *`, `<leader> k a`, `<leader> k o`, `<leader> RET`,
    `<leader> r r`, `<leader> r c` and `<leader> r k`, and the opt-in
    `<leader> c d` and `<leader> c x` (`ConfigTest.optInPackageCommands`), among
    them with their descriptions; `SPC k o` runs `working-set-open`; and
    every prefix under the leader has a name, `SPC p` named `project`,
    `SPC s` `search`, `SPC k` `working set`, `SPC r` `run` and `SPC c`
    `code`. That the
    default config's `<leader> r r` reruns the run line into the docked
    panel is `CompileTest.runHostChecks`', through a host handed the
    default config.
- Built: completion at point from config ("Completion at point").
  `defineAtPoint` registers an at-point source by its name, and config's of
  a shipped name replaces it, so `defineAtPoint (Completion.AtPoint.words
  (pause := 100))` tunes the shipped `words`; `useAtPoint name` has every
  buffer ask it, and `useAtPointIn mode name` the buffers of a mode and of
  the modes derived from it, before the mode's own list. A name nobody
  registered is said at install (`at-point:`); a `setup` that defines one
  name twice is refused (`atPointTwice`).
  `atPointPlacement .minibuffer` lists a session in the minibuffer's place,
  as a prompt is listed, in place of the float at the region's start;
  choosing it twice is refused, and a package may not choose it.
  `atPointDocumentation false` shows a session's list alone, with no
  documentation float beside it; a config that chooses none shows it.
  Choosing it twice is refused, and a package may not choose it.
- Built: `setup` defines a mode with `defineMode { name := "listing", roles
  := [(Role.nextItem, "listing-next")], locals := [("x", "listing-run")] }`.
  A `setup` that defines a mode name twice, or a mode with a problem
  (`Mode.problems`), is rejected with a message that names the mode and the
  problem. A reload replaces config's modes and never the compiled ones.
- Built: `setup` registers a command that is given what it was called with,
  `commandWith "greet" fun call => …` (`lean/Editor/Setup.lean`), beside
  `command`, which is told nothing of its call, as `jobWith` is beside
  `job`. The call holds the window the command acts on, the invocation's
  arguments and its keys (`lean/Editor/Command/Call.lean`), so a command
  of config's reads a count, and can be the command a prompt names, which
  receives the answer as its first argument. Both kinds are commands under
  one set of names: a name registered twice is refused whichever the two
  are.
- Built: `setup` binds an ex name to a command's name with
  `exCommand "greet" "greet-named" (takes := .text)`
  (`lean/Editor/Setup.lean`; "The ex command line"). By default the name
  takes nothing. The command's name is looked up when the line is run, as
  a key binding's is. A name the ex line would not read back as itself is
  refused (one that is empty, holds white space, or starts with `!`, `%`,
  `.`, `$`, `,` or a digit), and a
  `setup` that binds one ex name twice is rejected. A reload replaces
  config's ex bindings and never the compiled ones.
- Built: the window commands in every state, with one line that binds the
  Vim scheme's own `C-w` tables (`Vim.Default.windowKeys` and
  `Vim.Default.tabKeys`, a key string and a command name each):
  `for (keys, name) in Vim.Default.windowKeys ++ Vim.Default.tabKeys do
  bindKey keys name`. That is `edmacs`'s layout, tabs included. A `bindKey` binding holds
  in every Vim state, and its `C-w` prefix shadows insert state's own
  `C-w`, the word delete ("Which keymaps a key is looked up in"), so `C-w l`
  focuses the window on the right without leaving insert state. A config
  that binds nothing under `C-w` keeps Vim's word delete. No switch is
  needed: which of the two insert state's `C-w` does is a matter of the
  bindings a config defines (window management's phase 2).
- Built: edges and display rules (window management's phase 3). `setup`
  wraps a layout in edges with `layout (.edge .left 25 Layout.default)`,
  each edge giving the windows docked at its side a strip of its size in
  percent; an edge above 100 percent, or a side given twice, is refused.
  `setup` adds display rules, in order, with `displayRule`, such as
  `displayRule { mode := some "notes", target := .edge .left }`: where a
  buffer a command makes is shown, matched on its modes, its name and the
  command that opened it ([text-and-display.md](text-and-display.md),
  "Views as built"). A config command shows a buffer it made with
  `BufferId.display buffer view "its-name"`, adding `(focus := false)` to
  leave the focus where it is when no rule matches, as compile does. A
  rule whose target does not
  exist under the layout config chose, an edge the layout lacks, is left
  out at install, and the echo area says so,
  `reload: display rule 1 is left out: the layout has no right edge`, as an
  unknown theme is said; the rest of the config is installed.
- Built: tabs (window management's phase 5). `setup` chooses when the tab
  bar is shown with `tabBar .never`, `tabBar .always`, or none for while
  there are two tabs or more; choosing it twice is refused. A display rule
  may send a buffer to a new tab with `target := .newTab`, brought into
  view when the rule's `focus` says so and opened behind it otherwise. The
  tab commands with no default key are bound by name:
  `bindKey "C-c r" "tab-rename"`, `bindKey "C-c m" "tab-move-right"`.
  Config's `layout` rearranges the tab in view when a reload changes it,
  and is the layout a new tab takes.
- Built: the float target (window management's phase 4). A rule may send
  a buffer to a new float centred in the frame, with `target := .float`,
  of 60 by 50 percent of the tiled area; `.float { width := 80, height :=
  70 }` sets its share, and `.float (pinned := true)` pins it. A rule's
  float is transient unless it is pinned: with the rule's `focus`, true by
  default, the buffer opens focused in a popup that closes when the focus
  leaves it. A config command opens a float itself with
  `BufferId.float buffer at share pinned focus`, `at` being `.frame`,
  `.window view` or `.position view offset`, beside a byte offset of that
  window's buffer ([text-and-display.md](text-and-display.md), "Views as
  built").
- Built: `setup` defines a language with `defineLanguage`
  (`lean/Editor/Setup.lean`; "Languages and the code mode"). One of a
  shipped language's name replaces it whole; config's entries are matched
  before the shipped ones. A `setup` that defines a language name twice,
  or a pattern that is empty or holds `/`, is rejected. A reload's
  languages hold from the next file opened.
- A key-string macro (`kbd "C-x C-s"`) could parse at elaboration time, so
  a mistyped key is an error in config before it runs. It is not built. See
  the open questions for its cost.

### Key strings

Strokes are separated by spaces. A stroke is modifier prefixes, then a key:

| Written | Is |
|---|---|
| `C-`, `M-`, `s-`, `S-` before a key | Control, alt, super and shift held |
| One character: `x`, `A`, `-`, `<` | The key of that character |
| `<Name>`: `<Escape>`, `<ArrowLeft>` | The named key of that W3C `key` value, as the event's key names it |
| `RET`, `ESC`, `TAB` | `<Enter>`, `<Escape>`, `<Tab>` |
| `SPC` | The space character, the W3C `key` value of the space bar |
| `<leader>` | The leader in force, which only a key binding expands |
| `<localleader>` | The localleader in force, which only a key binding expands |

- A prefix is one only while something follows its `-`: `-` is the minus
  key, and `C--` is control with it.
- `<leader>` and `<localleader>` are lowercase and exact, and read before
  a name is tried, so `<Leader>` is still the named key `Leader`. A
  modifier prefix on one (`C-<leader>`) is refused. `Key.parseStrokes`
  reads a string as strokes (`Key.Stroke`: a key, or a placeholder),
  `Key.expand` puts the leaders' keys in their place, and `Key.parse text
  (some leaders)` is the two together. Read with no leaders, as every
  caller but a key binding reads one, a string with a placeholder is
  refused: a mode's suffix written with `<leader>` is reported as not keys.
- `S-` before a character is refused. A shifted character is written as
  itself, and a chord carries no shift on a character, so the prefix would
  be dropped without a word.
- What `Key.parse` gives is in chord form. `Key.notation` and
  `Key.notations` write chords back, for the scene's pending text: the
  inverse of `Key.parse` on chords of one character or a named key. A dead
  key and an unidentified one are written `<Dead>` and `<Unidentified>`,
  which do not read back as them.

## Testing

Tests follow the pipeline. Most need no fake.

What is built is checked by the model tests (`lean/ModelTest.lean` and
`lean/ModelTest/`, under `lake test`, with no Rust library):
`keymapChecks`, `keyNotationChecks`, `invocationChecks`, `schemeChecks` on
the test scheme, and `schemeContractChecks`. They are checks that the test
driver runs, each with a name it prints when it fails and each written to
fail first, as the rest of the model tests are, and not `#guard`s.

The Vim scheme is checked the same way, by six lists:

| List | Checks |
|---|---|
| `vimEditChecks` | What an edit compiles to, the layout of each kind of invocation, and what an edit says of itself |
| `vimRegistryChecks` | The registry of Vim states: looking a state up, and registering one |
| `vimGrammarChecks` | Which keymaps a key is looked up in; moves, operators and their targets, the doubled operator, counts, registers, resets, and the pending keys |
| `vimStateChecks` | Which Vim state a view is in and how one is entered; what the scheme reports of a view in a state; typed text; an operator over the selection; the last change; the state the minibuffer's view is put in when the scheme is told of it, and what the notice keeps |
| `vimDefaultChecks` | The default states and bindings, through what each default key parses to and what the scheme reports after it, the minibuffer's state among them; that each editing key of insert state runs a command of its own and keeps the view in insert state and the last change; that `<Backspace>`, `RET` and `TAB` are kept in the session's recording and that an arrow key restarts the last change as `i` once something is typed after it; the minibuffer state's `<ArrowLeft>`, `<ArrowRight>` and `C-u`; and that every command name of the insert and minibuffer tables is registered |
| `vimContractChecks` | The scheme contract holds of the Vim scheme, over the checks' registry and over the default states, and is reported for a registry that names no state for the minibuffer |

- **The grammar's checks run on a registry and keymaps written in the
  test** (`vimStates`), and name no default binding. The defaults have
  their own list, which observes them through `Vim.parse` and restates no
  table.
- **The contract's unbound key is a named key** (`<F12>`): after the
  register prefix every key that prints names a register. Given a key that
  prints, the contract reports that the scheme does not reset, and a check
  holds it to that.
- **A state record is compared by its fields**: it holds keymaps and has no
  equality. The scheme's state is compared whole, at its own type.
- **The Vim checks' contract runs on a role table, leader and localleader
  written in the test** (`vimModeKeys`), so no grammar check names a
  default.

Evil is checked on the editor's models, by four lists. This is where Vim
keys are pressed against a text:

| List | Checks |
|---|---|
| `evilRestChecks` | Where a cursor rests under each rule, from every position of a few small texts, on the text model; the rule a report gives |
| `evilMotionChecks` | Each motion's key, with and without a count, in a text with the cursor written into it ("Keys against the model"); the wanted column, by keys and by a command that calls the move command twice; the display column `j` and `k` aim for, by rows of Vim's results with a tab and with wide characters (`displayColumnRows`), in a frame of 0 by 0, and by what `down` asks of the ports; a motion written in a check that asks the display; a sweep of every motion of the table from every resting position; that every default motion key has an entry; `H`, `M`, `L`, `gj` and `gk` in views of a few rows, scrolled, with the scroll margin, over wrapped lines and a fold, and in a frame of no height |
| `evilStateChecks` | `v`, `V` and `<Escape>`: the selection the scene shows, its shape and what it covers; the scene's cursor and status field in each state; and, by `Evil.enter` called with a report written by hand, a state that keeps both ends entered from an exclusive selection, which no default key does: where the anchor rests, and that the head steps back |
| `evilInsertChecks` | `i a I A`, typed text and `<Escape>`; that a session is one step of the history, by an undo request; `<Backspace>`, `RET` (in a buffer of each line ending), `TAB` and the four arrow keys in insert state, by rows of Vim's results, and that an arrow key that moves starts a new step and one that fails does not; a key typed into a prompt; `<Backspace>`, `<ArrowLeft>`, `<ArrowRight>` and `C-u` in a prompt, each in the minibuffer and on the ex line; a committed text in normal state and in a session |

- **The first runs on the text model alone; the other three on the loop's
  driver over the editor's models** (`Loop.Driver`), under the Vim scheme
  that ships with the commands compiled code registers for evil.
- **What the loop does with a scheme's report is checked apart, with no
  Vim key**: `loopChecks` (the scene), `dispatchReportChecks` (what a
  command is told), `dispatchUndoChecks` (insert sessions) and
  `commitChecks` (a committed text) run a scheme written in the test,
  whose report a key's invocation switches, and commands written in the
  test.
- **No evil command adds a request to a port**, so there is no new model
  and no new contract. That the motion primitives agree between the model
  and the library is the text contract's.
- **The wiring is one fixture on the executable**, against the real
  library (`tests/headless/evil-script`): with no config, `i`, typed
  text, `<Escape>` and `0`.

Scrolling is checked by two lists, three cases and one fixture (built by
the command loop's phase 15):

| List | Checks |
|---|---|
| `scrollChecks` | On the display model alone, with a view's anchor and cursor as offsets: the follow policy (which anchors are kept, how far one moves, a wrapped line's last row, the margin, swept from every row and every position, and what it costs in requests), and the anchors a scroll by rows and a scroll to the cursor's row place |
| `viewChecks` | On the loop's driver over the editor's models, under the test scheme with the kit's editing keys (`Editor.Test.Editing`), in frames a few rows tall: a view follows its cursor after a move, a resize and an edit through another window; the margin after every move of the kit's editing keys; a failed command and a view whose selection marker was given up; and what following costs |
| `evilScrollChecks` | On the same driver under the Vim scheme that ships with evil's commands: the margin after every motion of the vocabulary; `C-d`, `C-u`, `C-f` and `C-b`, by key, at the text's two ends, with a count, in a visual state and stopped by the interrupt; `C-e` and `C-y`; and `z t`, `z z`, `z b`, `z RET`, `z .` and `z -` |

- **A check asks the model and restates no layout.** What a view shows is
  read by asking the display model for the rows of the scene's view from
  its anchor, and the cursor's row the same way. The texts are lines
  shorter than their view, and the one text the display contract's own
  cases wrap.
- **The keys through the grammar** are in `vimDefaultChecks`: each scroll
  key runs a command of its own that changes no text and enters no state,
  in normal state and the two visual states; an operator's key before one
  is dropped; `z` is a prefix there, and text where typing is text.
- **No request was added to a port.** The three operations of the API
  that reach the library, and the loop's follow, have cases in
  `lean/Editor/Api/Cases.lean`, played on the models and on the real text
  binding with the recorder as the display.
- **The wiring on the executable** is the fixture `tests/headless/view`,
  a process check of the `ffi-test` task on a file of 120 lines in a
  temporary directory: with no config, in a frame the script sizes,
  `100j` is followed, and `C-u`, `C-f`, `z t`, `z b` and a resize each
  print the scroll anchor and the selection worked out by hand in the
  script's comments ([the gate](../dev-practices/the-gate.md)).

Modes are checked on the test scheme, by four lists in the model tests and
one in `config-test`. Each check reads the role's keys and the leaders from
the test scheme (`InputScheme.roleKey`, `InputScheme.leaders`), so none
names a scheme's key:

| List | Checks |
|---|---|
| `modeRecordChecks` | The registered roles; the keymaps a mode makes for a scheme (a role at the scheme's key, a suffix under the localleader, the scheme's or the one it is given, a role the scheme has no key for, the mode's hand-tuned keys for the scheme's name ahead of both, none for another name or a nameless scheme); what `Mode.check` reports, each problem and none, a tuned key unreadable or tuned twice for one scheme among them |
| `modeRegistryChecks` | A mode's lineage, a cycle and a missing parent; the order of the active keymaps; a mode name no mode is registered under; a view with no window |
| `modeDispatchChecks` | On the editor's models, through the loop: a major mode's role runs its command in a view of its buffer and the global binding elsewhere; a minor mode's wins; a derived mode falls to its parent; the localleader then a suffix |
| `modeEnterChecks` | On the editor's models: the on-enter action runs once, with the view, when the mode becomes the major mode; a derived mode's lineage root first; a refusal runs nothing |
| `highlightFaceChecks`, `highlightEnterChecks` | The capture-to-face rule, pure; and, on the editor's models through the loop, a tree that names no highlights query asking for nothing but a detach and said, a mode with a syntax tree attaching and highlighting its text in the faces the rule gives, its own query, a refusal in the echo area with the mode set and the text detached, a mode before drawn no more, a parent's syntax tree, and the text detached when a mode with none replaces it; then its injections and a language for the model's grammar, its text objects and indents queries kept, and a refusal of one of those steps said and stopping it alone |
| `languageMatchChecks`, `languageOpenChecks` | The language rule, pure: by extension, an exact base name over an extension, config's entry over a shipped one and the earlier over the later, no match, `Language.over` and the registry's table, and the shipped table; and, on the loop's driver over the editor's models, a `.json` and a `.rs` file opened into `code` with their language and highlighted, a file of no language opened as before, one already open asking nothing more, a config mode with its own tree winning, and config's entry of a language's name used |
| `FilesTest.Linked.languageChecks` | Through the headless host, the real elaborator and the real syntax binding: a `.rs`, a `.json` and a `.md` file opened into `code` and highlighted with the queries read from their grammar's directory (the test grammars, which the host declares), a file of no language asking the syntax tree port nothing, and config's `rust` with its own highlights query used in place of the directory's |
| `treeObjectRuleChecks` | The syntax tree's text-object rule (`Evil.TreeObjects.choose`), pure, over hand-built rows: the smallest node first, a count, a node no bigger than a wider selection passed over, the inside as the longest inner row within, no inside, and no node round the cursor |
| `indentRuleChecks`, `indentLevelChecks` | The indent rule (`Indent.rule`), pure, over hand-built rows; and the indent primitive (`TextId.indentLevels`) on the editor's models, under a test mode of the model's JSON grammar with an indents query of its own, refused for a text with no syntax tree or no indents query |
| `indentOpeningChecks`, `indentEditChecks` | The opening rule (`Indent.openingCounts`, `Indent.levelOf`) and the widening (`Indent.widenedStart`), pure, over hand-built nodes; and levels as edits, pure: a level's whitespace in spaces or tabs, the re-indent's edits (a row already right left, a blank row emptied, a kept row untouched), what a new line gets for each answer, and `RET`'s edit (`Indent.breakAt`) |
| `evilIndentChecks` | `=` and the indented new lines by key, in a JSON language whose model tree answers the indents query (`indentDriver`): `gg=G` over a mangled text, `=af`, counts, `=j`, `V j =`, one undo step, `.` over another range and with a new count, not over a selection, a config entry's tab unit; `RET` after an opening bracket and before a closing one, between blanks and twice, `o` and `O`, and `.` replaying them; and with no language or no indents query, `=` giving up with its sentence and `RET`, `o` and `O` as before |
| `ConfigTest.indentChecks` | Through a headless host of the test scheme and the library's Rust grammar, by commands of config's run by name: the edits `TextId.reindentEdits` answers of every row of the Rust indent fixture mangled in code, applied, give the fixture back, its string and comment rows kept; `TextId.openingLevel` after an unclosed brace, above a closing one, at the text's end and two deep; and a plain and a JSON buffer refused, as values |
| `EvilTest.Linked.evilIndentChecks` | Evil's linked check, through a headless host of the Vim scheme that ships and the library's Rust grammar: `gg=G` on the Rust indent fixture mangled in code gives the fixture back, its string and comment rows kept; `=af` on one of two functions, then `u` and `.`; `A RET` after an unclosed brace at the text's end and two deep, `o` then `if a {` and `RET`, `o` and `O` in a method; and a plain and a JSON buffer as before. The host waits for a text's tree before a question of its captures, so keys that edit and then ask are deterministic. `ContractTest` holds the opening rule's table over the real grammar through `TextId.openingLevel` |
| `ConfigTest.modeChecks` | Through the headless host and the real elaborator: a config mode's role runs its store command, and once a reload drops the mode the role's key runs the global binding; a compiled mode's role runs its command before any reload and after a reload of a config that defines no mode |

Beside them, `stateChecks` pin the three state operations, `registryChecks`
and `reloadChecks` modes by owner and their install, `setupChecks`
`defineMode`, `defineLanguage` and their refusals, `keymapChecks` `Keymap.filter`, and
`vimStateChecks` that a mode's key, a hand-tuned one among them, is typed
text in insert state, that a key a mode tunes for the Vim scheme wins over
the state's binding of it (`u` over undo) and one tuned for another
scheme's name binds nothing, that a mode's binding is reached as what it
wraps, and that `Mode.check` under the Vim scheme reads every state's
keymaps; and `vimDefaultChecks` that under the Vim scheme that ships the
default `g g`, `z t`, `j` and `k` keep their meaning beside a mode's tuned
keys, and that a tuned key in visual-line state yields what the mode's
suffix for the same command yields.

The mode that ships, the minibuffer's, is checked the same way: by
`promptChecks`, on the loop's driver over the editor's models, with the
registry's active keymaps and the accept key and the cancel key read from
the test scheme's role table; and by `ConfigTest.promptChecks`, through
the headless host. The keys the Vim scheme has for it are pinned by the
Vim scheme's own lists, above, and pressed in the executable's fixture
(`tests/headless/prompt`).

A prompt's candidates are checked by `candidateChecks`, on the loop's
driver over the editor's models and the test scheme: the listing the loop
makes before each scene, the fields the scene has for it, and the two
commands that move through it, with their keys read from the test
scheme's role table through the minibuffer's mode. Each listing a check
expects is what the fuzzy model answers for the same pattern
(`FuzzyModel.rank`): no check writes an order out, since after the
candidates that are the pattern the model's order and the library's are
not held to agree. On the executable, with the library's matcher, they
are checked by the fixture `tests/headless/candidates`, whose one ordered
pair is one the rule for an exact match fixes. The ex line's candidates
are in `exChecks` and in the fixture `tests/headless/ex`. The sources the
candidates come from are checked in `candidateChecks` too, in
`sourceContractChecks` (every source reads and does not write) and, from
config through the real elaborator, in `ConfigTest.promptChecks`
("A prompt's sources").

The ex command line is checked by one pure list, one list on the models
and two through the host:

| List | Checks |
|---|---|
| `exLineChecks` | Pure: what a line parses to, and the invocation a binding makes of an argument, by what it takes |
| `exChecks` | On the loop's driver over the editor's models and the model of files, with the test scheme: the ex command opens a prompt and runs the accepted line's command as a step of its own; a name nobody bound, an argument a name does not take, an empty line, a bound command that is not registered or is refused, a cancelled line; and the names that ship, with `w` then `q` and `wq` while the save is in flight, and `q!` with a buffer modified and with a save in flight |
| `ExTest.Linked.exChecks` | Through the headless host and the real elaborator, with the test scheme: the ex line `reload` reloads the config, an ex name config binds runs config's command until a reload drops the binding, config's binding of a shipped name runs in its place, and a name nobody bound is said in the scene's echo |
| `ExTest.Linked.exScriptChecks` | Through `Headless.run` over the library's file service, on a file in a temporary directory: `e`, an edit, `w` and `q`, and the same with `wq`, leave the file with the buffer's text and end the script with no failure |

- **The lists on the models name no Vim key**: the ex command and the
  accept and cancel commands are on keys of the test scheme, and a line is
  a committed text. The ex line's own rules are checked with ex bindings
  written in the test, and the names that ship with the `ex` package's
  (`Ex.package.registered.ex`).
- **Each message is read from the function that makes it** (`Ex.unknown`,
  `Ex.noArgument`, `Ex.notQuitting`, and the file commands' in `Files`).
- **The loop's part, stop and the withdrawn quit and the reload handed
  back, is checked apart**, by `dispatchQuitChecks`, with commands written
  in the test that name no ex name
  ([concurrency.md](concurrency.md), "Quit").
- **No new port and no new model.** The two requests that name the
  registry are answered by the dispatcher, which is one function on the
  models and against the library. The API's `quit` asks the text port for
  revisions, so it has a case in `lean/Editor/Api/Cases.lean`, played on
  the model and on the real binding.
- **The wiring on the executable** is the fixture `tests/headless/ex`,
  with no config, which opens two of its lines with the `:` key, and two process checks of the `ffi-test` task, on a real
  file in a temporary directory ([the gate](../dev-practices/the-gate.md)).

### Keys in, invocation out

The grammar's checks are of this kind: a key string in, and what each key
yielded out.

```lean
(vimFed "d 2 w").2 ==
  [none, none,
    some { command := "operate"
           arguments := [.str "delete", .str "motion", .str "word", .nat 2, .str ""] }]
(vimFed "d z").2 == [none, none]      -- an unbound key resets the edit begun
```

They replace the `#guard`s this section sketched for the grammar. `#guard`
evaluates a `Bool` at elaboration time and fails the build if it is false;
it remains the proposal for config (below). `by decide` would give a
kernel-checked proof, but kernel reduction is too slow for strings and
maps.

### Keys against the model

Built, for motions, the keys of insert state, the operators, the
registers, undo and dot repeat (`EvilTest.evilMotionChecks`,
`evilInsertChecks`, `evilOperatorChecks`, `evilSelectionChecks`,
`evilRegisterChecks`, `evilOpenChecks`, `evilUndoChecks`,
`evilRepeatChecks`). The cursor is written into the fixture as a bar, and
a check is a row: keys, the text before, the text after.

```lean
evilKeys "foo |bar baz" "w" == "foo bar |baz"
evilKeys "abc|d\nx\nabcd" "j k" == "abc|d\nx\nabcd"
evilKeys "ab|c" "i X <Escape>" == "ab|Xc"
```

- `evilKeys fixture keys` makes a state whose buffer holds the fixture
  without its bar, with one cursor at the bar of the shape the default
  scheme reports; presses the keys through the loop's driver, under the
  Vim scheme that ships with evil's commands; and answers the text with a
  bar at the cursor, or what the echo area says when a command said
  something.
- **Each expected string is written by hand** from Vim's documented
  behaviour ("Motions as built" has the table). No test runs Vim.
- A row whose key string names no keys is reported: it would press
  nothing, which a row that expects the text unchanged would not show.
- They are checks the test driver runs, as the grammar's are, and not
  `#guard`s.

- **An operator's row says more** (`OperatorRow`, `operatorRows`): the
  unnamed register after and whether it is line-wise, or that it is as it
  was, which a sentinel set before the keys shows; whether the view is
  left in insert state, read from the scene's status field; and whether
  the command gave up or broke off. The operator × motion table, its completeness
  check and the sweep are in "Operators as built".
- **The clipboard register is checked on the clipboard model**
  (`evilClipped`), which a check sets and takes away; the clipboard port's
  contract runs on the model there and on the in-process clipboard in
  `contract-test`.
- **Dot repeat's rows** (`repeatRows`) and **undo's** (`undoRows`) are
  keys and texts too. The checks of `u` are the phase's rule and are not
  compared with Vim. Beside its rows, dot repeat is checked where a
  replay does not run to its end: a replayed change whose motion fails
  where it is (`d j`, then `.` on the last line) gives the replay up
  with nothing changed, one whose motion fails after moving breaks it
  off, and one stopped by the interrupt is rolled back with the
  clipboard as it was.

This runs on the pure models with no Rust build. The text contract is
what makes the motion primitives hold for the real binding, and the API's
case for `replaceCarrying`, played on the models and the binding, does so
for the one edit evil makes. One process check runs a whole evil session
on a real file in the headless executable (`tests/headless/session/`,
[../dev-practices/the-gate.md](../dev-practices/the-gate.md)).

### Who tests what

| Author | Tests | Against |
|---|---|---|
| Scheme | Its grammar, plus the scheme contract check | Nothing, for the grammar: a scheme is pure. The models, for keys against a text |
| Mode | Its vocabulary; that each role and leader suffix runs the right command | The fake scheme the core publishes |
| Mode, hand-tuned keys | Which keys it tunes for a scheme, and that each runs its command | The fake scheme under the tuned scheme's name (`{ TestScheme.scheme with name := EvilApi.schemeName }`). How the real scheme treats any mode's tuned key is pinned by that scheme's own checks |
| User config | Their own bindings | Whatever they bound against |

- **A mode's tests do not name a scheme's keys.** Typing `j` to test "next
  item" pins a rule the Vim scheme owns (`AGENTS.md`, crate coupling). The
  mode asserts on the role, using the fake scheme with a fixed role table.
- **The core publishes two contract checks.**
  - For schemes, built (`SchemeContract`,
    `lean/Editor/InputScheme/Contract.lean`). A scheme's author gives it
    the scheme, keymaps, a view, inputs the author says are complete, a key
    that goes on with none of them and a key that prints and that nothing
    binds, and it answers the names of the properties that do not hold.
    Among them: some input has two keys or
    more, so the others are not vacuous; a strict prefix of a complete
    input emits nothing; after a strict prefix the scheme reports its keys
    as pending; the last key emits, and nothing is then pending; an unbound
    key after a strict prefix emits nothing, leaves nothing pending, and
    the input typed next yields what it yields from the initial state; the
    unbound key, bound in a keymap of its own to `scheme.command` of a
    name, yields from the initial state an invocation of that name and
    leaves nothing pending (`namedCommandRuns`); every registered role has
    a key (`everyRoleHasKey`); the leader and the localleader are not
    empty, and the roles are on distinct keys apart from both
    (`leaderAndRolesApart`); the unbound
    key bound to `scheme.modeCommand` of a name runs as `namedCommandRuns`
    asks (`modeCommandRuns`); once the scheme is told that the view is
    the minibuffer's, the key that prints, typed for it, yields an
    invocation and leaves nothing pending (`minibufferTakesText`); and a
    key that yields nothing leaves the scheme's report of its view as it
    was, after a strict prefix and after the unbound key that resets it
    (`quietKeyKeepsReport`); and what the scheme says can follow agrees
    with its walk: nothing at rest, and after a strict prefix each key it
    lists as leading to a prefix, typed next, yields nothing and leaves
    the keys so far pending (`continuationsWalk`). It is pure and compares
    no states.
  - The model tests run it on the test scheme, on schemes written there
    that each break one property and are reported (a scheme whose role
    table lacks a role, one that never yields a self-insert, and two whose
    report changes at a key that yields nothing, among them), and on both
    Vim schemes.
  - For modes, built: `Mode.check mode scheme : List Mode.Problem` reports
    unregistered roles, duplicate suffixes, unreadable suffixes,
    hand-tuned keys tuned twice for a scheme or unreadable, and hand-tuned
    keys for the scheme that shadow a scheme binding.
- **The key hints are pinned at each layer.** `keymapChecks` pin the
  descriptions and the query on keymaps built in code: the order, the
  description of the deciding tier, the prefix's name and count, and that
  each listed key walks as listed and a key left out walks to nothing.
  `vimHintChecks` pin the Vim scheme's list through its own tiers (an
  active `C-w l` over insert state's `C-w`, the pending keymaps after an
  operator, nothing after a count, an operator or the register prefix
  alone), and `vimDefaultHintChecks` sweep every default state, with and
  without a mode's keymaps and an operator, feeding each listed key to
  `Vim.parse`. `setupHintChecks`, `registryHintChecks` and
  `reloadHintChecks` pin config's labels, `dispatchHintChecks` the scene
  the loop publishes, and `config-test`'s `hintChecks` the whole path from
  a config's `desc` and `prefixName` to the headless host's `hint` lines,
  and a reload that drops a name. When and where they are shown is pinned
  apart ("The key hints (built)").

### Config

A reload fails as a whole if any file fails to elaborate, and `#guard` is
part of elaboration. So keymap tests written in config run on every reload,
and a failing one keeps the old config.

### Theorems

Stated where they earn their keep: an unbound key always resets pending
state; `x` then `u` restores the buffer. The first is proved for the keymap
walk, which needs no model (`Keymap.walk_unbound`, checked by the kernel on
every build). What can follow a pending prefix agrees with the walk both
ways, proved the same way: a listed key walks to what the list says
(`Keymap.walk_listed`, `Keymap.walkOver_listed`), and a key left out
resets the walk (`Keymap.walk_unlisted`, `Keymap.walkOver_unlisted`), over
the shared lemmas `Keymap.resolve_ne_unbound` and
`Keymap.resolveOver_ne_unbound`. The second is proved on the text model
(`Evil.deleteChar_undo`, `packages/evil/Evil/Theorems.lean`):

- **What it says.** For every model in which a text holds some content,
  every extent, and every undo tree over that text that knew its revision
  and had nothing pending: if the model accepts the deletion `x` makes
  (`TextId.replaceCarrying extent ""`), then the deletion followed by one
  undo (`UndoTree.sync`, then `UndoTree.undo` with the user's origin)
  succeeds, the text holds exactly what it held, two revisions on, and
  the selection handed back is the one from before the deletion.
- **What it is about.** The three programs over the text port that `x` and
  `u` come to. The commands' other requests place a marker and set a
  register, which change no text; the dispatcher is `partial`, and no
  theorem is about it.
- **Its premises.** That the model accepts the deletion; that the tree is
  the text's, knows its revision, has no open group and is at one of its
  nodes, which is how the loop leaves every buffer's tree after an event
  in normal state; and that the text is in step (`TextModel.InStep`): the
  model's log holds the text at every earlier revision, and its record of
  kept inverses has one slot a revision. A text made in the empty store
  is in step and an accepted edit keeps it so (`TextModel.inStep_made`,
  `TextModel.inStep_changed`); for the other requests a model check holds
  it (`ModelTest.textModelStepChecks`).
- **Its lemmas**: `TextModel.apply_accepted` and
  `TextModel.apply_applyInverse` (`lean/Editor/Text/Model.lean`), and
  `UndoTree.undo_pending` and `UndoTree.apply_undo`
  (`lean/Editor/UndoTree/Theorems.lean`).
- **Not proved**: that every request keeps a text in step, and anything
  about the real binding, which the text contract's inverse properties
  and the API's case hold to the model.
- No `sorry`, and no axiom beyond the three
  `replaceRange_insert_delete` depends on.

## Open questions

- **How `EditorM` is represented** (rdm `workspace-and-ports`). Bindings
  store `EditorM` actions, so this decides whether a keymap is one concrete
  type. Type classes would make it `Keymap m`, against the constraint that
  config is evaluated at one concrete type. A record of functions passed by
  reader, or a free-monad program, keeps it concrete.
- **The interrupt key in the minibuffer.** It does not close a prompt: it
  is stepped like any key, and neither scheme binds it there ("The
  minibuffer"). Binding it to `minibuffer-cancel` in the minibuffer under
  each scheme is the alternative, and under the Vim scheme whether `C-c`
  should cancel as well as `<Escape>`.
- **Case in fuzzy matching.** Case is kept, so `Re` does not match
  `reload`, and a decomposed character does not match its composed form
  ([rust-library.md](rust-library.md), "Fuzzy matching, as built").
  Folding ASCII case, in the Rust core and the Lean model in one commit,
  is the alternative.
- **Whether the choice should wrap** from the last candidate to the first.
  As built it passes through "nothing chosen", which is the typed text.
- **Whether accepting with nothing chosen should take the first match.**
  As built it takes the typed text, so no prompt that shipped before
  candidates changed.
- **`S-TAB` on a real window.** Whether Shift and Tab arrive from every
  window system as the key `S-TAB` names has not been checked.
- **The empty last row is not a line for a cursor** ("Where a cursor
  rests"). This follows Vim on files. The alternative is Emacs's: the end
  of a text that ends in a line feed is a place a normal-state cursor may
  rest, which removes the consequence after an insert and makes `G` on a
  file land one row below Vim's.
- **Carried structural captures.** A new line's level is asked of the
  text before the break, whose tree is delivered, so the syntax tree port
  gains nothing ("Indenting a new line"). A replay or a macro that types
  and breaks lines in one command asks of a revision with no tree, and
  gets the row's own indent. Carrying the delivered tree's indents captures
  through the patch to a newer revision, as highlights are carried, would
  answer it; it is a Rust, FFI, model and contract addition, and sits
  beside "a job's wait for a parse".
- **An electric closing bracket.** `}` typed as a row's first character
  does not re-indent the row (Vim's `indentkeys` `0}`); `=` does.
- **Insert state's other editing keys** ("Insert state"). `<Backspace>`,
  `C-w`, `RET`, `TAB` and the arrow keys are built; `C-u`, `C-o`, `C-r`,
  `<Home>` and `<End>` are not. Dot repeat replays the built keys as Vim
  does. `C-w` does not stop once at the insert's start as Vim's does
  (`backspace=start`): the session would have to keep where the insert
  began.
- **The window commands in the visual states** ("Window commands as
  built"). They are bound in normal state only; what a visual selection
  does when the focus leaves its window is not decided, so the visual
  states have no `C-w` keys.
- **The cursor as the direction reference** ("Window commands as built").
  Vim chooses among windows in a direction by the cursor's screen
  position; Lean knows no pixel position of a cursor, so the window's
  top-left corner stands in. A layout query that answered the cursor's
  position would settle it.
- **A count before `i a I A o O` is ignored.** Vim repeats the insert.
  Dot repeat is built and replays a session's text, so the repeat is now
  a matter of running that replay `count - 1` times when the session
  ends; it is not built.
- **The empty last row and operators** ("Where a cursor rests", "Operators
  as built"). A cursor cannot rest on a last line that an operator or `o`
  and escape emptied, when the text has no final line feed. Letting a
  normal-state cursor rest in the empty last row of such a text would
  remove the departure, and is phase 11's rule to change.
- **What `u` does to the cursor** ("Undo and redo"). The phase asks for
  the cursor from before the change; Vim leaves it at the start of the
  changed text. A step whose first edit was typed text hands back the bar
  the insert began at, which for `a` is the cell after the cursor's.
- **A text read from the clipboard is line-wise when it ends in a line
  feed** ("Registers"). The clipboard holds a text and no flag; whoever
  binds a system's clipboard may be able to carry one.
- **A change over a visual selection is not repeated** ("The last
  change"). Vim repeats it over the same amount of text from the cursor.
- **A change whose command writes a store is not repeated** ("The last
  change"): a command run inside another has nothing written back
  ([concurrency.md](concurrency.md), "Prompts"). No command that ships is
  one; a config that binds a store's command as changing text would need
  the replay to carry the write.
- **`p` and `P` in a visual state** are not built.
  Text objects are ("Text objects as built").
- **A put that ends in a cell of more than one character** carries the
  start of its last character as the cursor after, and places the cursor
  on the cell's start, so a redo of it lands inside the cell.
- **A committed text is dropped where the view takes no text** ("Insert
  sessions"). The alternative is to leave the commit as it was, which
  lets an input method's text replace the character under a normal-state
  cursor.
- **The column of a cursor on a tab** ("The wanted column"). It is the
  tab's first display column, and Vim's is its last. Vim's needs the x of
  a character's last cell, which the display interface does not answer.
- **The status line's order and the face names**: the state's badge
  first, in the face `mode-line.state.` followed by the state's name, as
  the segmented mode line's default order puts it (theming phase 5,
  `lean/Editor/ModeLine.lean`); the cursor faces `cursor.` followed by
  the state's name.
- **A view follows by the least movement** ("Scrolling as built";
  [text-and-display.md](text-and-display.md), "Views as built"). Vim
  centres the cursor's line after a far jump. Centring is another target
  of the same policy (`Scroll.follow`), when wanted; it needs to know how
  far off the cursor is, which is a third question of layout or a count of
  moves.
- **The scroll margin is editor state set by a command.** It could be a
  setting config declares in `setup`, which is its home once there are
  settings: today config cannot set it when it loads. It is one number
  for every view, where Vim's `scrolloff` is global or a window's.
- **`C-d`, `C-u`, `C-f` and `C-b` keep the cursor's column**, Neovim's
  default, where Vim's goes to the first non-blank, as `G` and `g g` do
  here.
- **`C-f` and `C-b` move a whole view with no overlap**, and the cursor
  keeps its row of the view. Vim keeps two lines of the page before and
  puts the cursor on the new page's first line.
- **A text that fills its view exactly is scrolled as one shorter than
  its view.** How many rows a view has room for is not asked of the
  display, and the two cannot be told apart by the rows it answers
  ([text-and-display.md](text-and-display.md), "Views as built", "How
  many rows a view has room for is missing"). So `z z` never moves the
  anchor of a view that shows its whole text from the text's first row,
  where Vim, in a view the text fills, scrolls for a cursor below the
  middle; and a scroll margin larger than half such a view shows the
  text from its first row. In a view taller than its text `C-d` and
  `C-u` move the cursor half the text's rows, not half the view's.
- **A count before `C-d` is not remembered.** Vim's sets the `scroll`
  option for later `C-d` and `C-u`; remembering it is one more number of
  editor state.
- **A follow that is refused says nothing**
  ([text-and-display.md](text-and-display.md), "Publishing"). The
  alternative puts a second line in the echo area for a marker a command
  gave up, in place of what that command was told.
- **Scrolling has not run over real layout.** With rows of several
  heights, "half the rows the view fits" is not half the view, and with a
  status row the last row the query answers is behind it
  ([text-and-display.md](text-and-display.md), "Open questions", "The
  height of a view's text area").
- **The headless `scene` prints neither the cursor's shape nor the
  selection's shape.** The state's name is in the status line it prints;
  the shapes are checked on the models, where a scene is data. Adding
  them changes every scene fixture.
- **A command run by its name enters no Vim state** ("What a scheme
  reports of a view"): `run insert` leaves the view in the state it was
  in and says nothing. Entering a state by a command's name would need
  the scheme to be told of it, as it is told that a view is the
  minibuffer's. Nothing built needs it: what runs a command by name is
  the headless `run`, a prompt's continuation and a key that config
  binds to a name.
- **The vocabulary is a compiled table.** Registering a motion or an
  operator from `setup`, by owner, is not built ("Vocabulary").
- **A motion is a command that changes nothing by rule, not by type**
  ("Vocabulary"). Its target is `EditorM`, so that `j` and `k` can ask the
  display; a narrower type, one that admits the text port and the
  display's queries and nothing else, is not built.
- **One cursor.** The evil commands read the primary range and place one
  range.
- **`gg` and `G` go to the first non-blank**, Vim's default; Neovim's
  default keeps the column.
- **A scheme may not change its report at a key that yields nothing**
  (`quietKeyKeepsReport`). That forbids a scheme that changes a view's
  cursor while an operator is pending, which Vim itself does.
- **The minibuffer's buffer has one undo step for its whole prompt**
  ("Insert sessions").
- **A stale wanted column after an edit through another window** ("The
  wanted column"), and **a split made from a view in a visual or insert
  state**, whose copied selection has another shape than its new view's
  state until the next evil command places it. No built command splits.
- **Requests per key.** A motion makes several requests of the text port:
  the selection, the motion, three or four for the resting rule, the
  placement, and one state request. Nothing is measured. If typing or a
  held `j` is slow, the resting rule can become one question of the port,
  which is a change to the Rust library.
- **Text objects on `i` and `a`** are settled: while an operator waits,
  normal state walks its pending keymaps, which hold the objects and not
  its commands ("Which keymaps a key is looked up in").
- **The `kbd` macro.** Macros need the `Lean` package at elaboration time,
  and importing it at runtime is what the memory figures in
  [lean-runtime.md](lean-runtime.md) argue against. Not measured, and not
  built: `Key.parse` is a function that runs when it is called.
- **Characters the layout composes with Alt.** On macOS, Option with a
  letter arrives as another character (`ø`) with alt held, so a binding
  written `M-o` does not match it. A chord keeps the character the
  platform reported.
- **Binding by physical key.** A chord drops the physical key, so a binding
  cannot say "the key where `h` is on a QWERTY keyboard, whatever the
  layout".
- **Unreachable bindings.** A binding under a bound sequence is never
  reached, and nothing reports it.
- **Not verified:** that `#guard` in interpreted config is fast enough to
  run on every reload; how well the Plausible property-testing library
  works on the pinned toolchain.
