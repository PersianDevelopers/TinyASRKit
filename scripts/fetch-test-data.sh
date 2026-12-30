#!/bin/bash
# Puts the models the tests use into TestData/, and checks that they are the expected files (about 145 MB).
set -euo pipefail
cd "$(dirname "$0")/.."

COMMIT=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
BASE=https://raw.githubusercontent.com/dkaraush/tinyasr/$COMMIT/models
mkdir -p TestData

matches() { [ -f "$1" ] && [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ]; }

fetch() {
  local hash=$1 name=$2 file=TestData/$2
  if ! matches "$file" "$hash"; then
    curl --proto '=https' -fsSL --retry 3 "$BASE/$name.gz" -o "$file.gz"
    gunzip -c "$file.gz" > "$file.part"
    rm "$file.gz"
    matches "$file.part" "$hash" || { echo "$name: wrong hash, not used" >&2; rm "$file.part"; exit 1; }
    mv "$file.part" "$file"
  fi
  echo "$name OK"
}

fetch e368b3d48c6cf6d33f7b601eda3eed32c29240ac84ee03950daedcc41e4f9eb3 bg-sr-hr-bs-sl-mk.tzf
fetch 93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3 en-es-it-pt.tzf
fetch 597b4283e5d0656afa6442e6e01d080370b4706e089fc518c429cc75a971d2df ka-hy.tzf
fetch e1e95c3cee91f2c3f812ef772588260b91312858924b791976af831baa1604be nl-sv-no-da-is-af.tzf
fetch f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31 silero_vad.onnx
