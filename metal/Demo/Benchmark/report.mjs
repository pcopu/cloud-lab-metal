// Consume raw data only. Do not silently discard slow or failed samples.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const root = process.argv[2];
assert(root,'Supply the timing output directory');
const read = name=>JSON.parse(readFileSync(join(root,name+'.json'),'utf8'));
const validity = read('comparison');
const count = 1283*779;
assert.equal(validity.pixels,count);
assert.match(validity.plan,/^[0-9a-f]{64}$/);
assert.deepEqual(validity.frames.map(f=>f.frame),[0,1,2,3,16,34,52,70,88,106,123]);
const summary = {changed:0,pixels:0,max:[0,0,0,0],sum:[0,0,0,0]};
for (const f of validity.frames) {
  assert(Number.isInteger(f.changed) && f.changed>=0 && f.changed<=count);
  assert(f.max.length === 4 && f.sum.length === 4);
  summary.changed += f.changed;
  summary.pixels += count;
  for (let c=0;c<4;c++) {
    assert(Number.isInteger(f.max[c]) && f.max[c]>=0 && f.max[c]<=255);
    assert(Number.isInteger(f.sum[c]) && f.sum[c]>=f.max[c] && f.sum[c]<=f.changed*f.max[c]);
    summary.max[c] = Math.max(summary.max[c],f.max[c]);
    summary.sum[c] += f.sum[c];
  }
}

function stats(series) {
  if(series.length===0) return null;
  assert(series.every(v=>Number.isFinite(v) && v>=0));
  const sorted = [...series].sort((a,b)=>a-b);
  const pct = p=>sorted[Math.ceil(series.length*p)-1];
  const mean = series.reduce((a,b)=>a+b,0)/series.length;
  return {count:series.length,mean,p50:pct(.5),p95:pct(.95),p99:pct(.99),peak:sorted.at(-1)};
}
function run(frames) {
  const wall = stats(frames.map(f=>f.wall));
  assert(wall.mean>0);
  const gpu = frames.map(f=>f.gpu).filter(f=>f!==null);
  return {wall,submit:stats(frames.map(f=>f.submit)),gpu:stats(gpu),
    fps:1000/wall.mean,medianFPS:1000/wall.p50,
    over16ms67:frames.filter(f=>f.wall>1000/60).length,
    over33ms33:frames.filter(f=>f.wall>1000/30).length};
}
function compareShapes(shapes) {
  if (shapes === undefined) return null; // old offscreen records had no CPU pair
  assert.equal(shapes.length,80);
  const seeds = [0,1,18,19,41,32767,44711,123456789,4294967294,4294967295];
  const families = [...new Set(shapes.map(v=>v.family))].sort();
  assert.equal(families.length,8);
  const times = rows=>({original:stats(rows.map(r=>r.original)),
                        candidate:stats(rows.map(r=>r.candidate))});
  for (const [i,r] of shapes.entries()) {
    assert.equal(r.family,families[i%8]);
    assert.equal(r.seed,seeds[Math.floor(i/8)]);
    assert(Number.isInteger(r.bytes) && r.bytes>112*80*112);
  }
  return {pairs:shapes.length,exactBytes:shapes.reduce((n,r)=>n+r.bytes,0),...times(shapes),
    byFamily:Object.fromEntries(families.map(name=>[name,times(shapes.filter(r=>r.family===name))]))};
}

const pool = {web:[],metal:[],special:[]};
const runs = ['web','metal','special','special','metal','web'].map((variant,i)=>{
  const r = read((i+1)+'-'+variant);
  assert.equal(r.variant,variant);
  assert.equal(r.backend,variant==='web'?'WebGL2/WebKit':'Metal');
  assert.equal(r.plan,validity.plan);
  assert.equal(r.width,1283);
  assert.equal(r.height,779);
  assert.equal(r.measured,108);
  assert.equal(r.warmup,12);
  assert.equal(r.records.length,124);
  assert(Number.isFinite(r.ready) && r.ready>=0);
  for(const frame of r.records) {
    assert(frame.rgb.length===3 && frame.rgb.every(channel=>Number.isInteger(channel)&&channel>=0&&channel<=255));
    assert(Number.isFinite(frame.submit) && frame.submit>=0 && frame.submit<=frame.wall);
    assert(frame.wall>0 && Number.isFinite(frame.wall));
  }
  const timed = r.records.slice(16);
  pool[variant].push(...timed);
  return {variant,device:r.device,setup:r.ready,
    firstSeedLightReset:r.records.slice(0,4).map(row=>row.wall),
    ...run(timed),segments:[0,36,72].map(n=>run(timed.slice(n,n+36)))};
});
const pooled = Object.fromEntries(Object.entries(pool).map(([k,v])=>[k,run(v)]));
console.log(JSON.stringify({type:'serialized cost (ms), not display FPS',plan:validity.plan,runs,pooled,
  seedChangeCPU:compareShapes(validity.forms),genericVsSpecializedPixels:summary},null,2));
