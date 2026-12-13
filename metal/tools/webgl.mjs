// GPU reference capture. Route only the hash-checked source into an isolated tab;
// no script text in the original renderer is edited or replaced.
import { createRequire } from 'node:module';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pinned } from './pin.mjs';
import { cases } from './cases.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');
const group = process.argv[2] || 'smoke';
const out = process.argv[3] || '.parity/webgl-' + group;
const inputs = pinned(), request = await cases(group);
mkdirSync(out,{recursive:true});
const write = (file, object) => writeFileSync(join(out,file),JSON.stringify(object)+'\n');
write('request.json',request);

const browser = await chromium.launch({
  executablePath:process.env.CHROME || undefined,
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
  const description = await page.evaluate(async () => {
    const lib = await import('/engine/index.mjs');
    const canvas = document.querySelector('canvas');
    const gl = canvas.getContext('webgl2',{alpha:false, depth:false, antialias:false,
      preserveDrawingBuffer:true, powerPreference:'high-performance'});
    if (!gl) throw Error('WebGL 2 unavailable');
    const renderer = gl.getExtension('WEBGL_debug_renderer_info');
    const provenance = {
      vendor:gl.getParameter(renderer?.UNMASKED_VENDOR_WEBGL ?? gl.VENDOR),
      renderer:gl.getParameter(renderer?.UNMASKED_RENDERER_WEBGL ?? gl.RENDERER),
      language:gl.getParameter(gl.SHADING_LANGUAGE_VERSION), userAgent:navigator.userAgent
    };
    let active = 0, historyTarget;
    const bindings = [], locations = new Map(), draws = [], counters = {form:0,field:0,light:0};
    const uniforms = {};
    function observe(method, fn) {
      const run = gl[method].bind(gl);
      gl[method] = (...args) => {
        const result = run(...args);
        fn(result,...args);
        return result;
      };
    }
    observe('getUniformLocation',(loc,program,key)=>locations.set(loc,key));
    for(const method of ['uniform1i','uniform1f','uniform2fv','uniform3fv'])
      observe(method,(_,loc,value)=>{ uniforms[locations.get(loc)] = typeof value === 'number' ? value : [...value]; });
    observe('activeTexture',(_,index)=>{ active = index-gl.TEXTURE0; });
    observe('bindTexture',(_,target,texture)=>{ bindings[active] = texture; });
    observe('texSubImage3D',()=>{ counters.form++; });
    observe('generateMipmap',(_,target)=>{
      if (target === gl.TEXTURE_3D && active === 2) counters.field++;
      if (target === gl.TEXTURE_3D && active === 3) counters.light++;
      if (target === gl.TEXTURE_2D && active === 4) historyTarget = bindings[4];
    });
    observe('drawArrays',(_,primitive)=>{
      if (primitive === gl.TRIANGLES && gl.getParameter(gl.DRAW_FRAMEBUFFER_BINDING) === null) {
        const {blend,subpixel,sequence,quality,emitter,shaft,filtering} = uniforms;
        draws.push({blend,subpixel,sequence,quality,emitter,shaft,filtering});
      }
    });
    const engine = await lib.createCloudRenderer(canvas);
    if (engine.profile() !== null) throw Error('Expected empty pre-draw profile');
    const fb = gl.createFramebuffer();
    function read(w,h,texture,layer) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, texture ? fb : null);
      if (texture) {
        if (layer == null) gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,texture,0);
        else gl.framebufferTextureLayer(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,texture,0,layer);
        if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw Error('Capture framebuffer incomplete');
      }
      const raw = new Uint8Array(w*h*4);
      gl.readPixels(0,0,w,h,gl.RGBA,gl.UNSIGNED_BYTE,raw);
      gl.bindFramebuffer(gl.FRAMEBUFFER,null);
      if (gl.isContextLost() || gl.getError() !== gl.NO_ERROR) throw Error('WebGL readback failed');
      return raw;
    }
    async function save(id,name,raw) {
      let chars = '';
      for(let i=0;i<raw.length;i+=16384) chars += String.fromCharCode(...raw.subarray(i,i+16384));
      await window.savePixels(id,name,btoa(chars));
    }
    window.capture = async spec => {
      const {id,state,camera,width,height,seconds,samples,slices} = spec;
      if(canvas.width !== width) canvas.width = width;
      if(canvas.height !== height) canvas.height = height;
      draws.length = 0;
      if(samples) engine.still(state,camera,seconds,samples);
      else engine.draw(state,camera,seconds,spec);
      const final = read(width,height);
      await save(id,'final',final);
      await save(id,'history',read(width,height,historyTarget));
      const profile = engine.profile();
      await save(id,'probe',profile.values);
      await save(id,'lobes',new Uint8Array(profile.lobes.buffer));
      if (slices) {
        for (const [name,unit,w,h,depth] of [['field',2,160,112,160],['light',3,96,72,96]]) {
          for(const layer of [0,Math.floor(depth/2),depth-1]) {
            await save(id,name+'-'+layer,read(w,h,bindings[unit],layer));
          }
        }
      }
      if (draws.length !== (samples||1)) throw Error('Unexpected draw count in '+id);
      return {id,draws,counters};
    };
    window.finish = async () => {
      engine.dispose(); engine.dispose(); gl.deleteFramebuffer(fb);
      const next = await lib.createCloudRenderer(canvas);
      if(next.profile() !== null) throw Error('Profile leaked across reinitialization');
      next.dispose();
      if(gl.getError() !== gl.NO_ERROR) throw Error('Resource teardown failed');
    };
    return provenance;
  });
  write('environment.json',description);
  console.log(description.renderer);
  for(const spec of request.frames) {
    const result = await page.evaluate(s=>window.capture(s),spec);
    write(spec.id+'.json',result);
    console.log('Captured',spec.id,result.counters);
  }
  await page.evaluate(()=>window.finish());
  write('complete.json',{group,frames:request.frames.length});
} finally { await browser.close(); }
