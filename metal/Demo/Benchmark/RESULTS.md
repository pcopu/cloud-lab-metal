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

## Fixed-workload display replay

On the same M2's built-in 60 Hz panel, the optimized path delivered **52.20 FPS in each order** versus 43.97 and 46.52 for the original scheduling loop. The two original passes had seven steady gaps of about 50 ms between them. Neither optimized pass had a gap longer than 33.34 ms. This is not a locked 60 FPS.

The 1120×680-point window used 2× backing scale and the same 1283×779 physical draw size and camera plan as above. All eight runs submitted the same 124 frames. Rows are in execution order. There was a break after row 2 to check two zero timestamps. Both rows were kept unchanged and the remaining six were run in sequence. No concurrent screen-sharing stream was active.

| Order | Variant | Rate/s | p50 / p95 / p99 ms | >40 ms | Busy ticks¹ | Cold drops | Estimated missed slots² |
| ---: | --- | ---: | --- | ---: | ---: | ---: | ---: |
| 1 | WebKit callback | 46.42 | 21 / 27 / 27 | 0 | n/a | n/a | n/a |
| 2 | Original loop | 43.97 | 16.67 / 50 / 50 | 6 | 41 | 2 | 39 |
| 3 | Display link | 47.56 | 16.67 / 33.33 / 33.33 | 0 | 38 | 2 | 28 |
| 4 | Display link + specialized | 52.20 | 16.67 / 33.33 / 33.33 | 0 | 23 | 2 | 16 |
| 5 | Display link + specialized | 52.20 | 16.67 / 33.33 / 33.33 | 0 | 23 | 1 | 16 |
| 6 | Display link | 48.27 | 16.67 / 33.33 / 33.33 | 0 | 36 | 2 | 26 |
| 7 | Original loop | 46.52 | 16.67 / 33.33 / 33.33 | 1 | 40 | 1 | 31 |
| 8 | WebKit callback | 47.41 | 21 / 25 / 25 | 0 | n/a | n/a | n/a |

Metal rates use real drawable presentation timestamps. WebKit rates use JavaScript callback entry, not physical presents. The faster Metal path still had a longer p95 gap than the browser callback proxy. A physical comparison against browser scanout cannot be inferred from this table. In every row there were zero gaps **strictly greater** than 50 ms; on this panel three refreshes are just under 50 ms.

1. Busy ticks cover **all phases**. The renderer declined to submit on those callbacks. Separately, each Metal mode lost its first presentation and some also lost the second. All of these were among the four cold draws. The 12 warmups and 108 measured submissions in each native run had **zero dropped presents**.
2. Missed slots are estimated from the 107 consecutive steady intervals, not an API count. The initial four interactions and warmups do not contribute. A single 33.33 ms interval consumes two 60 Hz slots even if both bounding frames were presented.

The original loop spent up to 29.46 ms waiting for a drawable and allocating its extra presentation command buffer. The specialized loop's p95 acquisition time was 1.19 / 1.52 ms, though occasional waits still exceeded 17 ms. The latter loop's slower gaps did not consistently coincide with acquisition stalls. Timing the renderer requires more than measuring CPU submission.

This fixed-index replay advances to the next camera pose only when a draw is submitted. It isolates the presentation loops, not elapsed-time animation or the exact installed app. The Metal arms share an engine. See [reproduction](README.md#visible-scheduling) with the `special` variant. Timing executable SHA-256: `964a757bcb53a20e19e8bf0ffbc0c108de235c795a0647a7099942b6a9a45014`.
