#if canImport(Metal)
import Foundation
import Metal

public struct Profile {
    public let lobes: [Float]
    public let values: [UInt8]
}

extension Resources {
    /// Copies exactly one slice. The destination and the probe are 2D; RG
    /// slices expand to GL's (r,g,0,1) only in validation, not during rendering.
    func pixels(_ image: MTLTexture, z: Int = 0, flip: Bool = false,
                on command: MTLCommandBuffer) throws -> [UInt8] {
        let count = image.pixelFormat == .rg8Unorm ? 2 : 4
        let w = image.width, h = image.height
        let pitch = (count*w+255) & ~255
        let output = try required(device.makeBuffer(length:pitch*h,options:.storageModeShared),"readback")
        let blit = try required(command.makeBlitCommandEncoder(),"readback encoder")
        blit.copy(from:image,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(x:0,y:0,z:z),
                  sourceSize:MTLSize(width:w,height:h,depth:1),to:output,destinationOffset:0,
                  destinationBytesPerRow:pitch,destinationBytesPerImage:pitch*h)
        blit.endEncoding()
        command.commit()
        try wait(command)
        let start = output.contents().assumingMemoryBound(to:UInt8.self)
        var bytes = [UInt8]()
        bytes.reserveCapacity(4*w*h)
        for row in 0..<h {
            let pixels = start.advanced(by:(flip ? h-row-1 : row)*pitch)
            if count == 4 {
                bytes.append(contentsOf: UnsafeBufferPointer(start:pixels,count:4*w))
            } else {
                for x in 0..<w { bytes.append(contentsOf:[pixels[2*x],pixels[2*x+1],0,255]) }
            }
        }
        return bytes
    }
}

extension CloudRenderer {
    /// Read the last draw's transect without disturbing the history sequence.
    public func profile() throws -> Profile? {
        guard let r = resources, let form = r.shape else { return nil }
        let target = try r.surface(256,1,mips:false,label:"Transect")
        let command = try r.makeCommand("Probe")
        let render = try r.encoder(command,target)
        render.setRenderPipelineState(r.programs.probe)
        r.bind(render,r.arguments)
        render.setFragmentSamplerState(r.volumeSampler,index:0)
        render.setFragmentTexture(r.form,index:1)
        render.setFragmentTexture(r.field,index:2)
        render.setFragmentTexture(r.light,index:3)
        render.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        render.endEncoding()
        let bytes = try r.pixels(target,on:command)
        return Profile(lobes:form.lobes,values:bytes)
    }

    /// Validation only. Normal rendering never calls this method or waits for readback.
    @_spi(Parity) public func capture(_ destination: MTLTexture, slices: Bool) throws -> [String:Data] {
        guard let r = resources, !r.history.isEmpty, destination.pixelFormat == .rgba8Unorm else {
            throw CloudError("Capture requires an RGBA8 draw.")
        }
        try waitForCompletion()
        var data: [String:Data] = [:]
        data["final"] = try Data(r.pixels(destination,flip:true,on:r.makeCommand("Capture output")))
        data["history"] = try Data(r.pixels(r.history[r.written],on:r.makeCommand("Capture history")))
        if slices {
            for (name,texture) in [("field",r.field),("light",r.light)] {
                for z in [0,texture.depth/2,texture.depth-1] {
                    data["\(name)-\(z)"] = try Data(r.pixels(texture,z:z,on:r.makeCommand("Capture slice")))
                }
            }
        }
        return data
    }
}
#endif
