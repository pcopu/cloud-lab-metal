// Reuse the public eight-family plan and the serial timing fence. A control
// process disables only the extension, not the inside-Cumulus optimization.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { checkout, digest } from '../../tools/pin.mjs';
import { reuse, sharedAssembly } from './share-stage.mjs';

const target = process.argv[2] ?? '.parity/front-verify';
const twins = process.argv[3] === '--twins';
const mirrored = twins || process.argv[3] === '--decks';
const bent = process.argv[3] === '--bend';
const routes = bent || process.argv[3] === '--routes';
assert(process.argv.length <= 3 || ((mirrored || routes) && process.argv.length === 4));
const here = 'Demo/Benchmark/';
const read = file => readFileSync(join(checkout,'metal',file),'utf8');
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'CloudLabMetal/TraceEnvelope','Flight/Camera','Flight/Passage','Flight/RenderPassage'];
let swift = parts.map(name => read(name+'.swift').replace(/^import CloudLabMetal[ \t]*$/gm,'')).join('\n');

function once(from,to) {
  assert.equal(swift.split(from).length,2,'Source changed: '+from);
  swift = swift.replace(from,()=>to);
}
function section(text,left,right) {
  const i = text.indexOf(left);
  const j = text.indexOf(right,i+left.length);
  assert(i>=0 && j>i,'Source changed: '+left);
  return text.slice(i,j);
}
const helper = reuse(read,once);
once('        if envelope != nil,','        if Probe.expanded, envelope != nil,');
once('expand:pipeline != nil)','expand:Probe.expanded && pipeline != nil)');
const common = read(here+'Probe.swift');
const study = read(here+'FamilyStudy.swift');
swift += '\n#if canImport(Metal)\nimport QuartzCore\n'+helper+'\n#endif\n';
swift += section(common,'private struct Step:','        warmup = 12')+
  '        warmup = 4\n        frames = FamilyStudy.steps()\n    }\n}\n';
swift += 'private enum FamilyStudy {\n'+section(study,'    static func contract','    #if canImport(Metal)')+'}\n';
swift += read(here+'FrontAudit.swift')+'\n';
const serial = section(common,'    static func target','        renderer.dispose()')
  .replace('clouds[frame.scene.cloud]?.kind == 0','clouds[frame.scene.cloud] != nil')
  .replace('        for item in plan.frames {',
    '        var used = [Bool]()\n        for item in plan.frames {')
  .replace('                records.append(',[
    '                used.append(renderer.resources?.usedEnvelope == true)',
    '                records.append('
  ].join('\n'));
once('    // INSERT_SERIAL',serial+[
  '        let expectedDraws = expected().prefix(plan.frames.count).map {',
  '            ($0["primary"] as? Bool == true) || ($0["extra"] as? Bool == true)',
  '        }',
  '        guard used == expectedDraws else { fail("Unexpected timing dispatch.") }',
  '        renderer.dispose()',
  '        try report(device,records,ready:ready)',
  '    }'
].join('\n'));
if (routes) {
  const { attachRoutes } = await import('./route-study.mjs');
  attachRoutes(once);
  swift += '\n'+read('Demo/Sources/Playback.swift').replace(/^import CloudLab(Metal|Flight)[ \t]*$/gm,'');
}
if (bent) {
  const { attachBend } = await import('./bend-study.mjs');
  attachBend(once);
  swift += '\n'+read(here+'BendRanges.swift');
  swift += '\n#if canImport(Metal)\nprivate enum RouteReadback {\n'+
    section(read(here+'StreamSweep.swift'),'    static let lines =','    static func run(')+'}\n#endif\n';
}
if (mirrored) {
  const { attachDecks } = await import('./deck-study.mjs');
  attachDecks(once);
  swift += '\n'+read(here+'DeckRanges.swift');
}
if (twins) {
  const { attachTwins } = await import('./twin-study.mjs');
  attachTwins(once);
  swift += '\n'+read(here+'TwinDeck.swift');
}
assert(!swift.includes('WebKit') && !swift.includes('import AppKit'));
assert.equal(digest(swift),bent
  ? '6ff30fa828192e67f1065d7f7cd223bc70736302d126e737d0397bccfa013fd4'
  : routes
  ? '07ec58da54b645a403811f0d87fd163f7b3a29c20faa11e9a386688ebc73244f'
  : twins
  ? '969e601d9156064d356c030650d8c4c96e83aa38f3ce849605c798dcd381c921'
  : mirrored
  ? '89f8f5bb9d4f6152f1e9aabfba53480700158f11162c4f27574b31a195c62769'
  : 'cdb4722535ba6858cd2839904438248a806df8dd7989010b0270832e1c2a12dc');
mkdirSync(target,{recursive:true});
const manifest = [];
function save(name,bytes) {
  writeFileSync(join(target,name),bytes,{flag:'wx'});
  manifest.push(digest(bytes)+'  '+name);
}
save('Timing.swift',swift);
save('Web.js','// Intentionally inert: the family audit is Metal only.\n');
save('assemble.sh',sharedAssembly(read(here+'assemble.sh')).replace('cp "$fixture/reference.html" .\n',''));
writeFileSync(join(target,'SHA256SUMS'),manifest.join('\n')+'\n',{flag:'wx'});
