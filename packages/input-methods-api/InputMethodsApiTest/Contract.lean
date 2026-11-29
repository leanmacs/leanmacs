import Editor.Config.Packages
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.Invocation
import Editor.Package
import Editor.State
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Value
import InputMethodsApi
import InputMethodsApiTest.Fake

/-!
# The contract check of `input-methods-api`

What every implementation of the interface runs over its package:

- it registers a command under each name the interface declares, so the
  loop finds the method's command and config or a binding finds the
  toggle; collected with the pure collector (`Package.registered`);
- its toggle turns the latest method registered on in the buffer and then
  off, saying so each time: run on the kit's hosted driver
  (`Editor.Test.hostedDriver`), with the test scheme, over the package and
  `table`, which registers the method `test`.

It is a list of sentences, each with whether it holds, the shape
`at-point-api`'s contract has, so that it needs nothing of an
implementation's test driver: a driver whose checks are of another type
turns each pair into one of its checks.
-/

namespace InputMethodsApiTest

open Editor
open Editor.Test

/-- The input method buffer 0 of `driver` has on, if any. -/
def activeOf (driver : TestDriver) : Option InputMethod.Active :=
  (driver.loop.state.buffer? ⟨0⟩).bind InputMethod.active?

/-- The checks of the contract over `package`, each with what must hold as
a sentence. -/
def contract (package : Package) : List (String × Bool) :=
  let registered := (Package.registered package).commands.map (·.name)
  let named :=
    InputMethodsApi.names.toList.map fun name =>
      (s!"`{package.name}` registers a command under `{name}`, a name `input-methods-api` declares",
        registered.contains name)
  let toggled :=
    (hostedDriver #[package, table]).map fun driver =>
      let on := hostedRan driver { command := InputMethodsApi.toggleName }
      (on, hostedRan on { command := InputMethodsApi.toggleName })
  named ++
    [(s!"`{package.name}`'s toggle turns the latest method registered, test, on in the buffer, saying `input method test on`",
        toggled.any fun (on, _) =>
          activeOf on == some { name := "test", short := "T" } &&
            echoOf on == some "input method test on"),
      (s!"`{package.name}`'s toggle then turns it off, saying `input method test off`, the buffer keeping Value.null",
        toggled.any fun (_, off) =>
          activeOf off == none && off.loop.state.value? ⟨0⟩ InputMethod.bufferLocal == some .null &&
            echoOf off == some "input method test off")]

end InputMethodsApiTest
