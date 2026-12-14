// Inject the optional compute prepass only into its standalone trial, using
// the exact specialized MSL library that supplies the tested trace program.
// All timing modes compile the ordinary production engine from source.
export function attachEnvelope(once) {
  once('private let flightTrace: MTLRenderPipelineState?',
       'private let flightTrace: MTLRenderPipelineState?\n    let envelope: EnvelopePrograms?');
  once('flightTrace = Self.makeFlightTrace(source,device,options)',
       'var extra: EnvelopePrograms?\n        flightTrace = Self.makeFlightTrace(source,device,options,&extra)\n        envelope = extra');
  once('_ options: MTLCompileOptions) -> MTLRenderPipelineState?',
       '_ options: MTLCompileOptions, _ extra: inout EnvelopePrograms?) -> MTLRenderPipelineState?');
  once('let specialized = try? device.makeLibrary(source:code,options:options) else { return nil }\n        return try? render(specialized,"traceFrame")',
       ['!code.isEmpty else { Probe.fail("No specialized trace.") }',
        '        do {',
        '            let specialized = try device.makeLibrary(source:code,options:options)',
        '            if FlightTrial.useAlternative { extra = try EnvelopePrograms(specialized) }',
        '            return try render(specialized,"traceFrame")',
        '        } catch { Probe.fail(error.localizedDescription) }'].join('\n'));
  once('let target = images[frame.writeIndex]\n        let render = try encoder(command,target)',
       ['let target = images[frame.writeIndex]',
        '        let ranges = try programs.envelope?.encode(on:command,args:args,field:field,rebuild:frame.fieldDirty)',
        '        if programs.envelope != nil && ranges == nil { Probe.fail("Draw outside envelope bounds.") }',
        '        let render = try encoder(command,target)',
        '        if let ranges { render.setFragmentBuffer(ranges,offset:0,index:1) }'].join('\n'));
}
