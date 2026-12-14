// Each timing process compiles one entry pipeline. Pixel comparison
// processes compile the base and the candidate separately. Do not alter
// the bake, lens, generic or fallback programs.
export function filters(once) {
  once('        return ranges\n    }\n}\n\nprivate final class LocalRayFilter',
       '        Probe.fail("Missing Entry prepass.")\n    }\n}\n\nprivate final class LocalRayFilter');
  once('              let lib = try? device.makeLibrary(source:code,options:options),',
       '              let lib = try? FilterStudy.make(device,code,options),');
  const counts='    static var pipelines: [String] = []';
  once(counts,counts+'\n    static var levels: [String] = []');
  const report='        result["selected"] = ScreenLog.draws';
  once(report,report+'\n        result["levels"] = ScreenLog.levels');
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"levels":ScreenLog.levels');
}
