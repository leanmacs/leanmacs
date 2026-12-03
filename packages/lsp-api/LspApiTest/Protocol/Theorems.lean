import LspApiTest.Protocol

/-!
# What is proved of the protocol's model

The three rules of the Language Server Protocol the client keeps
(`LspApiTest/Protocol.lean`). `lake build` checks them: the test library
`LspApiTest` is a default target of the package. Each theorem's axioms are
pinned below it (`#print axioms`), so a proof that came to need another
axiom, `sorryAx` among them, fails the build.

- `respond_answers_exactly_one`: in every reachable state no request is
  outstanding twice; a response answers the one outstanding request it
  names and takes it out, and a withdrawn one's answer reaches no one; and a
  response to a request that is not outstanding is refused.
- `server_request_answered_exactly_once`: every request of the server's is
  answered at most once in every reachable state (none answered twice, none
  pending answered, every answer to one asked), and exactly once in a
  session the client ends with `exit`. When the connection ends with one
  pending, the server having crashed, nobody is left to answer it: the
  model records it as abandoned, and it is never answered.
- `no_event_after_close`: from a document's `didClose` on, whatever
  happens, no event of that document is handed to Lean until it is opened
  again. This holds of any state, reachable or not.

The first two go through one inductive invariant (`Inv`); the third through
what a closed document's silence keeps (`Silent`).
-/

namespace LspApiTest.Protocol

/-- The states the protocol reaches from its initial state. -/
inductive Reachable : State → Prop where
  /-- The initial state. -/
  | init : Reachable State.init
  /-- One step on from a reachable state. -/
  |
  step {state after : State} {action : Action} :
    Reachable state → state.step action = some after → Reachable after

/-- The invariant every reachable state keeps. -/
structure Inv (state : State) : Prop where
  /-- No request is outstanding twice. -/
  ids : (state.outstanding.map (·.id)).Nodup
  /-- No request of the server's is answered twice. -/
  answers : state.answers.Nodup
  /-- No request of the server's is pending twice. -/
  pending : state.pending.Nodup
  /-- No pending request of the server's is answered. -/
  apart : ∀ id ∈ state.pending, id ∉ state.answers
  /-- A request of the server's asked is answered, pending or abandoned, and
  nothing else is. -/
  asked : ∀ id, id ∈ state.asked ↔ id ∈ state.answers ∨ id ∈ state.pending ∨ id ∈ state.abandoned
  /-- Once `exit` is sent, nothing is pending or abandoned. -/
  exited : state.stage = .exited → state.pending = [] ∧ state.abandoned = []
  /-- While the connection lasts, nothing is abandoned. -/
  lasting : state.closed = false → state.abandoned = []

/-- A list of distinct items, with one more not among them, holds distinct
items. -/
theorem nodup_snoc {α : Type} {items : List α} {item : α} (distinct : items.Nodup)
    (fresh : item ∉ items) : (items ++ [item]).Nodup :=
  List.nodup_append.mpr
    ⟨distinct, List.nodup_cons.mpr ⟨List.not_mem_nil, List.nodup_nil⟩, fun _ inItems _ inOne same =>
      fresh (List.mem_singleton.mp inOne ▸ same ▸ inItems)⟩

/-- A withdrawal keeps every id. -/
theorem withdraw_ids (which : Pending → Bool) (outstanding : List Pending) :
    (withdraw which outstanding).map (·.id) = outstanding.map (·.id) := by
  unfold withdraw
  rw [List.map_map]
  congr 1
  funext entry
  simp only [Function.comp_apply]
  split <;> rfl

/-- A live entry after a withdrawal was there before, and the withdrawal did
not pick it. -/
theorem withdraw_live {which : Pending → Bool} {outstanding : List Pending} {entry : Pending}
    (inWithdrawn : entry ∈ withdraw which outstanding) (live : entry.withdrawn = false) :
    entry ∈ outstanding ∧ which entry = false := by
  obtain ⟨found, inOutstanding, same⟩ := List.mem_map.mp inWithdrawn
  subst same
  cases picked : which found
  · simpa [picked] using inOutstanding
  · simp [picked] at live

