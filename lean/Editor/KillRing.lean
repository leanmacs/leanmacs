/-!
# Registers and the kill ring

A register is a text a command set aside, to put back later, and the kill
ring is the history of the texts killed, newest first. Both are plain data
here; the editor state keeps them (`EditorState.Remembered`,
`Editor/State.lean`, "Registers" and "The kill ring"), and the module docs
there say how they are kept and rolled back.

The data lives in this small module, not in `Editor/State.lean`, because
the registry's questions (`Editor/Command/Registry.lean`) answer the ring's
cap with `KillRing.defaultMax` when config sets none, and that module sits
below the state.

## The kill ring

- **Each entry is a `Register` and the label its pusher gave it**
  (`KillRing.Entry`): a text and whether it is whole lines, so a put reads
  an entry the way it reads a register, and a string that says what made
  it, which the core never reads, compares or branches on, as it keeps
  register names without knowing what they mean. Which labels exist and
  what they mean belong to the package that pushes (evil's are
  `Evil.Made`, `packages/evil/Evil/Registers.lean`).
- **The entries are newest first**, and `entry?` reads the one a given
  number of steps back, 0 the newest.
- **The cap comes from the caller** (`push`'s `max`; the editor's from
  config's `killRingMax`, `KillRing.defaultMax` with none): a push past it
  drops the oldest entries.
- **An extension changes the newest entry and not the length** (`extend`):
  it adds text at the entry's start or its end, and keeps whether it is
  line-wise and its label. On an empty ring it starts the ring with one
  entry, with the empty label, as Emacs's `kill-append` does through
  `kill-new`.
- **Yanking reads where the yank pointer is** (`yanked?`, Emacs's
  `kill-ring-yank-pointer`): a push and an extension set it back to the
  newest entry, and only `rotate` moves it, wrapping around the ring either
  way, as `M-y` does.
- **It decides no policy.** Which commands push, when they extend instead,
  and what yank-pop needs are decided by whoever calls these operations.
-/

namespace Editor

/-- A register: a text a command set aside ("Registers", in the module
docs of `Editor/State.lean`). -/
structure Register where
  /-- The text. -/
  text : String
  /-- Whether the text is whole lines, to be put back as lines. -/
  linewise : Bool := false
  deriving DecidableEq, Repr

/-- The name of the unnamed register, `"`: the one every command that sets
a text for a put sets, and that a put with no register named reads
("Registers", in the module docs of `Editor/State.lean`). -/
def Register.unnamedName : String :=
  "\""

/-- An entry of the kill ring: a register and the label its pusher gave it
("The kill ring", in the module docs). -/
structure KillRing.Entry extends Register where
  /-- What made the entry, as its pusher names it: plain data the core never
  reads. The empty label is no pusher's. -/
  made : String := ""
  deriving DecidableEq, Repr

/-- The kill ring: the texts killed, newest first, and where yanking reads
("The kill ring", in the module docs). -/
structure KillRing where
  /-- The entries, newest first. Never more than the cap the last push was
  handed. -/
  entries : Array KillRing.Entry := #[]
  /-- The index in `entries` that yanking reads (Emacs's
  `kill-ring-yank-pointer`): 0 after every push or extension, and moved
  only by `rotate`. Below `entries.size` whenever `entries` is not empty. -/
  yank : Nat := 0
  deriving DecidableEq, Repr

namespace KillRing

/-- How many entries the ring keeps when config sets no cap: Emacs's
`kill-ring-max`. -/
def defaultMax : Nat :=
  120

/-- `ring` with `entry` first and yanking reading it, keeping the newest
`max` entries: those past the cap, the oldest, are dropped. -/
def push (max : Nat) (entry : Entry) (ring : KillRing) : KillRing :=
  { entries := (#[entry] ++ ring.entries).extract 0 max, yank := 0 }

/-- `ring` with `text` added to its newest entry, before that entry's text
when `atStart` and after it otherwise, and yanking reading it. The entry
keeps whether it is line-wise and its label, and the ring its length. An
empty ring is started with one entry of `text`, with the empty label. -/
def extend (text : String) (atStart : Bool) (ring : KillRing) : KillRing :=
  match ring.entries[0]? with
  | none => { entries := #[{ text }], yank := 0 }
  | some newest =>
    let joined := if atStart then text ++ newest.text else newest.text ++ text
    { entries := ring.entries.set! 0 { newest with text := joined }, yank := 0 }

/-- The entry `back` steps back from the newest, 0 the newest, if the ring
holds one there. -/
def entry? (back : Nat) (ring : KillRing) : Option Entry :=
  ring.entries[back]?

/-- The entry yanking reads, if the ring holds any. -/
def yanked? (ring : KillRing) : Option Entry :=
  ring.entries[ring.yank]?

/-- `ring` with yanking moved `steps` entries older (newer for a negative
`steps`), wrapping around the ring. An empty ring is left as it is. -/
def rotate (steps : Int) (ring : KillRing) : KillRing :=
  if ring.entries.isEmpty then ring
  else { ring with yank := Int.toNat ((ring.yank + steps).emod ring.entries.size) }

end KillRing

end Editor
