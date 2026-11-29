import Editor.Event
import Editor.Key.Notation
import ModelTest.Check

/-!
# Model tests: `Editor/Event.lean`

The model tests of `Editor/Event.lean`: `eventPointerChecks`. The root module
`ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- A pointer event of the pointer checks: `action` at `(x, y)` with
`button` and `modifiers`. -/
def pointerAt (action : PointerAction) (x y : Float) (button : Option Button := some .primary)
    (modifiers : Modifiers := {}) : Pointer :=
  { action, x, y, button, modifiers }

/-- The checks of the pointer as a key (`Editor/Event.lean`, "The pointer as
a key"): which pointer events become a key, the whole pixel a position is
in, the key's notation, and how a pointer event is described. -/
def eventPointerChecks : List Check :=
  [{  name :=
        "a primary press is the key <PrimaryPress> with the pointer's modifiers, and a secondary press, a release, a drag and a wheel are no key"
      run :=
        let control : Modifiers := { control := true }
        pure
          ((pointerAt .press 3.0 4.0).key? == some Key.primaryPress &&
            (pointerAt .press 3.0 4.0 (modifiers := control)).key? ==
              some (Key.primaryPress control) &&
            (pointerAt .press 3.0 4.0 (some .secondary)).key? == none &&
            (pointerAt .release 3.0 4.0).key? == none &&
            (pointerAt .drag 3.0 4.0).key? == none &&
            (pointerAt (.wheel (.lines 0.0 1.0)) 3.0 4.0 none).key? == none &&
            (pointerAt .press 3.0 4.0 none).key? == none) },
    { name :=
        "a pointer's pixel is the floor of each coordinate; a negative or NaN coordinate is no pixel, and the frame's corner is pixel 0, 0"
      run :=
        pure
          ((pointerAt .press 27.9 16.5).pixels? == some (27, 16) &&
            (pointerAt .press 28.0 16.0).pixels? == some (28, 16) &&
            (pointerAt .press 0.0 0.0).pixels? == some (0, 0) &&
            (pointerAt .press (-0.5) 3.0).pixels? == none &&
            (pointerAt .press 3.0 (-0.5)).pixels? == none &&
            (pointerAt .press (0.0 / 0.0) 3.0).pixels? == none) },
    { name :=
        "the press's key is written <PrimaryPress>, a key string of that name parses back to it, and control held writes C-<PrimaryPress>"
      run :=
        pure
          (Key.notation Key.primaryPress == "<PrimaryPress>" &&
            (Key.parse "<PrimaryPress>").toOption == some [Key.primaryPress] &&
            Key.notation (Key.primaryPress { control := true }) == "C-<PrimaryPress>") },
    { name :=
        "a pointer event is described as its action, its button or -, x,y as Float writes them, and its modifiers"
      run :=
        pure
          ((pointerAt .press 28.0 16.0).describe == "press primary 28.000000,16.000000 -" &&
            (pointerAt .release 1.0 2.0 (some .secondary) { control := true }).describe ==
              "release secondary 1.000000,2.000000 control" &&
            (pointerAt .drag 1.0 2.0 (some (.other 7))).describe == "drag 7 1.000000,2.000000 -" &&
            (pointerAt (.wheel (.lines 0.0 1.0)) 1.0 2.0 none).describe ==
              "wheel lines 0.000000,1.000000 - 1.000000,2.000000 -" &&
            (pointerAt (.wheel (.pixels 0.0 (-2.5))) 1.0 2.0 none).describe ==
              "wheel pixels 0.000000,-2.500000 - 1.000000,2.000000 -") },
    { name :=
        "a line delta is its notches times the rows per notch, rounded and at least one row, down for a negative y, and keeps no remainder; a horizontal one, or a NaN or infinite y, is no row"
      run :=
        pure
          (WheelDelta.rows (.lines 0.0 (-1.0)) 3 16 0.0 == (3, 0.0) &&
            WheelDelta.rows (.lines 0.0 1.0) 3 16 0.0 == (-3, 0.0) &&
            WheelDelta.rows (.lines 0.0 (-0.2)) 3 16 0.0 == (1, 0.0) &&
            WheelDelta.rows (.lines 0.0 (-1.0)) 3 16 7.0 == (3, 0.0) &&
            WheelDelta.rows (.lines 5.0 0.0) 3 16 0.0 == (0, 0.0) &&
            WheelDelta.rows (.lines 0.0 (0.0 / 0.0)) 3 16 7.0 == (0, 0.0) &&
            WheelDelta.rows (.lines 0.0 (1.0 / 0.0)) 3 16 7.0 == (0, 0.0) &&
            WheelDelta.rows (.lines 0.0 (-1.0 / 0.0)) 3 16 7.0 == (0, 0.0)) },
    { name :=
        "a pixel delta adds -y to the remainder and scrolls its whole rows of the line height, keeping the part row; a reversal cancels, a line height of 0 is 1, and a NaN or infinite y turns no row and keeps the remainder"
      run :=
        pure
          (WheelDelta.rows (.pixels 0.0 (-10.0)) 3 16 0.0 == (0, 10.0) &&
            WheelDelta.rows (.pixels 0.0 (-7.0)) 3 16 10.0 == (1, 1.0) &&
            WheelDelta.rows (.pixels 0.0 5.0) 3 16 10.0 == (0, 5.0) &&
            WheelDelta.rows (.pixels 0.0 (-40.0)) 3 16 0.0 == (2, 8.0) &&
            WheelDelta.rows (.pixels 0.0 20.0) 3 16 0.0 == (-1, -4.0) &&
            WheelDelta.rows (.pixels 0.0 (-2.0)) 3 0 0.0 == (2, 0.0) &&
            WheelDelta.rows (.pixels 20.0 0.0) 3 16 0.0 == (0, 0.0) &&
            WheelDelta.rows (.pixels 0.0 (0.0 / 0.0)) 3 16 7.0 == (0, 7.0) &&
            WheelDelta.rows (.pixels 0.0 (1.0 / 0.0)) 3 16 7.0 == (0, 7.0) &&
            WheelDelta.rows (.pixels 0.0 (-1.0 / 0.0)) 3 16 7.0 == (0, 7.0)) },
    { name :=
        "the wheel's keys are written <WheelDown> and <WheelUp>, parse back to them, and with control held are C-<WheelDown>"
      run :=
        pure
          (Key.notation Key.wheelDown == "<WheelDown>" && Key.notation Key.wheelUp == "<WheelUp>" &&
            (Key.parse "<WheelDown>").toOption == some [Key.wheelDown] &&
            (Key.parse "<WheelUp>").toOption == some [Key.wheelUp] &&
            Key.notation (Key.wheelDown { control := true }) == "C-<WheelDown>") }]

end ModelTest
