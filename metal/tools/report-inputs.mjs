// Read a complete, sealed replay or a complete set of independently sealed
// reset segments. Never mint a synthetic run ID, request hash or inventory.
import { strict as assert } from 'node:assert';
import { execFileSync } from 'node:child_process';
import { existsSync, lstatSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { checkout } from './pin.mjs';
import { cases } from './cases.mjs';
import { cleanPort, verifyCapture } from './provenance.mjs';
import { partitions } from './partitions.mjs';

// A newer reader can examine earlier sealed output only if the caller pins
// the entire ancestor SHA and no input, capture or renderer code has changed.
// A file in the capture cannot select the target revision.
export function verificationPort() {
  const current = cleanPort();
  const target = process.env.CLOUDLAB_VERIFY_COMMIT;
  if (target === undefined || target === current.commit) return current;
  assert.match(target,/^[0-9a-f]{40}$/,'Supply a full commit SHA');
  const git = (...args)=>execFileSync('git',args,{cwd:checkout,encoding:'utf8'});
  git('merge-base','--is-ancestor',target,current.commit);
  const changes = git('diff','--name-only','-z',target,current.commit).split('\0').filter(Boolean);
  const readerOnly = new Set(['metal/README.md','metal/PARITY.md','METAL-PORT-PLAN.md',
    'metal/tools/check-gpu.mjs','metal/tools/check-suite.mjs','metal/tools/request.mjs','metal/tools/unpack.mjs',
    'metal/tools/report-inputs.mjs','metal/tools/partitions.mjs',
    'metal/tools/check-bindings.mjs','metal/tools/Bindings.swift']);
  for (const path of changes) assert(readerOnly.has(path),'Target differs outside the report reader: '+path);
  const tree = git('rev-parse',target+'^{tree}').trim();
  assert.match(tree,/^[0-9a-f]{40}$/);
  return {...current,commit:target,tree};
}

function json(dir,name) { return JSON.parse(readFileSync(join(dir,name))); }

export async function openRun(dir,port) {
  assert(lstatSync(dir).isDirectory(),'Expected a replay directory');
  const split = !existsSync(join(dir,'request.json'));
  const files = new Map(), proofs = [], runs = new Set();
  const listing = readdirSync(dir).sort();
  const group = split ? /^(authored|wisp)\.1$/.exec(listing[0])?.[1] : json(dir,'request.json').group;
  assert(group,'Expected a full capture or a complete authored/wisp partition set');
  const plan = await cases(group);
  const parts = split ? partitions(plan) : [plan];
  if (split) assert.deepEqual(listing,parts.map(part=>part.group).sort(),'Missing, stale or duplicate segment');
  let environment;
  for (const part of parts) {
    const folder = split ? join(dir,part.group) : dir;
    assert(lstatSync(folder).isDirectory(),'Expected a real directory: '+folder);
    const proof = verifyCapture(folder,part,port);
    assert(!runs.has(proof.run),'Repeated capture UUID');
    runs.add(proof.run);
    const info = json(folder,'environment.json');
    assert.deepEqual(json(folder,'complete.json'),{group:part.group,frames:part.frames.length});
    if (proofs.length) {
      assert.deepEqual(info,environment,'Device changed between segments');
      for (const key of ['backend','executable','source','upstream','commit','tree'])
        assert.equal(proof[key],proofs[0][key],'Mixed capture '+key);
    }
    environment = info;
    proofs.push({...proof,group:part.group});
    for (const file of readdirSync(folder)) {
      if (['request.json','environment.json','complete.json','seal.json'].includes(file)) continue;
      assert(!files.has(file),'Repeated frame output: '+file);
      files.set(file,join(folder,file));
    }
  }
  const {backend,executable,source,upstream,commit,tree} = proofs[0];
  const proof = split ? {backend,executable,source,upstream,commit,tree,segments:proofs} : proofs[0];
  return {plan,proof,runs,environment,read(name) {
    assert(files.has(name),'Missing frame output: '+name);
    return readFileSync(files.get(name));
  }};
}
