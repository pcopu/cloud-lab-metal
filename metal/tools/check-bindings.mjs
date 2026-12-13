// Replay the GL uniform API and compare the values with the Swift-side
// encoder. This isolates argument packing from shader execution; it does
// not replace a GPU replay, comparison, or validation on a Metal device.
import { strict as assert } from 'node:assert';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { checkout, pinned } from './pin.mjs';
import { cleanPort } from './provenance.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');
const groups = ['smoke','cache','inspect','matrix','authored','wisp'];
const inputs = pinned();
const out = resolve(process.argv[2] || '.parity/bindings');
const input = join(out,'native');
const read = path => JSON.parse(readFileSync(path));
const tool = name => join(checkout,'metal/tools',name);
const command = (exe,args) => execFileSync(exe,args,{cwd:checkout,stdio:'inherit'});
cleanPort();
mkdirSync(join(checkout,'.parity'),{recursive:true});
mkdirSync(out);
command(process.execPath,[tool('native-bundle.mjs'),input,...groups]);

// Link the same files as the offline replay executable. Replace only the
// validation CLI, retaining the real scene, geometry and frame encoder.
const main = readFileSync(join(input,'main.swift'),'utf8').split('// Check/main.swift\n');
assert.equal(main.length,2);
const file = join(out,'main.swift');
writeFileSync(file,main[0]+readFileSync(tool('Bindings.swift'),'utf8'),{flag:'wx'});
const binary = join(out,'Bindings');
command('swiftc',['-O',file,'-o',binary]);
command(binary,[out,...groups.map(g=>join(input,g+'.json'))]);

async function observe(frames) {
  const lib = await import('/engine/index.mjs');
  const canvas = document.createElement('canvas');
  document.body.replaceChildren(canvas);
  const gl = canvas.getContext('webgl2',{alpha:false,depth:false,antialias:false,preserveDrawingBuffer:true});
  if (!gl) throw Error('WebGL 2 unavailable');
  const locations = new Map();
  const get = gl.getUniformLocation.bind(gl);
  gl.getUniformLocation = (program,key) => {
    const location = get(program,key);
    locations.set(location,[program,key]);
    return location;
  };
  const samplers = {cells:0,form:1,field:2,lighting:3,history:4,imageTex:4};
  let record;
  for (const name of ['uniform1i','uniform1f','uniform2fv','uniform3fv']) {
    const set = gl[name].bind(gl);
    gl[name] = (location,value) => {
      set(location,value);
      const [program,key] = locations.get(location);
      const current = gl.getUniform(program,location);
      if (Object.hasOwn(samplers,key)) {
        if (current !== samplers[key]) throw Error('Unexpected texture unit for '+key);
        return;
      }
      // Z layers and inverse sizes are computed by the Metal kernel, not
      // uploaded as frame uniforms. The slice captures verify their effect.
      if (key==='slice' || key==='texel') return;
      const floats = Float32Array.from(typeof current==='number' ? [current] : current);
      const bits = [...new Uint32Array(floats.buffer)];
      if (record[key] && record[key].join() !== bits.join()) throw Error(key+' changed within one draw');
      record[key] = bits;
    };
  }
  gl.drawArrays = gl.drawArraysInstanced = gl.generateMipmap = ()=>{};
  const engine = await lib.createCloudRenderer(canvas);
  try {
    return frames.map(item=>{
      if (canvas.width !== item.width) canvas.width = item.width;
      if (canvas.height !== item.height) canvas.height = item.height;
      const draws = [];
      // observe each draw, including the internal calls performed by still()
      const invoke = gl.drawArrays;
      gl.drawArrays = (primitive,...args) => {
        invoke(primitive,...args);
        if (primitive===gl.TRIANGLES && gl.getParameter(gl.DRAW_FRAMEBUFFER_BINDING)===null) {
          draws.push(record);
          record={};
        }
      };
      record={};
      if (item.samples) engine.still(item.state,item.camera,item.seconds,item.samples);
      else engine.draw(item.state,item.camera,item.seconds,item);
      gl.drawArrays = invoke;
      if (gl.getError()!==gl.NO_ERROR) throw Error('GL API error: '+item.id);
      return draws;
    });
  } finally { engine.dispose(); }
}

let count = 0, slots = 0, scalars = 0;
const names = new Set();
const browser = await chromium.launch({
  executablePath:process.env.CHROME || chromium.executablePath(),headless:true,
  args:process.env.SWIFTSHADER==='1' ? ['--enable-unsafe-swiftshader','--disable-gpu-watchdog'] : []
});
try {
  const page = await browser.newPage();
  await page.route('**/*',route=>{
    const url = new URL(route.request().url()), name = url.pathname.slice(1);
    if (url.origin!=='http://127.0.0.1') return route.abort();
    if (!name) return route.fulfill({contentType:'text/html',body:'<!doctype html><body></body>'});
    if (!Object.hasOwn(inputs,name)) return route.abort();
    return route.fulfill({contentType:name.endsWith('.mjs')?'text/javascript':'application/octet-stream',body:inputs[name]});
  });
  await page.goto('http://127.0.0.1/');
  for (const group of groups) {
    const {frames} = read(join(input,group+'.json'));
    const native = read(join(out,group+'.swift.json'));
    const observed = await page.evaluate(observe,frames);
    writeFileSync(join(out,group+'.gl.json'),JSON.stringify(observed)+'\n',{flag:'wx'});
    assert.equal(native.length,frames.length);
    assert.equal(observed.length,frames.length);
    observed.forEach((draws,i)=>{
      const frame = frames[i];
      assert.equal(draws.length,Math.max(1,frame.samples),frame.id);
      assert.equal(native[i].length,draws.length,frame.id);
      draws.forEach((record,j)=>{
        const actual = native[i][j], label = frame.id+'/'+j;
        // Only points use the assembly uniform.
        const keys = Object.keys(actual).filter(k=>k!=='assembly' || frame.state.pass>=5);
        assert.deepEqual(Object.keys(record).sort(),keys.sort(),label);
        for (const [key,expected] of Object.entries(record)) {
          const value = actual[key];
          assert.deepEqual(value.slice(0,expected.length),expected,label+' '+key);
          assert(value.slice(expected.length).every(v=>v===0),label+' padding '+key);
          names.add(key);
          slots++;
          scalars+=expected.length;
        }
        count++;
      });
    });
  }
} finally { await browser.close(); }
console.log('Exact argument replay:',count,'draws,',names.size,'distinct slots,',slots,'values,',scalars,'float32 components');
