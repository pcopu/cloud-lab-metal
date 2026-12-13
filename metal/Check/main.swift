import Foundation
import CloudLabValidation

func file(_ path: String) -> URL { URL(fileURLWithPath:path) }
do {
    let args = CommandLine.arguments
    guard args.count >= 3, args[1] == "host" else {
        throw NSError(domain:"CloudLabCheck", code:2,
                      userInfo:[NSLocalizedDescriptionKey: "Usage: CloudLabCheck host OUTPUT [REQUEST.json]"])
    }
    try HostCheck.run(output:file(args[2]),input:file(args.count > 3 ? args[3] : ".parity/reference/request.json"))
    print("Host replay written to \(args[2])")
} catch {
    FileHandle.standardError.write(Data(("CloudLabCheck: \(error.localizedDescription)\n").utf8))
    exit(1)
}
