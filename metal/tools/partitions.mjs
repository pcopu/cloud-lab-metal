// Split only at reset boundaries already present in the reference. In
// particular an accumulating history or a still is never reconstructed from
// individual draws. Each partition is a distinct request and gets its own seal.
import { strict as assert } from 'node:assert';
import { cases as full } from './cases.mjs';

export function partitions(spec) {
  assert(['authored','wisp'].includes(spec.group),'Only authored and wisp reset at these boundaries');
  const stills = spec.group === 'wisp';
  const width = stills ? 1 : 5;
  assert.equal(spec.frames.length,stills ? 10 : 20);
  const entries = [];
  for (let i=0; i<spec.frames.length; i+=width) {
    const frames = spec.frames.slice(i,i+width);
    const first = frames[0];
    if (stills) {
      assert.equal(first.samples,3);
      assert(first.region);
    } else {
      assert.equal(first.samples,0);
      assert.equal(first.accumulate,false);
      for (const [j,frame] of frames.entries()) {
        assert.equal(frame.width,first.width);
        assert.equal(frame.height,first.height);
        assert.equal(frame.seconds,first.seconds);
        assert.deepEqual(frame.state,first.state);
        assert.deepEqual(frame.camera,first.camera);
        assert.equal(frame.samples,j===4 ? 8 : 0);
        if (j>0 && j<4) assert.equal(frame.accumulate,true);
      }
    }
    entries.push({...spec,group:spec.group+'.'+(entries.length+1),frames});
  }
  assert.deepEqual(entries.flatMap(item=>item.frames),spec.frames);
  return entries;
}

export async function cases(group) {
  const part = /^(authored|wisp)\.([1-9][0-9]?)$/.exec(group);
  if (!part) return full(group);
  const entry = partitions(await full(part[1]))[Number(part[2])-1];
  assert(entry && entry.group === group,'Unknown partition '+group);
  return entry;
}