/-- An id no entry of `outstanding` has. -/
theorem not_mem_ids {outstanding : List Pending} {id : RequestId}
    (absent : (outstanding.any (·.id == id)) = false) : id ∉ outstanding.map (·.id) := by
  intro inIds
  obtain ⟨entry, inOutstanding, same⟩ := List.mem_map.mp inIds
  have := List.any_eq_false.mp absent entry inOutstanding
  simp [same] at this

/-- A response's stage is `exited` only when it was already. -/
theorem responded_exited {kind : Kind} {stage : Stage} (exited : responded kind stage = .exited) :
    stage = .exited := by cases kind <;> cases stage <;> simp_all [responded]

/-- A request keeps the invariant. -/
theorem inv_request {state after : State} {id : RequestId} {kind : Kind} (inv : Inv state)
    (stepped : state.request id kind = some after) : Inv after := by
  unfold State.request at stepped
  split at stepped
  · contradiction
  · rename_i present
    have absent := not_mem_ids (Bool.eq_false_iff.mpr present)
    cases kind with
    | «initialize» =>
      dsimp only at stepped
      split at stepped
      · cases stepped
        refine
          { inv with
            ids := ?_, exited := fun stage => by cases stage }
        rw [List.map_append]
        exact nodup_snoc inv.ids absent
      · contradiction
    | shutdown =>
      dsimp only at stepped
      split at stepped
      · cases stepped
        refine
          { inv with
            ids := ?_, exited := fun stage => by cases stage }
        rw [List.map_append]
        exact nodup_snoc inv.ids absent
      · contradiction
    | hover path
    | completion path
    | resolve path =>
      dsimp only at stepped
      split at stepped
      · cases stepped
        refine { inv with ids := ?_ }
        rw [List.map_append, withdraw_ids]
        exact nodup_snoc inv.ids absent
      · contradiction

/-- A notification keeps the invariant, given that nothing is abandoned. -/
theorem inv_notify {state after : State} {notice : Notice} (inv : Inv state)
    (lasting : state.abandoned = []) (stepped : state.notify notice = some after) : Inv after := by
  cases notice with
  | initialized =>
    simp only [State.notify] at stepped
    split at stepped
    · cases stepped
      exact { inv with exited := fun stage => by cases stage }
    · contradiction
  | didOpen path =>
    simp only [State.notify] at stepped
    split at stepped
    · cases stepped
      exact { inv with }
    · contradiction
  | didChange path =>
    simp only [State.notify] at stepped
    split at stepped
    · cases stepped
      exact inv
    · contradiction
  | didSave path =>
    simp only [State.notify] at stepped
    split at stepped
    · cases stepped
      exact inv
    · contradiction
  | didClose path =>
    simp only [State.notify] at stepped
    split at stepped
    · cases stepped
      exact
        { inv with
          ids := by
            rw [withdraw_ids]; exact inv.ids }
    · contradiction
  | exit =>
    simp only [State.notify] at stepped
    split at stepped
    · rename_i ready
      cases stepped
      exact
        { inv with
          ids := by
            rw [withdraw_ids]; exact inv.ids
          exited := fun _ => ⟨ready.2, lasting⟩ }
    · contradiction

/-- The initial state keeps the invariant. -/
theorem inv_init : Inv State.init :=
  { ids := List.nodup_nil, answers := List.nodup_nil, pending := List.nodup_nil
    apart := by simp [State.init]
    asked := by simp [State.init]
    exited := by simp [State.init]
    lasting := by simp [State.init] }

