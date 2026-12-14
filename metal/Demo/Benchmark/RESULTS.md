# Apple M2 render-cost comparison

**Fixed Sun flight: [Entry at 715c313](#entry-production-replay-at-715c313).**
At 1,283 × 779, the two run orders measured 91.28 / 91.69 FPS for
Metal against 53.76 / 53.95 for WebKit WebGL 2 (1.698× / 1.700×).
This is offscreen render throughput. [On the physical 60 Hz panel](#integrated-delivery-replay-at-d8606f2),
the latest steady flights presented 299 and 298 frames in five seconds. Startup and
edits still cost multiple refreshes. Neither the 2× nor the 10×
throughput target has been reached.

The [moving renderer](#expanded-moving-volumes-on-m2) also accelerates
selected views across six cloud families. Its 352-image audit compares
Metal with Metal and does not change the Sun flight numbers above.
The optional [mirrored-layer](#mirrored-layers-apple-m2-audit-and-timing)
and [CPU seed](#cpu-seed-generation-on-apple-m2) studies have separate
native results and are not selected in production.

## First specialization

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

## Elapsed-time flight and interaction

[Replay instructions](README.md#real-time-flight-and-transitions). Testing the two complete native paths, not just the scheduling loops, produced **51.77 / 52.17 presented FPS** in place of 46.71 / 45.86. Estimated missed refresh slots fell from 136 to 80 across the two steady sections. Both paths still sometimes take two refreshes to show a frame. A 60 Hz display cannot measure a 2× gain over a 46 FPS starting point.

Each of these six independent eight-second flights ran on the same physical screen at the draw size above, with real elapsed-time Passage movement. Before used the first demo sources at `5d08556`; After used the updated formation, render, scheduling and automatic specialization paths. Both were instrumented rebuilds, **not** changes to the installed app. The generated pose for every recorded camera time matched the original browser camera within 8.9 × 10⁻¹⁶ per component. After automatically used the faster pipeline for 424/424 and 426/426 submissions, including the seed and lighting changes.

| Order | Signal | Rate/s | p50 / p95 / p99 ms | Busy ticks | Missed slots | Mean camera-step error¹ ms |
| ---: | --- | ---: | --- | ---: | ---: | ---: |
| 1 | WebKit callback | 46.26 | 22 / 24 / 25 | n/a | n/a | n/a |
| 2 | Before present | 46.71 | 16.67 / 33.33 / 33.33 | 67 | 66 | 8.13 |
| 3 | After present | 51.77 | 16.67 / 33.33 / 33.33 | 40 | 41 | 5.30 |
| 4 | After present | 52.17 | 16.67 / 33.33 / 33.33 | 39 | 39 | 5.00 |
| 5 | Before present | 45.86 | 16.67 / 33.33 / 33.33 | 70 | 70 | 9.98 |
| 6 | WebKit callback | 45.93 | 22 / 25 / 25 | n/a | n/a | n/a |

1. Mean absolute difference between elapsed simulation time and elapsed presentation time over each pair of delivered poses. This is not a camera position error. The p99 error on the updated path was still 16.67 ms in both orders. WebKit's actual presentation times are not observable here.

Both interval endpoints must fall within [1 s, 6 s). Every row had zero steady gaps over 40 ms and zero over 50 ms. No submitted native draw in this window was dropped. All native runs had 300 scheduled callbacks in this window, zero failed drawable acquisitions and zero clock clamps. Busy ticks are counted at callback entry, not at delivery. The gaps crossing the start/end boundaries, excluded from steady interval statistics, were 33.33/33.33 ms Before and 16.67/16.67 ms After in each order. The two WebKit runs crossed at 23/21 and 25/21 ms.

The updated path's 80 two-refresh gaps had at most 1.14 ms of drawable acquisition on the arriving frame, despite an acquisition p95 near 17 ms across **all** steady frames. Longer gaps tracked GPU time more strongly than acquisition time (Pearson +0.43/+0.44 vs −0.13/−0.16). CPU submission excluding acquisition took under 0.1 ms at p95. These are associations, not a claim that the render queue or acquisition can never stall. Overlapping command-buffer durations must not be summed to estimate throughput.

| Native run | Setup ms | First visible ms | Cold drops | Seed to visible ms | Light to visible ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before, forward | 383.21 | 141.78 | 2 | 91.76 | 75.09 |
| After, forward | 136.28 | 112.60 | 1 | 95.91 | 79.24 |
| After, reverse | 10.97 | 122.03 | 1 | 88.67 | 72.00 |
| Before, reverse | 7.11 | 134.09 | 2 | 100.74 | 84.07 |

First visible is measured from the first callback, separately from setup. The seed changes at 6 seconds and the light at 7 seconds. Neither transition consistently reached the display sooner. WebKit's next callbacks after initial draw, seed and light came at 96/37/36 ms and 103/50/24 ms respectively, **not** equivalent to native delivery latency. Native p95 callback-to-present latency was 77.06/87.27 ms Before and 82.81/82.81 ms After. Higher throughput did not guarantee lower input latency.

Plan SHA-256: `d4e73dd0b70feed166b2a67a9920f0e2e597c2c24913f41405d855e08f7bf34b`. Uninstrumented engine-source hashes: Before `a8a0d1e83d670387411f8b89c235294bb57d875c229ff04e56421e2e0ad8a85f`, After `4b09046a5280337b6186009aaf2816554653bcf9ad37445aff99d6d1f8c5de55`.

## GPU stage attribution

An independent [stage-boundary capture](README.md#gpu-stage-attribution-not-a-speed-score)
on this M2 recorded 1,240 valid timestamp slots across the same 124 frames.
Every one-pixel check matched the earlier single-step specialized arm.
Across the 108 steady frames the GPU averaged 16.158 ms, of which the trace
fragment stage took **15.221 ms (94.2%)**. Lens fragments took 0.745 ms and
history mip generation 0.105 ms. Trace fragments averaged 17.784, 16.354
and 11.525 ms in the three sections. These timings identify the ray march
as the first optimization target. They are not additional speed scores.
The union of sampled intervals averaged 16.078 ms; summing overlapping
stages is not a valid estimate of wall time.

Adapter at `d15fd76`, Timing.swift SHA-256 `fe07c3a70c5cd89e5cb1d0eb2ddd26dd0f9b329e268d4c7fb21c157ccb72f334`.

## Automatic dispatch and two-sample look-ahead

The [automatic dispatch trial](README.md#automatic-dispatch-and-independent-batch-throughput)
at `a831f47` repeated the same workload in both orders. Automatic Metal
selected the flight shader on **124/124** submissions per process. The
look-ahead arm issued a second field lookup before accumulating either
sample, with the original attenuation order. It did not consistently win
over automatic Metal, so it is not enabled in the library.

| Method | Order | WebKit FPS | Automatic FPS | Look-ahead FPS | Automatic / WebKit | Look-ahead / WebKit |
|---|---|---:|---:|---:|---:|---:|
| Serial | Forward | 53.78 | 59.75 | 61.09 | 1.111× | 1.136× |
| Serial | Reverse | 54.11 | 60.68 | 61.25 | 1.121× | 1.132× |
| Batch | Forward | 55.56 | 61.89 | 62.62 | 1.114× | 1.127× |
| Batch | Reverse | 55.19 | 62.11 | 61.93 | 1.125× | 1.122× |

Serial p95/p99 frame cost in milliseconds was 22.00/23.00 and
22.00/22.00 for WebKit, 20.01/20.54 and 19.48/20.31 for automatic
Metal, 19.18/19.93 and 19.25/20.01 for look-ahead. All 124 changing
witness coordinates matched for every arm within the batch measurement.
The serial checks also matched. These samples are not a full image test.
Across a separate comparison of eleven complete automatic and look-ahead
frames, five of 10,994,027 output pixels differed, all on frame 52,
with maximum absolute byte differences RGBA (0,1,1,0).

Plan SHA-256: `d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b`.
Test executable SHA-256: `d0bc7cd998430bfae2be3ee80fd0565132c646c18a4c6b3e0a8aa00c837c254a`.
Neither method includes a visible presentation, and neither reached 2×.

## Conservative empty-space bounds on Apple M2

The [volume experiment](README.md#conservative-volume-envelope-experiment)
at `4baf5bb` kept the same 1,283 × 779 flight, poses, lighting, seed,
history and full resolution. Each rate covers 108 steady frames after
separate cold and warmup frames. The extra table and tile passes are
included where used. The control is the previous automatic single-step
path, not the original generic renderer.

| Method | Order | WebKit FPS | Single-step FPS | Bounds FPS | Bounds / WebKit |
|---|---|---:|---:|---:|---:|
| Serial | Forward | 53.84 | 60.62 | 73.50 | 1.365× |
| Serial | Reverse | 54.00 | 60.68 | 73.43 | 1.360× |
| Batch | Forward | 55.47 | 62.05 | 74.65 | 1.346× |
| Batch | Reverse | 55.13 | 61.74 | 75.49 | 1.369× |

Bounds serial p95/p99 was 17.21/17.30 ms forward and 17.24/17.50 ms
reverse. The three sections varied substantially: 69.84, 60.78, 99.55
FPS forward and 69.67, 60.84, 99.31 FPS reverse. All 124 sampled frame
witnesses agreed across arms in each method. In a separate full-image
comparison against single-step Metal, **0 of 10,994,027 pixels** differed
across 11 frames. This is not a claim of bit identity with WebKit.
Test executable SHA-256: `ff9c0867ba1c53321c4c23b2db91cf782e24b5a080d41dcf817cf60d3b803064`.

### Rejected alternative: advance near steps per tile

At `a788ebf` the near-step variant reached 73.79/73.87 FPS serial
versus 53.84/53.41 WebKit and 60.04/60.13 single-step Metal. Its
76.62/76.50 FPS batch compared with 55.16/55.07 WebKit. But serial
p95/p99 reached 17.15/18.13 and 17.10/18.05 ms, and **1,811** of
10,994,027 pixels differed on six frames despite all witnesses matching.
The maximum absolute byte differences were RGBA (1,1,1,0). The small
speed gain did not justify moving the recurrence across stages. The
library uses the original per-pixel recurrence. Neither variant reached
twice the browser throughput; these offscreen results do not measure
display refresh or dropped presentations.
Test executable SHA-256: `d65c3e47bef10ab8830f6f05fd5f3a8800391262d76ebe0634b37cdc43677e93`.

## Production bounds and mixed-state sweep at 4436a01

The [engine sweep](README.md#current-engine-and-fallback-verification)
confirmed the independently derived state fingerprint on M2: 145 bounded
draws and 48 fallback draws. Compared with a second instance lacking the
optional pipeline, **0 of 125,515,131** final pixels and **0 of
125,515,131** history pixels changed. This covers every gate frame and
69 mixed states, not just one read per image. Eleven separate BGRA
comparisons were also exact. Timing used independent processes and
retained all 124 witnesses in each method.

| Method | Order | WebKit FPS | Single-step FPS | Current FPS | Current / WebKit |
|---|---|---:|---:|---:|---:|
| Serial | Forward | 53.92 | 60.67 | 73.45 | 1.362× |
| Serial | Reverse | 53.87 | 60.33 | 73.50 | 1.364× |
| Batch | Forward | 55.44 | 61.74 | 73.92 | 1.333× |
| Batch | Reverse | 54.93 | 61.50 | 75.21 | 1.369× |

Current serial p95/p99 was 17.20/17.24 ms and 17.24/17.30 ms, versus
22/23 ms in each WebKit run. This supports a throughput gain, not 2×.
Timing executable SHA-256: `85045f51c75fe1ed19d97c8714cb0023cc725397325b949b9c5347722158a829`.

### What the display actually showed

A separate 60 Hz [elapsed-time flight](README.md#real-time-flight-and-transitions)
compared instrumented builds of the original demo and this engine. Count
consecutive drawable presentation timestamps **both inside** [1s,6s).
WebKit only gives us callback times, not physical presentation timestamps.

| Order | Original Metal FPS | Current Metal FPS | Estimated missed refreshes, old → new | WebKit callbacks/s |
|---|---:|---:|---:|---:|
| Forward | 42.69 | 54.78 | 86 → 26 | 46.10 |
| Reverse | 39.39 | 49.93 | 102 → 50 | 39.06 |

All 855 current submissions chose the bounded pipeline. Neither Metal
version had a dropped steady presentation, yet both still had 33.33 ms
p95/p99 intervals. Current worst steady gap: 33.33 ms in both orders.
The engine did **not** improve every latency. Each original run dropped
one cold presentation, each current run dropped two. From the scheduled
seed change to first visible result, original 88/74 ms became 116/85 ms;
lighting 72/74 ms became 99/85 ms. Those transitions are outside the
steady windows. Neither the 60 Hz cap nor browser callback counts are
valid denominators for offscreen acceleration claims.

Original timing executable SHA-256: `87a5316281ce776d652b48e247b615979d181b7482c5c5dc36b5a36d219c2397`.
Current timing executable SHA-256: `6edf6a09899303f220e0ab71ec1afe7cbba9edac65c31484a1383cdcbb546ec2`.

## Occupied-ray screen at 33865ed

On the same M2 and fixed plan, the conservative, single-step bounds
pipeline (`base`) was the image reference. Each variant was checked on
all 10,994,027 selected pixels. The independent serial times below show
both orders, with one process per arm. This exploratory comparison
does not replace the full production replay or visible measurement.

| Variant | Forward FPS | Reverse FPS | Pixels different from base |
|---|---:|---:|---:|
| WebKit (timing only) | 54.05 | 53.18 | Not compared |
| Base | 73.19 | 73.18 | Reference |
| Saturation bound (`rim`) | 85.20 | 85.42 | 0 |
| Interior shafts (`beam`) | 73.29 | 72.27 | 0 |
| Deferred sky (`sky`) | 73.58 | 73.54 | 147 |
| Combined (`joint`) | 85.97 | 85.36 | 147 |

The saturated-mask shortcut alone gave the clearest repeatable gain.
Its p95/p99 was 14.20/15.17 ms forward, 14.20/14.86 ms reverse. All
sampled witness bytes matched. The deferred sky and combined arms both
changed final RGB by at most one code value, alpha unchanged.
Executable SHA-256: `404e227403f9ac9f4e3028de60b5a172e68c23df5deec5cc9d3d654f4fd231e1`.

## Isolated tile screen at 499d874

These arms **do not include** the saturated-mask shortcut. They use the
earlier 16×16 control to isolate the contribution of each change.
The comparison used 10,994,027 pixels per arm; all sampled witnesses
matched. Times use the same fixed workload, without the display cap.

| Variant | Forward FPS | Reverse FPS | Pixels different from base |
|---|---:|---:|---:|
| WebKit (timing only) | 54.05 | 53.76 | Not compared |
| Base | 72.80 | 73.40 | Reference |
| Half-texel support | 73.93 | 73.72 | 0 |
| Analytic, 16×16 | 72.85 | 74.63 | 0 |
| Analytic, 32×32 | 73.96 | 73.87 | 0 |
| Deferred sky | 73.54 | 73.42 | 147 |
| Memoryless split | 76.30 | 76.55 | 2 |

The split reduced p95/p99 to 15.42/16.11 ms and 15.39/15.99 ms.
Two green values in frame 52 differed by one byte level. The sky-only
arm changed RGB by at most one level. Neither changed alpha.
Executable SHA-256: `644261f4c1496828c59bb66cae61c9d86e6e492bc579d6631b53823f08637179`.

## Saturated boundary at 015526e

The guarded production pipeline was compared to the same engine with
the optional pipeline disabled. The independent WebKit reference still
uses the original WebGL 2 renderer. All three arms shared 124 frames
including the startup, transitions and warm-up; count only the 108
measured frames in each order. All timed witness bytes matched. Against
the single-step Metal control, **0 of 10,994,027** full-frame comparison
pixels changed. The 193-draw regression independently checked 125,515,131
pixels in **each** of final and history. Both matched exactly, including
145 optimized and 48 fallback draws, with the same cache transitions.
This is a Metal-to-Metal regression result, not a byte-identity claim
between WebGL and Metal.

| Synchronous drain | WebKit FPS | Single-step FPS | Current FPS | Current p95/p99 ms | vs WebKit |
|---|---:|---:|---:|---:|---:|
| Forward | 53.95 | 60.24 | 85.52 | 14.20 / 14.29 | 1.585× |
| Reverse | 53.89 | 60.67 | 85.63 | 14.22 / 14.82 | 1.589× |

Separate batch throughput: 88.21/88.81 FPS versus WebKit 54.63/54.49,
or 1.615×/1.630×. Neither comparison reaches 2×. Timing executable
SHA-256: `5083f176df72541cbaefe2d9dc0e53ad6dad01fbac2f97ef66810f95f87372a0`.

### Presentation during the real-time flight

These are consecutive native presents with both timestamps in [1,6)
seconds. WebKit numbers are animation callbacks only. Each actual run
lasted eight seconds. The reversal exposes real variability; do not
compare the best Metal arm with the slowest WebKit callback sequence.

| Order | Original Metal FPS | Current Metal FPS | Estimated missed refreshes, old → new | Current p95/p99 ms | WebKit callbacks/s |
|---|---:|---:|---:|---:|---:|
| Forward | 45.91 | 60.00 | 70 → 0 | 16.67 / 16.67 | 46.39 |
| Reverse | 36.24 | 57.59 | 118 → 12 | 16.67 / 33.33 | 32.86 |

All 941 submissions in the new renderer used the optimized path. Both
old and new had zero steady unpresented drawables. The original lost
one/two initial presents, the new build lost two/two. Original p95/p99
was 33.33/33.33 ms in both orders. All four new crossing gaps were
16.67 ms. No arrival at the end of a ≥25 ms steady presentation gap
spent more than 5 ms acquiring its drawable. First visible seed and
light updates remained variable: original 92/97 ms for both transitions,
current 70/97 ms for both. This does not establish stutter-free playback
for all scenes, displays or loads.

Original executable SHA-256: `87a5316281ce776d652b48e247b615979d181b7482c5c5dc36b5a36d219c2397`.
Current executable SHA-256: `3a2264f57382fb3b02e0e9f7830620e4e6f76089a309a18b4fa8e3d8285c4b79`.

## Combined study at 9a81f2f

Each arm included the production saturation shortcut. This matters
because the improvements in isolation did not add up. Per-order serial
throughput and differences out of 10,994,027 pixels per comparison:

| Arm | Forward FPS | Reverse FPS | Different pixels |
|---|---:|---:|---:|
| WebKit (timing only) | 53.87 | 54.00 | Not compared |
| Production control | 85.70 | 85.36 | Reference |
| Half-texel | 86.08 | 86.23 | 0 |
| Analytic 32×32 | 85.65 | 85.80 | 0 |
| Memoryless split | 85.75 | 85.38 | 2 |
| Split and half-texel | 85.28 | 86.02 | 2 |
| Pinned noise bounds | 86.59 | 86.56 | 0 |
| Shared step table | 84.96 | 84.92 | 0 |

All timed witnesses matched. The two split arms changed two green
values by one level in frame 52. No alpha changed. The biggest
repeatable gain was roughly 1% over production; none reached 2× WebKit.
These numbers alone do not justify replacing the production renderer.
Executable SHA-256: `092fd7a5dc5cedde716fb42815abf8837b0f22e33e3b7d8ede300c6d421aab58`.

## Compute grid study at be502c0

Each kernel used the same full ray body at the same pixel centers and
wrote the original RGBA8 history target before the same mip and lens
operations. Every arm matched all 10,994,027 comparison pixels and
the timing witnesses. Compute was **slower** than raster for this case.

| Arm | Forward FPS | Reverse FPS |
|---|---:|---:|
| WebKit | 53.92 | 53.78 |
| Current raster | 85.56 | 85.48 |
| 32×2 | 67.04 | 66.41 |
| 8×4 | 79.97 | 79.76 |
| 8×8 | 82.68 | 82.94 |
| 4×16 | 80.70 | 81.36 |
| 16×16 | 80.17 | 80.39 |
| 16×16, interleaved bits | 84.73 | 84.69 |

The best compute layout trailed the current renderer by roughly 1%
in both orders. It remains a benchmark-only path, not a default.
Executable SHA-256: `169a862259b6e131d4afaa61d22551fe22807ac1cb7fc4eb25c2e54ac0fdadc3`.

## Occupied-box study at 10f3b06

Each of the five variants matched all 10,994,027 comparison pixels against
the production control. Single-pixel witnesses for all 124 timed frames
also matched. FPS is the reciprocal of mean hot wall time, not display rate.

| Arm | Forward FPS | Reverse FPS |
|---|---:|---:|
| WebKit | 53.63 | 54.05 |
| Production control | 85.58 | 85.17 |
| Clip | 86.58 | 86.54 |
| Threshold | 86.79 | 86.80 |
| Footprint | 86.87 | 86.12 |
| Both | 87.51 | 87.82 |
| Joined | 88.78 | 88.44 |

The joined arm reached 1.656× and 1.636× the matched browser throughput,
with p95 of 13.91 and 13.90 ms. This is an isolated study, not a release test.
Executable SHA-256: `4b8315e307cb1433bf4e0a9e479fde083378648346ff6e89abb4cf13243c2a5c`.

## Instruction-order study at 56b7e2c

No variant beat the matched saturated control at 015526e in both orders.
All timed single-pixel witnesses matched, but full-image comparison
found small channel differences in five of the six alternatives.

| Arm | Forward FPS | Reverse FPS | Pixels changed out of 10,994,027 |
|---|---:|---:|---:|
| WebKit | 53.70 | 53.68 | Not compared |
| Production control | 85.55 | 85.41 | Reference |
| Early first detail | 84.81 | 85.14 | 910 |
| Two-step packet | 81.19 | 81.09 | 5 |
| Eager packet | 71.00 | 70.50 | 915 |
| Pipelined | 82.19 | 81.67 | 327 |
| Pipelined with early detail | 63.28 | 63.12 | 1,235 |
| Unroll air column | 84.77 | 84.66 | 0 |

The largest RGB difference was one code value. Alpha was unchanged.
These are rejected experiments, not part of the library.
Executable SHA-256: `2cbc02989e299622c11631563cfa33e43f16a003bd532986acef6e9b5e09d92b`.

## Occupied-box production run at 0e5c922

The current implementation clips the cone to a six-integer occupied box
on eligible draws. It checks the noise bytes before using narrower
second-read extrema. The dispatch/fallback fingerprint was unchanged:
145 accelerated draws and 48 fallbacks. Against single-step Metal, all
125,515,131 final pixels and all 125,515,131 history pixels matched.
The separate 11-frame comparison was also exact, as were timed witnesses.

| Method | Order | WebKit FPS | Single-step FPS | Engine FPS | Engine / WebKit |
|---|---|---:|---:|---:|---:|
| Serial | Forward | 53.71 | 60.51 | 87.71 | 1.633× |
| Serial | Reverse | 53.63 | 60.50 | 88.96 | 1.659× |
| Batch | Forward | 55.02 | 61.94 | 91.70 | 1.667× |
| Batch | Reverse | 54.91 | 61.90 | 92.33 | 1.682× |

Serial Metal p50/p95/p99 was 11.79/13.87/14.26 ms forward and
11.48/13.88/14.31 ms reverse. WebKit was 18/22/23 ms in both orders.
Neither method reached 2×. These are not visible presentation rates.
Executable SHA-256: `0a6b3d479491053aba4d38e0ea28f1732a5d78b58db1a87690f91e06109b53a9`.

## Packed occupancy and dependent-read study at b95062f

All seven candidates produced 11/11 byte-identical images against
0e5c922 (10,994,027 pixels each), and every timed witness matched.
Serial FPS includes all seven mask regenerations in the measured flight.

| Path | Forward | Reverse |
|---|---:|---:|
| WebKit | 53.73 | 53.63 |
| Production | 88.23 | 87.89 |
| Cached | 82.03 | 82.39 |
| Direct | 81.24 | 83.63 |
| Uniform | 82.32 | 81.94 |
| Compact | 82.81 | 82.79 |
| Schedule | 88.47 | 88.98 |
| Proof | 88.61 | 88.50 |
| Selective | 88.38 | 87.76 |

The mask rebuilds at full-plan indices 0, 1 and 3 during startup, then
35, 52, 56, 75, 88, 100 and 118. For Cached, the latter seven averaged
12.37/12.20 ms (forward/reverse) vs 11.43/11.16 ms for Production at
the same positions. Even the other 101 hot frames were slower:
12.18/12.13 vs 11.33/11.39 ms. First cold frames (excluded from the
score) were 31.80/46.55 vs 43.61/38.51 ms. This is a frame comparison,
not an isolated measurement of build time. No new default: even the
best average differences on the unmasked arms are too small here.
Executable SHA-256: `fb5c6cdf1f67e650ab5229dcee01f5999b532ab401840f8ce5b856d1eed0a4fc`.

## March-phase screen at 38c1e95

All seven controls preserve the step count, target sizes, samples and
shading operations. Splitting one loop can still change how the compiler
contracts its expressions. No changed alpha or timed RGB witnesses.

| Path | Forward FPS | Reverse FPS | Changed final pixels / 10,994,027 | Max Δ / 255 |
|---|---:|---:|---:|---:|
| WebKit | 53.52 | 53.86 | — | — |
| Production | 88.59 | 88.61 | — | — |
| Prefix | 89.74 | 89.85 | 0 | 0 |
| Range | 89.15 | 89.46 | 4,211 | 2 |
| Stride | 88.51 | 88.57 | 4,205 | 2 |
| Hot | 90.51 | 90.46 | 4,057 | 2 |
| Shape | 89.03 | 89.02 | 1,293 | 2 |
| Clock | 88.79 | 88.59 | 16 | 1 |
| Fused | 92.31 | 92.20 | 5,158 | 2 |

Fused p95 was 13.52/13.49 ms; production p95 was 13.95/13.91.
This is a promising candidate, **not** an engine parity or display run.
Executable SHA-256: `5d3d46063aa5f64dd0c680d41a4fd092b9fc1ae6f1fb92ed3f55bc8ce441ccd7`.

## Time-local mask screen at 343e3d8

Each of the five guarded paths, including the stricter angle and
direction margins, matched all 10,994,027 native comparison pixels.
Every timed witness was also identical. Each non-control run executed
124 extra prepass dispatches, one per submitted frame. The controls
executed none. No passes or rebuild costs are excluded from scored frames.

| Path | Forward FPS | Reverse FPS |
|---|---:|---:|
| WebKit | 53.60 | 53.76 |
| Production | 87.69 | 88.77 |
| Bits | 88.36 | 89.22 |
| Merge | 88.50 | 88.79 |
| Trim | 90.05 | 90.22 |
| Single | 88.66 | 88.59 |
| Singletrim | 89.28 | 88.23 |

Trim preserved the fragment byte-for-byte and gave the highest rates
in both orders. Its p95 was 13.87/13.76 ms vs 14.10/13.84 ms in
production. That does not imply all shots will benefit, or that gains
will add to those from the phase study.
Executable SHA-256: `cafabec5de3e4a2ffc2ddc089603e2921fd203e2c4bad4ed3d7ecf61d14736db`.

## Combined phase and occupancy screen at d775345

Reported against the same pinned 0e5c922 control, in both orders.
Every sampled witness matched; all differences were RGB-only, at most
two code values. The fastest byte-exact screen and the fastest screen
overall were different paths.

| Path | Forward FPS | Reverse FPS | Changed final pixels / 10,994,027 |
|---|---:|---:|---:|
| WebKit | 54.03 | 54.11 | — |
| Production | 88.80 | 88.09 | — |
| Prefix | 89.55 | 90.06 | 0 |
| Fused | 92.20 | 92.21 | 5,158 |
| Bits | 88.16 | 87.78 | 0 |
| Trim | 89.62 | 90.15 | 0 |
| Entry | 90.99 | 91.50 | 0 |
| Near | 90.60 | 90.60 | 0 |
| Tail | 90.00 | 91.07 | 4,057 |
| Tight | 93.21 | 93.52 | 4,632 |
| Both | 92.46 | 91.15 | 5,158 |

Entry p95 was 13.77/13.69 ms. Tight p95 was 13.44/13.50 ms and its
raw ratios were 1.725×/1.728×. These are serial screen measurements,
not display cadence or evidence of full-history parity.
Executable SHA-256: `00eaf94f6ad9ade57a29e997286625531cec7d13dc821a56ab29742bd188b975`.

### Full frame and history audit before integration

The separate audit at `1f247c2` replayed the same 193 draws for each arm:
145 active, 48 intentional fallbacks. Each buffer contained 125,515,131
pixels across the sequence. The control hashes agreed across all five
runs. These are correctness captures, not timed draws.

| Arm | Changed final pixels | Maximum final RGBA | Changed history pixels | Maximum history RGBA |
|---|---:|---|---:|---|
| Prefix | 0 | 0,0,0,0 | 0 | 0,0,0,0 |
| Trim | 0 | 0,0,0,0 | 0 | 0,0,0,0 |
| Entry | 0 | 0,0,0,0 | 0 | 0,0,0,0 |
| Tight | 45,644 | 3,3,2,0 | 54,119 | 4,4,2,4 |
| Fused | 49,407 | 3,3,2,0 | 58,704 | 4,4,2,4 |

Both non-exact arms affected 146 frames, including history carried into
a later draw. Entry is the fastest exact combination in the preceding
screen. Tight and Fused remain research controls only.
Executable SHA-256: `b174ca67b37cc08a1f21f48b568df509dd5fa5559d287106a72f67b87ee18d67`.

## Entry production replay at 715c313

This run used the integrated library with its time-local refinement
required. It did not exercise the isolated study adapter above. All
10,994,027 comparison pixels matched the single-step Metal control. The
193-draw sweep matched every final and history byte for 125,515,131
pixels in each buffer, with 145 accelerated draws and 48 fallbacks.
All one-pixel timing witnesses matched in both orders and modes.

| Serial wall | Forward FPS | Reverse FPS | Forward p95 / p99 ms | Reverse p95 / p99 ms |
|---|---:|---:|---:|---:|
| WebKit | 53.76 | 53.95 | 22 / 23 | 22 / 22 |
| Single-step Metal | 60.44 | 60.32 | 19.49 / 20.36 | 19.66 / 20.23 |
| Entry | 91.28 | 91.69 | 13.78 / 13.82 | 13.75 / 13.87 |

Same-plan serial speedups were 1.698× and 1.700×, still below 2×.
Entry's first draw, new seed, light edit and reset cost 36.91 / 25.26 /
15.14 / 24.17 ms forward and 38.58 / 25.40 / 16.40 / 24.80 ms reverse.
Its interior segment was the slowest: 75.45 / 75.51 FPS. With a separate
drain per 36-frame group instead of per frame, Entry reached 95.00 /
95.16 FPS versus WebKit 55.47 / 54.44. Neither measures window refresh.
Executable SHA-256: `4092944185d5ca0854d4a633677d9b0b1bdba699bacf055c4d40f1f3734fbb58`.

### Where the remaining time goes

The middle 36 draws account for **83.4% / 83.5% of the remaining time
above the 2× target**. The numbers below use the same two runs as the
table above, not another timing sample. Each excess is Metal's mean
wall time minus half of WebKit's for the same shot and run order.

| Serial, 36 draws per shot | WebKit ms | Entry ms | Entry / WebKit FPS | Excess ms at 2× |
|---|---:|---:|---:|---:|
| Approach, indices 16–51 | 21.72 / 21.67 | 10.93 / 10.90 | 1.987× / 1.987× | 0.073 / 0.069 |
| Interior, indices 52–87 | 18.22 / 18.28 | 13.25 / 13.24 | 1.375× / 1.380× | 4.143 / 4.104 |
| Departure, indices 88–123 | 15.86 / 15.67 | 8.68 / 8.57 | 1.827× / 1.827× | 0.749 / 0.741 |

The whole sequence needs 9.30 / 9.27 ms per draw for 2× and
1.86 / 1.85 ms for 10×, versus 10.96 / 10.91 ms observed. Compute the
ratio from **total times**, never the average of the three ratios.
The separate batched approach alone crossed 2× (2.025× / 2.080×).
Neither batched nor serial rendering reached 2× over the full flight.

To reproduce, run `flight-report.mjs CAPTURE_DIR --engine` as described
in the [timing guide](README.md#current-engine-and-fallback-verification).
Each order's `ratios[].budgets[]` includes the signed excess for every
shot and for the full sequence. A negative value means time saved against
that target; it offsets a positive value elsewhere. The batch numbers are
per-draw costs from group totals, not individual frame latencies.

## Selective R8 residency, not promoted

Apple M2, source `42020b8`, same 124-pose plan and two orders. No change
to the original mip chains. Each candidate matched Entry on all 10,994,027
compared pixels and every timed witness. Metal built exactly three field
copies and/or four light copies in each timing run, as requested.

| 108 scored frames, FPS | Forward | Reverse |
| --- | ---: | ---: |
| WebKit | 53.92 | 54.03 |
| Entry | 91.50 | 90.75 |
| Light R | 91.80 | 91.60 |
| Density R | 91.07 | 91.42 |
| Both | 91.75 | 91.76 |

Every result is within 1.2% of its same-order control. That does not
justify adding a copy on each cold generation and up to 3,530,752
resident bytes. The demo keeps the packed fields.
Executable SHA-256: `68780c306609c9cb75433255941ed06ef7e6a24c813d9e30b7153e9ac5695cf0`.

## Occupancy granularity and wall-blend screen

Apple M2, source `c18e2d8`. All five controls matched every Entry pixel
(10,994,027 per arm) and timed RGB witness in both orders. The initial
report script used a 129-value near-only SHA for the new 257-value
single endpoint table. Recreating both arrays independently confirmed
the stale checker constant. The updated report checks the full table;
no shader, timing, threshold or captured file changed.

| 108 scored frames, FPS | Forward | Reverse |
| --- | ---: | ---: |
| WebKit | 53.73 | 53.97 |
| Entry | 91.46 | 91.62 |
| Inner | 90.39 | 90.34 |
| Native | 91.86 | 91.63 |
| Joined | 90.47 | 90.34 |
| Single | 90.88 | 90.07 |
| Detail | 90.68 | 91.31 |

Native occupancy improved by less than 0.5% in both orders and required
nearly eight times the integral-count memory. All others lost throughput.
No production changes. Executable SHA-256:
`d57e02b9a7bf6c0ae828d3d07613d65c1afb4f39ad450a1ae54f1c2e688b76d9`.

## Light-shaft support study

Apple M2, source `01163ee`. The first source adapter in `8e84940`
hit a Swift 6.4 type-check timeout before any draw. Splitting its long
string concatenation left all three compiled input hashes unchanged.
Both variants matched the complete eleven-frame image check and every
timed RGB witness. Each built the light prefix four times and covered
492,156 tiles in the full timing plan. Bounds used 492,156 threadgroups,
Paired used 249,116.

| Path | Forward FPS | Reverse FPS | p95 ms, forward / reverse |
| --- | ---: | ---: | ---: |
| WebKit | 54.00 | 53.89 | 22 / 22 |
| Entry | 90.97 | 91.46 | 13.87 / 13.71 |
| Bounds | 92.68 | 92.62 | 13.68 / 13.65 |
| Paired | 92.55 | 92.75 | 13.63 / 13.55 |

Cold wall time (first draw / seed / light-only / reset, in ms):

| Path | Forward | Reverse |
| --- | --- | --- |
| WebKit | 66 / 55 / 23 / 33 | 72 / 36 / 22 / 33 |
| Entry | 34.84 / 25.89 / 16.59 / 26.45 | 39.72 / 25.26 / 14.25 / 23.28 |
| Bounds | 38.75 / 25.16 / 14.38 / 24.57 | 36.39 / 25.09 / 14.57 / 23.36 |
| Paired | 42.63 / 25.39 / 14.39 / 23.74 | 35.79 / 26.55 / 14.61 / 24.60 |

The warm gain is small but positive in both orders. It is not yet a
full-sequence proof of equivalence or a production result. Executable
SHA-256: `8d8999c48613f425ed3bd478e6ca399977d22e3e014124c89d984ce054b03697`.

## Constant-sampler screen

Apple M2, source `0e7b00e`. All 54,970,135 candidate/control image
pixels and all timed RGB witnesses were equal. The checker also verified
the actual optimization level for every library, independent of the MSL
source hash.

| 108 scored frames, FPS | Forward | Reverse |
| --- | ---: | ---: |
| WebKit | 53.92 | 53.39 |
| Entry | 91.37 | 91.81 |
| Static | 91.46 | 91.71 |
| Level | 91.54 | 91.71 |
| Nearest | 91.67 | 91.24 |
| Compact | 91.44 | 91.59 |
| Both | 91.82 | 91.21 |

None beat Entry in both orders. Keep the dynamic sampler and default
optimization level. Executable SHA-256:
`7a9c2c9c777a83375be2078a2188bf2128a80cb7c6706d2702850107f24b3cea`.

## Draw-invariant study at 4d96077

This independent screen used the same 1,283 × 779, 124-position sequence,
with 108 scored frames in each order. The control and every variant used
the same density, light, shaft and history work. The extra pipelines were
eligible on every measured draw. Their literal substitutions did not
mean all arithmetic was bit-identical after compilation.

| Arm | Forward FPS | Reverse FPS | Different final pixels / 10,994,027 | Max RGB delta / 255 |
|---|---:|---:|---:|---:|
| WebKit | 54.11 | 53.84 | — | — |
| Entry (shipping) | 91.70 | 91.32 | — | — |
| Light-shaft bounds | 92.63 | 91.87 | 0 | 0 |
| Surface | 92.64 | 92.54 | 61 | 1 |
| Flow | 92.22 | 92.19 | 0 | 0 |
| Energy | 91.98 | 92.27 | 32 | 1 |
| Scene | 92.52 | 91.98 | 88 | 1 |
| Shape | 92.78 | 91.30 | 1,358 | 2 |

All timing witnesses matched. No full-image alpha changed. The exact
light-shaft study gained 1.02% and 0.60% over Entry, not enough evidence
to justify another compute prepass and cold cache in the shipped path.
The flow arm was exact on these images but did not consistently beat
light-shaft bounds. No uniform specialization was promoted.

## Real-time presentation with Entry at 711a694

Physical 60 Hz, 2× Apple M2 display; awake and unmirrored, no screen
sharing. WebKit ran in an isolated visible WebView. The old and new native
arms are separate instrumented builds of the original demo engine at
5d08556 and the current 715c313 engine. They are not the installed binary.
Each ran alone for eight seconds in the order below at 1,283 × 779. The
elapsed Passage clock drove the camera including skipped callbacks. The
largest pose error against the reference replay was 8.89 × 10⁻¹⁶ or less.

| Steady interval [1,6) s | Events | FPS | p95 / p99 / max interval (ms) | Missed refresh estimate | p95 nextDrawable (ms) |
|---|---:|---:|---:|---:|---:|
| WebKit callbacks | 230 | 46.00 | 24 / 25 / 25 | — | — |
| Original presents | 230 | 45.95 | 33.33 / 33.33 / 50 | 70 | 4.56 |
| Entry presents | 300 | 60.00 | 16.67 / 16.67 / 16.67 | 0 | 1.21 |
| Entry presents | 300 | 60.00 | 16.67 / 16.67 / 16.67 | 0 | 1.06 |
| Original presents | 200 | 40.07 | 33.33 / 33.33 / 50 | 99 | 9.21 |
| WebKit callbacks | 179 | 35.73 | 29 / 30 / 31 | — | — |

These are actual drawable presents on Metal, not command completions.
WebKit only exposes requestAnimationFrame here; its callback cadence is
a proxy, **not measured presents**. Both ends of each counted interval
had to fall within the steady window. Entry had zero steady busy skips,
drawable failures or dropped presents. The original had 70/98 busy skips.
Including startup and edits, Entry presented 477 frames in each run with
2/1 submitted draws never presented. First present was 118/70 ms after
startup; seed edits took 68/87 ms and light edits 68/70 ms to reach the
screen. These transitions still cost more than one refresh. A 60 Hz
presentation limit is not a renderer throughput score.

## Moving-family guard at 142e6cb

**Not promoted. No timed run.** This was a different workload from the
Sun gate. All 64 comparisons completed. All 28 eligible selections
dispatching to new programs were observed. The unchanged Cumulus path
remained exact but every other candidate had at least one history-alpha
difference, so the speed screen stopped at the comparison stage.

| Kind | Different final pixels | Different history pixels | Maximum history alpha delta / 255 |
|---|---:|---:|---:|
| Cumulus | 0 | 0 | 0 |
| Cumulonimbus | 53 | 55 | 1 |
| Cirrus | 679 | 837 | 1 |
| Lenticular | 17 | 18 | 1 |
| Mammatus | 28 | 25 | 1 |
| Stratocumulus | 149 | 150 | 1 |
| Supercell | 60 | 43 | 1 |
| Sea | 67 | 73 | 2 |

Each row covers three 1,283 × 779 draws and five 192 × 117 draws.
Final alpha was unchanged; the maximum RGB difference was 1/255.
Quality and inspection fallbacks were exact. The positive-blend guard
also selected the correct original program, but read the **prior**
specialized history on the same surface. That history propagated into
one Cirrus and two Stratocumulus final pixels, included above. Checking
only the current draw's dispatch would miss this regression.

## Presentation queue at 65f4217

Eight isolated, visible passes used the same Entry engine, physical 60 Hz
M2 display, Passage playback, seed edit and light edit as the real-time
flight above. Each number below comes from a Metal drawable's actual
presentation time. Delay begins at the render callback, **not** a physical
input event. Latency and cadence are measured independently: callback delay
uses the submitting callback in [1,6) seconds; a steady present gap needs
both presentation endpoints inside [1,6).

| Order | Requested path | Steady presents | Missed refresh estimate | Delay p50 / p95 ms | Present gap p99 / max ms | First visible ms |
|---:|---|---:|---:|---:|---:|---:|
| 1 | Standard view link | 297 | 3 | 81.78 / 82.59 | 33.33 / 33.33 | 116.14 |
| 2 | Two drawable slots | 190 | 110 | 97.38 / 114.64 | 50.00 / 50.00 | 99.47 |
| 3 | Metal link, one frame | 300 | 0 | 49.96 / 50.05 | 16.67 / 16.67 | 66.57 |
| 4 | Metal link, two frames | 299 | 1 | 66.62 / 66.71 | 16.67 / 33.33 | 66.58 |
| 5 | Metal link, two frames | 300 | 0 | 49.95 / 50.04 | 16.67 / 16.67 | 66.58 |
| 6 | Metal link, one frame | 300 | 0 | 49.95 / 50.05 | 16.67 / 16.67 | 66.59 |
| 7 | Two drawable slots | 146 | 152 | 98.15 / 114.51 | 50.00 / 50.00 | 116.13 |
| 8 | Standard view link | 299 | 1 | 66.13 / 66.15 | 33.33 / 33.33 | 99.47 |

Requesting one frame improved the median delay by 31.82 ms in one order
and 16.18 ms in reverse. It did **not** mean a one-refresh delay. Across
the entire eight seconds the two one-frame runs still dropped 2 / 3
drawables and skipped 1 / 2 busy submissions. The first edited seed
appeared after 66.55 / 83.23 ms; the light edit after 83.21 / 83.23 ms.
All eight camera replays agreed with the reference path within 8.89×10⁻¹⁶.
Reducing the drawable pool instead was counterproductive.
This is a presentation test, not an offscreen throughput result.
Executable SHA-256: `be9c7366dc1fac4839a71479b25d0239c7601ffb56ac00624280c15311a74a8d`.

## Integrated delivery replay at d8606f2

This compares two instrumented app builds, not two queue settings. The
original engine and clock are from 5d08556. The updated build uses Entry
and the integrated Metal display link. A visible, isolated WebKit WebGL 2
window supplies a third timing signal. Each ran solo for eight seconds
at 1,283 × 779 on the same unmirrored 60 Hz, 2× built-in display, without
screen sharing. The camera follows elapsed time, not the frame counter.
Maximum pose error was below 8.89 × 10⁻¹⁶.

| Order | Steady interval [1, 6) s | Events | Events/s | p95 / p99 / max gap (ms) | Estimated missed refreshes |
|---:|---|---:|---:|---|---:|
| 1 | WebKit callbacks | 233 | 46.61 | 24 / 25 / 25 | n/a |
| 2 | Original presents | 219 | 43.89 | 33.33 / 33.33 / 33.33 | 80 |
| 3 | Updated presents | 299 | 59.80 | 16.67 / 16.67 / 33.33 | 1 |
| 4 | Updated presents | 298 | 59.60 | 16.67 / 16.67 / 33.33 | 2 |
| 5 | Original presents | 187 | 37.33 | 33.33 / 33.33 / 33.33 | 113 |
| 6 | WebKit callbacks | 169 | 33.74 | 31 / 33 / 33 | n/a |

Rates use the elapsed span of observed events. Both endpoints of each
gap must lie inside the steady window. Browser callbacks are not physical
presents. Neither signal measures unthrottled rendering throughput.

The updated build had no busy skips during steady flight. Across all
eight seconds it presented 476 frames in each run, with 2 / 3 unpresented
drawables and 2 / 2 busy skips. One unpresented drawable in the reverse
run fell inside the steady interval. First presentation took 66.57 /
66.50 ms. The seed and light edits both took 83.21 / 83.14 ms to appear.
Steady callback-to-presentation delay (median) was 66.64 / 66.63 ms,
versus 61.44 / 82.79 ms with the original. The isolated queue experiment's
50 ms median therefore did not repeat here. Frame pacing improved in both
orders; latency did not. This is not end-to-end input latency.

Executable SHA-256:
- Original: `17671e8b3f983a9a8606aca42317ae0fb4a2909dbbee8d8a928b7baa1d67280a`
- Updated: `db9530d08b9a4cf17882816e0c92fbe9eaada0454ba60be453c19120d5666a25`

### Camera timing across actual deliveries

On a steady 60 Hz display, an authored flight normally advances by about
16.67 ms between displayed frames. A 33.33 ms presentation gap followed
by a 33.33 ms camera step means a missed refresh, not a second clock
error. A 16.67 ms step across the same gap means the camera advanced
less than the display time that elapsed.

For the integrated replay above, count an interval as a motion mismatch
when its camera advance differs from its presentation gap by more than
half a nominal refresh. Exclude dropped drawables and both window edges.
Count unusually long gaps separately (at least 1.5 refreshes).

| Arm | Motion mismatches / intervals | Long gaps | Long gaps where both adjacent GPU durations fit one refresh |
|---|---:|---:|---:|
| Original, forward | 145 / 218 | 80 | 0 |
| Updated, forward | 1 / 298 | 1 | 1 |
| Updated, reverse | 1 / 297 | 2 | 2 |
| Original, reverse | 51 / 186 | 113 | 0 |

All three remaining long gaps were 33.33 ms. The adjacent commands took
14.51–15.33 ms of GPU time. This does not establish why a display deadline
was missed: command start, queueing and compositing still matter. No
physical camera timing is inferred from the WebKit callback series.

## Low-memory subcell screen

**Keep Entry.** On the M2, neither candidate improved the complete
108-frame sequence in both run orders. These are Metal-only serial
measurements: there is no paired WebKit run or new browser speedup.

The [subcell study](README.md#low-memory-subcell-study) built a packed
2,867,200-byte occupancy buffer three times in each candidate run, once
per field generation. The 11-image admission check matched all 10,994,027
pixels of final and history on Wide and Bits. Gap changed **both**
digests on 10 of 11 images and was not timed. Each of the six timed
processes selected its intended pipeline 124 times. All RGB witnesses
matched, including startup and warm-up.

| Path | Whole FPS | Approach FPS | Interior FPS | Departure FPS | p95 ms | p99 ms |
|---|---:|---:|---:|---:|---:|---:|
| Entry | 91.73 / 90.97 | 91.87 / 91.81 | 75.27 / 74.18 | 117.16 / 116.23 | 13.64 / 13.95 | 14.07 / 13.99 |
| Wide | 91.10 / 91.18 | 90.31 / 90.81 | 75.14 / 75.05 | 116.96 / 116.77 | 13.93 / 13.93 | 14.12 / 14.02 |
| Bits | 91.48 / 91.57 | 89.68 / 89.94 | 76.64 / 76.73 | 116.34 / 116.14 | 13.56 / 13.63 | 14.70 / 13.80 |

Values are forward / reverse. Bits improved the interior by 1.82% /
3.44% but slowed the approach by 2.38% / 2.04%. The full-sequence
changes were −0.27% / +0.66%. First draws (excluded from the warm
score) took 49.09 / 37.76 ms for Entry, 42.43 / 38.62 ms for Wide and
43.81 / 40.03 ms for Bits. No live presentation timing is implied.
Executable SHA-256: `1e13984e2bbe2b0a66ccbea2c7e1931ed839e867e88f39ae0cdd33fae0696af7`.

## Dynamic moving-family screen

A separate Metal-only study compared the previous automatic dispatch
with an extended empty-interval path. It did **not** change the fixed
Sun-gate score or benchmark WebKit. All 224 draws used the same
1,283 × 779 drawable, scene data, camera, seed, timing and quality as
the [previous eight-family study](#moving-family-guard-at-142e6cb).
Within each family we measured 12 Home and 12 guide draws, after
excluding four initial Home draws. Every process ran by itself. Rates
are frames divided by summed wall time, not averages of per-shot FPS.

1. Keep the family and quality uniforms dynamic. Folding even the
   diagnostic or blend uniforms changed some image or history hashes.
   A saturation-only variant did match, but changed overall FPS by
   −4.0% and +5.2% in opposite orders. It was not selected.
2. Use a conservative field-occupancy box with the proper span and
   motion limits of each nonrepeating formation. Keep both mirrored
   decks on the original path. For exterior Cumulus use the existing
   specialized fragment without its inside-only tile refinement.
3. Testing the lower bound inside each iteration changed three final
   and five history digests. **Rejected.** Instead, Front executes the
   original step recurrence up to the lower bound in a separate loop.
   It keeps the original integration loop and sample sequence thereafter.

The Front screening build matched all 64 final and 64 history buffers
(24,885,528 pixels each), including a blend following an eligible draw.
It used the new path 22 times. All 224 one-pixel witnesses and input
contracts agreed in both timing orders. These are screening results,
not a complete image comparison of the 224 timed poses.

| Warm serial FPS | Base forward | Front forward | Base reverse | Front reverse |
|---|---:|---:|---:|---:|
| Cumulus | 68.32 | 100.95 | 67.65 | 98.27 |
| Cumulonimbus | 40.18 | 69.23 | 36.63 | 67.61 |
| Cirrus | 28.39 | 39.08 | 24.41 | 37.33 |
| Lenticular | 34.78 | 47.46 | 29.47 | 44.86 |
| Mammatus | 34.35 | 51.04 | 29.19 | 48.77 |
| Stratocumulus (unchanged) | 34.54 | 32.76 | 29.20 | 31.43 |
| Supercell | 33.56 | 53.52 | 28.43 | 50.86 |
| Sea (unchanged) | 36.27 | 34.53 | 31.44 | 32.82 |
| All 192 draws | 36.54 | 47.40 | 31.69 | 45.33 |

The two orders were Base → Front and Front → Base. Aggregate p95
fell from 38.33 to 32.54 ms and from 44.94 to 33.98 ms. Warm FPS for
the six eligible Home views rose from 37.97 to 65.74 and 33.28 to
62.61. Initial renderer setup took 26.58 / 20.69 ms for Base and
25.04 / 23.93 ms for Front. The control itself drifted across orders,
including on the untouched decks. Do not treat either order as an
isolated forecast, a display refresh rate or a fixed-flight speedup.

Plan SHA-256: `41f6b12b5733310febcf91ee4f53b8883bcab391356a2d8dae33594e90b9f57a`.
Screen executable SHA-256: `3471f9140802876ba8d09339cc1166e6ba83796bd8822e059c5eb4eff48171a4`.

## Expanded moving volumes on M2

The [moving-volume audit](README.md#extended-moving-coverage-image-audit-then-metal-timing)
ran on the same Apple M2 with one executable. Base retains the existing
inside-Cumulus acceleration. Front adds a conservative interval for
eligible moving views of the six non-repeating families, including views
from outside the volume. Flight, light, noise and pixel resolution are
unchanged. This measures **Metal against Metal**, not the fixed Sun test
against WebGL or actual display refresh.

All 352 full final images **and** all 352 continuation histories matched
byte for byte (226,989,296 pixels per buffer). Arguments, cache counts,
and history indices matched. Both paths used the original acceleration
on 12 draws. The new path added 198 eligible draws (157,144,890 pixels);
142 retained fallback. Each arm also reproduced all 24 full-size views
shared with the earlier screen.

The two serial orders used 224 poses each. Exclude four startup draws
per family and score the other 192 at 1283 × 779. P95 and p99 below are
whole-frame wall times; cold is the mean of the eight first draws.

| Order | Path | Overall FPS | Six families FPS | Mirrored FPS | p95 / p99 ms | >33⅓ ms | Cold ms |
|---|---|---:|---:|---:|---:|---:|---:|
| 1 | Base | 35.50 | 36.32 | 33.24 | 38.34 / 38.79 | 14 | 45.20 |
| 1 | Front | 43.16 | 50.68 | 29.87 | 35.67 / 36.57 | 38 | 35.18 |
| 2 | Front | 40.54 | 47.71 | 27.94 | 38.13 / 39.63 | 54 | 37.50 |
| 2 | Base | 28.86 | 29.23 | 27.80 | 50.33 / 51.37 | 143 | 48.79 |

All six eligible families improved in both orders. Overall throughput
rose 21.6% and 40.5%, respectively. The two unchanged mirror paths
varied by −10.1% and +0.5%. They accounted for 26 of the 38 slow draws
in the first Front run. The number of slow draws on the **132 newly
enabled scored views** fell from 14 to 12 and from 106 to 12. The
machine's rate varied considerably even on the same control. These
results do not promise a fixed gain, 60 Hz delivery, or fewer slow
frames in every run. All 224 RGB probes matched across all four runs.

Study source: `e6cf914`. Executable SHA-256:
`d1ccb3eb45741fe6dc4ef35220e4a081ef2e6ada3c56877722da63d8c08f708a`.

## Mirrored layers: Apple M2 audit and timing

The optional `--decks` arm is verified on this workload but is not
selected in production. The two mirrored families still use fallback
in the production renderer. The added pass computes a conservative
tile interval in reflected space.

The [three-arm native audit](README.md#mirrored-layer-extension-separate-experiment)
compared Base, Front and Decks. Each completed 352 draws. Every full
final image and continuation history, including alpha, was identical
across arms: **226,989,296 pixels per plane**. Draw arguments, cache
counts, buffer extents and history indices also matched. Decks enabled
70 additional draws over Front: 56 full-size poses and 14 edge cases.
It retained all earlier accelerated draws, and 72 draws still used
fallback. The two control arms also matched the earlier independent
Base/Front audit.

After parity passed, the same executable ran Front → Decks → Decks →
Front. It drew 224 frames per run at 1283 × 779 and timed 192 after
excluding the first four draws per family. The 48 newly enabled mirror
draws are also shown separately. All four runs matched every RGB
witness and had zero scored draws above 33⅓ ms.

| Run | Path | All eight families FPS | Newly enabled mirrors FPS | Wall p95 / p99 ms |
|---:|---|---:|---:|---:|
| 1 | Front | 49.31 | 36.21 | 31.81 / 32.48 |
| 2 | Decks | 52.92 | 43.99 | 31.73 / 32.35 |
| 3 | Decks | 52.35 | 43.61 | 32.07 / 32.62 |
| 4 | Front | 49.67 | 36.41 | 32.02 / 32.36 |

Aggregate throughput improved **7.33% and 5.39%** in the two orders.
The newly enabled mirror draws improved **21.49% and 19.77%**;
both mirrored families improved in both orders. The six other families
keep the Front dispatch; measured per-family differences on their
unchanged path ranged from −2.40% to +1.70%. This is an offscreen
**Metal-to-Metal** comparison, not display delivery or a new WebGL
gate result. Decks was not tested as part of the production renderer
or on other GPUs.

Study source: [c5cb4e4](https://github.com/pcopu/cloud-lab-metal/commit/c5cb4e4c1d4182105dee0ed05838c51c88914740).
Timing executable SHA-256:
`ee49d84e2528870590cda9b0dfb964e1fd912d5b396db6b4a2f7a6eb930d9b5d`.
Plan SHA-256:
`41f6b12b5733310febcf91ee4f53b8883bcab391356a2d8dae33594e90b9f57a`.

In a separate, offline WebGL 2 oracle replay, substituting those intervals
for the two mirror families left full images and continuation histories
unchanged on 88 draws (56,747,324 pixels per buffer, 70 newly eligible).
This included 56 full-resolution poses. A Float32 replay of the authored
interval arithmetic and an independent host calculation disagreed on
the **bounds** of 149 of 223,988 tiles. All 36,688 visible pixels of
those tiles were checked against the unculled ray loop. No occupied
sample was omitted among 1,254,292 skipped out of 4,428,853 tested steps.
A deliberately empty interval failed the same check on all 256 pixels of
a selected occupied tile. This checks the selection model independently
of the M2 experiment.

An independent, **cloud-only** comparison of `--twins` split a layer's
surviving interval around its longest certified gap, measured in bands.
The selector retained all contributing samples observed across 3,440,640
rays at the original pixel coordinates of 56 poses. The number of
primary advection/field attempts fell from 272,271,461 with the
single-interval variant to 195,828,274, a reduction of 28.08%.
That is not a time saving: the extra tile work and per-step condition
can offset it.

The packed eight-byte tile decode reproduced all four bounds for
223,988 tiles. In a separate whole-frame WebGL replay, all 88 draws
matched the unculled image, history, probes and host records (440
records, 454,683,584 binary bytes). Deliberately widening just the
internal gap to cover both clouds changed both image and history on
the two reset draws. These are controls for the proposed optimization,
not a Metal GPU result. The four-arm [Apple GPU check](README.md#mirrored-layer-extension-separate-experiment)
is required before timing.

## CPU seed generation on Apple M2

The [seed study](README.md#cpu-seed-edits-experimental) compared the
current serial builder and the experimental disjoint-Z builder in one
optimized native executable. Each order covered all eight families and
ten seeds, including 0 and UInt32.max. All **80 pairs and 80,655,780 bytes
per order** matched: the complete voxel volumes, packed Float32 lobe
records and Float64 offsets. Timing includes dispatch, but excludes the
equality checks. The striped builder was faster in all 160 timed pairs.

| Order | Serial median ms | Striped median ms | Median ratio | Serial p95 ms | Striped p95 ms |
|---|---:|---:|---:|---:|---:|
| Forward | 3.0581 | 0.7339 | 4.17× | 4.8498 | 1.2630 |
| Reverse | 2.8990 | 0.7235 | 4.01× | 4.7087 | 1.1239 |

The measured gain is for formation generation on the CPU, not GPU
bakes, seed-to-display latency or frame throughput. The app and library
still select the serial builder. The study does not cover concurrent
renderer workloads or other Apple devices.

Study source: [fc4955e](https://github.com/pcopu/cloud-lab-metal/commit/fc4955ebd7d4108dc962d47139d9cd4217d5a2e9).
SeedProbe executable SHA-256:
`468b7817edd84adffe78db90e30a5cc6c9139752e766f33635ee3aa8346c8639`.

## Single-renderer production replay at 42799ec

The [strip-hashed audit](README.md#one-renderer-at-a-time-exact-regression-on-smaller-macs) compared two
serial processes on Apple M2. The first ran the unaccelerated Metal
renderer. The second ran production dispatch, including the six moving
families. Both executed all **193 consecutive draws**, not just timed
poses or isolated stills. All 193 final-image hashes and all 193
continuation-history hashes matched, including every alpha byte.
Each plane contained 125,515,131 RGBA pixels across the sequence.
The same 386 hashes also matched a prior independent run of the
`715c313` renderer. The draws agreed with the host replay on uniform
bytes, write index, target extent and cache rebuild counts.

Production used the accelerated path on 152 draws and the fallback on
41. The earlier renderer used 145 accelerated draws in this sequence.
The seven additions were `at-wall`, five family views (cirrus,
cumulonimbus, lenticular, mammatus and supercell), and `route-passage-49`.

Only one renderer and one 344,064-byte strip buffer were live per
process. The highest sampled Metal device allocation was 54,722,560
bytes in control and 56,295,424 bytes in production. These are sampled
device allocations, **not** process RSS, FPS or a browser comparison.

Executable SHA-256:
`7291f3592ada6834da9e9b9fc36df3d65cad1abbe0544270225b7846b7e2e454`.

## Eight families against WebGL 2 on the same M2

[Mixed replay procedure](README.md#moving-families-versus-webkit-separate-from-sun-gate).
This is **not** the 124-draw Sun gate. The separate 224-draw program
uses eight 28-draw blocks. Count 24 draws per block after four cold
and warm-up draws, for 192 timed 1283 × 779 views per run. Serial
offscreen wall time through completion, not callbacks or display FPS.

| Run | Backend | FPS | Median ms | p95 ms | p99 ms | >33⅓ ms | Setup ms |
|---:|---|---:|---:|---:|---:|---:|---:|
| 1 | WebKit | 36.66 | 27.00 | 38.00 | 38.00 | 15 | 1745.00 |
| 2 | Metal | 48.97 | 18.33 | 31.93 | 33.11 | 0 | 32.46 |
| 3 | Metal | 46.50 | 19.87 | 33.02 | 34.35 | 8 | 26.13 |
| 4 | WebKit | 30.91 | 32.00 | 45.00 | 46.00 | 73 | 77.00 |

Metal improved aggregate throughput **33.6% and 50.4%** in the two
orders. Setup is the harness-reported ready interval, not a frame
time. The first browser setup was much slower than its subsequent
launch. Each pair below shows WebKit → Metal FPS, even when Metal
ran first.

| Family | WebKit first | Ratio | Metal first | Ratio |
|---|---:|---:|---:|---:|
| Cumulus | 45.03 → 102.04 | 2.266× | 43.96 → 100.06 | 2.276× |
| Cumulonimbus | 40.54 → 70.08 | 1.729× | 36.14 → 68.40 | 1.892× |
| Cirrus | 28.07 → 39.85 | 1.420× | 23.72 → 38.13 | 1.608× |
| Lenticular | 38.40 → 48.59 | 1.265× | 31.83 → 46.05 | 1.447× |
| Mammatus | 35.66 → 52.82 | 1.481× | 29.23 → 49.91 | 1.707× |
| Stratocumulus | 37.68 → 34.21 | 0.908× | 30.65 → 32.13 | 1.048× |
| Supercell | 33.66 → 56.13 | 1.668× | 27.30 → 52.99 | 1.941× |
| Sea of clouds | 39.34 → 36.17 | 0.919× | 31.91 → 33.93 | 1.063× |

The six non-repeating families together reached 1.562× and 1.748×
WebKit throughput. The two mirrored families still use fallback:
0.913× and 1.055×. They did **not** beat WebGL consistently. Nor does
the Cumulus **subset** imply 2× on the full Sun workload. Every RGB
probe matched across both backends and both orders, one sampled pixel
per draw (224 per run), not an all-pixel WebKit comparison. Both Metal
arms used the same executable as the 352-image moving-family audit.

WebKit control executable SHA-256:
`f92ed445788e03d72b74f32af8744bd69aea8ff525ebd3f667b53fe7656f9e9a`.
Metal executable SHA-256:
`d1ccb3eb45741fe6dc4ef35220e4a081ef2e6ada3c56877722da63d8c08f708a`.
Replay plan SHA-256:
`41f6b12b5733310febcf91ee4f53b8883bcab391356a2d8dae33594e90b9f57a`.
