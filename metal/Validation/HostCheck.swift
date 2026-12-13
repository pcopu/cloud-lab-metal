import CloudLabMetal
import CloudLabFlight
import Foundation

private struct Inputs: Decodable {
    let revision: String
    let families, lights, routes: [String]
    let seeds, aspects, times: [Double]
    let pixels: [[Double]]
}

private struct Geometry: Encodable {
    let filename: String
    let seed: UInt32
    let offset: Vector
}

private struct Projection: Encodable {
    let view: View
    let aims: [Aim]
}

private struct Observation: Encodable {
    let view: View
    let guided: Bool
    let elapsed: Double
    let mode: Camera.Mode
    let pristine: Bool
}

private struct Motion: Encodable {
    let state: Scene
    let observations: [Observation]
}

private struct PassageStep: Encodable {
    let count: Int
    let label: String
    let pixels: SIMD2<Int>
    let state: Scene
    let view: View
    let time: Double
    let quality: Int
    let accumulate: Bool

    static func record(_ reduced: Bool) -> [PassageStep] {
        let page = Passage(width:1920,height:1080,scale:2,reducedMotion:reduced)
        var history: [PassageStep] = []
        var draws = 0
        func snap(_ rendered: Bool = true) {
            if rendered { draws += 1 }
            history.append(PassageStep(count:draws,label:page.label,pixels:page.pixels,state:page.scene,
                                       view:page.camera.view,time:page.time,quality:page.quality,accumulate:page.accumulate))
        }
        snap()
        for now in [0.0,16,216,232] { snap(page.tick(milliseconds:now)) }
        page.toggle(); snap()
        for now in [315.0,347] { snap(page.tick(milliseconds:now)) }
        for (w,h,r) in [(390.0,844.0,3.0),(360,740,1),(965,615,1.5),(1920,1080,1)] {
            page.resize(width:w,height:h,scale:r); snap()
        }
        page.toggle(); snap()
        for now in [380.0,400,8000] { snap(page.tick(milliseconds:now)) }
        return history
    }
}

private struct ResultSet: Encodable {
    let revision = sourceRevision
    var forms: [Geometry] = []
    var scenes: [Scene] = []
    var frames: [Projection] = []
    var flights: [View] = []
    var motions: [Motion] = []
    let passages = [false,true].map(PassageStep.record)
}

public enum HostCheck {
    public static func run(output: URL, input: URL) throws {
        let spec = try JSONDecoder().decode(Inputs.self,from: Data(contentsOf:input))
        guard spec.revision == sourceRevision, Set(spec.families) == Set(clouds.keys),
              Set(spec.lights) == Set(lighting.keys), Set(spec.routes) == Set(experiences.keys),
              Form.stride == 28 else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        func store(_ data: Data, _ name: String) throws {
            try data.write(to: output.appendingPathComponent(name),options:.atomic)
        }
        try store(CloudResource.noise(),"cells.dat")
        var report = ResultSet()
        for family in spec.families {
            for seed in spec.seeds {
                let name = family + "-" + String(Int64(seed))
                let scene = Scene(cloud:family,seed:seed)
                let form = buildForm(family,scene.seed)
                try store(Data(form.data),name + ".r8")
                try store(form.lobes.withUnsafeBytes { Data($0) },name + ".f32")
                report.forms.append(Geometry(filename:name,seed:scene.seed,offset:form.offset))
            }
            for light in spec.lights { report.scenes.append(scene(cloud:family, lighting:light)) }
            for ratio in spec.aspects {
                let view = frame(family,ratio)
                let aims = spec.pixels.map { aim(view,$0[0],$0[1],ratio) }
                report.frames.append(Projection(view:view,aims:aims))
                for t in spec.times { report.flights.append(flight(family,t,ratio)) }
            }
        }
        report.scenes.append(scene(cloud:"unknown",lighting:"unknown",seed:-42.75))
        report.scenes.append(scene(lighting:"storm",seed:4294967297,bearing:0,elevation:-8))
        for route in spec.routes {
            let state = recipe(route)
            for ratio in spec.aspects {
                let camera = Camera(state.cloud,ratio)
                var samples: [Observation] = []
                func snap() {
                    samples.append(Observation(view:camera.view,guided:camera.guided,elapsed:camera.elapsed,
                                               mode:camera.mode,pristine:camera.pristine))
                }
                snap()
                camera.resize(1/ratio); snap()
                camera.setMode(.fly,route:route)
                for t in spec.times { camera.seek(t); snap() }
                camera.tick(0.07,keys:[],playing:false); snap()
                camera.tick(0.09,keys:[],playing:true); snap()
                camera.rotate(0.14,0.32); snap()
                camera.tick(0.06,keys:["w","a","e","shift"],playing:true); snap()
                camera.resize(ratio); snap()
                camera.setMode(.orbit); camera.rotate(-0.13,-0.04); snap()
                camera.fly(0.25); snap()
                camera.reset(); snap()
                report.motions.append(Motion(state:state,observations:samples))
            }
        }
        try store(JSONEncoder().encode(report),"host.json")
    }
}
