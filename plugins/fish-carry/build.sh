#!/usr/bin/env bash
# Builds fish-carry.asi on Linux exactly the way the GitHub build does.
# Needs: git, cmake, g++, and g++-mingw-w64-x86-64-posix.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
pin="$(grep -v '^#' "$here/VISE_PIN" | tr -d '[:space:]')"
vise="${VISE_ROOT:-$here/build/vise}"

if [ ! -f "$vise/sdk/include/vise.h" ]; then
    mkdir -p "$vise"
    git -C "$vise" init -q
    git -C "$vise" remote add origin https://github.com/letilav0/VISE
    git -C "$vise" fetch -q --depth 1 origin "$pin"
    git -C "$vise" checkout -q FETCH_HEAD
fi
if [ -d "$vise/.git" ] && [ "$(git -C "$vise" rev-parse HEAD)" != "$pin" ]; then
    echo "VISE checkout at $vise is not at the pinned revision $pin" >&2
    exit 1
fi

python3 "$here/gen_species.py"

cmake -S "$here" -B "$here/build/test" -DVISE_ROOT="$vise" >/dev/null
cmake --build "$here/build/test" >/dev/null
"$here/build/test/carry_test"

cmake -S "$here" -B "$here/build/win64" -DVISE_ROOT="$vise" \
    -DCMAKE_TOOLCHAIN_FILE="$here/cmake/mingw-w64-x86_64.cmake" >/dev/null
cmake --build "$here/build/win64" >/dev/null

cd "$here/build/win64"
sha256sum fish-carry.asi | tee fish-carry.asi.sha256
