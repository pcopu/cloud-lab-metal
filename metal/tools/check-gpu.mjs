// Compare bottom-left RGBA8 on both hosts. No "close enough" switch: failures
// produce diagnostics and remain failures until a difference has been accounted for.
import { deflateSync } from 'node:zlib';
import { cleanPort, verifyCapture } from './provenance.mjs';
import { existsSync, readFileSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { revision, digest } from './pin.mjs';
import { cases } from './cases.mjs';

const [ref='.parity/webgl-smoke', observed='.parity/metal', out='.parity/differences', mode='pair'] = process.argv.slice(2);
const read = (dir,file) => readFileSync(join(dir,file));
const json = (dir,file) => JSON.parse(read(dir,file));
const plan = json(ref,'request.json');
assert.equal(plan.revision,revision);
const canonical = await cases(plan.group);
assert.deepEqual(plan,JSON.parse(JSON.stringify(canonical)));
const port = cleanPort();
const reference = verifyCapture(ref,canonical,port), candidate = verifyCapture(observed,canonical,port);
assert.notEqual(reference.run,candidate.run,'Cannot compare a capture to itself');
if(mode === '--repeat') {
  assert.equal(reference.backend,candidate.backend,'Different backends for repeat run');
  assert.equal(reference.executable,candidate.executable,'Executable changed between repeat runs');
  assert.deepEqual(json(ref,'environment.json'),json(observed,'environment.json'),'Repeat environment changed');
} else {
  assert.equal(mode,'pair','Expected --repeat or no fourth argument');
  assert.match(reference.backend,/^WebGL2\//);
  assert.equal(candidate.backend,'Metal');
}
assert.equal(digest(read(ref,'request.json')),digest(read(observed,'request.json')),'Different replay inputs');
for(const dir of [ref,observed])
  assert.deepEqual(json(dir,'complete.json'),{group:plan.group,frames:plan.frames.length});
if(existsSync(out)) throw Error("Select a fresh report directory");
mkdirSync(out,{recursive:true});
const report = {
  revision, group:plan.group, proofs:{reference,candidate}, reference:json(ref,'environment.json'),
  candidate:json(observed,'environment.json'), frames:[], failures:[], wisp:{reference:[],candidate:[]},
  summaries:{}, discrete:[]
};
const u32 = n => { const b = Buffer.alloc(4); b.writeUInt32BE(n>>>0); return b; };
function chunk(tag,bytes) {
  const data = Buffer.concat([Buffer.from(tag),bytes]);
  let crc = 0xffffffff;
  for(const byte of data) {
    crc ^= byte;
    for(let k=0;k<8;k++) crc=(crc>>>1) ^ (crc&1 ? 0xedb88320 : 0);
  }
  return Buffer.concat([u32(bytes.length),data,u32(~crc)]);
}
function image(name,w,h,diff) {
  // RGB residuals on the left, alpha as grayscale on the right, both at native intensity.
  const width = w*2;
  const rows = Buffer.alloc((width*3+1)*h);
  for (let y=0; y<h; y++) for (let x=0; x<w; x++) {
    const i=4*(y*w+x), p=(h-1-y)*(width*3+1)+1+3*x;
    rows[p]=diff[i]; rows[p+1]=diff[i+1]; rows[p+2]=diff[i+2];
    rows.fill(diff[i+3],p+3*w,p+3*w+3);
  }
  const png = Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),
    chunk('IHDR',Buffer.concat([u32(width),u32(h),Buffer.from([8,2,0,0,0])])),
    chunk('IDAT',deflateSync(rows)),chunk('IEND',Buffer.alloc(0))]);
  writeFileSync(join(out,name+'.png'),png);
}
function compare(file,w,h,channelCount=4) {
  const a=read(ref,file), b=read(observed,file);
  for(const data of [a,b]) assert.equal(data.length,w*h*4,file);
  const max=[0,0,0,0], sum=[0,0,0,0], diff=Buffer.alloc(a.length);
  const part=file.split('.').at(-1).split('-')[0];
  const summary = report.summaries[part] ??= {buffers:0,differingBuffers:0,pixels:0,changed:0,
    max:Array(channelCount).fill(0),sum:Array(channelCount).fill(0)};
  let pixels=0;
  for(let i=0;i<a.length;i+=4) {
    let changed=false;
    for(let c=0;c<4;c++) {
      const e=diff[i+c]=Math.abs(a[i+c]-b[i+c]);
      if(e) changed=true;
      max[c]=Math.max(max[c],e);
      sum[c]+=e;
    }
    if(changed) pixels++;
  }
  summary.buffers++;
  summary.pixels += w*h;
  summary.changed += pixels;
  for(let c=0; c<channelCount; c++) {
    summary.max[c] = Math.max(summary.max[c],max[c]);
    summary.sum[c] += sum[c];
  }
  if(pixels) {
    summary.differingBuffers++;
    image(file,w,h,diff);
    report.failures.push(file);
  }
  return {width:w,height:h,pixels, max:max.slice(0,channelCount),
    mean:sum.slice(0,channelCount).map(n=>n/(w*h)), reference:digest(a), candidate:digest(b)};
}
function luminance(dir,frame) {
  const image=read(dir,frame.id+'.final'), rect=frame.region;
  let sum=0;
  for(let y=rect.y;y<rect.y+rect.height;y++) for(let x=rect.x;x<rect.x+rect.width;x++) {
    const i=(y*frame.width+x)*4;
    sum+=0.299*image[i]+0.587*image[i+1]+0.114*image[i+2];
  }
  return Math.round(sum/(rect.width*rect.height));
}
function sameUniforms(a,b) {
  if(typeof a==='number' && typeof b==='number') return Math.fround(a)===Math.fround(b);
  if(a && b && typeof a==='object' && typeof b==='object')
    return Object.keys(a).length === Object.keys(b).length && Object.keys(a).every(k=>sameUniforms(a[k],b[k]));
  return a===b;
}
for(const frame of plan.frames) {
  const {id,width,height,slices,region}=frame;
  const metadata=json(ref,id+'.json'), replay=json(observed,id+'.json');
  const outputs={};
  const errors=report.failures.length;
  if(metadata.id!==id || replay.id!==id || !sameUniforms(metadata.counters,replay.counters))
    report.failures.push(id+'.caches');
  if(!sameUniforms(metadata.draws,replay.draws)) report.failures.push(id+'.draws');
  const lobes=id+'.lobes';
  if(!read(ref,lobes).equals(read(observed,lobes))) report.failures.push(lobes);
  report.discrete.push(...report.failures.slice(errors));
  if (slices) for (const [name,w,h,depth,channels] of [['field',160,112,160,2],['light',96,72,96,4]]) {
    for(const layer of [0,Math.floor(depth/2),depth-1]) {
      const key=name+'-'+layer;
      outputs[key]=compare(id+'.'+key,w,h,channels);
    }
  }
  outputs.probe=compare(id+'.probe',256,1);
  outputs.history=compare(id+'.history',width,height);
  outputs.final=compare(id+'.final',width,height);
  if(region) {
    report.wisp.reference.push(luminance(ref,frame));
    report.wisp.candidate.push(luminance(observed,frame));
  }
  report.frames.push({id,outputs,firstDifference:report.failures[errors] ?? null});
}
if(report.wisp.reference.length) {
  for(const [label,values] of Object.entries(report.wisp)) {
    assert.equal(values.length,10);
    const jump = Math.max(...values.slice(1).map((value,i)=>Math.abs(value-values[i])));
    console.log('Wisp:',label,values.join(' '),'peak jump',jump);
    if(Math.min(...values)<115 || Math.max(...values)>190 || jump>12) report.failures.push(label+'.wisp');
  }
}
for(const item of Object.values(report.summaries)) {
  item.mean = item.sum.map(x=>x/item.pixels);
  delete item.sum;
}
const summary = report.summaries.final;
console.log('Discrete mismatches: '+report.discrete.length+'; final pixels changed: '+
  summary.changed+'/'+summary.pixels+'; RGBA max '+summary.max.join(',')+
  '; mean '+summary.mean.map(n=>n.toFixed(5)).join(','));
writeFileSync(join(out,'report.json'),JSON.stringify(report,null,2)+'\n');
console.log(plan.group + ': ' + plan.frames.length + ' frames; ' + report.failures.length + ' differences');
if(report.failures.length) {
  console.error('First difference:',report.failures[0]);
  process.exitCode=1;
}
