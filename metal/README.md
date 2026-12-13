# Metal parity lab

Lovis Odin’s WebGL renderer at [f248776](https://github.com/lovisdotio/cloud-lab/tree/f248776f42401642afb877dee238faee870b957b) is the oracle. See the [parity contract](../METAL-PORT-PLAN.md). From the repository root, using Node 20 or later:

    node --test tests/*.test.mjs
    node metal/tools/reference.mjs
    node metal/tools/check-host.mjs

The first command exercises the original engine. The second verifies the source hashes, then writes disposable reference files under .parity/reference. The last command expects an independent Swift replay under .parity/swift and fails if it is missing or differs. Do not substitute the reference files for the Swift results.

The upstream MIT proposal is [not a grant](https://github.com/lovisdotio/cloud-lab/pull/2). Keep build products, generated translations, noise, screenshots and fixtures local. This tooling neither relicenses the pinned source nor implies permission to distribute a derived build.
