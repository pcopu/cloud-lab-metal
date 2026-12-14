// Verify raw image/history digests before admitting a configuration.
// The two clocks below are intentionally different: a Metal-only screen
// can compare against Entry, never against a stale WebKit measurement.
import assert from 'node:assert/strict';
import { readFileSync, lstatSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const [dir, mode = '--admit'] = process.argv.slice(2);
assert(dir && process.argv.length <= 4 && ['--admit','--metal','--paired'].includes(mode),
       'Usage: node packet-report.mjs capture-dir [--admit | --metal | --paired]');
const plan = 'd52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b';
const stamps = {
  base: '9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  wide: 'd41c83d634b5ca802d7e15dc4808bcfc926dba2052ee7f6ee272879334a4f2b8',
  bits: 'f0905750011bb0e6950664790dc576a49488d617dfe85172e36bddc58a3dc4d6',
  gap:  'cbb78c30f0f4cff984e697d00af5fa678acc61e5e9697fb5589d887636717944'
};
const pairs = '1065c22709b7b617e035baeb943976086e8e05e89f187a2f92e574adfb77f403';
const singles = '4f33a4c038293f469a5525579f032d89f16f58e7aa89efb41353754eda1ce3d4';
const indices = [0,1,2,3,16,34,52,70,88,106,123];
const count = 1283 * 779;
const digest = h => typeof h === 'string' && /^[0-9a-f]{64}$/.test(h);
const nonnegative = n => Number.isFinite(n) && n >= 0;

function capture(file, arm, draws) {
  const path = join(dir,file), st = lstatSync(path);
  assert(st.isFile() && st.size > 0 && st.size < 2000000, file);
  const v = JSON.parse(readFileSync(path,'utf8'));
  const web = arm === 'web', packet = !web && arm !== 'base';
  assert.equal(v.plan, plan, file);
  assert.equal(v.selected, web ? 0 : draws, file);
  assert.deepEqual(v.pipelines, web ? [] : [stamps[arm]], file);
  assert.deepEqual(v.tableBytes, web ? [] : [1495932], file);
  assert.deepEqual(v.fineBytes, packet ? [2867200] : [], file);
  assert.equal(v.fineBuilds, packet ? 3 : 0, file);
  assert.deepEqual(v.endpoints, web ? [] : [packet ? singles : pairs], file);
  return v;
}

const verdicts = {};
let reference, geometry;
for (const arm of Object.keys(stamps)) {
  const v = capture('pixels-'+arm+'.json',arm,indices.length);
  assert.equal(v.pixels,count);
  assert.deepEqual(v.frames.map(f => f.frame),indices);
  assert(v.frames.every(f => digest(f.final) && digest(f.history)));
  const shapeKey = v.forms.map(f => [f.family, f.seed, f.bytes]);
  assert.equal(shapeKey.length,80);
  assert.equal(new Set(shapeKey.map(([f,s]) => f+':'+s)).size,80);
  geometry ??= shapeKey;
  assert.deepEqual(shapeKey,geometry,'Different geometry probes');
  reference ??= v.frames;
  const changed = key => v.frames.filter((f,i) => f[key] !== reference[i][key]).map(f => f.frame);
  const final = changed('final'), history = changed('history');
  verdicts[arm] = {accepted: !final.length && !history.length, final, history};
}
const approved = Object.keys(stamps).filter(a => verdicts[a].accepted);
const result = {plan, pixelsPerImage:count, imagesPerArm:indices.length, verdicts, approved};
if (mode !== '--admit') {
  assert(approved.length > 1, 'No candidate matched Entry');
  const half = mode === '--paired' ? ['web',...approved] : approved;
  const order = [...half,...[...half].reverse()];
  const expected = order.map((a,i) => (i+1)+'-'+a+'.json');
  assert.deepEqual(readdirSync(dir).filter(f => /^\d+-.*\.json$/.test(f)).sort(),
                   [...expected].sort(),'Missing, rejected or stale timing arms');

  let device, witness;
  result.clocks = mode === '--paired' ? 'serial WebKit and Metal' : 'serial Metal only';
  result.runs = order.map((arm,i) => {
    const r = capture(expected[i],arm,124);
    assert.equal(r.variant,arm);
    assert.deepEqual([r.width,r.height,r.records.length,r.warmup,r.measured],[1283,779,124,12,108]);
    const web = arm === 'web';
    assert.equal(r.backend,web ? 'WebGL2/WebKit' : 'Metal');
    for (const row of r.records) {
      assert(nonnegative(row.wall) && row.wall > 0 && nonnegative(row.submit));
      assert(web ? row.gpu === null : nonnegative(row.gpu) && row.gpu > 0);
      assert(row.rgb.length === 3 && row.rgb.every(c => Number.isInteger(c) && c>=0 && c<=255));
    }
    if (!web) {
      device ??= r.device;
      assert(device && device === r.device);
      const RGB = r.records.map(q => q.rgb);
      witness ??= RGB;
      assert.deepEqual(RGB,witness,'Different timed Metal witnesses');
    }
    const mean = values => values.reduce((s,x) => s+x,0)/values.length;
    const hot = r.records.slice(16);
    const times = hot.map(q => q.wall).sort((a,b) => a-b);
    const p = n => times[Math.ceil(times.length*n)-1];
    const shots = ['approach','interior','departure'].map((name,j) => {
      // Keep chronological order. The quantile copy above is sorted.
      const rows = hot.slice(j*36,(j+1)*36);
      return {name, fps:1000/mean(rows.map(q => q.wall)),
              gpuMs:web ? null : mean(rows.map(q => q.gpu))};
    });
    return {arm, shots, fps:1000/mean(times), wallMs:mean(times),
            gpuMs:web ? null : mean(hot.map(q => q.gpu)),
            p50Ms:p(.50), p95Ms:p(.95), p99Ms:p(.99),
            coldMs:r.records.slice(0,4).map(q => q.wall)};
  });
  result.device = device;
  result.relativeToEntry = {};
  for (const arm of approved.slice(1)) {
    const rates = a => result.runs.filter(r => r.arm === a).map(r => r.fps);
    const control = rates('base');
    result.relativeToEntry[arm] = rates(arm).map((v,i) => v/control[i]);
  }
}
console.log(JSON.stringify(result,null,2));
