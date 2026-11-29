/-!
# The tests of `lsp`: a hover's answer

What the model tests of `Lsp/Hover.lean` and the stepped checks of the
hover (`LspTest/Linked/Lsp/Hover.lean`, through the stage's `hovering`)
both build on: `foldlHover`, an answer in the shape Lean's server gives, a
fenced signature, a `***` rule and the docstring. Its values are
placeholders in that shape, and no recording of a real server is kept.
-/

namespace LspTest

/-- The signature `foldlHover`'s fence holds. -/
def foldlSignature : String :=
  "Array.foldl.{u, v} {α : Type u} {β : Type v} (f : β → α → β) (init : β) (as : Array α) : β"

/-- A hover of `Array.foldl` in the shape Lean's server answers one: its
signature in a `lean` fence, a `***` rule, then its documentation. -/
def foldlHover : String :=
  s!"```lean\n{foldlSignature}\n```\n***\nFolds an operation over an array."

end LspTest
