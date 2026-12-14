// Modify only the local study build. Bind the dispatch mode at renderer
// initialization, not per frame: the image comparison owns two instances.
export function tiles(once,fusion) {
  once('final class EnvelopePrograms {',[
    'final class EnvelopePrograms {',
    '    let studyMode = ScreenLog.mode',
    '    let split: TileTracePass?'
  ].join('\n'));
  once('    init(_ lib: MTLLibrary) throws {',[
    '    init(_ lib: MTLLibrary) throws {',
    '        if studyMode == "split" {',
    '            guard let p = TileTracePass(lib) else { Probe.fail("Tile pass unavailable.") }',
    '            split = p',
    '        } else { split = nil }'
  ].join('\n'));
  once('let w = (Int(size.x)+15)/16, h = (Int(size.y)+15)/16',[
    'let side = studyMode == "wide" ? 32 : 16',
    '        let w = (Int(size.x)+side-1)/side, h = (Int(size.y)+side-1)/side'
  ].join('\n'));
  const bound='        c.setBytes(&pad,length:MemoryLayout<SIMD4<Float>>.stride,index:3)';
  once(bound,[bound,
    '        if studyMode == "tight" || studyMode == "wide" {',
    '            AnalyticEnvelope.parameters(args).withUnsafeBytes {',
    '                c.setBytes($0.baseAddress!,length:$0.count,index:4)',
    '            }',
    '        }'
  ].join('\n'));
  const end='        let render = try encoder(command,target)\n        render.label = "Trace + construction"';
  once(end,[
    '        if let bins=programs.envelope?.bins, bins.studyMode == "split" {',
    '            guard let ranges, let split=bins.split,',
    '                  split.encode(command,into:target,ranges:ranges,args:args,sampler:sampler,',
    '                     textures:[cells,form,field,light,images[1-frame.writeIndex]])',
    '            else { Probe.fail("Tile pass unavailable; refusing fallback.") }',
    '            try mipmaps(target,command)',
    '            return true',
    '        }',
    end
  ].join('\n'));
  if(fusion) {
    once('    let split: TileTracePass?',[
      '    let split: TileTracePass?',
      '    let ladder: StepLadderBuffer?'
    ].join('\n'));
    once('        if studyMode == "split" {',[
      '        if studyMode == "steps" {',
      '            guard let queue = lib.device.makeCommandQueue(),',
      '                  let b = StepLadderBuffer(lib,on:queue) else { Probe.fail("Step initialization failed.") }',
      '            ladder = b',
      '        } else { ladder = nil }',
      '        if studyMode == "split" || studyMode == "held" {'
    ].join('\n'));
    once('bins.studyMode == "split" {','bins.split != nil {');
    const bind='            render.setFragmentBuffer(ranges,offset:0,index:1)';
    once(bind,bind+'\n            envelope.bins.ladder?.bind(render)');
  }
  diagnosticCompile(once);
}

function diagnosticCompile(once) {
  const compile='let lib = try? device.makeLibrary(source:code,options:options),';
  once(compile,'let lib = ScreenLog.library(device,code,options),');
  once('private enum ScreenLog {',[
    'private enum ScreenLog {',
    '    static func library(_ d: MTLDevice,_ s: String,_ o: MTLCompileOptions) -> MTLLibrary? {',
    '        do { return try d.makeLibrary(source:s,options:o) }',
    '        catch { Probe.fail(error.localizedDescription) }',
    '    }'
  ].join('\n'));
}

export function grid(once) {
  once('final class EnvelopePrograms {',[
    'final class EnvelopePrograms {',
    '    let grid: GridPass?'
  ].join('\n'));
  once('    init(_ lib: MTLLibrary) throws {',[
    '    init(_ lib: MTLLibrary) throws {',
    '        let mode = ScreenLog.mode',
    '        grid = mode == "base" ? nil : GridPass(lib,mode)'
  ].join('\n'));
  // Only add shader-write usage in compute arms. In the paired pixel
  // check each renderer obtains its own texture allocation.
  once('        d.usage = [.renderTarget,.shaderRead]',[
    '        d.usage = [.renderTarget,.shaderRead]',
    '        if programs.envelope?.bins.grid != nil { d.usage.insert(.shaderWrite) }'
  ].join('\n'));
  const end='        let render = try encoder(command,target)\n        render.label = "Trace + construction"';
  once(end,[
    '        if let grid=programs.envelope?.bins.grid {',
    '            guard let ranges else { Probe.fail("Grid fallback during measurement.") }',
    '            grid.encode(command,target,ranges,args,sampler,',
    '                        [cells,form,field,light,images[1-frame.writeIndex]])',
    '            try mipmaps(target,command)',
    '            return true',
    '        }',
    end
  ].join('\n'));
  diagnosticCompile(once);
}

// Only experimental clip variants allocate the six additional table words.
export function occupied(once) {
  once('final class EnvelopePrograms {',[
    'final class EnvelopePrograms {',
    '    private let supportBox: MTLComputePipelineState?'
  ].join('\n'));
  once('        x = try pipe("envelopeX")',[
    '        let support = ScreenLog.mode != "base"',
    '        supportBox = support ? try pipe("envelopeSupport") : nil',
    '        x = try pipe("envelopeX")'
  ].join('\n'));
  once('lib.device.makeBuffer(length:81*57*81*4,',
       'lib.device.makeBuffer(length:(support ? SupportEnvelope.elements : 81*57*81)*4,');
  const end='        }\n        let size = args[Slot.resolution.rawValue]';
  once(end,[
    '            if let supportBox {',
    '                let c = try required(command.makeComputeCommandEncoder(),"occupied field box")',
    '                c.label = "Envelope: one occupied box"',
    '                c.setComputePipelineState(supportBox)',
    '                c.setBuffer(table,offset:0,index:1)',
    '                c.dispatchThreadgroups(MTLSize(width:1,height:1,depth:1),',
    '                                       threadsPerThreadgroup:MTLSize(width:8,height:1,depth:1))',
    '                c.endEncoding()',
    '            }',
    end
  ].join('\n'));
  diagnosticCompile(once);
}
