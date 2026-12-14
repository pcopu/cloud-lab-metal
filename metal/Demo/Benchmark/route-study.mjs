// Screen optional host-side eligibility only. No shader, sampler, scene,
// camera, clock or resolution substitution. The schedule is separate from
// both the Sun and the Home/Guide benchmarks.
export function attachRoutes(once) {
  once('    static let expanded = CommandLine.arguments.last == "front"',
       '    static let expanded = true\n    static let routes = CommandLine.arguments.last == "routes"');
  once('["base","front"].contains(CommandLine.arguments[2])',
       '["front","routes"].contains(CommandLine.arguments[2])');
  once('Expected audit|timing base|front','Expected audit|timing front|routes');
  once('"mode":expanded ? "front" : "base"','"mode":routes ? "routes" : "front"');
  once('frames = FamilyStudy.steps()', 'frames = RouteSequence.steps()');
  once('let home = plan.frames[family*28]', 'let home = plan.frames[(family+6)*16]');
  once('abs(arg(.seconds).x) <= 90,', 'abs(arg(.seconds).x) <= (Probe.routes ? 1000 : 90),');
  once('let span = arg(.span), origin = arg(.origin), eye = arg(.eye), flow = arg(.flow)',
       'let limit: Float = Probe.routes ? 2 : 1\n        let span = arg(.span), origin = arg(.origin), eye = arg(.eye), flow = arg(.flow)');
  for(const component of 'xyz'){
    once('abs(flow.'+component+') <= 1','abs(flow.'+component+') <= limit');
  }
  once('            add("long",moving,99.0 / scene.wind)',`
            scene.wind = 1
            scene.shear = 2
            scene.swirl = -2
            scene.lift = 2
            add("flow-edge",moving,90)
            add("phase-edge",moving,-1000)
            add("phase-out",moving,1000.01)
            scene.swirl = -2.01
            add("rate-out",moving,10)
            scene.swirl = 0
            scene.shear = 0
            scene.lift = 0`);
  once('private enum FamilyStudy {', `
private enum RouteSequence {
    static func steps() -> [Step] {
        // Sample the demo itself at fixed elapsed times. The first four
        // draws after each family switch are not part of the warm sample.
        let presets = Playback.routes
        let homes = Playback.families
        precondition(presets.count == 6 && homes.count == 8)
        var result = [Step]()
        for index in 0..<14 {
            let viewer = Playback(width:1120,height:680,scale:2,reducedMotion:false)
            let authored = index < 6
            if authored { viewer.selectRoute(presets[index]) }
            else { viewer.selectCloud(homes[index-6]) }
            let stops = authored
                ? [0,1,2,3,5,10,20,39,51,80,110,160,240,360,540,600]
                : [0,1,2,3,540,560,570,600,900,1050,1800,2400,3600,4800,6000,6500]
            var cursor = 0
            for tick in 0...stops.last! {
                viewer.tick(milliseconds:Double(tick)*100)
                if tick != stops[cursor] { continue }
                precondition(viewer.options.quality == 0 && !viewer.options.accumulate)
                result.append(Step(scene:viewer.state,camera:viewer.camera.view,time:viewer.flight.time))
                cursor += 1
            }
            precondition(cursor == stops.count)
        }
        return result
    }
}

private enum FamilyStudy {`);
}
