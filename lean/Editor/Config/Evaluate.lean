import Editor.Config.Elaborate
import Editor.Evaluation
import Lean
import Std

/-!
# The evaluation port, answered by Lean's elaborator

The real adapter of the evaluation port (`Editor/Evaluation.lean`): it
elaborates a REPL's input on an environment of the config in force, with
Lean's own frontend, beside the config elaborator
(`Editor/Config/Elaborate.lean`), whose options and whose refusal of
`initialize` it shares. It is the third module of the editor that links
Lean's frontend (`docs/design/overview.md`). It is thin: what a session
keeps of an outcome, and when it starts afresh, are the session's
decisions (`packages/repl-lean-editor`).

## The environment in force, and the slots

- **The host hands it the environment in force** at each finished reload
  (`install`, `Config.Effect.evaluationEnvironment`): the root's
  environment when the config has a root, else the base's, with the
  config's generation. Before that, a start is refused.
- **A slot holds an environment and the command scopes after it** (the
  `open`s, the namespace and the options), so an `open` in one input
  holds in the next. A start's scope is a fresh one: the config root's own
  `open`s are not carried, since its handle holds its environment alone.
- **The refs are written on the editor thread** (an install) **and read
  on job threads** (every request): each is one atomic `IO.Ref` update.

## An input

- **A bare term is told apart by parsing first.** When Lean's term parser
  consumes the whole input, it is a term; otherwise the input is commands.
  A command always begins with a keyword (`def`, `#eval`, `open`), which
  the term parser refuses, so the two cannot be confused.
- **A term** is elaborated, and its type checked against
  `Editor.EditorM ?α`. One that is: the program
  `Editor.Evaluation.printing (term)` is elaborated as a definition and
  evaluated at `EditorM (Option String)` with `evalConst`, the one
  unchecked evaluation here, as config's `setup` is; its value prints with
  `α`'s `ToString`, else its `Repr`, nothing for `Unit`
  (`Evaluation.Shown`), and an `α` with neither is an error at the term.
  Its environment is not kept: the outcome's after slot holds the slot's
  environment unchanged. A term of any other type is elaborated as
  `#eval` of it. Each wrapper is built as syntax around the parsed term,
  never as text, so every message is at the input's own line and column.
- **Commands** are elaborated with `Lean.Elab.IO.processCommands` under
  `Elaborate.options` (`Elab.async false`) on the slot's environment and
  scopes, and the after slot holds what they leave, errors and all: what
  the session keeps is its own decision.
- **An input that declares `initialize` is refused before any of it is
  elaborated**, for the reason `Elaborate.lean` gives: evaluating a
  declaration that reads such a constant aborts the process, and in a REPL
  an `#eval` in the same input is the usual case. Its commands are parsed
  first, on the slot's environment and scopes, without being elaborated
  (`refusedInitializes`): an `initialize` or `builtin_initialize`, at the
  top or nested (`set_option … in`), is an error at its own line and
  column, nothing of the input runs, not even an `#eval` before it, and
  the after slot holds the slot's environment unchanged. Parsing first
  sees the syntax alone, so a command that only expands to `initialize`
  (a macro the same input declares) is caught after the input was
  elaborated, as config's refusal is (`Elaborate.initialised`), with its
  `#eval`s run.
- Lean's messages become `Evaluation.Message`s: information (the output of
  `#eval`, `#check`, `#print`) stays information.

## Lean internals this rests on

`Lean.Parser.runParserCategory`, `Lean.Elab.IO.processCommands`,
`Lean.Elab.Command.elabCommandTopLevel`, `Lean.Elab.Command.liftTermElabM`,
the term elaborator (`Lean.Elab.Term.elabTerm`), `Lean.Meta.isDefEq` and
`Lean.Environment.evalConst`. A toolchain bump can change any of them
(`docs/design/lean-runtime.md`).

## Tests

`config-test` runs the checks of this adapter (`ConfigTest.evaluateChecks`)
and holds it to the port's contract (`ConfigTest.evaluationContractChecks`).
-/

namespace Editor.Config.Evaluate

open Lean

/-- What one slot holds: an environment, and the command scopes after it. -/
structure Held where
  /-- The environment. -/
  environment : Environment
  /-- The command scopes: the `open`s, the namespace and the options. -/
  scopes : List Elab.Command.Scope

/-- The adapter's state: the environment in force with its generation, and
the slots. -/
structure State where
  /-- The environment of the config in force; none before the host hands
  one. -/
  environment : Option Environment := none
  /-- The generation of the config in force. -/
  generation : Nat := 0
  /-- The slots held, by number. -/
  slots : Std.HashMap Nat Held := {}
  /-- The number the next slot is made with. -/
  next : Nat := 0

/-- The real adapter: one per host. -/
structure Real where
  /-- Its state, written on the editor thread by an install and read on job
  threads by every request. -/
  state : IO.Ref State

