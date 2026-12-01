/-!
# The events

What arrives on the editor queue, as one Lean type: `Event`, a variant for
each kind of thing the queue delivers, with the instant it happened beside it
(`Received`). It is plain data and imports no binding, so keymaps and the
command loop see it under `lake test`; decoding it from the queue, and
posting one as a window would, is `Editor/Event/Queue.lean`, the one module on
the Lean side that knows how the queue lays an event out.

## The key

A key is its identity, the modifiers held, and whether the platform repeated
it (`Key`). Its identity is two things:

- the **logical** key, what the keyboard layout makes of it: a character, a
  named key, a dead key, or nothing the platform could say (`LogicalKey`);
- the **physical** key, where it is on the keyboard, whatever the layout
  (`PhysicalKey`).

A named key and a physical key are W3C UI Events names, as strings: the `key`
values (`Escape`, `ArrowLeft`) and the `code` values (`KeyA`, `Digit1`). So
the vocabulary grows with no table of numbers that Lean and Rust must change
in step. `NamedKey` has constants for the names Lean uses.

The text a key produced is not part of the key: it stays beside it in the
event (`Event.key`), because a key may have an identity and produce no text
(`Escape`), and an input method decides what text a key makes.

## The pointer and the resize

A pointer event is a press, a drag, a release or a wheel, with the position
in the frame, the button and the modifiers (`Pointer`). A resize is the
frame's new size and its scale factor, whether the window is in the
system's fullscreen, how far in its rounded bottom corners reach, and how
far down its title bar covers it, in logical points (`Resize`): the window
says so after every change of any of them, whether a request or the user
(the green button) made it. Positions and sizes are in the frame's physical
pixels; the corner and the top are in points.

## The pointer as a key

A primary press is stepped through the input scheme as a key, the named
key `<PrimaryPress>` (`NamedKey.primaryPress`, `Key.primaryPress`), with
the modifiers the pointer reports held (`Pointer.key?`). It is no W3C UI
Events `key` value, so no keyboard key is it, and key strings already write
and read it, so config binds it as any key (`bindKey "<PrimaryPress>" …`).
Held with control it is its own chord, `C-<PrimaryPress>`. A press of any
other button, a drag and a release are no key. What the loop does
with the key, and with the pointer events that are none, is
`Editor/Loop.lean`'s ("A pointer press").

A wheel is stepped as one of two keys, `<WheelDown>` (`NamedKey.wheelDown`,
`Key.wheelDown`), which brings later rows into view, and `<WheelUp>`, with
the pointer's modifiers held, so `C-<WheelDown>` is its own chord. Neither
is a W3C name. Which key, and how many rows it turns, is no function of the
event alone: a trackpad's pixels add up across events, so the key depends
on what the loop has kept, and it is not `Pointer.key?`'s. The rows come
from the delta (`WheelDelta.rows`):

- **The sign.** A delta is positive when the content moves right and down
  (`crates/editor-platform/src/lib.rs`), so a positive `y` shows earlier
  rows, `<WheelUp>`, and a negative one `<WheelDown>`. The OS has already
  applied natural scrolling; nothing here flips it.
- **Horizontal deltas are dropped**: only `y` is read, and a delta whose
  `y` is 0 turns no row.
- **A line delta** is a mouse's notches: `round(|y| × rowsPerNotch)` rows,
  at least one for a `y` that is not 0, so an accelerated wheel's part
  notch still scrolls. It keeps no remainder.
- **A pixel delta** is a trackpad's: `-y` is added to a signed remainder,
  positive downwards, and the whole rows of the default face's line height
  in it, truncated toward zero, are turned; the pixels left are kept. A
  reversal cancels against the remainder. A line height of 0 is taken as 1.

What the loop does with them is `Editor/Loop.lean`'s ("A wheel").

A pointer's position is in the frame's physical pixels, as a `Float`. The
pixel it is in is the floor of each coordinate (`Pointer.pixels?`), which is
the pixel whose box holds it; a negative or NaN coordinate is in no pixel of
the frame, so a drag past its left edge never floors to the first column.
The rectangles of the views are whole physical pixels too, so no scale is
taken off.

## Files to open

When the system asks the program to open files (Finder's "Open With", a
double-click on a document of a type the app claims, a drop on its Dock
icon), the window reports them as one event, `Event.openFiles`, with the
absolute paths in the order the system gave them. The window holds files it
is told of before it has opened, and reports them after `windowOpened` and
the resize after it. What the loop does with them is `Editor/Loop.lean`'s.

