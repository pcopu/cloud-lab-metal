// Diagnostic interval arithmetic only, not a wall-score gate.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const [capture, reference] = process.argv.slice(2);
const read = p=>JSON.parse(readFileSync(p,'utf8'));
const run = read(capture);
assert.equal(run.backend,'Metal');
assert.match(run.variant,/^(metal|special)-stages$/);
assert.equal(run.plan,'d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b');
assert.deepEqual([run.width,run.height,run.records.length,run.measured,run.warmup],[1283,779,124,108,12]);
const diag=run.stageDiagnostic;
if (diag.unsupported) { console.log(JSON.stringify(diag)); process.exit(2); }
const keys=['traceVertex','traceFragment','historyMip','lensVertex','lensFragment'];
assert.equal(diag.intervalMS.length,124);
assert(Number.isFinite(diag.cpuSpanMS) && diag.cpuSpanMS>0 && diag.msPerTick>0);
assert(Math.abs(diag.cpuSpanMS-diag.elapsedMS)<Math.max(2,diag.elapsedMS*.02));
const ref=reference&&read(reference);
if(ref) {
  assert.equal(run.plan,ref.plan); assert.equal(ref.device,run.device);
  assert.equal(run.variant,ref.variant+'-stages');
  assert.deepEqual(run.records.map(r=>r.rgb),ref.records.map(r=>r.rgb));
}
let previous=0;
const missing={}, rows=diag.intervalMS.map((marks,index)=>{
  const {gpu,wall}=run.records[index];
  assert(gpu>0 && wall>=gpu-.1);
  const row={gpu,wall};
  const spans=[];
  for (const name of keys) {
    const mark=marks[name];
    if(!mark) {missing[name]=(missing[name]||0)+1; continue;}
    const [s,e]=mark;
    assert(0<=s && s<e && e<=diag.cpuSpanMS && e-s<gpu+.1,'Invalid '+name+' at '+index);
    assert(s>=previous-.01,'Reused or stale sample at '+index);
    row[name]=e-s; spans.push(mark);
  }
  if(spans.length) previous=Math.max(...spans.map(x=>x[1]));
  if(spans.length===keys.length) {
    spans.sort((a,b)=>a[0]-b[0]);
    let covered=0, frontier=0;
    for (const [start,end] of spans) {
      covered+=Math.max(0,end-Math.max(start,frontier));frontier=Math.max(end,frontier);
    }
    assert(covered<=gpu+.1,'Invalid interval union at '+index);
    row.union=covered;
    row.unattributed=gpu-covered;
  }
  return row;
});
assert.deepEqual(missing,diag.missing);
const stats=a=>{
  if(!a.length) return {n:0};
  a.sort((x,y)=>x-y);
  return {n:a.length,mean:a.reduce((s,t)=>s+t,0)/a.length,p95:a[Math.ceil(a.length*.95)-1]};
};
const group=rs=>Object.fromEntries(['gpu','wall',...keys,'union','unattributed'].map(key=>[key,stats(rs.map(r=>r[key]).filter(Number.isFinite))]));
console.log(JSON.stringify({diagnosticOnly:true,device:run.device,variant:run.variant,comparableOnePixel:!!ref,missing,
  hot:group(rows.slice(16)),segments:[16,52,88].map(n=>group(rows.slice(n,n+36)))},null,2));
