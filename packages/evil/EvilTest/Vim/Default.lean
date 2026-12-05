import AtPointApi
import Editor.Completion.AtPoint
import Editor.Config.Packages
import Editor.Event
import Editor.Face
import Editor.Face.Vocabulary
import Editor.Folds
import Editor.InputScheme
import Editor.Keymap
import Editor.Role
import Editor.Scene
import Editor.Test.AtPoint
import Editor.Test.Keys
import Editor.Test.Minibuffer
import Editor.Text
import Editor.Theme.Check
import Evil.Compiled
import Evil.Pointer
import Evil.Vim
import Evil.Vim.Default
import EvilApi
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.Vim
import KillRingApi
import KillRingApiTest.Fake
import MinibufferApi
import ShellApi
import TabCommandsApi
import WindowCommandsApi

/-!
# Model tests: `Evil/Vim/Default.lean`

The model tests of `Evil/Vim/Default.lean`: `vimDefaultChecks` and
`vimDefaultFoldChecks`.
The root module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- The record of the default Vim state view 0 is in after the keys `text`
names. -/
def vimDefaultRecord (text : String) : Vim.StateRecord :=
  (vimDefault text).1.record Vim.Default.states ⟨0⟩

/-- The keys the default Vim scheme reports as pending after the keys
`text` names, keys for view 0 with no active keymaps. -/
def vimDefaultPending (text : String) : List Key :=
  (Vim.scheme Vim.Default.states).pending (vimDefault text).1

/-- Whether each of `texts` runs a command under the default Vim scheme,
each a command of another name. -/
def vimDefaultCommands (texts : List String) : Bool :=
  let names := (texts.filterMap vimDefaultCommand).map (·.name)
  names.length == texts.length && names.eraseDups.length == texts.length

/-- A mode with one suffix, `x`, for the leader checks. -/
def vimListing : Mode :=
  { name := "listing", locals := [("x", "listing-run")] }

/-- The active keymaps of a view whose buffer has `vimListing`, under the
Vim scheme that ships: the mode's keymaps for it. -/
def vimListingMaps (_ : ViewId) : List (Keymap Vim.Bound) :=
  vimListing.keymaps Vim.Default.scheme

