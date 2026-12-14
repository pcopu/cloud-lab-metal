# Native Swift and Metal renderer

The Swift package contains two independent products: **CloudLabMetal** owns renderer state, textures, history and GPU submission; **CloudLabFlight** supplies camera paths and playback. The [Mac demo](Demo) consumes both. The libraries target macOS 13+ and iOS 16+; the app uses AppKit on macOS.

## Prepare and build

From the repository root, use Node.js 20+ and Swift 5.9+:

```sh
export CLOUDLAB_REFERENCE="/absolute/path/to/the/original/cloud-lab"
npm ci --prefix metal/tools --ignore-scripts
node metal/tools/prepare.mjs
swift build
```

The preparation step needs the separately obtained [upstream checkout at `f248776`](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b). Only the exact hash-pinned inputs under `engine` and `examples` are read. A missing or mixed reference stops the build preparation. Node and Acorn are build tools; the native package has no JavaScript runtime. The generated Swift, MSL and noise are private, ignored local inputs.

## Draw a frame

```swift
import CloudLabMetal
import Metal

// device and target are created and retained by the caller.
let renderer = try createCloudRenderer(device: device)
let state = scene(cloud: "cumulus", lighting: "gold", seed: 18)
let view = frame(state.cloud, Double(target.width) / Double(target.height))
try renderer.draw(state, camera: view, time: 0,
                  options: DrawOptions(accumulate: false), into: target)
```

Use one serial context per renderer and a same-device, single-sample linear `rgba8Unorm` or `bgra8Unorm` target. The lens already encodes display RGB; do not use an sRGB target. Keep the target alive through GPU completion. To present onscreen, attach the drawable in the draw closure; the renderer commits the command buffer after the closure returns. See [the demo’s render loop](Demo/Sources/Sky.swift). Wait only when actually reading results, not on the UI thread.

The renderer stages formation, density, light, tracing, history and the final lens on Metal. It preserves the original mirrored sampling for the two deck families, and uses conservative empty-space bounds only for eligible draws. The general path keeps stills, accumulated history and inspection modes available.

The [`port` branch](https://github.com/pcopu/cloud-lab-metal/tree/port) preserves the original reference and validation suite. See its [parity notes](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/PARITY.md) and [benchmark results](https://github.com/pcopu/cloud-lab-metal/blob/port/metal/Demo/Benchmark/RESULTS.md), which distinguish measured GPU results from full cross-API parity.
