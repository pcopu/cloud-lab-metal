import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { revision } from './pin.mjs';

const [reference='.parity/webgl-smoke', candidate='.parity/swift-smoke'] = process.argv.slice(2);
const read = (folder,file) => JSON.parse(readFileSync(join(folder,file)));
const {revision:ref,frames} = read(reference,'request.json');
assert.equal(ref,revision);
const actual = read(candidate,'schedule.json');
assert.equal(actual.length,frames.length);
function canonical(data) {
  return JSON.parse(JSON.stringify(data,(_,v)=>typeof v==='number'?Math.fround(v):v));
}
let draws=0;
frames.forEach(({id},i)=>{
  assert.match(id,/^[a-zA-Z0-9][a-zA-Z0-9.-]*$/);
  const expected=read(reference,id+'.json');
  assert.deepEqual(canonical(actual[i]),canonical(expected),id+' cache, history or lens control mismatch');
  draws+=expected.draws.length;
});
console.log('PASS: '+frames.length+' frames, '+draws+' encoded draw plans match observed WebGL calls (not pixels)');
