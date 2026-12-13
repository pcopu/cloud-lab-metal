// GPU reference capture. Route only the hash-checked source into an isolated tab;
// no script text in the original renderer is edited or replaced.
import { createRequire } from 'node:module';
import { cleanPort, sealChromium } from './provenance.mjs';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pinned } from './pin.mjs';
import { observeRenderer } from './gl-driver.mjs';
import { cases } from './cases.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');
const group = process.argv[2] || 'smoke';
const out = process.argv[3] || '.parity/webgl-' + group;
const port = cleanPort(), inputs = pinned(), request = await cases(group);
if (existsSync(out)) throw Error('Capture output already exists: '+out);
const executable = process.env.CHROME || chromium.executablePath();
mkdirSync(out,{recursive:true});
const write = (file, object) => writeFileSync(join(out,file),JSON.stringify(object)+'\n');
write('request.json',request);

const browser = await chromium.launch({
  executablePath:executable,
  headless:true,
  args:process.env.SWIFTSHADER === '1' ? ['--enable-unsafe-swiftshader','--disable-gpu-watchdog'] : []
});
try {
  const page = await browser.newPage();
  await page.route('**/*', async route => {
    const url = new URL(route.request().url());
    const path = url.pathname.slice(1);
    if (url.origin !== 'http://127.0.0.1') return route.abort();
    if (!path) return route.fulfill({contentType:'text/html', body:'<!doctype html><canvas></canvas>'});
    if (!Object.hasOwn(inputs,path)) return route.abort();
    return route.fulfill({contentType:path.endsWith('.mjs')?'text/javascript':'application/octet-stream',
      body:inputs[path]});
  });
  await page.goto('http://127.0.0.1/');
  const allowed = new Set(request.frames.map(f => f.id));
  await page.exposeFunction('savePixels',(id,name,encoded)=>{
    if (!allowed.has(id) || !/^(final|history|probe|lobes|(field|light)-[0-9]+)$/.test(name)) throw Error('Bad output name');
    writeFileSync(join(out,id+'.'+name),Buffer.from(encoded,'base64'));
  });
  const description = await page.evaluate(observeRenderer);
  write('environment.json',description);
  console.log(description.renderer);
  for(const spec of request.frames) {
    const result = await page.evaluate(s=>window.capture(s),spec);
    write(spec.id+'.json',result);
    console.log('Captured',spec.id,result.counters);
  }
  await page.evaluate(()=>window.finish());
  write('complete.json',{group,frames:request.frames.length});
  await sealChromium(out,request,port,executable);
} finally { await browser.close(); }
