import { strict as assert } from 'node:assert';
import { join } from 'node:path';
import { readFileSync } from 'node:fs';

const dir=process.argv[2]??'.parity/families';
const load=name=>JSON.parse(readFileSync(join(dir,name+'.json'),'utf8'));
const contract='3d0dd634f1b8d21900688621f4dfa921e90230d0a4f99c319704ca02dd5d4f1f';
const expected=load('pixels');
const {device,plan}=expected;
const validHash=v=>assert.match(v,/^[0-9a-f]{64}$/);
const counts=(num)=>[0,...Array(7).fill(num)];
const stages=['home','guide','later','restart','blend','normal','still','inspection'];
assert.equal(expected.contract,contract);
assert.deepEqual(expected.hits,counts(4));
assert.equal(expected.records.length,64);
assert.equal(typeof device,'string');
validHash(plan);
const families=Array.from({length:8},(_,kind)=>({
  kind,final:0,history:0,max:[0,0,0,0],pixels:0,witnessDeltas:0,orders:[{},{}]
}));
const byte=v=>Number.isInteger(v)&&v>=0&&v<=255;
for (const [i,r] of expected.records.entries()) {
  const kind=i>>3, j=i%8, pixels=j<3?1283*779:192*117;
  assert.equal(r.kind,kind);
  assert.equal(r.view,stages[j]);
  assert.equal(r.frame,kind*28+[0,16,27,0,0,0,0,0][j]);
  assert.equal(r.pixels,pixels);
  assert.equal(r.active,kind>0&&j<4);
  const row=families[kind];
  row.pixels+=pixels;
  for (const part of ['final','history']) {
    const [a,b]=r[part+'SHA'];
    validHash(a); validHash(b);
    const [n,...errors]=r[part];
    assert(Number.isInteger(n)&&n>=0&&n<=pixels);
    assert(errors.length===4 && errors.every(byte));
    assert.equal(a===b,n===0);
    assert.equal(Math.max(...errors)===0,n===0);
    if (part==='final') assert.equal(errors[3],0);
    if (kind===0 || j>=5) assert.equal(n,0,'Different fallback output');
    row[part]+=n;
    row.max=row.max.map((value,k)=>Math.max(value,errors[k]));
  }
}

// A failed image gate is not an incomplete performance run. Report its
// own evidence without fabricating zero timings or relaxing the reader.
if (process.argv[3]==='--pixels-only') {
  const exact=families.every(f=>!(f.final||f.history));
  const images=families.map(({kind,pixels,final,history,max})=>({kind,pixels,final,history,max}));
  console.log(JSON.stringify({device,plan,contract,images,exact,timed:false},null,2));
  process.exitCode=exact?0:2;
} else {
function describe(group) {
  const warm=group.slice(4);
  const sorted=warm.map(a=>a.wall).sort((a,b)=>a-b);
  return {first:group[0].wall,
    fps:1000*warm.length/sorted.reduce((a,b)=>a+b),
    p95:sorted[Math.ceil(warm.length*.95)-1]};
}
const order=['web','metal','special','special','metal','web'];
const setup=[];
let baseline;
for (const [i,arm] of order.entries()) {
  const run=load((i+1)+'-'+arm);
  assert.equal(run.plan,plan);
  assert.equal(run.contract,contract);
  assert.equal(run.variant,arm);
  assert.equal(run.records.length,224);
  assert.equal(run.width,1283); assert.equal(run.height,779);
  assert.equal(run.warmup,4); assert.equal(run.measured,192);
  assert.equal(run.backend,arm==='web'?'WebGL2/WebKit':'Metal');
  assert(Number.isFinite(run.ready) && run.ready>=0);
  setup.push({arm,ready:run.ready});
  if (arm!=='web') {
    assert.equal(run.device,device);
    assert.deepEqual(run.hits,counts(arm==='special'?28:0));
  }
  for (const [j,r] of run.records.entries()) {
    assert(Number.isFinite(r.submit) && r.submit>=0 && r.wall>=r.submit);
    assert(Number.isFinite(r.wall) && r.wall>0);
    assert(r.gpu===null || (Number.isFinite(r.gpu) && r.gpu>=0));
    assert(r.rgb.length===3 && r.rgb.every(byte));
    if (baseline && arm!=='web' && r.rgb.some((v,k)=>v!==baseline[j].rgb[k])) {
      families[Math.floor(j/28)].witnessDeltas++;
    }
  }
  if (arm==='metal' && i===1) baseline=run.records;
  for (const f of families) {
    const j=f.kind*28;
    f.orders[i>=3?1:0][arm]=describe(run.records.slice(j,j+28));
  }
}
const exact=families.every(f=>!(f.final||f.history||f.witnessDeltas));
console.log(JSON.stringify({device,plan,contract,setup,families,exact},null,2));
if(!exact) process.exitCode=2;
}
