# Cloud Lab 1:1 Metal port

**Goal.** Run the same Cloud Lab scene on Metal and get the same result as WebGL 2. Preserve the inputs, defaults, camera paths, rendering order, intermediate data, diagnostics and visible output. Change only what the graphics API and host language require.

**Status.** The [native implementation](metal/README.md) runs on Metal. The [comparison record](metal/PARITY.md) distinguishes passing checks from unresolved visual differences. The reference is Lovis Odin's [cloud-lab at f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b). Keep the original [engine](engine/README.md), [example](examples/index.html) and [tests](tests/engine.test.mjs) runnable for side-by-side comparisons.

The deliverable is one Metal renderer with Swift equivalents of the existing host functions and Metal Shading Language equivalents of the GLSL programs. Use an `MTLTexture` as the canvas destination. Keep the clock, camera and frame loop under caller control. The port adds no new effects, presets, quality modes or product integrations.

## Source map

| Reference | Metal port | What must match |
| --- | --- | --- |
| [library.mjs](engine/library.mjs) | Swift scene and camera functions | `clouds`, `lighting`, `defaults`, `scene`, `direction`, `orbit` and `frame`. Preserve identifiers, units, fallback values and aspect-dependent framing. |
| [forms.mjs](engine/forms.mjs) | Swift seed generator and scaffold builder | Random number sequence, recipe order, offsets, ellipsoids, blend widths and quantized distance bytes. |
| [noise.mjs](engine/noise.mjs) and [cells.dat](engine/cells.dat) | Same noise bytes uploaded to a Metal 3D texture | Preserve the existing offline generator, channel order, voxel layout and repeating sampler. |
| [volume.glsl](engine/volume.glsl) | Shared Metal shader functions | World-to-volume coordinates, noise lookups, masks and all eight family-specific erosion functions. |
| [bake.glsl](engine/bake.glsl) | Field and lighting compute kernels | Evaluate each voxel at its center. Preserve the formulas, explicit mip levels, channel packing and quantization between passes. |
| [trace.glsl](engine/trace.glsl) | Full-screen Metal fragment shader | Sky, ray bounds, airflow, scattering, extinction, haze, shadows, inspection passes, jitter, film curve and history blend. |
| [samples.mjs](engine/samples.mjs) | Point rendering and profile readback | Ellipsoid rings, voxel samples, additive blending, clipping and the 256-sample probe. |
| [index.mjs](engine/index.mjs) | Swift renderer, Metal pipelines and lens shader | Initialization, resources, cache keys, draw order, stills, profiling, lens effects and teardown. |
| [camera.mjs](examples/camera.mjs), [experiences.mjs](examples/experiences.mjs) and [index.html](examples/index.html) | Equivalent flight example | Preserve six motion presets, guided and manual camera behavior, timing, pause and resize. Keep the example separate from the engine. |

## 1. Freeze the WebGL reference

- [ ] Run `node --test tests/*.test.mjs`. Serve the checkout with `python3 -m http.server 8765 --bind 127.0.0.1` and open `http://127.0.0.1:8765/tests/stability.html` to run the [GPU check](tests/stability.html).
- [ ] Record scene parameters, camera, viewport, time, quality, history settings and draw sequence with every reference capture. Begin with `cumulus`, `gold`, seed `18`, the authored camera and times 0 and 10 seconds. Capture 1280 x 720 and 720 x 1280.
- [ ] Save the first frame with accumulation off, a sequence with accumulation on and an eight-sample still separately. Retain intermediate field slices, light probes and pre-lens RGBA values to isolate the first divergent pass.
- [ ] Add a failing comparison before implementing each corresponding Metal step. Verify that it fails for the expected reason, implement the step and rerun the comparison. Keep expected outputs tied to the pinned WebGL source.

Two byte-level checks from the pinned revision give the first tests fixed targets.

| Data | Bytes | SHA-256 |
| --- | ---: | --- |
| `buildForm('cumulus', 18).data` | 1,003,520 | `fcca218d91ffe13df0048a9dbff10edd98c67c6c859945461f86d3b73a5c59ca` |
| `engine/cells.dat` | 3,538,944 | `1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf` |

## 2. Match the scene and camera

- [ ] Mirror JavaScript's unsigned 32-bit seed conversion and wrapping integer operations. Use double precision for the CPU recipe and preserve the original points of conversion to floats and bytes. Seed 18 must produce 225 cumulus ellipsoids with seven floats per record. Verify the 28-byte stride on the GPU.
- [ ] Check seed 0, seed 19, the maximum unsigned seed and negative input wrapping. Compare the scaffold bytes and offsets for every family. Changing only the light must preserve the cloud.
- [ ] Match kilometers, Y up, +Z forward at zero rotation, yaw/pitch/roll in radians, vertical field of view and light controls in degrees. Check center and corner rays in both orientations. Account for the WebGL bottom-left pixel origin exactly once, including jitter, grain and readback coordinates.