## A parse delivered

The library's syntax service reports each delivery of a parse of a
highlighted text as `Event.parsed`, from the library's source. It carries
nothing: the loop changes no state for it and publishes a scene, which the
library lays out with the new tree. A host hands it to its loop as it hands
a window's event (`Editor/Headless.lean`, `Running.handle`).

## Where an addition goes

Two roadmaps build on these events. The display pipeline owns producing them
from winit in Rust; the command loop owns what Lean does with them. The
macOS integration roadmap owns both sides of the system's quit
(`quitRequested`): the application delegate that reports it, and the loop's
`quit` that answers it; and both sides of a menu item chosen (`menu`): the
menu bar's target that reports it, and the loop's invocation of its
command.

| Addition | Lean (command loop) | Rust (display pipeline) |
|---|---|---|
| A new event kind | A variant of `Event`, a tag in `Ffi.EventKind`, a case in `Event.ofFfi` and `Event.post` | A variant of `editor_platform::Input`, a tag in `EventKind`, a row in `window::event` and `window::input` |
| A new key attribute | A field of `Key` (or of `Modifiers`), its words appended in `Event.ofFfi` and `Event.post` | A field of `editor_platform::Key`, its words appended in `window.rs` |
| A new named key or physical code | A `NamedKey` constant, if Lean names it; no tag | The adapter produces the W3C name; nothing to add |
| A new pointer event that becomes a key | A case of `Pointer.key?` and a `NamedKey` constant, or, for one whose key depends on what the loop keeps, as the wheel's does, a `NamedKey` constant and a case of `Loop.pointed`; no tag | Nothing to add |

Each row is pinned on its side: in Lean by `FfiTest.eventDecodeChecks` on
events built by hand and `FfiTest.eventChecks` against the library; in Rust
by the unit tests of `window.rs`.
-/

namespace Editor

/-- A key with a name and no character: its W3C UI Events `key` value. -/
structure NamedKey where
  /-- The name, such as `Escape` or `ArrowLeft`. -/
  name : String
  deriving DecidableEq, Repr

namespace NamedKey

/-- `Escape`. -/
def escape : NamedKey :=
  ⟨"Escape"⟩

/-- `Enter`. -/
def enter : NamedKey :=
  ⟨"Enter"⟩

/-- `Tab`. -/
def tab : NamedKey :=
  ⟨"Tab"⟩

/-- `Backspace`. -/
def backspace : NamedKey :=
  ⟨"Backspace"⟩

/-- `Delete`. -/
def delete : NamedKey :=
  ⟨"Delete"⟩

/-- `Insert`. -/
def insert : NamedKey :=
  ⟨"Insert"⟩

/-- `Home`. -/
def home : NamedKey :=
  ⟨"Home"⟩

/-- `End`. -/
def end_ : NamedKey :=
  ⟨"End"⟩

/-- `PageUp`. -/
def pageUp : NamedKey :=
  ⟨"PageUp"⟩

/-- `PageDown`. -/
def pageDown : NamedKey :=
  ⟨"PageDown"⟩

/-- `ArrowUp`. -/
def arrowUp : NamedKey :=
  ⟨"ArrowUp"⟩

/-- `ArrowDown`. -/
def arrowDown : NamedKey :=
  ⟨"ArrowDown"⟩

/-- `ArrowLeft`. -/
def arrowLeft : NamedKey :=
  ⟨"ArrowLeft"⟩

/-- `ArrowRight`. -/
def arrowRight : NamedKey :=
  ⟨"ArrowRight"⟩

