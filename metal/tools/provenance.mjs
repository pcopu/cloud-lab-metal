import { strict as assert } from 'node:assert';
import { execFileSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { createReadStream, lstatSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { revision, digest, checkout, pinned } from './pin.mjs';
import { shaders } from './shaders.mjs';
import { offlinePage } from './offline-page.mjs';

export function cleanPort(development = false) {
  const git = (...args)=>execFileSync('git',args,{cwd:checkout,encoding:'utf8'}).trim();
  const state = git('status','--porcelain','--untracked-files=normal');
  if (development && state) {
    console.warn('Uncommitted changes: generated a development stamp, not a parity proof.');
    return {commit:'0'.repeat(40),tree:'0'.repeat(40),upstream:revision};
  }
  assert.equal(state,'',
    'Replays must come from a clean Git checkout; use .parity/ for artifacts');
  return {commit:git('rev-parse','HEAD'), tree:git('rev-parse','HEAD^{tree}'), upstream:revision};
}

export function swiftStamp(port) {
  const inputs = pinned();
  const record = {...port,noise:digest(inputs['engine/cells.dat']),metal:digest(shaders(inputs).source)};
  return 'enum CaptureBuild {\n'+Object.entries(record).map(([key,value])=>{
    assert.match(value,/^[a-f0-9]{40}(?:[a-f0-9]{24})?$/);
    return '    static let '+key+' = '+JSON.stringify(value)+'\n';
  }).join('')+'}\n';
}

const read = (dir,file)=>readFileSync(join(dir,file));
function expectedFiles(spec) {
  const names=['request.json','environment.json','complete.json'];
  for(const {id,slices} of spec.frames) {
    const parts = ['history','final','probe','lobes','json'];
    if(slices) parts.push('field-0','field-80','field-159','light-0','light-48','light-95');
    for(const part of parts) names.push(id+'.'+part);
  }
  return names.sort();
}

export async function sealChromium(dir,spec,port,executable) {
  const data = createHash('sha256');
  for await (const bytes of createReadStream(executable)) data.update(bytes);
  const files = Object.fromEntries(expectedFiles(spec).map(f=>[f,digest(read(dir,f))]));
  const result = {...port,backend:'WebGL2/Chromium',run:randomUUID(),files,
    source:digest(pinned()['engine/index.mjs']),executable:data.digest('hex'),request:files['request.json']};
  writeFileSync(join(dir,'seal.json'),JSON.stringify(result)+'\n',{flag:'wx'});
}

export function verifyCapture(dir,spec,port) {
  const inputs = pinned();
  const names = expectedFiles(spec);
  assert.deepEqual(readdirSync(dir).sort(),[...names,'seal.json'].sort(),'Incomplete or stale artifacts in '+dir);
  assert(lstatSync(join(dir,'seal.json')).isFile(),'Expected seal as a plain file');
  const seal = JSON.parse(read(dir,'seal.json'));
  for(const [key,value] of Object.entries(port)) assert.equal(seal[key],value,dir+': wrong '+key);
  assert.match(seal.run,/^[0-9a-f-]{36}$/i);
  assert.match(seal.executable,/^[0-9a-f]{64}$/);
  const source = {
    'Metal':()=>shaders(inputs).source,
    'WebGL2/Chromium':()=>inputs['engine/index.mjs'],
    'WebGL2/WebKit':()=>offlinePage(inputs)
  };
  assert(Object.hasOwn(source,seal.backend),'Unknown capture backend');
  assert.equal(seal.source,digest(source[seal.backend]()),'Source digest differs in '+dir);
  assert.deepEqual(Object.keys(seal.files).sort(),names,'Wrong inventory in '+dir);
  for(const name of names) {
    assert(lstatSync(join(dir,name)).isFile(),'Not a plain file: '+name);
    assert.equal(digest(read(dir,name)),seal.files[name],dir+'/'+name+' changed after capture');
  }
  assert.equal(seal.request,seal.files['request.json']);
  assert.equal(seal.request,digest(JSON.stringify(spec)+'\n'),'Request is not canonical');
  const {files,...proof}=seal;
  return proof;
}
