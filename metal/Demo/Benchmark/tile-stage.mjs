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

// Bind a separate invariant atlas to each study renderer. The direct
// control must not pay for its dispatch or allocation.
export function atlas(once) {
  once('final class EnvelopePrograms {',[
    'final class EnvelopePrograms {',
    '    let atlas: PackedAtlas?',
    '    var phase: PackedAtlasCode.Key?'
  ].join('\n'));
  once('        support = try pipe("envelopeSupport")',[
    '        atlas = AtlasStudy.usesAtlas(ScreenLog.mode) ? try PackedAtlas(lib) : nil',
    '        support = try pipe("envelopeSupport")'
  ].join('\n'));
  const after='        let render = try encoder(command,target)\n        render.label = "Trace + construction"';
  once(after,[
    '        if ranges != nil, let bins = programs.envelope?.bins, let atlas = bins.atlas {',
    '            let key = PackedAtlasCode.Key(args)',
    '            if frame.fieldDirty || !envelopeCurrent || key != bins.phase {',
    '                try atlas.encode(command,args:args,noise:cells,prefix:bins.table,key:key)',
    '                ScreenLog.builds += 1',
    '            }',
    '            ScreenLog.uses += 1',
    '        }',
    after
  ].join('\n'));
  const slot='            render.setFragmentBuffer(ranges,offset:0,index:1)';
  once(slot,[slot,
    '            if let atlas = envelope.bins.atlas { render.setFragmentBuffer(atlas.buffer,offset:0,index:2) }'
  ].join('\n'));
  const publish='        usedEnvelope = accelerated';
  once(publish,[
    '        if let bins = programs.envelope?.bins, bins.atlas != nil {',
    '            bins.phase = accelerated ? PackedAtlasCode.Key(args) : nil',
    '        }',
    publish
  ].join('\n'));
  once('    static var pipelines: [String] = []',[
    '    static var pipelines: [String] = []',
    '    static var builds=0, uses=0'
  ].join('\n'));
  const report='        result["selected"] = ScreenLog.draws';
  once(report,[report,
    '        result["builds"] = ScreenLog.builds',
    '        result["uses"] = ScreenLog.uses'
  ].join('\n'));
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"builds":ScreenLog.builds,"uses":ScreenLog.uses');
  const slotTexture='    let bounded, mirrored: MTLSamplerState';
  once(slotTexture,slotTexture+'\n    let proof: MTLTexture?');
  const initialize='        field = try kernel("bakeField")';
  once(initialize,[
    '        if ["proof","selective"].contains(ScreenLog.mode) {',
    '            guard let image=BoundaryProof.prepare(noise,device:device) else { Probe.fail("Missing proof table.") }',
    '            proof = image',
    '        } else { proof = nil }',
    initialize
  ].join('\n'));
  const bind='            render.setFragmentBuffer(ranges,offset:0,index:1)';
  once(bind,[bind,
    '            if let proof = programs.proof { render.setFragmentTexture(proof,index:BoundaryProof.textureIndex) }'
  ].join('\n'));
  diagnosticCompile(once);
}

// One additional SIMD group for each original 16×16 tile. The base
// dispatch must have neither a mask pipeline nor a support buffer.
export function signal(once) {
  once('final class EnvelopePrograms {',[
    'final class EnvelopePrograms {',
    '    let localMask: LocalRayMask?'
  ].join('\n'));
  once('        support = try pipe("envelopeSupport")',[
    '        localMask = ScreenLog.mode == "base" ? nil : try LocalRayMask(lib)',
    '        support = try pipe("envelopeSupport")'
  ].join('\n'));
  const after='        let render = try encoder(command,target)\n        render.label = "Trace + construction"';
  once(after,[
    '        var mask: MTLBuffer?',
    '        if let ranges, let bins = programs.envelope?.bins, let local = bins.localMask {',
    '            mask = try local.encode(command,args,noise:cells,table:bins.table,ranges:ranges)',
    '            ScreenLog.maskDispatches += 1',
    '        }',
    after
  ].join('\n'));
  const bind='            render.setFragmentBuffer(ranges,offset:0,index:1)';
  once(bind,[
    '            if let mask, SignalStudy.trimmed(ScreenLog.mode) {',
    '                render.setFragmentBuffer(mask,offset:0,index:1)',
    '            } else {',
    '                render.setFragmentBuffer(ranges,offset:0,index:1)',
    '                if let mask { render.setFragmentBuffer(mask,offset:0,index:2) }',
    '            }'
  ].join('\n'));
  once('    static var pipelines: [String] = []',[
    '    static var pipelines: [String] = []',
    '    static var maskDispatches=0',
    '    static var endpointDigest=""'
  ].join('\n'));
  const report='        result["selected"] = ScreenLog.draws';
  once(report,[report,
    '        result["masks"] = ScreenLog.maskDispatches',
    '        result["endpoints"] = ScreenLog.endpointDigest'
  ].join('\n'));
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"masks":ScreenLog.maskDispatches,"endpoints":ScreenLog.endpointDigest');
  diagnosticCompile(once);
}