/-- `PrimaryPress`: the key a press of the pointer's primary button is
stepped through the input scheme as (the module docs, "The pointer as a
key"). It is no W3C UI Events name, so no keyboard key is it. -/
def primaryPress : NamedKey :=
  ⟨"PrimaryPress"⟩

/-- `WheelDown`: the key a wheel that brings later rows into view is
stepped through the input scheme as (the module docs, "The pointer as a
key"). It is no W3C UI Events name. -/
def wheelDown : NamedKey :=
  ⟨"WheelDown"⟩

/-- `WheelUp`: the key a wheel that brings earlier rows into view is
stepped through the input scheme as. It is no W3C UI Events name. -/
def wheelUp : NamedKey :=
  ⟨"WheelUp"⟩

end NamedKey

/-- What the keyboard layout makes of a key. -/
inductive LogicalKey where
  /-- A key that produces a character: the characters the layout gives it,
  usually one. -/
  | character (text : String)
  /-- A key with a name and no character. -/
  | named (key : NamedKey)
  /-- A dead key: it produces nothing by itself and changes the key after it.
  The character it would add, when the platform says. -/
  | dead (char : Option Char)
  /-- The platform could not say. -/
  | unidentified
  deriving DecidableEq, Repr

/-- Where a key is on the keyboard, whatever the layout. -/
inductive PhysicalKey where
  /-- The key's W3C UI Events `code` value, such as `KeyA`. -/
  | code (name : String)
  /-- The platform could not say. -/
  | unidentified
  deriving DecidableEq, Repr

/-- The modifier keys held. -/
structure Modifiers where
  /-- Shift. -/
  shift : Bool := false
  /-- Control. -/
  control : Bool := false
  /-- Alt, which macOS calls Option. -/
  alt : Bool := false
  /-- The system key: Command on macOS, the Windows key elsewhere. -/
  superKey : Bool := false
  deriving DecidableEq, Repr

/-- A key: which it is, the modifiers held, and whether the platform repeated
it because it is held. Whether it went down or up, and the text it produced,
are the event's (`Event.key`). -/
structure Key where
  /-- What the layout makes of it. -/
  logical : LogicalKey
  /-- Where it is. -/
  physical : PhysicalKey := .unidentified
  /-- The modifiers held. -/
  modifiers : Modifiers := {}
  /-- Whether this is a press the platform repeated because the key is
  held. -/
  repeated : Bool := false
  deriving DecidableEq, Repr

/-- The modifiers held, as a key is described: their names joined with `+`
(`shift`, `control`, `alt`, `super`, in that order), or `-` for none. -/
def Modifiers.describe (modifiers : Modifiers) : String :=
  let held :=
    [(modifiers.shift, "shift"), (modifiers.control, "control"), (modifiers.alt, "alt"),
          (modifiers.superKey, "super")].filterMap
      fun (isHeld, name) => if isHeld then some name else none
  if held.isEmpty then "-" else "+".intercalate held

/-- A logical key as a key is described: a character as itself, a named key
as its name in angle brackets (`<Escape>`), a dead key as `<Dead>` or
`<Dead ´>`, and an unidentified one as `<Unidentified>`. -/
def LogicalKey.describe : LogicalKey → String
  | .character text => text
  | .named key => s!"<{key.name}>"
  | .dead none => "<Dead>"
  | .dead (some char) => s!"<Dead {char}>"
  | .unidentified => "<Unidentified>"

/-- A physical key as a key is described: its code, or `-` when the platform
could not say. -/
def PhysicalKey.describe : PhysicalKey → String
  | .code name => name
  | .unidentified => "-"

/-- A key for output: its logical key, its physical key and its modifiers,
separated by spaces, such as `a KeyA shift+control` or `<Escape> - -`. -/
def Key.describe (key : Key) : String :=
  s!"{key.logical.describe} {key.physical.describe} {key.modifiers.describe}"

/-- A pointer button. -/
inductive Button where
  /-- The main button: usually the left. -/
  | primary
  /-- The context button: usually the right. -/
  | secondary
  /-- The middle button, often the wheel. -/
  | middle
  /-- The back button. -/
  | back
  /-- The forward button. -/
  | forward
  /-- Another button, by the platform's number for it. -/
  | other (number : Nat)
  deriving DecidableEq, Repr

/-- How far a wheel turned. -/
inductive WheelDelta where
  /-- In columns and lines, as a mouse wheel's notches count. -/
  | lines (x y : Float)
  /-- In physical pixels, as a trackpad scrolls. -/
  | pixels (x y : Float)
  deriving BEq, Repr

/-- What a pointer did. -/
inductive PointerAction where
  /-- A button went down. -/
  | press
  /-- The pointer moved with a button held. -/
  | drag
  /-- A button came up. -/
  | release
  /-- A wheel turned, or a trackpad scrolled, by `delta`. -/
  | wheel (delta : WheelDelta)
  deriving BEq, Repr

/-- What the pointer did, where in the frame, with which button, and the
modifiers held. -/
structure Pointer where
  /-- What happened. -/
  action : PointerAction
  /-- How far from the left of the frame, in physical pixels. -/
  x : Float
  /-- How far from the top of the frame, in physical pixels. -/
  y : Float
  /-- The button that went down or up, or that is held while dragging;
  `none` when there is none, as for a wheel. -/
  button : Option Button
  /-- The modifiers held. -/
  modifiers : Modifiers := {}
  deriving BEq, Repr

/-- The key a press of the pointer's primary button is, with `modifiers`
held: `<PrimaryPress>` (`NamedKey.primaryPress`). -/
def Key.primaryPress (modifiers : Modifiers := {}) : Key :=
  { logical := .named .primaryPress, modifiers }

/-- The key `pointer` is stepped through the input scheme as: the primary
press with the pointer's modifiers (`Key.primaryPress`) for a press of the
primary button, and none for any other pointer event (the module docs, "The
pointer as a key"). -/
def Pointer.key? (pointer : Pointer) : Option Key :=
  match pointer.action, pointer.button with
  | .press, some .primary => some (Key.primaryPress pointer.modifiers)
  | _, _ => none

/-- The key a wheel that brings later rows into view is, with `modifiers`
held: `<WheelDown>` (`NamedKey.wheelDown`). -/
def Key.wheelDown (modifiers : Modifiers := {}) : Key :=
  { logical := .named .wheelDown, modifiers }

/-- The key a wheel that brings earlier rows into view is, with `modifiers`
held: `<WheelUp>` (`NamedKey.wheelUp`). -/
def Key.wheelUp (modifiers : Modifiers := {}) : Key :=
  { logical := .named .wheelUp, modifiers }

/-- The rows `delta` turns, signed, down when positive and `0` for none, and
the remainder to keep, in physical pixels, positive downwards (the module
docs, "The pointer as a key"). A line delta is `round(|y| × perNotch)`
rows, at least one for a `y` that is not 0, and keeps no remainder. A pixel
delta adds `-y` to `remainder` and turns its whole rows of `lineHeight`,
truncated toward zero, keeping the pixels left; a `lineHeight` of 0 is
taken as 1. Only `y` is read, and a `y` that is not finite turns nothing:
the remainder is kept for pixels, and none is kept for lines. -/
def WheelDelta.rows (delta : WheelDelta) (perNotch lineHeight : Nat) (remainder : Float) :
    Int × Float :=
  match delta with
  | .lines _ y =>
    if !y.isFinite || y == 0.0 then (0, 0.0)
    else
      let rows : Int := max 1 (y.abs * perNotch.toFloat).round.toUInt64.toNat
      (if y < 0.0 then rows else -rows, 0.0)
  | .pixels _ y =>
    if !y.isFinite then (0, remainder)
    else
      let height := (max 1 lineHeight).toFloat
      let sum := remainder - y
      let whole := sum / height
      let rows : Int :=
        if whole < 0.0 then -((-whole).floor.toUInt64.toNat : Int) else whole.floor.toUInt64.toNat
      (rows, sum - Float.ofInt rows * height)

/-- The whole pixel a coordinate of the frame is in: its floor; none for a
negative or NaN coordinate, which is in no pixel of the frame. -/
def Pointer.pixel? (coordinate : Float) : Option Nat :=
  if coordinate.isNaN || coordinate < 0 then none else some coordinate.floor.toUInt64.toNat

/-- The whole pixel of the frame `pointer` is in, as `(x, y)`
(`Pointer.pixel?`); none when either coordinate is in none. -/
def Pointer.pixels? (pointer : Pointer) : Option (Nat × Nat) := do
  return (← Pointer.pixel? pointer.x, ← Pointer.pixel? pointer.y)

/-- A pointer button as a pointer event is described: `primary`,
`secondary`, `middle`, `back`, `forward`, or the platform's number. -/
def Button.describe : Button → String
  | .primary => "primary"
  | .secondary => "secondary"
  | .middle => "middle"
  | .back => "back"
  | .forward => "forward"
  | .other number => toString number

/-- How far a wheel turned, as a pointer event is described: `lines` or
`pixels`, then `x,y` as `Float.toString` writes them, such as
`lines 0.000000,-1.000000`. -/
def WheelDelta.describe : WheelDelta → String
  | .lines x y => s!"lines {x},{y}"
  | .pixels x y => s!"pixels {x},{y}"

/-- What a pointer did, as a pointer event is described: `press`, `drag`,
`release`, or `wheel` and its delta (`WheelDelta.describe`). -/
def PointerAction.describe : PointerAction → String
  | .press => "press"
  | .drag => "drag"
  | .release => "release"
  | .wheel delta => s!"wheel {delta.describe}"

/-- A pointer event for output: its action, its button or `-` for none, its
position as `x,y`, each as `Float.toString` writes it, and its modifiers
(`Modifiers.describe`), separated by spaces, such as
`press primary 28.000000,16.000000 -`. -/
def Pointer.describe (pointer : Pointer) : String :=
  let button := (pointer.button.map Button.describe).getD "-"
  s!"{pointer.action.describe} {button} {pointer.x},{pointer.y} {pointer.modifiers.describe}"

/-- The frame's new size and scale factor, whether the window is in the
system's fullscreen, how far in its rounded bottom corners reach, and how far
down its title bar covers it. -/
structure Resize where
  /-- The drawable width, in physical pixels. -/
  width : Nat
  /-- The drawable height, in physical pixels. -/
  height : Nat
  /-- How many physical pixels a logical pixel is. -/
  scale : Float
  /-- Whether the window is in the system's fullscreen. -/
  fullscreen : Bool := false
  /-- How far in from the window's left and right edges its rounded bottom
  corners reach, in whole logical points: 0 for square corners and in
  fullscreen. The window says it with every resize, as it says fullscreen
  (`editor-platform`'s `Resize::corner_clearance`). -/
  corner : Nat := 0
  /-- How far down the window's title bar covers it, in whole logical
  points: 0 in fullscreen and with the standard title bar
  (`editor-platform`'s `Resize::top_inset`). -/
  top : Nat := 0
  deriving BEq, Repr

/-- What kind of thing an event came from. -/
inductive EventSourceKind where
  /-- The Rust library itself. -/
  | library
  /-- Lean code, posting to the queue. -/
  | lean
  /-- The library's scripted source, a fake for tests. -/
  | script
  /-- A window; the source's id is the window's number. -/
  | window
  deriving DecidableEq, Repr

/-- Where an event came from. -/
structure EventSource where
  /-- The kind of source. -/
  kind : EventSourceKind
  /-- Which source of that kind, in numbers the source chose. -/
  id : UInt64
  deriving DecidableEq, Repr

/-- One thing the editor queue delivers. A new kind is a variant here
("Where an addition goes", in the module docs). -/
inductive Event where
  /-- A message with no meaning to the library: its code and text are
  whatever `source` chose. -/
  | message (source : EventSource) (code : UInt64) (text : String)
  /-- The service `source` finished the request `id`. -/
  | completion (source : EventSource) (id : UInt64)
  /-- The window is open, on the platform of this name. -/
  | windowOpened (platform : String)
  /-- The window gained the keyboard focus, or lost it. -/
  | focus (gained : Bool)
  /-- `key` went down (`pressed`) or up, and produced `text`, which may be
  empty. -/
  | key (key : Key) (pressed : Bool) (text : String)
  /-- An input method became available to the window. -/
  | compositionEnabled
  /-- The input method is no longer available to the window. -/
  | compositionDisabled
  /-- A composition ended with `text`. -/
  | commit (text : String)
  /-- The text an input method is composing is now `text`; it is not yet
  part of the input. -/
  | preedit (text : String)
  /-- The pointer did something in the window. -/
  | pointer (pointer : Pointer)
  /-- The frame changed size, or its scale factor did. -/
  | resize (resize : Resize)
  /-- The user asked for the window to be closed. It stays open until Lean
  closes it. -/
  | closeRequested
  /-- The system asked for these files to be opened, absolute, in its
  order. -/
  | openFiles (paths : List String)
  /-- The system asked the program to quit: Command-Q, Quit from the Dock,
  a logout, restart or shutdown. The editor puts it through its `quit`, and
  answers the frame `keepRunning` when it does not quit. Not `quit`, which
  is the queue's end. -/
  | quitRequested
  /-- A command item of the menu bar was chosen: the command of this name
  runs, as an invocation no key yielded (`Editor/Menu.lean`). -/
  | menu (command : String)
  /-- The library delivered a parse of a highlighted text: a scene
  published now is drawn with it (`Editor/Highlight.lean`). -/
  | parsed
  /-- The queue has been quit: the loop pulling it must return. -/
  | quit
  deriving BEq, Repr

/-- An event, and when its source says it happened: nanoseconds on the
library's input clock, or 0 when the source does not say. Only a window
says. -/
structure Received where
  /-- What happened. -/
  event : Event
  /-- When. -/
  stamp : UInt64
  /-- Whether the library counted this event as a press of the interrupt
  key when it arrived, and raised the interrupt flag for it. The loop that
  takes the event off the queue lowers the flag, for these events and for
  no other (`Loop.take`, `Editor/Loop.lean`). -/
  interrupt : Bool := false
  deriving BEq, Repr

end Editor
