# Metal parity lab

Lovis Odin’s WebGL renderer at [f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b) is the oracle. See the [parity contract](../METAL-PORT-PLAN.md). From the repository root, using Node 20+ and Swift 5.9+:

    node --test tests/*.test.mjs
    node metal/tools/reference.mjs
    npm ci --prefix metal/tools --ignore-scripts
    node metal/tools/prepare.mjs
    swift run -c release CloudLabCheck host .parity/swift
    node metal/tools/check-host.mjs

The first command exercises the original engine. The second verifies the source hashes, then writes disposable reference files under .parity/reference. Acorn is a pinned build-time parser, not a runtime dependency. Preparation emits native Swift for the numeric formation recipes, catalogue and camera knots in ignored Generated folders and stages the original noise bytes as a SwiftPM resource. The resulting library has no JS engine. The last command expects an independent Swift replay under .parity/swift and fails if it is missing or differs. Do not substitute the reference files for the Swift results.

The upstream MIT proposal is [not a grant](https://github.com/lovisdotio/cloud-lab/pull/2). Keep build products, generated translations, noise, screenshots and fixtures local. This tooling neither relicenses the pinned source nor implies permission to distribute a derived build.

The host replay consumes only request.json (families, seeds, views, sample times). It checks every byte in each scaffold and packed 28-byte lobe array, the bundled noise hash, seed wrapping, fallback and overridden scenes, screen projection, six routes and guided-to-manual handoff. Discrete results and scene values are exact; camera math permits an absolute 1e-11 for double-precision trig and interpolation. This is not a Metal GPU result.

The SwiftPM library CloudLabMetal exposes clouds, lighting, defaults, scene, orbit, direction, frame and buildForm. CloudLabFlight is separate: use Camera for interactive controls or Passage to step the standalone example without making the renderer own a clock or user interface.