/-- The checks of the Vim scheme's default states and bindings
(`Evil/Vim/Default.lean`). They observe the defaults through
the grammar, by what the default keys parse to, and restate no table: a
check names a key, and no vocabulary or command name. -/
def vimDefaultChecks : List Check :=
  [{  name := "the Vim scheme lists the cursor face of each of its states"
      run :=
        let states := Vim.Default.states.initial :: Vim.Default.states.others
        pure
          (!states.isEmpty &&
            Vim.Default.scheme.cursorFaces == states.map (Vim.cursorFace ·.name)) },
    { name :=
        "a primary press runs the command evil registers for it (Evil.pointerSetCursorName) in normal, insert, visual and visual-line state, keeping normal and insert state and entering normal from the visual states; an active binding of <PrimaryPress> runs in its place in each"
      run :=
        let scheme := Vim.Default.scheme
        let noMaps (_ : ViewId) : List (Keymap Vim.Bound) := []
        let other (_ : ViewId) : List (Keymap Vim.Bound) :=
          [Keymap.ofList [(keys "<PrimaryPress>", scheme.command "other")]]
        let pressed (before : String) (maps : ViewId → List (Keymap Vim.Bound)) :
          Option String × String :=
          let text := if before.isEmpty then "<PrimaryPress>" else s!"{before} <PrimaryPress>"
          let (state, yields) := scheme.feed maps ⟨0⟩ scheme.init (keys text)
          ((yields.getLast?.join).map (·.command), Vim.State.stateOf Vim.Default.states state ⟨0⟩)
        let name := Evil.pointerSetCursorName
        pure
          (["", "i", "v", "V"].map (pressed · noMaps) ==
              [(some name, "normal"), (some name, "insert"), (some name, "normal"),
                (some name, "normal")] &&
            ["", "i", "v"].all fun before => (pressed before other).1 == some "other") },
    { name :=
        "the wheel's keys run the commands evil registers for them (Evil.wheelScrollDownName, Evil.wheelScrollUpName) in normal, insert, visual and visual-line state, each keeping its state, and insert state's restart the last change as i"
      run :=
        let scheme := Vim.Default.scheme
        let noMaps (_ : ViewId) : List (Keymap Vim.Bound) := []
        let wheeled (before key : String) : Option String × String :=
          let text := if before.isEmpty then key else s!"{before} {key}"
          let (state, yields) := scheme.feed noMaps ⟨0⟩ scheme.init (keys text)
          ((yields.getLast?.join).map (·.command), Vim.State.stateOf Vim.Default.states state ⟨0⟩)
        let down := Evil.wheelScrollDownName
        let up := Evil.wheelScrollUpName
        pure
          (["", "i", "v", "V"].map (wheeled · "<WheelDown>") ==
              [(some down, "normal"), (some down, "insert"), (some down, "visual"),
                (some down, "visual-line")] &&
            ["", "i", "v", "V"].map (wheeled · "<WheelUp>") ==
              [(some up, "normal"), (some up, "insert"), (some up, "visual"),
                (some up, "visual-line")] &&
            Vim.Default.insertCommands.lookup "<WheelDown>" ==
              some (.command { name := down, restarts := some "insert" }) &&
            Vim.Default.insertCommands.lookup "<WheelUp>" ==
              some (.command { name := up, restarts := some "insert" })) },
    { name :=
        "every cursor face the Vim scheme draws is a cursor face of the vocabulary, which every shipped theme is held to"
      run := pure ((Themes.cursorFaces Vim.Default.scheme).all Face.cursorNames.contains) },
    { name :=
        "every face the Vim scheme that ships reports, and each state's badge, is in the vocabulary, and it has as many states as a theme written from a palette colours"
      run :=
        let scheme := Vim.Default.scheme
        let fed (text : String) : Vim.State :=
          (scheme.feed (fun _ => []) ⟨0⟩ scheme.init (keys text)).1
        let told : Vim.State := scheme.openMinibuffer ⟨0⟩ scheme.init
        let reports :=
          #[scheme.init, fed "i", fed "R", fed "v", fed "V", told].map (scheme.report · ⟨0⟩)
        let states := Vim.Default.states.initial :: Vim.Default.states.others
        let drawn :=
          reports.map (·.cursor.face) ++ reports.flatMap (·.status.map (·.face)) ++
            states.toArray.map (Vim.cursorFace ·.name)
        pure
          (drawn.all Face.vocabularyNames.contains &&
            (reports.map (·.cursor.face)).toList.eraseDups.length == states.length &&
            states.all (fun state => Face.vocabularyNames.contains (Vim.stateFace state.name)) &&
            states.length == Theme.cursorStates.size) },
    { name :=
        "under the Vim scheme that ships, a mode's suffix is reached at SPC m and the suffix in normal state, SPC m alone is pending, and in insert state SPC m and the suffix are typed text"
      run :=
        let parsed := vimParsed "SPC m x" vimListingMaps (states := Vim.Default.states)
        let begun := vimParsed "SPC m" vimListingMaps (states := Vim.Default.states)
        let inserted :=
          vimParsedFrom (vimDefault "i").1 "SPC m x" vimListingMaps (states := Vim.Default.states)
        pure
          (parsed.2 == [.nothing, .nothing, .edit (.run { name := "listing-run" } none none)] &&
            begun.1.typed == keys "SPC m" &&
            inserted.2 == [.text " ", .text "m", .text "x"]) },
    { name :=
        "the Vim scheme that ships has its leader on SPC and its localleader on SPC m, and a config's leader moves the localleader with it"
      run :=
        pure
          (Vim.Default.scheme.leader == keys "SPC" &&
            Vim.Default.scheme.leaders == { leader := keys "SPC", localLeader := keys "SPC m" } &&
            Vim.Default.scheme.leaders (some (keys "\\")) ==
              { leader := keys "\\", localLeader := keys "\\ m" }) },
    { name :=
        "the Vim scheme that ships, and the scheme evil supplies, are named as evil-api names the Vim scheme, the name a mode's hand-tuned keys for it give"
      run :=
        pure
          (Vim.Default.scheme.name == EvilApi.schemeName &&
            Evil.scheme.name == EvilApi.schemeName &&
            Evil.scheme.scheme.name == EvilApi.schemeName) },
    { name :=
        "under the Vim scheme that ships, beside a mode's tuned keys: the tuned g h, the role's g r and the state's g g each complete; z t still scrolls beside a tuned Z; j and k still move; and the tuned ? runs the mode's command, not the search prompt"
      run :=
        let scheme := Vim.Default.scheme
        let tuned (_ : ViewId) : List (Keymap Vim.Bound) := vimTuning.keymaps scheme
        let noMaps (_ : ViewId) : List (Keymap Vim.Bound) := []
        let fed (maps : ViewId → List (Keymap Vim.Bound)) (text : String) : Option Invocation :=
          ((scheme.feed maps ⟨0⟩ scheme.init (keys text)).2.getLast?).join
        let same (text : String) : Bool :=
          (fed noMaps text).isSome && fed tuned text == fed noMaps text
        pure
          ((fed tuned "g h").map (·.command) == some "tuning-up" &&
            (fed tuned "g r").map (·.command) == some "tuning-refresh" &&
            (fed tuned "Z").map (·.command) == some "tuning-stash" &&
            (fed tuned "?").map (·.command) == some "tuning-help" &&
            (fed noMaps "?").map (·.command) == some Vim.askCommand &&
            ["g g", "z t", "j", "k"].all same) },
    { name :=
        "under the Vim scheme that ships, in visual-line state after V, a mode's tuned s yields what its suffix SPC m s yields, and leaves the state visual-line as the suffix does"
      run :=
        let scheme := Vim.Default.scheme
        let tuned (_ : ViewId) : List (Keymap Vim.Bound) := vimTuning.keymaps scheme
        let fed (text : String) : Option Invocation × String :=
          let (state, yields) := scheme.feed tuned ⟨0⟩ scheme.init (keys text)
          ((yields.getLast?).join, Vim.State.stateOf Vim.Default.states state ⟨0⟩)
        pure
          ((fed "V s").1.map (·.command) == some "tuning-s" && fed "V s" == fed "V SPC m s" &&
            (fed "V s").2 == "visual-line") },
    { name := "each state config can name for a binding is a state of the Vim scheme that ships"
      run :=
        let records := Vim.Default.states.initial :: Vim.Default.states.others
        pure <|
          [SchemeState.normal, .insert, .visual, .visualLine, .minibuffer].all fun state =>
            records.any (·.name == state.name) },
    { name :=
        "after an operator's key, i or a and the key after it are a text object, the operator's target: i alone still runs the command that enters insert, d i <Escape> and d i x reset and leave nothing pending, the counts of 2 d 3 i w multiply, a register named before the operator is kept, and d z t still yields nothing and leaves nothing pending"
      run :=
        let objectOver (text : String) : Option (String × Option Nat × Option String) :=
          match vimDefaultEdit text with
          | some (.operate _ (.textObject name) count register) => some (name, count, register)
          | _ => none
        let resets (text : String) : Bool :=
          (vimDefault text).2.getLast? == some .nothing && (vimDefault text).1.typed == []
        pure
          ((objectOver "d i w").isSome && (objectOver "c a (").isSome &&
            (objectOver "y i \"").isSome &&
            (vimDefaultCommand "i").bind (·.enters) == some (vimDefaultRecord "i").name &&
            (vimDefaultRecord "i").insertsText &&
            resets "d i <Escape>" &&
            resets "d i x" &&
            resets "d z t" &&
            (objectOver "2 d 3 i w").map (·.2.1) == some (some 6) &&
            (objectOver "\" a d a w").map (·.2.2) == some (some "a")) },
    { name :=
        "each alias of a block object after an operator yields what its primary key yields: i ) and i b as i (, a ) and a b as a (, i ] as i [, a ] as a [, i } and i B as i {, a } and a B as a {, i > as i <, a > as a <"
      run :=
        let aliases :=
          [("i )", "i ("), ("i b", "i ("), ("a )", "a ("), ("a b", "a ("), ("i ]", "i ["),
            ("a ]", "a ["), ("i }", "i {"), ("i B", "i {"), ("a }", "a {"), ("a B", "a {"),
            ("i >", "i <"), ("a >", "a <")]
        pure <|
          aliases.all fun (alias, primary) =>
            (vimDefaultEdit s!"d {alias}").isSome &&
              vimDefaultEdit s!"d {alias}" == vimDefaultEdit s!"d {primary}" &&
              vimDefaultEdit s!"d {alias}" != vimDefaultEdit "d i w" },
    { name :=
        "after an operator, i < and a < are the angle-bracket blocks and i t and a t the tag objects, each its own object; and v i t selects, leaving the view in v's state"
      run :=
        let objectOver (text : String) : Option String :=
          match vimDefaultEdit text with
          | some (.operate _ (.textObject name) _ _) => some name
          | _ => none
        pure
          (objectOver "d i <" == some "inner-angle" && objectOver "d a <" == some "an-angle" &&
            objectOver "d i t" == some "inner-tag" &&
            objectOver "d a t" == some "a-tag" &&
            (match vimDefaultEdit "v i t" with
            | some (.select _ _) => true
            | _ => false) &&
            (vimDefaultRecord "v i t").name == (vimDefaultRecord "v").name) },
    { name :=
        "in a visual state a text object's keys select it: v i w yields an edit that is not the last change and leaves the view in v's state, v 2 i w carries the count, a register named before it is dropped, and V a ( leaves the view in v's state"
      run :=
        let selects (text : String) : Option (Option Nat) :=
          match vimDefaultEdit text with
          | some (.select _ count) => some count
          | _ => none
        pure
          (selects "v i w" == some none && (vimDefault "v i w").1.lastChange == none &&
            (vimDefaultRecord "v i w").name == (vimDefaultRecord "v").name &&
            selects "v 2 i w" == some (some 2) &&
            selects "v \" a i w" == some none &&
            (vimDefault "v \" a i w").1.register == none &&
            selects "V a (" == some none &&
            (vimDefaultRecord "V a (").name == (vimDefaultRecord "v").name &&
            (vimDefaultRecord "V").name != (vimDefaultRecord "v").name) },
    { name :=
        "the line-wise text objects i p and a p select into V's state, from v's and from V's, and i s and a s, as every other object, into v's state, from V's too"
      run :=
        pure
          ((vimDefaultRecord "v i p").name == (vimDefaultRecord "V").name &&
            (vimDefaultRecord "v a p").name == (vimDefaultRecord "V").name &&
            (vimDefaultRecord "V i p").name == (vimDefaultRecord "V").name &&
            (vimDefaultRecord "V a p").name == (vimDefaultRecord "V").name &&
            (vimDefaultRecord "V i s").name == (vimDefaultRecord "v").name &&
            (vimDefaultRecord "v a s").name == (vimDefaultRecord "v").name) },
    { name :=
        "C-g in the initial state runs the interrupt command, which changes no text and enters no state"
      run :=
        pure
          ((vimDefaultCommand "C-g").map
              (fun command => (command.name, command.changes, command.enters)) ==
            some (ShellApi.interruptName, false, none)) },
    { name := "every row of each default table binds its keys, and no table is empty"
      run :=
        pure <|
          [Vim.Default.motions, Vim.Default.operators, Vim.Default.objects,
                Vim.Default.normalCommands, Vim.Default.insertCommands, Vim.Default.visualCommands,
                Vim.Default.visualLineCommands, Vim.Default.minibufferCommands,
                Vim.Default.scrollCommands, Vim.Default.caseOperators,
                Vim.Default.formatOperators].all
            fun table =>
            !table.isEmpty && (Vim.Default.keymap table).bindings.length == table.length },
    { name :=
        "each of the default keys C-d C-u C-f C-b C-e C-y runs a command of its own that changes no text and enters no state, in the initial state and, the same command, in each visual state, which the view stays in; a count typed before one is that command's count; after an operator's key each yields nothing and drops the operator; in the state i enters none runs a command but C-y, which runs yank; and in the minibuffer's state C-d C-f C-b C-e C-y run none and C-u runs the minibuffer's command that deletes to the input's start"
      run :=
        let scrollKeys := ["C-d", "C-u", "C-f", "C-b", "C-e", "C-y"]
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ Vim.Default.scheme.init
        let runsNone (parsed : List Vim.Parsed) : Bool :=
          match parsed.getLast? with
          | some (.edit _) => false
          | _ => true
        pure
          (vimDefaultCommands scrollKeys &&
            scrollKeys.all fun text =>
              let command := vimDefaultCommand text
              (vimDefault text).1.current == [] && (vimDefault text).1.lastChange == none &&
                (["v", "V"].all fun state =>
                  vimDefaultCommand s!"{state} {text}" == command &&
                    (vimDefault s!"{state} {text}").1.current == (vimDefault state).1.current &&
                    (vimDefault s!"{state} {text}").1.lastChange == none) &&
                (match vimDefaultEdit s!"5 {text}" with
                | some (.run counted (some 5) none) => some counted == command
                | _ => false) &&
                (vimDefault s!"d {text}").2.getLast? == some .nothing &&
                vimDefaultEdit s!"d {text} w" == vimDefaultEdit "w" &&
                (vimDefaultEdit "w").isSome &&
                (if text == "C-y" then
                  match (vimDefault s!"i {text}").2.getLast? with
                  | some (.edit (.run command _ _)) => command.name == KillRingApi.yankName
                  | _ => false
                else runsNone (vimDefault s!"i {text}").2) &&
                let inMinibuffer :=
                  (vimParsedFrom told text (view := ⟨5⟩) (states := Vim.Default.states)).2
                if text == "C-u" then
                  match inMinibuffer.getLast? with
                  | some (.edit (.run command none none)) =>
                    command.name == Test.Minibuffer.deleteToStartName
                  | _ => false
                else runsNone inMinibuffer) },
    { name :=
        "in the minibuffer's state <ArrowLeft> and <ArrowRight> yield a move by the motions left and right, with no count"
      run :=
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ Vim.Default.scheme.init
        let moved (text : String) : Option Vim.Edit :=
          match
            (vimParsedFrom told text (view := ⟨5⟩) (states := Vim.Default.states)).2.getLast? with
          | some (.edit edit) => some edit
          | _ => none
        pure
          (moved "<ArrowLeft>" == some (.move "left" none) &&
            moved "<ArrowRight>" == some (.move "right" none)) },
    { name :=
        "each of the default keys <Backspace> RET TAB <ArrowLeft> <ArrowRight> <ArrowUp> <ArrowDown>, after i, runs a command of its own that leaves the view in the state i enters and does not replace the last change"
      run :=
        let editingKeys :=
          ["<Backspace>", "RET", "TAB", "<ArrowLeft>", "<ArrowRight>", "<ArrowUp>", "<ArrowDown>"]
        pure
          (vimDefaultCommands (editingKeys.map (s!"i {·}")) &&
            editingKeys.all fun text =>
              (vimDefault s!"i {text}").1.current == (vimDefault "i").1.current &&
                (vimDefault s!"i {text}").1.lastChange == (vimDefault "i").1.lastChange) },
    { name :=
        "<Backspace> in a session is kept with its typed text, in the order typed, for a repeat, as the backspace character; RET and TAB add nothing by their keys: what their commands type reaches the recording as committed text (`EditorState.retyped`)"
      run :=
        pure
          ((vimDefault "i x <Backspace> y").1.inserted == some "x\x08y" &&
            (vimDefault "i x RET y").1.inserted == some "xy" &&
            (vimDefault "i x TAB y").1.inserted == some "xy" &&
            (Vim.Default.scheme.committed ⟨0⟩ "\n" (vimDefault "i x").1).inserted == some "x\n" &&
            (vimDefault "c w <Backspace> <Backspace> y").1.inserted == some "\x08\x08y" &&
            (vimDefault "c w <Backspace>").1.lastChange == (vimDefault "c w").1.lastChange) },
    { name :=
        "an arrow key in a session restarts the last change as i once something is typed after it, as Vim 9.1's ins-special-special says: the text kept is what was typed since; with nothing typed after it the last change and its text stay as they were"
      run :=
        let arrows := ["<ArrowLeft>", "<ArrowRight>", "<ArrowUp>", "<ArrowDown>"]
        pure
          (arrows.all fun arrow =>
            (vimDefault s!"i x {arrow} y").1.inserted == some "y" &&
              (vimDefault s!"A x {arrow} y").1.lastChange == (vimDefault "i").1.lastChange &&
              (vimDefault s!"c w x {arrow} y z").1.inserted == some "yz" &&
              (vimDefault s!"c w x {arrow} <Backspace>").1.inserted == some "\x08" &&
              (vimDefault s!"c w x {arrow} C-w").1.lastChange == (vimDefault "i").1.lastChange &&
              (vimDefault s!"c w x {arrow}").1.inserted == some "x" &&
              (vimDefault s!"c w x {arrow} <Escape>").1.lastChange ==
                (vimDefault "c w").1.lastChange &&
              (vimDefault s!"c w x {arrow} <Escape> y").1.inserted == some "x") },
    { name :=
        "insert state binds C-SPC, C-n, C-p, TAB, S-TAB, RET and C-g to the at-point commands, each changing no text for the grammar; the minibuffer state binds TAB to minibuffer-insert, C-n and C-p to next and previous, the arrows up and down to the history's commands, their shifted keys and the page keys to previous and next, and S-TAB to nothing"
      run :=
        pure <|
          let bound :=
            [("C-SPC", AtPointApi.completeName), ("C-n", AtPointApi.nextName),
              ("C-p", AtPointApi.previousName), ("TAB", AtPointApi.tabName),
              ("S-TAB", AtPointApi.backtabName), ("RET", AtPointApi.returnName),
              ("C-g", AtPointApi.quitName)]
          (bound.all fun (key, name) =>
              (vimDefaultCommand s!"i {key}").any fun command =>
                command.name == name && !command.changes && command.enters.isNone &&
                  command.typed.isNone &&
                  command.restarts.isNone) &&
            (bound.all fun (key, name) =>
              Vim.Default.insertCommands.any fun
                | (text, .command command) => text == key && command.name == name
                | _ => false) &&
            Vim.Default.minibufferCommands.map
                (fun (key, bound) =>
                  (key,
                    match bound with
                    | .command command => command.name
                    | _ => "")) ==
              [("RET", MinibufferApi.acceptName), ("<Escape>", MinibufferApi.cancelName),
                ("TAB", MinibufferApi.insertName), ("C-n", MinibufferApi.nextName),
                ("C-p", MinibufferApi.previousName),
                ("<Backspace>", MinibufferApi.deleteBackwardName), ("<ArrowLeft>", ""),
                ("<ArrowRight>", ""), ("C-u", MinibufferApi.deleteToStartName),
                ("<ArrowUp>", MinibufferApi.historyOlderName),
                ("<ArrowDown>", MinibufferApi.historyNewerName),
                ("S-<ArrowUp>", MinibufferApi.previousName),
                ("S-<ArrowDown>", MinibufferApi.nextName), ("<PageUp>", MinibufferApi.previousName),
                ("<PageDown>", MinibufferApi.nextName)] },
    { name :=
        "insert state binds C-k to kill-line, kill-ring-api's name, changing no text for the grammar, entering no state and restarting the last change as i once something is typed after it"
      run :=
        pure <|
          ((vimDefaultCommand "i C-k").any fun command =>
              command.name == KillRingApi.killLineName && !command.changes &&
                command.enters.isNone &&
                command.typed.isNone &&
                command.restarts == some "insert") &&
            Vim.Default.insertCommands.any fun
              | (text, .command command) =>
                text == "C-k" && command.name == KillRingApi.killLineName
              | _ => false },
    { name :=
        "C-k in a session keeps, for a repeat, what was typed after it, as the arrow keys do: c w x C-k y keeps y, and c w x C-k keeps x"
      run :=
        pure
          ((vimDefault "c w x C-k y").1.inserted == some "y" &&
            (vimDefault "c w x C-k").1.inserted == some "x") },
    { name :=
        "insert state binds C-y to yank and M-y to yank-pop, kill-ring-api's names, each changing no text for the grammar, entering no state and restarting the last change as i once something is typed after it"
      run :=
        pure <|
          [("C-y", KillRingApi.yankName), ("M-y", KillRingApi.yankPopName)].all fun (key, name) =>
            ((vimDefaultCommand s!"i {key}").any fun command =>
                command.name == name && !command.changes && command.enters.isNone &&
                  command.typed.isNone &&
                  command.restarts == some "insert") &&
              Vim.Default.insertCommands.any fun
                | (text, .command command) => text == key && command.name == name
                | _ => false },
    { name :=
        "C-y and M-y in a session keep, for a repeat, what was typed after them, as C-k does: c w x C-y y keeps y, and c w x C-y keeps x, and the same for M-y"
      run :=
        pure <|
          ["C-y", "M-y"].all fun key =>
            (vimDefault s!"c w x {key} y").1.inserted == some "y" &&
              (vimDefault s!"c w x {key}").1.inserted == some "x" },
    { name :=
        "every command a key of insert state's table or of the minibuffer's state's table runs is registered under its name by evil's commands, the minibuffer's, completion at point's or the kill commands' fake"
      run :=
        let registered :=
          (Evil.package.registered.commands ++ Test.Minibuffer.package.registered.commands ++
                Test.AtPoint.package.registered.commands ++
                KillRingApiTest.fake.registered.commands).map
            (·.name)
        pure
          ((Vim.Default.insertCommands ++ Vim.Default.minibufferCommands).all fun
            | (_, .command command) => registered.contains command.name
            | _ => true) },
    { name :=
        "every command insert state's table runs that evil does not register and kill-ring-api does not declare, and the two the core runs by itself at a trigger and a pause, is one of the kit's at-point names, which are what its package registers, in order"
      run :=
        let evil := Evil.package.registered.commands.map (·.name)
        let bound :=
          Vim.Default.insertCommands.filterMap fun
            | (_, .command command) =>
              if evil.contains command.name || KillRingApi.names.contains command.name then none
              else some command.name
            | _ => none
        pure
          (bound.length == 7 &&
            (bound ++ [Completion.AtPoint.triggeredCommand, Completion.AtPoint.pausedCommand]).all
              Test.AtPoint.names.contains &&
            Test.AtPoint.package.registered.commands.map (·.name) == Test.AtPoint.names) },
    { name :=
        "every command the minibuffer's state's table runs, the one the Vim scheme yields to ask for a text and the one a source's job posts each batch as are each one of the kit's minibuffer names, which are what its package registers, in order; the one the scheme yields to ask is the kit's minibuffer's asking command's name"
      run :=
        let bound :=
          Vim.Default.minibufferCommands.filterMap fun
            | (_, .command command) => some command.name
            | _ => none
        pure
          (bound.length == 13 &&
            (bound ++ [Vim.askCommand, Completion.candidatesCommand]).all
              Test.Minibuffer.names.contains &&
            Vim.askCommand == Test.Minibuffer.askName &&
            Vim.askCommand == MinibufferApi.askName &&
            Test.Minibuffer.package.registered.commands.map (·.name) == Test.Minibuffer.names) },
    { name :=
        "phase 4 criterion 3 under the Vim scheme: C-x is unbound in the minibuffer state's own table; C-x C-d in the minibuffer state yields the command an active keymap binds it to, and with a keymap that does not bind it what it yields with no keymap"
      run :=
        let scheme := Vim.Default.scheme
        let opened : Vim.State := scheme.openMinibuffer ⟨5⟩ scheme.init
        let fed (maps : List (Keymap Vim.Bound)) : List (Option String) :=
          ((scheme.feed (fun _ => maps) ⟨5⟩ opened (keys "C-x C-d")).2).map (·.map (·.command))
        let own := Vim.Default.keymap Vim.Default.minibufferCommands
        let escaping : Keymap Vim.Bound :=
          Keymap.ofList [(keys "C-x C-d", .command { name := "escape" })]
        let other : Keymap Vim.Bound := Keymap.ofList [(keys "C-o e", .command { name := "other" })]
        pure
          (own.find? (keys "C-x") == none && !own.continues (keys "C-x") &&
            fed [escaping] == [none, some "escape"] &&
            fed [other] == fed []) },
    { name :=
        "each of the default key sequences z t, z z, z b, z RET, z . and z - runs a command of its own that changes no text and enters no state, in the initial state and, the same command, in each visual state, which the view stays in; z alone yields nothing and is pending; and in the state i enters and in the minibuffer's state z is typed text"
      run :=
        let sequences := ["z t", "z z", "z b", "z RET", "z .", "z -"]
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ Vim.Default.scheme.init
        pure
          (vimDefaultCommands sequences &&
            (sequences.all fun text =>
              (vimDefault text).1.current == [] && (vimDefault text).1.lastChange == none &&
                (Vim.Default.scheme.pending (vimDefault text).1).isEmpty &&
                ["v", "V"].all fun state =>
                  vimDefaultCommand s!"{state} {text}" == vimDefaultCommand text &&
                    (vimDefault s!"{state} {text}").1.current == (vimDefault state).1.current &&
                    (vimDefault s!"{state} {text}").1.lastChange == none) &&
            (vimDefault "z").2 == [.nothing] &&
            Vim.Default.scheme.pending (vimDefault "z").1 == keys "z" &&
            (vimDefault "i z").2.getLast? == some (.text "z") &&
            (vimParsedFrom told "z" (view := ⟨5⟩) (states := Vim.Default.states)).2 ==
              [.text "z"]) },
    { name :=
        "every row of the fold commands' table binds its keys in normal state to the command it names, and every name it binds is one of the core's fold names: z a, z o, z c, z R and z M run fold-toggle, fold-open, fold-close, fold-open-all and fold-close-all"
      run :=
        pure <|
          !Vim.Default.foldCommands.isEmpty &&
            (Vim.Default.keymap Vim.Default.foldCommands).bindings.length ==
              Vim.Default.foldCommands.length &&
            (Vim.Default.foldCommands.all fun (text, _) =>
              (vimDefaultCommand text).any fun command => Folds.names.contains command.name) &&
            [("z a", Folds.toggleName), ("z o", Folds.openName), ("z c", Folds.closeName),
                  ("z R", Folds.openAllName), ("z M", Folds.closeAllName)].all
              fun (text, name) => vimDefaultCommand text == some { name } },
    { name :=
        "each of z a, z o, z c, z R and z M changes no text and enters no state in the initial state, leaving nothing pending; after an operator's key z a resets and leaves nothing pending; in a visual state z a runs no command"
      run :=
        pure <|
          ["z a", "z o", "z c", "z R", "z M"].all
              (fun text =>
                (vimDefault text).1.current == [] && (vimDefault text).1.lastChange == none &&
                  (Vim.Default.scheme.pending (vimDefault text).1).isEmpty) &&
            (vimDefault "d z a").2.getLast? == some .nothing &&
            (vimDefault "d z a").1.typed == [] &&
            vimDefaultCommand "v z a" == none &&
            vimDefaultCommand "V z a" == none },
    { name :=
        "each default motion key yields a move with no count, each by a motion of another name: h j k l w b e W B E 0 ^ $ gg G"
      run :=
        let motionKeys :=
          ["h", "j", "k", "l", "w", "b", "e", "W", "B", "E", "0", "^", "$", "g g", "G"]
        let names :=
          motionKeys.filterMap fun text =>
            match vimDefaultEdit text with
            | some (.move name none) => some name
            | _ => none
        pure (names.length == motionKeys.length && names.eraseDups.length == motionKeys.length) },
    { name :=
        "each of the default keys _ | + RET - g_ ge gE yields a move with no count, + and RET by one motion and the other six each by a motion of its own, none of them one of h j k l w b e W B E 0 ^ $ gg G's; d ge and d RET operate over those motions; and after g e nothing is pending, where after g alone g is"
      run :=
        let move (text : String) : Option String :=
          match vimDefaultEdit text with
          | some (.move name none) => some name
          | _ => none
        let older :=
          ["h", "j", "k", "l", "w", "b", "e", "W", "B", "E", "0", "^", "$", "g g", "G"].filterMap
            move
        let newer := ["_", "|", "+", "-", "g _", "g e", "g E"].filterMap move
        let operates (text : String) (motion : Option String) : Bool :=
          match vimDefaultEdit text, motion with
          | some (.operate _ (.motion target) none none), some name => target == name
          | _, _ => false
        pure
          (newer.length == 7 && newer.eraseDups.length == 7 && (move "RET").isSome &&
            move "RET" == move "+" &&
            newer.all (fun name => !older.contains name) &&
            operates "d g e" (move "g e") &&
            operates "d RET" (move "RET") &&
            vimDefaultPending "g e" == [] &&
            vimDefaultPending "g" == keys "g") },
    { name :=
        "each of the default keys ( ) { } [ [ ] ] yields a move with no count, each by a motion of its own, none of them another motion key's; d } and d ] ] operate over those motions, d i s and d a p over the sentence and paragraph objects; and after [ or ] alone that key is pending, where after [ [ or ] ] nothing is"
      run :=
        let move (text : String) : Option String :=
          match vimDefaultEdit text with
          | some (.move name none) => some name
          | _ => none
        let added := ["(", ")", "{", "}", "[ [", "] ]"]
        let others := (Vim.Default.motions.map (·.1)).filter (!added.contains ·) |>.filterMap move
        let newer := added.filterMap move
        let operates (text : String) (motion : Option String) : Bool :=
          match vimDefaultEdit text, motion with
          | some (.operate _ (.motion target) none none), some name => target == name
          | _, _ => false
        let operatesObject (text name : String) : Bool :=
          match vimDefaultEdit text with
          | some (.operate _ (.textObject target) none none) => target == name
          | _ => false
        pure
          (newer.length == 6 && newer.eraseDups.length == 6 &&
            newer.all (fun name => !others.contains name) &&
            operates "d }" (move "}") &&
            operates "d ] ]" (move "] ]") &&
            operatesObject "d i s" Evil.innerSentence.name &&
            operatesObject "d a p" Evil.aParagraph.name &&
            vimDefaultPending "[" == keys "[" &&
            vimDefaultPending "]" == keys "]" &&
            vimDefaultPending "[ [" == [] &&
            vimDefaultPending "] ]" == []) },
    { name :=
        "each default operator key followed by a motion operates over that motion, and typed twice over one line, each an operator of another name: d c y"
      run :=
        let operatorKeys := ["d", "c", "y"]
        let operators :=
          operatorKeys.filterMap fun text =>
            match vimDefaultEdit s!"{text} w", vimDefaultEdit s!"{text} {text}",
              vimDefaultEdit "w" with
            | some (.operate operator (.motion target) none none),
              some (.operate doubled .lines (some 1) none), some (.move motion none) =>
              if operator == doubled && target == motion then some operator.name else none
            | _, _, _ => none
        pure
          (operators.length == operatorKeys.length &&
            operators.eraseDups.length == operatorKeys.length) },
    { name :=
        "of the default operators c leaves the view in a state where typing is text and d and y leave it where it was, and d and c change text and y does not"
      run :=
        pure
          ((vimDefaultRecord "c w").insertsText && (vimDefault "d w").1.current == [] &&
            (vimDefault "y w").1.current == [] &&
            (vimDefault "d w").1.lastChange == vimDefaultEdit "d w" &&
            (vimDefault "c w").1.lastChange == vimDefaultEdit "c w" &&
            (vimDefault "d w").1.lastChange.isSome &&
            (vimDefault "y w").1.lastChange == none) },
    { name :=
        "each of the default keys i a I A o O runs a command of its own that changes text and leaves the view in a state where typing is text"
      run :=
        let insertKeys := ["i", "a", "I", "A", "o", "O"]
        pure
          (vimDefaultCommands insertKeys &&
            insertKeys.all fun text =>
              (vimDefaultRecord text).insertsText && (vimDefault text).1.lastChange.isSome &&
                (vimDefault text).1.lastChange == vimDefaultEdit text) },
    { name :=
        "each of the default keys x p P ~ C-a C-x runs a command of its own that changes text and enters no state"
      run :=
        let changeKeys := ["x", "p", "P", "~", "C-a", "C-x"]
        pure
          (vimDefaultCommands changeKeys &&
            changeKeys.all fun text =>
              (vimDefault text).1.current == [] && (vimDefault text).1.lastChange.isSome) },
    { name :=
        "the default keys C-a and C-x run increment-number and decrement-number with the count typed before them; after an operator they reset"
      run :=
        pure
          ((vimDefaultCommand "C-a").map (·.name) == some "increment-number" &&
            (vimDefaultCommand "C-x").map (·.name) == some "decrement-number" &&
            (match vimDefaultEdit "5 C-x" with
            | some (.run command (some 5) none none) => command.name == "decrement-number"
            | _ => false) &&
            ["d C-a", "d C-x"].all fun text =>
              (vimDefault text).2.getLast? == some .nothing &&
                (vimDefault text).1.operator == none &&
                (vimDefault text).1.typed == []) },
    { name :=
        "each of the default keys D C Y S s X completes the edit its two-key spelling completes, d $, c $, y y, c c, c l and d h, with a count and a register, the same last change and the same state; and after an operator D and S reset"
      run :=
        let pairs :=
          [("D", "d $"), ("C", "c $"), ("Y", "y y"), ("S", "c c"), ("s", "c l"), ("X", "d h")]
        pure
          ((pairs.all fun (short, long) =>
              ["", "3 ", "\" a "].all fun before =>
                let (shortState, _) := vimDefault (before ++ short)
                let (longState, _) := vimDefault (before ++ long)
                (vimDefaultEdit (before ++ short)).isSome &&
                  vimDefaultEdit (before ++ short) == vimDefaultEdit (before ++ long) &&
                  shortState.lastChange == longState.lastChange &&
                  shortState.stateOf Vim.Default.states ⟨0⟩ ==
                    longState.stateOf Vim.Default.states ⟨0⟩) &&
            ["d D", "c S"].all fun text =>
              (vimDefault text).2.getLast? == some .nothing &&
                (vimDefault text).1.operator == none &&
                (vimDefault text).1.typed == []) },
    { name :=
        "the default keys J and g J complete the operator join and join-raw over lines, with a count of 1 when none is typed and the typed count otherwise, and a register; each is the last change and leaves the view in normal state; g g is still first-line; after an operator J and g J reset"
      run :=
        let join : Vim.Operator := { name := "join" }
        let joinRaw : Vim.Operator := { name := "join-raw" }
        pure
          (vimDefaultEdit "J" == some (.operate join .lines (some 1) none) &&
            vimDefaultEdit "3 J" == some (.operate join .lines (some 3) none) &&
            vimDefaultEdit "\" a J" == some (.operate join .lines (some 1) (some "a")) &&
            vimDefaultEdit "g J" == some (.operate joinRaw .lines (some 1) none) &&
            vimDefaultEdit "2 g J" == some (.operate joinRaw .lines (some 2) none) &&
            ["J", "g J"].all
              (fun text =>
                (vimDefault text).1.lastChange == vimDefaultEdit text &&
                  (vimDefault text).1.current == []) &&
            vimDefaultEdit "g g" == some (.move "first-line" none) &&
            ["d J", "d g J"].all fun text =>
              (vimDefault text).2.getLast? == some .nothing &&
                (vimDefault text).1.operator == none &&
                (vimDefault text).1.typed == []) },
    { name :=
        "the default keys g U, g u and g ~ doubled, by their own second key or by U, u and ~, complete the case operators over lines with a count of 1 or the typed one, and > > and < < the shift operators; d u, d ~ and g u U reset; in normal state u is still undo and ~ still invert-char; in v and V, U, u, ~, > and < complete their operator over the selection"
      run :=
        let upcase : Vim.Operator := { name := "upcase" }
        let downcase : Vim.Operator := { name := "downcase" }
        let invertCase : Vim.Operator := { name := "invert-case" }
        let shiftRight : Vim.Operator := { name := "shift-right" }
        let shiftLeft : Vim.Operator := { name := "shift-left" }
        let doubled :=
          [("g U", "U", upcase), ("g u", "u", downcase), ("g ~", "~", invertCase)].all
            fun (key, short, operator) =>
            vimDefaultEdit s!"{key} {short}" == some (.operate operator .lines (some 1) none) &&
              vimDefaultEdit s!"{key} {key}" == some (.operate operator .lines (some 1) none) &&
              vimDefaultEdit s!"3 {key} {short}" == some (.operate operator .lines (some 3) none)
        let shifted :=
          [(">", shiftRight), ("<", shiftLeft)].all fun (key, operator) =>
            vimDefaultEdit s!"{key} {key}" == some (.operate operator .lines (some 1) none) &&
              vimDefaultEdit s!"3 {key} {key}" == some (.operate operator .lines (some 3) none)
        let resets :=
          ["d u", "d ~", "g u U", "y ~"].all fun text =>
            (vimDefault text).2.getLast? == some .nothing && (vimDefault text).1.operator == none
        let selected :=
          ["v", "V"].all fun state =>
            [("U", upcase), ("u", downcase), ("~", invertCase), (">", shiftRight),
                  ("<", shiftLeft)].all
              fun (key, operator) =>
              vimDefaultEdit s!"{state} {key}" == some (.operate operator .selection none none)
        pure
          (doubled && shifted && resets && selected &&
            (vimDefaultCommand "u").map (·.name) == some EvilApi.undoName &&
            (vimDefaultCommand "~").map (·.name) == some "invert-char") },
    { name :=
        "the default keys g q q, g q g q and 3 g q q complete the format operator over lines with a count of 1 or the typed one, and g w g w the keeping one; recorded departure: g w w is g w over the word motion, as w is a motion while an operator waits; d q resets and d w is still delete over a word; in v and V, g q and g w complete their operator over the selection; in normal state q alone is no format operator"
      run :=
        let format : Vim.Operator := { name := "format" }
        let formatKeep : Vim.Operator := { name := "format-keep" }
        let delete : Vim.Operator := { name := "delete" }
        pure
          (vimDefaultEdit "g q q" == some (.operate format .lines (some 1) none) &&
            vimDefaultEdit "g q g q" == some (.operate format .lines (some 1) none) &&
            vimDefaultEdit "3 g q q" == some (.operate format .lines (some 3) none) &&
            vimDefaultEdit "g w g w" == some (.operate formatKeep .lines (some 1) none) &&
            vimDefaultEdit "g w w" ==
              some (.operate formatKeep (.motion "word-forward") none none) &&
            (vimDefault "d q").2.getLast? == some .nothing &&
            (vimDefault "d q").1.operator == none &&
            vimDefaultEdit "d w" == some (.operate delete (.motion "word-forward") none none) &&
            (["v", "V"].all fun state =>
              [("g q", format), ("g w", formatKeep)].all fun (key, operator) =>
                vimDefaultEdit s!"{state} {key}" ==
                  some (.operate operator .selection none none)) &&
            (vimDefault "q").1.operator == none) },
    { name :=
        "the default key ! completes the filter operator, which changes no text and enters no state: ! ! and 3 ! ! over lines, ! j over a motion, and in v and V over the selection"
      run :=
        let filter : Vim.Operator := { name := "filter", changes := false }
        pure
          (vimDefaultEdit "! !" == some (.operate filter .lines (some 1) none) &&
            vimDefaultEdit "3 ! !" == some (.operate filter .lines (some 3) none) &&
            vimDefaultEdit "! j" == some (.operate filter (.motion "down") none none) &&
            ["v", "V"].all fun state =>
              vimDefaultEdit s!"{state} !" == some (.operate filter .selection none none)) },
    { name :=
        "every operator the format operators' table binds has a key in the operators table bound to an operator of the same name"
      run :=
        pure <|
          !Vim.Default.formatOperators.isEmpty &&
            Vim.Default.formatOperators.all fun (_, bound) =>
              match bound with
              | .operator operator =>
                Vim.Default.operators.any fun (_, other) =>
                  match other with
                  | .operator other => other.name == operator.name
                  | _ => false
              | _ => false },
    { name :=
        "every operator the case operators' table binds has a key in the operators table bound to an operator of the same name"
      run :=
        pure <|
          !Vim.Default.caseOperators.isEmpty &&
            Vim.Default.caseOperators.all fun (_, bound) =>
              match bound with
              | .operator operator =>
                Vim.Default.operators.any fun (_, other) =>
                  match other with
                  | .operator other => other.name == operator.name
                  | _ => false
              | _ => false },
    { name :=
        "the default key r takes the character after it, a digit included, and runs a command of its own that changes text and enters no state, with the count typed before it; <Escape> and RET after it, and r after an operator, reset"
      run :=
        let replaced (text : String) : Option (Bool × Option String × Option Nat × Option String) :=
          match vimDefaultEdit text with
          | some (.run command count none argument) =>
            some (command.changes, command.enters, count, argument)
          | _ => none
        let named (text : String) : Option String :=
          match vimDefaultEdit text with
          | some (.run command ..) => some command.name
          | _ => none
        pure
          (replaced "r x" == some (true, none, none, some "x") &&
            replaced "3 r x" == some (true, none, some 3, some "x") &&
            replaced "r 1" == some (true, none, none, some "1") &&
            (vimDefault "r x").1.current == [] &&
            (vimDefault "r x").1.lastChange.isSome &&
            named "r x" != named "x" &&
            named "r x" != named "~" &&
            named "r x" != named "m x" &&
            ["r <Escape>", "r RET", "d r"].all fun text =>
              (vimDefault text).2.getLast? == some .nothing &&
                (vimDefault text).1.awaitsChar == none &&
                (vimDefault text).1.typed == [] &&
                (vimDefault text).1.lastChange == none) },
    { name :=
        "each of the default keys u C-r : runs a command of its own that changes no text and enters no state"
      run :=
        let plainKeys := ["u", "C-r", ":"]
        pure
          (vimDefaultCommands plainKeys &&
            plainKeys.all fun text =>
              (vimDefault text).1.current == [] && (vimDefault text).1.lastChange == none) },
    { name :=
        "the default key . is the repeat key, and no command's: with no last change it yields nothing, and after x it yields the replay of that change and leaves it the last change"
      run :=
        let deleteChar : Vim.Edit := .run { name := "delete-char", changes := true } none none
        pure
          ((vimDefault ".").2 == [.nothing] && (vimDefault ".").1.lastChange == none &&
            (vimDefault "x .").2.getLast? == some (.edit (.replay deleteChar none)) &&
            (vimDefault "x .").1.lastChange == some deleteChar &&
            (vimDefault "x .").1.current == []) },
    { name :=
        "the default keys v and V enter two different states where operators act on the selection, change no text, and each key typed again, and the other, goes where it should: back to the initial state, or to the other visual state"
      run :=
        pure
          ((vimDefaultRecord "v").operatesOnSelection &&
            (vimDefaultRecord "V").operatesOnSelection &&
            (vimDefaultRecord "v").name != (vimDefaultRecord "V").name &&
            (vimDefault "v").1.lastChange == none &&
            (vimDefault "V").1.lastChange == none &&
            (vimDefault "v v").1.current == [] &&
            (vimDefault "V V").1.current == [] &&
            (vimDefault "v V").1.current == (vimDefault "V").1.current &&
            (vimDefault "V v").1.current == (vimDefault "v").1.current) },
    { name :=
        "the default <Escape> returns to the initial state from each state another default key enters: from the state i enters, and from the two v and V enter"
      run :=
        pure
          (["i", "v", "V"].all fun text =>
            !(vimDefault text).1.current.isEmpty &&
              (vimDefault s!"{text} <Escape>").1.current == []) },
    { name :=
        "in the default visual states an operator key operates over the selection at once and a motion key is a move"
      run :=
        pure
          (["v", "V"].all fun text =>
            (match vimDefaultEdit s!"{text} d" with
              | some (.operate _ .selection none none) => true
              | _ => false) &&
              (vimDefault s!"{text} d").1.current == [] &&
              vimDefaultEdit s!"{text} w" == vimDefaultEdit "w" &&
              (vimDefaultEdit "w").isSome) },
    { name :=
        "the default register prefix names a register for an operator in normal state and in each visual state"
      run :=
        let register (text : String) : Option String :=
          match vimDefaultEdit text with
          | some (.operate _ _ _ register) => register
          | _ => none
        pure
          (register "\" + y w" == some "+" && register "v \" a d" == some "a" &&
            register "V \" a d" == some "a" &&
            register "y w" == none) },
    { name :=
        "in the default state that i enters a key bound to a motion in the initial state is typed text, and after <Escape> it is that motion again"
      run :=
        pure
          ((vimDefault "i h").2.getLast? == some (.text "h") &&
            (vimDefault "i 0").2.getLast? == some (.text "0") &&
            vimDefaultEdit "i <Escape> h" == vimDefaultEdit "h" &&
            (vimDefaultEdit "h").isSome) },
    { name :=
        "the cursor of the default initial state is a block, and that of the state i enters a bar"
      run :=
        pure
          ((vimDefaultRecord "").cursor == .block && Vim.Default.states.initial.cursor == .block &&
            (vimDefaultRecord "i").cursor == .bar &&
            (vimDefaultRecord "i").name != (vimDefaultRecord "").name) },
    { name :=
        "under the default Vim scheme a view opened as the minibuffer's is in a state of its own, where typing is text and the cursor is a bar: a letter, a digit and a key the initial state binds to a motion are text there; RET and <Escape> each run a command, of two different names, that enters no state and leaves nothing pending; a view that was not opened as the minibuffer's is in the initial state"
      run :=
        let states := Vim.Default.states
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ (Vim.scheme states).init
        let record := told.record states ⟨5⟩
        let parsed (text : String) : Vim.State × List Vim.Parsed :=
          vimParsedFrom told text (view := ⟨5⟩) (states := states)
        let command (text : String) : Option String :=
          match (parsed text).2 with
          | [.edit (.run command none none)] => some command.name
          | _ => none
        pure
          (record.insertsText && record.cursor == .bar && record.name != states.initial.name &&
            record.name != (vimDefaultRecord "i").name &&
            (parsed "a 7 w").2 == [.text "a", .text "7", .text "w"] &&
            (vimDefaultEdit "w").isSome &&
            (command "RET").isSome &&
            (command "<Escape>").isSome &&
            command "RET" != command "<Escape>" &&
            (["RET", "<Escape>"].all fun text => (parsed text).1 == told) &&
            told.stateOf states ⟨0⟩ == states.initial.name) },
    { name :=
        "under the default Vim scheme the minibuffer's state binds TAB to minibuffer-insert, C-n to the command that moves to the next candidate and C-p to the one that moves to the previous; each enters no state and leaves nothing pending, and none is text; S-TAB runs nothing there and inserts nothing"
      run :=
        let states := Vim.Default.states
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ (Vim.scheme states).init
        let parsed (text : String) : Vim.State × List Vim.Parsed :=
          vimParsedFrom told text (view := ⟨5⟩) (states := states)
        let command (text : String) : Option String :=
          match (parsed text).2 with
          | [.edit (.run command none none)] => some command.name
          | _ => none
        pure
          (command "TAB" == some Test.Minibuffer.insertName &&
            command "C-n" == some Test.Minibuffer.nextName &&
            command "C-p" == some Test.Minibuffer.previousName &&
            Test.Minibuffer.nextName != Test.Minibuffer.previousName &&
            command "S-TAB" == none &&
            (parsed "S-TAB").2.all (· == .nothing) &&
            ["TAB", "C-n", "C-p"].all fun text => (parsed text).1 == told) },
    { name :=
        "the default Vim scheme reports a fresh view as a block with an inclusive selection, no selecting and no insert session; after i a bar, an exclusive selection, an insert session and a view that takes text; and after i and <Escape> what it reported first"
      run :=
        let fresh := vimDefaultReport ""
        let inserting := vimDefaultReport "i"
        pure
          (fresh.cursor.shape == .block && fresh.shape == .inclusive && !fresh.selecting &&
            !fresh.session &&
            !fresh.takesText &&
            inserting.cursor.shape == .bar &&
            inserting.shape == .exclusive &&
            !inserting.selecting &&
            inserting.session &&
            inserting.takesText &&
            inserting.cursor.face != fresh.cursor.face &&
            vimDefaultReport "i <Escape>" == fresh) },
    { name :=
        "the default Vim scheme reports selecting in the states v and V enter, with an inclusive selection after v and a line-shaped one after V, neither an insert session; v then V is reported as V is, and V then v as v is"
      run :=
        let visual := vimDefaultReport "v"
        let line := vimDefaultReport "V"
        pure
          (visual.selecting && visual.shape == .inclusive && !visual.session && !visual.takesText &&
            line.selecting &&
            line.shape == .line &&
            !line.session &&
            !line.takesText &&
            vimDefaultReport "v V" == line &&
            vimDefaultReport "V v" == visual &&
            vimDefaultReport "v v" == vimDefaultReport "" &&
            vimDefaultReport "V V" == vimDefaultReport "") },
    { name :=
        "the default Vim scheme reports the minibuffer's view as a bar with an exclusive selection, in an insert session, taking text; and the status fields and the cursor faces of its six states all differ"
      run :=
        let told : Vim.State := Vim.Default.scheme.openMinibuffer ⟨5⟩ Vim.Default.scheme.init
        let minibuffer := Vim.Default.scheme.report told ⟨5⟩
        let reports := minibuffer :: ["", "i", "R", "v", "V"].map vimDefaultReport
        pure
          (minibuffer.cursor.shape == .bar && minibuffer.shape == .exclusive &&
            !minibuffer.selecting &&
            minibuffer.session &&
            minibuffer.takesText &&
            Vim.Default.scheme.report told ⟨0⟩ == vimDefaultReport "" &&
            reports.all (·.status.size == 1) &&
            (reports.map (·.status)).eraseDups.length == 6 &&
            (reports.map (·.cursor.face)).eraseDups.length == 6) },
    { name :=
        "criterion 1: R enters a state the mode line names REPLACE, in the badge face of its name, with an underline cursor in the cursor face of its name; typing is text there and overwrites, and the view is in an insert session over an exclusive selection; R changes text, so it begins the last change and its recording as i does; and <Escape> reports the initial state again"
      run :=
        let replacing := vimDefaultReport "R"
        let record := vimDefaultRecord "R"
        let scheme := Vim.Default.scheme
        let yields := (scheme.feed (fun _ => []) ⟨0⟩ scheme.init (keys "R x 1")).2.drop 1
        pure
          ((replacing.status.map fun field => (field.text, field.face)) ==
              #[("REPLACE", Vim.stateFace "replace")] &&
            replacing.cursor == { shape := .underline, face := Vim.cursorFace "replace" } &&
            replacing.shape == .exclusive &&
            replacing.session &&
            replacing.takesText &&
            !replacing.selecting &&
            record.name == "replace" &&
            record.overwrites &&
            !(vimDefaultRecord "i").overwrites &&
            yields == [some (Vim.overwrite "x"), some (Vim.overwrite "1")] &&
            (vimDefaultEdit "R").map (·.changes) == some true &&
            (vimDefault "R").1.lastChange == vimDefaultEdit "R" &&
            (vimDefault "R").1.inserted == some "" &&
            (vimDefault "R x").1.inserted == some "x" &&
            vimDefaultReport "R <Escape>" == vimDefaultReport "") },
    { name :=
        "in the state R enters, <Backspace> runs a command other than insert state's, which adds to the recording what insert state's adds; every other named key of insert state yields there what it yields in insert state, <Escape>, C-w, RET, TAB, the arrow keys, completion at point's keys, a click and the wheel among them; and an arrow key's restart enters the state R entered"
      run :=
        let shared :=
          ["<Escape>", "C-w", "RET", "TAB", "<ArrowLeft>", "<ArrowRight>", "<ArrowUp>",
            "<ArrowDown>", "C-SPC", "C-n", "C-p", "S-TAB", "C-g", "<PrimaryPress>", "<WheelDown>",
            "<WheelUp>"]
        let replaced := vimDefaultCommand "R <Backspace>"
        let inserted := vimDefaultCommand "i <Backspace>"
        pure
          (replaced.isSome && inserted.isSome && replaced.map (·.name) != inserted.map (·.name) &&
            replaced.bind (·.typed) == inserted.bind (·.typed) &&
            (vimDefault "R x <Backspace>").1.inserted ==
              (vimDefault "i x <Backspace>").1.inserted &&
            (shared.all fun key =>
              vimDefaultEdit s!"R {key}" == vimDefaultEdit s!"i {key}" &&
                (vimDefaultEdit s!"i {key}").isSome) &&
            ((vimDefault "R x <ArrowLeft> y").1.lastChange.bind (·.enters)) ==
              some (vimDefaultRecord "R").name) },
    { name :=
        "criterion 2: in normal state C-w C-n, C-w C-p, C-w C-c and C-w C-w run the window commands Vim binds to C-w n, C-w p, C-w c and C-w w, each changing no text and entering no state"
      run :=
        pure <|
          [("C-w C-n", WindowCommandsApi.newName), ("C-w C-p", WindowCommandsApi.lastName),
                ("C-w C-c", WindowCommandsApi.closeName),
                ("C-w C-w", WindowCommandsApi.nextName)].all
            fun (text, name) =>
            vimDefaultCommand text == some { name } && (vimDefault text).2.head? == some .nothing },
    { name :=
        "criterion 4: in normal state each key of the tab table runs its tab command, changing no text and entering no state: C-w n the next tab, C-w p the previous, C-w c a new one, C-w & close, C-w w switch, and C-w 1 to C-w 9 the tab of that number"
      run :=
        pure <|
          let rows : List (String × String) :=
            [("C-w n", TabCommandsApi.nextName), ("C-w p", TabCommandsApi.previousName),
                ("C-w c", TabCommandsApi.newName), ("C-w &", TabCommandsApi.closeName),
                ("C-w w", TabCommandsApi.switchName)] ++
              (List.range 9).map fun index =>
                (s!"C-w {index + 1}", TabCommandsApi.selectName (index + 1))
          rows.all fun (text, name) =>
            vimDefaultCommand text == some { name } && (vimDefault text).2.head? == some .nothing },
    { name :=
        "every row of the tab commands' table binds its keys in normal state to the command it names, and every command it names is a tab command that is registered"
      run :=
        pure <|
          let registered := TabCommandsApi.names
          Vim.Default.tabKeys.length == 14 &&
            (Vim.Default.keymap Vim.Default.tabCommands).bindings.length ==
              Vim.Default.tabKeys.length &&
            Vim.Default.tabKeys.all fun (text, name) =>
              vimDefaultCommand text == some { name } && registered.contains name },
    { name :=
        "C-w alone is pending in normal state; after an operator's key C-w resets and leaves nothing pending, so the s after it is read afresh and runs no window command; in the state i enters C-w runs a command that changes no text and enters no state, so the view stays there"
      run :=
        pure <|
          (vimDefault "C-w").2 == [.nothing] && (vimDefault "C-w").1.typed == keys "C-w" &&
            (vimDefault "d C-w").2.getLast? == some .nothing &&
            (vimDefault "d C-w").1.typed == [] &&
            (vimDefault "d C-w").1.operator == none &&
            vimDefaultEdit "d C-w s" == vimDefaultEdit "s" &&
            vimDefaultEdit "d C-w s" != vimDefaultEdit "C-w s" &&
            (vimDefaultCommand "i C-w").any
              (fun command => !command.changes && command.enters.isNone) &&
            (vimDefaultRecord "i C-w").name == (vimDefaultRecord "i").name },
    { name :=
        "every row of the window commands' table binds its keys in normal state to the command it names, and every command it names is a window command that is registered"
      run :=
        pure <|
          let registered := WindowCommandsApi.names
          !Vim.Default.windowKeys.isEmpty &&
            (Vim.Default.keymap Vim.Default.windowCommands).bindings.length ==
              Vim.Default.windowKeys.length &&
            Vim.Default.windowKeys.all fun (text, name) =>
              vimDefaultCommand text == some { name } && registered.contains name },
    { name :=
        "C-w H, C-w J, C-w K and C-w L run the commands that move a window to the left, bottom, top and right edge and back, each changing no text and entering no state"
      run :=
        pure <|
          [("C-w H", WindowCommandsApi.edgeLeftName), ("C-w J", WindowCommandsApi.edgeBottomName),
                ("C-w K", WindowCommandsApi.edgeTopName),
                ("C-w L", WindowCommandsApi.edgeRightName)].all
            fun (text, name) =>
            vimDefaultCommand text == some { name } && (vimDefault text).2.head? == some .nothing },
    { name :=
        "C-w F runs the command that moves a window between the tiles and the floating layer, changing no text and entering no state"
      run :=
        pure <|
          vimDefaultCommand "C-w F" == some { name := WindowCommandsApi.floatName } &&
            (vimDefault "C-w F").2.head? == some .nothing },
    { name :=
        "C-o, C-i and TAB each run a command evil registers that changes no text and enters no state: C-i and TAB the same one, and C-o another"
      run :=
        pure <|
          let registered := Evil.package.registered.commands.map (·.name)
          match vimDefaultCommand "C-o", vimDefaultCommand "C-i", vimDefaultCommand "TAB" with
          | some back, some on, some tab =>
            back != on && on == tab &&
              [back, on].all
                (fun command =>
                  registered.contains command.name && !command.changes && command.enters.isNone) &&
              ["C-o", "C-i", "TAB"].all fun text =>
                (vimDefault text).1.current == [] && (vimDefault text).1.lastChange == none
          | _, _, _ => false },
    { name :=
        "the motions that record a jump are exactly gg's, G's, the searches' (/, ?, n, N, * and #), %'s, the two that go to a mark (` and '), the sentence, paragraph and section motions' (( ) { } [[ ]]), and H's, M's and L's, Vim 9.1's jump motions that are built"
      run :=
        pure <|
          let jumping := (Evil.motions.filter (·.jumps)).map (·.name)
          let documented :=
            #["first-line", "last-line", "search-forward", "search-backward", "search-next",
              "search-previous", "word-search-forward", "word-search-backward", "matching-bracket",
              "mark-exact", "mark-line", "paragraph-forward", "paragraph-backward",
              "sentence-forward", "sentence-backward", "section-forward", "section-backward",
              "window-top", "window-middle", "window-bottom"]
          jumping.all documented.contains && documented.all jumping.contains &&
            jumping.size == documented.size }]

