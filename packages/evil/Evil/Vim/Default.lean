import AtPointApi
import Editor.Clipboard
import Editor.Folds
import Editor.Key.Notation
import Evil.Vim
import EvilApi
import ExApi
import KillRingApi
import MinibufferApi
import ShellApi
import TabCommandsApi
import WindowCommandsApi

/-!
# The Vim scheme's default states and bindings

The Vim scheme that ships: the six Vim states and what their keymaps bind,
as data, and the scheme over them (`scheme`). The grammar is
`Evil/Vim.lean`, which knows none of these keys
(`docs/design/keymaps-and-modes.md`, "Default bindings").

## The tables

Each table is rows of a key string (`Editor/Key/Notation.lean`) and what it
is bound to. The names in them are the vocabulary names and command names
that the motions, operators and commands are registered under: a name is
changed in its row and in its registration together. Nothing here says what
a name does. The motions' entries are `Evil.motions`
(`Evil/Motions.lean`), and the commands that are built are
registered in `Evil/Compiled.lean`,
`packages/minibuffer/Minibuffer/Compiled.lean`, for `ex`, which `:` names by
the constant of its interface package (`ExApi.name`, `packages/ex-api/`)
and which opens the ex command line, `packages/ex/Ex/Compiled.lean`, and, for
`keyboard-quit`, which `C-g` names and which cancels a running `:!`,
`packages/shell/Shell/Compiled.lean`; a name with
nothing registered under it says so in the echo area when its key runs.
The operators' entries are `Evil.operators`
(`Evil/Operators.lean`), and the text objects' `Evil.objects`
(`Evil/Objects.lean`).

