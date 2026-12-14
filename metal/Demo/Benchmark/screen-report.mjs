// Serial triage only. A study result needs its own production-path, batch
// and live verification before it can supersede the guarded engine.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const first = {
  base:'0087b265de2e212920f333d288237f9fb70956d6a7796d344d4926264291980e',
  rim:'26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83',
  beam:'adab274517f9745421419f9dda7673391224ff3ff96e83340170d52dbec85de0',
  sky:'49d348d3d7087f4e6356fd2f20243e7f541aee497e06291851b38fda908d5e79',
  joint:'dc1b2430d564b922a0d969dc8b689741c33f8cf003787dfac321090fca68c2f6'
};
const second = {
  base:first.base,
  slim:'073850b4050a2298ae731ee7bb87ea3cd5deff67e6218e23de111b03cadf63b2',
  tight:'47e731cdfa76a9fea84d53cbe2ffbbab7625adae17b8c5b756ac3b5d2b09ae59',
  wide:'c40c648380dcd1795ae81b09aa6fd8285f2e79c38c520ce0f88ce0b7f532aed4',
  sky:first.sky,
  split:'0fb70dede53f56144f62bc66639fd306b226ced9e27c8e16a7fcab0943829601'
};
const combined = {
  base:'26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83',
  slim:'4fb1b8b20858b053f48aaa38d2b4e1f8fa9978b6fa046a4f8ded0a56baae6da0',
  wide:'220a0029ed9ef12d6351673f4d17d72c6cb736a5cbfcdf4f60926bdb01e6c47d',
  split:'d08ed8123a4d88df47aa40cbc117584839fafc2fab13ad94bafe92f527ed86eb',
  held:'f0f6311c7ca5f2143a259de21805b4149267996589a50d1886b89afeb33fe2d3',
  range:'e0edf4f7745e51b9049ad2506f3202158fe3d4a44ce26612cc02559b5a5875c4',
  steps:'f6fb4db7d032ec7bb236b153d55e58f59f085c233851f7ecce004f4333881122'
};
const grids = {
  base:first.rim,
  strip:'ec0059cfd1b275b8254a51513d835c632f0f349cf9a341699ca7175b5e107902',
  small:'ceb2e774fbe8f89d8e94ee00959552e10e48405ef2039d44aa5ad853e3e47f96',
  square:'a45ca6489e931f67bb257e211125b15d885f3b51d68437f4f85693a11b7cffa2',
  tall:'ef7b00deff551ec7f52fe59e2f0cb1323d9297c5ffadbb6abadc757b706f1d12',
  block:'b1894d3ce9d20a1c74d54c67c3342b1d1a13491ce1e31074bc2827b9ba23ff3b',
  morton:'5750430b9fe4765503afa95c1b25fc5822aafed0d9c98f3c2fbb9136a469e238'
};
const bounds = {
  base:first.rim,
  clip:'3d515f773cf58f7582b4e037cc77cf90edeb1f02edeea0480270be9b2fc7229c',
  threshold:'7b339df2b52272a88187a9b74a00ba38093a243230b4f89f0c56f5cbdf536f2b',
  footprint:'a0aa73a9d2a77b806dee30d4b44c4b4e9255ac76b8ea826caee24ca7d82b41ad',
  both:'1df2485866c5698fd8985d5641a599e8b3a67abd8e19c2aeab19a074f1c25316',
  joined:'6f4fda239bef9b7e448df6bd75d0e64ff1769413217a512446b151fda1df1cc9'
};
const flow = {
  base:first.rim,
  first:'ed1e2a26473e15a4e5361b1facd36a3a595fa07374dc924cf2ad2581d2913e7f',
  pair:'429729a144763dd9b55dc00834552b399c70879cfce336f12ef6fd513f7cad62',
  eager:'14adecf2910564488f9ed058d3c39312d3ef2a919715ff4db25ea5eca78af610',
  pipe:'14d8c537c1533dda5b3ae740fb01a30f16182267a37207b695d991cccfdb1fc9',
  ahead:'fce435921ef89d56d5a6eb9cd673a996fc1a8ebec30a09352a79f19345e661fc',
  beams:'6fb810117e3dfe7122e1b2deb475256f72852dd90baddb9296cc28cd66bcb27a'
};
const atlas = {
  base:'e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653',
  cached:'5baf94deafd41274b1724277c52f5e7cf8cc20dfc25b173a85f6bca3121d6a2a',
  direct:'fda04f538722f07f678ba79265473d025c7df1cf63b1623ed9c62e1f31401375',
  uniform:'5357b13cb85abd1c56fd5ff5514b2a19c748d599335b8274bcfe65b55b8ae2b3',
  compact:'de8e4ca60e98b528252c9ff1cd910c2a1d34e0e3b167d8468b8229d81baf06de',
  schedule:'ea8f46bd2c17cd481914c0f736d538c7e3737ef791e9cdd74c781b78467732d0',
  proof:'bd6fe63a5e5f313886630adf20d3f40ab9340b17d77a39e3915e54aad7d167e5',
  selective:'570a359dcab6c775cc51a18e6a6aee1d89b9061f8d554443ff730406da71cf38'
};
const phase = {
  base:atlas.base,
  prefix:'c05617c1bee33acba7c250e0c0472652397dfbc4d73662384333f53e10408f0b',
  range:'b1c60dc77a3ff14a1f8a69412435113be729928c12a81f1aa2d2d254f60943ef',
  stride:'3509a30eaefa66b2cb132258f53cd9963cb0c8bf3e65a36b69a8f1a34d9950ef',
  hot:'e4cd0815933b5a84e6141e98a20398918ddd9cbe00555282922b96a52b85a750',
  shape:'3826ad9c63f17b9c0b56cc7aea4c59132d0ed349956612f874c4fd91f4438c20',
  clock:'9631f195007f8785edcd13afeb3f091290284af3924edf86e9f98e35cd7fca8e',
  fused:'45cc000403b232db7ab66509a6278978590232a77045884534cfd5b4133a89d1'
};
const signal = {
  base:atlas.base,
  bits:'bdfb260b8f02e7756d1ecba6d8848475e14306eb581890602d65e3c5a68019db',
  merge:'c264fe47a9e4dbd7fbb172961d353faab757c180305306700eadc30d1911e2e9',
  trim:'0a1a0337f9a195256fa4d9dc2d0486d2d75c8da2967b6e053ea700fd327151c3',
  single:'607e6bb54ebcff511f78dea8d5881696baa1183d9adc3075c23298b4c5fd833e',
  singletrim:'0a1a0337f9a195256fa4d9dc2d0486d2d75c8da2967b6e053ea700fd327151c3'
};
import { boost } from './boost-stamps.mjs';
const uniforms = {
  base:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  bounds:'06af2395827eb0068041efd8ec7a8ab5d9e4e0da0d6c6b94e20ad84fec7fd2b6',
  surface:'23ddec40e721b75fdbe511f47c7bfa9b920f9dc8709761bc812d6f9ede636d7d',
  flow:'7c02702a727d602614ea0556b5c8a8ad9b749c15994945560c6521d4ed22ecee',
  energy:'0d946fb67438ca796097c8ff9b2ec3164ca6b4d96f58178dfd8c548126c251a6',
  scene:'5a8b98d0cfbcfcd1924e1747203146abb176057525b8b2b9cb1684aa5c90ba4b',
  shape:'4c828ffbbc27103a6cf24f4a324b4b5bd43ae8a92faf967b659a33f63a51a814'
};
const filters = {
  base:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  static:'a0d835953d436319e33ef4195e6ca4bd9b5cdc0968cc92141273170ece48bc6d',
  level:'b08ca119f162814b408de2517034d1a89feae2189f344ec07dbe961b02d0418f',
  nearest:'dcbea56e0337c9fd8e4337ef46eadf82c733b52a2374554bccdfa960c9f68f7a',
  compact:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  both:'b08ca119f162814b408de2517034d1a89feae2189f344ec07dbe961b02d0418f'
};
const shafts = {
  base:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  bounds:'06af2395827eb0068041efd8ec7a8ab5d9e4e0da0d6c6b94e20ad84fec7fd2b6',
  paired:'9b046143371ba2a7f5346560ab689bc8103dc671967380128935433dc4c28b73'
};
const voxels = {
  base:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  inner:'0635e928153b47391db63a1ae896fd436dee5ffa5b2cdab7c85e9f73fe25936f',
  native:'49e906f822a9435b75e6f148363028235784eefc2081b6f3a3e89958c75c29e7',
  joined:'8befcb10e38b05a51d0e5bd429e1f572d10e3da48f118bc7be349c1a63a25285',
  single:'c005a1b9a866ff727b78331565ac8710752d5501abd6b3173e3c6bfe6be608d0',
  detail:'03f94cb355f00beb074cb3cae1bcc75117d443689c1810e305a9a4cde74f960b'
};
const tiers = {
  base:'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c',
  light:'6ed8ab198193a4e97720c5b4ca3cd60ebcbd71d72d586eb09856c13d87cb9658',
  density:'df1204a3ecfe900654d6a166808ca07036f14a7a7140a93ae0a89596cf0f0513',
  both:'1da47c35bedc1e1e577494c4bf5ff562bb0c8ab64e4cf3ec9cc10960d87b9626'
};
const root=process.argv[2];
assert(process.argv.length===3 || process.argv.length===4&&['--tiles','--fusion','--grid','--bounds','--flow','--atlas','--phase','--signal','--boost','--tiers','--voxels','--shafts','--filters','--uniforms'].includes(process.argv[3]));
const stamps=({'--uniforms':uniforms,'--filters':filters,'--shafts':shafts,'--voxels':voxels,'--tiers':tiers,'--boost':boost,'--signal':signal,'--phase':phase,'--atlas':atlas,'--flow':flow,'--bounds':bounds,'--grid':grids,'--fusion':combined,'--tiles':second})[process.argv[3]]??first;
const plan='d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b';
function read(name,expected) {
  const data=JSON.parse(readFileSync(join(root,name+'.json')));
  assert.equal(data.plan,plan);
  assert.deepEqual(data.pipelines,expected);
  if (stamps === signal || stamps === boost) {
    const mode = name.split('-').at(-1);
    const active = mode !== 'base' && mode !== 'web' && !(stamps === boost && ['prefix','fused'].includes(mode));
    const single = mode === 'single' || mode === 'singletrim';
    assert.equal(data.masks,active ? (expected.length === 2 ? 11 : 124) : 0);
    assert.equal(data.endpoints,active ? (single ?
      '927b26a80eedcfaf3e89af0cfc294ff18d7a0b3140a2c46dc18071a2cbd3db7d' :
      '1065c22709b7b617e035baeb943976086e8e05e89f187a2f92e574adfb77f403') : '');
  }
  if (stamps === filters) {
    const mode=name.split('-').at(-1);
    const levels=expected.map(()=> 'default');
    if (mode==='compact'||mode==='both') levels[levels.length-1]='size';
    assert.deepEqual(data.levels,levels);
  }
  if (stamps === shafts || stamps===uniforms) {
    const [w,h]=[Math.ceil(1283/16),Math.ceil(779/16)];
    const selected=expected.at(-1);
    const active=selected!==undefined&&selected!==shafts.base;
    const draws=active?(expected.length===2?11:124):0;
    assert.equal(data.shafts,draws);
    assert.equal(data.rebuilds,active?4:0);
    assert.equal(data.tiles,draws*w*h);
    assert.equal(data.groups,draws*(selected===shafts.paired?Math.ceil(w/2):w)*h);
  }
  if (stamps === voxels) {
    assert.deepEqual(data.tableBytes,expected.map(x=>4*(6+(
      [voxels.native,voxels.joined,voxels.detail].includes(x)?161*113*161:81*57*81
    ))));
    // All 257 individual endpoints, not the earlier 129-entry near-only table.
    assert.deepEqual(data.endpoints,expected.map(x=>[voxels.single,voxels.detail].includes(x)
      ? '4f33a4c038293f469a5525579f032d89f16f58e7aa89efb41353754eda1ce3d4'
      : '1065c22709b7b617e035baeb943976086e8e05e89f187a2f92e574adfb77f403'));
  }
  if (stamps === tiers) {
    const selected = expected.at(-1);
    const field = selected === tiers.density || selected === tiers.both;
    const light = selected === tiers.light || selected === tiers.both;
    const draws = expected.length === 2 ? 11 : 124;
    // First pose, new seed, light-only edit and a reset to the initial state.
    assert.deepEqual(data.copies,[field ? 3 : 0,light ? 4 : 0]);
    assert.deepEqual(data.binds,[field ? draws : 0,light ? draws : 0]);
  }
  if (stamps === atlas) {
    const active = [atlas.cached,atlas.direct,atlas.uniform,atlas.compact].includes(expected.at(-1));
    const comparison = expected.length === 2;
    // The 0.5 s bucket uses the Float32 seconds uniform after wind,
    // not the unscaled clock. The light-only edit reuses the same field.
    assert.equal(data.uses,active ? (comparison ? 11 : 124) : 0);
    assert.equal(data.builds,active ? (comparison ? 8 : 10) : 0);
  }
  return data;
}
const byte=x=>Number.isInteger(x)&&x>=0&&x<256;
const sum=xs=>xs.reduce((a,b)=>a+b,0);
function checkPixels(arm) {
  const r=read('pixels-'+arm,[stamps.base,stamps[arm]]);
  assert.equal(r.selected,22);
  assert.equal(r.pixels,1283*779);
  assert.equal(r.forms.length,80);
  assert.deepEqual(r.frames.map(x=>x.frame),[0,1,2,3,16,34,52,70,88,106,123]);
  const frames=[],max=[0,0,0,0],abs=[0,0,0,0];
  let changed=0;
  for(const f of r.frames) {
    assert(Number.isInteger(f.changed)&&f.changed>=0&&f.changed<=r.pixels);
    assert(f.max.length===4&&f.sum.length===4&&f.max.every(byte));
    assert(sum(f.sum)>=f.changed);
    f.max.forEach((v,i)=>{
      const t=f.sum[i];
      assert(Number.isInteger(t)&&t>=v&&t<=v*f.changed);
      max[i]=Math.max(max[i],v);
      abs[i]+=t;
    });
    changed+=f.changed;
    if(f.changed)frames.push(f.frame);
  }
  return {changed,compared:r.pixels*r.frames.length,frames,max,abs};
}

