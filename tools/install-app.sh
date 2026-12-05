#!/usr/bin/env bash
# Install the built app: `mise run install`
# (docs/dev-practices/on-demand-checks.md, "Installing the app").
#
# `mise run app` runs first (the task depends on it), so the bundle is
# built. This script then:
#
# 1. refuses unless this is macOS on arm64, as the bundle is;
# 2. before anything is replaced, builds acp's and lsp's libraries
#    from this checkout with the developer's Cargo (`cargo build --release
#    --locked --lib -p acp-service`, and `-p lsp-service`, the same commands
#    as the `.cargo` form of each package's `editorLibrary` target,
#    packages/acp/lakefile.lean and packages/lsp/lakefile.lean) and places
#    each in its package's `lib/` (gitignored): copied beside it and renamed
#    over it, so the file is a new one, as the core's `stageLibrary` makes
#    it. No Cargo, or a failed build, exits 1 with the app and the config
#    unchanged;
# 3. replaces `$apps/Leanmacs.app` with the built bundle (`ditto`) and
#    verifies the installed copy with `codesign --verify --strict --deep`.
#    `$apps` is `/Applications`, or `$LEANMACS_APPLICATIONS` (for testing on
#    a scratch prefix only);
# 4. installs the default config `config/default`, a starter `SPC` map, its
#    root `init.lean` and the files under `Config/`, to `$cfg`,
#    `$HOME/.config/leanmacs` or `$LEANMACS_CONFIG_DIR` (for testing on a
#    scratch prefix only), only when that directory does not exist; when
#    it does, it only says where the default config is, so an existing
#    config is never touched;
# 5. adds the opt-in packages, the agent packages `agents-api` and `acp`
#    and the language-session packages `lsp-api` and `lsp`, by this
#    checkout's paths, to the config's `lakefile.toml`, in that order,
#    skipping any already there, so an existing config without them gains
#    them and running the install again changes nothing. Each is placed as
#    `:package-install` places a package: just ahead of the first require
#    whose name it itself requires (read from its own `lake-manifest.json`),
#    else after the last require, `editor-core` always last. So `acp` goes
#    ahead of `agents-api` and `lsp` ahead of `lsp-api`, and a set that
#    already holds a package requiring `agents-api` keeps that package ahead
#    of them. The placement is the installed editor's own: the script runs
#    its `require-package` mode for each (lean/Editor/PackageSet/Installer.lean,
#    lean/Editor/Executable.lean), which refuses, and so stops the install,
#    on a lakefile it cannot read. With no lakefile (a fresh default config has none) it
#    writes the one the editor would generate
#    (`lean/Editor/Config/LakePackage.lean`) with the four added, and the
#    editor still writes `lean-toolchain` itself. A `lakefile.lean` is never
#    edited, as the editor's package commands never edit one: the script
#    prints a note saying to require the four by hand, and the install
#    still succeeds.
#    `default-set` and `editor-core` stay at the bundle, since the installed
#    app refuses any other core. The editor's next `:reload` builds the set
#    with acp's and lsp's libraries from their `lib/` and runs no Cargo
#    (each package's `editorLibrary` takes the library already built for a
#    set outside the repository: `acpLibraryForm` and `acpInRepository` in
#    acp's lakefile, `lspLibraryForm` and `lspInRepository` in lsp's). After
#    updating the checkout, run the install again, so the core, acp's and
#    lsp's Lean, read from the checkout at `:reload`, and their libraries
#    agree (docs/packages/installing-packages.md);
# 6. deletes the `Leanmacs.app.backup-*` and `leanmacs.backup-*` directories
#    the earlier install script left beside them.
#
# It keeps no backups: the app is rebuilt from any commit with `mise run app`.
# It uses no `sudo`, and opens or registers nothing; it runs only the
# installed editor's `require-package` mode.
#
# `$1` is the default package set's directory, `packages/`, whose build
# directory holds the bundle. The script takes no flags. There is no opt-out
# of the agent or language-session packages: their only extra tool is
# Cargo, and `install` depends on `mise run app`, which already runs Cargo. `--agents`, which
# once opted in, is refused with a note that acp is now always installed.
set -euo pipefail

