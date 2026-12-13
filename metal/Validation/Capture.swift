#if canImport(CryptoKit)
import Foundation
import CryptoKit

/// Validation artifacts are write-once. A seal is emitted only after the GPU
/// readbacks and teardown checks succeed. "-" streams to a local pipe to avoid
/// storing the full uncompressed image matrix on a machine under disk pressure.
final class Capture {
    let directory: URL?
    private var files: [String:String] = [:]

    init(_ output: URL) throws {
        directory = output.lastPathComponent == "-" ? nil : output
        if let directory {
            guard !FileManager.default.fileExists(atPath:directory.path) else { throw CocoaError(.fileWriteFileExists) }
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        }
    }

    static func hash(_ bytes: Data) -> String {
        SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
    }

    func emit(_ key: String, _ data: Data) throws {
        guard files[key] == nil,
              key.range(of:"^[A-Za-z0-9][A-Za-z0-9.-]*$",options:.regularExpression) != nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        if let directory {
            try data.write(to:directory.appendingPathComponent(key),options:.withoutOverwriting)
        } else {
            let header = Data((key + "\t" + String(data.count) + "\n").utf8)
            try FileHandle.standardOutput.write(contentsOf:header)
            try FileHandle.standardOutput.write(contentsOf:data)
        }
        files[key] = Self.hash(data)
    }

    func seal(backend: String, source: Data) throws {
        guard let request = files["request.json"], files["complete.json"] != nil,
              let executable = Bundle.main.executableURL else { throw CocoaError(.fileReadCorruptFile) }
        let proof: [String:Any] = [
            "commit":CaptureBuild.commit, "tree":CaptureBuild.tree, "upstream":CaptureBuild.upstream,
            "backend":backend, "request":request, "source":Self.hash(source), "run":UUID().uuidString,
            "executable":Self.hash(try Data(contentsOf:executable)), "files":files
        ]
        try emit("seal.json",JSONSerialization.data(withJSONObject:proof,options:[.sortedKeys]))
    }
}
#endif
