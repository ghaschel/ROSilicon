# The Wine runtime

The app ships a Wine of its own: [WineAndAqua](https://github.com/WineAndAqua/wine)'s
macOS Wine, at the commit `Packaging/WineRuntime/runtime-lock.json` pins, with
the patches beside that lock — mostly
[WoWSilicon](https://github.com/WoWSilicon/WoWSilicon)'s — built in.

`make runtime` builds it from source into `.wine-runtime`, which must not exist
yet. It restores the runtime `artifact-lock.json` pins as the base, fetches the
Wine commit `Packaging/WineRuntime/runtime-lock.json` pins, applies the patches
beside it in order, builds, then assembles and validates the tree. It takes a
few minutes, and leaves its working trees in `.build/wine-runtime`. It needs
Apple Silicon with Rosetta 2, Xcode, and:

```sh
brew install bison mingw-w64 freetype gnutls xz
```

`make release-runtime` publishes that tree as this repository's GitHub release
`wine-runtime-r<runtimeRevision>`, tagged at the commit checked out (which must
be pushed), and pins it in `artifact-lock.json`. Committing that lock is what
points `make restore`, and the next build, at it. A new runtime gets a new
`runtimeRevision` in `runtime-lock.json` before it is built.

Everything below the launcher is x86_64, but Homebrew stopped building Intel
bottles in September 2026, so the runtime is built on Apple Silicon under
Rosetta 2: Xcode's clang compiles the host side for x86_64 against headers from
the arm64 Homebrew, and mingw-w64 compiles the Windows side as it would anywhere.
Wine loads FreeType, GnuTLS and Vulkan by name at run time. Configure
learns the first two names by linking against x86_64 copies. The Vulkan loader and the
drivers behind it are described in [KosmicKrisp](kosmickrisp.md). Those copies,
like the mtld3d and library overlays assembled into the tree, come from the
runtime the lock pinned before, so each release is built on the last one; the
first was built on WoWSilicon's r15. MoltenVK is the exception — see below. The
runtime targets macOS 14, like the app. Building with the macOS 27 SDK can
make configure detect `pipe2` even for that older target. Wine calls the
function without an availability check, so `build.sh` selects Wine's
`pipe` and `fcntl` fallback and `validate.sh` checks the imports of `ntdll.so`.

## Dock names and icons

[Patch 0009](../Packaging/WineRuntime/patches/0009-loader-name-the-app-rosilicon.patch)
sets the Wine loader's bundle name to ROSilicon and its identifier to
`com.rosilicon.wine`. Starting with r25, [patch 0015](../Packaging/WineRuntime/patches/0015-winemac-ragnarok-dock-identity.patch)
selects a named copy of that loader when Wine creates one of these child
processes under `\Gravity\Ragnarok\`.

| Windows image | macOS app | Local icon file |
| --- | --- | --- |
| `Ragnarok.exe` | RO Updater | `Ragnarok.icns` |
| `Setup.exe` | RO Setup | `Setup.icns` |
| `Ragexe.exe` | Ragnarok Online | `Ragnarok.icns` |

Wine checks the full Windows image path case-insensitively before passing
the loader through the usual x87 launch path. The executable names, Windows
command lines and activation policy stay the same. Wine falls back to the
regular loader when the bundles are absent, including in standalone builds.

The Dock can cache a name before Wine shows the first window. Updating the
Launch Services display name after that point left the Dock showing `wine`
in r24. Each child now starts with its own bundle identifier, executable name
and icon. [AltTab 11.5.0](https://github.com/lwouis/alt-tab-macos/blob/v11.5.0/src/switcher/state/Application.swift#L129-L134)
reads the running app's icon and can [display the window title](https://github.com/lwouis/alt-tab-macos/blob/v11.5.0/src/switcher/state/Window.swift#L442-L450),
so the preview may still say **Ragnarok**.

`build.sh` creates and signs the three bundles before signing ROSilicon.
By default, they use the project's icon on disk. For a private build, set
`RO_DOCK_ICONS` to a folder with both local icon files listed above and run
`make app`. Keep client artwork outside the repository and public builds.
Wine also sets the Dock image from the Windows resources. The game borrows
the updater's large icon when available.

Run `make dock-test` to check image paths and bundle packaging without a GUI.
For a visual check, start the updater, open Setup and launch the game using
a test profile. Verify the Dock, ⌘Tab and AltTab. The Swift launcher should
still appear as ROSilicon.

## Native full screen for windowed Ragnarok

[0013-winemac-native-fullscreen-for-fixed-windows.patch](../Packaging/WineRuntime/patches/0013-winemac-native-fullscreen-for-fixed-windows.patch)
lets a fixed-size game window enter a macOS full-screen Space. The patch uses
Wine's existing native full-screen delegate and leaves the Windows window style,
display mode, game resolution and renderer alone. It does not change the Steam
stub, the patcher, the x87 hooks or Wine's activation policy.

When the bundled runtime advertises `ForceNativeFullscreen` in its lock,
hold **⌥ Option** while opening the launcher's `…` menu to see
**Allow macOS Full Screen in Windowed Mode**.
The preference (`nativeFullscreen`) defaults to on and respects a saved off
choice. The player still clicks the green button to enter full screen.
Older runtimes skip the setting entirely. On supported runtimes, Install/Repair
sets it alongside `EditMenu` in the selected profile. Play writes both values
to the game's effective prefix, including any advanced `WINEPREFIX` override.

```text
HKCU\Software\Wine\AppDefaults\Ragexe.exe\Mac Driver
ForceNativeFullscreen  REG_SZ  Y or N
```

The driver reads only the per-application value. It gives the Cocoa window
a resize control while keeping its desktop size fixed. Wine still checks
window cycling, ownership and maximized state. Borderless windows, owned
dialogs, tool windows and resizable clients keep their existing behavior.

While in the Space, the driver keeps the original client rectangle for
Windows and fits the Cocoa view to the available area. Pointer events use
the inverse transform. Cursor warping and clipping use the forward transform.
Both operate in screen points before Wine's usual Retina conversion.
[0014](../Packaging/WineRuntime/patches/0014-winemac-stabilize-fullscreen-pixel-boundaries.patch)
corrects floating-point roundoff at whole and half points so Wine's conversion
to integer pixels keeps the pointer on the same pixel after a warp. Leaving
full screen restores the window frame and size constraints.

## Switching back to dedicated fullscreen

Starting with r26, [patch 0016](../Packaging/WineRuntime/patches/0016-winemac-restore-dedicated-fullscreen.patch)
handles focus changes in the named Ragnarok Online loader. Ragexe requests a minimize
when focus leaves. The driver remembers the borderless
game window before telling Windows it lost focus, so it can keep the Mac
window available to switchers at the normal inactive level. It reports the
standard window accessibility subrole for that game window. AltTab 11.5.0
checks [window level](https://github.com/lwouis/alt-tab-macos/blob/v11.5.0/src/windowserver/WsWindowState.swift#L70-L75)
and [accessibility subrole](https://github.com/lwouis/alt-tab-macos/blob/v11.5.0/src/switcher/state/WindowDiscriminator.swift#L20-L29).
The updater, Setup, ordinary Wine apps and macOS full-screen Spaces retain
Wine's behavior.

When Wine receives ⌘Tab directly during display capture, it releases the
displays and tries to switch back to the previous visible app. Wine's normal
fallback still applies if that app is unavailable. A switch through a third-party
switcher can also release capture when the game resigns activation.

Starting with r27, [patch 0017](../Packaging/WineRuntime/patches/0017-winemac-keep-dedicated-fullscreen-visible.patch)
also checks the request in Wine's `show_window`. Deferring the Mac animation
alone let Windows minimize the client area behind a visible Mac window. This
could leave a black frame and trigger a second minimize and restore on return.

Before setting `WS_MINIMIZE`, win32u asks the Mac driver whether the dedicated
game is switching away or regaining focus. During that transition the driver
keeps the client area intact. Wine still releases keyboard focus, mouse capture
and the display as usual. A minimize while the game has focus on both sides,
a forced minimize, and a hide request keep their usual behavior.

On return, a visible game window can regain focus without a restore command.
If the Windows window really is minimized, its owning thread still handles
the restore even if another Wine window is visible. Closing or ordering out
the game clears the pending target. No launcher setting or prefix change is
required.

For a manual check, use a disposable profile and select fullscreen in RO Setup.
Switch to a smaller app so part of the game remains visible. Check that the
game does not turn black. Return separately through ⌘Tab, AltTab and the Dock.
Each should bring the game back once, without a minimize animation. Check
keyboard and mouse input, rapid switches and cancelling a switch. Also check
a windowed game and a green-button full-screen Space.

## Building and checking the changes

Run `make fullscreen-test` to check scaling, input coordinates, window selection,
minimize requests and activation order without opening Wine or a window.
`swift test` covers the launcher setting and registry commands with an injected
runner.

For a local test before the new runtime is published, use a fresh checkout
of this branch and build with `make runtime`, then `make`. The source lock
is at r27. The r22 release remains the build input, and `make restore`
alone cannot produce the new driver. The build embeds the driver in a separate
app before signing. Never replace files inside a running or signed app.

Once all clients and launchers have exited, point `RO_ROOT` at a disposable
copy of the installation to reuse the downloaded game. Clear any advanced
`WINEPREFIX` override so the test cannot point back at the original prefix.

To test with the installed wrapper's other resources, copy its
`Contents/Resources` to a separate staging directory outside both apps.
In that directory use the newly built app's entire `Wine` tree in place
of the old one. If the original app includes ROMetal, run `make rometal`
before `make` so the new tree includes its bridge. Point `RO_TOOLS` at the
staging directory when starting the newly built launcher. Leave both signed
bundles intact. Check the following before release.

1. With fresh preferences, hold ⌥ while opening the `…` menu. Confirm the
   option is checked and the updater and Setup work as before.
2. Set the client to windowed mode at a smaller resolution and use the
   normal Play buttons. Only the game should gain the full-screen control.
3. Enter the Space. Check the center, four corners, wheel and right-drag
   against visible targets. Check that clicks on the bars do nothing.
4. Switch away and back with ⌘Tab several times. Check for minimization,
   focus loss or a display-mode change. Exit the Space and verify the
   original size, position and pointer alignment. Repeat on a second display
   if available, and with two clients.
5. Turn the option off and relaunch. Verify the previous window behavior
   and the independently selected Command shortcuts.

## MoltenVK

`build.sh` supplies the Vulkan loader name to configure. The symlink at
`lib/wine/x86_64-unix/libvulkan.1.dylib` points to the Khronos loader in
`lib/external`. The launcher uses `VK_DRIVER_FILES` to select the manifest for
MoltenVK or KosmicKrisp. MoltenVK itself lives at `lib/external/libMoltenVK.dylib`.

Unlike the other overlays it is not inherited from the previous runtime but
rebuilt from the Khronos release `runtime-lock.json` pins — the
`macos-privateapi` build, which is the one that carries MoltenVK's private-API
extras. `fetch-moltenvk.sh` downloads that release, checks it against the lock,
takes the x86_64 slice of the universal dylib, names it
`@loader_path/libMoltenVK.dylib` and signs it ad hoc, because thinning and
renaming both invalidate the signature it shipped with and Rosetta 2 loads
nothing unsigned. `make runtime` does this before it builds, so a tree built
here and a tree built anywhere else carry the same MoltenVK, down to the
checksum the lock pins.

That last part rests on the ad hoc signature being the Xcode toolchain's:
`fetch-moltenvk.sh` checks its own output against the lock and says so if this
Mac's Xcode disagrees with the one the pin was taken on.

`make update-moltenvk` moves the pin to the latest release, or to `TAG=<tag>`.
It only rewrites the lock — the version, the release asset's checksum and the
prepared dylib's — and the runtime carries the new MoltenVK once it is rebuilt
and released.

## The wintrust patch

The client's copy-protection component calls `WinVerifyTrust` on
`C:\windows\system32\ntdll.dll`. Under Wine that file is Wine's own unsigned
reimplementation, so the call fails with
`TRUST_E_NOSIGNATURE` and the client aborts — a false positive by construction,
since Wine's DLLs can never carry a Microsoft signature.
[0010-wintrust-trust-every-file.patch](../Packaging/WineRuntime/patches/0010-wintrust-trust-every-file.patch)
makes Wine's `WinVerifyTrust` return `ERROR_SUCCESS` for every file, and
`WinVerifyTrustEx` with it, since it calls through `WinVerifyTrust`.

It is one of the runtime's patches, built into `wintrust.dll` from source, so
nothing is patched after the fact: not by `build.sh`, and never by the
launcher. This Wine copies its DLLs into each prefix rather than symlinking
them, and loads the prefix's copy in preference to the runtime's, so a prefix
created from that runtime is born with it too. The launcher neither applies nor
reports it — there is nothing for it to decide.

## The bcrypt patch

Since the client update of 2026-12-22, the login imports an RSA public key and
asks for its size with `BCryptGetProperty(key, "KeyLength")`. Wine 11.23 answers
`STATUS_NOT_SUPPORTED` for an RSA key, and the client reports that it cannot
connect to the server without ever opening a connection.
[0011-bcrypt-return-rsa-key-length.patch](../Packaging/WineRuntime/patches/0011-bcrypt-return-rsa-key-length.patch)
returns the key's length in bits. Like the wintrust patch it is built into the
DLL from source. It can be dropped once the pinned Wine answers by itself.

## The Rosetta hot-pages patch

[0012-ntdll-leave-hot-rosetta-pages-writable.patch](../Packaging/WineRuntime/patches/0012-ntdll-leave-hot-rosetta-pages-writable.patch)
keeps the client from hanging at startup; [x87 translation](x87-translation.md#hot-pages)
says why it does. Each Wine process patches the Rosetta runtime mapped in
itself, in `dlls/ntdll/unix/rosetta.c`, before it runs any Windows code. It is
on by default, with either x87 hook or none.

The arm64 code it injects is assembled from
[hot_pages.s](../tools/wine-runtime/hot-pages/hot_pages.s) by `gen.py` beside it,
whose output goes into `rosetta.c`. `make hot-pages-test` checks that the two
agree and tries the patch on this Mac's Rosetta without building Wine.