A table may be given descriptions for the key hints, as rows of a key
string and its label beside the table (`keymap`'s `descs`), a row matched
to the table's by its parsed chords. No table that ships has any yet.

| Table | Binds |
|---|---|
| `motions` | The motions of normal state and the visual states. `f`, `F`, `t` and `T` are motions that take the character the next key names (`Bound.charMotion`), and `/` and `?` motions that ask for a pattern in the minibuffer (`Bound.promptMotion`, labelled `/` and `?`). `%` is the motion `matching-bracket`. `` ` `` and `'` are the motions that take the character the next key names as a mark (`mark-exact`, `mark-line`, `Evil/Marks.lean`). `(` `)`, `{` `}` and `[ [` `] ]` are the motions by sentences, paragraphs and sections (`Evil/Boundaries.lean`); `[` and `]` begin two-stroke rows, as `g` does. `H`, `M` and `L` go to the top, middle and bottom line the view shows, `g j` and `g k` by display rows, and `z j` and `z k` to the start of the next fold and the end of the previous one (`fold-next`, `fold-previous`) |
| `operators` | The operators: `d`, `c`, `y`, `=` (`indent`), `g ~`, `g u` and `g U` (`invert-case`, `downcase`, `upcase`), `>` and `<` (`shift-right`, `shift-left`), `g q` and `g w` (`format`, `format-keep`), and `!` (`filter`). `c` names the state `insert`, and `y` and `!` change no text |
| `caseOperators` | The case operators' one-key forms, `~`, `u` and `U`, over the same `Operator` records `operators` binds `g ~`, `g u` and `g U` to: the visual states' keys, and in normal state's pending keymaps the second key of `g~~`, `guu` and `gUU`, which the grammar takes as the doubled operator because it names the waiting operator. Normal state's own keymaps do not have it, so there `~` is `invert-char` and `u` undo |
| `formatOperators` | The format operator's one-key form, `q`, over the `Operator` record `operators` binds `g q` to: in normal state's pending keymaps only, the second key of `gqq`. `gww` is not bound, since `w` is the word motion there; `g w g w` is the doubled form |
| `objects` | The text objects: `i` or `a` and then `w`, `W`, `"`, `'`, `` ` ``, `(`, `[`, `{`, `<` or `t`, Vim's, `t` the tag objects of `Evil/XmlTags.lean`; or `f`, `c` or `a`, the syntax tree's function, class and argument (`Evil/TreeObjects.lean`). `)` and `b` are aliases of `(`, `]` of `[`, `}` and `B` of `{`, and `>` of `<`, bound to the same names; or `s` or `p`, Vim's sentence and paragraph, where `i p` and `a p` are bound line-wise (`Bound.textObject` with `lines`) |
| `normalCommands` | Normal state's commands: those that begin an insert, those that change text (`~`, `invert-char`, `C-a`, `increment-number`, and `C-x`, `decrement-number`, among them, and `r`, `replace-char`, a command that takes a character, `Bound.charCommand`), the single-key edits `D`, `C`, `Y`, `S`, `s` and `X`, each an operator and its target bound to one key (`Bound.composed`: `d$`, `c$`, `yy`, `cc`, `cl`, `dh`, over the same `Operator` records `operators` binds), `J` and `g J`, the operators `join` and `join-raw` composed over lines like `Y` and `S`, undo, redo and the command line, `C-g`, which cancels a running `:!` or filter (`keyboard-quit`), the two that enter a visual state, `R`, which begins a replace session (`replace-state`, `Evil/Replace.lean`), changing text and entering `replace` as `i` enters `insert`, the register prefix, the repeat key, `.`, which is a part of speech of its own and no command's key (`Bound.repeat`), `m`, which sets the mark the next key names (`set-mark`, a command that takes a character, `Bound.charCommand`; a mode's `mark` role on `m` shadows it in a list buffer), and `C-o` and `C-i`, back and on through the window's jump list (`jump-backward`, `jump-forward`, `Evil/Jumps.lean`), with `TAB`, Vim's other spelling of `CTRL-I`, bound as `C-i` is; a mode's `toggle` role on `TAB` shadows it in a list buffer; and `<PrimaryPress>`, a click, which runs `pointer-set-cursor` and enters no state ("The pointer press", below) |
| `insertCommands` | Insert state's: the key that returns to normal state, and its editing keys, `<Backspace>`, `C-w` (Vim's word delete), `RET`, `TAB` and the four arrow keys (`Evil.lean`, "Editing keys"), and completion at point's keys after Doom's corfu (the default package `at-point`, `packages/at-point/AtPoint.lean`, whose names its interface package `at-point-api` declares): `C-SPC`, `C-n` and `C-p` ask, and while a session is open `C-n`/`TAB` and `C-p`/`S-TAB` move its choice, `RET` accepts a chosen candidate and `C-g` quits it. Each is bound as a command that changes no text for the grammar, so it is not the last change. `<Backspace>` and `C-w` add themselves to the session's recording (`Command.typed`), so `.` replays them; `RET` and `TAB` run `at-point-return` and `at-point-tab`, which with no session run `insert-newline` and `insert-tab`, and what those typed, a line feed and the buffer's indent unit padded to a stop, is said (`EditorState.retyped`: by `at-point-return` for the line feed, by `insert-tab` itself for what it inserted), so the recording gets it only when they typed it; each arrow key restarts the last change as `i` once something is typed after it (`Command.restarts`), as Vim 9.1's `ins-special-special` says, and so do `<PrimaryPress>`, a click, which runs `pointer-set-cursor`, and the wheel's `<WheelDown>` and `<WheelUp>`, which run `wheel-scroll-down` and `wheel-scroll-up` ("The wheel", below), and Emacs's `C-k`, `C-y` and `M-y`, which run `kill-line`, `yank` and `yank-pop` (the default package `kill-ring`, `packages/kill-ring/KillRing.lean`, whose names its interface package `kill-ring-api` declares) and restart the last change as the arrow keys do, since a kill of the text after the bar cannot be replayed as typed text, and a yanked text a later `M-y` may replace would be replayed wrong. `C-y` there is Emacs's yank, in place of Vim's copy of the character above the cursor |
| `replaceCommands` | Replace state's own: `<Backspace>`, which gives back what the session overwrote (`replace-delete-backward`), and adds `backspaceTyped` to the recording as insert state's does. The state walks `insertCommands` after it, so every other key, `<Escape>` among them, is insert state's, shared and not copied |
| `visualCommands`, `visualLineCommands` | A visual state's: the keys that return to normal state, the key that enters the other visual state, the register prefix, and `<PrimaryPress>`, a click, which runs `pointer-set-cursor` entering `normal` |
| `minibufferCommands` | The minibuffer state's: `RET`, which accepts the prompt, `<Escape>`, which cancels it, `TAB`, which puts the chosen candidate, or the first listed, in the input (`minibuffer-insert`), as Doom's vertico does, `C-n`, which moves to the next of its candidates, `C-p`, which moves to the previous, `<Backspace>`, which deletes the character before the bar, and cancels the prompt when the minibuffer is empty, as Vim's command line does, `<ArrowLeft>` and `<ArrowRight>`, the motions `left` and `right`, `C-u`, which deletes from the bar to the input's start, and the history's keys, Vim 9.1's: `<ArrowUp>` and `<ArrowDown>`, which recall an older and a newer line of the prompt's history that starts with the text before the bar (`minibuffer-history-older`, `-newer`), and `S-<ArrowUp>`, `<PageUp>`, `S-<ArrowDown>` and `<PageDown>`, which recall any line, as `C-p` and `C-n` do in a prompt that lists no candidates (`minibuffer-previous`, `-next`) |
| `windowCommands` | Normal state's window commands under `C-w`, Vim 9.1's keys (`windowKeys`, a key string and a command name each, `Editor/WindowCommands.lean`): split (`s`, `S`, `C-s`), split vertically (`v`, `C-v`), new (`C-n`), close (`C-c`), quit (`q`, `C-q`), only (`o`, `C-o`), focus by direction (`h j k l`, their control spellings and the arrow keys, and `<Backspace>` left), next (`C-w`), previous (`W`), top (`t`, `C-t`), bottom (`b`, `C-b`), last (`C-p`), exchange (`x`, `C-x`), rotate (`r`, `C-r`) and back (`R`), balance (`=`), taller and shorter (`+`, `-`), wider and narrower (`>`, `<`), move to the left, bottom, top or right edge and back (`H`, `J`, `K`, `L`, which dock the window at that edge of an edge layout), float and back into the tiles (`F`, the capital of that family, which displaces Vim's `CTRL-W F`, not built here), and three keys Vim does not bind this way: zoom (`z`, which displaces Vim's preview close), promote and demote (`m`, `M`), and main's count up and down (`,`, `.`, xmonad's). `C-w n`, `C-w p`, `C-w c` and `C-w w` are tmux's tab keys (`tabKeys`), and Vim's commands of those keys keep their control spellings. Each changes no text and enters no state. It is not in the pending keymaps, so `d C-w s` resets |
| `foldCommands` | Normal state's fold commands under `z`, Vim 9.1's keys over the names the core declares (`Folds`, `Editor/Folds.lean`, registered by the package `fold-commands`): `z a` toggles the fold at the cursor (`fold-toggle`), `z o` opens it, `z c` closes it, `z R` opens every fold of the buffer and `z M` closes every one. They answer in every buffer, not only where the folds mode is, and with the package left out they say there is no such command. Each changes no text and enters no state. `z` is a prefix shared with `scrollCommands`. Neither the pending keymaps nor the visual states have the table, so `d z a` resets and `z a` does nothing in a visual state; a count before one is ignored |
| `tabCommands` | Normal state's tab commands under `C-w`, tmux's keys (`tabKeys`, the names `TabCommandsApi`'s): next (`n`), previous (`p`), new (`c`), close (`&`), switch by name through the minibuffer (`w`), and the tab of that number (`1` to `9`), so a digit after `C-w` is a key and not a count. Each changes no text and enters no state |
| `scrollCommands` | The commands that scroll a view, of normal state and the two visual states: `C-d` and `C-u`, by half a view, `C-f` and `C-b`, by a view, `C-e` and `C-y`, by the count's rows, the cursor pulled only to stay inside the scroll margin, `z t`, `z z` and `z b`, which put the cursor's row at the top, in the middle and at the bottom of the view, and `z RET`, `z .` and `z -`, which do so with the cursor on its line's first non-blank (`Evil/Scroll.lean`), and the wheel's keys, `<WheelDown>` and `<WheelUp>`, which run `wheel-scroll-down` and `wheel-scroll-up` ("The wheel", below). Each changes no text and enters no state, so none is the last change. They are commands and not motions, so an operator's key before one is dropped. `z` begins the six sequences and is bound to nothing itself, so it is a prefix in those states. Insert state and the minibuffer's do not have the table: there `C-d` and `C-u` are Vim's editing keys, `C-e` its copy of the character below the cursor, which is not built, and `z` is text; insert state's `C-y` is Emacs's `yank` (`insertCommands`), and the minibuffer's state binds no `C-y`. `C-u` is built in the minibuffer's state, which binds it in its own table; in insert state neither is built |

## The states

| State | Keymaps, in precedence order | Cursor | Selection | The grammar reads | Run table |
|---|---|---|---|---|---|
| `normal`, the initial state | `normalCommands`, `windowCommands`, `tabCommands`, `scrollCommands`, `foldCommands`, `operators`, `motions`; while an operator waits, `objects`, `scrollCommands`, `operators`, `caseOperators`, `formatOperators`, `motions` | Block | Inclusive | | `normalRuns` |
| `insert` | `insertCommands` | Bar | Exclusive | Typing is text | `insertRuns` |
| `replace` | `replaceCommands`, `insertCommands` | Underline, evil's `hbar` | Exclusive | Typing is text, and overwrites (`replace-self-insert`) | `insertRuns` |
| `visual` | `visualCommands`, `scrollCommands`, `operators`, `caseOperators`, `motions`, `objects` | Block | Inclusive | Operators act on the selection, and a line-wise text object (`i p`, `a p`) enters `visual-line` | `visualRuns` |
| `visual-line` | `visualLineCommands`, `scrollCommands`, `operators`, `caseOperators`, `motions`, `objects` | Block | Line | Operators act on the selection, and a text object that is not line-wise enters `visual` | `visualRuns` |
| `minibuffer`, the state of the minibuffer's view | `minibufferCommands` | Bar | Exclusive | Typing is text | None |

**Normal state's pending keymaps** (`StateRecord.pending`) are what it
walks while an operator waits, Vim's Operator-pending mode: its commands
are left out, so `i` and `a` begin a text object after `d`, `c` or `y`, and
every other key of `normalCommands` resets there as an unbound key does,
which is what it did as a command. `scrollCommands` stays, so `d z t`
resets as before. `caseOperators` is added, so `~`, `u` and `U` after `g ~`,
`g u` and `g U` double them; after any other operator they name a
different operator, which resets, as `d u` did before. `formatOperators`
is added too, so `q` after `g q` doubles it, and after any other operator
resets, as `d q` did before.

**The pointer press**, `<PrimaryPress>`, is bound in normal, insert and
the two visual states to evil's `pointer-set-cursor` (`Evil/Pointer.lean`),
which focuses the window clicked and rests its cursor at the click by the
report of the state the binding leaves the view in. Normal state's binding
enters no state, so the cursor rests off the line break; insert state's
enters none and restarts the last change as `i`, as the arrow keys do, so
the cursor stays after the line's last character and text typed after the
click is what `.` replays; replace state's is insert state's, through the
table the two share, and its restart enters `replace` again; the visual
states' enter `normal`, so the selection ends there. The minibuffer's state does not bind it: the loop drops
a press while a prompt is open. It is not in normal state's pending
keymaps, and needs not be: the grammar resets the edit begun before a
press (`Evil/Vim.lean`, "The grammar"), so no operator waits when it is
walked.

**The wheel**, `<WheelDown>` and `<WheelUp>`, is bound in `scrollCommands`,
which normal and the two visual states hold, to evil's `wheel-scroll-down`
and `wheel-scroll-up` (`Evil/Scroll.lean`, "Scrolling by the wheel"),
which scroll the window under the pointer and pull its cursor inside the
scroll margin only where the scroll leaves it outside; in a visual state
the pulled cursor extends the selection, as `C-d` does there. Insert
state's `insertCommands`, which replace state shares, binds both too,
restarting the last change as `i`
(`Command.restarts`), as the arrow keys and a click do: text typed after a
wheel is what `.` replays, even where the wheel did not move the cursor,
which departs from Vim, whose restart follows a move. The minibuffer's
state does not bind them: the loop drops a wheel while a prompt is open.
The grammar resets the edit begun before a wheel, as before a press, so a
count before one is ignored and `d` then a wheel cancels the `d`.

## The run tables

A state's run table says what a command name, reached by a key bound to
it alone or by a menu item, is completed as in the state
(`Evil/Vim.lean`, "Vim states"). The names are the Edit
menu's clipboard commands (`Evil/Clipboard.lean`, whose module docs
have what each does in each state), and a name is changed here and in its
registration together:

| Table | Runs |
|---|---|
| `normalRuns` | `clipboard-paste` as `"+P` (`put-before` from `+`), and `select-all` as `select-all` entering `visual-line` |
| `insertRuns` | `select-all` as in normal state, which ends the insert session |
| `visualRuns` | `clipboard-copy` as `"+y` and `clipboard-cut` as `"+d` over the selection, `clipboard-paste` as the operator `replace` over it from `+`, each ending the selection in normal state, and `select-all` as in normal state |

The minibuffer's state has none: Paste runs `clipboard-paste` itself, which
inserts at the bar, and Copy, Cut and Select All give up.

The selection's shape is the one the text store's shapes map a state onto
(`docs/design/text-and-display.md`, "What a selection covers, and how evil
maps onto it"): a cursor between characters where typing is text, a cursor
on a cell in normal state, and what a visual state selects. What the scheme
reports of a view in each state follows from its row
(`Evil/Vim.lean`, "Vim states"): a motion extends the
selection in the two visual states, and a view in `insert` or `minibuffer`
is in an insert session and takes committed text.

**The minibuffer's view is in a state of its own** (`states.minibuffer`
names it), Vim's own command-line mode: no key enters it, and the scheme
puts a view in it when it is told the view is the minibuffer's
(`Evil/Vim.lean`, "Vim states").

- **Why not `insert`.** There `<Escape>` enters normal state and `RET` is
  bound to nothing, so answering a prompt would take `<Escape>` and then a
  key of normal state.
- **Why the accept and cancel keys are in the state's table**, though the
  minibuffer's mode fills the roles `activate` and `quit`
  (`packages/minibuffer/Minibuffer.lean`). The state inserts text, so a mode's role
  keys do not hold there, and the key for `quit` is `q`, which must be
  text. A binding meant for one state belongs in that state's keymaps.
- **The keys that move through a prompt's candidates are in the table
  too**, for the same reason: the mode fills `next-item` and
  `previous-item`, whose keys here are `j` and `k`, which must be text.
  They are Doom's vertico keys: `C-n` for the next candidate, `C-p` for
  the previous, and `TAB` to put the chosen candidate, or the first listed,
  in the input (`minibuffer-insert`), so a candidate can be edited before
  it is accepted and a directory gone into. `S-TAB` is not bound there.
- **`<Backspace>` is bound there**, to the minibuffer's command that
  deletes backward (`packages/minibuffer/Minibuffer.lean`), because a key that prints
  nothing does nothing in a state where typing is text unless it is bound.
  On an empty minibuffer it cancels the prompt, as `<BS>` does on Vim's
  empty command line; Emacs's minibuffer does nothing there.
- **`<ArrowLeft>` and `<ArrowRight>` are the motions `left` and `right`**,
  Vim's `c_<Left>` and `c_<Right>`. The minibuffer is one line under an
  exclusive bar, so they stop at the input's start and its end. They set no
  boundary in its history, which is thrown away with the prompt.
- **`C-u` deletes from the bar to the input's start** and keeps what is
  after the bar, Vim's `c_CTRL-U` (`packages/minibuffer/Minibuffer.lean`, "Deleting to
  the start"). It never cancels the prompt.
- **The ex line has these keys too**: it is a prompt, so its view is the
  minibuffer's, in this state. The one key of Vim's command line that
  edits and is not bound is `C-w`.
- **The interrupt key is not bound there**, as it is not in Vim's command
  line.

## The role table, the leader and the localleader

`roles` puts each registered role (`Editor/Role.lean`) on evil-collection's
usual key for list buffers. `leader` is `SPC`, Doom's leader, which begins
no binding of any default state, and `localLeader` is `<leader> m`, Doom's
localleader, so a mode's suffixes are under `SPC m` while config sets no
leader, and under the leader config sets followed by `m` when it sets one.
Under them are config's bindings written `<leader>` and `<localleader>`,
and a mode's suffixes; none of them holds where typing is text, so `SPC`
is a space in insert state (`Evil/Vim.lean`, "Mode keys").
The role `mark` is on `m`, apart from both, since neither begins with it.
The link roles are on `] l` and `[ l`, vim-unimpaired's keys for the next
and previous entry of the location list; no default state binds `]` or
`[`, and `TAB` is `toggle`'s.

`SchemeState.normal`, `insert`, `replace`, `visual`, `visualLine` and
`minibuffer` are the names of the six states, as config names one for a binding that
holds only there (`bindKey … (states := [.insert])`). The records of
`states` take their names from them, so the two cannot drift.

| Role | Key |
|---|---|
| `next-item` | `j` |
| `previous-item` | `k` |
| `activate` | `RET` |
| `quit` | `q` |
| `refresh` | `g r`, under the `g g` prefix |
| `toggle` | `TAB` |
| `mark` | `m` |
| `next-link` | `] l`, unimpaired's next location |
| `previous-link` | `[ l`, unimpaired's previous location |

`j` and `k` replace the motions only in buffers whose modes fill those
roles, and only in normal state: a role's key holds neither where typing is
text nor where a selection is extended (`Bound.role`), so in the visual
states they are motions, and so are the other role keys the states' own
keys. A string `Key.parse` refuses puts its role on no key, which the
scheme contract reports.

## Where an addition goes

| Addition | Where |
|---|---|
| A new default key | A row of the table for its part of speech and its state |
| A command name that runs as another edit in a state | A row of that state's run table |
| A new role | A row of `roles` |
| A new default Vim state | A record in `states`, with a table of its own for the keys that leave it |
| What a name in a table does | The vocabulary or the command registry, under that name; nothing here |

Pinned by `EvilTest.vimDefaultChecks`, which observe the defaults through
the grammar and restate no table, and the scheme contract is run on
`scheme` in `EvilTest.vimContractChecks`. The run tables are pinned by
what the clipboard commands do in each state
(`EvilTest.clipboardCommandChecks`).
-/

namespace Editor

/-- Normal state, the initial one, as config names it for a binding. -/
def SchemeState.normal : SchemeState :=
  ⟨"normal"⟩

/-- Insert state, where typing is text, as config names it for a
binding. -/
def SchemeState.insert : SchemeState :=
  ⟨"insert"⟩

/-- Replace state, where typing is text that overwrites, as config names it
for a binding. -/
def SchemeState.replace : SchemeState :=
  ⟨"replace"⟩

/-- Visual state, as config names it for a binding. -/
def SchemeState.visual : SchemeState :=
  ⟨"visual"⟩

/-- Visual line state, as config names it for a binding. -/
def SchemeState.visualLine : SchemeState :=
  ⟨"visual-line"⟩

/-- The state of the minibuffer's view, as config names it for a
binding. -/
def SchemeState.minibuffer : SchemeState :=
  ⟨"minibuffer"⟩

end Editor

namespace Editor.Vim.Default

/-- A command that enters the Vim state `state` and changes no text. Its
name is the state's. -/
private def entering (state : String) : Bound :=
  .command { name := state, enters := some state }

/-- A command that begins an insert: it changes text, and enters the state
`insert`. -/
private def inserting (name : String) : Bound :=
  .command { name, changes := true, enters := some "insert" }

/-- A command that begins a replace session: it changes text, and enters
the state `replace`. -/
private def replacing (name : String) : Bound :=
  .command { name, changes := true, enters := some SchemeState.replace.name }

/-- A command that changes text and enters no state. -/
private def changing (name : String) : Bound :=
  .command { name, changes := true }

/-- A command that changes no text and enters no state. -/
private def running (name : String) : Bound :=
  .command { name }

/-- A command of insert state's that changes no text for the grammar and
adds `typed` to the text kept for the last change, for the repeat. -/
private def typing (name typed : String) : Bound :=
  .command { name, typed := some typed }

/-- A command of insert state's that changes no text for the grammar and
restarts the last change as `i`, the command `insert`, once something is
typed after it. -/
private def restarting (name : String) : Bound :=
  .command { name, restarts := some "insert" }

/-- What a visual state binds the pointer press to: the click's command,
`pointer-set-cursor`, entering `normal`, so the selection ends and the
cursor lands at the click in normal state. -/
private def clicking : Bound :=
  .command { name := "pointer-set-cursor", enters := some "normal" }

/-- The motions: each key string, and the motion's vocabulary name. -/
def motions : List (String × Bound) :=
  [("h", .motion "left"), ("j", .motion "down"), ("k", .motion "up"), ("l", .motion "right"),
    ("w", .motion "word-forward"), ("b", .motion "word-backward"), ("e", .motion "word-end"),
    ("W", .motion "bigword-forward"), ("B", .motion "bigword-backward"),
    ("E", .motion "bigword-end"), ("0", .motion "line-start"),
    ("^", .motion "line-first-non-blank"), ("$", .motion "line-end"), ("g g", .motion "first-line"),
    ("G", .motion "last-line"), ("f", .charMotion "find-forward"),
    ("F", .charMotion "find-backward"), ("t", .charMotion "till-forward"),
    ("T", .charMotion "till-backward"), (";", .motion "find-again"),
    (",", .motion "find-again-reverse"), ("n", .motion "search-next"),
    ("N", .motion "search-previous"), ("*", .motion "word-search-forward"),
    ("#", .motion "word-search-backward"), ("/", .promptMotion "search-forward" "/"),
    ("?", .promptMotion "search-backward" "?"), ("%", .motion "matching-bracket"),
    ("`", .charMotion "mark-exact"), ("'", .charMotion "mark-line"),
    ("g e", .motion "word-end-backward"), ("g E", .motion "bigword-end-backward"),
    ("g _", .motion "line-last-non-blank"), ("+", .motion "next-line-first-non-blank"),
    ("RET", .motion "next-line-first-non-blank"), ("-", .motion "previous-line-first-non-blank"),
    ("_", .motion "lines-first-non-blank"), ("|", .motion "to-column"),
    ("}", .motion "paragraph-forward"), ("{", .motion "paragraph-backward"),
    (")", .motion "sentence-forward"), ("(", .motion "sentence-backward"),
    ("] ]", .motion "section-forward"), ("[ [", .motion "section-backward"),
    ("H", .motion "window-top"), ("M", .motion "window-middle"), ("L", .motion "window-bottom"),
    ("g j", .motion "next-visual-line"), ("g k", .motion "previous-visual-line"),
    ("z j", .motion "fold-next"), ("z k", .motion "fold-previous")]

/-- The operator `delete`: it changes text and enters no state. -/
private def delete : Operator :=
  { name := "delete" }

/-- The operator `change`: it changes text and enters insert state. -/
private def change : Operator :=
  { name := "change", enters := some "insert" }

/-- The operator `yank`: it changes no text. -/
private def yank : Operator :=
  { name := "yank", changes := false }

/-- The operator `join`, `J`: it changes text and enters no state. -/
private def join : Operator :=
  { name := "join" }

/-- The operator `join-raw`, `gJ`: it changes text and enters no state. -/
private def joinRaw : Operator :=
  { name := "join-raw" }

/-- The operator `upcase`, `gU`: it changes text and enters no state. -/
private def upcase : Operator :=
  { name := "upcase" }

/-- The operator `downcase`, `gu`: it changes text and enters no state. -/
private def downcase : Operator :=
  { name := "downcase" }

/-- The operator `invert-case`, `g~`: it changes text and enters no
state. -/
private def invertCase : Operator :=
  { name := "invert-case" }

/-- The operator `shift-right`, `>`: it changes text and enters no
state. -/
private def shiftRight : Operator :=
  { name := "shift-right" }

/-- The operator `shift-left`, `<`: it changes text and enters no state. -/
private def shiftLeft : Operator :=
  { name := "shift-left" }

/-- The operator `format`, `gq`: it changes text and enters no state. -/
private def format : Operator :=
  { name := "format" }

/-- The operator `format-keep`, `gw`: it changes text and enters no
state. -/
private def formatKeep : Operator :=
  { name := "format-keep" }

/-- The operator `filter`, `!`: it changes no text itself, so it is not the
last change and `.` does not replay it; it opens the ex line holding the
stretch's range and `!`. -/
private def filter : Operator :=
  { name := "filter", changes := false }

/-- The operators. -/
def operators : List (String × Bound) :=
  [("d", .operator delete), ("c", .operator change), ("y", .operator yank),
    ("=", .operator { name := "indent" }), ("g ~", .operator invertCase),
    ("g u", .operator downcase), ("g U", .operator upcase), (">", .operator shiftRight),
    ("<", .operator shiftLeft), ("g q", .operator format), ("g w", .operator formatKeep),
    ("!", .operator filter)]

/-- The case operators' one-key forms, over the same `Operator` records
`operators` binds `g ~`, `g u` and `g U` to: the visual states' keys `~`,
`u` and `U`, and, in normal state's pending keymaps, the second key of
`g~~`, `guu` and `gUU`, which the grammar takes as the doubled operator
because it is bound to an operator of the waiting one's name
(`Evil/Vim.lean`, "The grammar"). -/
def caseOperators : List (String × Bound) :=
  [("~", .operator invertCase), ("u", .operator downcase), ("U", .operator upcase)]

/-- The format operator's one-key form, `q`, over the `Operator` record
`operators` binds `g q` to: in normal state's pending keymaps only, the
second key of `gqq`, which the grammar takes as the doubled operator because
it is bound to an operator of the waiting one's name (`Evil/Vim.lean`, "The
grammar"). `gww` has no such key: `w` is the word motion there, so `g w w`
is `gw` over a word, a recorded departure; `g w g w` is the doubled form. -/
def formatOperators : List (String × Bound) :=
  [("q", .operator format)]

/-- The text objects: each key string, and the object's vocabulary name. -/
def objects : List (String × Bound) :=
  [("i w", .textObject "inner-word"), ("a w", .textObject "a-word"),
    ("i W", .textObject "inner-bigword"), ("a W", .textObject "a-bigword"),
    ("i \"", .textObject "inner-double-quote"), ("a \"", .textObject "a-double-quote"),
    ("i '", .textObject "inner-single-quote"), ("a '", .textObject "a-single-quote"),
    ("i `", .textObject "inner-backquote"), ("a `", .textObject "a-backquote"),
    ("i (", .textObject "inner-paren"), ("i )", .textObject "inner-paren"),
    ("i b", .textObject "inner-paren"), ("a (", .textObject "a-paren"),
    ("a )", .textObject "a-paren"), ("a b", .textObject "a-paren"),
    ("i [", .textObject "inner-bracket"), ("i ]", .textObject "inner-bracket"),
    ("a [", .textObject "a-bracket"), ("a ]", .textObject "a-bracket"),
    ("i {", .textObject "inner-brace"), ("i }", .textObject "inner-brace"),
    ("i B", .textObject "inner-brace"), ("a {", .textObject "a-brace"),
    ("a }", .textObject "a-brace"), ("a B", .textObject "a-brace"),
    ("i <", .textObject "inner-angle"), ("i >", .textObject "inner-angle"),
    ("a <", .textObject "an-angle"), ("a >", .textObject "an-angle"),
    ("i t", .textObject "inner-tag"), ("a t", .textObject "a-tag"),
    ("i s", .textObject "inner-sentence"), ("a s", .textObject "a-sentence"),
    ("i p", .textObject "inner-paragraph" true), ("a p", .textObject "a-paragraph" true),
    ("a f", .textObject "a-function"), ("i f", .textObject "inner-function"),
    ("a c", .textObject "a-class"), ("i c", .textObject "inner-class"),
    ("a a", .textObject "an-argument"), ("i a", .textObject "inner-argument")]

/-- Normal state's commands, and the register prefix. -/
def normalCommands : List (String × Bound) :=
  [("i", inserting "insert"), ("a", inserting "append"), ("I", inserting "insert-line-start"),
    ("A", inserting "append-line-end"), ("o", inserting "open-below"),
    ("O", inserting "open-above"), ("x", changing "delete-char"), ("p", changing "put-after"),
    ("P", changing "put-before"), ("u", running EvilApi.undoName),
    ("C-r", running EvilApi.redoName), (".", .repeat), (":", running ExApi.name),
    ("v", entering "visual"), ("V", entering "visual-line"), ("\"", .register),
    ("C-g", running ShellApi.interruptName), ("m", .charCommand { name := "set-mark" }),
    ("C-o", running "jump-backward"), ("C-i", running "jump-forward"),
    ("TAB", running "jump-forward"), ("<PrimaryPress>", running "pointer-set-cursor"),
    ("D", .composed delete (.motion "line-end")), ("C", .composed change (.motion "line-end")),
    ("Y", .composed yank .lines), ("S", .composed change .lines),
    ("s", .composed change (.motion "right")), ("X", .composed delete (.motion "left")),
    ("J", .composed join .lines), ("g J", .composed joinRaw .lines),
    ("r", .charCommand { name := "replace-char", changes := true }), ("~", changing "invert-char"),
    ("C-a", changing "increment-number"), ("C-x", changing "decrement-number"),
    ("R", replacing "replace-state")]

/-- Insert state's commands: the key that returns to normal state, and the
editing keys. -/
def insertCommands : List (String × Bound) :=
  [("<Escape>", entering "normal"), ("<Backspace>", typing "insert-delete-backward" backspaceTyped),
    ("C-w", typing "insert-delete-word-backward" wordDeleteTyped),
    ("RET", running AtPointApi.returnName), ("TAB", running AtPointApi.tabName),
    ("<ArrowLeft>", restarting "insert-left"), ("<ArrowRight>", restarting "insert-right"),
    ("<ArrowUp>", restarting "insert-up"), ("<ArrowDown>", restarting "insert-down"),
    ("C-SPC", running AtPointApi.completeName), ("C-n", running AtPointApi.nextName),
    ("C-p", running AtPointApi.previousName), ("S-TAB", running AtPointApi.backtabName),
    ("C-g", running AtPointApi.quitName), ("<PrimaryPress>", restarting "pointer-set-cursor"),
    ("<WheelDown>", restarting "wheel-scroll-down"), ("<WheelUp>", restarting "wheel-scroll-up"),
    ("C-k", restarting KillRingApi.killLineName), ("C-y", restarting KillRingApi.yankName),
    ("M-y", restarting KillRingApi.yankPopName)]

/-- Replace state's own commands, walked before insert state's table, which
it shares for every other key: `<Backspace>`, which restores what the
session overwrote. -/
def replaceCommands : List (String × Bound) :=
  [("<Backspace>", typing "replace-delete-backward" backspaceTyped)]

/-- The commands of the character-wise visual state, and the register
prefix. -/
def visualCommands : List (String × Bound) :=
  [("<Escape>", entering "normal"), ("v", entering "normal"), ("V", entering "visual-line"),
    ("\"", .register), ("<PrimaryPress>", clicking)]

/-- The commands of the line-wise visual state, and the register prefix. -/
def visualLineCommands : List (String × Bound) :=
  [("<Escape>", entering "normal"), ("V", entering "normal"), ("v", entering "visual"),
    ("\"", .register), ("<PrimaryPress>", clicking)]

/-- The commands of the state the minibuffer's view is in: the key that
accepts the prompt, the key that cancels it, the keys that move to the
next and to the previous of its candidates, the key that puts a candidate
in the input, the key that deletes backward,
the two that move the bar, and the key that deletes to the input's
start. -/
def minibufferCommands : List (String × Bound) :=
  [("RET", running MinibufferApi.acceptName), ("<Escape>", running MinibufferApi.cancelName),
    ("TAB", running MinibufferApi.insertName), ("C-n", running MinibufferApi.nextName),
    ("C-p", running MinibufferApi.previousName),
    ("<Backspace>", running MinibufferApi.deleteBackwardName), ("<ArrowLeft>", .motion "left"),
    ("<ArrowRight>", .motion "right"), ("C-u", running MinibufferApi.deleteToStartName),
    ("<ArrowUp>", running MinibufferApi.historyOlderName),
    ("<ArrowDown>", running MinibufferApi.historyNewerName),
    ("S-<ArrowUp>", running MinibufferApi.previousName),
    ("S-<ArrowDown>", running MinibufferApi.nextName),
    ("<PageUp>", running MinibufferApi.previousName),
    ("<PageDown>", running MinibufferApi.nextName)]

/-- The window commands' keys, Vim 9.1's under `C-w` (`CTRL-W`): each key
string, and the name of the window command it runs
(the names are the interface package's, `WindowCommandsApi`,
`packages/window-commands-api/`). Where tmux's tab keys win, `C-w n`,
`C-w p`, `C-w c` and `C-w w` (`tabKeys`), Vim's commands keep their
control spellings, `C-w C-n`, `C-w C-p`, `C-w C-c` and `C-w C-w`. It is
data a config can bind too: `for (keys, name) in Vim.Default.windowKeys do
bindKey keys name` puts the window commands in every state. -/
def windowKeys : List (String × String) :=
  [("C-w s", WindowCommandsApi.splitName), ("C-w S", WindowCommandsApi.splitName),
    ("C-w C-s", WindowCommandsApi.splitName), ("C-w v", WindowCommandsApi.splitVerticallyName),
    ("C-w C-v", WindowCommandsApi.splitVerticallyName), ("C-w C-n", WindowCommandsApi.newName),
    ("C-w C-c", WindowCommandsApi.closeName), ("C-w q", WindowCommandsApi.quitName),
    ("C-w C-q", WindowCommandsApi.quitName), ("C-w o", WindowCommandsApi.onlyName),
    ("C-w C-o", WindowCommandsApi.onlyName), ("C-w h", WindowCommandsApi.leftName),
    ("C-w C-h", WindowCommandsApi.leftName), ("C-w <ArrowLeft>", WindowCommandsApi.leftName),
    ("C-w <Backspace>", WindowCommandsApi.leftName), ("C-w j", WindowCommandsApi.downName),
    ("C-w C-j", WindowCommandsApi.downName), ("C-w <ArrowDown>", WindowCommandsApi.downName),
    ("C-w k", WindowCommandsApi.upName), ("C-w C-k", WindowCommandsApi.upName),
    ("C-w <ArrowUp>", WindowCommandsApi.upName), ("C-w l", WindowCommandsApi.rightName),
    ("C-w C-l", WindowCommandsApi.rightName), ("C-w <ArrowRight>", WindowCommandsApi.rightName),
    ("C-w C-w", WindowCommandsApi.nextName), ("C-w W", WindowCommandsApi.previousName),
    ("C-w t", WindowCommandsApi.topName), ("C-w C-t", WindowCommandsApi.topName),
    ("C-w b", WindowCommandsApi.bottomName), ("C-w C-b", WindowCommandsApi.bottomName),
    ("C-w C-p", WindowCommandsApi.lastName), ("C-w x", WindowCommandsApi.exchangeName),
    ("C-w C-x", WindowCommandsApi.exchangeName), ("C-w r", WindowCommandsApi.rotateName),
    ("C-w C-r", WindowCommandsApi.rotateName), ("C-w R", WindowCommandsApi.rotateBackName),
    ("C-w =", WindowCommandsApi.balanceName), ("C-w +", WindowCommandsApi.tallerName),
    ("C-w -", WindowCommandsApi.shorterName), ("C-w >", WindowCommandsApi.widerName),
    ("C-w <", WindowCommandsApi.narrowerName), ("C-w z", WindowCommandsApi.zoomName),
    ("C-w m", WindowCommandsApi.promoteName), ("C-w M", WindowCommandsApi.demoteName),
    ("C-w ,", WindowCommandsApi.mainMoreName), ("C-w .", WindowCommandsApi.mainFewerName),
    ("C-w H", WindowCommandsApi.edgeLeftName), ("C-w J", WindowCommandsApi.edgeBottomName),
    ("C-w K", WindowCommandsApi.edgeTopName), ("C-w L", WindowCommandsApi.edgeRightName),
    ("C-w F", WindowCommandsApi.floatName)]

/-- The window commands' keys as a table of normal state's: each runs its
command, which changes no text and enters no state. -/
def windowCommands : List (String × Bound) :=
  windowKeys.map fun (keys, name) => (keys, running name)

/-- The tab commands' keys, tmux's under `C-w` (the table `edmacs` settled
on): each key string, and the name of the tab command it runs
(the names are the interface package's, `TabCommandsApi`,
`packages/tab-commands-api/`). `C-w n` and `C-w p` go to the next and the
previous tab, `C-w c` makes one, `C-w &` closes one, `C-w w` switches to one
by name, and `C-w 1` to `C-w 9` go to the tab of that number, so a digit
after `C-w` is a key, not a count. Vim's commands of `C-w n`, `C-w p`,
`C-w c` and `C-w w` keep their control spellings (`windowKeys`).
`tab-rename` and the moves have no default key. It is data a config can
bind too: `for (keys, name) in Vim.Default.windowKeys ++ Vim.Default.tabKeys
do bindKey keys name` puts the window and tab commands in every state. -/
def tabKeys : List (String × String) :=
  [("C-w n", TabCommandsApi.nextName), ("C-w p", TabCommandsApi.previousName),
      ("C-w c", TabCommandsApi.newName), ("C-w &", TabCommandsApi.closeName),
      ("C-w w", TabCommandsApi.switchName)] ++
    (List.range 9).map fun index => (s!"C-w {index + 1}", TabCommandsApi.selectName (index + 1))

/-- The tab commands' keys as a table of normal state's: each runs its
command, which changes no text and enters no state. -/
def tabCommands : List (String × Bound) :=
  tabKeys.map fun (keys, name) => (keys, running name)

/-- The commands that scroll a view, of normal state and the visual states:
each changes no text and enters no state. -/
def scrollCommands : List (String × Bound) :=
  [("C-d", running "scroll-down"), ("C-u", running "scroll-up"),
    ("C-f", running "scroll-page-down"), ("C-b", running "scroll-page-up"),
    ("z t", running "scroll-line-to-top"), ("z z", running "scroll-line-to-center"),
    ("z b", running "scroll-line-to-bottom"),
    ("z RET", running "scroll-line-to-top-first-non-blank"),
    ("z .", running "scroll-line-to-center-first-non-blank"),
    ("z -", running "scroll-line-to-bottom-first-non-blank"), ("C-e", running "scroll-line-down"),
    ("C-y", running "scroll-line-up"), ("<WheelDown>", running "wheel-scroll-down"),
    ("<WheelUp>", running "wheel-scroll-up")]

/-- The fold commands of normal state, Vim 9.1's `z` keys over the names the
core declares (`Folds`, `Editor/Folds.lean`, registered by the package
`fold-commands`): `z a` toggles the fold at the cursor, `z o` opens it,
`z c` closes it, `z R` opens every fold of the buffer and `z M` closes
every one. Each changes no text and enters no state. -/
def foldCommands : List (String × Bound) :=
  [("z a", running Folds.toggleName), ("z o", running Folds.openName),
    ("z c", running Folds.closeName), ("z R", running Folds.openAllName),
    ("z M", running Folds.closeAllName)]

/-- What Select All runs as in normal, insert and the visual states: the
command `select-all`, entering `visual-line`. -/
private def selectAllRun : String × Edit :=
  (Clipboard.selectAllName,
    .run { name := Clipboard.selectAllName, enters := some "visual-line" } none none)

/-- Normal state's run table: Paste is `"+P`, and Select All enters
`visual-line`. -/
def normalRuns : List (String × Edit) :=
  [(Clipboard.pasteName, .run { name := "put-before", changes := true } none (some "+")),
    selectAllRun]

/-- Insert state's run table: Select All enters `visual-line`. -/
def insertRuns : List (String × Edit) :=
  [selectAllRun]

/-- The run table of the two visual states: Copy is `"+y`, Cut `"+d`, Paste
the operator `replace` over the selection from `+`, and Select All enters
`visual-line`. -/
def visualRuns : List (String × Edit) :=
  [(Clipboard.copyName, .operate { name := "yank", changes := false } .selection none (some "+")),
    (Clipboard.cutName, .operate { name := "delete" } .selection none (some "+")),
    (Clipboard.pasteName, .operate { name := "replace" } .selection none (some "+")), selectAllRun]

/-- The keymap that binds each key string of `table` to what is beside it,
described by the row of `descs` whose key string parses to the same
chords, if one does. A string `Key.parse` refuses binds nothing. -/
def keymap (table : List (String × Bound)) (descs : List (String × String) := []) : Keymap Bound :=
  let parsed (text : String) : Option (List Key) := (Key.parse text).toOption
  let describe (keys : List Key) : Option String :=
    (descs.find? fun (text, _) => parsed text == some keys).map (·.2)
  Keymap.ofDescribed
    (table.filterMap fun (text, bound) =>
      (parsed text).map fun keys => (keys, bound, describe keys))

/-- The default registry of Vim states (the table in the module docs). -/
def states : States :=
  { initial :=
      { name := SchemeState.normal.name
        keymaps :=
          [normalCommands, windowCommands, tabCommands, scrollCommands, foldCommands, operators,
                motions].map
            keymap
        pending :=
          [objects, scrollCommands, operators, caseOperators, formatOperators, motions].map keymap
        runs := normalRuns }
    others :=
      [{  name := SchemeState.insert.name
          keymaps := [keymap insertCommands]
          cursor := .bar
          insertsText := true
          shape := .exclusive
          runs := insertRuns },
        { name := SchemeState.replace.name
          keymaps := [keymap replaceCommands, keymap insertCommands]
          cursor := .underline
          insertsText := true
          overwrites := true
          shape := .exclusive
          runs := insertRuns },
        { name := SchemeState.visual.name
          keymaps :=
            [visualCommands, scrollCommands, operators, caseOperators, motions, objects].map keymap
          operatesOnSelection := true
          lineObjectEnters := some SchemeState.visualLine.name
          runs := visualRuns },
        { name := SchemeState.visualLine.name
          keymaps :=
            [visualLineCommands, scrollCommands, operators, caseOperators, motions, objects].map
              keymap
          operatesOnSelection := true
          shape := .line
          objectEnters := some "visual"
          runs := visualRuns },
        { name := SchemeState.minibuffer.name
          keymaps := [keymap minibufferCommands]
          cursor := .bar
          insertsText := true
          shape := .exclusive }]
    minibuffer := some "minibuffer" }

/-- The role table: each registered role and the key string it is on. -/
def roles : List (Role × String) :=
  [(Role.nextItem, "j"), (Role.previousItem, "k"), (Role.activate, "RET"), (Role.quit, "q"),
    (Role.refresh, "g r"), (Role.toggle, "TAB"), (Role.mark, "m"), (Role.nextLink, "] l"),
    (Role.previousLink, "[ l")]

/-- The leader, as a key string: `SPC`, Doom's. -/
def leader : String :=
  "SPC"

/-- The localleader, as a key string over the leader: `<leader> m`,
Doom's. -/
def localLeader : String :=
  "<leader> m"

/-- The role table, the leader and the localleader as the scheme takes them,
as chords, and the localleader as strokes (`Key.parseStrokes`). A string
`Key.parse` refuses puts its role on no key. -/
def modeKeys : ModeKeys :=
  { roles :=
      roles.filterMap fun (role, text) =>
        match Key.parse text with
        | .ok keys => some (role, keys)
        | .error _ => none
    leader := (Key.parse leader).toOption.getD []
    localLeader := (Key.parseStrokes localLeader).toOption.getD [] }

/-- The Vim scheme that ships: the grammar over the default states, with the
default role table, leader and localleader. -/
def scheme : InputScheme :=
  Vim.scheme states modeKeys

end Editor.Vim.Default
