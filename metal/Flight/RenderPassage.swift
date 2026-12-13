#if canImport(Metal)
import CloudLabMetal
import Metal

extension Passage {
    /// The caller allocates a matching target after resize and supplies frame ticks.
    @discardableResult
    public func render(with renderer: CloudRenderer, into destination: MTLTexture) throws -> MTLTexture {
        camera.seek(time)
        return try renderer.draw(scene,camera:camera.view,time:time,
                                 options:DrawOptions(quality:quality,accumulate:accumulate),into:destination)
    }
}
#endif
