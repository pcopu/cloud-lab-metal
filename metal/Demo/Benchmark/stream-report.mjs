// Reports only from matching serial control and enabled runs. Streamed hashes
// identify equality; they cannot estimate the size of a mismatch.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { createHash } from 'node:crypto';

const [dir,executable,mode] = process.argv.slice(2);
const fine = mode === '--fine';
const hash = value => { assert.equal(typeof value,'string'); assert.match(value,/^[0-9a-f]{64}$/); };
assert.equal(process.argv.length,fine ? 5 : 4,'Usage: stream-report.mjs directory SHA256-of-Timing [--fine]');
hash(executable);
const seal = rows => createHash('sha256').update(JSON.stringify(rows)).digest('hex');
const selected = [
  'e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5',
  '9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c'
];
function load(arm,index) {
  const report = JSON.parse(readFileSync(join(dir,arm+'.json'),'utf8'));
  assert.equal(report.arm,arm);
  assert.equal(report.executable,executable);
  assert.equal(report.manifest,fine
    ? '8e4652971abda8c01078f18b7abbb05d17e4f4ffc9d6ea14a52a9a5aea991191'
    : 'b484554e00ccf18f66900973786362b9f66c6965cd9a883dda40873977868d0f');
  assert.equal(report.plan,fine
    ? '3f806751888461a4676a09b0027e980b6525566ad786fd7c6e3151d6319c2b36'
    : 'd52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b');
  assert.equal(report.moving,'247c4e2ace78df7c01c7c8c0222eb732903c3a4e84471263cb9a074b1dfd60fc');
  assert.deepEqual(report.pipelines,[selected[index]]);
  assert.equal(report.stripBytes,344064);
  assert(typeof report.device==='string' && report.device.length>0);
  assert(Number.isSafeInteger(report.sampledMetalBytes) && report.sampledMetalBytes>=report.stripBytes);
  assert(Array.isArray(report.records));
  assert.equal(report.records.length,fine ? 170 : 193);
  for(const r of report.records) {
    for(const field of ['arguments','historySHA','finalSHA']) hash(r[field]);
    assert(r.written===0 || r.written===1);
    if(!index) {
      assert.equal(r.active,false);
      assert.equal(r.current,false);
    }
  }
  // Independent CPU sweep: SHA256 of the complete packed Float32 argument
  // array for each draw (including seed offsets) and the texture actually written.
  assert.equal(seal(report.records.map(r=>[r.arguments,r.written])),
                fine ? '4616bf753858c6ec26b5856164e6c56ee2189287cf8c29213ebccccbeab9ac78'
                     : 'f85b5b5d8327dababea643f96f82e00e663733e8db553e1df07baae23b1c42cb',
                arm+': uniform words or history slot changed');
  return report;
}
const control = load('control',0);
const current = load('current',1);
assert.equal(control.device,current.device);
const states = current.records.map(({active,caches,current,height,name,width})=>
  ({active,caches,current,height,name,width}));
assert.equal(seal(states),fine
             ? '7c1a29b4c3194b9d5a6c8a81c080d68966bcbcce905936bec723eb90106185c3'
             : '018388fffd89d91a68b62454be7fdee6b1c654afc577caee0c569342482fb3c0',
             'Unexpected eligibility, cache state, order or dimensions');
const active = states.filter(r=>r.active).length;
const scope = fine ? {study:'fine', newlyEligible:states.filter(r=>r.active && !r.name.endsWith('-motion-0')).length} : {};
const changes = {final:[],history:[]};
for(const [i,a] of control.records.entries()) {
  const b = current.records[i];
  for(const key of ['name','width','height','caches','written','arguments']) {
    assert.deepEqual(a[key],b[key],b.name+': '+key);
  }
  for(const part of Object.keys(changes)) if(a[part+'SHA']!==b[part+'SHA'])changes[part].push(b.name);
}
console.log(JSON.stringify({...scope,device:current.device,frames:states.length,active,fallback:states.length-active,
  pixelsPerBuffer:states.reduce((n,r)=>n+r.width*r.height,0),changes,
  stagedBytes:current.stripBytes,
  sampledMetalBytes:{control:control.sampledMetalBytes,current:current.sampledMetalBytes}},null,2));
if(changes.final.length || changes.history.length)process.exitCode=2;
