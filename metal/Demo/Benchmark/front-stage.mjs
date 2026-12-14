// Reuse the public eight-family plan and the serial timing fence. A control
// process disables only the extension, not the inside-Cumulus optimization.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { strict as assert } from 'node:assert';
import { checkout, digest } from '../../tools/pin.mjs';
import { reuse, sharedAssembly } from './share-stage.mjs';

const target = process.argv[2] ?? '.parity/front-verify';
const here = 'Demo/Benchmark/';
const read = file => readFileSync(join(checkout,'metal',file),'utf8');
const parts = ['CloudLabMetal/Scene','CloudLabMetal/Scaffold','CloudLabMetal/Frame',
  'CloudLabMetal/Device','CloudLabMetal/Rendering','CloudLabMetal/Readback',
  'CloudLabMetal/TraceEnvelope','Flight/Camera','Flight/Passage','Flight/RenderPassage'];
// This study is deliberately outside the shipping package. Attach its
// optional projection only to the isolated, one-file measurement executable.
function part(name) {
  const contents = read(name+'.swift');
  if (name !== 'CloudLabMetal/TraceEnvelope') return contents;
  return contents.trimEnd()+'\n\n'+read(here+'MovingEnvelope.swift');
}
let swift = parts.map(name => part(name).replace(/^import CloudLabMetal[ \t]*$/gm,'')).join('\n');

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
once(`    let envelope: EmptyRange?`,
     `    let envelope: EmptyRange?
    let otherFlight: MTLRenderPipelineState?`);
once(`        points = try Self.render(lib,"pointFragment",points:true)`,
     `        if envelope != nil,
           let code = MovingEnvelope.source(source,digest:{ input in
               SHA256.hash(data:input).map { String(format:"%02x",$0) }.joined()
           }),
           let shared = try? device.makeLibrary(source:code,options:options) {
            otherFlight = try? Self.render(shared,"traceFrame")
        } else { otherFlight = nil }
        points = try Self.render(lib,"pointFragment",points:true)`);
once(`        // still, or out-of-box view. Never use an earlier field's prefix.`,
     `        // still, or unbounded view. Never reuse an earlier field's prefix.
        let base = FlightTrace.matches(args)
        let pipeline = base ? programs.envelope?.trace : programs.otherFlight`);
once(`                                                        rebuild:frame.fieldDirty || !envelopeCurrent)`,
     `                                                        rebuild:frame.fieldDirty || !envelopeCurrent,
                                                        expand:pipeline != nil)`);
once(`        if let ranges, let envelope = programs.envelope {
            render.setRenderPipelineState(envelope.trace)`,
     `        if let ranges, let pipeline {
            render.setRenderPipelineState(pipeline)`);
once(`guard digest == input,
              let frame = flight.range`,
     `guard digest == input || digest == FlightTrace.pin,
              let frame = flight.range`);
once(`    private static func peel(`,
     `    static func peel(`);
once(`    // An inside-box ray starts at zero. For nonnegative t the step is`,
     `    // Ray entry is clamped to zero. For nonnegative t the step is`);
once(`cells: MTLTexture, rebuild: Bool) throws -> MTLBuffer? {
        guard var pad = TraceEnvelope.padding(args) else { return nil }`,
     `cells: MTLTexture, rebuild: Bool, expand: Bool) throws -> MTLBuffer? {
        let primary = TraceEnvelope.padding(args)
        guard var pad = primary ?? (expand ? MovingEnvelope.padding(args) : nil) else { return nil }`);
once(`        if let filter, let refined = try? filter.encode`,
     `        // This optional second pass uses t=0 and the Cumulus parameters.
        // The broad interval is independent of both and works from outside.
        if primary != nil, let filter, let refined = try? filter.encode`);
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
assert(!swift.includes('WebKit') && !swift.includes('import AppKit'));
// Fail before writing if the closed control or candidate was changed.
assert.equal(digest(swift),'cdb4722535ba6858cd2839904438248a806df8dd7989010b0270832e1c2a12dc');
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