/-- The scopes a start begins with: one fresh scope with the config
elaborator's options. -/
def freshScopes : List Elab.Command.Scope :=
  [{ header := "", opts := Elaborate.options }]

/-- The name the program of an `EditorM` term is defined under. It is never
kept, so every term reuses it. -/
def programName : Name :=
  `«editor.repl.program»

/-- Evaluates the program defined as `programName`. It is `unsafe` because
evaluating a constant trusts the type it is given; the elaborator has just
checked the definition at this type. -/
unsafe def evalProgramUnsafe (environment : Environment) :
    Except String (EditorM (Option String)) :=
  environment.evalConst (EditorM (Option String)) Elaborate.options programName

/-- The program the environment defines as `programName`, or why it cannot
be evaluated. -/
@[implemented_by evalProgramUnsafe]
opaque evalProgram (environment : Environment) : Except String (EditorM (Option String))

/-- Lean's messages as the port's, in their order. -/
def messagesOf (log : MessageLog) : IO (Array Evaluation.Message) :=
  log.toArray.mapM fun message => do
    let severity : Evaluation.Severity :=
      match message.severity with
      | .information => .information
      | .warning => .warning
      | .error => .error
    return { severity, line := message.pos.line, column := message.pos.column,
             text := ← message.data.toString }

/-- The source name the input's messages carry. -/
def source : String :=
  "<input>"

/-- Runs `action` on `state`, with the input `input` as the file the
messages are placed in. -/
def runCommand {α : Type} (input : String) (state : Elab.Command.State)
    (action : Elab.Command.CommandElabM α) : IO (α × Elab.Command.State) := do
  let context : Elab.Command.Context :=
    { fileName := source, fileMap := input.toFileMap, snap? := none, cancelTk? := none }
  match ← EIO.toIO' ((action context).run state) with
  | .ok result =>
    return result
  | .error error =>
    throw (IO.userError (← error.toMessageData.toString))

/-- Whether the term `term` is of type `EditorM α`, elaborated on the
command state's environment and scopes: none when it does not elaborate,
its error logged. -/
def isEditorTerm (term : Syntax) : Elab.Command.CommandElabM (Option Bool) := do
  try
    Elab.Command.liftTermElabM do
        let value ← Elab.Term.elabTerm term none
        Elab.Term.synthesizeSyntheticMVarsNoPostponing
        let type ← instantiateMVars (← Meta.inferType value)
        let result ← Meta.mkFreshExprMVar (mkSort Level.one)
        return some (← Meta.isDefEq type (mkApp (mkConst ``Editor.EditorM) result))
  catch error =>
    Elab.logException error
    return none

/-- What an input came to: its messages, what the after slot holds, and the
program of an `EditorM` term. -/
structure Came where
  /-- Lean's messages. -/
  messages : Array Evaluation.Message
  /-- What the after slot holds. -/
  after : Held
  /-- The program of an `EditorM` term. -/
  program : Option (EditorM (Option String)) := none

/-- The state the input is elaborated in: the slot's environment and
scopes, no messages. -/
def stateOf (held : Held) : Elab.Command.State :=
  { Elab.Command.mkState held.environment {} Elaborate.options with scopes := held.scopes }

/-- Elaborates the term `term` of `input` on `held`. -/
def runTerm (held : Held) (input : String) (term : Syntax) : IO Came := do
  let (editor?, checked) ← runCommand input (stateOf held) (isEditorTerm term)
  match editor? with
  | none =>
    return { messages := ← messagesOf checked.messages, after := held }
  | some true =>
    let ((), defined) ←
      runCommand input (stateOf held) do
          let command ←
            withRef term
                `(command|
                def $(mkIdent programName) : Editor.EditorM (Option String) :=
                  Editor.Evaluation.printing $(⟨term⟩))
          Elab.Command.elabCommandTopLevel command
    let messages ← messagesOf defined.messages
    if defined.messages.hasErrors then
      return { messages, after := held }
    match evalProgram defined.env with
    | .ok program =>
      return { messages, after := held, program := some program }
    | .error reason =>
      return {
          messages := messages.push { severity := .error, line := 1, column := 0, text := reason },
          after := held }
  | some false =>
    let ((), evaluated) ←
      runCommand input (stateOf held) do
          let command ← withRef term `(command| #eval $(⟨term⟩))
          Elab.Command.elabCommandTopLevel command
    return { messages := ← messagesOf evaluated.messages,
             after := { environment := evaluated.env, scopes := evaluated.scopes } }

/-- The commands of `input` from `state` on, parsed on `pmctx` and not
elaborated, each the `initialize` (or `builtin_initialize`) it holds,
nested ones (under `set_option … in`) among them, with those after it. A
stretch the parser refuses is skipped, as Lean's frontend skips it. -/
partial def initializesFrom (context : Parser.InputContext) (pmctx : Parser.ParserModuleContext)
    (state : Parser.ModuleParserState) (found : Array Syntax) : Array Syntax :=
  let (command, state, _) := Parser.parseCommand context pmctx state {}
  if Parser.isTerminalCommand command then found
  else
    let found :=
      match command.find? (·.isOfKind ``Lean.Parser.Command.initialize) with
      | some declared => found.push declared
      | none => found
    initializesFrom context pmctx state found

/-- Why `input` is refused before any of it is elaborated: an error at each
`initialize` its commands declare, parsed on `held`'s environment and
scopes; none when they declare none. -/
def refusedInitializes (held : Held) (input : String) : Array Evaluation.Message :=
  let context := Parser.mkInputContext input source
  let scope := held.scopes.headD { header := "", opts := Elaborate.options }
  let pmctx : Parser.ParserModuleContext :=
    { env := held.environment, options := scope.opts, currNamespace := scope.currNamespace,
      openDecls := scope.openDecls }
  (initializesFrom context pmctx {} #[]).map fun declared =>
    let position := context.fileMap.toPosition (declared.getPos?.getD 0)
    { severity := .error, line := position.line, column := position.column, text := refusal }
where
  /-- What each refused `initialize` says. -/
  refusal : String :=
    "`initialize` declares an initializer, which the editor's REPL may not evaluate: it would end the editor; nothing of the input ran"

/-- Elaborates the commands `input` on `held`, after refusing the whole of
it when it declares `initialize` (`refusedInitializes`). -/
def runCommands (held : Held) (input : String) : IO Came := do
  let refused := refusedInitializes held input
  unless refused.isEmpty do
    return { messages := refused, after := held }
  let context := Parser.mkInputContext input source
  let frontend ← Elab.IO.processCommands context {} (stateOf held)
  let after := frontend.commandState
  let messages ← messagesOf after.messages
  let declared :=
    (Elaborate.initialised after.env).filter fun name =>
      !(Elaborate.initialised held.environment).contains name
  unless declared.isEmpty do
    return {
        messages :=
          messages ++
            declared.map fun name =>
              { severity := .error, line := 1, column := 0,
                text :=
                  s!"`{name}` is declared with `initialize`, which the editor's REPL may not evaluate: it would end the editor" },
        after := held }
  return { messages, after := { environment := after.env, scopes := after.scopes } }

/-- Elaborates `input` on `held`: a term when Lean's term parser consumes
the whole of it, commands otherwise. -/
def runInput (held : Held) (input : String) : IO Came :=
  match Parser.runParserCategory held.environment `term input source with
  | .ok term => runTerm held input term
  | .error _ => runCommands held input

