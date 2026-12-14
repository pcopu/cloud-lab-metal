// Keep every volume and mip as a control. Red-only copies refresh only on
// the dirty generation of their own source, in this same command buffer.
export function tiers(once) {
  const member='    private let filter: LocalRayFilter?';
  once(member,member+'\n    let fieldRed, lightRed: RedTier?');
  const init='        filter = try? LocalRayFilter(lib)';
  once(init,[init,
    '        let arm = TierStudy.arm(ScreenLog.mode)',
    '        fieldRed = arm?.field == true ? try RedTier(lib,field:true) : nil',
    '        lightRed = arm?.light == true ? try RedTier(lib,field:false) : nil'
  ].join('\n'));
  once('        return ranges\n    }\n}\n\nprivate final class LocalRayFilter',
       '        Probe.fail("Missing Entry prepass.")\n    }\n}\n\nprivate final class LocalRayFilter');
  const before='        let render = try encoder(command,target)';
  once(before,[
    '        if ranges != nil, let bins = programs.envelope?.bins {',
    '            try bins.fieldRed?.encode(command,field,dirty:frame.fieldDirty)',
    '            try bins.lightRed?.encode(command,light,dirty:frame.lightDirty)',
    '        }',before
  ].join('\n'));
  const slot='            render.setFragmentBuffer(ranges,offset:0,index:1)';
  once(slot,[slot,
    '            envelope.bins.fieldRed?.bind(render)',
    '            envelope.bins.lightRed?.bind(render)'
  ].join('\n'));
  const publish='        usedEnvelope = accelerated';
  once(publish,[
    '        programs.envelope?.bins.fieldRed?.commit(used:accelerated,dirty:frame.fieldDirty)',
    '        programs.envelope?.bins.lightRed?.commit(used:accelerated,dirty:frame.lightDirty)',
    publish
  ].join('\n'));
  const counts='    static var pipelines: [String] = []';
  once(counts,counts+'\n    static var copies=[0,0], binds=[0,0]');
  const report='        result["selected"] = ScreenLog.draws';
  once(report,[report,
    '        result["copies"] = ScreenLog.copies',
    '        result["binds"] = ScreenLog.binds'
  ].join('\n'));
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"copies":ScreenLog.copies,"binds":ScreenLog.binds');
}
