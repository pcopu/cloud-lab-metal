# Same-device timing

See the [Apple M2 comparison](RESULTS.md) for the measured costs, timing limits and image differences.

Run an independent local WebKit renderer and the Swift Metal backend on the **same Mac**, one at a time. This harness measures serialized frame cost. A one-pixel synchronous read on both sides prevents benchmarks from timing only command submission. The read itself costs something on each system; **these are not display frame rates**.

Use a checkout that contains commit `5d08556c` in Git history for the baseline application and its original formation builder. Use the offline oracle produced from clean [42bc75d4](https://github.com/pcopu/cloud-lab-metal/commit/42bc75d470c846935c73bac117730656a1226d68) with the six named replay groups. The folder used below contains its native validation input, Resources and isolated reference.html. No original/generated resources are packaged by this timing tool. The build refuses an unexpected oracle, Metal shader, noise or definition hash.

```sh
node metal/Demo/Benchmark/stage.mjs .parity/timing
cd .parity/timing
mkdir cache
bash assemble.sh ../local-oracle "$PWD/cache"
./Timing pixels > comparison.json
n=0
for i in web metal special special metal web; do
  n=$((n+1))
  ./Timing "$i" > "$n-$i.json"
done
```

Use a fresh output folder. Keep other rendering workloads stopped or completely hidden; do not overlap this with a build, a simulator or a thermal/power-mode transition.

- **web**: ephemeral WKWebView, pinned original WebGL 2 code with its original context settings. No browser profile or network. WebGL GPU query data are included only if supported, available and not disjoint.
- **metal**: unchanged generic trace pipeline and the same scene, pixel dimensions, poses, quality and history policy as the WebGL run. Command-buffer GPU intervals and CPU submission times are distinct fields.
- **special**: constant folding within the composite cumulus trace stage. The production renderer can select this shader only when kind, quality, diagnostic mode and history blend are all exactly zero. Any other combination, a changed shader digest, or a failed optional compile uses the full shader. The fixed-workload probe forces one pipeline per run; the live flight below keeps the real dispatch decision.
- **pixels**: compare full 8-bit RGBA outputs from generic and specialized rendering across eleven frames. Keep raw differences even when small. Separately compare 80 pairs of formation builds and their packed lobe data, offsets and voxel bytes. Ordering alternates between the two Swift implementations. Seed timings are not display FPS.

Each run includes first frame, seed change, light change, reset, 12 warmups and 108 measured frames in three sections of Sun gate. The plan digest, dimensions, variant, engine setup time in milliseconds and all per-frame records are in each result. Reject mismatched plan hashes. Report cold interactions separately. Calculate FPS from elapsed samples, not the average of instantaneous reciprocals. Run the second pass in reverse to expose warm-up or order effects.

Use `node metal/Demo/Benchmark/report.mjs .parity/timing` from the repository root to validate the six result files. The per-frame budget exceedances count serialized cost only, not missed display refreshes.

## Visible scheduling

Use a local checkout that includes the original app snapshot `5d08556c` in Git history. Run these separately from the GPU probe, with a quiet, unobstructed Retina screen. Each run briefly displays a nonactivating 1120×680-point test panel. This command is **not headless**. Keep the display awake and the desktop unlocked. A sleeping display can suspend requestAnimationFrame entirely. The monitor rejects screen changes, sleep and full occlusion; it does not wake the display or turn a timeout into a zero-FPS score.

```sh
node metal/Demo/Benchmark/stage.mjs .parity/cadence --display
(
  cd .parity/cadence
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache"
  n=0
  for i in web original paced paced original web; do
    n=$((n+1))
    ./Timing "$i" > "$n-$i.json"
  done
)
node metal/Demo/Benchmark/cadence.mjs .parity/cadence
```

The app comparison uses the actual old and current presentation loops with a fixed camera/scene per submitted frame. Browser frames are drawn on requestAnimationFrame. Metal draws are timed via drawable [presentedTime](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime), counting a zero timestamp as a dropped present. WebKit reports callback timing only. A skipped busy tick does not mean a rendered frame was dropped. The nominal refresh counts are estimates, not measurements of physical scanout. Keep setup and first interaction timings separate from steady state.

For the browser, the primary interval is measured from actual JS callback
entry to callback entry. `requestedClock` separately retains the requested
rAF timestamps. Neither is a measurement of physical browser scanout.
For Metal, `droppedIndices` records every zero presentation time, including
cold and warmup draws. `dropped` counts only the 108 measured submissions;
zero timestamps are never treated as clock readings. Cold draws can be
skipped, in which case they have no presentation latency. Both >40 ms and
>50 ms counts are shown: three 60 Hz refreshes can measure just under 50 ms.

The optional `special` variant uses the same trace specialization as the offscreen probe. To measure it, run `web original paced special special paced original web` and pass `--special` to the reader. Never infer a visual pass solely from a timing improvement.

The fixed-index display run isolates clock and submission changes. Its two
native arms use a common engine with separately selected old/current shape
builders. It is **not** the installed executable, and using the next pose only
on a successful submission can hide jumps in elapsed animation time.

## Real-time flight and transitions

Run this separately. The two executables below compile **independent**
renderer, formation, flight, playback and view sources, one from `5d08556c`
and one from the current checkout. Both have timing hooks, so neither is
byte-for-byte the installed application. The native view uses the real
Passage clock, including any ticks that cannot acquire a submission slot.
The offline WebGL renderer advances on rAF using the same clock rule and
locally verified spline keys. The report replays every observed camera
timestamp through the pinned original browser camera and checks its pose.

```sh
node metal/Demo/Benchmark/realtime-stage.mjs .parity/live
(
  set -e
  cd .parity/live
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache"
  ./After web > 1-web.json
  ./Before > 2-before.json
  ./After > 3-after.json
  ./After > 4-after.json
  ./Before > 5-before.json
  ./After web > 6-web.json
)
node metal/Demo/Benchmark/realtime.mjs .parity/live
```

To avoid a second local 3,538,944-byte noise file, append
`--share-noise` to **both** the staging and assembly commands above.
The same checked sibling oracle is then used by both native binaries and
the browser. No engine state or resources are shared across processes.
The read-only sibling path, length and SHA-256 checks run outside the
timed region. Omit the flag for the original copy-based harness.

Each window runs for eight seconds plus startup and display drain. The
first second includes the cold draw. Seconds 1–6 measure uninterrupted
motion. The seed changes at second 6 and light elevation at second 7, on
the first available callback. The measurement keeps late callbacks, busy
ticks, missing drawables, dropped Metal presents and the 100 ms simulation
clamp distinct. Compare each order's p95, p99, stalls and camera jumps, not
just the pooled average. The browser reports callback times, including the
one after each action, **not** physical presentation or an inferred drop count.
This uses a temporary nonactivating panel; it does not touch an installed app.

For each Metal run, compare `specialized` with `submits` to confirm which
pipeline really ran. The older build has no specialization; on hardware
where the optional pipeline failed to build, the new renderer still uses
the generic path.

The steady window is **[1 s, 6 s)** from the first callback. Only pairs of
consecutive positive Metal presentation timestamps with **both** endpoints
inside that window contribute to steady p50, p95, p99 and stall counts.
`crossings` lists the full gaps that straddle the start or end, without
folding them into those percentiles. A dropped drawable has no presentation
timestamp. In WebKit the signal is callback entry, a proxy, not scanout or
the requested animation timestamp. The latter remains in the clock trace.

`byCallbackStart` keeps the alternate bin for work attribution. CPU, GPU,
acquisition, drop and busy counts are grouped by callback start. The older
arm measures drawable acquisition plus allocation of its separate present
command buffer. The newer arm measures `nextDrawable()` alone.

A long gap crossing a phase boundary is visible in `longestSilence`;
`inWindowFPS` divides observed signals by the entire
window, even if a phase never got its second sample. For WebKit, that is a
callback entry rate. If a transition or steady window is unmeasurable the
report preserves the partial observations, marks the missing phases, and
exits with status 2 instead of inventing a frame rate.

## GPU stage attribution, not a speed score

Use the optional stage adapter to separate the trace render pass, history mip generation
and lens pass. It attaches [counter samples](https://developer.apple.com/documentation/metal/converting-gpu-timestamps-into-cpu-time)
to the normal encoders on supporting Macs. It does not issue additional draws or
fences. Sampling may change GPU scheduling. Never mix a profiled time into a speed
comparison.

```sh
node metal/Demo/Benchmark/stage.mjs .parity/stages --stages
(
  set -e
  cd .parity/stages
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache"
  ./Timing special > special-stages.json
)
node metal/Demo/Benchmark/stage-report.mjs .parity/stages/special-stages.json .parity/timing/3-special.json
```

The optional second argument supplies an ordinary same-device run with the same
plan and 124 probe colors. The reader counts unavailable samples and omits them
rather than reporting a zero cost. It merges overlapping intervals before computing
unattributed time. Missing counters, a failed allocation or an unresolvable clock
return a diagnostic and status 2. Only use this with the pinned Sun gate workload.

## Automatic dispatch and independent batch throughput

The optional `--flight` build adds a two-step look-ahead **experiment**. It
is not in the renderer. It computes two independent field lookups before
integrating either, keeping the original sample positions, attenuation
order and early-out conditions. The second lookup can be unused. Increased
register pressure or extra work can make this slower. Both native arms must
reach the actual automatic dispatch path on **every** draw, with matching
input and output hashes. Wrong or missing dispatch aborts the trial.

```sh
node metal/Demo/Benchmark/stage.mjs .parity/flight --flight
(
  set -eC
  cd .parity/flight
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache"
  ./Timing pixels > comparison.json
  for prefix in '' batch-; do
    n=0
    for arm in web auto pair pair auto web; do
      n=$((n+1))
      ./Timing "$prefix$arm" > "$prefix$n-$arm.json"
    done
  done
)
node metal/Demo/Benchmark/flight-report.mjs .parity/flight
```

The first six runs use the same one-pixel synchronous drain as the original
cost measurement. The next six are **separate** throughput measurements:
each full frame writes a sample at a changing coordinate into a GPU buffer.
The CPU waits once per 36-frame segment, not per frame. Both renderers use
the same coordinates, output format after conversion, poses, and dimensions.
Neither signal measures physical display FPS. Do not report batch totals as
individual frame latencies, average the two methods, or use a slower browser
run as the baseline for a different order or method.

The reader checks same-arm repeatability, every witness, plan and dispatch
counts, then reports each order versus its own WebKit pass. The image check
is a separate comparison of **all** pixels on 11 selected native frames
using automatic single-step versus two-step dispatch. Status 2 preserves
an observed nonzero image difference; no threshold is silently applied.

## Conservative volume envelope experiment

Repeat the flight recipe in a **fresh directory**, replacing the stage
flag `--flight` with `--envelope`, both occurrences of `pair` in the
loop with `envelope`, and adding `--envelope` **after** the directory in
the report command. The same standard automatic Metal pipeline and
WebKit frames remain the controls. These historical cost, display, stage
and dispatch experiments pin their Metal control to `37529cf`. This
keeps their baseline reproducible after production changes. The
current library uses the guarded envelope path on eligible draws, not
the experimental near-step recurrence below.

On a field rebuild, the extra compute pass reads the actual quantized
red channel and marks 2×2×2 bricks with any value at least 0.30. The
original mask would need more than 0.323 within this experiment's erosion
range. Trilinear sampling cannot exceed the maximum of its inputs.
Three integer prefix scans turn this into an occupied-volume query.

For each 16×16 screen tile, 32 distance bands include the entire view
cone, trilinear support, bounded motion and a precision margin. The
shader skips work before the first and after the last possibly occupied
band. It keeps interior gaps, sample spacing, jitter, transmittance
order, sky, fog, shafts and the lens pass. A camera outside the supported
volume, a different shader hash, unsupported SIMD width or invalid input
ends the experiment rather than silently measuring a fallback. Include
the prepass cost in the timing, and inspect the cold seed rebuild as well
as the steady flight. A smaller count of texture reads is **not** a
frame-time result.

A second experiment uses `--near` as the stage and report flag, and
`near` as the candidate name instead of `envelope`. This advances the
unchanged sequence of step sizes just once per tile, from zero up to the
first step which might sample the first occupied bin. It retains the
whole straddling step because jitter varies by pixel. Even the minimum
step (0.0341) covers the box in fewer than 530 iterations, below the
unchanged 1024-step ceiling. This removes a branch from every pixel's
ray loop. Keep checking full images: moving the recurrence across shader
stages could affect compiler rounding.

## Current engine and fallback verification

Use the automatic dispatch recipe in a fresh directory with `--engine`
for staging, `engine` instead of both `pair` entries, and `--engine`
after the report directory. This builds the **current** library for both
Metal arms. The control withholds the optional range pipeline; the other
arm must actually select it for every draw. Run this separate check with
the same executable, never inside a timed pass:

```sh
(cd .parity/engine && ./Timing regress > regression.json)
node metal/Demo/Benchmark/sweep-report.mjs .parity/engine/regression.json
```

Here `.parity/engine` is the fresh directory used for staging and assembly.
The sweep compares all final and history pixels on the 124 full-size
flight frames plus 69 mixed draws. It covers mode changes, seed and
lighting edits, eligibility boundaries, history resets and blends, a
field rebuilt on the fallback path, resizes, cloud families and all six
routes. The reader requires an independent 193-draw dispatch/cache
fingerprint (152 accelerated draws and 41 fallbacks in the extended engine;
145 and 48 in the previous inside-Cumulus version). Status 2 reports
pixel differences; a missing pipeline or unexpected dispatch is a failed
run, not a speed score. The live flight harness measures the actual current
demo separately and records how often it chose the envelope pipeline.

The current engine combines the occupied-box stage with the saturated
noise bound. It computes a conservative first/last interval for each
16×16 tile, but retains the original steps inside that interval and
the exact recurrence through the near empty span. Six additional integers
store the field's occupied extents. They are recomputed only when the
field has changed or a fallback invalidated them. Per-band checks allow
half a texel of trilinear support, plus the existing independent margin.

The noise shortcut is limited to the exact original noise digest. For
the pinned data the second affine term lies within [−0.042, +0.044]
including numerical slack. If this entire interval would clip to zero
or one, the next texture read is unnecessary. The original calculation
runs in all uncertain cases. Nonstandard textures use the ordinary
unbounded flight. Pass `--share-noise` as the third assembly argument to
reuse a local sibling fixture in place as described below.

The shipping refinement uses one more SIMD group per 16×16 tile. Each
lane checks two steps against the current flow and the measured gradient
bounds of the pinned noise volume. A 129-value table only bounds the
search; the fragment still computes the original positions. Unexamined
steps and bands with uncertain trigonometric bounds survive. The fragment
peels the empty near span, then enters the original march without testing
the near limit on every remaining iteration. If the extra pipeline or
scratch buffer is unavailable, the broad interval remains usable. The
benchmark fails on such a fallback, including during its correctness sweep.

To inspect earlier recordings use `--bounded` for the original tile
bounds at `4436a01`, `--saturated` for the first dependent-read
shortcut at `015526e`, or `--occupied` for the support-box pass at
`0e5c922`. These replace `--engine` in the flight **reader**
and are appended to the sweep reader. The readers require the corresponding
shader identity; they are not staging flags.

## Isolated ray-march study

The isolated variants are pinned to the pre-shortcut 16×16 control at
`4436a01`. Use a fresh directory with the same local oracle as above.
The current engine adopted only the `rim` shortcut from this study. Every Metal draw must select it or
the exact requested variant. The four variants keep the camera,
sampling positions and render dimensions unchanged:

* `rim` skips a dependent noise read only when the entire possible
  interval is on one saturated side of the next density mask.
* `beam` tests a shaft point against the physical cloud box. For a point
  strictly inside, the entry distance is zero and the exit positive.
  Exterior points and the precision margin keep the full intersection.
* `sky` defers the sky calculation until after the march to shorten the
  time the shader needs to keep the sky colors in registers.
* `joint` applies all three.

```sh
node metal/Demo/Benchmark/stage.mjs .parity/study --screen
(
  set -eC
  cd .parity/study
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache"
  for arm in rim beam sky joint; do
    ./Timing pixels "$arm" > "pixels-$arm.json"
  done
  n=0
  for arm in web base rim beam sky joint joint sky beam rim base web; do
    n=$((n+1))
    ./Timing "$arm" > "$n-$arm.json"
  done
)
node metal/Demo/Benchmark/screen-report.mjs .parity/study
```

Status 2 records a nonzero pixel difference. Keep per-arm image and
timing results separate and revalidate any promising result on the
full mixed-state sweep, batch and actual display before adoption.

## Tile-local and analytic interval study

Repeat the isolated study with `--tiles` instead of `--screen`, the two
loop lists below, and `--tiles` after the directory in the reader command:

```text
image checks: slim tight wide sky split
timing: web base slim tight wide sky split split sky wide tight slim base web
```

The `slim` intervention only tightens the field support from a full to a
half-texel radius before rounding to enclosing bricks. The `tight` and
`wide` interventions use signed drift, twist, lift and a bounded residual
in the occupancy query for 16² and 32² tiles respectively. These changes
never interpolate a pre-integrated scattering result.

The `split` intervention moves the march and the atmosphere into **two
draws of one pass**. It passes sum, transmittance and travel as five raw
32-bit patterns via memoryless integer attachments, following the
[Apple single-pass framebuffer-fetch approach](https://developer.apple.com/documentation/metal/rendering-a-scene-with-deferred-lighting-in-swift).
The lens still receives the original single-sample history target.
The `sky` control moves only the sky calculation, so a compiler scheduling
change can be distinguished from a tile-memory benefit. All Metal arms
must load their own pinned pipeline; unsupported attachments and resource
failures abort instead of reporting a fallback time.

## Combined screen

Stage and read with `--fusion` instead of `--tiles`. Use the same
commands, fixture, and a new output directory. The base is now the
production saturation shader from `015526e`, not the earlier control.

```text
image checks: slim wide split held range steps
timing order: web base slim wide split held range steps steps range held split wide slim base web
```

The first three variants apply half-texel support, analytic 32×32 tiling,
or tile-local composition respectively. `held` combines half-texel support
and composition. `range` narrows only the second noise term bound using
the full pinned 96³ texture, not the camera path. Across the 884,736 RGBA
texels, the integer expression `640*g + 265*b + 95*a` ranges from 17,145
to 235,835. An affine function commutes with trilinear interpolation;
the test retains a rounding margin and rejects all other input files.
`steps` initializes a read-only 8 KiB table once on the GPU. Every
eligible ray starts inside the box at zero, so the fixed quality-zero
step recurrence is independent of direction and jitter. The shader still
executes the same ordered steps and early exits. Moving an operation
between shader stages may change rounding: neither the hashes nor CPU
proof alone replace the same-device image checks.

## Compute group screen

Use the isolated study recipe with `--grid` for staging and reporting:

```text
image checks: strip small square tall block morton
timing order: web base strip small square tall block morton morton block tall square small strip base web
```

The reference is still the saturation fragment from `015526e`. For each
alternative, a compute grid invokes the exact same ray body at pixel
centers and writes the current RGBA8 history level. All mip generation,
history selection and presentation processing are unchanged. Group
shapes are 32×2, 8×4, 8×8, 4×16 and 16×16. The last arm uses 16×16
with interleaved lane bits instead of scanline order. Each extent rounds
up to whole groups with an explicit edge check. For the primary 1283×779
plan neither dimension is a multiple of any tested group size. This is
not an alternative resolution or an approximation. Different shader
stages may round differently; verify all selected images before evaluating
a timing and record each probe separately.

## Occupied-box study

Repeat the isolated comparison with `--bounds` at stage and report time:

```text
image checks: clip threshold footprint both joined
timing order: web base clip threshold footprint both joined joined both footprint threshold clip base web
```

All candidate arms search the quantized field's integer prefix table for
six occupied extents when the field is rebuilt. Each tile clips its cone
to that box and divides the resulting interval into the original 32
conservative slabs. The base remains the production saturation path.

- `clip` measures that change alone.
- `threshold` additionally uses the gated erosion cutoff, retaining field
  levels 83/255 and up. A single value of 82/255 cannot reach the 0.32305
  minimum, and trilinear interpolation is a convex combination.
- `footprint` instead narrows only each slab's filtering radius to half a
  texel, never shrinking the outer clipping box.
- `both` combines these two. `joined` also uses the pinned noise extrema.

For this screen, if disk space is tight, `bash assemble.sh ../local-oracle
"$PWD/cache" --share-noise` reads the original 3,538,944-byte noise file
in place. The oracle must be a real, immediate sibling with an ASCII
letter, number, underscore or hyphen name (1–64 characters). Both setup
and the program validate all shared bytes. Symlinks, a mismatched digest,
or a missing fixture stop the build or replay, without a fallback. Without
the opt-in argument the timing adapter keeps its own local copy.

## In-flight latency study

Stage and report with `--flow`. The optional read-only noise mode described
above is available here too.

```text
image checks: first pair eager pipe ahead beams
timing order: web base first pair eager pipe ahead beams beams ahead pipe eager pair first base web
```

These are source-order changes, not a new integration method. Starting
from the production saturated flight at 015526e:

* **first:** issue the first detail read alongside the field lookup,
  even if a later branch will ignore it.
* **pair:** issue advection and the field lookup for two consecutive
  positions before integrating the first. A second contribution is
  allowed only after the usual volume, iteration and extinction checks.
* **eager:** combine the first two probes.
* **pipe:** carry the next sample instead of duplicating the integration
  body. The prologue advances the same recurrence up to the first
  possible contribution. Then each sample prepares one look-ahead.
* **ahead:** combine that pipeline with early detail reads.
* **beams:** request unrolling of the fixed air-column loop only.

The compiler can reschedule these operations or increase register pressure.
Measure the result and reject image regressions; do not infer a speedup
from the shape of the source.

## In-volume certificate study

This is an isolated screen on the exact occupied-box control at
`0e5c922`. Stage and report with `--atlas`. The same read-only
`--share-noise` option is available on assembly.

```text
image checks: cached direct uniform compact schedule proof selective
timing order: web base cached direct uniform compact schedule proof selective selective proof schedule compact uniform direct cached base web
```

* **cached, direct, uniform, compact** compare four ways to consult the
  same 44,800-byte occupancy mask before advection. A set bit says
  “unknown,” not “occupied”: perform the original sample. A zero bit
  certifies that all supported positions map to empty space in a
  half-second interval of shader time. The mask uses the actual noise
  data's wrapping finite-difference maxima, conservative analytic bounds
  on the warp, full motion through this interval, trilinear support and
  the production integer prefix. Only an in-bounds sample can be skipped.
  The variants use a cached 32-bit word, an uncached word, the constant
  address space, or an unconditional in-range read with a guarded bit test.
* **schedule** moves the six unchanged light and density reads ahead
  of their first consumers. It uses no extra mask.
* **proof, selective** bound the second erosion tap with a 24³ RG8
  min/max table made locally from the pinned 96³ texture. Both require
  the known table hash. They differ only in when to consult it, not in
  what counts as proof. Uncertain samples keep the original calculation.

The report requires exactly 10 masks for 124 draws or eight masks for
11 image pairs. Key changes include the field generation, flow, offset
and shader time (scaled by the speed control). Moving only the light
does not change the mask. Controls and unrelated variants may not
generate or use a mask. All results include the cost of each regeneration.

## March-phase and invariant study

Pass `--phase` to stage and screen-report. Baseline: 0e5c922; all arms
require its original inside-box and camera/coordinate guards. The
optional assembly argument `--share-noise` only reuses the verified
read-only noise bytes, not a previous render.

```text
image checks: prefix range stride hot shape clock fused
timing order: web base prefix range stride hot shape clock fused fused clock shape hot stride range prefix base web
```

* **prefix** advances the original scalar recurrence inside the same
  shader until the first potentially occupied sample. No cross-stage
  distance table. The surviving loop does not need another near check
  since step and distance are nondecreasing and jitter is nonnegative.
* **range, stride** separate a near loop from a far loop at the end of
  near wetness or the step ramp. No reordered updates or reset counter.
  **hot** combines prefix peeling with the larger of these thresholds.
* **shape** exposes the already-guarded constants for the box center
  and size. **clock** reuses four scalar time functions in both loops.
  **fused** combines hot, shape and clock. No scene values or precomputed
  light paths come from the benchmark; image validation still precedes
  any performance comparison.

## Ray-aligned local rejection study

Stage and report with `--signal`, same production control and optional
`--share-noise`. This replaces the camera-independent 3D atlas experiment,
not the shipping path. Each tile submits an additional 32-lane group.
Each lane bounds a cone over one or two nominal sample positions at the
actual shader time. The prefix table, unmodified noise and padded local
derivative estimates bound whether any point could contribute. Fast trig
arguments outside a conservative interval retain their samples. Actual
fragment integration retains its own float recurrence and original jitter;
the 129 host endpoints are only for conservative prepass bounds. A
.004-world-unit margin accounts for differences in recurrence rounding.

```text
image checks: bits merge trim single singletrim
timing order: web base bits merge trim single singletrim singletrim single trim merge bits base web
```

**bits** checks one 32-bit mask per tile, two original samples per bit,
and **merge** folds the bit and range checks into one skip. **single**
uses one sample per bit, trading distance coverage for narrower intervals.
**trim** and **singletrim** instead tighten the near and far bounds.
They do not touch the fragment program. Empty gaps inside a span and
any unexamined tail are conservatively retained. Both trim variants use
the same shader, so the report additionally requires an exact digest
of the host-supplied table, as well as one prepass for every candidate
draw and none for the controls.

## Phase and occupancy combination study

Use `--boost` for staging and reporting, on the same fixed serial
flight, with the same two-order controls. Optional read-only
`--share-noise` is unchanged.

```text
image checks: prefix fused bits trim entry near tail tight both
timing order: web base prefix fused bits trim entry near tail tight both both tight tail near entry trim bits fused prefix base web
```

The first four study paths are unchanged controls from `--phase` and
`--signal`. **Entry** combines Trim with Prefix and **near** combines
Bits with Prefix. **Tail** combines Bits with Hot. **Tight** combines
Trim with Fused and **both** combines Bits with Fused. Every branch
advances the same per-ray step counter. The two-sample mask is checked
against the shader's absolute index, never reset at an interval or
phase boundary. The report checks both prepass dispatch count and
the exact host endpoints, independent of the shader hash.

## Independent candidate check (not timed)

Use `--audit` to replay an individual Boost arm through the same 193
scheduled draws as the engine regression *before* adopting any library
change. This is a separate build from the timing screen; it accepts only
`regress <arm>`. For example, stage the source with
`node metal/Demo/Benchmark/stage.mjs .parity/audit --audit`, assemble
using the same pinned local fixture, and run from the audit directory:

```sh
./Timing regress entry > regress-entry.json
node ../../metal/Demo/Benchmark/sweep-report.mjs regress-entry.json --study entry
```

Replace both occurrences of `entry` with the requested arm. The first
renderer has no envelope pipeline. The second gets the exact independently
hashed study shader. A change to the independent eligibility, state,
resolution, dispatch, cache or draw-order fingerprint fails. Both final
and history surfaces are read in full, including all fallback draws.
The strict comparison still exits with code 2 on *any* difference.
Do not average the results or promote a candidate solely from FPS.

## Red-channel working-set trial

Use `--tiers` when staging and reading a screen. The comparison shader is
the exact Entry control from `715c313`. The `light`, `density`, and `both`
arms copy level-zero red to a same-size R8 volume on each corresponding
source update. All original volumes and mips are still built. Only the
texture identity of two red-only reads per volume changes: same sample
positions, interpolation, LOD, order and float math. The study pays for
the copy on the exact frame which changes the source, including the
light-only edit. It has no preloaded frame or trajectory cache.

After assembling the shared-fixture executable, in an empty result folder:

```sh
for mode in light density both; do ./Timing pixels "$mode" > "pixels-$mode.json" || exit 1; done
i=0
for mode in web base light density both both density light base web; do
  i=$((i+1))
  ./Timing "$mode" > "$i-$mode.json" || exit 1
done
```

Run `node metal/Demo/Benchmark/screen-report.mjs RESULTS_DIR --tiers`
from the repository. The report requires exactly three density and four
lighting refreshes when enabled and a binding per candidate draw. The
inactive and WebKit controls must report zero of each. Only compare
timing after checking the pixel results. This study is not in the demo.

## Conservative occupancy and inner-wall study

`node metal/Demo/Benchmark/stage.mjs .parity/sample2 --voxels` pins
the Entry renderer from `715c313`. Assemble like the other study arms,
then run the following in that directory. Read the results from the
repository with `node metal/Demo/Benchmark/screen-report.mjs .parity/sample2 --voxels`.

```sh
for a in inner native joined single detail; do
  ./Timing pixels "$a" >"pixels-$a.json" || exit 1
done
n=0
for a in web base inner native joined single detail detail single joined native inner base web; do
  n=$((n+1))
  ./Timing "$a" >"$n-$a.json" || exit 1
done
```

* **inner** keeps the original trajectory. If the whole sampled segment
  stays inside the zero-weight wall region for every active lane, it
  bypasses only the final identity blend in advection.
* **native** builds the integral count grid at one voxel per bin instead
  of 2×2×2. It never changes density or light texture sizes or samples.
  **joined** combines both controls.
* **single** and **detail** start from inner and joined respectively.
  Thirty-two conservative queries cover sixteen single steps at each
  end. The unexamined middle and any tail past the bound table survive.
  Marching itself still uses the original recurrence.

The report checks every shader digest, allocated prefix size, endpoint
table and selected draw. These are standalone trials, not demo defaults.

## Light-shaft support screen

Use `--shafts` with both stage and screen-report. The pinned Entry
control remains unchanged. After assembly:

```sh
for a in bounds paired; do
  ./Timing pixels "$a" >"pixels-$a.json" || exit 1
done
n=0
for a in web base bounds paired paired bounds base web; do
  n=$((n+1))
  ./Timing "$a" >"$n-$a.json" || exit 1
done
```

A separate integer prefix of the level-zero lighting volume counts
red values below 255. On each tile, intersect a conservative ray cone
with the possible support of those samples. Keep the original sun-box
intersection, all nonzero entry offsets, and every uncertain interval.
Outside the support, every normalized tap is 1, so its occlusion term
is zero. The base shader, field bounds, quality and light mips stay
intact. **bounds** uses 32 bands per tile; **paired** shares the same
32-lane dispatch across two independent 16-band tiles. The reader checks
the exact pipeline, actual tile/group count, and four dirty light
generations in each process. This experiment is not a shipping path.

## Constant sampler and compiler study

Use `--filters` with both stage and screen-report. The Entry admission
guard rejects mirror-repeat formations. This study changes which Metal
sampler supplies the same normalized, clamped, spatially linear reads.
It does not quantize any coordinate, lower a level or drop a tap.

```sh
for a in static level nearest compact both; do
  ./Timing pixels "$a" >"pixels-$a.json" || exit 1
done
n=0
for a in web base static level nearest compact both both compact nearest level static base web; do
  n=$((n+1))
  ./Timing "$a" >"$n-$a.json" || exit 1
done
```

**static** makes the existing linear mip sampler constant. **level**
additionally uses a single-level sampler on explicit zero-LOD sites.
**nearest** also uses nearest-mip selection at exactly 2.0; interpolation
within that mip remains linear. All retain linear mip blending at 3.6.
**compact** and **both** pass the byte-identical base and level sources,
respectively, to [Apple's size-oriented compiler option](https://developer.apple.com/documentation/metal/mtllibraryoptimizationlevel/size).
The report verifies the effective optimization level and exact shader
digest independently. All changes are limited to the study library.

## Uniform specialization screen

Use `--uniforms` for stage and screen-report. The base pipeline is
unmodified Entry. **bounds** adds the light-shaft support prepass.
The remaining arms keep that same prepass and replace selected
invariant trace inputs with their exact Float32 bits:

* **surface**: lighting colors, scattering, rays, haze and halo;
* **flow**: advection coefficients;
* **energy**: erosion and extinction;
* **scene**: those three sets together;
* **shape**: scene plus box dimensions and center.

The initial values come from the local reference at startup, not
from a built-in table. The adapter checks all four lanes of every
selected slot before each draw, including the sign bit of zero.
It refuses an ineligible frame. No sampler position, sun direction,
seed offset, camera, time or rendered output is baked in.

```sh
for a in bounds surface flow energy scene shape; do
  ./Timing pixels "$a" >"pixels-$a.json" || exit 1
done
n=0
for a in web base bounds surface flow energy scene shape shape scene energy flow surface bounds base web; do
  n=$((n+1))
  ./Timing "$a" >"$n-$a.json" || exit 1
done
```

## Separate moving-family trial

The Sun gate score above still uses the original 124 positions. This
second workload asks a different question: what happens after you select
a different kind of cloud?

Each family starts with Home and advancing time, followed by flight along
its own guide. Both arms retain the production Entry renderer for kind 0.
For kinds 1 through 7 the experimental arm precompiles a separate moving
trace, specializing only the exact integer kind, quality zero, diagnostic
zero and positive-zero history blend. A draw that fails any guard still
uses the existing renderer. The volume builder, samplers, mirrored decks,
history, lenses, animation and cameras do not change. Cold setup includes
**all seven extra pipelines**; this is a cost screen, not a shipping change.

```sh
node metal/Demo/Benchmark/family-stage.mjs .parity/families
(
  set -e
  cd .parity/families
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache" --share-noise
  ./Timing pixels > pixels.json
  ./Timing web > 1-web.json
  ./Timing metal > 2-metal.json
  ./Timing special > 3-special.json
  ./Timing special > 4-special.json
  ./Timing metal > 5-metal.json
  ./Timing web > 6-web.json
)
node metal/Demo/Benchmark/family-report.mjs .parity/families
```

The 64 comparisons include three full-size views and five reduced state
transitions per family. Both RGBA8 history and final images are compared,
not just one presentation pixel. Cold family changes and three settling
frames stay outside the 24 scored draws per family. The 224-draw portable
contract seals the scene seeds and Float32 uniforms with shape offsets
zeroed, while the complete local plan including Double inputs must agree
across all seven reports. Each variant must actually dispatch on all
196 eligible timed draws. Non-identical images or witnesses produce exit
status 2; assertion failures mean invalid evidence. Treat any advantage
by family, not as a replacement for the Sun gate or presentation test.

To run only the family image gate, stop after `./Timing pixels` and pass
`--pixels-only` to the report command. This mode validates all 64 image
pairs and returns no timing or speed estimate.

## Presentation-queue study (not an offscreen throughput test)

The [delivery adapter](delivery-stage.mjs) needs the exact current arm of
the shared-noise [elapsed-time flight](realtime-stage.mjs). It rejects a
different source digest. Run it only on a 2×, 60 Hz, awake, unmirrored
physical panel on macOS 14 or newer. Use a fresh directory and the same
verified offline fixtures described above.

```sh
node metal/Demo/Benchmark/realtime-stage.mjs .parity/delivery-input --share-noise --previous-clock
node metal/Demo/Benchmark/delivery-stage.mjs .parity/delivery-input .parity/delivery
# Inside the resulting delivery directory, with a sibling named sealed1:
shasum -a 256 -c SHA256SUMS
bash assemble.sh ../sealed1 "$PWD/modules" --share-noise
i=0
for arm in standard duo metal1 metal2 metal2 metal1 duo standard; do
  i=$((i+1))
  ./After "$arm" > "$i-$arm.json" || exit 1
done
# From the repository root:
node metal/Demo/Benchmark/delivery-report.mjs .parity/delivery
```

Standard retains the existing view display link. Duo changes only the
maximum layer drawable count to two. Metal1 and Metal2 use Apple's
[Metal display link](https://developer.apple.com/documentation/quartzcore/cametaldisplaylink)
with a [requested frame latency](https://developer.apple.com/documentation/quartzcore/cametaldisplaylink/preferredframelatency)
of one or two, advance the same flight to the link's target presentation
timestamp and present the supplied drawable after committing GPU work.
The system may take longer than requested. The acquisition wait is not
observable in these two callback types. Callback-to-presentation latency
does not include the time before the callback or physical input latency.
Always compare actual presented gaps and drops alongside the latency.

### Low-memory subcell study

This is an isolated benchmark, not part of the shipping engine. Use
`node metal/Demo/Benchmark/stage.mjs .parity/packets --packets` and
the normal assembly instructions above. It checks its own source closure.
From the assembled directory, collect these **separate**, untimed runs:

```sh
mkdir captures
for arm in base wide bits gap; do
  ./Timing pixels "$arm" > "captures/pixels-$arm.json" || exit 1
done
```

Back at repository root, run
`node metal/Demo/Benchmark/packet-report.mjs .parity/packets/captures --admit`.
The checker compares SHA-256 for all level-zero history and final output
bytes on 11 draws per arm at 1,283 × 779. A mismatch rejects the arm;
it does not indicate how many individual pixels changed. The original
control is Entry, not generic Metal. Never use a rejected arm in timing.

The existing occupied-volume pass is unchanged. For each field generation,
one additional compute pass stores thresholded samples at the original
voxel centres and halfway between them. The interpolant is multilinear on
each cell, so the maximum in a grid-aligned box lies on grid nodes. The
query rounds outward; the threshold retains nodes at 80/255, below the
production cutoff. The same angular and rounding guards still apply.
Each 4 × 4 × 4 block fits two 32-bit words. The complete side buffer is
2,867,200 bytes instead of a 45,875,200-byte dense 16-bit prefix volume.
A box that would touch over 27 blocks is marked **possibly occupied**.

- `wide` trims only empty ends. It inspects individual steps instead of
  pairs in a 64-step window. The uninspected tail is retained.
- `bits` also uses each certified clear bit within that window.
- `gap` experiments with splitting at one internal clear interval. It did
  **not** match the reference on M2. It is kept as an observed failure,
  not a faster rendering option.

For a relative screen, time only the approved arms, in their reported
order and then in reverse. Run `./Timing ARM` once per slot, saving
`captures/1-base.json`, `captures/2-wide.json`, etc. Use `--metal`
in place of `--admit` to check those results. For a separately collected
WebKit comparison, prepend `web` to the forward order, append `web`
after the reverse order, number that entire run starting at 1, and use
`--paired`. Never mix folders. These are serialized render measurements,
not display rates. The checker rejects missing draws, stale or extra
timing arms, different Metal witnesses and unverified pipeline selections.
Record the executable hash and machine identity alongside the captures;
an individual digest is not evidence that two binaries were identical.

## Extended moving coverage: image audit, then Metal timing

The extension is enabled for eligible views. This audit switches it off
only in the control process and rejects an unexpected fallback.
This check is **not** a browser comparison or a replacement for the
124-position Sun gate. It compares the normal inside-Cumulus acceleration
against the same renderer with an additional conservative ray interval.
The six non-repeating families can qualify for that interval. The
mirrored decks, inspection, still, blended, and unsupported views take
their existing paths.

Two setup choices produce the **same** audit executable inputs. For a
fresh checkout, run the following at the repo root on a Metal Mac with
Swift and Node.js. The preparation step checks every resource against the
pinned oracle. It neither needs an older commit nor creates a browser
profile. Use a new directory and keep it private: it contains locally
generated resources, not a distributable bundle.

```sh
npm ci --prefix metal/tools --ignore-scripts
node metal/tools/prepare.mjs
node metal/Demo/Benchmark/front-local.mjs .parity/front-verify
bash .parity/front-verify/build-local.sh
```

Alternatively, if you already have the verified local oracle described
above, use that instead. Do not run both setups in the same directory.

```sh
node metal/Demo/Benchmark/front-stage.mjs .parity/front-verify
(
  set -e
  cd .parity/front-verify
  mkdir cache
  bash assemble.sh ../local-oracle "$PWD/cache" --share-noise
)
```

Then run the image audit with either setup:

```sh
(
  set -e
  cd .parity/front-verify
  ./Timing audit base > audit-base.json
  ./Timing audit front > audit-front.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/front-verify
```

Only run the following on a successful audit. Each arm first hashes all
224 full-size images from the family timeline **and** all 224 history
buffers before testing 128 additional draws. Those include field changes
during a fallback, the return to a previously cached formation, extreme
wind, portrait sizing, history blends, and both sides of eligibility
boundaries. The report checks independently sealed dispatch, cache, write
index, and pixel counts, then compares actual uniform and image digests.
Reject a mismatch; do not average it into a timing score.

```sh
(
  set -e
  cd .parity/front-verify
  ./Timing timing base > 1-base.json
  ./Timing timing front > 2-front.json
  ./Timing timing front > 3-front.json
  ./Timing timing base > 4-base.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/front-verify --timing
```

The reporting order is the original integer family order, 0 through 7.
The first of 28 draws for each family measures a cold switch. Exclude
that and the next three settling draws. The other 24 are twelve moving
Home draws and twelve guide draws. Use the totals for each of the two
orders, not a mean of the eight FPS values. A missing pipeline, changed
witness, or unexpected fallback is a failed run.

### Mirrored-layer extension (separate experiment)

The two deck formations repeat by reflection, not by clamping at the
edge of one volume. The optional `--decks` build gives them a different
tile pass. It covers all 42 units of slab travel plus the last jittered
step. Each of the 32 lanes bounds a distance band, including signed
motion and vertical displacement, then folds its horizontal intervals
at **all** mirror seams. It queries the original trilinear support in the
existing prefix. It does not replace any density, light or history sample
inside the surviving interval. A mask is meaningful only in the moving,
unblended path for the validated ranges of the uniforms.

Use a fresh local directory. Generate inputs as above. This builds a
different executable; do not reuse JSON from an earlier two-arm run.

```sh
node metal/Demo/Benchmark/front-local.mjs .parity/mirror-verify --decks
(
  set -e
  cd .parity/mirror-verify
  bash build-local.sh
  shasum -a 256 Timing
  for mode in base front decks; do
    ./Timing audit "$mode" > "audit-$mode.json"
  done
)
node metal/Demo/Benchmark/front-report.mjs .parity/mirror-verify --decks
```

Every arm must match the control's complete final **and** history
images. Relative to `front`, `decks` must add 70 eligible views: 56 in
the full-size timeline and 14 in the edge cases. It must not turn off
existing accelerations or enable still or diagnostic renders.

Only after that check passes, use the same binary to time the change:

```sh
(
  set -e
  cd .parity/mirror-verify
  ./Timing timing front > 1-front.json
  ./Timing timing decks > 2-decks.json
  ./Timing timing decks > 3-decks.json
  ./Timing timing front > 4-front.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/mirror-verify --decks --timing
```

Here `active` is just the newly enabled layer draws (48 scored per run).
`all` still covers 192 draws, including the six other families. See the
[Apple M2 parity and timing results](RESULTS.md#mirrored-layers-apple-m2-audit-and-timing).
This stays an optional benchmark arm; it is not a WebGL speedup.

#### Two separated layers (`--twins`)

A reflected layer can leave a wide gap in front of the next cloud.
This experiment uses the **same** prefix buffer and slab bounds, but
checks two sets of 32 bands. Each tile stores the outer interval and
the widest internal run of certified empty bands in eight bytes.
The fragment tests the actual jittered sample against the gap. It
still updates the march distance once per original step. No density,
scattering, lens, or accumulation math is approximated.

Use another fresh build. The executable and assembly manifest are
checked for every capture, and the regular three arms must still pass.
Do not copy earlier JSON into this run.

```sh
set -e
d=.parity/two-layers
node metal/Demo/Benchmark/front-local.mjs "$d" --twins
(cd "$d" && bash build-local.sh)
bin=$(shasum -a 256 "$d/Timing" | cut -c1-64)
for mode in base front decks twins; do
  (cd "$d" && ./Timing audit "$mode" > "audit-$mode.json")
done
node metal/Demo/Benchmark/front-report.mjs "$d" --twins --binary="$bin"
```

Only if that exits successfully, run the same three moving paths
in both orders, without mixing binaries:

```sh
i=0
for mode in front decks twins twins decks front; do
  i=$((i+1))
  (cd "$d" && ./Timing timing "$mode" > "$i-$mode.json")
done
node metal/Demo/Benchmark/front-report.mjs "$d" --twins --binary="$bin" --timing
```

The two layer variants must accelerate exactly the same 70 additional
audit draws, including the same 56 timeline poses. The reporter rejects
a missed dispatch or a changed fallback. Keep the 48 newly eligible
scored draws separate from all 192; the six other families still count
toward the total cost.

## Moving families versus WebKit (separate from Sun gate)

The **same 224-pose program** can compare the production Metal path with
the original WebGL 2 renderer. This is a second workload, not a substitute
for the fixed 124-pose Sun gate. The renderer itself doesn't use WebKit.

First run both [Metal image audits](#extended-moving-coverage-image-audit-then-metal-timing)
in a fresh `.parity/front-verify` as above. They must match on all 352
final images and histories before timing. Use that directory for this
sequence only, not the separate Metal-only comparison. Build the WebKit
control on the same Mac from that checkout. It needs the pinned Git
history through `715c313`, the locked parser and the prepared inputs.
The build recreates a private offline page from the local reference.
Don't distribute the prepared directories.

```sh
set -eu
node metal/Demo/Benchmark/front-local.mjs .parity/web-verify --web
(
  cd .parity/web-verify
  bash build-local.sh
)
(
  set -C
  cd .parity/front-verify
  (cd ../web-verify && ./Timing web) > 1-web.json
  ./Timing timing front > 2-front.json
  ./Timing timing front > 3-front.json
  (cd ../web-verify && ./Timing web) > 4-web.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/front-verify --web
```

Keep the two executables in their own folders and use only `web` in
the control folder. Run serially, without another active GPU workload.
Both paths draw the same scene, seed, camera, time and pixel dimensions,
then synchronously read one pixel after **each** draw. The report checks
both the full input plan and the packed Float32 contract. It requires
repeatable RGB probes within each API and reports cross-API differences.
Those probes do not establish WebKit image parity. A renderer name is
not a device identifier: keep both arms on one physical machine.

Each family's initial draw and three settling draws are excluded. The
report separates setup, first-draw times, Home and Guide, and the 192
scored poses. Each speed ratio divides Metal throughput by WebKit
throughput in that order. GPU times not supplied by WebKit stay null.
No frame-submission or display rate is inferred.

## Authored flights and longer sessions (experimental)

**Home and Guide are not the six named flights.** Selecting a flight
changes the camera, light and motion together. Four of the non-mirrored
flight presets have at least one component outside the moving path's
ordinary ±1 flow limit. At default wind 1.6 the extra path's 90 phase
limit also corresponds to 56.25 seconds of uninterrupted playback.
A fallback still renders the full original image.

This experiment compares the current Metal control, `front`, with
`routes`: exactly the same fragment and tile program but feeding the
existing conservative displacement formula the full requested flow
magnitudes through ±2 and the actual absolute wind phase through 1,000.
Neither the clock nor the uniforms are clamped. Both arms keep the
inside-Cumulus optimization first, skip the two reflected families, and
retain every other dispatch guard. There is no WebKit arm in this study.

Run from the checkout after preparing the local inputs as above:

```sh
set -eu
node metal/Demo/Benchmark/front-local.mjs .parity/route-verify --routes
(
  set -C
  cd .parity/route-verify
  bash build-local.sh
  ./Timing audit front > audit-front.json
  ./Timing audit routes > audit-routes.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/route-verify --routes
```

Require exact equality for all 376 final images, histories, argument
digests and cache counts. The profiler samples the actual Playback
controller at fixed elapsed times: six named flights to 60 seconds, then
eight freshly selected Home views to 650 seconds. Each group has 16
full-size poses. The extra 152 smaller draws exercise quality, blends,
rate and phase boundaries, and a cached return from a diagnostic view.
The Apple builds must agree on the exact JSON plan; the packed Float32
contract and both complete dispatch schedules are pinned independently.

Only after the image gate passes, collect both straight and reverse
orders. The first four draws after each switch are excluded; compare
168 warm draws in total and report the 99 newly enabled ones separately.
Keep the original mixed-family and fixed Sun-gate numbers separate.

```sh
(
  set -eC
  cd .parity/route-verify
  ./Timing timing front > 1-front.json
  ./Timing timing routes > 2-routes.json
  ./Timing timing routes > 3-routes.json
  ./Timing timing front > 4-front.json
)
node metal/Demo/Benchmark/front-report.mjs .parity/route-verify --routes --timing
```

## Signed motion bounds on the route study (optional, not production)

Use this instead of the two-arm `--routes` study to separate the effect
of *admitting* additional motion from *tightening* the empty-space search.
All three processes render exactly the route study above:

* `front`: shipping dispatch.
* `routes`: wider wind/time admission, current coarse tile test.
* `bend`: same admission as `routes`; switch to an additional compute
  kernel only for the 133 newly admitted draws. No fragment changes.

The extra kernel bounds the height interval, shear and spin of each tile
band. It keeps signed sine coefficients only for small arguments, uses
the full amplitude otherwise, includes the second-order rotation remainder
and both extremes of the wall blend, then intersects with the old bound.
An empty intersection leaves the original bound in place. Existing
footprint padding, the prefix table and the 32-lane reduction still apply.
This is a candidate, not proof for arbitrary drivers or weather settings.

After the ordinary local preparation, run on a Mac with Metal:

```sh
node metal/Demo/Benchmark/front-local.mjs .parity/bend --bend
(
  set -eC
  cd .parity/bend
  bash build-local.sh
  shasum -a 256 Timing > binary.sha256
  for arm in front routes bend; do
    ./Timing audit "$arm" > "audit-$arm.json"
  done
)
binary=$(awk '{print $1}' .parity/bend/binary.sha256)
node metal/Demo/Benchmark/front-report.mjs .parity/bend --bend --binary="$binary"
```

Require the **same executable** for all three arms, matching plan and
packed inputs, exact dispatch receipts and no changed final or history
hashes. The audit preserves the temporal sequence and hashes every pixel
in 64-row blocks. It does not retain three renderers in memory. Only
after all 376 draws per arm pass, use the same executable for timing:

```sh
(
  set -eC
  cd .parity/bend
  shasum -a 256 -c binary.sha256
  i=0
  for arm in front routes bend bend routes front; do
    i=$((i+1))
    ./Timing timing "$arm" > "$i-$arm.json"
  done
)
binary=$(awk '{print $1}' .parity/bend/binary.sha256)
node metal/Demo/Benchmark/front-report.mjs .parity/bend --bend --binary="$binary" --timing
```

The verifier checks the observed tile pipeline dispatch on all 115 newly
eligible timeline poses, of which 99 are warm. Compare `routes` and
`bend` for the incremental benefit, and both against `front`. Keep
setup, cold draws, all 168 warm draws, the 99 active warm draws and
both execution orders separate. This is not the fixed Sun benchmark.

## One renderer at a time: exact regression on smaller Macs

Use this instead of the two-renderer `regress` mode when memory is tight.
It runs the **entire ordered 193-draw sequence twice**. The first process
withholds the optional range pipelines; the second uses normal dispatch.
Each process has one renderer, one target and a reusable 64-row buffer.
Do not split the timeline, launch the arms concurrently or combine results
from different builds. Shader inputs, full resolution and all history
transitions are unchanged.

After the usual private resource preparation, from the checkout root on a
Metal Mac:

```sh
set -eu
node metal/Demo/Benchmark/front-local.mjs .parity/stream --stream
(
  set -C
  cd .parity/stream
  bash build-local.sh
  ./Timing control > control.json
  ./Timing current > current.json
)
binary=$(shasum -a 256 .parity/stream/Timing | awk '{print $1}')
node metal/Demo/Benchmark/stream-report.mjs .parity/stream "$binary"
```

The verifier checks the exact binary, adapter manifest, device name, plan,
pipelines, complete uniform bytes, cache generations, history slot and the
152 accelerated / 41 fallback decisions. For **each** final and history
plane it checks SHA-256 over every unpadded RGBA byte, in the same row
order as `capture`. Any mismatch names the draw and fails the check. A hash
does not quantify the error; do not interpret mismatches as tolerable
without a separate pixel comparison. Keep the two JSON files and the
printed executable hash together.

At 1,283 × 779 the transfer buffer is 344,064 bytes, versus 4,187,904 for a
full padded plane. Removing the second set of scene, target and history
textures avoids 28,779,336 logical texture bytes before driver alignment,
compression and optional range data. These are layout sizes, **not**
a measured process-memory reduction. `sampledMetalBytes` is the largest
device allocation reading sampled around draws, not peak RSS. Extra
readback fences make this an integrity check only, never an FPS test.

## Paused views and ordered stills (experimental)

This separate, **untimed** study tests the existing range shader with
standard and fine quality and with nonzero history blending. It changes
only which draws may use that shader in the test harness. It does not
enable those paths in the viewer or change the fixed Sun benchmark.

The queue includes the paused home view for every cloud, a camera move,
eight ordered still samples, normal medium quality, moving history, an
inspection pass, the return to composite, and an out-of-range flow
control. Two families also get full-resolution multi-sample runs. Keep
the complete sequence intact so every tap sees its actual predecessor.

```sh
set -eu
node metal/Demo/Benchmark/front-local.mjs .parity/fine --fine
(
  set -C
  cd .parity/fine
  bash build-local.sh
  ./Timing control > control.json
  ./Timing current > current.json
)
binary=$(shasum -a 256 .parity/fine/Timing | awk '{print $1}')
node metal/Demo/Benchmark/stream-report.mjs .parity/fine "$binary" --fine
```

Here `current` is the study arm, not the shipping dispatch. Expect 170
draws, 112 newly eligible, six existing moving draws and 52 deliberate
fallbacks. There must be **zero** changes in both the final image and
the stored history across 19,450,768 pixels per plane. The two
mirrored families never use the candidate. For the other six, the
same skirt rejects a field sample before quality-dependent detail:
the worst permitted threshold is 0.32305, above 82/255. The prepass
uses the original subpixel offset. Each sample keeps its original
step size, jitter, accumulation order, history slot and blend cap.

A cloud WebGL 2 replay of this schedule matched all 170 final images,
histories, probes, lobe records, and draw-state records. A forced empty
grid changed both image planes. These checks validate the bounds model,
not Apple compiler behavior. Require the separate native hash comparison
above before considering any change in production.

## CPU seed edits (experimental)

Changing the seed or cloud family has a separate CPU cost. The optional
study builds the production serial generator and a disjoint-plane candidate
in one optimized executable. The latter records stamps in RNG order, caches
their squared X/Y coordinates, then assigns each Z plane to exactly one
synchronous dispatch iteration. It keeps the order of **every** lobe and
reuses the production row loop, including rounding after each contribution.
The renderer and app do not select this path.

After `node metal/tools/prepare.mjs`, use a fresh ignored directory:

```sh
node metal/Demo/Benchmark/seed-stage.mjs .parity/seeds
(
  cd .parity/seeds
  bash build.sh ../../metal/CloudLabMetal/Generated "$PWD/cache"
  ./SeedProbe > forward.json
  ./SeedProbe --reverse > reverse.json
)
node metal/Demo/Benchmark/seed-report.mjs .parity/seeds/{forward,reverse}.json
```

The build also accepts the local pinned oracle above as the first argument
instead of `Generated`. Keep all assembled files local. The default 80 draws
cover eight families and ten seeds, including 0 and UInt32.max. Add
`--sweep` to both runs for 256 seeds (2,048 pairs). A run emits results only
after comparing every voxel, Float32 lobe bit pattern and Float64 offset.
The two input orders swap the first implementation in every pair. The report
counts the comparison bytes once per pair and includes dispatch startup.
This is wall time for CPU generation alone, **not** GPU bake time, UI
latency, FPS or a WebGL comparison.

A nine-CPU Linux run of the extended sweep matched 2,064,743,168 bytes
in **each** order. Serial medians were 6.14 and 6.16 ms, compared to
1.36 and 1.33 ms striped. Corresponding p95s were 11.49/10.82 and
2.75/3.06 ms. The separate [Apple M2 replay](RESULTS.md#cpu-seed-generation-on-apple-m2)
checked 80 pairs per order and measured about 4× at the median.
Neither result changes which builder the app uses.
