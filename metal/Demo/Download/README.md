# Native viewer without bundled reference material

This is the packaging target, **not a published binary**. It builds the same native Metal demo without carrying the reference's shader text, generated formation or camera code, presets, or noise file in the executable. The [ordinary local build](../README.md) is simpler for development. Do not redistribute that other build.

### What a viewer user needs

**Target for the first download: Apple silicon (arm64), macOS 13 or later.** This is not a universal binary. Intel support has not been built or verified.

You also need a local copy of the [original source at f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b) that you have the right to use. Keep the original `engine` and `examples` folders together and unmodified. The client does not grant rights to that material or fetch it for you.

1. Open the viewer. In **Choose Cloud Lab source**, select the folder *containing* `engine` and `examples`, not a file inside them.
2. The app checks the local files and starts the flight. If it can't verify them, it offers another folder or cancellation. It never silently switches to a different source.
3. Keep that folder in place. The next launch rechecks it. Moving or changing the folder reopens setup. After a successful choice, only its location is saved in the app's preferences.

The viewer does not need Xcode, Node, browser sign-in or a network connection at runtime. Compilation and release verification below are for maintainers.

### Prepare a local candidate

Use a fresh directory and the current macOS SDK. For the final local verification command, set `CLOUDLAB_REFERENCE` to the separately obtained original checkout:

```sh
export CLOUDLAB_REFERENCE="/absolute/path/to/the/original/cloud-lab"
node metal/Demo/Download/stage.mjs .parity/client
node metal/Demo/Download/audit.mjs .parity/client --source
mkdir .parity/client/modules
bash .parity/client/build.sh "$PWD/.parity/client/modules"
node metal/Demo/Download/audit.mjs .parity/client --app
".parity/client/Cloud Lab.app/Contents/MacOS/CloudLab" --verify "$CLOUDLAB_REFERENCE"
```

The build itself reads only this project's Swift sources, offline translation adapter and plist. It can run without the pinned reference. The last command separately checks a local reference directory and exercises the actual renderer and controls. Running with a missing or invalid directory must return an error, not run a placeholder demo. The output targets the build Mac’s CPU architecture. Before publishing, verify the `arm64` slice with `lipo -archs "Cloud Lab.app/Contents/MacOS/CloudLab"`.

Both audit commands are local and read-only. Run them on the original
staging folder, not on a signed or stapled copy. They do not launch the
program. The first checks the exact Swift, plist and build script against
an independently pinned manifest. A changed viewer requires a new source
review before updating that pin. The second checks the strict two-file
bundle, identical plist, thin arm64 macOS 13 executable, embedded local
translator, and the absence of 17 verbatim fingerprints from reference
files and generated inputs. Record the reported pre-signing digest.

These are **contamination checks, not proof of provenance**. Fingerprints
do not cover arbitrary conversions, compiled data, extended attributes or
extra content in an archive. Audit the build host, binary, archive and final
signed package separately. If the toolchain changes the expected layout,
stop and inspect the difference; do not bypass the check. For Mach-O header
definitions see Apple’s [loader.h](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h)
and [machine.h](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/machine.h).

Use a fresh local extraction of the pinned source for a normal first launch, not only the command-line verifier. With no previously saved location, confirm that cancelling the picker quits, an invalid folder cannot start rendering, and choosing the unmodified source opens the actual interactive flight. Quit and open again to check that it revalidates the remembered folder. Repeat these checks on the exact distribution build.

### Isolation and distribution boundary

- The reader opens only the two named subdirectories. Their full set of 13 filenames, lengths and SHA-256 digests must match. Unexpected entries (including hidden files), symlinks, hardlinks, non-regular files and nonlocal volumes are rejected. File bytes are copied from checked descriptors and then verified before interpretation.
- The adapter uses a fresh [JavaScriptCore](https://developer.apple.com/documentation/javascriptcore) context without a native bridge, DOM or network. Only the verified declarations, shader inputs and built-in adapter enter this context. The generated shader must match the developer build's SHA-256. Scene assembly asks for a lobe list only on a formation change; Swift and Metal handle ordinary frames.
- Nothing is written into the source folder. Local values, shader and noise stay in memory. The public package must exclude both source folders, the generated Swift and resource trees, reference captures, test inputs, build scripts and signing material.
- Audit the **actual** unsigned executable and package before release. Do not publish an unsigned test build. A direct download requires an authorized [Developer ID and hardened-runtime signing, notarization and Gatekeeper checks](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) on the exact package to be shipped. Recheck after signing and stapling; do not silently add exceptions to the hardened runtime.
