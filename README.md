# Cloud Lab Metal

A native Swift and Metal rewrite of [Lovis Odin’s Cloud Lab](https://github.com/lovisdotio/cloud-lab). Fly through sunlit clouds, move the light, switch formations, or inspect a slice of the density field. The Mac app, camera library and renderer are separate; ordinary frames run on Metal, not WebGL.

Thanks to Lovis Odin for the original cloud renderer and the visual experience this port follows.

## Performance vs. WebGL 2

On the same **Apple M2** at **1,283 × 779**, the native Metal renderer ran the matched Sun gate flight at **91.28 and 91.69 FPS**, versus **53.76 and 53.95 FPS** in WebKit WebGL 2. That is about **70% more throughput** in both run orders. This is serial offscreen frame timing, not display FPS or a claim for every scene.

A [separate eight-family replay](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/Demo/Benchmark/RESULTS.md#eight-families-against-webgl-2-on-the-same-m2) improved aggregate throughput **33.6% and 50.4%**; the two mirrored families did not beat WebGL consistently. See the [matched Sun gate measurements](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/Demo/Benchmark/RESULTS.md#entry-production-replay-at-715c313) for the full conditions and timings.

## Run the Mac app

**No signed DMG is published yet.** Build a local app on a Metal-capable Mac with macOS 13+, Xcode or Command Line Tools with Swift 5.9+, Git, and Node.js 20+ with npm.

Get a separate local checkout of [the original at `f248776`](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b) that you have the right to use. The checkout must contain its unmodified `engine` and `examples` directories. This repository checks the required files byte for byte; it does not download them.

```sh
git clone https://github.com/pcopu/cloud-lab-metal.git
cd cloud-lab-metal
export CLOUDLAB_REFERENCE="/absolute/path/to/the/original/cloud-lab"
npm ci --prefix metal/tools --ignore-scripts
node metal/Demo/stage.mjs .parity/desktop
bash .parity/desktop/build.sh
open ".parity/desktop/Cloud Lab.app"
```

Press **Space** to pause, **C** for controls, and **WASD** to fly. Drag to look, scroll to move, or **Shift-click** to aim the sunlight. See the [demo guide](metal/Demo/README.md) for all controls.

## Use it from Swift

After setting `CLOUDLAB_REFERENCE` and installing the build tools above:

```sh
node metal/tools/prepare.mjs
swift build
```

The Swift package exposes **CloudLabMetal** and **CloudLabFlight** (macOS 13+ or iOS 16+). The windowed demo is macOS only. See the [renderer API and build notes](metal/README.md).

## Source and project history

- **`main`** is the native renderer, native Mac app, and the tools needed to build them.
- **[`port`](https://github.com/pcopu/cloud-lab-metal/tree/port)** is the exact pre-cleanup snapshot, with the same native code plus the original WebGL reference, [port plan](https://github.com/pcopu/cloud-lab-metal/blob/port/METAL-PORT-PLAN.md), [parity harness](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/README.md) and [benchmark results](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/Demo/Benchmark/RESULTS.md).

The upstream [license proposal](https://github.com/lovisdotio/cloud-lab/pull/2) is not a license grant. The private local app and its generated shader, noise, formations and camera inputs are not distributed here. The separate [source-input viewer](metal/Demo/Download/README.md) is designed for a future signed download that asks users for their own local reference folder.
