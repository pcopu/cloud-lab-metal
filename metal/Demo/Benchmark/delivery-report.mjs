// Queue latency is distinct from GPU throughput and physical touch latency.
// Check the real elapsed camera replay, including any skipped callbacks.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { summarize } from './realtime.mjs';

const root=process.argv[2];
assert(root,'Supply the eight real-time delivery reports');
const modes=['standard','duo','metal1','metal2','metal2','metal1','duo','standard'];
const scopes=['steady','all'];
let display;
const runs=modes.map((mode,i)=>{
  const name=(i+1)+'-'+mode+'.json';
  const row=JSON.parse(readFileSync(join(root,name)));
  assert.equal(row.source,'After');
  assert.equal(row.backend,'Metal');
  assert.equal(row.clockMode,mode);
  assert.equal(row.plan,'d4e73dd0b70feed166b2a67a9920f0e2e597c2c24913f41405d855e08f7bf34b');
  assert.equal(row.engine,'08ff94bceda46bfb7c0d71fbadde54675d60ba04893fc1e8bbffafe975e7c639');
  assert.equal(row.width,1283);
  assert.equal(row.height,779);
  assert.equal(row.nominalHz,60);
  assert.equal(row.scale,2);
  const id=[row.device,row.screen];
  display??=id;
  assert.deepEqual(id,display);
  assert.equal(row.drawableLimit,mode==='duo'?2:3);
  const supplied=mode.startsWith('metal');
  assert.equal(row.requestedFrames,supplied?Number(mode.slice(-1)):0);
  assert(Number.isInteger(row.suppliedCount));
  if(supplied) assert(row.suppliedCount>=row.records.length);
  else assert.equal(row.suppliedCount,0);
  const result=summarize(row);
  assert.equal(result.submits,result.specialized);
  assert.equal(result.submits,result.envelope);
  assert(result.first.observed && result.seed.observed && result.light.observed);
  for(const scope of scopes) {
    const section=result[scope];
    assert(section.interval && section.presentLatency);
    // The drawable arrives *with* a Metal display-link callback. The time
    // waiting for one cannot be inferred from the tiny hook overhead.
    if(supplied) section.acquire=null;
  }
  return {order:i+1,mode,drawableLimit:row.drawableLimit,requestedFrames:row.requestedFrames,...result};
});
console.log(JSON.stringify({complete:true,display,units:'ms unless labeled; presentLatency starts at the render callback, not the original input event',runs},null,2));
