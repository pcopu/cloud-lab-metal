// Offscreen only. A failed transform or dispatch falsifies a trial; never
// score a silent fallback. The renderer itself does not include this code.
private enum FlightTrial {
    static var pipelines: [String] = []
    static var selected = 0
    static var useAlternative: Bool {
        [alternativeName,"batch-"+alternativeName].contains(Probe.variant)
            || (Probe.variant == "pixels" && Probe.specializing)
    }

    static func specialize(_ data: Data, digest: String) -> String? {
        guard let standard = FlightTrace.source(data,digest:digest),
              Probe.digest(Data(standard.utf8)) == Alternative.input else {
            Probe.fail("Unexpected first-stage source.")
        }
        let code: String
        if useAlternative {
            guard let derived = Alternative.source(standard,digest:Probe.digest)
            else { Probe.fail("Alternative shader unavailable.") }
            code = derived
        } else {
            code = standard
        }
        pipelines.append(Probe.digest(Data(code.utf8)))
        return code
    }

    static func validate() {
        let expected: [String]
        let count: Int
        switch Probe.variant {
        case "web","batch-web":
            expected = []
            count = 0
        case "pixels":
            expected = [Alternative.input, Alternative.output]
            count = 22
        default:
            expected = [useAlternative ? Alternative.output : Alternative.input]
            count = Probe.plan.frames.count
        }
        guard pipelines == expected && selected == count else {
            Probe.fail("One or more draws did not use the claimed pipeline.")
        }
    }

    // Each submitted frame leaves a four-byte witness at its own offset.
    // There is no host read between frames of the same batch. Each batch
    // drains before advancing to the next segment. Keep command buffers to
    // verify every submission separately even though only the last is waited.
    static func batch(_ device: MTLDevice) throws {
        let start = Probe.clock()
        let renderer = try createCloudRenderer(device:device)
        let image = try Probe.target(device)
        let stride = 256
        let strideBytes = stride*36
        let colors = try required(device.makeBuffer(length:strideBytes,options:.storageModeShared),"witness")
        let ready = Probe.clock()-start
        var records: [[String:Any]] = []
        var batches: [[String:Any]] = []
        for (base, count) in [(0,1),(1,1),(2,1),(3,1),(4,12),(16,36),(52,36),(88,36)] {
            try autoreleasepool {
                let bytes = colors.contents().bindMemory(to:UInt8.self,capacity:strideBytes)
                memset(bytes,0,strideBytes)
                var pending: [MTLCommandBuffer] = []
                pending.reserveCapacity(count)
                let from = Probe.clock()
                for offset in 0..<count {
                    let i = base+offset
                    let f = Probe.plan.frames[i]
                    let x = (191*i+521) % image.width
                    let y = (137*i+313) % image.height
                    try renderer.draw(f.scene,camera:f.camera,time:f.time,
                                      options:DrawOptions(quality:0,accumulate:false),into:image) { command in
                        guard let blit = command.makeBlitCommandEncoder() else {
                            Probe.fail("No witness encoder.")
                        }
                        blit.copy(from:image,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(x:x,y:y,z:0),
                                  sourceSize:MTLSize(width:1,height:1,depth:1),to:colors,
                                  destinationOffset:offset*stride,destinationBytesPerRow:stride,
                                  destinationBytesPerImage:stride)
                        blit.endEncoding()
                    }
                    guard let command = renderer.resources?.last else { Probe.fail("Missing command.") }
                    pending.append(command)
                }
                let submitted = Probe.clock()
                try renderer.waitForCompletion()
                let end = Probe.clock()
                batches.append(["base":base,"count":count,"submit":submitted-from,"wall":end-from])
                for (offset,command) in pending.enumerated() {
                    let index = offset*stride
                    guard command.status == .completed, command.error == nil, bytes[index+3] == 255 else {
                        Probe.fail("A queued command or witness was missing.")
                    }
                    records.append(["rgb":[bytes[index+2],bytes[index+1],bytes[index]]])
                }
            }
        }
        renderer.dispose()
        try Probe.finish(["backend":"Metal","device":device.name,"ready":ready,
                          "records":records,"batches":batches])
    }
}
