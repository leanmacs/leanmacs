; Lean's indents, written for this repository (GPL-3.0-or-later). The rule
; that reads these captures is Lean's (lean/Editor/Indent.lean): `Indent.rule`
; for a row's level, and `Indent.openingCounts` for the level of a line opened
; at a position. They read only these five names:
;
; - `@indent.begin`: a node that indents the rows after its first, through
;   the row of its last byte. Nodes that begin on one row count once.
; - `@indent.branch`: a row whose first non-blank is where such a node
;   starts is one level out: a closing bracket, a `where` or an `else`.
; - `@indent.ignore`: the rows after the first of such a node keep the
;   indent they have: a multi-line string or block comment.
; - `@indent.open`: an opening bracket, or a token whose body is still to
;   come, that the tree did not close, which counts its row for every row
;   after it that an `@indent.incomplete` node holding it reaches: code being
;   typed.
; - `@indent.incomplete`: a node the parser could not complete. It bounds the
;   rows an `@indent.open` token it holds counts on, and a question of the
;   captures is asked again from its start, so the bare tokens it holds are
;   seen.
;
; The vendored grammar's own `indents.scm` (vendor/tree-sitter-lean/queries/)
; is not used: it captures only `@indent.begin`, and under this rule its
; `(match)` beside `(match_alt)` puts every alternative a level too deep, its
; `(let)` and `(have)` push levels onto rows the grammar folds into a `let`'s
; value, and it marks no closing bracket as a branch. Its node kinds are the
; list the captures below are drawn from.
;
; The grammar's layout is syntax: its scanner reads each row's width, so a
; row is re-indented within the parse the tree has, and rows whose widths
; change order may parse differently.
;
; Approximated:
;
; - Lean aligns a continued bracket's next row to a column (under its first
;   argument, or a `{ x := 1,` structure instance's next field under the
;   first). The rule counts levels, so such a row is one level in; it lands
;   on the column only when the bracket and its space are one level wide
;   (`{ ` at two spaces a level). An `indent.align` capture would be a change
;   of the rule.
; - A `match`'s `|` rows sit at the level of the begin nodes around them,
;   the `match` row's own when `match` starts its row: `match` is no begin
;   node, each alternative (`match_alt`) is.
; - A `where` row is one level out from the declaration it ends.
; - A body not typed yet is no MISSING node: the grammar gives it a
;   zero-width identifier and reports no error, which the last `@indent.open`
;   pattern reads.
; - A body token bare in an ERROR counts as open even when its body is
;   complete. Valid Lean the grammar cannot parse, such as a do block's
;   `if ... then` without `else`, recovers as one ERROR from the declaration
;   on, and its bare `:=`, `do` and `then` count on every later row it
;   holds: the statement after the `if`'s body is a level too deep, and a
;   later declaration two. Counting a body token only when nothing follows
;   it in its ERROR (`(ERROR ":=" @indent.open .)`) counts none of these
;   either, and puts a line opened in code being typed in a do block a level
;   short; the query cannot tell a complete body from one being typed.

[
  (def) (theorem) (example) (abbrev) (instance) (structure) (inductive) (axiom) (opaque)
  (where_aux_def) (fun) (by) (do_block) (match_alt) (if_then_else)
  (struct_lit) (anon_ctor) (list_lit) (array_lit) (paren)
] @indent.begin

[ ")" "]" "}" "⟩" ] @indent.branch
(where_decls "where" @indent.branch)
(if_then_else "else" @indent.branch)

[ (str_lit) (interpolated_str) (raw_string) (block_comment) (doc_comment) (module_doc_comment) ] @indent.ignore

; An opening bracket the tree did not close, or a token whose body is still
; to come, bare in an ERROR, or a bracket whose partner is MISSING. A row
; after it is one level in.
(ERROR [ "(" "[" "{" "⟨" ":=" "do" "by" "=>" "then" ] @indent.open)
(_ "(" @indent.open (MISSING ")"))
(_ "[" @indent.open (MISSING "]"))
(_ "{" @indent.open (MISSING "}"))
(_ "⟨" @indent.open (MISSING "⟩"))

; A body not typed yet: the grammar gives it a zero-width identifier, which
; bounds the token before it as an incomplete node would.
(_ [ ":=" "do" "by" "=>" ] @indent.open . (identifier) @indent.incomplete (#eq? @indent.incomplete ""))

; A node the parser could not complete. A question of the captures is asked
; again from its start, so the bare tokens it holds are seen, and an open
; token it holds counts only on the rows it reaches.
(ERROR) @indent.incomplete
(_ (MISSING)) @indent.incomplete
