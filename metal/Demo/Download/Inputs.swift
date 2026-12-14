import Foundation
import CryptoKit
#if os(macOS)
import Darwin
#else
import Glibc
#endif

struct InputIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

func sha256(_ data: Data) -> String {
    SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
}

/// Read only two known subdirectories. Open relative to pinned directory
/// descriptors, never follow helpers, aliases or symlinks, and decode nothing
/// until every file has passed both its byte count and SHA-256 check.
struct VerifiedInputs {
    private static let expected: [String:(size:Int, sha:String)] = [
        "engine/README.md": (7371, "a6704ccbf7165813a33c0feac06785ddc9a53fd886b69a813a26672a2bc51a30"),
        "engine/bake.glsl": (1853, "6e0b590d9b6d2e8bf57136c181f74f9713e986102002359e97745f2bbb474664"),
        "engine/cells.dat": (3538944, "1f62e8a3113dd96e9e565e914339633fea536b6f9561971172fab699b1928daf"),
        "engine/forms.mjs": (6990, "395934c257a05ff246917c9ab91331f36b72d01ebc9496fa394f1a6dbf1d3acb"),
        "engine/index.mjs": (11109, "ca2908ae0eea346f63bab7cbd4ea944aa88b4777600b91e92b0c807defd97ca4"),
        "engine/library.mjs": (4113, "232e54cb2cf0653811fe44a60c3dcf185ee22a4dcadb1995159beaf96c5ae250"),
        "engine/noise.mjs": (1539, "0ed81c9a075832cf543ccff234e3ab7033bc2bbd7f17ec0503cedd88da660921"),
        "engine/samples.mjs": (5636, "cf0d45827e49fe2d4c888c0553c88168e74c56baa6273e9f5c6734b674264b83"),
        "engine/trace.glsl": (13979, "b78feb527265801d4d80bbf2732fb29e49585f0db8eed5e709e70214455f89e8"),
        "engine/volume.glsl": (3563, "6bf09f322b67f9938b369b2bbc2e9567760dd12320c0757053665726cfd8e118"),
        "examples/camera.mjs": (5708, "6a5028845ce95653258b9f6b16bbc3c7442a69a97c50a783f48604cc0dab405a"),
        "examples/experiences.mjs": (2010, "daccee1b5a2a2e4821dc64f4fb634d417ce7ca4cfb79704dc9aa9a56f6836940"),
        "examples/index.html": (2215, "fad5023506b72b7cf613911efb6f5a1180fd109914d47be9f63f645d43ecdd7c"),
    ]

    private let data: [String: Data]
    var noise: Data { data["engine/cells.dat"]! }

    init(_ root: URL) throws {
        guard root.isFileURL, root.host.map({ $0.isEmpty || $0 == "localhost" }) ?? true,
              !root.path.utf8.contains(0) else { throw InputIssue("Choose a local folder.") }
        let flags = O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC
        let top = try Self.openFolder(root.path,flags)
        defer { close(top) }
        try Self.local(top)
        var accepted: [String:Data] = [:]
        for section in ["engine", "examples"] {
            let folder = openat(top,section,flags)
            guard folder >= 0 else { throw InputIssue("Missing the original \(section) folder.") }
            defer { close(folder) }
            try Self.local(folder)
            let prefix = section + "/"
            let expected = Self.expected.filter { $0.key.hasPrefix(prefix) }
            let allowed = Set(expected.keys.map { String($0.dropFirst(prefix.count)) })
            try Self.checkDirectory(folder,allowed)
            for (path,pin) in expected {
                let name = String(path.dropFirst(prefix.count))
                let bytes = try Self.readFile(folder,name,pin.size)
                guard sha256(bytes) == pin.sha else { throw InputIssue("\(path) does not match the pinned version.") }
                accepted[path] = bytes
            }
        }
        guard accepted.count == Self.expected.count else { throw InputIssue("Incomplete local reference.") }
        data = accepted
    }

