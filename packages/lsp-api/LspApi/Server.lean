import Editor.Extension
import Editor.Process

/-!
# The server registration point

A language server the editor can start a session with, registered at the
extension point `LspApi.Server` (`Extension.add`) and chosen by the
editor's name of the language it serves (`LspApi.Server.named`): the latest
registered for that language, config's after a package's
(`docs/design/extension-points.md`, "A hook, or a choice"), so config's
entry replaces a package's and config can add a language.

A server runs in a root: the nearest ancestor directory of a file that
holds one of its root rule's markers (`RootRule`). A file under no such
directory gets no session. Which candidate holds a marker is a test of the
file system, which is the consumer's; this module lists the candidates
(`RootRule.candidates`).
-/

namespace LspApi

/-- How a file's root is found: the nearest ancestor directory holding one of
`markers`. -/
structure RootRule where
  /-- The names of the files or directories that mark a root. -/
  markers : Array String
  deriving DecidableEq, Repr, Inhabited

/-- The directories a file's root may be, nearest first: the directory of the
absolute path `file`, then each of its parents, up to `/`. -/
def RootRule.candidates (file : String) : List String :=
  let parts := (file.splitOn "/").filter (!·.isEmpty)
  let directories := parts.dropLast
  (List.range (directories.length + 1)).reverse.map fun count =>
    "/" ++ "/".intercalate (directories.take count)

/-- A language server a session can be started with: the extension point. -/
structure Server where
  /-- The editor's name of the language it serves, which a choice finds it
  by, and which is sent as the protocol's language id. -/
  language : String
  /-- The program: a bare name, looked up on the `PATH` the child gets, or an
  absolute path. -/
  program : String
  /-- The program's arguments. -/
  arguments : Array String := #[]
  /-- The environment the server's child gets. -/
  environment : Editor.Process.Environment := {}
  /-- How a file's root is found. -/
  root : RootRule
  deriving DecidableEq, Repr, TypeName

/-- The latest of `servers` for `language`, as a choice reads the point: so
config's, registered after a package's, replaces it. -/
def Server.choose (servers : Array Server) (language : String) : Option Server :=
  servers.findRev? (·.language == language)

/-- The server registered for `language`, the latest for it. -/
def Server.named (language : String) : Editor.EditorM (Option Server) :=
  Editor.Extension.named Server (·.language) language

/-- The command that starts `server` in the root `root`. -/
def Server.command (server : Server) (root : String) : Editor.Process.Command :=
  { program := server.program, arguments := server.arguments, environment := server.environment
    directory := root }

end LspApi
