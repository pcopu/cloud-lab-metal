// An optional test executable only. Leave the six-family source capsule
// byte-stable so earlier Apple GPU measurements remain reproducible.
export function attachDecks(once) {
  once('rebuild: Bool, expand: Bool)',
       'rebuild: Bool, expand: Bool, decks: MTLComputePipelineState?)');
  once('expand:Probe.expanded && pipeline != nil)',
       'expand:Probe.expanded && pipeline != nil,decks:programs.deckTiles)');
  once('(expand ? MovingEnvelope.padding(args) : nil)',
       '(expand ? MovingEnvelope.padding(args,decks:decks != nil) : nil)');
  once('        c.setComputePipelineState(tiles)',
`        let kind = args[Slot.kind.rawValue].x
        if kind == 5 || kind == 7 {
            guard let decks else { c.endEncoding(); throw CloudError("Missing deck pipeline") }
            c.setComputePipelineState(decks)
        } else { c.setComputePipelineState(tiles) }`);
  once(`static func padding(_ args: [SIMD4<Float>]) -> SIMD4<Float>? {
        func arg(_ key: Slot)`,
`static func padding(_ args: [SIMD4<Float>], decks: Bool = false) -> SIMD4<Float>? {
        func arg(_ key: Slot)`);
  once('[0,1,2,3,4,6].contains(k),',
       '[0,1,2,3,4,6].contains(k) || (decks && (k == 5 || k == 7)),');
  once('        // Every intersected point lies in this ball.',
`        if k == 5 || k == 7 {
            guard abs(eye.x) <= 90, abs(eye.y) <= 90, abs(eye.z) <= 90 else { return nil }
            return SIMD4(0,0,0,Float(24*tan(Double(fov)*0.5)/Double(h)+0.005))
        }

        // Every intersected point lies in this ball.`);

  once('    let otherFlight: MTLRenderPipelineState?',
`    let otherFlight: MTLRenderPipelineState?
    let deckTiles: MTLComputePipelineState?`);
  once(`            otherFlight = try? Self.render(shared,"traceFrame")
        } else { otherFlight = nil }`,
`            otherFlight = try? Self.render(shared,"traceFrame")
            if Probe.decks,
               let enlarged = DeckRanges.program(code),
               Probe.digest(Data(enlarged.utf8)) == DeckRanges.output,
               let extra = try? device.makeLibrary(source:enlarged,options:options),
               let fn = extra.makeFunction(name:"deckTile"),
               let pipeline = try? device.makeComputePipelineState(function:fn),
               pipeline.threadExecutionWidth == 32, pipeline.maxTotalThreadsPerThreadgroup >= 32 {
                deckTiles = pipeline
            } else { deckTiles = nil }
        } else { otherFlight = nil; deckTiles = nil }`);

  once('static let expanded = CommandLine.arguments.last == "front"',
`static let decks = CommandLine.arguments.last == "decks"
    static let expanded = decks || CommandLine.arguments.last == "front"`);
  once('MovingEnvelope.padding(args) != nil','MovingEnvelope.padding(args,decks:decks) != nil');
  once('"mode":expanded ? "front" : "base"',
       '"mode":decks ? "decks" : (expanded ? "front" : "base")');
  once('"program":expanded ? MovingEnvelope.output : FlightTrace.pin',
       '"program":decks ? DeckRanges.output : (expanded ? MovingEnvelope.output : FlightTrace.pin)');
  once('(r.programs.otherFlight != nil) == expanded else',
       '(r.programs.otherFlight != nil) == expanded, (r.programs.deckTiles != nil) == decks else');
  once('["base","front"]','["base","front","decks"]');
  once('audit|timing base|front','audit|timing base|front|decks');
}
