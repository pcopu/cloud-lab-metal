import { filters } from './filter-stage.mjs';
import { shafts } from './shaft-stage.mjs';
import { voxels } from './voxel-stage.mjs';
// Candidate screening only: keep original timing, readback and eligibility.
// No active study code or unused pipelines are compiled into the demo.
import { tiers } from './tiers-stage.mjs';
import { reuse } from './share-stage.mjs';
import { tiles,grid,occupied,atlas,signal } from './tile-stage.mjs';

export function screen(read, engine, save, mode) {
  const audit=mode==='--audit';
  if(audit) mode='--boost';
  let code=engine+'\n'+read('CloudLabMetal/TraceEnvelope.swift')+'\n'+
    read('Demo/Benchmark/Probe.swift')+'\n'+read('Demo/Benchmark/MarchStudy.swift');
  function once(from,to) {
    if(code.split(from).length!==2) throw Error('Study source changed: '+from);
    code=code.replace(from,()=>to);
  }
  const baseline = ['--atlas','--phase','--signal','--boost','--tiers','--voxels','--shafts','--filters'].includes(mode) ? 'SaturatedEnvelope' : 'TraceEnvelope';
  once('let code = '+baseline+'.source(flight,digest:digest),',
       'let envelope = '+baseline+'.source(flight,digest:digest),\n              let code = ScreenLog.compileInput(envelope),');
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
  const fusion = mode === '--fusion';
  if(mode === '--tiles' || fusion) {
    // Select an independent digest map while retaining the same acquisition
    // and image comparison code in both screens.
    code = code.replaceAll('MarchStudy.stamps',fusion?'FusionStudy.stamps':'TileStudy.stamps')
      .replaceAll('MarchStudy.adjusted',fusion?'FusionStudy.adjusted':'TileStudy.adjusted');
    tiles(once,fusion);
    for (const file of ['AnalyticEnvelope','TileTrace','TileTracePass','TileStudy'])
      code+='\n'+read('Demo/Benchmark/'+file+'.swift');
  }
  if(fusion) {
    for (const file of ['StepLadder','StepLadderBuffer','FusionStudy'])
      code+='\n'+read('Demo/Benchmark/'+file+'.swift');
  }
  if(mode === '--grid') {
    code = code.replaceAll('MarchStudy.stamps','GridStudy.stamps')
      .replaceAll('MarchStudy.adjusted','GridStudy.adjusted');
    grid(once);
    code+='\n'+read('Demo/Benchmark/GridStudy.swift');
  }
  if(mode === '--bounds') {
    code = code.replaceAll('MarchStudy.stamps','BoundStudy.stamps')
      .replaceAll('MarchStudy.adjusted','BoundStudy.adjusted');
    occupied(once);
    // Complete the replacement before extending the string further.
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/SupportEnvelope.swift')
      +'\n'+read('Demo/Benchmark/BoundStudy.swift');
  }
  if(mode === '--flow') {
    code = code.replaceAll('MarchStudy.stamps','FlowStudy.stamps')
      .replaceAll('MarchStudy.adjusted','FlowStudy.adjusted');
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/FlowStudy.swift');
  }
  if(mode === '--atlas') {
    code = code.replaceAll('MarchStudy.stamps','AtlasStudy.stamps')
      .replaceAll('MarchStudy.adjusted','AtlasStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    atlas(once);
    const cells = reuse(read,once);
    code+='\n'+cells;
    for (const file of ['PackedAtlas','BoundaryProof','AtlasStudy'])
      code+='\n'+read('Demo/Benchmark/'+file+'.swift');
  }
  if(mode === '--phase') {
    code = code.replaceAll('MarchStudy.stamps','PhaseStudy.stamps')
      .replaceAll('MarchStudy.adjusted','PhaseStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/PhaseStudy.swift');
  }
  if(mode === '--signal') {
    code = code.replaceAll('MarchStudy.stamps','SignalStudy.stamps')
      .replaceAll('MarchStudy.adjusted','SignalStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    signal(once);
    const cells = reuse(read,once);
    code+='\n'+read('Demo/Benchmark/LocalRayMask.swift');
    code+='\n'+cells+'\n'+read('Demo/Benchmark/SignalStudy.swift');
  }
  if(mode === '--tiers') {
    code = code.replaceAll('MarchStudy.stamps','TierStudy.stamps')
      .replaceAll('MarchStudy.adjusted','TierStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    tiers(once);
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/ChannelTiers.swift');
  }
  if(mode === '--filters') {
    code = code.replaceAll('MarchStudy.stamps','FilterStudy.stamps')
      .replaceAll('MarchStudy.adjusted','FilterStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    filters(once);
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/FilterStudy.swift');
  }
  if(mode === '--shafts') {
    code = code.replaceAll('MarchStudy.stamps','ShaftStudy.stamps')
      .replaceAll('MarchStudy.adjusted','ShaftStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    shafts(once);
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/ClearShafts.swift');
  }
  if(mode === '--voxels') {
    code = code.replaceAll('MarchStudy.stamps','VolumeStudy.stamps')
      .replaceAll('MarchStudy.adjusted','VolumeStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    voxels(once);
    const cells = reuse(read,once);
    code+='\n'+cells+'\n'+read('Demo/Benchmark/EntryInterior.swift')+'\n'+read('Demo/Benchmark/VolumeStudy.swift');
  }
  if(mode === '--boost') {
    code = code.replaceAll('MarchStudy.stamps','BoostStudy.stamps')
      .replaceAll('MarchStudy.adjusted','BoostStudy.adjusted');
    once('guard Probe.digest(Data(s.utf8)) == TraceEnvelope.output,',
         'guard Probe.digest(Data(s.utf8)) == SaturatedEnvelope.output,');
    signal(once);
    once('ScreenLog.mode == "base" ? nil : try LocalRayMask(lib)',
         'BoostStudy.mask(ScreenLog.mode) ? try LocalRayMask(lib) : nil');
    once('SignalStudy.trimmed(ScreenLog.mode)','BoostStudy.trimmed(ScreenLog.mode)');
    const cells = reuse(read,once);
    code+='\n'+cells;
    for(const f of ['LocalRayMask','SignalStudy','PhaseStudy','BoostStudy'])
      code+='\n'+read('Demo/Benchmark/'+f+'.swift');
  }
  if(audit) {
    // Candidate isolation, not a speed run. The control gets only the
    // original single-step shader. Compare every active and fallback draw.
    code+='\n'+read('Demo/Benchmark/EngineSweep.swift');
    once('let code = FlightTrace.source(source,digest:digest),',
         'let code = FlightTrace.source(source,digest:digest),\n              Probe.digest(Data(code.utf8)) == TraceEnvelope.input,');
    once('envelope = !supported || flightTrace == nil ? nil : Self.makeEnvelope(source,device,options)',[
      'let enable = Probe.specializing',
      '        envelope = supported && enable && flightTrace != nil ? Self.makeEnvelope(source,device,options) : nil',
      '        guard flightTrace != nil, enable == (envelope != nil) else { Probe.fail("Missing comparison pipeline.") }',
      '        if !enable { ScreenLog.pipelines.append(TraceEnvelope.input) }'
    ].join('\n'));
    once('guard accelerated else { Probe.fail("Unexpected fallback during study.") }\n        ScreenLog.draws += 1',
         'if accelerated { ScreenLog.draws += 1 }');
    once('guard CommandLine.arguments.count >= 2, CommandLine.arguments.count == (Probe.variant == "pixels" ? 3 : 2) else { Probe.fail("Choose web, a study mode or pixels <mode>.") }',
         'guard CommandLine.arguments.count == 3, Probe.variant == "regress", BoostStudy.stamps[CommandLine.arguments[2]] != nil else { Probe.fail("Choose regress <study>.") }');
    once('        if Probe.variant == "pixels" {\n            guard CommandLine.arguments.count == 3',
         '        if Probe.variant == "regress" {\n            guard CommandLine.arguments.count == 3');
    once('case "pixels": try Probe.compare(device)','case "regress": try EngineSweep.run(device)');
    once('"pipelines":FlightTrial.pipelines,"records":rows]',[
      '"pipelines":ScreenLog.pipelines,"records":rows,"arm":ScreenLog.mode,',
      '            "masks":ScreenLog.maskDispatches,"endpoints":ScreenLog.endpointDigest,"selected":ScreenLog.draws]'
    ].join('\n'));
  }
  save('Timing.swift',code);
  save('Web.js',read('Demo/Benchmark/Web.js'));
}
