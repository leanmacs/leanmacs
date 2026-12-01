/-!
# A method's table, as a trie

What a registered input method's entries become once, when the value is
made (`InputMethodsApi.Method.table`): a trie of its keys, each node one
character further, so a lookup walks one node per key character however
many entries there are (`docs/design/keymaps-and-modes.md`, "Input
methods").

## Translations and the cursor

An entry's translations are text (`Entry.translations`), as upstream's
table and config write them. A text may hold the marker `cursorMarker`,
`$CURSOR`: committing it commits the text without the marker and leaves the
cursor where the marker was. The trie holds each text parsed once
(`Translation.ofText`), the marker removed and the cursor kept as `back`,
the characters after it, so nothing parses a marker on a key press. Of
several markers the first is the cursor and the rest are dropped; config
refuses such a text (`Editor.inputMethodAbbrev`). A method cannot commit
the literal text `$CURSOR`.

## The trie

`Table` is a flat array of nodes, the root first; each node has the
translations of the entry of the keys that lead to it, if there is one, and
its children by character. A node is made only on the way to an entry, so a
node with children is the start of a longer entry (`extends?`). A later
entry of the same keys replaces the earlier one (`insert`), so a table of
entries in registration order is their merge.

Pinned by `InputMethodsApiTest.inputMethodsApiTableChecks`.
-/

namespace InputMethodsApi

/-- An entry of a method's table: the key sequence, as the text its keys
print (`\to`), and its translations, the first the one committed by
default. A translation may hold the marker `cursorMarker`. -/
structure Entry where
  /-- The keys, as the text they print. -/
  keys : String
  /-- The translations, in the order they are offered. -/
  translations : Array String
  deriving BEq, Repr

/-- The marker a translation's text holds where the cursor is left once it
is committed. -/
def cursorMarker : String :=
  "$CURSOR"

/-- A translation as the trie holds it: its text without the marker, and
the characters at its end the cursor is left before once it is committed
(0 leaves it after the text). -/
structure Translation where
  /-- The text committed. -/
  text : String
  /-- The characters of `text` after the cursor. -/
  back : Nat := 0
  deriving BEq, Repr

/-- The translation a text holding at most one marker stands for ("Translations
and the cursor", in the module docs): the text without the marker, the
cursor where it was. Of several markers the first is the cursor and the rest
are dropped. -/
def Translation.ofText (text : String) : Translation :=
  match text.splitOn cursorMarker with
  | before :: after :: rest =>
    let after := String.join (after :: rest)
    { text := before ++ after, back := after.length }
  | _ => { text }

/-- A node of the trie: the translations of the entry of the keys that lead
to it, if there is one, and its children, each a character and the index of
its node. -/
structure Node where
  /-- The translations of the entry of these keys; none for no entry. -/
  entry : Option (Array Translation) := none
  /-- The children, by the next key character. -/
  children : Array (Char × Nat) := #[]
  deriving BEq, Repr

/-- A method's entries as a trie ("The trie", in the module docs): a flat
array of nodes, the root first. -/
structure Table where
  /-- The nodes; the root is the first. -/
  nodes : Array Node := #[{}]
  deriving BEq, Repr

namespace Table

/-- The table of no entry. -/
def empty : Table :=
  {}

/-- The index of the node `keys` lead to from the root, if they lead to
one. -/
def node? (table : Table) (keys : String) : Option Nat :=
  keys.foldl
    (fun at? char =>
      at?.bind fun index =>
        (table.nodes[index]?).bind fun node => (node.children.find? (·.1 == char)).map (·.2))
    (some 0)

/-- `table` with the entry of `keys` giving `translations`, replacing the
entry those keys had. -/
def insert (table : Table) (keys : String) (translations : Array Translation) : Table :=
  let (nodes, index) :=
    keys.foldl
      (fun (nodes, index) char =>
        let node := nodes[index]?.getD {}
        match node.children.find? (·.1 == char) with
        | some (_, child) => (nodes, child)
        | none =>
          let child := nodes.size
          let nodes := nodes.set! index { node with children := node.children.push (char, child) }
          (nodes.push {}, child))
      (table.nodes, 0)
  { nodes := nodes.modify index fun node => { node with entry := some translations } }

/-- The table of `entries`, in order, each translation's marker read once
(`Translation.ofText`): a later entry of the same keys replaces an earlier
one. -/
def ofEntries (entries : Array Entry) : Table :=
  entries.foldl
    (fun table entry => table.insert entry.keys (entry.translations.map Translation.ofText)) empty

/-- The translations of the entry of exactly `keys`, if there is one; an
entry may have none. -/
def complete? (table : Table) (keys : String) : Option (Array Translation) :=
  (table.node? keys).bind fun index => (table.nodes[index]?).bind (·.entry)

/-- Whether an entry longer than `keys` starts with them. -/
def extends? (table : Table) (keys : String) : Bool :=
  (table.node? keys).any fun index => (table.nodes[index]?).any (!·.children.isEmpty)

/-- How many keys have an entry. -/
def size (table : Table) : Nat :=
  (table.nodes.filter (·.entry.isSome)).size

end Table

end InputMethodsApi