/-- The fold commands as the package `fold-commands` registers them, the
core's `Folds.setup`, for the fold key checks to hand the driver. -/
def vimFoldCommands : Array Config.Registration :=
  ({ name := "folds", setup := Folds.setup } : Package).registered.commands

/-- The ranges of the fold key checks over `numbered 10`: `A` over lines 2
to 6 and `B` over line 4 inside it, both open. -/
def vimFoldRanges : Array Foldable :=
  #[foldLines "A" 2 6 false, foldLines "B" 4 4 false]

/-- The checks of the Vim scheme's fold keys (`Vim.Default.foldCommands`)
over the core's fold commands, on a driver whose buffer declares
`vimFoldRanges`: wiring only, that each key reaches a fold command, which
changes the ranges' states. Which range each command acts on, where it
leaves the cursor, what it says off every range and that it ignores a count
are the core's, pinned by `ModelTest.foldToggleChecks` and
`ModelTest.foldOpenCloseChecks`; that the keys answer in normal state alone
and reset after an operator's key is pinned by `vimDefaultChecks`. -/
def vimDefaultFoldChecks : List Check :=
  let ten := numbered 10
  let folded (typed : String) : Option (List Bool) :=
    (foldedEvilDriver (withBar ten 12) vimFoldRanges vimFoldCommands).bind fun driver =>
      evilFolded (evilFed driver typed)
  let changes (before typed : String) : Bool :=
    (folded before).isSome && folded (before ++ typed) != folded before
  [{  name := "on a foldable range z a changes the folds, and z a again changes them again"
      run := pure <| changes "" "z a" && changes "z a " "z a" },
    { name := "on a foldable range z c changes the folds, and z o then changes them again"
      run := pure <| changes "" "z c" && changes "z c " "z o" },
    { name := "on a foldable range z M changes the folds, and z R then changes them again"
      run := pure <| changes "" "z M" && changes "z M " "z R" },
    { name :=
        "a count before z c is taken by the key sequence, which still reaches the fold command; and z a in visual state folds nothing"
      run := pure <| changes "" "3 z c" && folded "v z a" == folded "" }]

