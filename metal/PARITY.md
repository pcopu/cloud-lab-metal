# Metal comparison record

**Verdict: not yet pixel-identical.** The native library renders without WebGL. All 175 draw records, cache counters and packed lobe comparisons in the four completed same-device groups match. Repeating each group on its own backend changed **zero** captured pixels. Comparing the two APIs changed 516 out of 683,856 final pixels. The strict comparator returns nonzero in all four groups. No tolerance or image rescaling was used.

This is evidence for the [implementation plan](../METAL-PORT-PLAN.md), not a finished release. See [how to reproduce](README.md) for the commands and [the replay inputs](tools/cases.mjs) for exact camera, frame, time, resolution and sampling choices.

## What ran

- WebGL source: Lovis Odin's [f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b), with the original eight Node checks passing. The independent Chromium/SwiftShader run of the original stability page produced **138, 141, 139, 140, 138, 139, 139, 139, 138, 139** (peak jump 3, permitted 12). Those are WebGL observations, **not** Metal measurements.
- Swift CPU validation on Linux: 40 formations (eight families and five seed inputs), 40,326,944 matching scaffold and lobe bytes, plus the original 3,538,944-byte noise resource. The seed-18 cumulus case has 225 records at 28 bytes each. All 58 scene cases matched. The camera replay covered 24 framing cases, 120 rays, 216 flight positions, 18 control sequences with six routes and 32 observations of the separate Passage example. Maximum observed double-precision camera error was 7.11e-15 (limit 1e-11).
- The six WebGL groups covered 196 output frames and 253 draws including internal still samples. Swift schedule replay matched all 253 draws. A separate [binding replay](tools/check-bindings.mjs) compared 16,457 individual float32 components in 8,867 values from 36 argument slots to live WebGL uniform reads. They matched bit for bit. This replay intentionally performs no rasterization.
- Same-device run: Apple M2, macOS 26.7.3 (25G342), macOS SDK 27.2, Apple Swift 6.4.2, standalone `swiftc -Onone`, runtime MSL 2.4 with fast math and fast functions, linear RGBA8 output. The reference ran in a separate offline, nonpersistent WebKit process with WebGL 2 and GLSL ES 3.00. No browser or WebKit dependency is linked into the renderer. These runs do not establish iOS or other GPU behavior.

### Additional controls

An additional host replay varied only the lists of inputs: 32 seed inputs × 8 families, 9 aspect ratios, 563 times and a 17×13 grid of screen positions. All 258,088,796 scaffold and lobe bytes matched. Across 40,536 flight samples, 15,912 inverse projections and 54 manual-control histories, the largest camera difference was 1.07e-14. This broader sweep is supplemental; the checked-in default replay remains the 40-formation run.

The [six-group repeat check](tools/check-suite.mjs) on Chromium 151 with SwiftShader found **zero** differences across 196 frames, 253 scheduled draws and 39,851,856 final pixels. For the two full-resolution groups one side used uninterrupted captures and the other used four authored resets and ten separate three-sample stills. The 39,168,000 full-resolution final pixels, pre-lens buffers, probes and requested slices repeated exactly. This checks that reset boundaries preserve reference behavior; it is not a claim of Metal parity.

## Same-device comparisons

Each row compares the first complete WebKit run with the first complete Metal run. Two more runs per group independently verified repeatability. “Exact” counts entire byte-identical final frames. Max and mean absolute errors are RGBA **byte levels** on a scale of 0–255, calculated over all pixels, including unchanged ones.

| Group | Frames | Exact | Changed final pixels | Max RGBA | Mean RGBA |
| --- | ---: | ---: | ---: | --- | --- |
| Smoke, 64×36 | 11 | 6 | 12 / 25,344 | 1, 2, 1, 0 | 0.00011837, 0.00039457, 0.00007891, 0 |
| Cache, 48×27 and portrait | 21 | 11 | 23 / 27,216 | 2, 2, 2, 0 | 0.00047766, 0.00025720, 0.00029394, 0 |
| Inspect, 64×36 | 22 | 19 | 5 / 50,688 | 1, 2, 2, 0 | 0.00001973, 0.00005919, 0.00005919, 0 |
| 56 cloud/light pairs, 96×54 and portrait | 112 | 36 | 476 / 580,608 | 3, 4, 3, 0 | 0.00040475, 0.00043403, 0.00031174, 0 |
| **Completed groups** | **166** | **72** | **516 / 683,856** | **3, 4, 3, 0** | **0.00036850, 0.00039774, 0.00028369, 0** |

