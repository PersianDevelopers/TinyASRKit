#!/bin/bash
# Builds tinyasr, at the commit this package was tested with, into Binaries/CTinyASR.xcframework.
#
#   scripts/build-engine.sh
#
# The result is in the repository, so only a change of engine needs this.
# Needs Xcode. Uses Rust 1.101.0 from RUSTUP_HOME and CARGO_HOME or from PATH if it is there; otherwise installs it
# inside .engine/, so nothing else on the Mac changes.
set -euo pipefail
cd "$(dirname "$0")/.."

COMMIT=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
REPOSITORY=https://github.com/dkaraush/tinyasr
RUST=1.101.0
TARGETS=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin)
export IPHONEOS_DEPLOYMENT_TARGET=17.0 MACOSX_DEPLOYMENT_TARGET=14.0

ROOT=$PWD
WORK=$ROOT/.engine
SOURCE=$WORK/tinyasr
mkdir -p "$WORK"

# --- Rust ---
[ -n "${CARGO_HOME:-}" ] && export PATH="$CARGO_HOME/bin:$PATH"
if [ "$(rustc --version 2>/dev/null | cut -d' ' -f2)" != "$RUST" ]; then
  export RUSTUP_HOME="$WORK/rustup" CARGO_HOME="$WORK/cargo" RUSTUP_TOOLCHAIN=$RUST
  export PATH="$CARGO_HOME/bin:$PATH"
  if [ ! -x "$CARGO_HOME/bin/rustup" ]; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o "$WORK/rustup-init.sh"
    sh "$WORK/rustup-init.sh" -y --no-modify-path --profile minimal --default-toolchain "$RUST"
  fi
fi
rustup target add "${TARGETS[@]}"

# --- Source: only the code, not the repository's models ---
if [ ! -d "$SOURCE/.git" ]; then
  git init -q "$SOURCE"
  git -C "$SOURCE" remote add origin "$REPOSITORY"
fi
git -C "$SOURCE" sparse-checkout set --no-cone /src/ /include/ /Cargo.toml /LICENSE
git -C "$SOURCE" fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git -C "$SOURCE" checkout -q --force --detach "$COMMIT"
[ "$(git -C "$SOURCE" rev-parse HEAD)" = "$COMMIT" ] || { echo "tinyasr is not at $COMMIT" >&2; exit 1; }
# Our changes: errors in the engine are caught instead of ending the app.
git -C "$SOURCE" apply "$ROOT/Engine/tinyasr.patch"
cp Engine/guarded.rs "$SOURCE/src/"

# --- Build ---
unset RUSTFLAGS
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$SOURCE=tinyasr"  # unlike RUSTFLAGS, allows spaces
libraries=()
rm -rf "$WORK/headers" "$WORK/CTinyASR.xcframework"
mkdir -p "$WORK/headers"
cp "$SOURCE/include/tinyasr.h" Engine/guarded.h "$WORK/headers/"
cat > "$WORK/headers/module.modulemap" <<'MAP'
module CTinyASR {
    header "tinyasr.h"
    header "guarded.h"
    export *
}
MAP
for target in "${TARGETS[@]}"; do
  (cd "$SOURCE" && cargo rustc --offline --release --features c-api --target "$target" --crate-type staticlib)
  library="$SOURCE/target/$target/release/libtinyasr.a"
  strip -S "$library"
  libraries+=(-library "$library" -headers "$WORK/headers")
done
xcodebuild -create-xcframework "${libraries[@]}" -output "$WORK/CTinyASR.xcframework"

# The library contains parts of Rust's own, whose licences must travel with it.
licences="$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html"
[ -f "$licences" ] || { echo "Rust's licence file is missing: $licences" >&2; exit 1; }

mkdir -p Binaries
rm -rf Binaries/CTinyASR.xcframework
mv "$WORK/CTinyASR.xcframework" Binaries/
cp "$licences" Binaries/Rust-standard-library-licences.html
cp "$SOURCE/LICENSE" Binaries/tinyasr-LICENSE.txt
echo "$COMMIT" > Binaries/tinyasr-commit.txt
echo "Built Binaries/CTinyASR.xcframework from tinyasr $COMMIT with the changes in Engine/"
