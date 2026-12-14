// The packet study runs comparisons in separate processes. Never make
// two resident copies of the renderer or count the digest pass as timing.
import { createHash } from 'node:crypto';

export function packets(source, read) {
  function check(text, expected) {
    if (createHash('sha256').update(text).digest('hex') !== expected)
      throw Error('The sealed motion replay source changed.');
  }
  check(source, '6384b8054cfb614f489d8829050d0d301949a736ca3235f7480a57d7799d7e3e');
  const marker = 'private enum VolumeStudy {';
  // Preserve the exact originally tested indentation in the generated
  // multiline string without storing trailing whitespace in the tree.
  const packet = read('Demo/Benchmark/PacketStudy.swift')
    .replace('let cross="""\n\n', 'let cross="""\n' + ' '.repeat(20) + '\n') + '\n';
  const grid = packet.slice(0, packet.indexOf(marker));
  let code = source.slice(0, source.indexOf(marker)) + packet.slice(grid.length);
  function change(before, after) {
    if (code.split(before).length !== 2) throw Error('Expected one occurrence: ' + before);
    code = code.replace(before, () => after);
  }
  function extend(line, adding) { change(line, line + '\n' + adding); }
  function prepend(line, adding) { change(line, adding + '\n' + line); }

  change('final class EnvelopePrograms {',
    grid + 'final class EnvelopePrograms {\n    private let fineGrid: FineGrid?');
  prepend('        let full = VolumeStudy.full(ScreenLog.mode)',
    '        fineGrid = ScreenLog.mode=="base" ? nil : try FineGrid(lib)');
  prepend('            for (pass,w,h) in [(x,height,side)',
    '            try fineGrid?.encode(command,field)');
  change('noise:cells,table:table,ranges:ranges',
    'noise:cells,table:fineGrid?.table ?? table,ranges:ranges');
  extend('private final class LocalRayFilter {', '    let strideBytes: Int');
  prepend('        steps = VolumeStudy.dual',
    '        strideBytes = ScreenLog.mode=="bits" ? 20 : (ScreenLog.mode=="gap" ? 16 : 8)');
  change('if (masks?.length ?? 0) < w*h*8', 'if (masks?.length ?? 0) < w*h*strideBytes');
  change('noise.device.makeBuffer(length:w*h*8', 'noise.device.makeBuffer(length:w*h*strideBytes');
  extend('private enum ScreenLog {', '    static var fineBytes:[Int]=[],fineBuilds=0');
  extend('        result["pipelines"] = ScreenLog.pipelines',
    '        result["fineBytes"]=ScreenLog.fineBytes\n        result["fineBuilds"]=ScreenLog.fineBuilds');
  change('return Probe.specializing ? CommandLine.arguments[2] : "base"', 'return CommandLine.arguments[2]');
  change('let arms = web ? [] : (pixels ? ["base",mode] : [mode])', 'let arms = web ? [] : [mode]');
  change('pixels ? 22 : Probe.plan.frames.count', 'pixels ? 11 : Probe.plan.frames.count');

  const start = code.indexOf('        let original = try createCloudRenderer(device:device)',
    code.indexOf('    static func compare('));
  const end = code.indexOf('        ScreenLog.validate()', start);
  if (start < 0 || end < start) throw Error('Expected an independent comparison pass.');
  change(code.slice(start, end), [
    '        let renderer=try createCloudRenderer(device:device)',
    '        let surface=try target(device)',
    '        var results:[[String:Any]]=[]',
    '        for index in [0,1,2,3,16,34,52,70,88,106,123] {',
    '            try autoreleasepool {',
    '                try render(renderer,plan.frames[index],surface)',
    '                try renderer.waitForCompletion()',
    '                guard let r=renderer.resources else {fail("Missing live images.")}',
    '                let h=try r.pixels(r.history[r.written],on:r.makeCommand("sealed history"))',
    '                guard h.count == plan.width*plan.height*4 else {fail("Unexpected extent.")}',
    '                var color=Data(count:h.count)',
    '                color.withUnsafeMutableBytes { data in',
    '                    surface.getBytes(data.baseAddress!,bytesPerRow:plan.width*4,from:MTLRegionMake2D(0,0,plan.width,plan.height),mipmapLevel:0)',
    '                }',
    '                results.append(["frame":index,"final":digest(color),"history":digest(Data(h))])',
    '            }',
    '        }', ''
  ].join('\n'));
  change('            "pixels":plan.width*plan.height,"frames":results',
    '            "fineBytes":ScreenLog.fineBytes,"fineBuilds":ScreenLog.fineBuilds,"pixels":plan.width*plan.height,"frames":results');
  check(code, 'a0708a1951d45086b90cd450a8d8ff9170fa864bddd1c4620833fc7ff8f76eda');
  return code;
}
