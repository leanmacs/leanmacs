import Editor.Executable
import ModelTest.Check

/-!
# Model tests: `Editor/Executable.lean`

The model tests of `Editor/Executable.lean`: `executableModeChecks`. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The checks of the executable's top-level dispatch
(`Editor/Executable.lean`): which mode a command line selects. -/
def executableModeChecks : List Check :=
  [{  name := "no arguments select the window mode, with an empty command line"
      run := pure (Executable.mode [] == .window {} []) },
    { name := "demo selects the demonstration"
      run := pure (Executable.mode ["demo"] == .demo) },
    { name :=
        "any command line but demo, headless and window-check is the window mode's, a file or an option alike"
      run :=
        pure
          (Executable.mode ["notes.txt"] == .window {} ["notes.txt"] &&
            Executable.mode ["--no-ime"] == .window {} ["--no-ime"] &&
            Executable.mode ["demo", "x"] == .window {} ["demo", "x"] &&
            Executable.mode ["headless", "/c", "/t"] == .headless {} ["/c", "/t"] &&
            Executable.mode ["window-check", "--no-ime"] == .windowCheck ["--no-ime"]) },
    { name := "--version alone selects the version, and with anything else is the window mode's"
      run :=
        pure
          (Executable.mode ["--version"] == .version &&
            Executable.mode ["--version", "x"] == .window {} ["--version", "x"] &&
            Executable.mode ["x", "--version"] == .window {} ["x", "--version"]) },
    { name :=
        "the launch flags before --version, headless, --probe and a window command line are stripped, and the launch is carried"
      run :=
        let flags :=
          ["--launched-by", "/A.app/Contents/MacOS/leanmacs", "--shipped", "/A.app/editor"]
        let launch : Restart.Launch :=
          { launchedBy := some "/A.app/Contents/MacOS/leanmacs", shipped := some "/A.app/editor" }
        pure
          (Executable.mode (flags ++ ["--version"]) == .version &&
            Executable.mode (flags ++ ["headless", "/c", "/t"]) == .headless launch ["/c", "/t"] &&
            Executable.mode (flags ++ ["--probe"]) == .probe launch &&
            Executable.mode (flags ++ ["--restore", "/s/session-2.json", "f.txt"]) ==
              .window { launch with restore := some "/s/session-2.json" } ["f.txt"]) },
    { name := "--probe alone selects the probe, and with anything else is the window mode's"
      run :=
        pure
          (Executable.mode ["--probe"] == .probe {} &&
            Executable.mode ["--probe", "x"] == .window {} ["--probe", "x"] &&
            Executable.mode ["x", "--probe"] == .window {} ["x", "--probe"]) },
    { name :=
        "require-package with exactly a config directory, a core directory, a name and a package directory selects the install script's mode, after the launch flags too; with fewer or more it is the window mode's"
      run :=
        let flags := ["--launched-by", "/A.app/Contents/MacOS/leanmacs"]
        pure
          (Executable.mode ["require-package", "/c", "/core", "acp", "/r/acp"] ==
              .requirePackage "/c" "/core" "acp" "/r/acp" &&
            Executable.mode (flags ++ ["require-package", "/c", "/core", "acp", "/r/acp"]) ==
              .requirePackage "/c" "/core" "acp" "/r/acp" &&
            Executable.mode ["require-package", "/c", "/core", "acp"] ==
              .window {} ["require-package", "/c", "/core", "acp"] &&
            Executable.mode ["require-package", "/c", "/core", "acp", "/r/acp", "x"] ==
              .window {} ["require-package", "/c", "/core", "acp", "/r/acp", "x"] &&
            !(Executable.Mode.requirePackage "/c" "/core" "acp" "/r/acp").needsScheme) },
    { name :=
        "the headless mode, the window mode and the probe need an input scheme; the demonstration, the version and the keyboard check do not"
      run :=
        pure
          ((Executable.Mode.headless {} []).needsScheme &&
            (Executable.Mode.window {} []).needsScheme &&
            (Executable.Mode.probe {}).needsScheme &&
            !Executable.Mode.demo.needsScheme &&
            !Executable.Mode.version.needsScheme &&
            !(Executable.Mode.windowCheck []).needsScheme) }]

end ModelTest
