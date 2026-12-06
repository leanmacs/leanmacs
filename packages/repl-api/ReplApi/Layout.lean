/-!
# The REPL buffer's fold keys

How a REPL buffer keys the folds of its items (docs/design/repl.md, "Rich
output"), the interface's rule so that a backend's own commands can read
the folds the REPL wrote (a backend's minor mode finding its items and
their code blocks under the cursor) without importing the REPL:

- **An item's key** (`itemKey`) is `<id>#<n>`, `n` the count of earlier
  items of the same id in the transcript: 0 within a session, 1 or more
  only for a later session's reuse of an id after a restart.
- **A fold's key** (`foldKey`) is its item's key, then `: `, then the key
  the item's content gave the fold: `<id>#<n>: <key>`, so two items' folds
  never share a key.
- **A fold's key read back** (`FoldKey.parse?`) is split at the first
  `#<digits>: ` it holds: the item's id, the occurrence and the inner key.
  An id must not hold `#<digits>: ` for it to read back; a key with no such
  scope reads as none.

Pinned by `ReplApiTest.layoutChecks`.
-/

namespace ReplApi.Layout

/-- The key of an item of `id` that `occurrence` earlier items of the
transcript share their id with: `<id>#<occurrence>`. -/
def itemKey (id : String) (occurrence : Nat) : String :=
  s!"{id}#{occurrence}"

/-- The key of the fold `key` of the item keyed `item`: `<item>: <key>`. -/
def foldKey (item key : String) : String :=
  s!"{item}: {key}"

/-- The occurrence and inner key `rest` holds when it is `<digits>: <key>`,
the part of a fold key after a `#`. -/
private def scoped? (rest : String) : Option (Nat × String) :=
  let digits := rest.toList.takeWhile Char.isDigit
  if digits.isEmpty then none
  else
    let after := (rest.drop digits.length).toString
    if after.startsWith ": " then
      (String.ofList digits).toNat?.map fun occurrence => (occurrence, (after.drop 2).toString)
    else none

/-- The item id, the occurrence and the inner key of the fold key `key`
(`foldKey` of `itemKey`), split at the first `#<digits>: ` it holds; none
for a key with no such scope (the module docs). -/
def FoldKey.parse? (key : String) : Option (String × Nat × String) :=
  let parts := key.splitOn "#"
  (List.range parts.length).findSome? fun index =>
    if index == 0 then none
    else
      let rest := "#".intercalate (parts.drop index)
      (scoped? rest).map fun (occurrence, inner) =>
        ("#".intercalate (parts.take index), occurrence, inner)

end ReplApi.Layout