These exercise all seven display passes, slice/reveal/assembly endpoints and midpoints, three quality levels, history reset and reuse, interior and backlit views, mirrored decks, 1/3/8-sample stills, the pre-draw profile, repeated disposal and fresh initialization. They are **not** a substitute for the authored full-resolution and moving-wisp runs.

| Captured stage | Different buffers | Changed samples | Max by channel | Mean by channel |
| --- | ---: | ---: | --- | --- |
| Field RG | 35 / 90 | 131 / 1,612,800 | 1, 1 | 0.00003348, 0.00004774 |
| Light RGBA | 34 / 90 | 276 / 622,080 | 1, 1, 1, 1 | 0.00014146, 0.00022505, 0.00001768, 0.00005948 |
| Profile RGBA | 4 / 166 | 6 / 42,496 | 0, 1, 0, 0 | 0, 0.00014119, 0, 0 |
| Pre-lens history RGBA | 122 / 166 | 466 / 683,856 | 2, 3, 2, 2 | 0.00022373, 0.00023982, 0.00018279, 0.00022081 |
| Final RGBA | 94 / 166 | 516 / 683,856 | 3, 4, 3, 0 | 0.00036850, 0.00039774, 0.00028369, 0 |

Field and light comparisons sample the first, middle and last Z slices when requested, not whole 3D textures. The reports contain 289 nonzero residual images. Each PNG was decoded and its dimensions, checksums and RGB/alpha planes independently checked against the corresponding raw byte differences. Generate them locally with [check-gpu.mjs](tools/check-gpu.mjs); the output shows RGB at left and alpha at right without gain.

## Full-size and optimized captures

The first two sealed authored sequences add **10 landscape frames at 1280×720**, 24 draws. WebKit and native scheduling and lobe records agree. All ten images have at least one difference: **64,300 of 9,216,000 pixels** (0.698%). Maximum absolute differences were 2, 3, 2, 0 levels and means were 0.00344260, 0.00238411, 0.00143522, 0. These single pairs are separate from the twice-repeated groups above. They do not establish the portrait or wisp results.

The later [M2 timing study](Demo/Benchmark/RESULTS.md) compared **two Metal pipelines**, not Metal against WebGL. It found 123 changed pixels in 10,994,027 with a maximum 1-level difference. Its numeric result is not added to the cross-API counts.

## Earliest divergence

In the smoke group's initial frame the first differing **observed** stage is the field, at (58, 52, 80): green 205 in WebGL, 204 in Metal. The light cache differs at (70, 19, 48): red 157 vs 156. The initial final image itself is identical. The matrix's largest final error occurs in the landscape stratocumulus/ember case. The six differing probe samples are green only: mammatus/silver indices 98 and 99 (119→120, 44→45), and sea/dawn index 108 (37→38), in both orientations.

Separate diagnostic runs before sealing exposed a pre-quantization field difference at that location (about 0.80448 vs 0.80109). A controlled conversion ramp agreed for all 17,920 tested texels. Aligning the Metal math mode reduced the smoke result from 53 changed final pixels to 12. Replacing the field/light compute writes with experimental raster writes did not resolve the residual. The native implementation retains one thread per voxel. This narrows the issue to evaluation before or during sampling; it does **not** prove that every difference is unavoidable rounding.

## Capture identity and outstanding checks

The native bundles were built from clean commit `42bc75d470c846935c73bac117730656a1226d68`, tree `5a7470666f71ee97bf072ca303651b35541d6b73`. The captures above predate the faster formation builder and optional trace pipeline. They describe this pinned baseline, not a fresh capture of every later revision. SHA-256 digests for this run:

| Item | SHA-256 |
| --- | --- |
| Native executable | `847851891cbe42b2e46aa108bc9732ee2be8ef3f88349d0d8c92b8cd09924321` |
| Offline WebKit executable | `2683c75a9a391884bdd871f85ef1b8925c1c5d9120d097639da4f53bf9b6ad78` |
| Locally generated Metal source | `3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361` |
| Offline WebGL page | `c0e905286eca7996e53a77031d76ae529fa31f508c2747a419257c18d24d91b1` |

1. Complete the remaining 720×1280 and 1920×1080 pairs and repeat the full-resolution captures. A stopped run without a seal is not counted. Keep independent reset sequences together and check the ten wisp regions as one ordered track.
2. Resolve the residual field, light, probe and image discrepancies. Preserve strict comparisons and retain per-backend repeat evidence for any new candidate.
3. Confirm upstream rights before distributing generated translations, reference data or a derived binary. [Upstream PR #2](https://github.com/lovisdotio/cloud-lab/pull/2) is not a license grant.
