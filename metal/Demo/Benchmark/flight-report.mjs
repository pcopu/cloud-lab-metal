// Fixed-cost and batch rates are distinct measurements. Don't combine them.
// In particular, a group of 36 frames is NOT 36 individual latency samples.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const root=process.argv[2];
assert(root,'Supply a flight trial directory');
const read=file=>JSON.parse(readFileSync(join(root,file+'.json')));
const candidates=new Map([['--envelope','envelope'],['--near','near'],['--engine','engine'],['--bounded','engine'],['--saturated','engine'],['--occupied','engine']]);
const candidate=process.argv.length===3?'pair':candidates.get(process.argv[3]);
assert(candidate && process.argv.length<=4,'Expected optional --envelope, --near, --engine, --bounded, --saturated or --occupied');
const plan='d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b';
const sources={
  auto:'e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5',
  near:'b0cf2181b0e185efab90926572ae677472ea6909869d6a91b7d8b76bbd712213',
  engine:process.argv[3]==='--bounded'?'0087b265de2e212920f333d288237f9fb70956d6a7796d344d4926264291980e':
    process.argv[3]==='--saturated'?'26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83':
    process.argv[3]==='--occupied'?'e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653':'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  envelope:'0087b265de2e212920f333d288237f9fb70956d6a7796d344d4926264291980e',
  pair:'5933d5137238ab2951c8f6607324146599870ca0fe6834c4d551b7540fed68ff'
};
const order=['web','auto',candidate,candidate,'auto','web'];
const layout=[[0,1],[1,1],[2,1],[3,1],[4,12],[16,36],[52,36],[88,36]];
const finite=Number.isFinite;
const sum=list=>list.reduce((a,b)=>a+b,0);
const checkBytes=(channels,n)=>assert(Array.isArray(channels)&&channels.length===n&&channels.every(c=>Number.isInteger(c)&&c>=0&&c<=255));
function compare() {
  const info=read('comparison');
  assert.equal(info.plan,plan);
  assert.equal(info.pixels,1283*779);
  assert.deepEqual(info.pipelines,[sources.auto,sources[candidate]]);
  assert.equal(info.selected,22);
  assert.equal(info.forms.length,80);
  assert.deepEqual(info.frames.map(v=>v.frame),[0,1,2,3,16,34,52,70,88,106,123]);
  let changed=0;
  const max=[0,0,0,0], abs=[0,0,0,0];
  for(const frame of info.frames) {
    assert(Number.isInteger(frame.changed)&&frame.changed>=0&&frame.changed<=info.pixels);
    checkBytes(frame.max,4);
    assert.equal(frame.sum.length,4);
    for(const [i,m] of frame.max.entries()) {
      const total=frame.sum[i];
      assert(Number.isInteger(total)&&total>=m&&total<=frame.changed*m);
      max[i]=Math.max(max[i],m);
      abs[i]+=total;
    }
    assert(sum(frame.sum)>=frame.changed);
    changed+=frame.changed;
  }
  return {changed,compared:info.pixels*info.frames.length,max,abs,exact:changed===0};
}
function cost(records) {
  const times=records.map(f=>f.wall);
  const sorted=[...times].sort((a,b)=>a-b);
  const at=q=>sorted[Math.ceil(q*sorted.length)-1];
  return {count:times.length,ms:sum(times),rate:times.length*1000/sum(times),
    p50:at(.5),p95:at(.95),p99:at(.99),over50:times.filter(t=>t>50).length};
}
function probeDiff(a,b) {
  let changed=0,max=0;
  for(const [i,rgb] of a.entries()) {
    const delta=Math.max(...rgb.map((c,j)=>Math.abs(c-b[i][j])));
    if(delta>0) changed++;
    max=Math.max(max,delta);
  }
  return {changed,max};
}
const devices=new Map();
function timing(batch) {
  const prefix=batch?'batch-':'';
  const colors=new Map();
  const runs=order.map((arm,i)=>{
    const r=read(prefix+(i+1)+'-'+arm);
    assert.equal(r.plan,plan);
    assert.equal(r.variant,prefix+arm);
    const web=arm==='web';
    assert.equal(r.backend,web?'WebGL2/WebKit':'Metal');
    assert.equal(r.selected,web?0:124);
    assert.deepEqual(r.pipelines,web?[]:[sources[arm]]);
    assert.deepEqual([r.width,r.height,r.warmup,r.measured,r.records.length],[1283,779,12,108,124]);
    assert(typeof r.device==='string'&&r.device.length>0);
    if(!devices.has(r.backend))devices.set(r.backend,r.device);
    assert.equal(r.device,devices.get(r.backend));
    assert(finite(r.ready)&&r.ready>=0);
    const probes=r.records.map(f=>{checkBytes(f.rgb,3);return f.rgb});
    if(colors.has(arm)) assert.deepEqual(probes,colors.get(arm),'Same-arm reversal changed witness bytes: '+r.variant);
    colors.set(arm,probes);
    assert.equal(Array.isArray(r.batches),batch);
    const units=batch?r.batches:r.records;
    if(batch)assert.deepEqual(units.map(b=>[b.base,b.count]),layout);
    for(const v of units) {
      assert(finite(v.wall)&&v.wall>0&&finite(v.submit)&&v.submit>=0&&v.submit<=v.wall);
      if(!batch&&!web)assert(finite(v.gpu)&&v.gpu>0);
    }
    const base={arm,setup:r.ready,firstSeedLightReset:units.slice(0,4).map(v=>v.wall)};
    if(batch) {
      const hot=units.slice(5);
      return {...base,rate:108000/sum(hot.map(v=>v.wall)),segments:hot.map(v=>36000/v.wall)};
    }
    return {...base,...cost(units.slice(16)),segments:[16,52,88].map(i=>cost(units.slice(i,i+36)).rate)};
  });
  const ratios=[runs.slice(0,3),runs.slice(3).reverse()].map(([web,auto,alternative])=>({
    autoVsWeb:auto.rate/web.rate,candidateVsWeb:alternative.rate/web.rate,candidateVsAuto:alternative.rate/auto.rate,
    budgets:budgets(web,alternative)
  }));
  const witnesses=Object.fromEntries([['auto','web'],[candidate,'web'],[candidate,'auto']].map(([a,b])=>
    [a+'-'+b,probeDiff(colors.get(a),colors.get(b))]));
  return {unit:batch?'36-frame GPU-witness batches':'one synchronous pixel drain per frame',runs,ratios,witnesses};
}
// All three shots have the same 36-draw weight. Report signed excess
// time, not an average of per-shot FPS or speedups. A shot that is ahead
// of budget offsets one behind it. A batch gives a per-draw throughput
// cost, not a single-frame latency or a presented-frame measurement.
function budgets(web, alternative) {
  return [2,10].map(multiple=>{
    const shotCosts = layout.slice(5).map(([start,count],i)=>{
      const webMs=1000/web.segments[i], candidateMs=1000/alternative.segments[i];
      const targetMs=webMs/multiple;
      return {start,count,webMs,candidateMs,targetMs,speedup:webMs/candidateMs,
        excessMs:candidateMs-targetMs};
    });
    const excessMs=sum(shotCosts.map(s=>s.count*s.excessMs))/108;
    const candidateMs=1000/alternative.rate, targetMs=1000/web.rate/multiple;
    assert(Math.abs(excessMs-(candidateMs-targetMs))<1e-8,'Inconsistent shot weights');
    return {multiple,candidateMs,targetMs,excessMs,shotCosts};
  });
}
const images=compare();
const serial=timing(false);
const batch=timing(true);
console.log(JSON.stringify({plan,candidate,devices:Object.fromEntries(devices),images,serial,batch},null,2));
// Return the actual diff even on a changed image. Deliberately do not assign
// visual acceptance or interpret rate alone as a passing speed gate.
if(!images.exact) process.exitCode=2;
