// Dirty light (not field) governs visibility. Test both prepass
// granularities under the same synchronous delivery and full march.
export function shafts(once) {
  const member='    private let filter: LocalRayFilter?';
  once(member,member+'\n    let shafts: ClearShaftPrograms?');
  const init='        filter = try? LocalRayFilter(lib)';
  once(init,[init,
    '        shafts = ScreenLog.mode == "base" ? nil : try ClearShaftPrograms(lib,paired:ScreenLog.mode == "paired")'
  ].join('\n'));
  once('        return ranges\n    }\n}\n\nprivate final class LocalRayFilter',
       '        Probe.fail("Missing Entry prepass.")\n    }\n}\n\nprivate final class LocalRayFilter');
  const before='        let render = try encoder(command,target)';
  once(before,[
    '        var shadow: MTLBuffer?',
    '        if ranges != nil, let shafts = programs.envelope?.bins.shafts {',
    '            shadow = try shafts.encode(command,args,light:light,cells:cells,dirty:frame.lightDirty)',
    '            guard shadow != nil else { Probe.fail("Shaft program not eligible.") }',
    '        }',before
  ].join('\n'));
  const slot='            render.setFragmentBuffer(ranges,offset:0,index:1)';
  once(slot,[slot,
    '            if let shadow {',
    '                render.setFragmentBuffer(shadow,offset:0,index:2)',
    '                ScreenLog.shafts += 1',
    '            }'
  ].join('\n'));
  const publish='        usedEnvelope = accelerated';
  once(publish,[
    '        programs.envelope?.bins.shafts?.commit(used:accelerated,dirty:frame.lightDirty)',
    publish
  ].join('\n'));
  const counts='    static var pipelines: [String] = []';
  once(counts,counts+'\n    static var shafts=0, rebuilds=0, tiles=0, groups=0');
  const report='        result["selected"] = ScreenLog.draws';
  once(report,[report,
    '        result["shafts"] = ScreenLog.shafts',
    '        result["rebuilds"] = ScreenLog.rebuilds',
    '        result["tiles"] = ScreenLog.tiles',
    '        result["groups"] = ScreenLog.groups'
  ].join('\n'));
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"shafts":ScreenLog.shafts,"rebuilds":ScreenLog.rebuilds,"tiles":ScreenLog.tiles,"groups":ScreenLog.groups');
}
