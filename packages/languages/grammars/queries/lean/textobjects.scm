; Lean's text objects, written for this repository (GPL-3.0-or-later): the
; vendored grammar ships no `textobjects.scm`. The rule that reads these
; captures is the REPL's `Declaration.choose` (packages/repl/Repl/Source.lean),
; for `repl-send-declaration`, and it reads only this one name:
;
; - `@declaration.outer`: a top-level declaration (a `def`, `theorem`,
;   `abbrev`, `instance`, `structure`, `inductive`, `example`, `axiom` or
;   `opaque`), the outermost holding the cursor.
;
; Only the root's direct children are captured: `namespace`, `section` and
; `end` are flat siblings in this grammar, so a declaration inside a
; namespace is still one. A command (`#eval`, `#check`) is no declaration,
; and a doc comment is an extra, outside the node. evil's syntax-tree
; objects read none of this name (lean/Editor/Evil/TreeObjects.lean, in the
; package evil), so `a f` in a Lean buffer finds nothing still.

(module (declaration) @declaration.outer)
