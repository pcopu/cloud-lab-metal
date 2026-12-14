// Replay the GL uniform API and compare the values with the Swift-side
// encoder. This isolates argument packing from shader execution; it does
// not replace a GPU replay, comparison, or validation on a Metal device.
import { strict as assert } from 'node:assert';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { mkdirSync, readFileSync, realpathSync, renameSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { checkout, digest, pinned } from './pin.mjs';
import { cleanPort } from './provenance.mjs';

const { chromium } = createRequire(import.meta.url)('playwright');
const motion = process.argv[2] === '--motion';
const requested = process.argv[3] || '.parity/moving-inputs';
if (motion) assert(process.argv.length<=4 && /^\.parity\/[a-zA-Z0-9_-]{1,48}$/.test(requested),
  'Usage: node metal/tools/check-bindings.mjs --motion [.parity/new-name]');
const groups = motion ? ['front','routes'] : ['smoke','cache','inspect','matrix','authored','wisp'];
const inputs = pinned();
const out = motion ? join(checkout,requested) : resolve(process.argv[2] || '.parity/bindings');
const input = join(out,'native');
const read = path => JSON.parse(readFileSync(path));
const tool = name => join(checkout,'metal/tools',name);
const command = (exe,args) => execFileSync(exe,args,{cwd:checkout,stdio:'inherit'});
cleanPort();
mkdirSync(join(checkout,'.parity'),{recursive:true});
if (motion) assert.equal(realpathSync(join(checkout,'.parity')),join(realpathSync(checkout),'.parity'));
mkdirSync(out,{mode:0o700});
if (motion) {
  mkdirSync(input);
  const timeline = {
    front: ['3d0dd634f1b8d21900688621f4dfa921e90230d0a4f99c319704ca02dd5d4f1f',
            'f943e0e15e9d2bccd4557dd451f61a78cb905413e135ad0313e9a1b9ac7849f5',352],
    routes:['84c1ea2c1b9c4692c06ce34d950f43c39a6b76ee0af5a4d460910853b8ea4214',
            '26b6e6ef415eee45445a01ce1131b4840702bda7e49f2f79a9750126ad7249b1',376]
  };
  for (const group of groups) {
    const target = requested+'-'+group, stage = join(input,group);
    command(process.execPath,[tool('../Demo/Benchmark/front-local.mjs'),target,
      ...(group==='routes' ? ['--routes'] : [])]);
    renameSync(join(checkout,target),stage);
    const main=readFileSync(join(stage,'Timing.swift'),'utf8').split('@main private struct Run {');
    assert.equal(main.length,2);
    const source=join(stage,'Motion.swift'), binary=join(stage,'Bindings');
    // Preserve declarations after the original CLI, including Playback.
    writeFileSync(source,main.join('private struct Run {')+'\n'+readFileSync(tool('MotionBindings.swift'),'utf8'),{flag:'wx'});
    command('swiftc',['-D','COPY_PINNED_NOISE','-parse-as-library','-module-name','CloudLabTiming',
      join(stage,'Definitions.swift'),source,'-o',binary]);
    command(binary,[input,group]);
    const [contract,schedule,count] = timeline[group];
    assert.equal(digest(readFileSync(join(input,group+'.contract'))),contract);
    assert.equal(digest(readFileSync(join(input,group+'.schedule'))),schedule);
    assert.equal(read(join(input,group+'.json')).frames.length,count);
  }
} else {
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
}

async function observe(request) {
  // Pass JSON as text: object serialization can turn -0 into +0.
  const {frames} = JSON.parse(request);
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
    const request = readFileSync(join(input,group+'.json'),'utf8');
    const {frames} = JSON.parse(request);
    const native = read(join(motion ? input : out,group+'.swift.json'));
    const observed = await page.evaluate(observe,request);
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
    if (motion) console.log(group+': '+frames.length+' exact moving/control draws');
  }
} finally { await browser.close(); }
console.log('Exact argument replay:',count,'draws,',names.size,'distinct slots,',slots,'values,',scalars,'float32 components');
