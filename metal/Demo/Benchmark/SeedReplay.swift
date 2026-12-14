import Foundation
import Dispatch

// Replay the actual generator, not saved or synthetic shape volumes. A full
// byte and floating-point bit comparison is mandatory and never timed.
@main enum SeedReplay {
    struct Pair: Encodable {
        let family: String
        let seed: UInt32
        let stripedFirst: Bool
        let serialNs, stripedNs: UInt64
        let bytes: Int
    }

    static func measured(_ name: String, _ seed: UInt32, _ depth: Int) -> (Form, UInt64) {
        let start = DispatchTime.now().uptimeNanoseconds
        let shape = depth == 0 ? buildForm(name, seed) : stripedForm(name, seed, depth)
        return (shape, DispatchTime.now().uptimeNanoseconds - start)
    }

    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard Set(args).isSubset(of: ["--sweep", "--reverse"]) && args.count == Set(args).count else {
            fatalError("Usage: SeedProbe [--sweep] [--reverse]")
        }
        var seeds: [UInt32] = [0, 1, 18, 19, 41, 32767, 44711, 123456789, .max - 1, .max]
        if args.contains("--sweep") {
            var state = UInt32(42)
            while seeds.count < 256 {
                state = state &* 1664525 &+ 1013904223
                seeds.append(state)
            }
        }
        let families = clouds.keys.sorted()
        precondition(Set(seeds).count == seeds.count && families.count == 8)
        let reverse = args.contains("--reverse")
        var records = [Pair]()
        for (i, seed) in seeds.enumerated() {
            for (j, name) in families.enumerated() {
                let first = ((i + j) % 2 != 0) != reverse
                let (a, elapsedA) = measured(name, seed, first ? 1 : 0)
                let (b, elapsedB) = measured(name, seed, first ? 0 : 1)
                precondition(a.data == b.data &&
                    a.lobes.map(\.bitPattern) == b.lobes.map(\.bitPattern) &&
                    (0...2).allSatisfy { a.offset[$0].bitPattern == b.offset[$0].bitPattern },
                    "Volume, lobe order or offset changed")
                records.append(Pair(family: name, seed: seed, stripedFirst: first,
                    serialNs: first ? elapsedB : elapsedA, stripedNs: first ? elapsedA : elapsedB,
                    bytes: a.data.count + a.lobes.count * 4 + 24))
            }
        }
        // Publish only after every equality check has succeeded.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(records))
    }
}
