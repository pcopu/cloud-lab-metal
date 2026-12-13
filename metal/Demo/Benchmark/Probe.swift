// Experimental, local timing harness; never linked into the app or release.
// Every branch receives the same encoded frame array. This fence deliberately
// serializes the GPU to measure render cost, not display presentation cadence.
import Foundation
import CryptoKit
import QuartzCore
import AppKit
import WebKit
import Metal

private struct Step: Codable {
    let scene: Scene
    let camera: View
    let time: Double
}

private struct Plan: Codable {
    let width, height, warmup: Int
    let frames: [Step]

    init() {
        let passage = Passage(width:1120,height:680,scale:2)
        width = passage.pixels.x
        height = passage.pixels.y
        warmup = 12
        func step(_ time: Double, _ scene: Scene) -> Step {
            passage.camera.seek(time)
            return Step(scene:scene,camera:passage.camera.view,time:time)
        }
        let state = passage.scene
        var seed = state
        seed.seed &+= 1
        var light = seed
        light.elevation += 9
        var list = [step(0,state),step(0,seed),step(0,light),step(0,state)]
        for i in 0..<warmup { list.append(step(Double(i)/60,state)) }
        // First, interior and departing parts of the same 54-second loop.
        for t: Double in [0,4,12] {
            for i in 0..<36 { list.append(step(t+Double(i)/60,state)) }
        }
        frames = list
    }
}

private enum Probe {
    static let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath,isDirectory:true)
    static let plan = Plan()
    static let variant = CommandLine.arguments[1]
    static func digest(_ data: Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    static func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(plan)
    }
    static func fail(_ reason: String) -> Never {
        FileHandle.standardError.write(Data((reason+"\n").utf8))
        exit(1)
    }
    static func clock() -> Double { CACurrentMediaTime()*1000 }

    static var useOriginal = variant == "original"

    // Time a production seed change, not the currently displayed scene's
    // steady-state GPU loop. Alternate order and compare full results outside
    // the measured interval. The browser is not part of this CPU-only replay.
    static func shapeReplay() -> [[String:Any]] {
        defer { useOriginal = false }
        var observations = [[String:Any]]()
        let seeds: [UInt32] = [0,1,18,19,41,32767,44711,123456789,.max-1,.max]
        for (i,seed) in seeds.enumerated() {
            for (j,family) in clouds.keys.sorted().enumerated() {
                var prior: Form?
                var row: [String:Any] = ["family":family, "seed":seed]
                let oldFirst = (i+j) % 2 == 0
                for old in [oldFirst,!oldFirst] {
                    useOriginal = old
                    let begin = clock()
                    let value = buildForm(family,seed)
                    row[old ? "original" : "candidate"] = clock()-begin
                    if let prior {
                        guard prior.data == value.data, prior.lobes == value.lobes,
                              prior.offset == value.offset else { fail("Shape changed.") }
                        row["bytes"] = value.data.count + value.lobes.count * MemoryLayout<Float>.stride
                    }
                    prior = value
                }
                observations.append(row)
            }
        }
        return observations
    }

    static func source(_ data: Data) throws -> Data {
        guard digest(data) == "3ceead6c2bfff3d0acb057b106c7824891f3a8a50d3ff85cf50d3c1b1c6f8361"
            else { fail("Unverified shader.") }
        guard variant == "special" || variant == "pixels" && specializing else { return data }
        // This diagnostic changes no density, sampling, resolution or time.
        // Make runtime invariants literal only within the trace stage.
        var msl = String(decoding:data,as:UTF8.self)
        guard let start = msl.range(of:"inline float4 traceFrame_noise3(")?.lowerBound,
              let end = msl.range(of:"inline float3 finishFrame_")?.lowerBound, start < end
            else { fail("Shader boundaries changed.") }
        let stage = String(msl[start..<end])
        var code = stage
        for (expression,value) in [("int(clParams.kind.x)","0"),("int(clParams.quality.x)","0"),
                                    ("int(clParams.diagnostic.x)","0"),("clParams.blend.x","0.f")] {
            guard code.contains(expression) else { fail("Specialization input missing.") }
            code = code.replacingOccurrences(of:expression,with:value)
        }
        msl.replaceSubrange(start..<end,with:code)
        return Data(msl.utf8)
    }
    static var specializing = false

    static func finish(_ report: [String: Any]) throws -> Never {
        guard let records = report["records"] as? [[String:Any]], records.count == plan.frames.count
            else { fail("Missing timing samples.") }
        var result = report
        result["plan"] = digest(try encode())
        result["width"] = plan.width
        result["height"] = plan.height
        result["warmup"] = plan.warmup
        result["measured"] = plan.frames.count - plan.warmup - 4
        result["variant"] = variant
        let bytes = try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:bytes)
        exit(0)
    }

    static func target(_ device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,
            width:plan.width,height:plan.height,mipmapped:false)
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget,.shaderRead]
        return try required(device.makeTexture(descriptor:descriptor),"benchmark target")
    }

    static func render(_ renderer: CloudRenderer,_ frame: Step,_ target: MTLTexture) throws {
        guard frame.scene.pass == 0, clouds[frame.scene.cloud]?.kind == 0 else { fail("Wrong variant.") }
        try renderer.draw(frame.scene,camera:frame.camera,time:frame.time,
                          options:DrawOptions(quality:0,accumulate:false),into:target)
    }

    static func metal(_ device: MTLDevice) throws {
        let begin = clock()
        let renderer = try createCloudRenderer(device:device)
        let image = try target(device)
        let ready = clock()-begin
        var records = [[String:Any]]()
        var pixel = [UInt8](repeating:0,count:4)
        for item in plan.frames {
            try autoreleasepool {
                let from = clock()
                try render(renderer,item,image)
                let submit = clock()
                try renderer.waitForCompletion()
                pixel.withUnsafeMutableBytes {
                    image.getBytes($0.baseAddress!,bytesPerRow:4,from:MTLRegionMake2D(0,0,1,1),mipmapLevel:0)
                }
                let end = clock()
                guard pixel[3] == 255, let command = renderer.resources?.last else { fail("Invalid target.") }
                let gpu = (command.gpuEndTime - command.gpuStartTime)*1000
                records.append(["submit":submit-from,"wall":end-from,"gpu":gpu,"rgb":[pixel[2],pixel[1],pixel[0]]])
            }
        }
        renderer.dispose()
        try finish(["backend":"Metal","device":device.name,"ready":ready,"records":records])
    }

    static func compare(_ device: MTLDevice) throws {
        let original = try createCloudRenderer(device:device)
        specializing = true
        let specialized = try createCloudRenderer(device:device)
        let before = try target(device), after = try target(device)
        var a = [UInt8](repeating:0,count:plan.width*plan.height*4)
        var b = a
        var results: [[String:Any]] = []
        for index in [0,1,2,3,16,34,52,70,88,106,123] {
            try autoreleasepool {
                for (renderer,target) in [(original,before),(specialized,after)] {
                    try render(renderer,plan.frames[index],target)
                    try renderer.waitForCompletion()
                }
                let region = MTLRegionMake2D(0,0,plan.width,plan.height)
                a.withUnsafeMutableBytes { before.getBytes($0.baseAddress!,bytesPerRow:plan.width*4,from:region,mipmapLevel:0) }
                b.withUnsafeMutableBytes { after.getBytes($0.baseAddress!,bytesPerRow:plan.width*4,from:region,mipmapLevel:0) }
                var maxDelta = [0,0,0,0], total = [0,0,0,0], changed = 0
                for i in stride(from:0,to:a.count,by:4) {
                    var differs = false
                    for (k,c) in [2,1,0,3].enumerated() {
                        let delta = abs(Int(a[i+c])-Int(b[i+c]))
                        if delta != 0 { differs = true }
                        total[k] += delta
                        maxDelta[k] = max(maxDelta[k],delta)
                    }
                    if differs { changed += 1 }
                }
                results.append(["frame":index,"changed":changed,"max":maxDelta,"sum":total])
            }
        }
        print(String(decoding:try JSONSerialization.data(withJSONObject:["plan":digest(try encode()),
            "pixels":plan.width*plan.height,"frames":results,"forms":shapeReplay()],options:[.sortedKeys]),as:UTF8.self))
    }
}

