import Foundation
import CloudLabValidation

func file(_ path: String) -> URL { URL(fileURLWithPath:path) }
do {
    let args = CommandLine.arguments
    guard args.count >= 3 else {
        throw NSError(domain:"CloudLabCheck", code:2,
                      userInfo:[NSLocalizedDescriptionKey: "Usage: CloudLabCheck host|schedule|metal OUTPUT [REQUEST.json]"])
    }
    let output = file(args[2])
    switch args[1] {
    case "host":
        try HostCheck.run(output:output,input:file(args.count > 3 ? args[3] : ".parity/reference/request.json"))
    case "schedule":
        try ScheduleCheck.run(output:output,input:file(args.count > 3 ? args[3] : ".parity/webgl-smoke/request.json"))
    case "metal":
        try MetalCheck.run(output:output,input:file(args.count > 3 ? args[3] : ".parity/webgl-smoke/request.json"))
    default:
        throw CocoaError(.featureUnsupported)
    }
    if args[2] != "-" { print("\(args[1]) replay written to \(args[2])") }
} catch {
    FileHandle.standardError.write(Data(("CloudLabCheck: \(error.localizedDescription)\n").utf8))
    exit(1)
}