/-- Every step keeps the invariant. -/
theorem inv_step {state after : State} {action : Action} (inv : Inv state)
    (stepped : state.step action = some after) : Inv after := by
  unfold State.step at stepped
  split at stepped
  · contradiction
  · rename_i lasting
    have unabandoned := inv.lasting (Bool.eq_false_iff.mpr lasting)
    cases action with
    | request id kind => exact inv_request inv stepped
    | respond id =>
      dsimp only at stepped
      split at stepped
      · contradiction
      · cases stepped
        exact
          { inv with
            ids := inv.ids.sublist ((List.filter_sublist).map _)
            exited := fun stage => inv.exited (responded_exited stage) }
    | notify notice => exact inv_notify inv unabandoned stepped
    | publish path =>
      dsimp only at stepped
      cases stepped
      split
      · exact { inv with }
      · exact inv
    | ask id =>
      dsimp only at stepped
      split at stepped
      · contradiction
      · rename_i fresh
        rw [not_or] at fresh
        have unasked : ¬(id ∈ state.answers ∨ id ∈ state.pending ∨ id ∈ state.abandoned) :=
          fun answered => fresh.2 ((inv.asked id).mpr answered)
        rw [not_or, not_or] at unasked
        cases stepped
        refine
          { inv with
            pending := nodup_snoc inv.pending unasked.2.1
            apart := ?_
            asked := ?_
            exited := fun stage => absurd stage fresh.1 }
        · intro other inPending
          rw [List.mem_append, List.mem_singleton] at inPending
          rcases inPending with inPending | same
          · exact inv.apart other inPending
          · exact same ▸ unasked.1
        · intro other
          simp only [List.mem_append, List.mem_singleton]
          rw [inv.asked other]
          constructor
          · rintro ((inAnswers | inPending | inAbandoned) | same)
            · exact .inl inAnswers
            · exact .inr (.inl (.inl inPending))
            · exact .inr (.inr inAbandoned)
            · exact .inr (.inl (.inr same))
          · rintro (inAnswers | (inPending | same) | inAbandoned)
            · exact .inl (.inl inAnswers)
            · exact .inl (.inr (.inl inPending))
            · exact .inr same
            · exact .inl (.inr (.inr inAbandoned))
    | answer id =>
      dsimp only at stepped
      split at stepped
      · rename_i isPending
        cases stepped
        refine
          { inv with
            answers := nodup_snoc inv.answers (inv.apart id isPending)
            pending := inv.pending.sublist List.filter_sublist
            apart := ?_
            asked := ?_
            exited := fun stage => absurd ((inv.exited stage).1 ▸ isPending) List.not_mem_nil }
        · intro other kept
          simp only [List.mem_filter, bne_iff_ne, ne_eq] at kept
          simp only [List.mem_append, List.mem_singleton, not_or]
          exact ⟨inv.apart other kept.1, kept.2⟩
        · intro other
          simp only [List.mem_append, List.mem_singleton, List.mem_filter, bne_iff_ne, ne_eq]
          rw [inv.asked other]
          constructor
          · rintro (inAnswers | inPending | inAbandoned)
            · exact .inl (.inl inAnswers)
            · by_cases same : other = id
              · exact .inl (.inr same)
              · exact .inr (.inl ⟨inPending, same⟩)
            · exact .inr (.inr inAbandoned)
          · rintro ((inAnswers | same) | ⟨inPending, _⟩ | inAbandoned)
            · exact .inl inAnswers
            · exact .inr (.inl (same ▸ isPending))
            · exact .inr (.inl inPending)
            · exact .inr (.inr inAbandoned)
      · contradiction
    | close =>
      dsimp only at stepped
      cases stepped
      refine
        { ids := List.nodup_nil
          answers := inv.answers
          pending := List.nodup_nil
          apart := by simp
          asked := ?_
          exited := ?_
          lasting := fun closed => by cases closed }
      · intro other
        simp only [List.mem_append, List.not_mem_nil, false_or]
        rw [inv.asked other]
        constructor
        · rintro (inAnswers | inPending | inAbandoned)
          · exact .inl inAnswers
          · exact .inr (.inr inPending)
          · exact .inr (.inl inAbandoned)
        · rintro (inAnswers | inAbandoned | inPending)
          · exact .inl inAnswers
          · exact .inr (.inr inAbandoned)
          · exact .inr (.inl inPending)
      · intro stage
        obtain ⟨none, unabandoned⟩ := inv.exited stage
        simp [none, unabandoned]

