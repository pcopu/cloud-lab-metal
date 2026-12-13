// Build a source-only timing adapter. Generated definitions, shaders, noise
// and the WebKit page never enter this directory. Use the same local oracle
// directory as native-bundle.mjs and offline-page.mjs at validation time.
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../../tools/pin.mjs';

const target = process.argv[2] ?? '.parity/timing';
mkdirSync(target,{recursive:true});
const output = [];
function save(name,data) {
  writeFileSync(join(target,name),data,{flag:'wx'});
  output.push(digest(data)+'  '+name);
}
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'Flight/Camera','Flight/Passage','Flight/RenderPassage'];
function read(name) { return readFileSync(checkout+'metal/'+name,'utf8'); }
function once(text,pattern,patch) {
  if (text.split(pattern).length !== 2) throw Error('Source changed: '+pattern);
  return text.replace(pattern,patch);
}
const engine = parts.map(name=>read(name+'.swift').replace(/^import CloudLabMetal[ \t]*$/gm,'')).join('\n');
const instrumented = once(engine,'try CloudResource.data("CloudLab.metal.txt")',
    'try Probe.source(CloudResource.data("CloudLab.metal.txt"))');
if (process.argv.includes('--display')) {
  const { visible } = await import('./display.mjs');
  visible(read,instrumented,save);
} else {
  save('Timing.swift',instrumented+'\n'+read('Demo/Benchmark/Probe.swift'));
  save('Web.js',read('Demo/Benchmark/Web.js'));
}
save('assemble.sh',read('Demo/Benchmark/assemble.sh'));
writeFileSync(join(target,'SHA256SUMS'),output.join('\n')+'\n',{flag:'wx'});
