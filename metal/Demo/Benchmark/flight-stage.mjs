// Use production dispatch only. The adapter records which pipelines were
// created and how many draws actually selected them, including warmup.
import { reuse } from './share-stage.mjs';
import { observeEngine } from './engine-stage.mjs';
import { attachEnvelope } from './volume-stage.mjs';

export function flightTrial(read, engine, save, candidate) {
  const name = {pair:'PairTrace',envelope:'TraceEnvelope',near:'NearEnvelope',engine:'SaturatedEnvelope'}[candidate];
  if (!name) throw Error('Unknown candidate');
  let code = engine + '\n' + read('Demo/Benchmark/Probe.swift');
  const once = (a,b)=>{
    if(code.split(a).length!==2) throw Error('Flight source changed: '+a);
    code=code.replace(a,()=>b);
  };
  if (candidate === 'engine') {
    observeEngine(once);
  } else {
    if (candidate !== 'pair') attachEnvelope(once);
    once('let code = FlightTrace.source(source,digest:digest)',
         'let code = FlightTrial.specialize(source,digest:digest)');
    once('if let flightTrace, FlightTrace.matches(args) { return flightTrace }',
         'if let flightTrace, FlightTrace.matches(args) { FlightTrial.selected += 1; return flightTrace }');
  }
  once('var result = report',[
    'FlightTrial.validate()','        var result = report',
    '        result["selected"] = FlightTrial.selected',
    '        result["pipelines"] = FlightTrial.pipelines'
  ].join('\n'));
  once('print(String(decoding:try JSONSerialization.data(withJSONObject:["plan":digest(try encode()),',
       'FlightTrial.validate()\n        print(String(decoding:try JSONSerialization.data(withJSONObject:["plan":digest(try encode()),"selected":FlightTrial.selected,"pipelines":FlightTrial.pipelines,');
  once('if Probe.variant == "web" {','if ["web","batch-web"].contains(Probe.variant) {');
  once('try browser.run(reference,cells,js)', 'try browser.run(reference,cells,js.replacingOccurrences(of:"/*BATCH*/false",with:Probe.variant == "batch-web" ? "true" : "false"))');
  once('case "metal","special": try Probe.metal(device)',
       'case "auto","'+candidate+'": try Probe.metal(device)\n                case "batch-auto","batch-'+candidate+'": try FlightTrial.batch(device)');
  once('Choose web, metal, special or pixels.','Choose web, auto, '+candidate+' or pixels. Use batch- prefix except on pixels.');
  const aliases='private typealias Alternative = '+name+'\nprivate let alternativeName = "'+candidate+'"';
  const sources = candidate === 'pair' ? [read('Demo/Benchmark/PairTrace.swift')] :
    [read('CloudLabMetal/TraceEnvelope.swift')];
  if (candidate === 'near') sources.push(read('Demo/Benchmark/TraceEnvelope.swift'));
  if (candidate === 'engine') {
    // Losing the optional local refinement is safe at runtime, but a
    // benchmark of the refined shader must not credit the broad fallback.
    const fallback = '        return ranges\n    }\n}\n\nprivate final class LocalRayFilter';
    const endpoints = '        let steps = RayWindow.endpoints';
    if (sources[0].split(fallback).length!==2 || sources[0].split(endpoints).length!==2) {
      throw Error('Envelope refinement instrumentation drifted');
    }
    sources[0] = sources[0].replace(fallback,fallback.replace('return ranges',
      'if primary != nil { Probe.fail("Missing time-local envelope refinement.") }\n        return ranges')).replace(endpoints,
      endpoints+'\n        _ = LocalRayFilter.validatedSteps').replace(
      'private final class LocalRayFilter {', [
      'private final class LocalRayFilter {',
      '    static let validatedSteps: Void = {',
      '        let digest = Probe.digest(RayWindow.endpoints.withUnsafeBytes { Data($0) })',
      '        guard digest == "1065c22709b7b617e035baeb943976086e8e05e89f187a2f92e574adfb77f403"',
      '        else { Probe.fail("March endpoints changed.") }',
      '    }()'
    ].join('\n'));
    const cells = reuse(read,once);
    sources.push(read('Demo/Benchmark/EngineSweep.swift'),cells);
  }
  save('Timing.swift',[code,...sources,aliases,read('Demo/Benchmark/FlightTrial.swift')].join('\n'));
  save('Web.js',['if (/*BATCH*/false) {',read('Demo/Benchmark/Batch.js'),
                 '} else {',read('Demo/Benchmark/Web.js'),'}'].join('\n'));
}
