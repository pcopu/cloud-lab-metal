# Metal parity lab

Lovis Odin’s WebGL renderer at [f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b) is the oracle. See the [parity contract](../METAL-PORT-PLAN.md) and [measured results and open differences](PARITY.md). From the repository root, using Node 20+ and Swift 5.9+:

    node --test tests/*.test.mjs
    node metal/tools/reference.mjs
    npm ci --prefix metal/tools --ignore-scripts
    node metal/tools/prepare.mjs
    swift run -c release CloudLabCheck host .parity/swift
    node metal/tools/check-host.mjs

The first command exercises the original engine. The second verifies the source hashes, then writes disposable reference files under .parity/reference. Acorn is a pinned build-time parser, not a runtime dependency. Preparation emits native Swift for the numeric formation recipes, catalogue, camera knots and Metal Shading Language source in ignored Generated folders and stages the original noise bytes as a SwiftPM resource. The resulting library has no JS engine. The last command expects an independent Swift replay under .parity/swift and fails if it is missing or differs. Do not substitute the reference files for the Swift results.

The upstream MIT proposal is [not a grant](https://github.com/lovisdotio/cloud-lab/pull/2). Keep build products, generated translations, noise, screenshots and fixtures local. This tooling neither relicenses the pinned source nor implies permission to distribute a derived build.

The host replay consumes only request.json (families, seeds, views, sample times). It checks every byte in each scaffold and packed 28-byte lobe array, the bundled noise hash, seed wrapping, fallback and overridden scenes, screen projection, six routes and guided-to-manual handoff. Discrete results and scene values are exact; camera math permits an absolute 1e-11 for double-precision trig and interpolation. This is not a Metal GPU result.

The SwiftPM library CloudLabMetal exposes clouds, lighting, defaults, scene, orbit, direction, frame and buildForm. CloudLabFlight is separate: use Camera for interactive controls or Passage to step the standalone example without making the renderer own a clock or user interface.

## Capture WebGL and compare raw passes

The optional reference driver loads Playwright from Node's module path. Install it in a local tools environment (e.g. npm install --prefix metal/tools --no-save --package-lock=false playwright), then install its Chromium or point CHROME at a suitable executable. Set SWIFTSHADER=1 explicitly for a software reference if no hardware WebGL 2 device is available.

    node metal/tools/webgl.mjs smoke
    node metal/tools/webgl.mjs smoke .parity/webgl-smoke-again
    node metal/tools/check-gpu.mjs .parity/webgl-smoke .parity/webgl-smoke-again .parity/repeat --repeat

Repeat with cache, inspect, matrix, authored and wisp. Each group starts with a fresh renderer. The full "all" run instead shares one renderer throughout. The authored and wisp sets intentionally run at full resolution and can be slow on software GL. To generate identical request JSON on a second host without installing a browser, use node metal/tools/request.mjs smoke. Always compare runs made with the exact same request bytes.

The driver observes the original WebGL API calls and reads actual textures using separate framebuffers. It checks pre-draw and reinitialization behavior, records draw and cache state, and saves lobe bytes, a 256-pixel profile, field and light slices, pre-lens history and final RGBA. Output rows follow GL readback order; packed RG fields expand to RG01 for diagnostics. The comparator checks every output, reports independent per-channel maximum and mean absolute byte error and changed-pixel count, and writes PNGs of nonzero differences (RGB left, alpha right). It fails on missing outputs, mismatches, or an out-of-range wisp track. An environment record and a completed-run marker are required on each side.

## Native rendering

Prepare the repository before building with SwiftPM. The renderer uses Apple’s Metal, Foundation and CryptoKit frameworks. The optional windowed demo also uses AppKit and QuartzCore.

Each renderer owns its cached 3D textures and two alternating history targets. Feed one instance from one serial context, pass a single-sample, linear RGBA8 or BGRA8 render target on the same device, and keep the texture alive through completion. For on-screen playback, [attach presentation](Demo/Sources/Sky.swift) to the draw command before it is committed. For dependent GPU work, use the same command queue. Do not supply an sRGB target: the lens already encodes display RGB.

The following offscreen example waits only because it is about to inspect the result.

```swift
import CloudLabMetal
import Metal

// 'device' and 'target' belong to the caller.
let engine = try createCloudRenderer(device: device)
let state = scene(cloud: "cumulus", lighting: "gold", seed: 18)
let view = frame(state.cloud, Double(target.width) / Double(target.height))
try engine.draw(state, camera: view, time: 0,
                options: DrawOptions(accumulate: false), into: target)
try engine.draw(state, camera: view, time: 1.0 / 60, into: target)
try engine.still(state, camera: view, time: 10, into: target)
try engine.waitForCompletion()
let samples = try engine.profile()
engine.dispose()
```

The seven locally generated stages are compiled at renderer initialization. The field and light stages run one kernel thread per voxel, preserving the original four-slice Z arithmetic. Sampling is mirrored on X/Z for the two deck families only. Internal row zero is the original GL bottom edge. Point positions use this same storage order. The final lens maps to the Metal destination's top edge. Validation reverses final readback into GL order; history, profiles, and volume readbacks require no flip. The validation driver handles all readback separately from ordinary frames.

On Apple GPU family 8 or newer, eligible interior cumulus flights can use an
optional ray-range prepass. It groups the **actual** quantized field into
2×2×2 bricks, computes a 3D prefix table, then bounds each 16×16 screen
tile with 32 distance bands. Empty space before and after the occupied
range needs no density lookups. This keeps the original sample sequence
and all postprocessing. A field change invalidates the table even if it
happens while inspecting another pass. The first eligible draw rebuilds
it. The table uses 1,495,908 bytes, plus 8 bytes per screen tile.

Inside the range, the first boundary sample can prove that the next
density mask is entirely full or empty. Only in that case does the
renderer omit the dependent noise lookup. For uncertain samples, it
evaluates the original two reads and expression in the original order.

Only the pinned composite flight shader with quality 0, no history blend
and bounded parameters can use this path. Unrecognized source, unavailable
pipelines or buffers, camera positions near or beyond the box and unsupported
inputs fall back to single-step or general rendering. See the
[algorithm and same-device measurements](Demo/Benchmark/README.md#conservative-volume-envelope-experiment).
No reduction in render dimensions, ray sample density or texture precision
is used to reach the measured frame rates.

Run an observed draw schedule without a GPU, and actual offscreen rendering on Metal, as separate checks:

    swift run -c release CloudLabCheck schedule .parity/swift-smoke .parity/webgl-smoke/request.json
    node metal/tools/check-schedule.mjs .parity/webgl-smoke .parity/swift-smoke
    swift run -c release CloudLabCheck metal .parity/metal .parity/webgl-smoke/request.json
    node metal/tools/check-gpu.mjs .parity/webgl-smoke .parity/metal .parity/differences

A missing GPU is an error, not a passing check. The standalone macOS path below compiles the same renderer source as one validation executable without SwiftPM. It additionally allows an offline, nonpersistent WebKit comparison on the same GPU. No simulator or developer account is involved. The offline page keeps the hash-checked JS functions and shaders; only module linkage and resource loading are replaced. Its CSP disables network loads. No generated source, browser page, noise asset or capture belongs in a commit.

    node metal/tools/native-bundle.mjs .parity/native smoke cache inspect matrix authored wisp
    node metal/tools/offline-reference.mjs .parity/oracle
    (
      cd .parity/native
      shasum -a 256 -c SHA256SUMS
      (cd ../oracle && shasum -a 256 -c SHA256SUMS)
      xcrun --sdk macosx swiftc -Onone main.swift -o Check
      xcrun --sdk macosx swiftc -parse-as-library -Onone ../oracle/ReferenceHost.swift -o ReferenceHost
      ./ReferenceHost ../oracle/reference.html Resources/cells.dat smoke.json gl-smoke
      ./Check metal native-smoke smoke.json
    )
    node metal/tools/check-gpu.mjs .parity/native/gl-smoke .parity/native/native-smoke .parity/diff-apple

Use fresh output folders for each run. For other groups, substitute the corresponding JSON file and output paths on both sides. Save both sets of environment records. Compare two browser captures from the same device first, repeat the Metal replay, then compare the two APIs. Hardware-to-software and same-device comparisons answer different questions; a nonzero pixel difference still fails the strict comparator.

## Capture provenance and transport

Generate capture inputs and make comparisons from the same clean commit. Always rerun preparation after switching commits. Ordinary development builds are permitted with changes, but get a zero stamp and cannot certify a replay. Each new GPU capture ends with a seal that binds the exact port commit and tree, upstream revision, backend, executable, request, shader or reference source, per-run UUID and every output file. A seal is a consistency check, not a signature. Verify the bundle and executable digests independently when transferring between hosts. The checker requires fresh directories and rejects modified or mixed output. Its default order is WebGL, Metal. The optional `--repeat` flag instead requires two different runs of the same executable and backend on the same environment.

To limit scratch storage, the two native validation programs can stream captures directly to gzip. Enable pipefail, keep stdout dedicated to the stream and verify both commands succeeded. Run from the repository root after building the offline tools:

    set -o pipefail
    (
      cd .parity/native
      ./ReferenceHost ../oracle/reference.html Resources/cells.dat smoke.json - | gzip -n > ../browser.gz
      ./Check metal - smoke.json | gzip -n > ../candidate.gz
    )
    node metal/tools/unpack.mjs .parity/browser.gz .parity/browser-stream
    node metal/tools/unpack.mjs .parity/candidate.gz .parity/metal-stream
    node metal/tools/check-gpu.mjs .parity/browser-stream .parity/metal-stream .parity/diff-stream

The unpacker accepts only complete, bounded streams with a final inventory. Prefer individual groups to a combined replay on memory- or storage-constrained hosts. These commands never lower the comparison thresholds.

## Resuming a full-resolution verification

Use the four independent `authored.1` through `authored.4` sequences, or the ten independent `wisp.1` through `wisp.10` stills. Each authored request includes its reset frame, all three history frames and the eight-sample still in one process. Never split a history sequence or a still. Use the same sealed executables and environment for every part of one backend. For example:

    for n in 1 2 3 4; do
      node metal/tools/request.mjs "authored.$n" ".parity/native/authored.$n.json"
    done

Run each request as in the native streaming example, keeping its output separate. To resume after a failed run, discard only the incomplete stream and rerun that same part. Unpack each stream into a fresh directory named after its exact group, such as `.parity/gl-parts/authored.1` and `.parity/metal-parts/authored.1`. Once every part is present:

    node metal/tools/check-gpu.mjs .parity/gl-parts .parity/metal-parts .parity/diff-authored

The comparison also accepts a full capture on one side and a partitioned capture on the other. It checks each independent seal, the set of group names, all canonical inputs in their original order, and the same final images, intermediate data and profile bytes as before. The wisp range and jump check still runs over all ten samples. The output records each original run separately; it does not label multiple invocations as one uninterrupted run.

Unpacking and comparison default to the current clean revision. To verify an older capture after a reader-only change, explicitly set `CLOUDLAB_VERIFY_COMMIT` to its full 40-character ancestor SHA. The reader rejects any other source differences, including changes to the original test cases, generators, WebGL capture, Swift runner, shader or renderer. Never select the revision from an untrusted artifact. This setting does not affect source generation or execution.

## Separate uniform audit

With Swift and the Chromium prerequisites installed, run `node metal/tools/check-bindings.mjs` from the clean checkout. This compiles the offline source with a read-only validation main and compares its actual float32 argument slots against values returned by WebGL's `getUniform` in all six replay groups. The audit suppresses rasterization, not the reference's uniform calls, and checks the texture-unit numbers. It checks CPU-to-shader values, not hardware execution, texture filtering, or the Metal-computed per-slice coordinates. Those need the GPU captures above.

### Check the moving and authored-flight inputs

From a clean checkout with the same Swift and Chromium prerequisites:

```sh
node metal/tools/prepare.mjs
node metal/tools/check-bindings.mjs --motion
```

This replays 352 Home/Guide and control draws and 376 authored-flight,
late-playback and control draws. It verifies both packed input contracts,
both dispatch schedules and every uploaded Float32 word, including the
sign of zero. The browser receives the original JSON text rather than a
reserialized JavaScript object. It uploads real uniforms but skips drawing;
this checks argument packing, not pixels, Metal execution or speed.

The command uses a fresh private `.parity/moving-inputs` directory.
To rerun, append a new path such as `.parity/motion-2` after `--motion`.
Do not redistribute its generated files. For complete image comparisons
and native measurements, see the [moving-family replay](Demo/Benchmark/README.md).

## Compare all six groups

Put the captures in two roots, each with six folders named `smoke`, `cache`, `inspect`, `matrix`, `authored` and `wisp`. Each folder must be a complete sealed group or a complete set of the reset segments described above. Run:

    node metal/tools/check-suite.mjs .parity/web .parity/native-output .parity/report

This runs the same strict comparator for each pair. A pixel difference or discrete discrepancy returns a nonzero exit status but does not suppress subsequent groups. A malformed or missing capture stops the command without emitting a suite verdict. The new report directory contains each group's JSON and residual images plus `suite.json`, which weights channel means by pixel count, records the two execution environments and totals exact final frames separately from intermediate differences. Use a fresh report directory for every run.

To test repeatability, use two independent captures from the same backend and append `--repeat`. The suite rejects reused capture IDs, mixed executables or changed environments across groups. Software WebGL repeating another software WebGL run is a control, not a Metal pass.