    // Use directory descriptors throughout. Applying O_NOFOLLOW to each
    // component rejects ancestor links without depending on Darwin's
    // whole-path-specific flag. Never canonicalize through a symlink.
    private static func openFolder(_ path: String,_ flags: Int32) throws -> Int32 {
        let parts = path.split(separator:"/")
        guard path.hasPrefix("/"), !parts.isEmpty,
              parts.allSatisfy({ $0 != "." && $0 != ".." }) else {
            throw InputIssue("Choose a local source folder.")
        }
        var parent = open("/",flags)
        guard parent >= 0 else { throw InputIssue("Could not open the local volume.") }
        for part in parts {
            let next = openat(parent,String(part),flags)
            let failure = errno
            close(parent)
            guard next >= 0 else {
                if failure == ENOENT { throw InputIssue("The selected folder was not found.") }
                if failure == ELOOP || failure == ENOTDIR {
                    throw InputIssue("Choose a folder that is not reached through a symbolic link.")
                }
                throw InputIssue("Could not open the selected folder (POSIX error \(failure)).")
            }
            parent = next
        }
        return parent
    }

    private static func local(_ fd: Int32) throws {
        #if os(macOS)
        var info = statfs()
        guard fstatfs(fd,&info) == 0, info.f_flags & UInt32(MNT_LOCAL) != 0 else {
            throw InputIssue("Use a local volume, not a network share.")
        }
        #endif
    }

    private static func checkDirectory(_ fd: Int32,_ allowed: Set<String>) throws {
        let copy = dup(fd)
        guard copy >= 0 else { throw InputIssue("Could not inspect the reference folder.") }
        guard let dir = fdopendir(copy) else {
            close(copy)
            throw InputIssue("Could not inspect the reference folder.")
        }
        defer { closedir(dir) }
        var remaining = allowed
        while true {
            errno = 0
            guard let item = readdir(dir) else {
                guard errno == 0 && remaining.isEmpty else { throw InputIssue("Missing original source files.") }
                return
            }
            let name = withUnsafeBytes(of:&item.pointee.d_name) {
                String(decoding:$0.prefix { $0 != 0 },as:UTF8.self)
            }
            if name == "." || name == ".." { continue }
            guard remaining.remove(name) != nil else {
                throw InputIssue("Use an unmodified source folder. Extra files found in engine or examples.")
            }
        }
    }

    private static func readFile(_ dir: Int32,_ name: String,_ size: Int) throws -> Data {
        let problem = InputIssue("Expected the original, unmodified \(name) file.")
        func plain(_ item: stat) -> Bool {
            (item.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) && item.st_nlink == 1 && item.st_size == size
        }
        var before = stat()
        guard fstatat(dir,name,&before,AT_SYMLINK_NOFOLLOW) == 0, plain(before) else { throw problem }
        let file = openat(dir,name,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw problem }
        defer { close(file) }
        var item = stat()
        guard fstat(file,&item) == 0, plain(item), item.st_dev == before.st_dev, item.st_ino == before.st_ino
            else { throw problem }
        try local(file)
        var bytes = Data(count:size)
        try bytes.withUnsafeMutableBytes { (destination:UnsafeMutableRawBufferPointer) in
            var position = 0
            while position < size {
                let n = read(file,destination.baseAddress!.advanced(by:position),size-position)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw problem }
                position += n
            }
        }
        var extra = UInt8(0)
        guard read(file,&extra,1) == 0 else { throw problem }
        return bytes
    }

    // Neither entry point accepts a path from the renderer or a JavaScript
    // caller. Only the already verified in-memory snapshots can get here.
    func program(_ adapter: String) throws -> String {
        let names = ["engine/library.mjs", "engine/forms.mjs",
                     "examples/experiences.mjs", "examples/camera.mjs"]
        let declarations = names.map { name in
            String(decoding:data[name]!,as:UTF8.self).split(separator:"\n",omittingEmptySubsequences:false)
                .filter { !$0.hasPrefix("import ") }.map { line in
                    String(line.hasPrefix("export ") ? line.dropFirst(7) : line)
                }.joined(separator:"\n")
        }.joined(separator:"\n")
        let shaderNames = ["engine/index.mjs","engine/samples.mjs","engine/volume.glsl",
                           "engine/bake.glsl","engine/trace.glsl"]
        let inputs = Dictionary(uniqueKeysWithValues:shaderNames.map { ($0,String(decoding:data[$0]!,as:UTF8.self)) })
        let argument = String(decoding:try JSONEncoder().encode(inputs),as:UTF8.self)
        return adapter.replacingOccurrences(of:"// @VERIFIED_DECLARATIONS@",with:declarations)
            + "\nconst localCloud = prepare(" + argument + ");\nlocalCloud.metadata;"
    }
}
