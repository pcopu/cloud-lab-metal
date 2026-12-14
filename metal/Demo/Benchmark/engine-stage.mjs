// Instrument the current library. The sole control intervention is withholding
// the optional pipeline from its instance. No alternate shader is substituted.
export function observeEngine(once) {
  once('let code = FlightTrace.source(source,digest:digest),',
       'let code = FlightTrace.source(source,digest:digest),\n              Probe.digest(Data(code.utf8)) == TraceEnvelope.input,');
  once('let code = SaturatedEnvelope.source(flight,digest:digest),',
       'let code = SaturatedEnvelope.source(flight,digest:digest),\n              Probe.digest(Data(code.utf8)) == SaturatedEnvelope.output,');
  once('envelope = !supported || flightTrace == nil ? nil : Self.makeEnvelope(source,device,options)',[
    'let enable = Probe.variant == "regress" ? Probe.specializing : FlightTrial.useAlternative',
    '        envelope = supported && enable && flightTrace != nil ? Self.makeEnvelope(source,device,options) : nil',
    '        guard flightTrace != nil, enable == (envelope != nil) else { Probe.fail("Missing requested engine pipeline.") }',
    '        FlightTrial.pipelines.append(enable ? SaturatedEnvelope.output : TraceEnvelope.input)'
  ].join('\n'));
  once('        } else { otherFlight = nil }',[
    '        } else { otherFlight = nil }',
    '        guard enable == (otherFlight != nil) else { Probe.fail("Moving pipeline unavailable.") }'
  ].join('\n'));
  once('        usedEnvelope = accelerated',[
    '        usedEnvelope = accelerated',
    '        if Probe.variant != "regress" {',
    '            guard accelerated == (programs.envelope != nil), FlightTrace.matches(args)',
    '            else { Probe.fail("Unexpected engine fallback.") }',
    '            FlightTrial.selected += 1',
    '        }'
  ].join('\n'));
  once('case "pixels": try Probe.compare(device)',
       'case "pixels": try Probe.compare(device)\n                case "regress": try EngineSweep.run(device,moving:MovingEnvelope.output)');
}
