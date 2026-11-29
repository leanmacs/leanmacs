import Editor.InputMethod.Composing
import Editor.InputScheme
import Editor.Value
import InputMethodsApi

/-!
# The Quail engine

The pure engine of the input methods `input-methods` runs, after Emacs's
Quail (`docs/design/keymaps-and-modes.md`, "Input methods"): given a
method's table, what it is composing and a key, what to answer the loop
with (`feed`, an `Editor.InputMethod.Outcome`). It has no `EditorM`: the
commands (`InputMethods.lean`) read the table and the state, make one call
here, and hand the answer on.

## The rules

A method composes a run of keys, its pending keys (`State.pending`, the text
they print), and shows it as the preedit.

- **A key that extends the pending keys** to the start of an entry is added
  to them. Nothing is committed eagerly: a complete match stays pending
  until a key extends nothing, or `<Space>` or `<Tab>` commits it.
- **A key that extends nothing**: the longest complete match among the
  prefixes of the pending keys is committed (its first translation on the
  page shown, for the whole of them), and the rest of the pending keys are
  fed again from nothing, so `\an` then `x`, with `\a` and `\and`, commits
  `αn`. If no prefix matches, the pending keys are committed as the text
  they print. The new key is then fed after what is left: if it extends
  that to the start of an entry it is pending with it; otherwise what is
  left is settled in turn, and the key is handled afresh, the pending key
  if it starts an entry and handed on to the scheme otherwise. So with `a`,
  `b` and `abyz`, `aby` then `x` commits `ABy` and hands `x` on.
- **`<Space>` and `<Tab>`** end a complete match by committing it, and are
  not typed. With no complete match they commit the pending keys as typed
  and are handed on, so the space is typed. `<Space>` is the key whose
  logical key is the character `" "`, what a window reports for Space;
  `<Tab>` is the named key `Tab`.
- **Candidates.** A complete match with several translations, or with one
  that is also the start of a longer entry, shows guidance in the echo
  area (`Guidance.text`): `<pending> [<page>/<pages>] 1.<t> 2.<t> …`, at most
  `pageSize` a page. `C-n` and `C-p` move a page, and wrap. A digit picks
  from the page shown, but only where it extends nothing, so every entry
  stays typable (`\_1`). Both read the candidates shown: with no guidance
  shown, `C-n`, `C-p` and a digit extend nothing, so `\to` then `1`
  commits `→` and hands `1` on.
- **`<Escape>`** drops the pending keys and is handed on, so the scheme
  leaves insert state. **`<Backspace>`** drops the last pending key; when
  none are left the composition ends, and nothing is deleted.
- **Any other key** extends nothing: what is pending is committed as above,
  and the key is handed on.

## The state

`State` is the pending keys and the page shown. The loop keeps it as a
plain tree it never reads (`Editor.InputMethod.Composing.state`):
`State.encode` and `State.decode?`.

Pinned by `InputMethodsTest.quailChecks`.
-/

namespace InputMethods.Quail

open Editor

/-- How many candidates a page of guidance shows. -/
def pageSize : Nat :=
  9

/-- A method's table, as the engine looks keys up in it. -/
structure Table where
  /-- The entries, as the method resolved them. -/
  entries : Array InputMethodsApi.Entry

/-- The table of `method`. -/
def Table.of (method : InputMethodsApi.Method) : Table :=
  { entries := method.entries }

/-- The translations of the entry whose keys are `keys`, if one has any. -/
def Table.complete? (table : Table) (keys : String) : Option (Array String) :=
  (table.entries.find? fun entry => entry.keys == keys && !entry.translations.isEmpty).map
    (·.translations)

/-- Whether an entry longer than `keys` starts with them. -/
def Table.extends? (table : Table) (keys : String) : Bool :=
  table.entries.any fun entry => entry.keys.length > keys.length && entry.keys.startsWith keys

/-- Whether `keys` are the start of an entry, or one: what may be pending. -/
def Table.starts? (table : Table) (keys : String) : Bool :=
  (table.complete? keys).isSome || table.extends? keys

/-- The longest prefix of `keys` that is a complete match, as its length
in characters and its translations; none when no prefix is. -/
def Table.longestPrefix? (table : Table) (keys : String) : Option (Nat × Array String) :=
  (List.range keys.length).reverse.findSome? fun index =>
    (table.complete? (String.ofList (keys.toList.take (index + 1)))).map (index + 1, ·)

