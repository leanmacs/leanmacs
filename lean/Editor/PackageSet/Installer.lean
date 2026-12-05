import Editor.Config.Lakefile.Toml
import Editor.PackageSet.Edit

/-!
# The install script's edit of a config's lakefile

`mise run install` (`tools/install-app.sh`) adds the agents and
language-session packages to the user's config by running the installed
editor's `require-package` mode (`Editor/Executable.lean`), which is
`requirePackage`. It makes the edit `:package-install` makes
(`installEdit`, `Editor/PackageSet/Edit.lean`, "The edits"), so the script
places a package as the command does, ahead of the first require whose
name the package itself requires, read from its own
`lake-manifest.json`, else after the last, the core's require last. The
decision is the core's, and the script only calls it.

An IO adapter over the real filesystem: it reads `<config>/lakefile.toml`
with Lake's TOML loader (`Config.Lakefile.Toml.requireEntries`) and the
package's `<directory>/lake-manifest.json` if there is one, a relative
directory taken against the config directory, as `:package-install` and
Lake take it (`Require.ownManifestPath?`). A name already
required is left as it is and said (`<lakefile> already requires
<name>`). Otherwise the edited text is written beside the lakefile and
renamed over it, and said (`<lakefile> now requires <name> from
<directory>`). Any failure is one line, and nothing is written. It never
creates a lakefile and never reads a `lakefile.lean`: the script keeps
those cases. Pinned on real files in temporary directories by
`ConfigTest.packageSetInstallerChecks`.
-/

namespace Editor.PackageSet

/-- Requires the package `name` from the directory `directory` in the
lakefile of the config directory `config`, the core's require by the
directory `core` last (the module docs): what was done, or why nothing
was, in one line. -/
def requirePackage (config core name directory : String) : IO (Except String String) := do
  let lakefile := s!"{config}/lakefile.toml"
  let oneLine (text : String) : String :=
    " ".intercalate ((text.splitOn "\n").map (·.trimAscii.toString) |>.filter (!·.isEmpty))
  try
    let text ← IO.FS.readFile lakefile
    let required ←
      match ← Config.Lakefile.Toml.requireEntries text with
      | .ok required =>
        pure required
      | .error how =>
        return .error s!"{lakefile} cannot be read: {oneLine how}"
    if required.any (·.name == name) then
      return .ok s!"{lakefile} already requires {name}"
    let require : Require := { name, source := .path directory }
    -- Read where `:package-install` reads it: a relative directory against
    -- the config directory, as Lake resolves the path written.
    let manifest ←
      match require.ownManifestPath? config with
      | some path =>
        if ← System.FilePath.pathExists path then
          pure (some (← IO.FS.readFile path))
        else
          pure none
      | none =>
        pure none
    match installEdit config (some core) text required require manifest with
    | .error why =>
      return .error s!"{lakefile} cannot require {name}: {why}"
    | .ok edited =>
      let temporary := lakefile ++ ".leanmacs-edit"
      IO.FS.writeFile temporary edited
      IO.FS.rename temporary lakefile
      return .ok s!"{lakefile} now requires {name} from {directory}"
  catch error =>
    return .error (oneLine (toString error))

end Editor.PackageSet
