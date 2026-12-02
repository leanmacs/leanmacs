import Editor.Api

/-!
# Where a switched-to project's file opens

The placement `project-switch` (`Workspace/Switch.lean`) carries to the
file finder it opens (`Workspace/FindFile.lean`): the window the switch was
asked from (`here`), a new tab (`tab`), or a new window split from it
(`split`, one above the other, Vim's `C-w s`; `splitVertically`, side by
side, `C-w v`). It is chosen per call and travels as a word among a
command's arguments (`OpenIn.arguments`, `OpenIn.ofArguments?`), so a key,
a prompt's continuation and a job's order all carry it as plain data. A
word that names no placement is said by the command that was given it
(`OpenIn.badPlacement`).

Named `OpenIn`, not `Placement`, so that it does not shadow the core's
`Editor.Placement` (a split's axis and side, `Editor/Layout.lean`), which
`place` uses.

## Making the place

`place`, given the view the finder was asked from and the label of the
workspace searched, makes the window the chosen file opens in, and returns
its view:

- **`here`** makes nothing: the view itself.
- **`tab`** opens a new tab after the view's (`ViewId.newTab`, moved after
  the view's tab when another is in view, as `tab-new` does), focuses its
  window, and names the tab the label (`changeTab (.rename …)`).
- **`split`** and **`splitVertically`** split the view's window
  (`ViewId.split`), the new window before it, above or left of it, and
  focus it, as `window-split` and `window-split-vertically` do.

A refusal of the layout is returned, and nothing is focused or named after
it. `place` uses the core's API, not the tab and window commands by name:
it needs the new view back, which a command run by name does not return,
and the workspace package so needs neither `tab-commands-api` nor
`window-commands-api`.

The finder calls `place` only once it has a file to open, so a cancelled
finder leaves the tabs and windows as they were (`Workspace/FindFile.lean`,
"The command").

## Where an addition goes

| Addition | Where |
|---|---|
| Another placement | A case of `OpenIn`, its word in `OpenIn.word` and `OpenIn.all`, and a branch of `place` |

Pinned by `WorkspaceTest.openInChecks`, on the finder checks' driver over
the models.
-/

namespace Editor.Workspace

/-- Where a switched-to project's chosen file opens (the module docs). -/
inductive OpenIn where
  /-- The window the switch was asked from. -/
  | here
  /-- A new tab after the asking window's, named the workspace's label. -/
  | tab
  /-- A new window above the asking one. -/
  | split
  /-- A new window left of the asking one. -/
  | splitVertically
  deriving DecidableEq, Repr

namespace OpenIn

/-- Every placement, in the order a sentence lists them. -/
def all : List OpenIn :=
  [.here, .tab, .split, .splitVertically]

/-- The word that names `openIn` among a command's arguments. -/
def word : OpenIn → String
  | .here => "here"
  | .tab => "tab"
  | .split => "split"
  | .splitVertically => "split-vertically"

/-- The placement the word `text` names, if it names one. -/
def ofWord? (text : String) : Option OpenIn :=
  all.find? (·.word == text)

/-- The words of every placement as a sentence lists them: `here, tab, split
or split-vertically`. -/
def words : String :=
  match (all.map word).reverse with
  | last :: before@(_ :: _) => s!"{", ".intercalate before.reverse} or {last}"
  | words => " ".intercalate words

/-- `openIn` as the arguments that carry it: its word. -/
def arguments (openIn : OpenIn) : List Argument :=
  [.str openIn.word]

/-- The placement `arguments` carry (`arguments`): `here` for none, the
placement of its first word, and none for a first argument that is no
placement's word. -/
def ofArguments? : List Argument → Option OpenIn
  | [] => some .here
  | .str text :: _ => ofWord? text
  | _ :: _ => none

/-- What the command `command` says of `arguments`, whose first is no
placement's word (`ofArguments?`): `<command>: <word> is no placement: here,
tab, split or split-vertically`. -/
def badPlacement (command : String) (arguments : List Argument) : String :=
  let word :=
    match arguments with
    | .str text :: _ => text
    | argument :: _ => reprStr argument
    | [] => ""
  s!"{command}: {word} is no placement: {words}"

/-- Makes the window the chosen file opens in, from `view`, the tab named
`label` ("Making the place", in the module docs), and returns its view, or
the layout's refusal. -/
def place (openIn : OpenIn) (view : ViewId) (label : String) :
    EditorM (Except LayoutRefusal ViewId) := do
  match openIn with
  | .here =>
    return .ok view
  | .tab =>
    let state ← editorState
    let from_ := (state.frame.tabOf? view).getD state.frame.tabIndex
    match ← view.newTab with
    | .error refusal =>
      return .error refusal
    | .ok made =>
      -- The new tab is opened after the tab in view; it goes after the view's.
      if from_ != state.frame.tabIndex then
        if let .error refusal← changeTab (.move (state.frame.tabIndex + 1) (from_ + 1)) then
          return .error refusal
      if let .error refusal← made.focus then
        return .error refusal
      let index := ((← editorState).frame.tabOf? made).getD (from_ + 1)
      if let .error refusal← changeTab (.rename index (some label)) then
        return .error refusal
      return .ok made
  | .split =>
    splitFocused view { before := true }
  | .splitVertically =>
    splitFocused view { axis := .columns, before := true }
where
  /-- The window of `view` split as `placement` says, and the new one
  focused. -/
  splitFocused (view : ViewId) (placement : Placement) : EditorM (Except LayoutRefusal ViewId) := do
    match ← view.split placement with
    | .error refusal =>
      return .error refusal
    | .ok made =>
      if let .error refusal← made.focus then
        return .error refusal
      return .ok made

end OpenIn

end Editor.Workspace
