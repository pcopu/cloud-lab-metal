// Separate parity-only processes. Keep the complete timeline in order in each;
// splitting at an arbitrary frame would change history and bake invalidation.
private enum FlightTrial {
    static var pipelines: [String] = []
    static var selected = 0
    static let useAlternative = false
}

@main
private enum StreamSweep {
    static let lines = 64
    static func pitch(_ width: Int) -> Int { (4*width+255) & ~255 }

    // Copy only the next rows of one plane. No CPU copy of a full frame, no
    // padding bytes in the digest. Same bottom-up lens/top-down history as
    // capture(_:slices:). Reuse a single staging buffer after each fence.
    static func hash(_ texture: MTLTexture, _ resources: Resources, _ staging: MTLBuffer,
                     flip: Bool) throws -> String {
        let w = texture.width, h = texture.height, strideBytes = pitch(w)
        guard texture.pixelFormat == .rgba8Unorm, staging.length >= lines*strideBytes
        else { Probe.fail("Unexpected stream format or size.") }
        var digest = SHA256()
        for start in stride(from:0,to:h,by:lines) {
            try autoreleasepool {
                let count = min(lines,h-start)
                let y = flip ? h-start-count : start
                let command = try resources.makeCommand("Stream parity rows")
                let copy = try required(command.makeBlitCommandEncoder(),"stream encoder")
                copy.copy(from:texture,sourceSlice:0,sourceLevel:0,
                          sourceOrigin:MTLOrigin(x:0,y:y,z:0),sourceSize:MTLSize(width:w,height:count,depth:1),
                          to:staging,destinationOffset:0,destinationBytesPerRow:strideBytes,
                          destinationBytesPerImage:strideBytes*count)
                copy.endEncoding()
                command.commit()
                try wait(command)
                for row in 0..<count {
                    let base = staging.contents().advanced(by:(flip ? count-row-1 : row)*strideBytes)
                    digest.update(bufferPointer:UnsafeRawBufferPointer(start:base,count:w*4))
                }
            }
        }
        return digest.finalize().map { String(format:"%02x",$0) }.joined()
    }

    static func run(_ device: MTLDevice, current: Bool) throws {
        let stream = EngineSweep.draws(moving:true)
        let plan = Probe.digest(try Probe.encode())
        let manifest = try Data(contentsOf:Probe.root.appendingPathComponent("SHA256SUMS"))
        let binary = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[0]),options:.mappedIfSafe)
        let identity = Probe.digest(binary)
        guard stream.count == 193,
              plan == "d52aec95c8cbfa9a79a0c30b52d1bebfe869907400dd9fb824611239950ad06b",
              let width = stream.map({ $0.size.x }).max()
        else { Probe.fail("Unknown sweep.") }
        Probe.specializing = current
        let renderer = try autoreleasepool { try createCloudRenderer(device:device) }
        defer { renderer.dispose() }
        guard let resources = renderer.resources, (resources.programs.envelope != nil) == current,
              FlightTrial.pipelines.count == 1
        else { Probe.fail("Missing independent pipeline.") }
        let staging = try required(device.makeBuffer(length:lines*pitch(width),options:.storageModeShared),
                                   "shared strip")
        var target: MTLTexture?
        var records = [[String:Any]]()
        var maxAllocation = device.currentAllocatedSize
        for item in stream {
            try autoreleasepool {
                let w = item.size.x, h = item.size.y, step = item.step
                if target?.width != w || target?.height != h {
                    target = try resources.surface(w,h,mips:false,label:"Comparison")
                }
                guard let image = target else { Probe.fail("Missing comparison target.") }
                try renderer.draw(step.scene,camera:step.camera,time:step.time,options:item.options,into:image)
                maxAllocation = max(maxAllocation,device.currentAllocatedSize)
                try renderer.waitForCompletion()
                guard resources.history.count == 2, (0...1).contains(resources.written),
                      !resources.arguments.isEmpty,
                      current ? (item.expected.map { $0 == resources.usedEnvelope } ?? true) : !resources.usedEnvelope
                else { Probe.fail("Unexpected state at " + item.name) }
                let prior = resources.history[resources.written]
                guard prior.width == w, prior.height == h else { Probe.fail("History size mismatch.") }
                let final = try hash(image,resources,staging,flip:true)
                let history = try hash(prior,resources,staging,flip:false)
                let args = resources.arguments.withUnsafeBytes { Probe.digest(Data($0)) }
                let stats = renderer.counts
                records.append(["name":item.name,"width":w,"height":h,
                                "active":resources.usedEnvelope,"current":resources.envelopeCurrent,
                                "caches":[stats.form,stats.field,stats.light],"written":resources.written,
                                "arguments":args,"finalSHA":final,"historySHA":history])
            }
        }
        let result: [String:Any] = ["arm":current ? "current" : "control","device":device.name,
            "manifest":Probe.digest(manifest),"executable":identity,"plan":plan,"moving":MovingEnvelope.output,
            "pipelines":FlightTrial.pipelines,"records":records,"stripBytes":staging.length,
            "sampledMetalBytes":maxAllocation]
        let data = try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys])
        try FileHandle.standardOutput.write(contentsOf:data)
    }

    static func main() {
        do {
            guard CommandLine.arguments.count == 2,
                  ["control","current"].contains(CommandLine.arguments[1]),
                  let device = MTLCreateSystemDefaultDevice()
            else { Probe.fail("Choose control or current on a Metal device.") }
            try run(device,current:CommandLine.arguments[1] == "current")
        } catch { Probe.fail(error.localizedDescription) }
    }
}