/-- The strict prefixes of `keys` that are not empty, shortest first. -/
def vimStrictPrefixes (keys : List Key) : List (List Key) :=
  ((List.range keys.length).drop 1).map keys.take

/-- Every keymap prefix of two tiers: each strict, non-empty prefix of a
bound sequence of either that the walk over them leaves pending. -/
def vimKeymapPrefixes (active own : List (Keymap Vim.Bound)) : List (List Key) :=
  let sequences := (active ++ own).flatMap fun keymap => keymap.bindings.map (·.1)
  (sequences.flatMap vimStrictPrefixes).eraseDups.filter fun typed =>
    Keymap.resolveOver active own typed == .pending

/-- Every chord a binding of the default states names, in any of their
keymaps. -/
def vimDefaultChords : List Key :=
  let records := Vim.Default.states.initial :: Vim.Default.states.others
  (records.flatMap fun record =>
      (record.keymaps ++ record.pending).flatMap fun keymap =>
        keymap.bindings.flatMap (·.1)).eraseDups

/-- Whether what the Vim scheme lists as able to follow agrees with its walk
for a view in the default state `record`, with `maps` the active keymaps,
and an operator waiting when `operating`: after each keymap prefix of the
tiers, every listed key parsed next leaves that prefix and the key walked
and parses to nothing when it leads to a prefix, and leaves nothing walked
when it leads to a binding; the walk over the tiers gives what each says;
and every chord of the default bindings that is not listed walks to
nothing. -/
def vimHintsAgree (record : Vim.StateRecord) (maps : ViewId → List (Keymap Vim.Bound))
    (operating : Bool) : Bool :=
  let states := Vim.Default.states
  let base : Vim.State :=
    { current := [(⟨0⟩, record.name)]
      operator := if operating then some { name := "operator" } else none }
  let (active, own) := base.tiers states maps ⟨0⟩
  (vimKeymapPrefixes active own).all fun typed =>
    let state :=
      { base with
        walked := typed, typed }
    let listed := Vim.State.continuations states maps (fun _ => none) ⟨0⟩ state
    !listed.isEmpty &&
        listed.all
          (fun c =>
            let (next, parsed) := Vim.parse states maps ⟨0⟩ state c.key
            Keymap.walkOver active own typed c.key == c.walked typed &&
              match c.next with
              | .prefix .. => next.walked == typed ++ [c.key] && parsed == .nothing
              | .bound .. => next.walked.isEmpty) &&
      vimDefaultChords.all fun chord =>
        listed.any (·.key == chord) || Keymap.walkOver active own typed chord == ([], none)