/-- Every reachable state keeps the invariant. -/
theorem Reachable.inv {state : State} : Reachable state → Inv state
  | .init => inv_init
  | .step reached stepped => inv_step reached.inv stepped

/-- Every response from the server answers exactly one outstanding request of
the client's, and a withdrawn one's answer reaches no one (criterion 2): in
every reachable state no request is outstanding twice; a response that the
protocol takes names an outstanding request, takes that one request out, and
hands nothing to Lean when the request was withdrawn; and a response to a
request that is not outstanding is refused. -/
theorem respond_answers_exactly_one {state : State} (reached : Reachable state) :
    (state.outstanding.map (·.id)).Nodup ∧
      (∀ id after,
        state.step (.respond id) = some after →
          ∃ entry ∈ state.outstanding,
            entry.id = id ∧
              after.outstanding = state.outstanding.filter (·.id != id) ∧
              (entry.withdrawn = true → after.delivered = state.delivered)) ∧
      ∀ id, id ∉ state.outstanding.map (·.id) → state.step (.respond id) = none := by
  refine ⟨reached.inv.ids, ?_, ?_⟩
  · intro id after stepped
    unfold State.step at stepped
    split at stepped
    · contradiction
    · dsimp only at stepped
      split at stepped
      · contradiction
      · rename_i entry found
        cases stepped
        refine ⟨entry, List.mem_of_find?_eq_some found, ?_, rfl, ?_⟩
        · simpa using List.find?_some found
        · intro withdrawn
          simp [answered, withdrawn]
  · intro id missing
    unfold State.step
    split
    · rfl
    · have absent : state.outstanding.find? (·.id == id) = none :=
        List.find?_eq_none.mpr fun entry inOutstanding same =>
          missing (List.mem_map.mpr ⟨entry, inOutstanding, by simpa using same⟩)
      simp [absent]

/-- Every request from the server is answered at most once in every state,
and exactly once in a session the client ends with `exit` (criterion 2): in
every reachable state no request of the server's is answered twice, none
pending is answered, and every one answered was asked; and once `exit` is
sent, every one asked has been answered exactly once. A request pending when
the connection ends, the server having crashed, is recorded as abandoned and
never answered (`State.abandoned`): "exactly once" is claimed only of a
session ended by `exit`. -/
theorem server_request_answered_exactly_once {state : State} (reached : Reachable state) :
    state.answers.Nodup ∧
      (∀ id ∈ state.pending, id ∉ state.answers) ∧
      (∀ id ∈ state.answers, id ∈ state.asked) ∧
      (state.stage = .exited → ∀ id ∈ state.asked, state.answers.count id = 1) := by
  have inv := reached.inv
  refine ⟨inv.answers, inv.apart, fun id answered => (inv.asked id).mpr (.inl answered), ?_⟩
  intro stage id inAsked
  obtain ⟨none, unabandoned⟩ := inv.exited stage
  have answered : id ∈ state.answers := by
    rcases (inv.asked id).mp inAsked with inAnswers | inPending | inAbandoned
    · exact inAnswers
    · simp [none] at inPending
    · simp [unabandoned] at inAbandoned
  rw [inv.answers.count]
  simp [answered]

/-- What keeps the document `path` silent: it is not open, and no live
request of it, a hover, a completion or a resolve, is outstanding. -/
def Silent (path : Path) (state : State) : Prop :=
  path ∉ state.opened ∧
    ∀ entry ∈ state.outstanding, entry.withdrawn = false → entry.kind.document? ≠ some path