/-- What a method composes: its pending keys, as the text they print, and
the page of candidates shown, counted from 0. Nothing is pending when the
method composes nothing. -/
structure State where
  /-- The pending keys, as the text they print. -/
  pending : String := ""
  /-- The page of candidates shown, counted from 0. -/
  page : Nat := 0
  deriving BEq, Repr

/-- A state as a plain tree: a record of its two fields. -/
def State.encode (state : State) : Value :=
  .record [("pending", .str state.pending), ("page", .nat state.page)]

/-- The state a plain tree stands for (`State.encode`), if it is one. -/
def State.decode? : Value → Option State
  | .record [("pending", .str pending), ("page", .nat page)] => some { pending, page }
  | _ => none

/-- The candidates a composition shows: its pending keys, the page shown,
counted from 0, how many pages there are, and the page's translations. -/
structure Guidance where
  /-- The pending keys. -/
  pending : String
  /-- The page shown, counted from 0. -/
  page : Nat
  /-- How many pages there are. -/
  pages : Nat
  /-- The translations of the page shown, in order. -/
  shown : Array String
  deriving BEq, Repr

/-- What the echo area says of `guidance`: `<pending> [<page>/<pages>]`, the
page counted from 1, then each translation of the page numbered from 1,
`\v [1/1] 1.a 2.b 3.c`. -/
def Guidance.text (guidance : Guidance) : String :=
  let numbered :=
    guidance.shown.toList.zipIdx.map fun (translation, index) => s!"{index + 1}.{translation}"
  " ".intercalate (s!"{guidance.pending} [{guidance.page + 1}/{guidance.pages}]" :: numbered)

/-- How many pages `count` candidates take. -/
def pagesOf (count : Nat) : Nat :=
  (count + pageSize - 1) / pageSize

/-- The translations on the page `page` of `translations`, wrapped to the
pages there are. -/
def pageOf (translations : Array String) (page : Nat) : Array String :=
  let page := page % max 1 (pagesOf translations.size)
  translations.extract (page * pageSize) ((page + 1) * pageSize)

/-- The guidance `state` shows over `table`, if it shows any: where its
pending keys are a complete match with several translations, or with one
that is also the start of a longer entry. -/
def guidance? (table : Table) (state : State) : Option Guidance := do
  let translations ← table.complete? state.pending
  if translations.size > 1 || table.extends? state.pending then
    let pages := pagesOf translations.size
    some {
          pending := state.pending, page := state.page % pages, pages
          shown := pageOf translations state.page }
  else
    none

/-- What the method answers when it composes `state` and commits `commit`:
its preedit is the pending keys, with the guidance they show; composing
nothing when nothing is pending. -/
def composing (table : Table) (state : State) (commit : String := "") : InputMethod.Outcome :=
  if state.pending.isEmpty then { state := none, commit }
  else
    { state := some state.encode, preedit := state.pending, commit
      guidance := ((guidance? table state).map (·.text)).getD "" }

/-- What `keys` come to once a key extends nothing ("The rules", in the
module docs): the text committed, and what is left pending once the rest is
fed again from nothing. The longest complete match among the prefixes of
`keys` is committed, as its first translation on the page `page` when it
is the whole of them; with none, `keys` are committed as typed. -/
def settle (table : Table) (keys : String) (page : Nat := 0) : String × String :=
  go (keys.length + 1) keys page
where
  /-- `settle` with `fuel` steps left, each on fewer keys than the last. -/
  go : Nat → String → Nat → String × String
    | 0, keys, _ => (keys, "")
    | fuel + 1, keys, page =>
      match table.longestPrefix? keys with
      | none => (keys, "")
      | some (length, translations) =>
        let shown := if length == keys.length then pageOf translations page else translations
        let rest := String.ofList (keys.toList.drop length)
        rest.toList.foldl (fun (committed, pending) char => typed fuel committed pending char)
          ((shown[0]?).getD "", "")
  /-- `char`, fed from what is pending, `pending`, after `committed`: added
  to what is pending when that starts an entry, typed when nothing is
  pending, and otherwise fed again once what is pending is settled. -/
  typed : Nat → String → String → Char → String × String
    | 0, committed, pending, char => (committed ++ pending.push char, "")
    | fuel + 1, committed, pending, char =>
      if table.starts? (pending.push char) then (committed, pending.push char)
      else
        if pending.isEmpty then (committed.push char, "")
        else
          let (settled, rest) := go fuel pending 0
          typed fuel (committed ++ settled) rest char