/-- The checks that what the Vim scheme lists as able to follow a pending
prefix agrees with its walk over the default states, with no active
keymaps and with a mode's, with and without an operator waiting. -/
def vimDefaultHintChecks : List Check :=
  [{  name :=
        "over every default state, with no active keymaps and with a mode's, and with and without an operator waiting, every key listed as able to follow a keymap prefix is what the walk and the grammar make of it, and every key left out walks to nothing"
      run :=
        let records := Vim.Default.states.initial :: Vim.Default.states.others
        pure <|
          records.all fun record =>
            [vimNoMaps, vimListingMaps].all fun maps =>
              [false, true].all fun operating =>
                (operating && record.pending.isEmpty) || vimHintsAgree record maps operating },
    { name := "the default states have keymap prefixes for the agreement check to hold of"
      run :=
        let (active, own) := ({} : Vim.State).tiers Vim.Default.states vimListingMaps ⟨0⟩
        pure (!(vimKeymapPrefixes active own).isEmpty) },
    { name :=
        "a default table given descriptions puts each on the row whose key string parses to the same chords, and leaves a row without one undescribed"
      run :=
        let keymap :=
          Vim.Default.keymap [("TAB", .motion "a"), ("g g", .motion "b"), ("x", .motion "c")]
            [("<Tab>", "Tab"), ("g g", "Top")]
        pure
          (keymap.describe? (keys "TAB") == some "Tab" &&
            keymap.describe? (keys "g g") == some "Top" &&
            keymap.describe? (keys "x") == none) }]

end EvilTest
