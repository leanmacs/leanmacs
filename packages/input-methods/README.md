# input-methods

A default package: input methods the editor runs itself, after Emacs's
Quail. With a method on in a buffer, the keys typed in insert state (and
in the minibuffer) compose a run such as `\to`, shown as the preedit at the
cursor, and a key that ends it commits its translation, `→`. A commit is
typed text, so `.` repeats it and one `u` undoes the insert that holds it.

It implements the interface package
[`input-methods-api`](../input-methods-api/), which declares the extension
point a method is registered at (`InputMethodsApi.Method`) and the names of
its two commands. It registers no method: config or another package
registers one, for example

```lean
Extension.add
  ({ name := "test", short := "T", entries := #[{ keys := "\\to", translations := #["→"] }] } :
    InputMethodsApi.Method)
```

and `toggle-input-method` turns on in the buffer the method the table
chooses for it, else the latest method registered, or turns the buffer's
method off.

A buffer's method is also decided when its major mode is entered, by the
table at `InputMethodsApi.Activation`: each entry a scope, a major mode or
a language, and the method it turns on there, or none, the latest matching
entry deciding. The package registers a value at the core's hook
`Mode.Entered` that applies it, writing the buffer's `input-method` value
only while it was never set, so a toggle wins until the buffer is closed.
Config adds or removes entries:

```lean
inputMethodIn (.language "markdown") "lean"
noInputMethodIn (.language "lean")
```

A prompt (`/`, `?`, the ex line `:` and every other) starts with the
method of the buffer it was opened from, on or off, and a toggle in the
prompt lasts only while it is open.

A translation may hold the marker
`$CURSOR`: it is committed without it, and the cursor is left where it was
(`"⟨$CURSOR⟩"` commits `⟨⟩` with the cursor between the brackets). The
package [`lean-input`](../lean-input/) registers Lean's table this way. No key is bound to it. Its design record
is in [keymaps-and-modes.md](../../docs/design/keymaps-and-modes.md),
"Input methods".

## Its source, in reading order

1. [`lakefile.toml`](lakefile.toml): the Lake package `input-methods`. It
   requires the core, `editor-core`, by path (`../../lean`), and the
   interface package `input-methods-api` (`../input-methods-api`), declares
   the library `InputMethods`, the test library `InputMethodsTest` and the
   test driver `input-methods-test`, and turns every Lean linter on with
   warnings as errors.
2. [`InputMethods/EditorPackage.lean`](InputMethods/EditorPackage.lean): the
   entry module. It imports `InputMethods.Compiled`, and so the whole
   library and its interface, which is what config sees of the package.
3. [`InputMethods/Compiled.lean`](InputMethods/Compiled.lean): the `Package`
   value, `InputMethods.package`, named `input-methods`. Its `setup`
   registers the two commands, the mode line's segment `input-method` and
   the value at `Mode.Entered` that decides a buffer's method.
4. [`InputMethods.lean`](InputMethods.lean): the commands and the segment,
   over the core's API (`lean/Editor/InputMethod.lean`). The key command is
   a thin adapter: it reads the buffer's method and what it composes, makes
   one call into the engine, and hands the answer to the loop.
5. [`InputMethods/Quail.lean`](InputMethods/Quail.lean): the pure engine,
   with the rules it follows.

## Its tests

`lake test` runs `InputMethodsTest/Model.lean`: the engine's rules
(`quailChecks`), the commands and the segment on the kit's hosted driver
(`inputMethodsChecks`), and the package against `input-methods-api`'s
contract (`inputMethodsPackageChecks`). The headless fixture
[`tests/headless/quail-repeat`](tests/headless/quail-repeat/) runs the
package with evil, the Vim scheme, on the default set's harness: `.`
inserts `→` again, and one `u` removes it.
