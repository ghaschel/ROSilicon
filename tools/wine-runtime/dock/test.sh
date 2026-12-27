#!/usr/bin/env bash
# Test the actual Wine patch without starting Wine or registering a Dock tile.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
patches="$here/../../../Packaging/WineRuntime/patches"
work="$(mktemp -d "${TMPDIR:-/tmp}/rosilicon-dock.XXXXXX")"
trap 'rm -r "$work"' EXIT
cd "$work"
git init --quiet
git apply --include=include/wine/rosilicon_dock.h "$patches"/*.patch
xcrun clang -Wall -Wextra -Werror -I include/wine "$here/test_dock.c" -o test_dock
./test_dock

# Package a harmless executable as if it were the Wine loader. No game files
# or GUI launches are needed to verify the bundle names and icon selection.
resources="$work/Example App.app/Contents/Resources"
root="$resources/Wine/lib/wine/x86_64-unix"
mkdir -p "$root" icons
cp test_dock "$root/wine"
printf 'updater' > icons/Ragnarok.icns
printf 'setup' > icons/Setup.icns
RO_DOCK_ICONS="$work/icons" "$here/bundle.sh" "$resources" 1.0
for name in "RO Updater" "RO Setup" "Ragnarok Online"; do
    contents="$root/$name.app/Contents"
    [[ -x "$contents/MacOS/$name" ]]
    for key in CFBundleName CFBundleDisplayName CFBundleExecutable; do
        [[ "$(plutil -extract "$key" raw "$contents/Info.plist")" == "$name" ]]
    done
    icon=Ragnarok
    if [[ "$name" == "RO Setup" ]]; then icon=Setup; fi
    cmp "icons/$icon.icns" "$contents/Resources/AppIcon.icns"
done
echo "Named app bundles and icon resources passed."
