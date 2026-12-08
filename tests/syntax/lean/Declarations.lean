/-! The declarations fixture of the Lean grammar: the top-level declarations
the text objects query captures as `declaration.outer`, which the REPL's
`repl-send-declaration` sends. -/
-- A command between declarations, which is none.
#eval 1 + 1

def double (n : Nat) : Nat :=
  let twice := fun m => m + m
  twice n

def total (xs : List Nat) : Nat :=
  go xs 0
where
  go : List Nat → Nat → Nat
    | [], acc => acc
    | x :: rest, acc => go rest (acc + x)

theorem double_zero : double 0 = 0 := rfl

structure Point where
  x : Nat
  y : Nat

instance : Inhabited Point := ⟨⟨0, 0⟩⟩

namespace Inner

def inner : Nat := 3

end Inner

/-- A documented declaration. -/
def documented : Nat := 4

#check documented
