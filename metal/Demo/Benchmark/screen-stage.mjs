// Candidate screening only: keep original timing, readback and eligibility.
// No active study code or unused pipelines are compiled into the demo.
export function screen(read, engine, save) {
  let code=engine+'\n'+read('CloudLabMetal/TraceEnvelope.swift')+'\n'+
    read('Demo/Benchmark/Probe.swift')+'\n'+read('Demo/Benchmark/MarchStudy.swift');
  function once(from,to) {
    if(code.split(from).length!==2) throw Error('Study source changed: '+from);
    code=code.replace(from,()=>to);
  }
  once('let code = TraceEnvelope.source(flight,digest:digest),',
       'let envelope = TraceEnvelope.source(flight,digest:digest),\n              let code = ScreenLog.compileInput(envelope),');
  once('        usedEnvelope = accelerated',[
    '        guard accelerated else { Probe.fail("Unexpected fallback during study.") }',
    '        ScreenLog.draws += 1',
    '        usedEnvelope = accelerated'
  ].join('\n'));
  once('var result = report',[
    'ScreenLog.validate()','        var result = report',
    '        result["selected"] = ScreenLog.draws',
    '        result["pipelines"] = ScreenLog.pipelines'
  ].join('\n'));
  once('print(String(decoding:try JSONSerialization.data(withJSONObject:["plan":digest(try encode()),',
       'ScreenLog.validate()\n        print(String(decoding:try JSONSerialization.data(withJSONObject:["plan":digest(try encode()),"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,');
  once('case "metal","special": try Probe.metal(device)',
       'case let mode where MarchStudy.stamps[mode] != nil: try Probe.metal(device)');
  once('guard CommandLine.arguments.count == 2 else',
       'guard CommandLine.arguments.count >= 2, CommandLine.arguments.count == (Probe.variant == "pixels" ? 3 : 2) else');
  once('Choose web, metal, special or pixels.','Choose web, a study mode or pixels <mode>.');
  save('Timing.swift',code);
  save('Web.js',read('Demo/Benchmark/Web.js'));
}