/-- A step that opens no `path` keeps it silent, and hands Lean nothing of
it: the documents handed to Lean only grow, by documents other than
`path`. -/
theorem Silent.step {state after : State} {path : Path} {action : Action}
    (silent : Silent path state) (stepped : state.step action = some after)
    (unopened : action ≠ .notify (.didOpen path)) :
    Silent path after ∧ ∃ extra, after.delivered = state.delivered ++ extra ∧ path ∉ extra := by
  obtain ⟨closed, quiet⟩ := silent
  unfold State.step at stepped
  split at stepped
  · contradiction
  · cases action with
    | request id kind =>
      dsimp only at stepped
      unfold State.request at stepped
      split at stepped
      · contradiction
      · cases kind with
        | «initialize» =>
          dsimp only at stepped
          split at stepped
          · cases stepped
            refine ⟨⟨closed, ?_⟩, [], by simp, by simp⟩
            intro entry inOutstanding live
            rw [List.mem_append, List.mem_singleton] at inOutstanding
            rcases inOutstanding with inOutstanding | same
            · exact quiet entry inOutstanding live
            · subst same
              simp [Kind.document?]
          · contradiction
        | shutdown =>
          dsimp only at stepped
          split at stepped
          · cases stepped
            refine ⟨⟨closed, ?_⟩, [], by simp, by simp⟩
            intro entry inOutstanding live
            rw [List.mem_append, List.mem_singleton] at inOutstanding
            rcases inOutstanding with inOutstanding | same
            · exact quiet entry inOutstanding live
            · subst same
              simp [Kind.document?]
          · contradiction
        | hover other
        | completion other
        | resolve other =>
          dsimp only at stepped
          split at stepped
          · rename_i ready
            cases stepped
            refine ⟨⟨closed, ?_⟩, [], by simp, by simp⟩
            intro entry inOutstanding live
            rw [List.mem_append, List.mem_singleton] at inOutstanding
            rcases inOutstanding with inOutstanding | same
            · exact quiet entry (withdraw_live inOutstanding live).1 live
            · subst same
              intro same
              simp only [Kind.document?, Option.some.injEq] at same
              exact closed (same ▸ ready.2)
          · contradiction
    | respond id =>
      dsimp only at stepped
      split at stepped
      · contradiction
      · rename_i entry found
        cases stepped
        refine ⟨⟨closed, ?_⟩, answered entry, rfl, ?_⟩
        · intro kept inKept live
          exact quiet kept (List.mem_filter.mp inKept).1 live
        · unfold answered
          cases withdrawn : entry.withdrawn
          · have unasked := quiet entry (List.mem_of_find?_eq_some found) withdrawn
            simp only [Bool.false_eq_true, ite_false]
            intro inDocument
            exact unasked (Option.mem_toList.mp inDocument)
          · simp
    | notify notice =>
      dsimp only at stepped
      cases notice with
      | initialized =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
        · contradiction
      | didOpen other =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          refine ⟨⟨?_, quiet⟩, [], by simp, by simp⟩
          rw [List.mem_append, List.mem_singleton, not_or]
          refine ⟨closed, fun same => unopened ?_⟩
          rw [same]
        · contradiction
      | didChange other =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
        · contradiction
      | didSave other =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
        · contradiction
      | didClose other =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          refine ⟨⟨fun inKept => closed (List.mem_filter.mp inKept).1, ?_⟩, [], by simp, by simp⟩
          intro entry inOutstanding live
          exact quiet entry (withdraw_live inOutstanding live).1 live
        · contradiction
      | exit =>
        simp only [State.notify] at stepped
        split at stepped
        · cases stepped
          refine ⟨⟨List.not_mem_nil, ?_⟩, [], by simp, by simp⟩
          intro entry inOutstanding live
          exact quiet entry (withdraw_live inOutstanding live).1 live
        · contradiction
    | publish other =>
      dsimp only at stepped
      cases stepped
      split
      · rename_i isOpen
        refine ⟨⟨closed, quiet⟩, [other], rfl, ?_⟩
        rw [List.mem_singleton]
        intro same
        exact closed (same ▸ isOpen)
      · exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
    | ask id =>
      dsimp only at stepped
      split at stepped
      · contradiction
      · cases stepped
        exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
    | answer id =>
      dsimp only at stepped
      split at stepped
      · cases stepped
        exact ⟨⟨closed, quiet⟩, [], by simp, by simp⟩
      · contradiction
    | close =>
      dsimp only at stepped
      cases stepped
      exact ⟨⟨List.not_mem_nil, by simp⟩, [], by simp, by simp⟩

