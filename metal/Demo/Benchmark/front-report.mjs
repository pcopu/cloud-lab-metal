// A checksum for *each* complete image and its continuation history. A
// schedule seal binds every pose, dimension, cache count and dispatch bit.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { digest } from '../../tools/pin.mjs';

const dir = process.argv[2] ?? '.parity/front-verify';
const flags = process.argv.slice(3);
const bent = flags.includes('--bend');
const twins = flags.includes('--twins');
const binaries = flags.filter(flag=>/^--binary=[a-f0-9]{64}$/.test(flag));
assert(flags.every(flag => ['--twins','--decks','--timing','--web','--routes','--bend'].includes(flag) ||
                           binaries.includes(flag)));
assert.equal(binaries.length,Number(bent || twins),'--bend or --twins requires --binary=<independent SHA256>');
assert.equal(new Set(flags).size,flags.length);
assert(!twins || !flags.includes('--decks'),'Use --twins for both layer variants');
const mirrored = twins || flags.includes('--decks');
const browser = flags.includes('--web');
assert(!browser || flags.length===1,'--web compares only the audited production arm, not experiments');
assert(!bent || !flags.includes('--routes'),'Use --bend for all three arms');
const routes = bent || flags.includes('--routes');
assert(!routes || !mirrored,'Separate timelines must be run independently');
const prior = mirrored || routes ? 'front' : 'base';
const candidate = bent ? 'bend' : twins ? 'twins' : mirrored ? 'decks' : routes ? 'routes' : 'front';
const schedules = routes ? {
  front:'618652bf260840be7cfda4dac2c1d6c8b51fb3a7d532ae0cec618592c64aba2c',
  routes:'26b6e6ef415eee45445a01ce1131b4840702bda7e49f2f79a9750126ad7249b1'
} : {
  decks:'4d33ce0d6ac594b4441757ab8d0f4d0a3636851cfa7a6ed4b7ad394cdc49ff2f',
  base:'1d9a95389313548a38312773c643bc4c993d0725ddbbe22d54708b473a2f1b41',
  front:'f943e0e15e9d2bccd4557dd451f61a78cb905413e135ad0313e9a1b9ac7849f5'
};
const program = {
  decks:'871c627025284fbcc6444f79211ff4c68603e3c2eb971d8c530a5197bbd15ecb',
  base:'3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361',
  front:'247c4e2ace78df7c01c7c8c0222eb732903c3a4e84471263cb9a074b1dfd60fc'
};
// A routes arm changes only admission; both bind the same shader.
program.routes=program.front;
if (twins) {
  program.twins='895523f7a958d40ff40fcfb0f65fd6b507f51e6c89810e7e6d8794af46d75a6c';
  schedules.twins=schedules.decks;
}
if(bent){
  schedules.bend=schedules.routes;
  program.bend='d9efb8721392c9e811a890e6a1a6dada6f7445e4d6842670cc3686e4430c8c4a';
}
let device,webRenderer,routePlan;
function read(name,mode,count) {
  const o = JSON.parse(readFileSync(join(dir,name+'.json')));
  if(mode==='web'){
    webRenderer ??= o.device;
    assert(typeof webRenderer==='string' && webRenderer.length>0);
    assert.equal(o.device,webRenderer);
    assert.equal(o.backend,'WebGL2/WebKit');
    assert.equal(o.variant,'web');
    assert.equal(o.width,1283); assert.equal(o.height,779);
    assert.equal(o.warmup,4); assert.equal(o.measured,192);
  } else {
    device ??= o.device;
    assert.equal(typeof device,'string');
    assert.equal(o.device,device);
    assert.equal(o.mode,mode);
    assert.equal(o.program,program[mode]);
  }
  if(routes){
    // Apple and Linux libm may differ in low Double bits. The running
    // machine must produce one exact plan and the portable packed inputs.
    hash(o.plan);
    routePlan ??= o.plan;
    assert.equal(o.plan,routePlan);
    assert.equal(o.contract,'84c1ea2c1b9c4692c06ce34d950f43c39a6b76ee0af5a4d460910853b8ea4214');
  } else {
    assert.equal(o.plan,'41f6b12b5733310febcf91ee4f53b8883bcab391356a2d8dae33594e90b9f57a');
    assert.equal(o.contract,'3d0dd634f1b8d21900688621f4dfa921e90230d0a4f99c319704ca02dd5d4f1f');
  }
  assert.equal(o.records.length,count);
  if(twins){
    assert.equal(o.manifest,'5539242aa3e791a8db3cc6d7fd854e3c3375c022aaeb2170401c92c7b8446659');
    assert.equal(o.executable,binaries[0].slice('--binary='.length));
    for(const [i,r] of o.records.entries()){
      // In the fixed timeline, families 5 and 7 each have 28 eligible
      // poses. Each has seven more in the 16-draw admission stress set.
      const family=i<224?Math.floor(i/28):Math.floor((i-224)/16);
      const expected=mode==='twins' && (family===5 || family===7) &&
        (i<224 || [0,5,6,7,8,13,15].includes((i-224)%16));
      assert.equal(r.twin,expected,'Unexpected twin dispatch: '+name+' '+i);
    }
  }
  if(bent){
    assert.equal(o.manifest,'d8219edb0774e1049aef10d518b274e94ebab079db27e4b834cf7d51de05793a');
    assert.equal(o.executable,binaries[0].slice('--binary='.length));
    assert(o.records.every(r=>typeof r.bend==='boolean'));
    const used=o.records.flatMap((r,i)=>r.bend?[i]:[]);
    if(mode==='bend'){
      assert.equal(digest(JSON.stringify(used)),count===224
        ? 'c7cc831b69d1cd4496efe214cb326985f73f9815e544173ba3208fdf927c0080'
        : '50a40aec26befbe54766f5d7930b553da1f1a4f583abd6659c11f2478fdb8384');
    } else assert.equal(used.length,0);
  }
  return o;
}
const changes = [];
const controls = {};
const hash = x=>assert.match(x,/^[0-9a-f]{64}$/);
const arms=bent ? ['front','routes','bend'] : mirrored ? ['base','front','decks'] : [prior,candidate];
if (twins) arms.push('twins');
for(const mode of arms){
  const {records} = read('audit-'+mode,mode,routes?376:352);
  const schedule = records.map(({cache,current,extra,id,pixels,primary,write})=>
    ({cache,current,extra,id,pixels,primary,write}));
  assert.equal(digest(JSON.stringify(schedule)),schedules[mode]);
  for(const [i,r] of records.entries()){
    for(const k of ['args','final','history'])hash(r[k]);
    if(mode===arms[0]) continue;
    const control = controls[arms[0]][i];
    assert.equal(control.args,r.args);
    for(const k of ['id','pixels','cache','write','primary'])assert.deepEqual(control[k],r[k]);
    for(const part of ['final','history']){
      if(control[part]!==r[part])changes.push({mode,id:r.id,part,extra:r.extra});
    }
  }
  controls[mode]=records;
}
const rows=controls[candidate];
const fresh=i=>rows[i].extra && !controls[prior][i].extra;
if (mirrored || routes) {
  // Existing acceleration must continue independently of any new selection.
  assert(rows.every((r,i)=>r.extra || !controls[prior][i].extra));
}
const outcome = {
  device,prior,candidate,frames:rows.length,primary:rows.filter(r=>r.primary).length,
  extended:rows.filter(r=>r.extra).length,fallback:rows.filter(r=>!r.primary&&!r.extra).length,
  pixelsPerBuffer:rows.reduce((sum,r)=>sum+r.pixels,0),
  added:rows.filter((r,i)=>fresh(i)).length,changed:changes,
  timeline:rows.slice(0,224).filter(r=>r.extra).length
};
if(mirrored) {
  assert.equal(outcome.added,70);
  assert.equal(rows.slice(0,224).filter((_,i)=>fresh(i)).length,56);
}
if(routes){
  if(bent){
    assert(rows.every((r,i)=>r.bend===fresh(i)));
    outcome.signed=rows.filter(r=>r.bend).length;
    outcome.timelineSigned=rows.slice(0,224).filter(r=>r.bend).length;
    assert.deepEqual([outcome.signed,outcome.timelineSigned],[133,115]);
  }
  outcome.plan=routePlan;
  outcome.warmAdded=rows.slice(0,224).filter((_,i)=>i%16>=4&&fresh(i)).length;
  assert.deepEqual([outcome.primary,outcome.extended,outcome.fallback,outcome.warmAdded],
    [14,212,150,99]);
}
if(changes.length){
  console.log(JSON.stringify(outcome,null,2));
  process.exitCode=2;
} else if(browser || flags.includes('--timing')) {
  const mean=series=>series.reduce((a,b)=>a+b,0)/series.length;
  function stats(records) {
    const t=records.map(r=>r.wall).sort((a,b)=>a-b);
    const p=q=>t[Math.ceil(t.length*q)-1];
    const gpu=records.every(r=>r.gpu!==null) ? mean(records.map(r=>r.gpu)) : null;
    return {count:t.length,fps:1000/mean(t),gpu,
      p50:p(.5),p95:p(.95),p99:p(.99),over33:t.filter(v=>v>1000/30).length};
  }
  // Require exact repeatability within each API. The browser and Metal
  // may round differently: report their RGB probes separately, not as
  // evidence for the complete image checks above.
  const witness={};
  const control=browser?'web':prior;
  const order=twins ? ['front','decks','twins','twins','decks','front']
    : bent ? [...arms,...arms.slice().reverse()] : [control,candidate,candidate,control];
  outcome.runs=order.map((mode,i)=>{
    const {ready,records} = read((i+1)+'-'+mode,mode,224);
    assert(Number.isFinite(ready)&&ready>0);
    for(const r of records){
      assert(Number.isFinite(r.wall) && r.wall>0);
      assert(Number.isFinite(r.submit) && (mode==='web' ? r.submit>=0 : r.submit>0) && r.submit<=r.wall);
      assert((mode==='web' && r.gpu===null) || (Number.isFinite(r.gpu) && r.gpu>0));
      assert(Array.isArray(r.rgb) && r.rgb.length===3);
      for(const b of r.rgb)assert(Number.isInteger(b)&&b>=0&&b<=255);
    }
    const samples=records.map(r=>r.rgb);
    const api=mode==='web'?'web':'metal';
    witness[api]??=samples;
    assert.deepEqual(samples,witness[api]);
    if(routes){
      const packs=Array.from({length:14},(_,k)=>records.slice(16*k+4,16*k+16));
      const active=records.filter((_,j)=>j%16>=4&&fresh(j));
      assert.equal(active.length,outcome.warmAdded);
      return {mode,ready,first:records.filter((_,j)=>j%16===0).map(r=>r.wall),
        all:stats(packs.flat()),active:stats(active),byGroup:packs.map(stats),
        presets:stats(packs.slice(0,6).flat()),homes:stats(packs.slice(6).flat())};
    }
    const groups=Array.from({length:8},(_,k)=>records.slice(28*k+4,28*k+28));
    const all=groups.flat(), active=records.filter((_,j)=>j%28>=4&&fresh(j));
    return {mode,ready,first:records.filter((_,j)=>j%28===0).map(r=>r.wall),all:stats(all),
      active:stats(active),byKind:groups.map(stats),
      homes:stats(groups.flatMap(g=>g.slice(0,12))),
      guides:stats(groups.flatMap(g=>g.slice(12)))};
  });
  if(browser){
    const deltas=witness.web.map((a,i)=>a.map((c,j)=>Math.abs(c-witness.metal[i][j])));
    const rgb=[0,1,2].map(i=>deltas.map(d=>d[i]));
    outcome.comparison={
      workload:'eight-family serial/192, not the Sun flight or display FPS',
      webRenderer, probeCount:deltas.length,
      differentProbes:deltas.filter(row=>row.some(Boolean)).length,
      maxChannelDelta:rgb.map(v=>Math.max(...v)),
      sumChannelDelta:rgb.map(v=>v.reduce((a,b)=>a+b,0)),
      orders:[[0,1],[3,2]].map(([web,metal])=>{
        const a=outcome.runs[web], b=outcome.runs[metal];
        return {web:web+1,metal:metal+1,
          throughputRatio:b.all.fps/a.all.fps,
          byKind:b.byKind.map((r,i)=>r.fps/a.byKind[i].fps)};
      })
    };
  }
  console.log(JSON.stringify(outcome,null,2));
} else {
  assert(process.argv.length >= 3);
  console.log(JSON.stringify(outcome,null,2));
}