@MainActor
private final class Browser: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var web: WKWebView!
    func run(_ reference: Data,_ cells: Data,_ harness: String) throws {
        let page = String(decoding:reference,as:UTF8.self)
        guard Probe.digest(reference) == "c0e905286eca7996e53a77031d76ae529fa31f508c2747a419257c18d24d91b1",
              let end = page.range(of:"(async function browser(install, library, text)") else {
            Probe.fail("Unknown WebGL reference.")
        }
        let source = page[..<end.lowerBound].replacingOccurrences(of:"__CLOUD_CELLS__",with:cells.base64EncodedString())
        let plan = String(decoding:try Probe.encode(),as:UTF8.self)
        let html = source + harness.replacingOccurrences(of:"/*PLAN*/",with:plan) + "\n</script>"
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(self,name:"cloudReference")
        web = WKWebView(frame:NSRect(x:0,y:0,width:1120,height:680),configuration:configuration)
        web.navigationDelegate = self
        web.loadHTMLString(html,baseURL:nil)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { Probe.fail("WebKit process exited.") }
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String, text.utf8.count < 100_000
            else { Probe.fail("Unexpected WebKit result.") }
        do {
            guard let report = try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any]
                else { Probe.fail("Malformed browser result.") }
            try Probe.finish(report)
        } catch { Probe.fail(String(text.prefix(400))) }
    }
}

@main
private struct Run {
    @MainActor static func main() {
        do {
            guard CommandLine.arguments.count == 2 else { Probe.fail("Choose web, metal, special or pixels.") }
            let cells = try CloudResource.noise()
            guard Probe.digest(cells) == "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"
                else { Probe.fail("Noise differs.") }
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            if Probe.variant == "web" {
                let reference = try Data(contentsOf:Probe.root.appendingPathComponent("reference.html"))
                let js = try String(contentsOf:Probe.root.appendingPathComponent("Web.js"),encoding:.utf8)
                let browser = Browser()
                try browser.run(reference,cells,js)
                DispatchQueue.main.asyncAfter(deadline:.now()+90) { Probe.fail("WebKit timeout.") }
                withExtendedLifetime(browser) { app.run() }
            } else {
                guard let device = MTLCreateSystemDefaultDevice() else { Probe.fail("No Metal GPU.") }
                switch Probe.variant {
                case "metal","special": try Probe.metal(device)
                case "pixels": try Probe.compare(device)
                default: Probe.fail("Unrecognized timing variant.")
                }
            }
        } catch { Probe.fail(error.localizedDescription) }
    }
}