for arg in "${@:2}"; do
  case "$arg" in
    --agents)
      echo "install: --agents is gone: acp support (agents-api and acp) is now always installed; run \`mise run install\` with no flags" >&2
      exit 2
      ;;
    *)
      echo "install: unknown argument $arg (install takes no flags)" >&2
      exit 2
      ;;
  esac
done

if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
  echo "install: the app bundle is macOS on arm64 only (this is $(uname -s) $(uname -m))" >&2
  exit 2
fi

set_dir=$(cd "$1" && pwd)
repo=$(cd "$set_dir/.." && pwd)
built="$set_dir/.lake/build/Leanmacs.app"
apps=${LEANMACS_APPLICATIONS:-/Applications}
app="$apps/Leanmacs.app"
cfg=${LEANMACS_CONFIG_DIR:-$HOME/.config/leanmacs}
default="$repo/config/default"

if [ ! -d "$built" ]; then
  echo "install: no bundle at $built: run \`mise run app\`" >&2
  exit 1
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "install: building acp's and lsp's libraries needs Cargo, which is not on PATH: install it with rustup (https://rustup.rs)" >&2
  exit 1
fi

# Builds the crate `$1` with the same command as the `.cargo` form of the
# package `$2`'s `editorLibrary` target (packages/$2/lakefile.lean), and
# places its library, `$3`, in the package's `lib/`: copied beside it and
# renamed over it. `set -e` exits on a failed build.
build_library() {
  cargo build --release --locked --lib -p "$1" --manifest-path "$repo/Cargo.toml" --target-dir "$repo/target"
  lib="$repo/packages/$2/lib"
  mkdir -p "$lib"
  cp "$repo/target/release/$3" "$lib/$3.new"
  mv "$lib/$3.new" "$lib/$3"
  echo "install: built $2's library from this checkout into $lib"
}

build_library acp-service acp libacp_service.dylib
build_library lsp-service lsp liblsp_service.dylib

rm -rf "$app"
ditto "$built" "$app"
codesign --verify --strict --deep "$app"
echo "install: installed $app ($(git -C "$repo" describe --always --dirty)), signature verified"

if [ ! -e "$cfg" ]; then
  mkdir -p "$cfg"
  # The whole tree: the root, `init.lean`, and the files under `Config/`.
  cp -R "$default"/. "$cfg/"
  echo "install: no config found; installed the default config in $cfg (SPC f f finds a file)"
else
  echo "install: kept the config in $cfg as it is; the default config is in $default"
fi

lakefile="$cfg/lakefile.toml"
if [ -e "$cfg/lakefile.lean" ]; then
  echo "install: $cfg/lakefile.lean is a program and is never edited; to use acp and lsp, require agents-api, acp, lsp-api and lsp from $repo/packages in it by hand"
else
  if [ ! -e "$lakefile" ]; then
    # The lakefile the editor generates for the app's set and core.
    cat >"$lakefile" <<EOF
name = "config"

[[require]]
name = "default-set"
path = "$app/Contents/Resources/lean/set"

[[require]]
name = "editor-core"
path = "$app/Contents/Resources/lean/lean"

[[lean_lib]]
name = "Config"
globs = ["Config.+"]
EOF
    echo "install: wrote $lakefile, the lakefile the editor would generate"
  fi
  # Placed as `:package-install` places a package, by the installed
  # editor's own edit (`require-package`, lean/Editor/PackageSet/Installer.lean);
  # `set -e` stops on its refusal.
  for pkg in agents-api acp lsp-api lsp; do
    line=$("$app/Contents/MacOS/editor" require-package "$cfg" "$app/Contents/Resources/lean/lean" "$pkg" "$repo/packages/$pkg")
    echo "install: $line"
  done
  echo "install: :reload in the editor builds the set with acp's and lsp's libraries, built now from this checkout, and runs no Cargo; after updating the checkout, run \`mise run install\` again"
fi

for old in "$apps"/Leanmacs.app.backup-* "$cfg".backup-*; do
  [ -e "$old" ] || continue
  rm -rf "$old"
  echo "install: removed $old"
done
