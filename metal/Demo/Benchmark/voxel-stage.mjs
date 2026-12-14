// Keep the per-renderer layout immutable. In a comparison the two
// renderers coexist, so using a global arm flag during a draw is wrong.
export function voxels(once) {
  const member='    private let filter: LocalRayFilter?';
  once(member,member+'\n    private let side, height: Int');
  const init='        filter = try? LocalRayFilter(lib)';
  once(init,[
    '        let full = VolumeStudy.full(ScreenLog.mode)',
    '        side = full ? 161 : 81',
    '        height = full ? 113 : 57',init
  ].join('\n'));
  once('length:(81*57*81+6)*4','length:(side*height*side+6)*4');
  once('[(x,57,81),(y,81,81),(z,81,57)]','[(x,height,side),(y,side,side),(z,side,height)]');
  once('        return ranges\n    }\n}\n\nprivate final class LocalRayFilter',
       '        Probe.fail("Entry prepass unavailable.")\n    }\n}\n\nprivate final class LocalRayFilter');
  const filter='private final class LocalRayFilter {';
  once(filter,filter+'\n    private let steps: [Float]');
  const pipeline='        build = try lib.device.makeComputePipelineState(function:required(lib.makeFunction(name:"buildLocalRayMask"),"local ray mask"))';
  once(pipeline,[
    '        steps = VolumeStudy.dual(ScreenLog.mode) ? RayWindow.single : RayWindow.endpoints',
    '        ScreenLog.endpoints.append(Probe.digest(steps.withUnsafeBytes { Data($0) }))',pipeline
  ].join('\n'));
  once('        let steps = RayWindow.endpoints\n','');
  once('    static let endpoints: [Float] = {',[
    '    static let endpoints = stride(from:0,to:single.count,by:2).map { single[$0] }',
    '    static let single: [Float] = {'
  ].join('\n'));
  once('        for i in 1...256 {\n            let q = min(1,max(0,t/0.72))',
       '        for _ in 1...256 {\n            let q = min(1,max(0,t/0.72))');
  once('            if i % 2 == 0 { points.append(Float(t)) }','            points.append(Float(t))');
  const table='        table = try required(lib.device.makeBuffer(length:(side*height*side+6)*4,options:.storageModePrivate),"field prefix")';
  once(table,table+'\n        ScreenLog.tableBytes.append(table.length)');
  const counts='    static var pipelines: [String] = []';
  once(counts,counts+'\n    static var endpoints:[String]=[], tableBytes:[Int]=[]');
  const report='        result["selected"] = ScreenLog.draws';
  once(report,[report,
    '        result["tableBytes"] = ScreenLog.tableBytes',
    '        result["endpoints"] = ScreenLog.endpoints'
  ].join('\n'));
  once('"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines',
       '"selected":ScreenLog.draws,"pipelines":ScreenLog.pipelines,"tableBytes":ScreenLog.tableBytes,"endpoints":ScreenLog.endpoints');
}
