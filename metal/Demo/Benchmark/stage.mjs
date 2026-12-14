// Build a source-only timing adapter. Generated definitions, shaders, noise
// and the WebKit page never enter this directory. Use the same local oracle
// directory as native-bundle.mjs and offline-page.mjs at validation time.
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../../tools/pin.mjs';

const target = process.argv[2] ?? '.parity/timing';
const flags = process.argv.slice(3);
// Use the frozen Entry control and the independently verified study
// scaffold. Only the final adapter for this explicit mode changes.
const packetTrial = flags[0] === '--packets';
const transform = packetTrial ? (await import('./packet-stage.mjs')).packets : null;
if (packetTrial) flags[0] = '--voxels';
if (flags.length>1 || flags.some(arg=>!['--display','--stages','--flight','--envelope','--near','--engine','--screen','--tiles','--fusion','--grid','--bounds','--flow','--atlas','--phase','--signal','--boost','--audit','--tiers','--uniforms','--filters','--shafts','--voxels'].includes(arg))) throw Error('Choose at most one timing mode');
mkdirSync(target,{recursive:true});
const output = [];
function save(name,data) {
  if (name === 'Timing.swift' && transform) data = transform(data, read);
  writeFileSync(join(target,name),data,{flag:'wx'});
  output.push(digest(data)+'  '+name);
}
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'Flight/Camera','Flight/Passage','Flight/RenderPassage'];
// Isolated study controls remain reproducible as new winners are adopted.
const boundsPin='4436a01804295c650ee95014188368a284a139e5';
const entryStudy=['--tiers','--uniforms','--filters','--shafts','--voxels'].includes(flags[0]);
const entryPin='715c313f71527f713616a6269140dff42484aae9';
const atlasPin='0e5c9227a588345f9abf44b98bcc3080a32aa6fe';
const singlePin='37529cfd340655104faf08c6649bd59d02410030';
function at(pin,name) {
  return execFileSync('git',['show',pin+':metal/'+name],{cwd:checkout,encoding:'utf8'});
}
function read(name) {
  if (entryStudy && name==='CloudLabMetal/TraceEnvelope.swift') return at(entryPin,name);
  if (['--atlas','--phase','--signal','--boost','--audit'].includes(flags[0]) && name==='CloudLabMetal/TraceEnvelope.swift') return at(atlasPin,name);
  if(name==='CloudLabMetal/TraceEnvelope.swift' && !flags.includes('--engine')) return at(boundsPin,name);
  return readFileSync(checkout+'metal/'+name,'utf8');
}
function once(text,pattern,patch) {
  if (text.split(pattern).length !== 2) throw Error('Source changed: '+pattern);
  return text.replace(pattern,patch);
}
// Historical cost/dispatch experiments use the single-step Metal control,
// not a newer production shader silently substituted into the baseline.
function control(name) {
  if(entryStudy) return at(entryPin,name+'.swift');
  if(['--atlas','--phase','--signal','--boost','--audit'].includes(flags[0])) return at(atlasPin,name+'.swift');
  if(flags.includes('--engine')) return read(name+'.swift');
  return at(flags.some(f=>['--screen','--tiles','--fusion','--grid','--bounds','--flow','--atlas','--phase','--signal','--boost','--audit'].includes(f)) ? boundsPin : singlePin,name+'.swift');
}
const engine = parts.map(name=>control(name).replace(/^import CloudLabMetal[ \t]*$/gm,'')).join('\n');
// Reuse the shipped shape builder only for the installed-app comparison.
// Reject drift outside that method rather than comparing a hybrid baseline.
const baseline = file => execFileSync('git',['show',
  '5d08556c776e64fa5fb09bc92642d5e29b825e46:metal/'+file],{cwd:checkout,encoding:'utf8'});
function shape(source) {
  const begin = source.indexOf('    func _puff(');
  const end = source.indexOf('    func finish(');
  if(begin<0 || end<=begin) throw Error('Scaffold changed');
  return {puff:source.slice(begin,end),other:source.slice(0,begin)+source.slice(end)};
}
const now = shape(control('CloudLabMetal/Scaffold'));
const before = shape(baseline('CloudLabMetal/Scaffold.swift'));
if (now.other !== before.other) throw Error('Refresh the installed app comparison');
const old = once(before.puff,'func _puff(','private func installedPuff(');
const current = once(now.puff,'        records.append(',[
  '        if Probe.useOriginal {',
  '            installedPuff(x,y,z,rx,ry,rz,blend)',
  '            return',
  '        }',
  '        records.append('
].join('\n'));
const paired = once(engine,now.puff,old+current);
// The fixed-work probe isolates one shader each way. Do not accidentally
// let the generic arm choose the fast path on eligible frames too. The live
// probe builds the actual automatic dispatch path, without this edit.
const fixed = once(paired,'flightTrace = Self.makeFlightTrace(source,device,options)','flightTrace = nil');
const instrumented = once(fixed,'try CloudResource.data("CloudLab.metal.txt")',
    'try Probe.source(CloudResource.data("CloudLab.metal.txt"))');
const trial = {'--flight':'pair','--envelope':'envelope','--near':'near','--engine':'engine'}[flags[0]];
if (trial) {
  const { flightTrial } = await import('./flight-stage.mjs');
  flightTrial(read,paired,save,trial);
} else if (['--uniforms','--filters','--shafts','--voxels','--tiers','--screen','--tiles','--fusion','--grid','--bounds','--flow','--atlas','--phase','--signal','--boost','--audit'].includes(flags[0])) {
  const { screen } = await import('./screen-stage.mjs');
  screen(read,paired,save,flags[0]);
} else if (flags.includes('--display')) {
  const { visible } = await import('./display.mjs');
  visible(read,instrumented,save,baseline);
} else {
  let timing = instrumented+'\n'+read('Demo/Benchmark/Probe.swift');
  if (flags.includes('--stages')) {
    const { instrument } = await import('./stage-timer.mjs');
    timing = instrument(timing,read);
  }
  save('Timing.swift',timing);
  save('Web.js',read('Demo/Benchmark/Web.js'));
}
let assembly = read('Demo/Benchmark/assemble.sh');
if(flags.includes('--engine') || entryStudy || flags.includes('--bounds') || flags.includes('--flow') || ['--atlas','--phase','--signal','--boost','--audit'].includes(flags[0])) {
  const { sharedAssembly } = await import('./share-stage.mjs');
  assembly = sharedAssembly(assembly);
}
save('assemble.sh',assembly);
writeFileSync(join(target,'SHA256SUMS'),output.join('\n')+'\n',{flag:'wx'});
