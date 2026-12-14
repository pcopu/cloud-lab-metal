// A separate correctness pass. These full-resolution reads never participate
// in throughput numbers. Expected state comes from the independent host sweep.
import { strict as assert } from 'node:assert';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

import { boost } from './boost-stamps.mjs';

const input=JSON.parse(readFileSync(process.argv[2]));
const plan='d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b';
const moving = Object.hasOwn(input,'moving');
if (moving) {
  assert.equal(process.argv.length,3);
  assert.equal(input.moving,'247c4e2ace78df7c01c7c8c0222eb732903c3a4e84471263cb9a074b1dfd60fc');
}
const expected = moving ? '018388fffd89d91a68b62454be7fdee6b1c654afc577caee0c569342482fb3c0'
  : 'abfdb3d701b00c80b59343fed1b7d51e0012fbd1467cb0867e53282e1bee1eac';
assert.equal(input.plan,plan);
const audit=process.argv[3]==='--study';
const arm=process.argv[4];
if(audit) {
  assert(process.argv.length===5&&Object.hasOwn(boost,arm));
  assert.equal(input.arm,arm);
  assert.equal(input.selected,145);
  const masked=!['base','prefix','fused'].includes(arm);
  assert.equal(input.masks,masked?145:0);
  assert.equal(input.endpoints,masked?'1065c22709b7b617e035baeb943976086e8e05e89f187a2f92e574adfb77f403':'');
} else assert(process.argv.length===3 || process.argv.length===4&&['--bounded','--saturated','--occupied'].includes(process.argv[3]));
assert.deepEqual(input.pipelines,[
  'e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5',
  audit?boost[arm]:process.argv[3]==='--bounded'?'0087b265de2e212920f333d288237f9fb70956d6a7796d344d4926264291980e':
    process.argv[3]==='--saturated'?'26da6c72da5cac3675a6737d106d4102bf3b87a33e8f820208a901b651c64c83':
    process.argv[3]==='--occupied'?'e37be5662d47d32cc8bdbb97a97d913d6b8492798fb918cc09a59e3c32609653':'9da3507e1505ad297100cdf4f280deaa20a15c296c8b2f9db7f6e70825e2c89c'
]);
assert.equal(input.records.length,193);
const states=input.records.map(({active,caches,current,height,name,width})=>
  ({active,caches,current,height,name,width}));
assert.equal(createHash('sha256').update(JSON.stringify(states)).digest('hex'),expected,
             'Unexpected eligibility, cache state, order or dimensions');
const active=states.filter(x=>x.active).length;
const summary={device:input.device,moving,frames:states.length,active,fallback:states.length-active,
               pixelsPerBuffer:states.reduce((n,r)=>n+r.width*r.height,0)};
for (const key of ['final','history']) {
  const result={changed:0,max:[0,0,0,0],frames:[]};
  for (const row of input.records) {
    const hashes=row[key+'SHA'];
    assert.equal(hashes.length,2);
    for(const h of hashes)assert.match(h,/^[0-9a-f]{64}$/);
    const [pixels,...channels]=row[key];
    assert.equal(channels.length,4);
    assert(Number.isInteger(pixels)&&pixels>=0&&pixels<=row.width*row.height);
    assert.equal(hashes[0]===hashes[1],pixels===0);
    assert.equal(Math.max(...channels)===0,pixels===0);
    channels.forEach((value,i)=>{
      assert(Number.isInteger(value)&&value>=0&&value<=255);
      result.max[i]=Math.max(result.max[i],value);
    });
    result.changed+=pixels;
    if(pixels) result.frames.push(row.name);
  }
  summary[key]=result;
}
console.log(JSON.stringify(summary,null,2));
if(summary.history.changed||summary.final.changed)process.exitCode=2;
