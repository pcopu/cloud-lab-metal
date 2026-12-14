// Production remains untouched. Only the non-repeating dynamic program can
// consume nonzero quality or history. Its pre-erosion rejection happens
// before quality-specific detail: R <= 82/255 is below the worst skirt at
// erosion 1.45. The tile pass includes the true subpixel in its center ray.
// Keep the shader, 1024-iteration limit, jitter, sample spacing and blending.
export function attachFine(code,read) {
  function once(from,to) {
    if (code.split(from).length !== 2) throw Error('Stream source changed: '+from);
    code = code.replace(from,()=>to);
  }
  function section(start,end,replacement) {
    const i=code.indexOf(start),j=code.indexOf(end,i+start.length);
    if (i<0 || j<=i) throw Error('Missing sweep section: '+start);
    once(code.slice(i,j),replacement);
  }

  section('private struct Plan: Codable','private enum Probe {','');
  once('    static let plan = Plan()\n','');
  section('    static func encode() throws -> Data','    static func fail(_ reason: String)','');
  const playback=read('Demo/Sources/Playback.swift').replace(/^import CloudLab(Metal|Flight)[ \t]*$/gm,'');
  section('private enum EngineSweep {','// Timing-only opt-in.',
          playback+'\n'+read('Demo/Benchmark/FineSweep.swift')+'\n');
  once('let stream = EngineSweep.draws(moving:true)','let stream = EngineSweep.draws()');
  once('Probe.digest(try Probe.encode())','Probe.digest(EngineSweep.request(stream))');
  once('stream.count == 193','stream.count == 170');
  once('d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b',
       '3f806751888461a4676a09b0027e980b6525566ad786fd7c6e3151d6319c2b36');
  once('arg(.quality).x.bitPattern == 0, arg(.diagnostic).x.bitPattern == 0,\n'+
       '              arg(.blend).x.bitPattern == 0, (0...1.45).contains(arg(.erosion).x),',
       '[Float(0),1,2].contains(arg(.quality).x), arg(.diagnostic).x.bitPattern == 0,\n'+
       '              (0...1).contains(arg(.blend).x), (0...1.45).contains(arg(.erosion).x),');
  once('k != 0 || FlightTrace.matches(args)',
       'k != 0 || FlightTrace.matches(args) || arg(.quality).x > 0 || arg(.blend).x > 0');
  return code;
}
