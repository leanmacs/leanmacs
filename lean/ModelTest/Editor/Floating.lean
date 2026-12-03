import Editor.Display
import Editor.Floating
import Editor.Layout
import Editor.Scene
import Editor.Test.Geometry
import ModelTest.Check

/-!
# Model tests: `Editor/Floating.lean`

The model tests of `Editor/Floating.lean`: `floatChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- Whether `rect` is inside `area`. -/
def inside (area rect : Rect) : Bool :=
  area.x ≤ rect.x && area.y ≤ rect.y && rect.x + rect.width ≤ area.x + area.width &&
    rect.y + rect.height ≤ area.y + area.height

/-- Whether the float `Floating.beside` places for `share` against `spot`
in `area` keeps the placement rule (`Editor/Floating.lean`, "Placement"):
inside the area; against the row, its top the row's bottom or its bottom
the row's top, sharing no pixel with the row's band; at the spot's x, or
with its right edge the area's when the spot's would overflow, and never
right of the spot; the share of the area wide; and the share tall whenever
that fits on either side, below whenever it fits below. The spot is
clamped into the area first, as the placement clamps it. -/
def besideHolds (share : Floating.Share) (spot : Display.Spot) (area : Rect) : Bool :=
  let placed := Floating.beside share spot area
  let right := area.x + area.width
  let bottom := area.y + area.height
  let x := max area.x (min spot.x right)
  let top := max area.y (min spot.y bottom)
  let rowBottom := min bottom (top + spot.height)
  let width := Floating.Share.of share.width area.width
  let height := Floating.Share.of share.height area.height
  let below := bottom - rowBottom
  let above := top - area.y
  inside area placed && (placed.y == rowBottom || placed.y + placed.height == top) &&
    (placed.y + placed.height ≤ top || rowBottom ≤ placed.y) &&
    (if x + width ≤ right then placed.x == x else placed.x + placed.width == right) &&
    placed.x ≤ x &&
    placed.width == width &&
    if height ≤ below then placed.height == height && placed.y == rowBottom
    else if height ≤ above then placed.height == height else true

/-- Whether the float `Floating.besideSized` places for a size of `rows`
text rows and `width` pixels against `spot` in `area`, in `heights`, keeps
the content rule (`Editor/Floating.lean`, "Placement"): its rows tall, with
no status row, below the row when that fits and else above it, its bottom
at the row's top; and else on the side with more room, below on a tie, as
tall as that room; and the width asked for, or the area's when that is
wider. The spot is clamped into the area first, as the placement clamps
it. -/
def contentHolds (rows width : Nat) (heights : Display.Heights) (spot : Display.Spot)
    (area : Rect) : Bool :=
  let placed := Floating.besideSized (.content rows width) heights spot area
  let bottom := area.y + area.height
  let top := max area.y (min spot.y bottom)
  let rowBottom := min bottom (top + spot.height)
  let below := bottom - rowBottom
  let above := top - area.y
  let want := rows * heights.text
  placed.width == min width area.width &&
    if want ≤ below then placed.height == want && placed.y == rowBottom
    else
      if want ≤ above then placed.height == want && placed.y + placed.height == top
      else
        placed.height == max below above &&
          if above ≤ below then placed.y == rowBottom else placed.y == area.y

/-- The windows of the placement properties in `area`: the area itself, and
each window master-and-stack gives one to three windows in it. -/
def floatWindows (area : Rect) : List Rect :=
  area ::
    (List.range 3).flatMap fun count =>
      (Layout.default.place (windowsUpTo (count + 1)) ⟨0⟩ area).toList.map (·.2)

/-- The spots of the placement properties in `window`: at its left, middle
and last pixel, and at its top, middle and last row, of rows 1, 16 and the
window tall. -/
def floatSpots (window : Rect) : List Display.Spot :=
  let xs := [window.x, window.x + window.width / 2, window.x + window.width - 1]
  [1, 16, window.height].flatMap fun height =>
    let ys := [window.y, window.y + window.height / 2, window.y + window.height - height]
    xs.flatMap fun x => ys.map fun y => { x, y, height }

/-- The row heights of the placement properties: square rows, and rows
whose status row is taller than a text row. -/
def floatHeights : List Display.Heights :=
  [{ text := 16, status := 16, message := 16 }, { text := 17, status := 20, message := 16 }]

/-- Whether `a` and `b` share no pixel: either is empty, or one lies wholly
to a side of the other. -/
def disjoint (a b : Rect) : Bool :=
  a.width == 0 || a.height == 0 || b.width == 0 || b.height == 0 || a.x + a.width ≤ b.x ||
    b.x + b.width ≤ a.x ||
    a.y + a.height ≤ b.y ||
    b.y + b.height ≤ a.y

/-- The anchor floats of the properties of a float placed beside another, in
`area`: a quarter of the area at each of its four corners and in its
middle, one across its full width, the whole area, an empty one in its
middle, and one that runs past its right and bottom edges. -/
def floatAnchors (area : Rect) : List Rect :=
  let width := area.width / 4
  let height := area.height / 4
  let right := area.x + area.width
  let bottom := area.y + area.height
  [{ x := area.x, y := area.y, width, height }, { x := right - width, y := area.y, width, height },
    { x := area.x, y := bottom - height, width, height },
    { x := right - width, y := bottom - height, width, height },
    { x := area.x + (area.width - width) / 2, y := area.y + (area.height - height) / 2, width
      height }, { x := area.x, y := area.y + area.height / 2, width := area.width, height }, area,
    { x := area.x + area.width / 2, y := area.y + area.height / 2, width := 0, height := 0 },
    { x := right - width / 2, y := bottom - height / 2, width, height }]

/-- The sizes of the properties of a float placed beside another, in
`area`: every share made of `percents`, and a content of 0, 1, 3, 28 and
100 rows, each 0, 1, half the area's, the area's and more than the area's
pixels wide. -/
def besideFloatSizes (percents : List Nat) (area : Rect) : List Floating.Size :=
  (percents.flatMap fun width => percents.map fun height => .share { width, height }) ++
    [0, 1, 3, 28, 100].flatMap fun rows =>
      [0, 1, area.width / 2, area.width, area.width + 50].map (.content rows ·)

/-- Whether the float `Floating.besideFloat` places for `size` against the
float `anchor`, which lies inside `area`, in `heights`, keeps the order of
the rule (`Editor/Floating.lean`, "Placement"): right of the anchor, its
size, whenever its width fits there; else left of it whenever it fits
there; in either, its top the anchor's, or shifted up just enough to end
at the area's bottom. Else on the vertical side with more room, below on a
tie, against the anchor and as tall as its height or that room, whichever
is less, inside the area across. -/
def besideFloatOrders (size : Floating.Size) (heights : Display.Heights) (anchor area : Rect) :
    Bool :=
  let placed := Floating.besideFloat size heights anchor area
  let (width, height) := size.extent heights area
  let right := area.x + area.width
  let bottom := area.y + area.height
  let anchorRight := anchor.x + anchor.width
  let anchorBottom := anchor.y + anchor.height
  let below := bottom - anchorBottom
  let above := anchor.y - area.y
  let top := if anchor.y + height ≤ bottom then anchor.y else bottom - height
  if width ≤ right - anchorRight then placed == { x := anchorRight, y := top, width, height }
  else
    if width ≤ anchor.x - area.x then placed == { x := anchor.x - width, y := top, width, height }
    else
      placed.width == width && area.x ≤ placed.x && placed.x + width ≤ right &&
        if above ≤ below then placed.y == anchorBottom && placed.height == min height below
        else placed.y + placed.height == anchor.y && placed.height == min height above

/-- The checks of the placement of a float (`Editor/Floating.lean`): beside a
position, as a property over areas, windows in them, spots anywhere in
those windows, row heights and shares, and by examples; inside the area
whatever its size, and sized to its content, as properties over the same,
two sets of row heights, row counts and widths, and by an example;
beside another float, as properties over areas, anchor floats, row heights
and sizes (inside the area, disjoint from the anchor when it fits on a
side, and in the rule's order), and by examples; centred; and a share
resized. -/
def floatChecks : List Check :=
  let rect (x y width height : Nat) : Rect := { x, y, width, height }
  let percents := [0, 1, 25, 50, 60, 100]
  let shares : List Floating.Share :=
    percents.flatMap fun width => percents.map fun height => { width, height }
  let area := rect 0 0 640 464
  let widths (area : Rect) : List Nat := [0, 1, area.width / 2, area.width, area.width + 50]
  [{  name :=
        "criterion 2: a float placed beside a position lies inside the tiled area, for spots at the left, middle and last pixel and at the top, middle and last row of the area and of each window master-and-stack gives one to three windows in it, rows 1, 16 and the window tall, two sets of row heights, and sizes of every share from 0 to 100 on each axis and of 0, 1, 3, 28 and 100 rows each 0, 1, half the area's, the area's and more than the area's pixels wide"
      run :=
        pure <|
          sampleRects.all fun area =>
            let sizes : List Floating.Size :=
              shares.map .share ++
                [0, 1, 3, 28, 100].flatMap fun rows => (widths area).map (.content rows ·)
            (floatWindows area).all fun window =>
              (floatSpots window).all fun spot =>
                floatHeights.all fun heights =>
                  sizes.all fun size => inside area (Floating.besideSized size heights spot area) },
    { name :=
        "criterion 4: a float sized to its content is its rows times the text row tall, with no status row, below the row when that fits and else above it, and else on the side with more room clamped to that room, and as wide as asked or as the area, for spots at the left, middle and last pixel and at the top, middle and last row of the area and of each window master-and-stack gives one to three windows in it, rows 1, 16 and the window tall, two sets of row heights, 0, 1, 3, 6, 28 and 100 rows, and 0, 1, half the area's, the area's and more than the area's pixels wide; 6 rows of 16 px 96 wide at 40, 40 in 640 by 464 is 96 by 96 at 40, 56"
      run :=
        pure <|
          (sampleRects.all fun area =>
              (floatWindows area).all fun window =>
                (floatSpots window).all fun spot =>
                  floatHeights.all fun heights =>
                    [0, 1, 3, 6, 28, 100].all fun rows =>
                      (widths area).all fun width => contentHolds rows width heights spot area) &&
            Floating.besideSized (.content 6 96) { text := 16, status := 16, message := 16 }
                { x := 40, y := 40, height := 16 } area ==
              rect 40 56 96 96 &&
            ({ spot := { x := 40, y := 40, height := 16 }, width := 96 } : Floating.Drawn).placed 6
                { text := 16, status := 20, message := 16 } area ==
              rect 40 56 96 96 },
    { name :=
        "criterion 1: a float beside a position is inside the area, against the row and clear of it, at the position or shifted left just enough, the share wide, and the share tall below when it fits there and above when it fits there, for spots at the left, middle and last pixel and at the top, middle and last row of the area and of each window master-and-stack gives one to three windows in it, rows 1, 16 and the window tall, every share from 0 to 100 on each axis, at even, odd, small and zero sizes"
      run :=
        pure <|
          sampleRects.all fun area =>
            let windows :=
              area ::
                (List.range 3).flatMap fun count =>
                  (Layout.default.place (windowsUpTo (count + 1)) ⟨0⟩ area).toList.map (·.2)
            windows.all fun window =>
              let xs := [window.x, window.x + window.width / 2, window.x + window.width - 1]
              [1, 16, window.height].all fun height =>
                let ys :=
                  [window.y, window.y + window.height / 2, window.y + window.height - height]
                xs.all fun x =>
                  ys.all fun y => shares.all fun share => besideHolds share { x, y, height } area },
    { name :=
        "a float beside a position: below the row at the position, flipped above a row near the area's bottom, shifted left near its right, and on the larger side clamped when neither side holds it"
      run :=
        pure <|
          let quarter : Floating.Share := { width := 50, height := 25 }
          let tall : Floating.Share := { width := 50, height := 100 }
          Floating.beside quarter { x := 40, y := 40, height := 16 } area == rect 40 56 320 116 &&
            Floating.beside quarter { x := 40, y := 424, height := 16 } area ==
              rect 40 308 320 116 &&
            Floating.beside quarter { x := 568, y := 40, height := 16 } area ==
              rect 320 56 320 116 &&
            Floating.beside tall { x := 40, y := 100, height := 16 } area == rect 40 116 320 348 &&
            Floating.beside tall { x := 40, y := 400, height := 16 } area == rect 40 0 320 400 },
    { name :=
        "completion-at-cursor phase 5, criterion 2: a float placed beside another float lies inside the area, for every sample area, anchor floats at its corners, in its middle, across its width, the whole area, an empty one and one past its right and bottom edges, two sets of row heights, and sizes of every share from 0 to 100 on each axis and of 0, 1, 3, 28 and 100 rows each 0, 1, half the area's, the area's and more than the area's pixels wide"
      run :=
        pure <|
          sampleRects.all fun area =>
            (floatAnchors area).all fun anchor =>
              floatHeights.all fun heights =>
                (besideFloatSizes percents area).all fun size =>
                  inside area (Floating.besideFloat size heights anchor area) },
    { name :=
        "completion-at-cursor phase 5, criterion 3: a float placed beside another float inside the area shares no pixel with it whenever its size fits to the right, the left, below or above, over the same areas, anchors, row heights and sizes"
      run :=
        pure <|
          sampleRects.all fun area =>
            ((floatAnchors area).filter (inside area)).all fun anchor =>
              floatHeights.all fun heights =>
                (besideFloatSizes percents area).all fun size =>
                  let (width, height) := size.extent heights area
                  let fits :=
                    width ≤ area.x + area.width - (anchor.x + anchor.width) ||
                      width ≤ anchor.x - area.x ||
                      height ≤ area.y + area.height - (anchor.y + anchor.height) ||
                      height ≤ anchor.y - area.y
                  !fits || disjoint (Floating.besideFloat size heights anchor area) anchor },
    { name :=
        "a float placed beside another float goes right of it when it fits there, else left, else below or above, whichever has more room, below on a tie, clamped to that room, over the same areas, anchors, row heights and sizes; and by examples: right of a float, left of one at the area's right, below one across the area, above one near its bottom, clamped below one that leaves little room, and shifted up to stay in the area"
      run :=
        pure <|
          let heights : Display.Heights := { text := 10, status := 10, message := 10 }
          let size : Floating.Size := .content 5 100
          (sampleRects.all fun area =>
              ((floatAnchors area).filter (inside area)).all fun anchor =>
                floatHeights.all fun heights =>
                  (besideFloatSizes percents area).all fun size =>
                    besideFloatOrders size heights anchor area) &&
            Floating.besideFloat size heights (rect 40 40 96 48) area == rect 136 40 100 50 &&
            Floating.besideFloat size heights (rect 560 40 96 48) area == rect 460 40 100 50 &&
            Floating.besideFloat size heights (rect 0 40 640 48) area == rect 0 88 100 50 &&
            Floating.besideFloat size heights (rect 0 400 640 48) area == rect 0 350 100 50 &&
            Floating.besideFloat size heights (rect 0 0 640 440) area == rect 0 440 100 24 &&
            Floating.besideFloat size heights (rect 40 440 96 20) area == rect 136 414 100 50 },
    { name :=
        "criterion 1: a float docked at the bottom spans the area's full width with its last row on the area's last row, its rows and status row tall when that fits, for every sample area, 0, 1, 3 and 28 rows and two sets of row heights; 6 rows of 16 px in 640 by 464 is 640 by 112 at 0, 352"
      run :=
        pure <|
          let heightsList : List Display.Heights :=
            [{ text := 16, status := 16, message := 16 },
              { text := 17, status := 20, message := 16 }]
          (sampleRects.all fun area =>
              heightsList.all fun heights =>
                [0, 1, 3, 28].all fun rows =>
                  let docked := Floating.docked rows heights area
                  let wanted := rows * heights.text + heights.status
                  docked.x == area.x && docked.width == area.width &&
                    docked.y + docked.height == area.y + area.height &&
                    (wanted ≤ area.height → docked.height == wanted)) &&
            Floating.docked 6 { text := 16, status := 16, message := 16 } area ==
              rect 0 352 640 112 },
    { name :=
        "criterion 2: a bottom float asking for more rows than the area holds is clamped to the area: as tall as the smaller of the area and its rows and status row, and inside the area, for every sample area; 100 rows in 640 by 464 is the whole area"
      run :=
        pure <|
          let heights : Display.Heights := { text := 16, status := 16, message := 16 }
          (sampleRects.all fun area =>
              [0, 1, 3, 28, 100].all fun rows =>
                let docked := Floating.docked rows heights area
                docked.height == min area.height (rows * heights.text + heights.status) &&
                  inside area docked) &&
            Floating.docked 100 heights area == area },
    { name :=
        "a float anchored at the bottom is placed docked, whatever the laid windows, its share and its spot"
      run :=
        pure <|
          let heights : Display.Heights := { text := 16, status := 16, message := 16 }
          let float : Floating :=
            { view := ⟨3⟩, anchor := .bottom 6, share := { width := 10, height := 10 }
              spot := some { x := 4, y := 4, height := 16 } }
          [#[], #[(⟨0⟩, rect 0 0 320 464)], #[(⟨3⟩, rect 10 10 20 20)]].all fun laid =>
            float.placed area laid heights == Floating.docked 6 heights area },
    { name := "a float centred: 60 by 50 percent of 640 by 464 is 384 by 232 at 128, 116"
      run := pure <| Floating.centred {} area == rect 128 116 384 232 },
    { name := "a float's share resized steps by 5 percent on its axis and clamps to 5 and 100"
      run :=
        pure <|
          let share : Floating.Share := {}
          share.resized .columns true 1 == { width := 65, height := 50 } &&
            share.resized .rows false 2 == { width := 60, height := 40 } &&
            share.resized .columns true 30 == { width := 100, height := 50 } &&
            share.resized .rows false 30 == { width := 60, height := 5 } }]

end ModelTest
