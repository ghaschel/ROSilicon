#!/usr/bin/env bash
# Compile the same geometry code that ships in winemac.so, without opening a
# window, running Wine, or requiring a Wine checkout.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
patch="$here/../../../Packaging/WineRuntime/patches/0013-winemac-native-fullscreen-for-fixed-windows.patch"
work="$(mktemp -d "${TMPDIR:-/tmp}/rosilicon-fullscreen.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cd "$work"
git apply --include=dlls/winemac.drv/cocoa_fullscreen.h "$patch"
xcrun clang -Wall -Wextra -Werror -I dlls/winemac.drv \
    "$here/test_fullscreen.c" -framework CoreGraphics -o test_fullscreen
./test_fullscreen
