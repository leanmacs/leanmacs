import Editor.Command.Call
import Editor.Config.Packages
import Editor.Event
import Editor.Loop.Driver
import Editor.State
import Editor.Test.AtPoint
import Editor.Test.Editing
import Editor.Test.Loop
import Editor.Test.Minibuffer
import Editor.Test.Models
import Editor.Text
import Evil.Compiled
import Evil.Vim.Default

/-!
# Evil's test kit

The driver of evil's checks under the Vim scheme that ships, which the
package's test support is written on (`EvilTest/Support/Evil.lean`, which
imports it): the loop and the driver over the Vim scheme (`EvilLoop`,
`EvilDriver`), what a
step is handed (`evilHanded`: evil's commands, the kit's minibuffer's and
at-point's, and a check's own), the state and the driver over a fixture
(`evilState`, `evilDriver`), keys fed to it (`evilFed`), and what a view of
it shows (`evilSelection`, `evilShown`). A fixture writes its text with the
cursor as a bar, the notation of the core's kit (`barred`, `withBar`,
`Editor/Test/Editing.lean`), which these are written on.

It was the core's feature kit `Editor.Evil.Kit`, which other features'
tests drove their commands under evil's keys through, until the
features-as-packages roadmap's phase 7 moved it here with evil: every other
feature's tests run on the test scheme now, and a module of this package's
tests is no test double of the core, so no other package may import it
(`docs/design/packages.md`, "What a package may import"). Its declarations
keep their namespace, `Editor.Test`.
-/

namespace Editor.Test

open Editor

/-- The loop the evil checks run: one over the Vim scheme that ships. -/
abbrev EvilLoop :=
  Loop Vim.Default.scheme

/-- The driver the evil checks run: one over the Vim scheme that ships. -/
abbrev EvilDriver :=
  Loop.Driver Vim.Default.scheme

/-- The indentation the evil checks' config sets for a buffer whose language
sets none: four spaces, and a tab eight columns wide. The checks set it
themselves, as config's `defaultIndentUnit` and `defaultTabWidth` would, so
that no check of evil's follows the core's shipped default, which is the
core's to pin (`AGENTS.md`, "Crate coupling"). A check that needs other
settings sets its buffer's language's, or its buffer's own. -/
def evilIndentation : Language.Indentation.Override :=
  { unit := some (.spaces 4), tabWidth := some 8 }

/-- What a step of the evil checks is handed: no active keymaps, so that a
key is looked up in the keymaps of its view's Vim state alone, and the
commands compiled code registers for evil (`Evil.package.registered.commands`), and the
kit's for the minibuffer (`Test.Minibuffer.package.registered.commands`,
`Editor/Test/Minibuffer.lean`), so that `/` and `?` ask and are answered, and the kit's for completion at point
(`Test.AtPoint.package.registered.commands`, `Editor/Test/AtPoint.lean`), so
that insert state's `RET`, `TAB` and `C-g` type and quit as the package that
ships has them do, and those of `more`, each under the
name it is registered under, then `commands`. A
command of `more` runs in place of one of evil's of the same name, as the
registry's latest entry of a name does. Config's default indentation is
`evilIndentation`. -/
def evilHanded (more : Array Config.Registration := #[])
    (commands : List (String × Dispatched) := []) : Loop.Keys Vim.Default.scheme :=
  { registered := { indentation := evilIndentation }
    command? := fun name =>
      match
        (Evil.package.registered.commands ++ Test.Minibuffer.package.registered.commands ++
              Test.AtPoint.package.registered.commands ++
              more).findRev?
          (·.name == name) with
      | some { action := .call run, .. } =>
        some fun call => do
          run call
          return none
      | _ => (commands.find? (·.1 == name)).map (·.2) }

/-- A state of the evil checks: one buffer, `scratch`, over a text made
holding `contents`, so that nothing is pending in its history, and one
window on it, focused, in a frame of 640 by 480, whose selection is one
cursor at the byte offset `head`, of the shape the Vim scheme that ships
reports of a view before any key. -/
def evilState (contents : String) (head : Nat) : TextM EditorState :=
  barState contents head (Vim.Default.scheme.report Vim.Default.scheme.init ⟨0⟩).shape

/-- A driver of the evil checks over the state the fixture `fixture` says
(`evilState`), each step handed `handed`, with no job registered; `none` if
making the state was refused. -/
def evilDriver (fixture : String) (handed : Loop.Keys Vim.Default.scheme := evilHanded) :
    Option EvilDriver :=
  let (contents, head) := barred fixture
  (Loop.Driver.over handed (fun _ => none) (evilState contents head) editorModel).toOption

/-- `driver` fed a press of each key the key string `text` names, in
order. -/
def evilFed (driver : EvilDriver) (text : String) : EvilDriver :=
  keysFed driver text

/-- The selection of the view `view` of `driver`, as the text model has
it. -/
def evilSelection (driver : EvilDriver) (view : ViewId := ⟨0⟩) : Option Selection :=
  selectionOf driver view

/-- What the view `view` of `driver` shows, as a fixture writes it: its
buffer's text with a bar at the head of its selection's primary range. -/
def evilShown (driver : EvilDriver) (view : ViewId := ⟨0⟩) : String :=
  shownOf driver view

end Editor.Test
