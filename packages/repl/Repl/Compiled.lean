import BuffersApi
import Editor.Package
import Editor.Setup
import FilesApi
import Repl
import Repl.Complete.Listed
import Repl.Send
import ReplApi.Backend
import ReplApi.Open

/-!
# The `repl` package

What a host registers for the REPL: the package `repl` (`Repl.package`),
which the entry module `Repl/EditorPackage.lean` lists. A host registers it
for the owner `repl` when its loop starts, before any config.

Its `setup` registers the commands (`Repl.lean`), `repl-open` among them, the internal commands its
session job posts with (`repl-started`, `repl-events`), its two jobs over
the backend point (`Extension.workJob ReplApi.Backend`: `repl-session` and
`repl-order`), completion at point (`Repl/Complete/Listed.lean`): the
completion source `repl`, the at-point source `repl`, the job
`repl-complete` over `Completion.handing`, which hands its order to the
editor thread, and the job `repl-ask` over the backend point, the mode
`repl`, the history store kept across a restart
(`repl-history`), the closing hook (`BuffersApi.Closing`) and the ex names
`repl`, `repl-send`, `repl-interrupt`, `repl-restart`, `repl-clear` and
`repl-clear-queue`; and the send commands (`Repl/Send.lean`):
`repl-send-region`, `repl-send-line` and `repl-send-declaration`, with their
ex names, the job `repl-route`, the minor mode `repl-source` and its hook
`repl-source` at `files-api`'s `FilesApi.Opened`. It
registers no backend: a backend package does, at `ReplApi.Backend`.
-/

namespace Repl

open Editor

/-- The package `repl` (the module docs). -/
def package : Package :=
  { name := "repl"
    setup := do
      commandWith replName replCommand
      commandWith ReplApi.openName openCommand
      commandWith ReplApi.activateName activateCommand
      commandWith ReplApi.sendName sendCommand
      commandWith ReplApi.interruptName interruptCommand
      commandWith restartName restartCommand
      commandWith clearName clearCommand
      commandWith clearQueueName clearQueueCommand
      commandWith ReplApi.previousInputName previousInputCommand
      commandWith ReplApi.nextInputName nextInputCommand
      commandWith ReplApi.nextTurnName nextTurnCommand
      commandWith ReplApi.previousTurnName previousTurnCommand
      commandWith gotoInputName gotoInputCommand
      commandWith startedName startedCommand
      commandWith eventsName eventsCommand
      Extension.workJob ReplApi.Backend sessionJob sessionWork
      Extension.workJob ReplApi.Backend orderJob orderWork
      defineSource Complete.source
      defineAtPoint Complete.Listed.atPoint
      workJob Complete.jobName (Completion.handing Complete.Listed.hand)
      Extension.workJob ReplApi.Backend Complete.askJob Complete.Listed.askWork
      defineMode mode
      History.historyStore.keptAcrossRestart
      Extension.add ({ name := "repl", closing } : BuffersApi.Closing)
      exCommand replName replName (takes := .text)
      exCommand ReplApi.sendName ReplApi.sendName (takes := .text)
      exCommand ReplApi.interruptName ReplApi.interruptName
      exCommand restartName restartName
      exCommand clearName clearName
      exCommand clearQueueName clearQueueName
      commandWith Send.regionName Send.regionCommand
      commandWith Send.lineName Send.lineCommand
      commandWith Send.declarationName Send.declarationCommand
      workJob Send.routeJob Send.routeWork
      defineMode Send.mode
      Extension.add ({ name := Send.modeName, opened := Send.opened } : FilesApi.Opened)
      exCommand Send.regionName Send.regionName
      exCommand Send.lineName Send.lineName
      exCommand Send.declarationName Send.declarationName }

end Repl
