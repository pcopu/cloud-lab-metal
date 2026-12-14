// Generate a parity-only executable from the exact in-process sweep and the
// same instrumented production renderer. No alternate schedule or GPU timer.
import { strict as assert } from 'node:assert';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../../tools/pin.mjs';
import { flightTrial } from './flight-stage.mjs';
import { sharedAssembly } from './share-stage.mjs';

const fine=process.argv[3]==='--fine';
assert(process.argv.length===3 || (process.argv.length===4 && (fine || process.argv[3]==='--stream')));
const directory=process.argv[2];
const read=name=>readFileSync(join(checkout,'metal',name),'utf8');
const parts=['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
             'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
             'Flight/Camera','Flight/Passage','Flight/RenderPassage'];
const host=parts.map(name=>read(name+'.swift').replace(/^import CloudLabMetal[ \t]*$/gm,'')).join('\n');
let code;
flightTrial(read,host,(name,text)=>{ if (name==='Timing.swift') code=text; },'engine');
function omit(start,stop,instead='') {
  assert.equal(code.split(start).length,2,'Missing or repeated start: '+start);
  assert.equal(code.split(stop).length,2,'Missing or repeated end: '+stop);
  const a=code.indexOf(start),b=code.indexOf(stop);
  assert(a<b);
  code=code.slice(0,a)+instead+code.slice(b);
}

omit('// Experimental, local timing harness','private struct Step: Codable');
omit('    static let variant = CommandLine.arguments[1]','    static func digest(_ data: Data)',[
  '    static let variant = "regress"',
  '    static var specializing = false',''
].join('\n'));
omit('    static func clock() -> Double','/// Optional conservative ray-range cull','}\n\n');
omit('    #if canImport(Metal)\n    private static func compare(_ a: Data','// Timing-only opt-in.', '}\n\n');
const end='private typealias Alternative = SaturatedEnvelope';
assert.equal(code.split(end).length,2);
code=code.slice(0,code.indexOf(end))+read('Demo/Benchmark/StreamSweep.swift');
if (fine) {
  const { attachFine } = await import('./fine-study.mjs');
  code = attachFine(code,read);
}
assert(!/WebKit|AppKit|\.makeLibrary\(URL|capture\(images|FlightTrial\.batch|Probe\.clock/.test(code));
assert.equal(code.split('try createCloudRenderer(device:device)').length,2);
const assemble=sharedAssembly(read('Demo/Benchmark/assemble.sh')).replace('cp "$fixture/reference.html" .\n','');
assert(!assemble.includes('cp "$fixture/reference.html"'));
assert.equal(digest(code),fine
  ? '477d30c8ebf3d4e66342e976a62918cd7d7ec7220823735583d82aee2ab02fc9'
  : '3a9a88574ca1c7f67a0e1face03a64fdfd14fdcd58d9d451057d5efbe0fadcf5');
mkdirSync(directory,{recursive:true,mode:0o700});
const sums=[];
for(const [name,source] of [['Timing.swift',code],['assemble.sh',assemble]]) {
  writeFileSync(join(directory,name),source,{flag:'wx'});
  sums.push(digest(source)+'  '+name);
}
writeFileSync(join(directory,'SHA256SUMS'),sums.join('\n')+'\n',{flag:'wx'});
