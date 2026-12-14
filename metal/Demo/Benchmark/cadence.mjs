// Analyze browser animation callbacks separately from real Metal presentations.
// A callback is *not* evidence that the browser composited a frame.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const root = process.argv[2];
assert(root,'Supply the cadence report directory');
const order = ['web','original','paced'];
if(process.argv.includes('--special')) order.push('special');
let plan,nominal,scale,screen;
function stats(samples) {
  if(!samples.length) return null;
  assert(samples.every(f=>Number.isFinite(f) && f>=0));
  const values = [...samples].sort((x,y)=>x-y);
  const position = p=>values[Math.ceil(values.length*p)-1];
  return {count:values.length,mean:values.reduce((s,x)=>s+x,0)/values.length,
    p50:position(.5),p95:position(.95),p99:position(.99),peak:values.at(-1)};
}
function timing(deltas) {
  const ms = stats(deltas);
  assert(ms && ms.p50 > 0);
  // One interval spanning N refreshes missed N-1 nominal refresh slots. A
  // high-refresh/variable display may choose a different actual rate, so this
  // estimate is separate from the API's observed zero-time drawable count.
  const missed = hz=>deltas.reduce((n,x)=>n+Math.max(0,Math.round(x*hz/1000)-1),0);
  return {interval:ms,fps:1000/ms.mean,medianFPS:1000/ms.p50,
    estimatedMissed60Hz:missed(60),estimatedMissedAtMaximum:missed(nominal),
    stallsOver40ms:deltas.filter(f=>f>40).length,
    stallsOver50ms:deltas.filter(f=>f>50).length};
}
const all = new Map();
const runs = [...order,...[...order].reverse()].map((variant,k)=>{
  const r = JSON.parse(readFileSync(join(root,(k+1)+'-'+variant+'.json')));
  plan ??= r.plan;
  nominal ??= r.nominalHz;
  scale ??= r.scale;
  if(k===0) screen = r.screen;
  assert.equal(r.screen,screen);
  if(screen!==undefined) assert(Number.isInteger(screen));
  assert.match(plan,/^[0-9a-f]{64}$/);
  assert(nominal>0 && scale>=1.2);
  assert.equal(r.plan,plan);
  assert.equal(r.nominalHz,nominal);
  assert.equal(r.scale,scale);
  assert.equal(r.width,1283);
  assert.equal(r.height,779);
  assert.equal(r.variant,variant);
  assert.equal(r.visibleAtFinish,true);
  assert.equal(r.warmup,12);
  assert.equal(r.measured,108);
  assert.equal(r.records.length,124);
  const web = variant==='web';
  // Compare actual JS entry times, not the timestamps requested for the
  // animation phase. Neither WebKit signal proves a physical presentation.
  const key = web ? 'from' : 'present';
  assert.equal(r.backend,web?'WebGL2/WebKit':'Metal');
  assert.equal(r.signal,web?'requestAnimationFrame':'presentedTime');
  for(const frame of r.records) {
    assert(Number.isFinite(frame.from) && frame.from>=0);
    assert(Number.isFinite(frame.submit) && frame.submit>=0);
    assert(Number.isFinite(frame[key]) && frame[key]>=0);
    if(web) assert(Number.isFinite(frame.callback) && frame.callback>=0);
    else assert(Number.isFinite(frame.acquire) && frame.acquire>=0 && frame.acquire<=frame.submit);
  }
  const droppedIndices = web ? null : r.records.flatMap((v,i)=>v.present===0?[i]:[]);
  const samples = r.records.slice(16);
  const requested = web ? timing(samples.slice(1).map((v,i)=>v.callback-samples[i].callback)) : null;
  const times = [];
  const values = [];
  for (const frame of samples) {
    if(web || frame[key]>0) times.push(frame[key]);
    if(frame.gpu!==undefined) values.push(frame.gpu);
  }
  assert(times.length>1 && times.every((t,i)=>i===0 || t>times[i-1]));
  const gaps = times.slice(1).map((value,i)=>value-times[i]);
  if(!all.has(variant)) all.set(variant,{gaps:[],dropped:web?null:0,signal:r.signal});
  const group = all.get(variant);
  group.gaps.push(...gaps);
  const dropped = web ? null : samples.length-times.length;
  if(!web) group.dropped += dropped;
  return {variant,signal:r.signal,setup:r.ready,
    timingBasis:web?'callback entry (proxy)':'actual drawable presentation',
    requestedClock:requested,droppedIndices,
    droppedCold:web?null:droppedIndices.filter(i=>i<4).length,
    droppedWarmup:web?null:droppedIndices.filter(i=>i>=4 && i<16).length,
    firstSeedLightReset:r.records.slice(0,4).map((row,i)=>({
      submit:row.submit,gpu:row.gpu,dropped:web?null:row.present===0,
      presentLatency:web||!row.present?null:row.present-row.from,
      nextCallback:web?r.records[i+1].from-row.from:null
    })),
    skippedBusyAllPhases:r.busy??null,dropped,submit:stats(samples.map(f=>f.submit)),gpu:stats(values),
    acquire:web?null:stats(samples.map(f=>f.acquire)),...timing(gaps)};
});
const pooled = Object.fromEntries([...all.entries()].map(([k,v])=>[k,
  {signal:v.signal,dropped:v.dropped,...timing(v.gaps)}]));
console.log(JSON.stringify({plan,nominal,scale,screen,runs,pooled},null,2));
