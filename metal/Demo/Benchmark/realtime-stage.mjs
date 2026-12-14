// Keep these two binaries independent. In particular the old source must not
// use today's geometry builder, render queue, display link or Playback class.
import { strict as assert } from 'node:assert';
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../../tools/pin.mjs';

import { reuse, sharedAssembly } from './share-stage.mjs';

const here = 'Demo/Benchmark/';
const base = '5d08556c776e64fa5fb09bc92642d5e29b825e46';
const target = process.argv[2] ?? '.parity/realtime';
const shared = process.argv[3]==='--share-noise';
const previous=shared && process.argv[4]==='--previous-clock';
assert(process.argv.length <= (previous?5:shared?4:3),'Expected [directory] [--share-noise [--previous-clock]]');
const previousPin='65f4217a5c9f9e33ce43b30cc081a0cc57104d18';
const previousRead = path=>execFileSync('git',['show',previousPin+':metal/'+path],{cwd:checkout,encoding:'utf8'});
const read = path=>readFileSync(join(checkout,'metal',path),'utf8');
const old = path=>execFileSync('git',['show',base+':metal/'+path],{cwd:checkout,encoding:'utf8'});
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'Flight/Camera','Flight/Passage','Flight/RenderPassage','Demo/Sources/Playback','Demo/Sources/Sky'];
function once(source,before,after) {
  assert.equal(source.split(before).length,2,'Source changed: '+before);
  return source.replace(before,()=>after);
}

// Add hooks at the real input clock, drawable acquisition and actual command
// commit. Neither the camera nor any renderer argument is replaced.
function observe(input, installed) {
  const clock = installed ? 'CACurrentMediaTime()*1000' : 'now*1000';
  let code = once(input,
    '        if session.tick(milliseconds:'+clock+') { invalid = true }',
    ['        let wall = Probe.clock()',
     '        guard Live.shared.tick(session,wall:wall,clock:'+(installed?'wall':clock)+') else { return }',
     '        invalid = true'].join('\n'));
  code = once(code,
    '        guard invalid, permits.wait(timeout:.now()) == .success else { return }',
    ['        guard invalid, permits.wait(timeout:.now()) == .success else { Live.shared.skip("busy"); return }',
     '        let acquisition = Probe.clock()'].join('\n'));
  code = once(code,'            permits.signal()\n            return',
      '            Live.shared.skip("drawable")\n            permits.signal()\n            return');
  code = once(code,'            try renderer.draw(session.state,',
      '            Live.shared.begin(drawable,acquisition:acquisition)\n            try renderer.draw(session.state,');
  const flight = installed ? 'false' :
    'renderer.resources.map { $0.programs.tracePipeline($0.arguments) !== $0.programs.trace } ?? false';
  const bounded = installed ? 'false' : 'renderer.resources?.usedEnvelope ?? false';
  return once(code,'            invalid = false',
      '            Live.shared.submitted(renderer.resources?.last,flight:'+flight+',envelope:'+bounded+')\n            invalid = false');
}

mkdirSync(target,{recursive:true});
const manifest = [];
function save(file,data) {
  writeFileSync(join(target,file),data,{flag:'wx'});
  manifest.push(digest(data)+'  '+file);
}
for (const [name,load] of [['Before',old],['After',previous?previousRead:read]]) {
  const files = name==='Before' ? parts : [...parts,'CloudLabMetal/TraceEnvelope'];
  const original = files.map(part=>load(part+'.swift')).join('\n');
  let instrumented = observe(original,name==='Before').replace(/^import CloudLab(?:Metal|Flight)[ \t]*$/gm,'');
  if (!previous && name==='After') {
    instrumented=once(instrumented,'        advance(now:update.targetPresentationTimestamp,supplied:update.drawable)',
        '        Live.shared.delivery = "metal-display-link"\n        advance(now:update.targetPresentationTimestamp,supplied:update.drawable)');
  }
  if (shared) {
    const helper = reuse(read,(before,after)=>{
      instrumented = once(instrumented,before,after);
    });
    instrumented += helper;
  }
  const id = 'let flightSource = "'+name+'"\nlet flightEngineSHA = "'+digest(original)+'"\n';
  save(name+'.swift',instrumented+'\n'+id);
}
const probe = read(here+'Probe.swift');
const begin = probe.indexOf('@MainActor\nprivate final class Browser:');
const end = probe.indexOf('@main\nprivate struct Run {');
assert(begin>0 && end>begin);
let browser = once(probe.slice(begin,end),'text.utf8.count < 100_000','text.utf8.count < 2_000_000');
browser = once(browser,'try Probe.finish(report)','try Live.shared.report(report)');
const recording=previous?previousRead:read;
let live=recording(here+'Realtime.swift');
if(!previous) {
  live=once(live,'    static let shared = Live()', '    static let shared = Live()\n    var delivery = "layer"');
  live=once(live,'        output["engine"] = flightEngineSHA','        output["engine"] = flightEngineSHA\n        output["drawableSource"] = delivery');
}
save('Live.swift',recording(here+'Screen.swift')+'\n'+live+'\n#if os(macOS)\n'+browser+'\n#endif\n');
save('Realtime.js',read(here+'Realtime.js'));

// Share the exact same offline fixture checks with the fixed-workload probe.
const raw = read(here+'assemble.sh');
const script = shared ? sharedAssembly(raw) : raw;
const build = script.indexOf('xcrun --sdk macosx swiftc');
assert(build>0);
const command = once(script.slice(build),'Definitions.swift Timing.swift -o Timing\nshasum -a 256 Timing',
  'Definitions.swift "$name.swift" Live.swift -o "$name"\nshasum -a 256 "$name"');
save('assemble.sh',script.slice(0,build)+'for name in Before After; do\n'+command+'done\n');
writeFileSync(join(target,'SHA256SUMS'),manifest.join('\n')+'\n',{flag:'wx'});