const order=['web',...Object.keys(stamps)];
const images=Object.fromEntries(order.slice(2).map(k=>[k,checkPixels(k)]));
const rgb={},devices={};
const runs=[...order,...order.slice().reverse()].map((arm,i)=>{
  const web=arm==='web';
  const r=read((i+1)+'-'+arm,web?[]:[stamps[arm]]);
  assert.equal(r.variant,arm);
  assert.equal(r.selected,web?0:124);
  assert.equal(r.backend,web?'WebGL2/WebKit':'Metal');
  assert.equal(typeof r.device,'string');
  assert(r.device.length);
  devices[r.backend]??=r.device;
  assert.equal(devices[r.backend],r.device);
  assert.deepEqual([r.width,r.height,r.warmup,r.measured,r.records.length],[1283,779,12,108,124]);
  assert(!r.batches);
  for(const v of r.records) {
    assert(v.rgb.length===3&&v.rgb.every(byte));
    assert(Number.isFinite(v.wall)&&v.wall>0&&Number.isFinite(v.submit)&&v.submit>=0&&v.submit<=v.wall);
    if(!web) assert(Number.isFinite(v.gpu)&&v.gpu>0);
  }
  const colors=r.records.map(v=>v.rgb);
  rgb[arm]??=colors;
  assert.deepEqual(colors,rgb[arm],'same-arm witness change '+arm);
  const hot=r.records.slice(16);
  const times=hot.map(v=>v.wall);
  const segments=[0,36,72].map(j=>36000/sum(times.slice(j,j+36)));
  const fps=108000/sum(times);
  times.sort((a,b)=>a-b);
  const q=f=>times[Math.ceil(times.length*f)-1];
  return {arm,fps,p50:q(.5),p95:q(.95),p99:q(.99),segments,
          gpu:web?null:sum(hot.map(v=>v.gpu))/hot.length,cold:r.records.slice(0,4).map(v=>v.wall)};
});
const witnesses={};
for(const arm of order.filter(x=>x!=='base')) {
  const differences=rgb[arm].map((v,j)=>Math.max(...v.map((c,k)=>Math.abs(c-rgb.base[j][k]))));
  witnesses[arm]={changed:differences.filter(x=>x!==0).length,max:Math.max(...differences)};
}
for(const list of [runs.slice(0,order.length),runs.slice(order.length).reverse()]) {
  for(const run of list) { run.vsWeb=run.fps/list[0].fps; run.vsBase=run.fps/list[1].fps; }
}
console.log(JSON.stringify({devices,plan,images,witnesses,runs},null,2));
if(Object.values(images).some(r=>r.changed))process.exitCode=2;
