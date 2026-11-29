import Editor
import TransientApi
open Editor

-- A config that defines a transient of its own through the interface
-- package `transient-api`, which the set's `transient-menu` implements: the
-- switch `- s`, the option `- o` and the suffix `x`, which runs config's
-- `transient-record`, a command that says the arguments it was handed. It
-- binds `<F2>` to the transient, the command `define` registers under its
-- name.

def testTransient : TransientApi.Transient :=
  { name := "test-transient", title := "Test transient"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- s", description := "A switch", argument := "--switch", kind := .switch },
              { key := "- o", description := "An option", argument := "--option=", kind := .option }]
          suffixes := #[{ key := "x", description := "Record", command := "transient-record" }] }] }

def setup : SetupM Unit := do
  TransientApi.define testTransient
  commandWith "transient-record" fun call =>
    message s!"recorded {(TransientApi.Chosen.ofCall call).arguments.toList}"
  bindKey "<F2>" "test-transient"
