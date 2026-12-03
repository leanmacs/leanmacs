import Editor.Display
import Editor.Layout

/-!
# Floating windows

A float is a window of the frame kept apart from the tiled list and the
edges (`Frame.floats`, `Editor/State.lean`), drawn above them in stacking
order. This module is what a float is and where it goes: its anchor, its
size and the placement rule. It is pure, and every placement is total
over any rectangles.

- **An anchor** (`Floating.Anchor`) is what a float is placed against: the
  frame, centred in the area floats are kept in; a window, centred in that
  window's rectangle; or a position of a window's buffer, an anchor marker of
  its text, beside which the float goes; or the bottom edge of
  that area, a number of text rows tall, across its full width (a transient
  menu's panel, as magit draws one). An anchor window is a tiled or docked
  window, never a float. A float that is no window may also be placed
  **beside a float** (`besideFloat`), against that float's rectangle: a
  session at point's documentation, beside its candidate list. The anchor
  float is always placed first, and its rectangle handed in, so placement
  never recurses. `Anchor` has no case for it: no window float is placed
  against another float, and one that was would make the state's
  rectangles (`EditorState.rects`) order floats by what each is placed
  against.
- **A size** (`Floating.Share`) is a share in percent of what the float is
  placed in: the area for the frame and a position, the window's rectangle
  for a window. It is the same unit as an edge's size and main's share,
  since Lean knows no column width and handles no scale. A resize steps it
  by 5 on one axis, clamped to 5..100 (`Share.resized`), so a float never
  shrinks to nothing. A float docked at the bottom ignores its share: its
  size is its anchor's row count and the area's width, so a resize of its
  share changes nothing it shows. Placed beside a position, a size
  (`Floating.Size`) is either a share (`share`) or its content's own
  extent (`content rows width`): `rows` text rows, with no status row, and
  `width` pixels, each at most the area's (`Size.extent`). Choosing between
  them is a case of the size, not of the placement.
- **Pinned or transient** (`Floating.pinned`). A pinned float stays until it
  is closed. A transient one closes when the focus leaves it or the window
  it was opened from, or when its anchor goes off screen
  (`Editor/State.lean`, "A floating window").
- **Where its position anchor was drawn** at the last publish is kept on the
  float (`Floating.spot`, in frame pixels), so the rectangles of a state
  (`EditorState.rects`) stay pure: the spot is the one answer of the
  display they read, and the publish keeps it (`Editor/Loop.lean`).
- **Drawn beside a position** (`Floating.Drawn`): what a publish found of
  a float placed beside a position and sized to its content that is no
  window, the spot of its position and its content's measured width, in
  pixels. It is kept by what owns the float, as the spot is kept on a
  window float, so the rectangle stays pure (`Drawn.placed`). A session at
  point's candidate list is the first such float (`Editor/State.lean`, "A
  session at point").

## Placement

- `centred share rect` is the share of `rect`, centred in it, rounded down.
- `besideSized size heights spot area` places a float against a position
  whose spot is `spot`, in frame pixels, its `height` its row's. A spot
  outside the area is clamped into it first. `beside share` is it for a
  share.
  1. Its width and height are what its size asks for in `area`
     (`Size.extent`): the shares of `area`, or its content's width and its
     rows of `heights.text`, at most the area's.
  2. Across, it starts at the position, or shifted left just enough to stay
     inside the area.
  3. Down, it goes below the row when it fits there, and else above it,
     flipped, its bottom at the row's top, when it fits there.
  4. Else it goes on the side with more room, below on a tie, its height
     clamped to that room: corfu's and Vim's popup rule.
- `besideFloat size heights anchor area` places a float against another
  float's rectangle `anchor`, corfu-popupinfo's order (right, left, then
  vertical). The anchor is clamped into the area first, so the rule is
  total.
  1. Its width and height are what its size asks for in `area`
     (`Size.extent`).
  2. Across, its top is the anchor's, shifted up just enough to stay
     inside the area.
  3. It goes right of the anchor when its width fits there, and else left
     of it when it fits there.
  4. Else it goes below or above the anchor, whichever has more room,
     below on a tie, its height clamped to that room, and across at the
     anchor's left, shifted left just enough to stay inside the area.
- `docked rows heights area` is the float docked at the bottom: the area's
  full width, its last row on the area's last row, `rows` text rows and its
  status row tall (`Display.Heights`, the row heights of the last publish),
  clamped to the area. It keeps rows rather than pixels, so a new font
  re-sizes it at the next publish.

The area a float is kept in is the tiled area (`EditorState.tiled`), not
the whole frame, so a float never covers the echo row, the minibuffer's
view or a tab bar cut off the frame. `ModelTest.floatChecks` pins the
placement, by properties over areas, windows, spots anywhere in them, row
heights, shares, row counts and widths, and by examples; beside a float,
by properties over areas, anchor floats anywhere in them and past their
edges, row heights and sizes (inside the area, disjoint from the anchor
when its size fits on a side, and in the rule's order), and by examples.
-/

namespace Editor

namespace Floating

/-- What a float is placed against. -/
inductive Anchor where
  /-- Centred in the area floats are kept in. -/
  | frame
  /-- Centred in the rectangle of the window `view`. -/
  | window (view : ViewId)
  /-- Beside a position of the buffer of the window `view`: `marker` is an
  anchor marker of that buffer's text. -/
  | position (view : ViewId) (marker : MarkerId)
  /-- Docked to the bottom edge of the area floats are kept in, its full
  width, `rows` text rows and its status row tall, clamped to the area. -/
  | bottom (rows : Nat)
  deriving DecidableEq, Repr

/-- The window an anchor is placed against, if it is one. -/
def Anchor.view? : Anchor → Option ViewId
  | .frame => none
  | .window view => some view
  | .position view _ => some view
  | .bottom _ => none

/-- The marker a position anchor holds, if it is one. -/
def Anchor.marker? : Anchor → Option MarkerId
  | .position _ marker => some marker
  | _ => none

/-- A float's size, in percent of what it is placed in: the area for the
frame and a position, the window's rectangle for a window. -/
structure Share where
  /-- Across, in percent. -/
  width : Nat := 60
  /-- Down, in percent. -/
  height : Nat := 50
  deriving DecidableEq, Repr

/-- The least a share is on either axis, in percent. -/
def Share.least : Nat :=
  5

/-- The share with its width (`columns`) or its height (`rows`) grown or
shrunk by `steps` steps of 5 percent, clamped to 5..100 (`Share.least`), so
a float never shrinks to nothing. -/
def Share.resized (share : Share) (axis : Axis) (grow : Bool) (steps : Nat) : Share :=
  let moved (value : Nat) : Nat :=
    let value := if grow then value + 5 * steps else value - 5 * steps
    max Share.least (min 100 value)
  match axis with
  | .columns => { share with width := moved share.width }
  | .rows => { share with height := moved share.height }

/-- `share` percent of `extent`, at most the whole. -/
def Share.of (share extent : Nat) : Nat :=
  extent * min share 100 / 100

/-- The share `share` of `rect`, centred in it, rounded down. -/
def centred (share : Share) (rect : Rect) : Rect :=
  let width := Share.of share.width rect.width
  let height := Share.of share.height rect.height
  { x := rect.x + (rect.width - width) / 2, y := rect.y + (rect.height - height) / 2, width
    height }

/-- How a float placed beside a position is sized (the module docs, "A
size"): a share of the area, or its content's own extent. -/
inductive Size where
  /-- A share of the area, in percent on each axis. -/
  | share (share : Share)
  /-- `rows` text rows tall, with no status row, and `width` pixels wide. -/
  | content (rows : Nat) (width : Nat)
  deriving DecidableEq, Repr

/-- The width and height `size` asks for in `area`, in pixels, with text
rows `heights.text` tall: the shares of the area, or the content's width
and its rows, each at most the area's. -/
def Size.extent (size : Size) (heights : Display.Heights) (area : Rect) : Nat × Nat :=
  match size with
  | .share percents => (Share.of percents.width area.width, Share.of percents.height area.height)
  | .content rows width => (min width area.width, min (rows * heights.text) area.height)

/-- A float of `size`, its text rows `heights.text` tall, placed against a
position drawn at `spot` (in frame pixels, its `height` its row's), inside
`area` (the module docs, "Placement"). -/
def besideSized (size : Size) (heights : Display.Heights) (spot : Display.Spot) (area : Rect) :
    Rect :=
  let right := area.x + area.width
  let bottom := area.y + area.height
  let (width, height) := size.extent heights area
  -- The spot clamped into the area, so the placement stays total.
  let top := max area.y (min spot.y bottom)
  let rowBottom := min bottom (top + spot.height)
  let x := max area.x (min (max area.x (min spot.x right)) (right - width))
  let below := bottom - rowBottom
  let above := top - area.y
  if height ≤ below then { x, y := rowBottom, width, height }
  else
    if height ≤ above then { x, y := top - height, width, height }
    else
      if above ≤ below then { x, y := rowBottom, width, height := below }
      else { x, y := area.y, width, height := above }

/-- A float of `share` of `area`, placed against a position drawn at `spot`
(in frame pixels, its `height` its row's), inside `area` (the module docs,
"Placement"): `besideSized` of the share. -/
def beside (share : Share) (spot : Display.Spot) (area : Rect) : Rect :=
  besideSized (.share share) default spot area

/-- A float of `size`, its text rows `heights.text` tall, placed against the
float whose rectangle is `anchor` (placed first, so placement never
recurses), inside `area` (the module docs, "Placement"): right of it when
it fits there, else left, else below or above, whichever has more room,
clamped to that room. -/
def besideFloat (size : Size) (heights : Display.Heights) (anchor : Rect) (area : Rect) : Rect :=
  let right := area.x + area.width
  let bottom := area.y + area.height
  let (width, height) := size.extent heights area
  -- The anchor clamped into the area, so the placement stays total.
  let ax := max area.x (min anchor.x right)
  let ay := max area.y (min anchor.y bottom)
  let aRight := max ax (min (anchor.x + anchor.width) right)
  let aBottom := max ay (min (anchor.y + anchor.height) bottom)
  let y := max area.y (min ay (bottom - height))
  if width ≤ right - aRight then { x := aRight, y, width, height }
  else
    if width ≤ ax - area.x then { x := ax - width, y, width, height }
    else
      let x := max area.x (min ax (right - width))
      let below := bottom - aBottom
      let above := ay - area.y
      if above ≤ below then { x, y := aBottom, width, height := min height below }
      else
        let tall := min height above
        { x, y := ay - tall, width, height := tall }

/-- What a publish found of a float placed beside a position and sized to
its content that is no window (the module docs, "Drawn beside a
position"): where the position was drawn, in frame pixels, and how wide
the content measured, in pixels. -/
structure Drawn where
  /-- Where the position was drawn, in frame pixels, its `height` its
  row's. -/
  spot : Display.Spot
  /-- How wide the content measured, in pixels. -/
  width : Nat
  deriving DecidableEq, Repr

/-- Where a float of `rows` text rows drawn as `drawn` says goes in `area`,
its rows `heights.text` tall: beside its spot, sized to its content
(`besideSized`). -/
def Drawn.placed (drawn : Drawn) (rows : Nat) (heights : Display.Heights) (area : Rect) : Rect :=
  besideSized (.content rows drawn.width) heights drawn.spot area

/-- A float docked at the bottom of `area`: its full width, its last row on
the area's last row, `rows` rows of `heights.text` and a status row of
`heights.status` tall, clamped to the area (the module docs, "Placement"). -/
def docked (rows : Nat) (heights : Display.Heights) (area : Rect) : Rect :=
  let height := min area.height (rows * heights.text + heights.status)
  { x := area.x, y := area.y + area.height - height, width := area.width, height }

end Floating

/-- A floating window: a window of the frame kept apart from the tiled list
and the edges, above them. -/
structure Floating where
  /-- The window. -/
  view : ViewId
  /-- What it is placed against. -/
  anchor : Floating.Anchor
  /-- Its size. -/
  share : Floating.Share := {}
  /-- Pinned floats stay until closed; transient ones close when the focus
  leaves them or their anchor goes off screen. -/
  pinned : Bool := false
  /-- Where its position anchor was drawn at the last publish, in frame
  pixels; none until it has been, and for other anchors. -/
  spot : Option Display.Spot := none
  deriving DecidableEq, Repr

/-- Where `float` goes, in `area` (the tiled area), given the rectangles
`laid` the layout gave the tiles and the docked windows: centred in the
area for the frame; centred in its window's rectangle for a window, or in
the area when the window has none (monocle hides it); beside its spot for a
position, or as for its window before it has a spot; docked at the bottom
of the area for the bottom edge, its rows tall in `heights`. -/
def Floating.placed (float : Floating) (area : Rect) (laid : Array (ViewId × Rect))
    (heights : Display.Heights) : Rect :=
  let inWindow (view : ViewId) : Rect :=
    match laid.find? (·.1 == view) with
    | some (_, rect) => Floating.centred float.share rect
    | none => Floating.centred float.share area
  match float.anchor with
  | .frame => Floating.centred float.share area
  | .window view => inWindow view
  | .position view _ =>
    match float.spot with
    | some spot => Floating.beside float.share spot area
    | none => inWindow view
  | .bottom rows => Floating.docked rows heights area

end Editor
