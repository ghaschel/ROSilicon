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

Wine's Mac driver titles its application menu — and the Hide and Quit items in
it — after the `CFBundleName` of the Info.plist embedded in its loader.
[0009-loader-name-the-app-rosilicon.patch](../Packaging/WineRuntime/patches/0009-loader-name-the-app-rosilicon.patch)
makes that ROSilicon (`com.rosilicon.wine`), and `validate.sh` refuses a tree
without it. The process itself is still `wine` to macOS, as it always was.

## Native full screen for windowed Ragnarok

[0013-winemac-native-fullscreen-for-fixed-windows.patch](../Packaging/WineRuntime/patches/0013-winemac-native-fullscreen-for-fixed-windows.patch)
lets a fixed-size game window enter a macOS full-screen Space. The patch uses
Wine's existing native full-screen delegate and leaves the Windows window style,
display mode, game resolution and renderer alone. It does not change the Steam
stub, the patcher, the x87 hooks or Wine's activation policy.

The launcher offers **Allow macOS Full Screen in Windowed Mode** under ⌥
when the bundled runtime advertises `ForceNativeFullscreen` in its lock.
The preference (`nativeFullscreen`) is off by default. Until the player makes
a choice, the launcher leaves the value alone. Once chosen, Install/Repair sets
it alongside `EditMenu` in the selected profile. Play writes both values to the
game's effective prefix, including any advanced `WINEPREFIX` override.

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

### Building and checking the change

Run `make fullscreen-test` to check the geometry used by the patch without
opening Wine or a window. `swift test` covers the launcher setting and registry
commands with an injected runner.

For a local test before the new runtime is published, use a fresh checkout
of this branch and build with `make runtime`, then `make`. The source lock
advances to r23. The r22 release remains the build input, and `make restore`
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

1. Leave the option off. Confirm the updater and Setup work as before.
2. Set the client to windowed mode at a smaller resolution. Turn on the
   option and use the normal Play buttons. Only the game should gain the
   full-screen control.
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
