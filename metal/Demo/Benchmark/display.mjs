// Keep the real scheduler and backpressure of each app version. The only
// substituted input is a fixed sequence of poses shared by the WebGL client.
function observed(sky, old) {
  const replace = (pattern,patch) => {
    if(sky.split(pattern).length !== 2) throw Error('Unknown client source: '+pattern);
    sky = sky.replace(pattern,patch);
  };
  if (old) {
    sky = sky.replace(/enum DemoError: LocalizedError \{[\s\S]*?\n\}\n/,'')
       .replace(/\bPlayback\b/g,'OriginalPlayback').replace(/\bSky\b/g,'OriginalSky');
  }
  replace('        guard invalid, permits.wait(timeout:.now()) == .success else { return }',
    '        guard Cadence.shared.canDraw else { return }\n'+
    '        let from = Probe.clock()\n'+
    '        guard invalid, permits.wait(timeout:.now()) == .success else { Cadence.shared.skip(); return }');
  replace('            try renderer.draw(session.state, camera:session.camera.view, time:session.flight.time,\n'+
          '                              options:session.options, into:drawable.texture)',
    '            let f = Cadence.shared.begin(drawable,from:from)\n'+
    '            try renderer.draw(f.scene,camera:f.camera,time:f.time,\n'+
    '                              options:session.options,into:drawable.texture)');
  replace('            invalid = false',
          '            Cadence.shared.submit(renderer.resources?.last)\n            invalid = false');
  return sky;
}

export function visible(read, engine, save, baseline) {
  const old = name => baseline('Demo/Sources/'+name+'.swift');
  const probe = read('Demo/Benchmark/Probe.swift').split('@main\nprivate struct Run {')[0]
    .replace('try Probe.finish(report)','try Cadence.shared.report(report)');
  const source = [engine,probe,
    read('Demo/Benchmark/Screen.swift'),
    old('Playback').replace(/\bPlayback\b/g,'OriginalPlayback'),observed(old('Sky'),true),
    read('Demo/Sources/Playback.swift'),observed(read('Demo/Sources/Sky.swift'),false),
    read('Demo/Benchmark/Visible.swift')].join('\n').replace(/^import CloudLab(?:Metal|Flight)[ \t]*$/gm,'');
  save('Timing.swift',source);
  save('Visible.js',read('Demo/Benchmark/Visible.js'));
}
