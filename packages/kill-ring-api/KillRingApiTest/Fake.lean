import Editor.Api
import Editor.Package
import KillRingApi

/-!
# The fake of `kill-ring-api`

A package that registers a command under every name the interface
declares, each putting a fixed text in the echo area. A consumer's tests
use it in place of any implementation, so they import no implementation
package.
-/

namespace KillRingApiTest

/-- What each of the fake's commands says. -/
def fakeText : String :=
  "the kill commands fake"

/-- The fake: a package named `kill-ring-fake` that registers a command
under each of `KillRingApi.names`, saying `fakeText`. -/
def fake : Editor.Package :=
  { name := "kill-ring-fake"
    setup :=
      for name in KillRingApi.names do
        Editor.command name (Editor.message fakeText) }

end KillRingApiTest
