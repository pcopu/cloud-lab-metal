// Private same-device WebGL reference. The page uses the *same* observation
// driver as the full browser run. Only module linkage and resource resolution
// change: every image equation, shader and control function comes from the pin.
import { existsSync, readdirSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { ast } from './swift.mjs';
import { checkout, pinned, digest } from './pin.mjs';
import { observeRenderer } from './gl-driver.mjs';

const folder = process.argv[2] || '.parity/offline-reference';
if (existsSync(folder) && readdirSync(folder).length) throw Error('Use an empty output folder');
const inputs = pinned();
const code = ['library','forms','samples','index'].map(key => {
  const src = inputs['engine/'+key+'.mjs'];
  return ast(src).filter(n=>n.type !== 'ImportDeclaration').map(n=>src.slice(n.start,n.end)).join('\n');
}).join('\n').replace('import.meta.url',JSON.stringify('offline://source/engine/index.mjs'));
const glsl = Object.fromEntries(['volume','trace','bake'].map(name=>[name+'.glsl',inputs['engine/'+name+'.glsl']]));

async function browser(install, library, text) {
  const bridge = window.webkit.messageHandlers.cloudReference;
  const send = (name,base64) => bridge.postMessage({name,base64});
  const json = (name,value) => send(name,btoa(unescape(encodeURIComponent(JSON.stringify(value)+'\n'))));
  try {
    const spec = JSON.parse(text);
    window.savePixels = (id,part,data)=>send(id+'.'+part,data);
    const env = await install(library);
    json('environment.json',env);
    for(const frame of spec.frames) json(frame.id+'.json',await window.capture(frame));
    await window.finish();
    json('complete.json',{group:spec.group,frames:spec.frames.length});
    bridge.postMessage('done');
  } catch (e) {
    bridge.postMessage('Failure: '+(e.message??e)+'\n'+(e.stack??''));
  }
}

const page = [
  '<!doctype html><meta charset="utf-8">',
  '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\'">',
  '<canvas></canvas><script>',
  '"use strict";',
  'window.onerror = message => window.webkit.messageHandlers.cloudReference.postMessage("Script: "+message);',
  '</script><script>',
  '"use strict";',
  'const library = (()=> {',
  '  const table = '+JSON.stringify(glsl)+';',
  '  const cells = Uint8Array.from(atob("__CLOUD_CELLS__"), c=>c.charCodeAt(0));',
  '  const fetch = async url=>{',
  '    if (url.protocol!=="offline:" || url.hostname!=="source") throw Error("Non-local resource");',
  '    const key=url.pathname.slice(8);',
  '    if (key==="cells.dat") return new Response(cells);',
  '    if (!Object.hasOwn(table,key)) throw Error("Unknown resource "+key);',
  '    return new Response(table[key]);',
  '  };',
  code,
  '  return {createCloudRenderer};',
  '})();',
  '('+browser.toString()+')('+observeRenderer.toString()+',library,atob("__CLOUD_FRAMES__"));',
  '</script>'
].join('\n');
if ((page.match(/<\/script>/g)??[]).length!==2) throw Error('Unexpected script boundary');
mkdirSync(folder,{recursive:true});
const host = readFileSync(checkout+'metal/tools/ReferenceHost.swift','utf8');
const files = { 'ReferenceHost.swift': host, 'reference.html': page };
for (const [file,data] of Object.entries(files)) writeFileSync(join(folder,file),data);
writeFileSync(join(folder,'SHA256SUMS'),Object.entries(files).map(([f,t])=>digest(t)+'  '+f+'\n').join(''));
console.log('Prepared local WebGL harness. Use the exact cells.dat and request from native validation.');
