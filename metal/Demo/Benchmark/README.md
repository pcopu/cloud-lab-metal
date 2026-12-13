# Same-device timing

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
- **special**: diagnostic constant folding within the composite cumulus trace stage, only for this quality-0, no-accumulation flight. No other scenario is eligible. This does not change the production engine.
- **pixels**: compare full 8-bit RGBA outputs from generic and specialized rendering across eleven frames. Keep raw differences even when small. Separately compare 80 pairs of formation builds and their packed lobe data, offsets and voxel bytes. Ordering alternates between the two Swift implementations. Seed timings are not display FPS.

Each run includes first frame, seed change, light change, reset, 12 warmups and 108 measured frames in three sections of Sun gate. The plan digest, dimensions, variant, engine setup time in milliseconds and all per-frame records are in each result. Reject mismatched plan hashes. Report cold interactions separately. Calculate FPS from elapsed samples, not the average of instantaneous reciprocals. Run the second pass in reverse to expose warm-up or order effects.

Use `node metal/Demo/Benchmark/report.mjs .parity/timing` from the repository root to validate the six result files. The per-frame budget exceedances count serialized cost only, not missed display refreshes.

## Visible scheduling

Use a local checkout that includes the original app snapshot `5d08556c` in Git history. Run these separately from the GPU probe, with a quiet, unobstructed Retina screen. Each run briefly displays a nonactivating 1120×680-point test panel. This command is **not headless**.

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

The optional `special` variant uses the same diagnostic trace specialization as the offscreen probe. To measure it, run `web original paced special special paced original web` and pass `--special` to the reader. Never infer a visual pass solely from a timing improvement.
