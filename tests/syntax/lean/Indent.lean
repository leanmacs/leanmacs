/-! The indent fixture of the Lean grammar, its module doc comment
  over two rows. -/
-- Indented as the indent rule must give it, two spaces a level. It avoids
-- the forms the vendored grammar parses wrongly (`for ... do`, reassignment
-- in `do`, a nested `have ... := by`, a `let` body on its next row, an
-- application or a `·` bullet continued over rows, a do block's `if ...
-- then` without `else`), so its levels are the rule's, not a misparse's.
namespace Indent

/-- A point in the plane. -/
structure Point where
  x : Nat
  y : Nat
  deriving Repr

inductive Shape where
  | circle (r : Nat)
  | square (side : Nat)

def area : Shape → Nat
  | .circle r => 3 * r * r
  | .square s =>
    s * s

def describe (n : Nat) : String :=
  match n with
  | 0 => "zero"
  | _ =>
    "many"

def classify (n : Nat) : String :=
  if n > 10 then
    "big"
  else
    "small"

def origin : Point := {
  x := 0
  y := 0
}

def corner : Point :=
  { x := 1,
    y := 1 }

def items : List Nat := [
  1,
  2
]

def pair : Nat × Nat :=
  ⟨1,
    2⟩

def wrapped : Nat :=
  (1 +
    2)

def grouped : Nat :=
  (
    1 + 2
  )

def packed : Nat × Nat :=
  ⟨
    1,
    2
  ⟩

def numbers : Array Nat :=
  #[
    1,
    2
  ]

abbrev Size : Type :=
  Nat

example : Size :=
  0

axiom always :
  True

opaque secret :
  Nat

/-- A doc comment
    over two rows. -/
def documented : Nat :=
  0

def raw : String :=
  r"a raw string
 over two rows"

def twice (f : Nat → Nat) : Nat → Nat :=
  fun x =>
    f (f x)

def run (n : Nat) : IO Unit := do
  if n > 2 then
    IO.println "more"
  else
    IO.println "less"
  match n with
  | 0 => pure ()
  | _ =>
    IO.println s!"a {n}
  string over two rows"
  IO.println "not indented
by the rule"

theorem le (n : Nat) : n ≤ n + 1 := by
  induction n with
  | zero => simp
  | succ k ih =>
    omega

instance : Inhabited Point where
  default := origin

def main : IO Unit := do
  run 3
where
  helper : Nat :=
    0

/- A block
       comment -/
end Indent
