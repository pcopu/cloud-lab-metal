# Native Mac demo

The app is an example client, not a dependency of either library. It uses a CAMetalLayer and the renderer’s command queue. On macOS 14+ with a Swift 6 compiler it requests one frame of latency from the Metal display link. It follows the supplied presentation clock and presents the supplied drawable after committing the render commands. Earlier compilers keep the view display link on macOS 14+, and macOS 13 uses a timer. All paths allow two GPU submissions in flight. The scene stops issuing draws while occluded and, when paused, redraws on interaction. Normal playback never reads back the drawable.

## Build locally

From a clean Git clone on a Mac with a Metal GPU, macOS 13+, Swift 5.9+ and Node.js 20+. Obtain a separate local checkout of the [original reference at f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b). Point to its root, not an individual file:

```sh
export CLOUDLAB_REFERENCE="/absolute/path/to/the/original/cloud-lab"
npm ci --prefix metal/tools --ignore-scripts
node metal/Demo/stage.mjs .parity/desktop
bash .parity/desktop/build.sh
open ".parity/desktop/Cloud Lab.app"
```

Choose a fresh output directory for each build. The first step installs the pinned JavaScript parser; the generator checks the original source hashes. Staging inputs and the complete app are private local artifacts. The build script verifies file digests, compiles for the current Mac and runs the app's own `--verify` mode before you open it. That mode instantiates the controls and checks real Metal BGRA output, all flight presets and all render views without opening a window. It does not replace interactive testing. You may move the resulting app on **your own Mac**. It needs neither Node nor a network connection to run.

For SwiftPM development, prepare once with `node metal/tools/prepare.mjs` and run `swift run --package-path metal/Demo --scratch-path .parity/dev CloudLabDemo`. This uses the library products without combining their source. It does not install an app bundle.

The [same-device benchmark on port](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/Demo/Benchmark/README.md) measures browser and Metal frame cost separately from display cadence. The [standalone viewer target](Download/README.md) builds without packaging reference material and asks for verified local inputs on first launch.

## Play

| Control | Action |
| --- | --- |
| Space or Pause / Fly | Freeze or resume the wind and camera clock |
| C or Controls | Open the inspector; close it to return to the unobstructed scene |
| Drag, scroll | Turn or orbit the camera, then move forward or back |
| Shift + click or drag | Position the sun from the view ray |
| W A S D, Q / E | Move, descend or rise. Hold Shift to speed up |
| R / F | Reframe the current formation / resume an automatic path |
| Control + Command + F | Toggle full screen |

Start with **Flight** to load a complete scene, **Cloud** to change the formation, or **Light** to relight without changing the seed. Enter a 32-bit unsigned seed and press Return, or use **Next**. Choose **View** to inspect a stage. The **Air**, **Light** and **Inspect** tabs adjust the current scene. Click the sky to return keyboard focus after editing.

The default Auto setting follows the original example: quality 0 while moving, 2 while paused, no temporal accumulation and a one-megapixel rendering budget scaled to window shape. The library's history and still rendering remain available to other clients. **Reset** returns to Sun gate. No scenes or preferences are saved.
