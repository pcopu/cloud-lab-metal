// Study the extra work of an expanded flight window and a tighter tile
// certificate independently. Use only the committed controller timeline.
// Zero changes to the ray integrator, surface formats or history samplers.
export function attachBend(once) {
  once('static let routes = CommandLine.arguments.last == "routes"',
`static let routes = CommandLine.arguments.last != "front"
    static let bend = CommandLine.arguments.last == "bend"`);
  once('["front","routes"].contains(CommandLine.arguments[2])',
       '["front","routes","bend"].contains(CommandLine.arguments[2])');
  once('Expected audit|timing front|routes','Expected audit|timing front|routes|bend');
  once('"mode":routes ? "routes" : "front"','"mode":CommandLine.arguments[2]');
  once('"program":expanded ? MovingEnvelope.output : FlightTrace.pin',
       '"program":bend ? BendRanges.output : MovingEnvelope.output');

  once('        if let ready { object["ready"] = ready }',`
        let executable = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
        let manifest = executable.deletingLastPathComponent().appendingPathComponent("SHA256SUMS")
        object["executable"] = digest(try Data(contentsOf:executable,options:.mappedIfSafe))
        object["manifest"] = digest(try Data(contentsOf:manifest))
        if let ready { object["ready"] = ready }`);

  // The ordinary arm keeps the shipping library. For the tighter arm append
  // a single compute kernel to that library, not a second set of programs.
  once('    let otherFlight: MTLRenderPipelineState?',
       '    let otherFlight: MTLRenderPipelineState?\n    let bendTiles: MTLComputePipelineState?');
  once(`           let shared = try? device.makeLibrary(source:code,options:options) {
            otherFlight = try? Self.render(shared,"traceFrame")
        } else { otherFlight = nil }`,
`           let chosen: String = Probe.bend ? BendRanges.program(code,digest:Probe.digest) : Optional(code),
           let shared = try? device.makeLibrary(source:chosen,options:options) {
            otherFlight = try? Self.render(shared,"traceFrame")
            if Probe.bend, let fn = shared.makeFunction(name:"bendTile"),
               let pipeline = try? device.makeComputePipelineState(function:fn),
               pipeline.threadExecutionWidth == 32, pipeline.maxTotalThreadsPerThreadgroup >= 32 {
                bendTiles = pipeline
            } else { bendTiles = nil }
        } else { otherFlight = nil; bendTiles = nil }`);
  once('(r.programs.otherFlight != nil) == expanded else',
       '(r.programs.otherFlight != nil) == expanded, (r.programs.bendTiles != nil) == bend else');
  once('rebuild: Bool, expand: Bool)',
       'rebuild: Bool, expand: Bool, bendTiles: MTLComputePipelineState?)');
  once('expand:Probe.expanded && pipeline != nil)',
       'expand:Probe.expanded && pipeline != nil,bendTiles:programs.bendTiles)');
  once('final class EnvelopePrograms {',
       'final class EnvelopePrograms {\n    private(set) var usedBend = false');
  once('        let primary = TraceEnvelope.padding(args)\n',
       '        usedBend = false\n        let primary = TraceEnvelope.padding(args)\n');
  once('        c.setComputePipelineState(tiles)',
`        if primary == nil, let bendTiles, BendRanges.select(args) {
            c.setComputePipelineState(bendTiles)
            usedBend = true
        } else { c.setComputePipelineState(tiles) }`);

  // Fence each proof frame and stream only 64 rows at a time. Timing below
  // keeps the one-pixel fence and does not execute the strip readback.
  once('        let items = draws()',
`        let items = draws()
        guard let width = items.map({ $0.size.x }).max() else { fail("Empty route.") }
        let staging = try required(device.makeBuffer(length:RouteReadback.lines*RouteReadback.pitch(width),
                                                       options:.storageModeShared),"route strip")`);
  once('                let captured = try renderer.capture(target,slices:false)',
       '                try renderer.waitForCompletion()');
  once(`                      let image = captured["final"], let history = captured["history"],
                      image.count == size.x*size.y*4, history.count == image.count`,
`                      r.history.count == 2, (0...1).contains(r.written),
                      target.width == size.x, target.height == size.y,
                      r.history[r.written].width == size.x, r.history[r.written].height == size.y`);
  once(`                row["final"] = digest(image)
                row["history"] = digest(history)`,
`                row["final"] = try RouteReadback.hash(target,r,staging,flip:true)
                row["history"] = try RouteReadback.hash(r.history[r.written],r,staging,flip:false)
                row["bend"] = r.programs.envelope?.bins.usedBend == true`);
  once('records.append(["submit":submit-from,"wall":end-from,',
       'records.append(["bend":renderer.resources?.programs.envelope?.bins.usedBend == true,\n                                "submit":submit-from,"wall":end-from,');
}
