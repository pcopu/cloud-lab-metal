// Standalone multi-family study. Keep it independent from the 124-draw
// Sun gate denominator, including the default family's existing fast path.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { checkout, digest } from '../../tools/pin.mjs';
import { reuse, sharedAssembly } from './share-stage.mjs';

const target = process.argv[2] ?? '.parity/families';
const publicEntry = '715c313f71527f713616a6269140dff42484aae9';
const here = 'Demo/Benchmark/';
const read = file => readFileSync(join(checkout,'metal',file),'utf8');
const load = name => execFileSync('git',['show',publicEntry+':metal/'+name+'.swift'],
  {cwd:checkout,encoding:'utf8'}).replace(/^import CloudLabMetal[ \t]*$/gm,'');
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'CloudLabMetal/TraceEnvelope','Flight/Camera','Flight/Passage','Flight/RenderPassage'];

let swift = parts.map(load).join('\n')+'\n'+read(here+'Probe.swift');
function once(from,to) {
  assert.equal(swift.split(from).length,2,'Source changed: '+from);
  swift = swift.replace(from,()=>to);
}
function cut(left,right,replacement) {
  const i = swift.indexOf(left);
  const j = swift.indexOf(right,i+left.length);
  assert(i>=0 && j>i);
  swift = swift.slice(0,i)+replacement+swift.slice(j);
}
const helper = reuse(read,once);
once('    private let flightTrace: MTLRenderPipelineState?',[
  '    private let flightTrace: MTLRenderPipelineState?',
  '    let families: FamilyPipelines'
].join('\n'));
once('        mirrored = try sampler(true)',[
  '        mirrored = try sampler(true)',
  '        families = try FamilyPipelines(device,source,options) { try Self.render($0,"traceFrame") }'
].join('\n'));
once('        if let flightTrace, FlightTrace.matches(args) { return flightTrace }',[
  '        if let flightTrace, FlightTrace.matches(args) { return flightTrace }',
  '        if let other = families.select(args) { return other }'
].join('\n'));
cut('        warmup = 12','        frames = list','        warmup = 4\n        let list = FamilyStudy.steps()\n');
cut('    static var useOriginal','    static var specializing','');
cut('    static func compare(_ device: MTLDevice)','@MainActor\nprivate final class Browser:', '}\n\n');
once('        result["variant"] = variant',[
  '        result["variant"] = variant',
  '        result["contract"] = digest(FamilyStudy.contract(plan))'
].join('\n'));
once('plan.frames.count - plan.warmup - 4','plan.frames.count - 8*plan.warmup');
once('clouds[frame.scene.cloud]?.kind == 0','clouds[frame.scene.cloud] != nil');
once('        renderer.dispose()\n        try finish(["backend":"Metal","device":device.name,"ready":ready,"records":records])',[
  '        guard let programs = renderer.resources?.programs else { fail("Missing resources.") }',
  '        let hits = programs.families.hits',
  '        let expected = [0] + Array(repeating:variant == "special" ? 28 : 0,count:7)',
  '        guard hits == expected else { fail("Missing specialized draws.") }',
  '        renderer.dispose()',
  '        try finish(["backend":"Metal","device":device.name,"ready":ready,"hits":hits,"records":records])'
].join('\n'));
once('case "pixels": try Probe.compare(device)','case "pixels": try FamilyStudy.compare(device)');
swift += '\n'+helper+'\n'+read(here+'FamilyStudy.swift');

mkdirSync(target,{recursive:true});
const manifest = [];
function save(name,bytes) {
  writeFileSync(join(target,name),bytes,{flag:'wx'});
  manifest.push(digest(bytes)+'  '+name);
}
save('Timing.swift',swift);
save('Web.js',read(here+'Web.js'));
save('assemble.sh',sharedAssembly(read(here+'assemble.sh')));
writeFileSync(join(target,'SHA256SUMS'),manifest.join('\n')+'\n',{flag:'wx'});