/-- Steps that open no `path` keep it silent, and hand Lean nothing of it. -/
theorem Silent.run {state after : State} {path : Path} :
    ∀ {actions : List Action},
      Silent path state →
        state.run actions = some after →
        (∀ action ∈ actions, action ≠ .notify (.didOpen path)) →
        ∃ extra, after.delivered = state.delivered ++ extra ∧ path ∉ extra
  | [], _, ran, _ => by
    simp only [State.run, Option.some.injEq] at ran
    exact ⟨[], by simp [ran], by simp⟩
  | action :: rest, silent, ran, unopened => by
    simp only [State.run] at ran
    cases stepped : state.step action with
    | none => simp [stepped] at ran
    | some middle =>
      simp only [stepped, Option.bind_some] at ran
      obtain ⟨silentMiddle, first, grown, notFirst⟩ :=
        silent.step stepped (unopened action List.mem_cons_self)
      obtain ⟨second, grownAgain, notSecond⟩ :=
        Silent.run silentMiddle ran fun other inRest =>
          unopened other (List.mem_cons_of_mem _ inRest)
      refine ⟨first ++ second, by rw [grownAgain, grown, List.append_assoc], ?_⟩
      rw [List.mem_append, not_or]
      exact ⟨notFirst, notSecond⟩

/-- A document's `didClose` leaves it silent. -/
theorem Silent.of_close {state closed : State} {path : Path}
    (closing : state.step (.notify (.didClose path)) = some closed) : Silent path closed := by
  unfold State.step at closing
  split at closing
  · contradiction
  · dsimp only at closing
    simp only [State.notify] at closing
    split at closing
    · cases closing
      refine ⟨by simp, ?_⟩
      intro entry inOutstanding live same
      have unpicked := (withdraw_live inOutstanding live).2
      simp [Pending.isOf, same] at unpicked
    · contradiction

/-- No event of a document reaches Lean after its `didClose`, until it is
opened again (criterion 2): whatever steps follow the close, none of them an
open of the document, none of the events they hand to Lean is of it. It
holds from any state, reachable or not. -/
theorem no_event_after_close {state closed after : State} {path : Path} {actions : List Action}
    (closing : state.step (.notify (.didClose path)) = some closed)
    (unopened : ∀ action ∈ actions, action ≠ .notify (.didOpen path))
    (ran : closed.run actions = some after) :
    path ∉ after.delivered.drop closed.delivered.length := by
  obtain ⟨extra, grown, notIn⟩ := (Silent.of_close closing).run ran unopened
  rw [grown, List.drop_left]
  exact notIn

/-! ## The axioms each theorem rests on

At most `propext`, `Classical.choice` and `Quot.sound`: `sorryAx`, or any
new axiom, changes a message below and fails the build. -/

/--
info: 'LspApiTest.Protocol.respond_answers_exactly_one' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms respond_answers_exactly_one

/--
info: 'LspApiTest.Protocol.server_request_answered_exactly_once' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms server_request_answered_exactly_once

/--
info: 'LspApiTest.Protocol.no_event_after_close' depends on axioms: [propext, Classical.choice, Quot.sound]
-/
#guard_msgs in
#print axioms no_event_after_close

end LspApiTest.Protocol
