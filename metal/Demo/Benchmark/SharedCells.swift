// Timing-only opt-in. Validate the sibling name before reading the
// reference; the startup proof verifies SHA-256 again before any draw.
import Foundation

private enum SharedCells {
    private static let expected = "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"

    static func checked(in directory: URL) throws -> Data {
        let root = directory.standardizedFileURL
        let scratch = root.deletingLastPathComponent()
        func verify(_ p: URL,_ kind: FileAttributeType,_ maxSize: Int? = nil) throws {
            let attrs = try FileManager.default.attributesOfItem(atPath:p.path)
            guard p.standardizedFileURL.resolvingSymlinksInPath().path == p.path,
                  attrs[.type] as? FileAttributeType == kind,
                  maxSize.map({ ((attrs[.size] as? NSNumber)?.intValue ?? Int.max) <= $0 }) ?? true
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        try verify(scratch,.typeDirectory)
        try verify(root,.typeDirectory)
        let marker = root.appendingPathComponent("BenchmarkFixture.txt")
        try verify(marker,.typeRegular,64)
        let name = try String(contentsOf:marker,encoding:.utf8)
        let allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
        guard !name.isEmpty, name.utf8.count <= 64, name.allSatisfy({ allowed.contains($0) }),
              name != root.lastPathComponent else { throw CocoaError(.fileReadCorruptFile) }
        let fixture = scratch.appendingPathComponent(name,isDirectory:true)
        let resources = fixture.appendingPathComponent("Resources",isDirectory:true)
        let noise = resources.appendingPathComponent("cells.dat")
        try verify(fixture,.typeDirectory)
        try verify(resources,.typeDirectory)
        try verify(noise,.typeRegular,3_538_944)
        let data = try Data(contentsOf:noise)
        guard data.count == 3_538_944, Probe.digest(data) == expected else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }
}
