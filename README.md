# Cloud Lab Metal

A native Swift renderer for volumetric clouds on Apple GPUs. Fly through a sunlit cumulus, turn the light across its rim, or inspect a section of the density field. The [macOS demo](metal/Demo) and [camera driver](metal/Flight) use the [Metal library](metal/CloudLabMetal); the renderer has no window, browser or JavaScript runtime dependency.

### Run the Mac demo

Use a Metal-capable Mac with macOS 13+, Xcode or Command Line Tools with Swift 5.9+, Git and Node.js 20+ with npm. Start from a clean checkout. This builds a **local** app, not a signed installer.

```sh
git clone https://github.com/pcopu/cloud-lab-metal.git
cd cloud-lab-metal
npm ci --prefix metal/tools --ignore-scripts
node metal/Demo/stage.mjs .parity/desktop
bash .parity/desktop/build.sh
open ".parity/desktop/Cloud Lab.app"
```

The first launch starts the Sun gate flight. **Space** pauses or resumes. Press **C** for six flights, eight cloud families, seven lights, seven render views, seed controls and live settings. Drag to look, scroll to move, hold **Shift** and click to place the sun. Use **WASD** to fly, **Q/E** for height, **Shift** for speed, **R** to reframe and **F** to follow. Reduce Motion starts the scene paused. See [the demo guide](metal/Demo/README.md) for details.

### Use the library

From the checkout, run `npm ci --prefix metal/tools --ignore-scripts` and `node metal/tools/prepare.mjs` once, then `swift build --product CloudLabCheck`. The Swift package exposes **CloudLabMetal** and **CloudLabFlight** separately. Target macOS 13+ or iOS 16+. The desktop app is a separate consumer, not an iOS host.

```swift
import CloudLabMetal
import Metal
import QuartzCore

// Once, for the device that owns the CAMetalLayer:
let renderer = try createCloudRenderer(device: device)
let state = Scene(cloud: "cumulus", lighting: "gold", seed: 18)
let moving = DrawOptions(quality: 0, accumulate: false) // Same as the playing demo.

// For each drawable. Omit the camera to frame for the actual pixel aspect.
@MainActor func render(_ drawable: CAMetalDrawable, seconds: Double) throws {
    try renderer.draw(state, time: seconds, options: moving, into: drawable.texture) { command in
        command.present(drawable)
    }
}
```

Use a linear `bgra8Unorm` or `rgba8Unorm` target. Keep calls on one serial context. The renderer commits the command after the closure returns. Do not commit it yourself or wait on the UI thread. The [demo view](metal/Demo/Sources/Sky.swift) shows how to bound in-flight work and release the renderer at teardown.

[API, build and verification instructions](metal/README.md) · [Measured results and open differences](metal/PARITY.md) · [Apple M2 timing](metal/Demo/Benchmark/RESULTS.md).

### Reference and rights

This is a port of [Lovis Odin’s Cloud Lab](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b). The retained WebGL 2 source is the pinned reference for [the port](METAL-PORT-PLAN.md), not the demo's rendering backend. The [original README](https://github.com/lovisdotio/cloud-lab/blob/f248776f42401642afb877dee238faee870b957b/README.md) documents that reference.

The upstream [license proposal](https://github.com/lovisdotio/cloud-lab/pull/2) is not a license grant. The generated shader, noise, formation recipes, authored camera data and app containing them stay local. No redistribution rights for those materials are implied here.
