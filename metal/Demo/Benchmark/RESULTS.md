# Apple M2 render-cost comparison

**The specialized trace processed 60.77 frames/s offscreen, versus 53.61 for WebGL 2 and 52.61 for generic Metal.** That is 13.4% more throughput than WebGL on this workload. It is **not** a measurement of frames presented to the screen. Even the faster Metal path spent more than 16.67 ms on 144 of its 216 measured frames. A locked or sleeping screen produces no valid visible score.

## Same workload, both orders

Apple M2, macOS 26.7.3, Apple Swift 6.4.2, optimized native build. The browser arm is an isolated WebKit process using the pinned WebGL 2 implementation. Metal and WebGL each draw to a 1283×779 buffer and synchronously read one pixel before the next submission. Timings include this drain. WebKit's clock is coarser; its GPU timestamps were unavailable. No change to the camera, output size, sample count, noise, light, history policy or quality between runs.

Each process draws four cold/interaction frames, 12 warmup frames, and 108 timed frames. The timed portion uses three equal segments of the same Sun gate flight, beginning at 0, 4 and 12 seconds. Overall FPS is frames divided by summed time. Median FPS uses the reciprocal of the median frame time. Room for improvement is greatest at the start of the flight: the faster Metal path averaged only 52.33 and 52.24 frames/s in that segment.

| Order | Renderer | FPS | Median FPS | p50 ms | p95 ms | p99 ms | >50 ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | WebKit WebGL 2 | 53.78 | 55.56 | 18.00 | 22.00 | 22.00 | 0 |
| 2 | Metal, generic | 52.48 | 49.61 | 20.16 | 22.73 | 22.94 | 0 |
| 3 | Metal, specialized | 60.82 | 55.78 | 17.93 | 19.46 | 19.65 | 0 |
| 4 | Metal, specialized | 60.72 | 55.92 | 17.88 | 19.44 | 19.65 | 0 |
| 5 | Metal, generic | 52.74 | 49.87 | 20.05 | 22.51 | 22.65 | 0 |
| 6 | WebKit WebGL 2 | 53.44 | 52.63 | 19.00 | 22.00 | 23.00 | 0 |

Metal's median GPU interval fell from 19.68 to 17.56 ms. The corresponding p95 fell from 22.04 to 19.03 ms. The measured gain comes from compiling away four invariant inputs in the ray tracer, not from measuring CPU submission time as if it were GPU time. Only the composite cumulus flight with quality and history blend both zero can take this path. Other modes retain the original pipeline. A source-fingerprint mismatch or optional compilation failure also falls back to it.

## Startup and interaction

These are individual serial costs in milliseconds, **not** the latency from a click to visible output. Setup starts before renderer creation, not at process launch. Each process is fresh; the machine's compiler caches are not flushed.

| Order | Setup | First draw | New seed | Move light | Reset |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 152.00 | 120.00 | 37.00 | 22.00 | 34.00 |
| 2 | 3.98 | 35.59 | 31.79 | 23.52 | 34.48 |
| 3 | 7.09 | 53.58 | 28.58 | 20.05 | 30.83 |
| 4 | 6.93 | 54.76 | 28.64 | 20.24 | 31.96 |
| 5 | 3.93 | 54.04 | 31.53 | 22.83 | 34.09 |
| 6 | 73.00 | 82.00 | 37.00 | 22.00 | 35.00 |

The fixed-workload harness selects one shader up front. Its setup cost is **not** production's cost of compiling both pipelines. In an independent CPU comparison against the first demo, formation generation dropped from 9.57 to 2.97 ms at the median, and from 15.67 to 4.69 ms at p95. This covered 80 pairs across all eight families, alternating order. All 80,653,860 scaffold and lobe bytes matched; the noise offsets also matched.

## What matched

All 124 one-pixel samples in each run agreed, but those samples alone are not image validation. Across 11 paired full-size frames, **123 of 10,994,027 pixels** differed between generic and specialized Metal. The maximum RGBA change was **1, 1, 1, 0** byte levels. Absolute channel errors summed to 42, 46, 36, 0. This is not byte-identical output. See [the separate WebGL-to-Metal comparison](../../PARITY.md); those captures used an earlier engine.

## Reproduction and scope

Use the [benchmark instructions](README.md) with the timing adapter at [c2b3a6b](https://github.com/pcopu/cloud-lab-metal/commit/c2b3a6b4bc6e72b3030772a3c90defb7c37239df). The device comparison forced one shader per arm. [37529cf](https://github.com/pcopu/cloud-lab-metal/commit/37529cfd340655104faf08c6649bd59d02410030) integrated automatic selection; the optimized shader it emits matches the measured source byte for byte. The on-screen tests use different clocks and cannot be inferred from this table.

| Item | SHA-256 |
| --- | --- |
| Plan (both orders) | `d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b` |
| Timing.swift | `0ce714d1a62466d45e322b5fa33b18de6aaa423ff5654d2ef4183168430ccc3c` |
| Compiled timing executable | `82515a16f3403be795c91373af03457f6463aa7be5e0f961c8cbbbecd4b98a8a` |
| Generic MSL | `3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361` |
| Specialized MSL | `e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5` |