/-- What `keys` all come to once nothing more is pending: everything
settled, and settled again, until nothing is left. -/
def flush (table : Table) (keys : String) : String :=
  go (keys.length + 1) keys
where
  /-- `flush` with `fuel` rounds left. -/
  go : Nat → String → String
    | 0, keys => keys
    | fuel + 1, keys =>
      if keys.isEmpty then ""
      else
        let (committed, rest) := settle table keys
        committed ++ go fuel rest

/-- Whether `key` is `<Space>`: the character `" "` with no modifier but
Shift. -/
def isSpace (key : Key) : Bool :=
  key.printed? == some " "

/-- Whether `key` is `<Tab>`, with no modifier. -/
def isTab (key : Key) : Bool :=
  key.logical == .named .tab && key.modifiers == {}

/-- Whether `key` is the named key `name`, with no modifier. -/
def isNamed (key : Key) (name : NamedKey) : Bool :=
  key.logical == .named name && key.modifiers == {}

/-- Whether `key` is `C-<char>`: the character with Control alone. -/
def isControl (key : Key) (char : String) : Bool :=
  key.logical == .character char && key.modifiers.control && !key.modifiers.alt &&
    !key.modifiers.superKey

/-- What is left pending, `rest`, after `committed`, once it is settled
until the text `text` added to it starts an entry or nothing is left: the
text committed, and what is left pending. -/
def settledFor (table : Table) (committed rest text : String) : String × String :=
  go (rest.length + 1) committed rest
where
  /-- `settledFor` with `fuel` rounds left, each on fewer keys than the
  last. -/
  go : Nat → String → String → String × String
    | 0, committed, rest => (committed ++ rest, "")
    | fuel + 1, committed, rest =>
      if rest.isEmpty || table.starts? (rest ++ text) then (committed, rest)
      else
        let (settled, left) := settle table rest
        go fuel (committed ++ settled) left

/-- What the method answers `key` with once what is pending, `pending`,
extends nothing with it ("The rules", in the module docs): `pending`
settled, the page `page` shown, what is left of it fed again from nothing,
and the key handled afresh: pending when it starts an entry with what is
left, or alone once that is settled, and handed on otherwise. -/
def afresh (table : Table) (pending : String) (page : Nat) (key : Key) : InputMethod.Outcome :=
  match key.printed? with
  | some text =>
    let (committed, rest) := settle table pending page
    let (committed, rest) := settledFor table committed rest text
    if table.starts? (rest ++ text) then composing table { pending := rest ++ text } committed
    else { state := none, commit := committed, handOn := true }
  | none =>
    let (committed, rest) := settle table pending page
    { state := none, commit := committed ++ flush table rest, handOn := true }

/-- What a method of the table `table` answers `key` with, composing
`state` ("The rules", in the module docs). -/
def feed (table : Table) (state : State) (key : Key) : InputMethod.Outcome :=
  let pending := state.pending
  if pending.isEmpty then
    match key.printed? with
    | some text =>
      if table.starts? text then composing table { pending := text }
      else { state := none, handOn := true }
    | none => { state := none, handOn := true }
  else
    let candidates := table.complete? pending
    if isNamed key .escape then { state := none, handOn := true }
    else
      if isNamed key .backspace then
        composing table { pending := String.ofList pending.toList.dropLast }
      else
        if isSpace key || isTab key then
          match candidates.bind fun translations => (pageOf translations state.page)[0]? with
          | some translation => { state := none, commit := translation }
          | none => { state := none, commit := pending, handOn := true }
        else
          -- Paging and picks read the candidates shown: with no guidance
          -- shown, `C-n`, `C-p` and a digit extend nothing.
          let guidance := guidance? table state
          match guidance, isControl key "n" || isControl key "p" with
          | some guidance, true =>
            let page :=
              if isControl key "n" then (guidance.page + 1) % guidance.pages
              else (guidance.page + guidance.pages - 1) % guidance.pages
            composing table { state with page }
          | _, _ =>
            match key.printed? with
            | some text =>
              if table.starts? (pending ++ text) then composing table { pending := pending ++ text }
              else
                let picked :=
                  guidance.bind fun guidance =>
                    text.toNat?.bind fun digit =>
                      if digit == 0 then none else guidance.shown[digit - 1]?
                match picked with
                | some translation => { state := none, commit := translation }
                | none => afresh table pending state.page key
            | none => afresh table pending state.page key

end InputMethods.Quail