namespace Real

/-- A fresh adapter, handed no environment yet. -/
def new : IO Real := do
  return { state := ← IO.mkRef {} }

/-- Puts `environment`, of the config of `generation`, in force: what a
start holds from now. The slots held keep theirs. -/
def install (real : Real) (generation : Nat) (environment : Environment) : IO Unit :=
  real.state.modify fun state =>
    { state with
      environment := some environment, generation }

/-- The slot `held` is put under, and the state after. -/
def hold (held : Held) (state : State) : Evaluation.Slot × State :=
  ({ number := state.next },
    { state with
      slots := state.slots.insert state.next held, next := state.next + 1 })

/-- The adapter's answer to `request`. -/
def handle (real : Real) : (request : EvaluationRequest) → IO request.Reply
  | .generation => return .ok (← real.state.get).generation
  | .start =>
    real.state.modifyGet fun state =>
      match state.environment with
      | none => (.error Evaluation.noEnvironment, state)
      | some environment =>
        let (slot, state) := hold { environment, scopes := freshScopes } state
        (.ok { slot, generation := state.generation }, state)
  | .run slot input => do
    let some held := (← real.state.get).slots[slot.number]?
      | return .error (Evaluation.noSlot slot)
    let came ← runInput held input
    let after ← real.state.modifyGet fun state => hold came.after state
    return .ok { messages := came.messages, after, program := came.program }
  | .release slot =>
    real.state.modifyGet fun state =>
      if state.slots.contains slot.number then
        (.ok (), { state with slots := state.slots.erase slot.number })
      else (.error (Evaluation.noSlot slot), state)

/-- The environment in force a host hands over at a finished reload: the
root's, when the installed files hold the root's handle, else the base's;
none with no base. -/
def environmentOf (base : Option Elaborate.Base) (files : Array (LoadedFile Elaborate.Handle)) :
    Option Environment :=
  let root :=
    files.findSome? fun loaded =>
      match loaded.handle with
      | .root environment => some environment
      | .module .. => none
  root <|> base.map (·.environment)

/-- The adapter as the host's evaluation source: each environment in force
it is handed is installed with its generation (`environmentOf`); nothing
is installed when there is none. -/
def source (real : Real) : EvaluationSource Elaborate.Base Elaborate.Handle where
  installed generation base files := do
    if let some environment := environmentOf base files then
      real.install generation environment

/-- The adapter as the port's handler. -/
def handler (real : Real) : EvaluationHandler :=
  real.handle

end Real

end Editor.Config.Evaluate
