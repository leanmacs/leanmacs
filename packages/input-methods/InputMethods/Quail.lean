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
- **A translation that leaves the cursor inside it** (one whose text held
  `$CURSOR`, `InputMethodsApi.Translation`) commits its text, and the
  answer's `cursorBack` is its `back` when it is the last thing committed
  (`Committed`); text typed after it in the same commit leaves the cursor
  at the commit's end, back 0. The guidance shows its text.

## The table

`Table` is the method as it resolved (`InputMethodsApi.Method.Resolved`),
and asks it: the merge of its values, a complete match being the first
layer's entry of the keys and keys extending when any layer has a longer
entry, is the interface package's (`Resolved.complete?`,
`Resolved.extends?`), written once there. The engine adds only that an
entry with no translations is no complete match. Each lookup walks one node
per key character in each layer.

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

/-- A method's table, as the engine looks keys up in it: the method as it
resolved (`InputMethodsApi.Method.Resolved`), whose lookups are the merge
of its values ("The table", in the module docs). -/
structure Table where
  /-- The method, as it resolved. -/
  resolved : InputMethodsApi.Method.Resolved

/-- The table of `method`, as it resolved. -/
def Table.of (method : InputMethodsApi.Method.Resolved) : Table :=
  { resolved := method }

/-- The table of `entries` alone, one layer, of a method with no name. -/
def Table.ofEntries (entries : Array InputMethodsApi.Entry) : Table :=
  { resolved := { name := "", short := "", layers := #[InputMethodsApi.Table.ofEntries entries] } }

/-- The translations of the complete match `keys`, the resolved method's
entry of them (`InputMethodsApi.Method.Resolved.complete?`), if it has
any. -/
def Table.complete? (table : Table) (keys : String) : Option (Array InputMethodsApi.Translation) :=
  (table.resolved.complete? keys).filter (!·.isEmpty)

/-- Whether an entry longer than `keys` starts with them, in the resolved
method (`InputMethodsApi.Method.Resolved.extends?`). -/
def Table.extends? (table : Table) (keys : String) : Bool :=
  table.resolved.extends? keys

/-- Whether `keys` are the start of an entry, or one: what may be pending. -/
def Table.starts? (table : Table) (keys : String) : Bool :=
  (table.complete? keys).isSome || table.extends? keys

/-- The longest prefix of `keys` that is a complete match, as its length
in characters and its translations; none when no prefix is. -/
def Table.longestPrefix? (table : Table) (keys : String) :
    Option (Nat × Array InputMethodsApi.Translation) :=
  (List.range keys.length).reverse.findSome? fun index =>
    (table.complete? (String.ofList (keys.toList.take (index + 1)))).map (index + 1, ·)

/-- What a method has committed so far in one answer: the text, and the
characters at its end the cursor is left before, the `back` of its last
translation when nothing was typed after it ("The rules", in the module
docs). -/
structure Committed where
  /-- The text committed. -/
  text : String := ""
  /-- The characters at the end of `text` the cursor is left before. -/
  back : Nat := 0
  deriving BEq, Repr

/-- `committed` with the text `typed` typed after it: the cursor is left
after it, unless nothing was typed. -/
def Committed.typed (committed : Committed) (typed : String) : Committed :=
  if typed.isEmpty then committed else { text := committed.text ++ typed }

/-- `committed` with `translation` committed after it, the cursor left as
the translation leaves it. -/
def Committed.translated (committed : Committed) (translation : InputMethodsApi.Translation) :
    Committed :=
  if translation.text.isEmpty then committed
  else { text := committed.text ++ translation.text, back := translation.back }

/-- `committed` with `next` committed after it, the cursor left as `next`
leaves it, unless it is empty. -/
def Committed.append (committed next : Committed) : Committed :=
  if next.text.isEmpty then committed
  else { text := committed.text ++ next.text, back := next.back }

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
def pageOf {α : Type} (translations : Array α) (page : Nat) : Array α :=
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
          shown := (pageOf translations state.page).map (·.text) }
  else
    none

/-- What the method answers when it composes `state` and commits `commit`,
leaving the cursor as it says: its preedit is the pending keys, with the
guidance they show; composing nothing when nothing is pending. -/
def composing (table : Table) (state : State) (commit : Committed := {}) : InputMethod.Outcome :=
  if state.pending.isEmpty then { state := none, commit := commit.text, cursorBack := commit.back }
  else
    { state := some state.encode, preedit := state.pending, commit := commit.text
      cursorBack := commit.back
      guidance := ((guidance? table state).map (·.text)).getD "" }

/-- What the method answers when it commits `commit`, leaving the cursor as
it says, composes nothing after, and hands the key on when `handOn` says. -/
def committing (commit : Committed) (handOn : Bool := false) : InputMethod.Outcome :=
  { state := none, commit := commit.text, cursorBack := commit.back, handOn }

/-- What `keys` come to once a key extends nothing ("The rules", in the
module docs): the text committed, and what is left pending once the rest is
fed again from nothing. The longest complete match among the prefixes of
`keys` is committed, as its first translation on the page `page` when it
is the whole of them; with none, `keys` are committed as typed. -/
def settle (table : Table) (keys : String) (page : Nat := 0) : Committed × String :=
  go (keys.length + 1) keys page
where
  /-- `settle` with `fuel` steps left, each on fewer keys than the last. -/
  go : Nat → String → Nat → Committed × String
    | 0, keys, _ => ({ text := keys }, "")
    | fuel + 1, keys, page =>
      match table.longestPrefix? keys with
      | none => ({ text := keys }, "")
      | some (length, translations) =>
        let shown := if length == keys.length then pageOf translations page else translations
        let rest := String.ofList (keys.toList.drop length)
        let first : Committed :=
          (shown[0]?).elim {} fun translation => ({} : Committed).translated translation
        rest.toList.foldl (fun (committed, pending) char => typed fuel committed pending char)
          (first, "")
  /-- `char`, fed from what is pending, `pending`, after `committed`: added
  to what is pending when that starts an entry, typed when nothing is
  pending, and otherwise fed again once what is pending is settled. -/
  typed : Nat → Committed → String → Char → Committed × String
    | 0, committed, pending, char => (committed.typed (pending.push char), "")
    | fuel + 1, committed, pending, char =>
      if table.starts? (pending.push char) then (committed, pending.push char)
      else
        if pending.isEmpty then (committed.typed (String.singleton char), "")
        else
          let (settled, rest) := go fuel pending 0
          typed fuel (committed.append settled) rest char

/-- What `keys` all come to once nothing more is pending: everything
settled, and settled again, until nothing is left. -/
def flush (table : Table) (keys : String) : Committed :=
  go (keys.length + 1) keys
where
  /-- `flush` with `fuel` rounds left. -/
  go : Nat → String → Committed
    | 0, keys => { text := keys }
    | fuel + 1, keys =>
      if keys.isEmpty then {}
      else
        let (committed, rest) := settle table keys
        committed.append (go fuel rest)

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
def settledFor (table : Table) (committed : Committed) (rest text : String) : Committed × String :=
  go (rest.length + 1) committed rest
where
  /-- `settledFor` with `fuel` rounds left, each on fewer keys than the
  last. -/
  go : Nat → Committed → String → Committed × String
    | 0, committed, rest => (committed.typed rest, "")
    | fuel + 1, committed, rest =>
      if rest.isEmpty || table.starts? (rest ++ text) then (committed, rest)
      else
        let (settled, left) := settle table rest
        go fuel (committed.append settled) left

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
    else committing committed (handOn := true)
  | none =>
    let (committed, rest) := settle table pending page
    committing (committed.append (flush table rest)) (handOn := true)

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
          | some translation => committing (({} : Committed).translated translation)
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
                      if digit == 0 then none
                      else
                        (candidates.map fun translations => pageOf translations guidance.page).bind
                          (·[digit - 1]?)
                match picked with
                | some translation => committing (({} : Committed).translated translation)
                | none => afresh table pending state.page key
            | none => afresh table pending state.page key

end InputMethods.Quail