## 3. Reproduce the texture pipeline

| Resource | Dimensions | Metal format | Sampling |
| --- | --- | --- | --- |
| Noise | 96 x 96 x 96 | `.rgba8Unorm` | Linear, repeat on all axes |
| Scaffold | 112 x 80 x 112 | `.r8Unorm` | Linear, clamp to edge |
| Eroded field | 160 x 112 x 160 | `.rg8Unorm` | Linear with mipmaps |
| Light cache | 96 x 72 x 96 | `.rgba8Unorm` | Linear with mipmaps |
| Two alternating history targets | Canvas width x height | `.rgba8Unorm` | Linear with mipmaps, clamp to edge |

- [ ] Replace WebGL's four-slice framebuffer writes with one Metal thread per voxel. Generate field mipmaps before computing light and light mipmaps before tracing. Mirror X and Z for the field and light textures of `sea` and `stratocumulus`. Clamp other axes and families.
- [ ] Match cache invalidation exactly. Family or seed rebuilds the scaffold, field and light. Erosion rebuilds field and light. Density or sun direction rebuilds light. Moving the camera or advancing time reuses the volumes. Test the number of rebuilds for each change.
- [ ] Compare the field's two channels and the light cache's four channels independently. Test tile boundaries, explicit LOD lookups and the top and bottom of the cloud.

## 4. Match every frame and public operation

- [ ] **Draw.** Preserve the original `draw` defaults of quality 1, accumulation enabled and history 0.88. Match all three quality levels, original step sizes, early exits, fine erosion, wind, shear, lift and swirl. Keep the original sample intervals through clear air. Using the warped density field as a safe distance can skip thin backlit wisps.
- [ ] **History.** Match the jitter sequence, subpixel offsets, blend weights and reset conditions in `index.mjs`. Test changes to camera, scene, quality and size, explicit accumulation disablement, and passes 5 and 6. Preserve transmittance in intermediate alpha.
- [ ] **Finish.** Apply the original film curve before history blending. Draw construction points when selected, generate image mipmaps and reproduce the lens pass in order. Check denoising, sharpening, bloom, fine shafts, grain and opaque final alpha. Avoid an extra sRGB conversion or tone map.
- [ ] **Still.** Match `still` at quality 2 with a fresh first sample, history weight 1 and eight samples by default. Test one, three and eight samples at fixed time.
- [ ] **Inspect.** Preserve passes 0 through 6 in order. Test composite, distance field, density section, sun visibility, direct-light comparison, ellipsoids and voxels. Match `slice`, `reveal` and `assembly` at endpoints and intermediate values.
- [ ] **Profile and dispose.** Return no profile before the first draw. On demand return the current lobe records and 256 RGBA8 samples along the original axis. Compare all 1,024 probe bytes. Keep readback out of ordinary draws. Verify repeated disposal and fresh initialization.

## 5. Prove parity

- [ ] Render all 56 cloud and light combinations. Exercise portrait and landscape framing, an interior camera, mirrored decks, backlighting, zero wind and animated frames. Compare each pair in the same color encoding and pixel orientation.
- [ ] Replay [the moving-wisp test](tests/stability.mjs) with its exact ten cameras, times and 16 x 13 sample regions at 1920 x 1080 and three samples per still. Each rounded mean luminance must be between 115 and 190 inclusive. The largest change between adjacent frames must be at most 12.
- [ ] Verify the 54-second flight loop, guided-to-manual handoff, all six motion presets and the original `passage` example. Match its resolution cap, reduced-motion start, Pause/Fly behavior and playing versus paused quality settings.
- [ ] Require exact agreement for discrete behavior and deterministic byte fixtures. For GPU images, report the maximum and mean absolute channel error, changed-pixel count and difference images. Investigate discrepancies at the earliest divergent pass. Document any unavoidable device-specific rounding with evidence from repeated reference runs.
- [ ] Run the original tests and the Metal comparisons from a clean checkout. Confirm the Metal renderer runs independently of WebGL. Record the GPU, OS, shader compiler settings and reference revision with the results.

**Completion rule.** Every row in the source map must have a passing comparison. Any unexplained visual difference, missing operation or changed default remains an open porting issue.

## Upstream permissions

The pinned source has no license file. [Upstream PR #2](https://github.com/lovisdotio/cloud-lab/pull/2) proposes MIT terms. Verify the applicable license or obtain permission from the author for translation and redistribution of the engine and noise data before publishing a derived implementation. Preserve attribution and required notices.
