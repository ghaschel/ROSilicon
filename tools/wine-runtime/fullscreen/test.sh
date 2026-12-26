#!/usr/bin/env bash
# Compile the same geometry code that ships in winemac.so, without opening a
# window, running Wine, or requiring a Wine checkout.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
patches="$here/../../../Packaging/WineRuntime/patches"
work="$(mktemp -d "${TMPDIR:-/tmp}/rosilicon-fullscreen.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cd "$work"
# TMPDIR may be inside a checkout. Anchor git apply here so it cannot
# discover a parent repository and silently skip the header.
git init --quiet
git apply --include=dlls/winemac.drv/cocoa_fullscreen.h "$patches"/*.patch
xcrun clang -Wall -Wextra -Werror -I dlls/winemac.drv \
    "$here/test_fullscreen.c" -framework CoreGraphics -o test_fullscreen
./test_fullscreen
