// Stage an entirely offline host-only seed-change comparison. The cold
// shape path is independent of the render loop, GPU and display cadence.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkout, digest } from '../../tools/pin.mjs';

const src = file => readFileSync(join(checkout, 'metal', file), 'utf8');
const base = src('CloudLabMetal/Scaffold.swift');
const scene = src('CloudLabMetal/Scene.swift');
if (digest(base) !== 'c975cce8cb47568d1f9019e76662cf08c290e0c6fbd8d8f79fc7907d18c64ae3' ||
    digest(scene) !== '6e4c9d77759dd27b2fa7477ed3c3f1a426c5961d6dca3f9ec68867eb730cc256')
  throw Error('Recheck the shared scaffold and scene contract before comparing.');

// Lift the production RNG, culling and quantized row loop, rather than
// maintaining a parallel definition of any byte-producing arithmetic.
function cut(a, b) {
  const start = base.indexOf(a);
  const end = base.indexOf(b, start);
  if (start < 0 || end <= start) throw Error('Invalid scaffold anchor');
  return base.slice(start, end);
}
const streamed = cut('final class Scaffold {', '        // Divide and square')
  .replace('final class Scaffold {', `final class StripedScaffold {
    private var planes: [Stamp] = []
    private var squared: [Double] = []`);
const loop = cut('                    for iy in y2.indices {', '\n                }\n            }');
const striped = `${streamed}
        let base = squared.count
        for ix in xs {
            let dx = (Double(ix) - center.x) / axes.x
            squared.append(dx * dx)
        }
        for iy in ys {
            let dy = (Double(iy) - center.y) / axes.y
            squared.append(dy * dy)
        }
        planes.append(Stamp(xs:xs, ys:ys, zs:zs, base:base, center: center.z,
                            axis: axes.z, width:width, slope:slope, cutoff:cutoff))
    }

    // Generate every stamp from the serial seed stream before dispatch. An
    // ordinal owns [ordinal * depth, min((ordinal + 1) * depth, size.z)).
    // No two ordinals may read or write the same voxel. Immutable input
    // aliases and the single mutable allocation cannot outlive this scoped,
    // synchronous concurrentPerform.
    private struct Stamp: Sendable {
        let xs, ys, zs: Range<Int>
        let base: Int
        let center, axis, width, slope, cutoff: Double
    }
    private struct Stripes: @unchecked Sendable {
        let size: SIMD3<Int>
        let depth: Int
        let stamps: UnsafeBufferPointer<Stamp>
        let xy: UnsafeBufferPointer<Double>
        let voxels: UnsafeMutableBufferPointer<UInt8>

        func paint(_ ordinal: Int) {
            let lo = ordinal * depth
            let hi = min(lo + depth, size.z)
            for stamp in stamps {
                let low = max(lo, stamp.zs.lowerBound)
                let high = min(hi, stamp.zs.upperBound)
                guard low < high else { continue }
                let xs = stamp.xs, ys = stamp.ys
                let cutoff = stamp.cutoff, slope = stamp.slope, width = stamp.width
                let offset = stamp.base + xs.count
                let x2 = UnsafeBufferPointer(rebasing: xy[stamp.base..<offset])
                let y2 = UnsafeBufferPointer(rebasing: xy[offset..<(offset + ys.count)])
                for iz in low..<high {
                    let dz = (Double(iz) - stamp.center) / stamp.axis
${loop}
                }
            }
        }
    }

    func finish(_ family: String, _ depth: Int) -> Form {
        precondition((1...size.z).contains(depth))
        let offset = Vector(stream.next(),stream.next(),stream.next())
        emit(family)
        let dimensions = size
        planes.withUnsafeBufferPointer { records in
            squared.withUnsafeBufferPointer { coordinates in
                voxels.withUnsafeMutableBufferPointer { target in
                    let work = Stripes(size:dimensions, depth:depth, stamps:records,
                                       xy:coordinates, voxels:target)
                    let count = (dimensions.z + depth - 1) / depth
                    DispatchQueue.concurrentPerform(iterations: count) { work.paint($0) }
                }
            }
        }
        return Form(data: voxels, offset: offset, lobes: records)
    }
}

func stripedForm(_ family: String, _ seed: UInt32, _ depth: Int) -> Form {
    let key = clouds[family] == nil ? defaults.cloud : family
    return StripedScaffold(clouds[key]!, seed).finish(key, depth)
}
`;

const target = process.argv[2] ?? '.parity/seeds';
if (process.argv.length > 3) throw Error('Expected at most one new output directory');
const files = {
  'Seed.swift': [scene, base, striped, src('Demo/Benchmark/SeedReplay.swift')].join('\n'),
  'build.sh': src('Demo/Benchmark/seed-build.sh')
};
mkdirSync(target);
for (const [name, body] of Object.entries(files))
  writeFileSync(join(target, name), body, { flag: 'wx' });
const manifest = Object.entries(files).map(([name, body]) => digest(body) + '  ' + name + '\n').join('');
writeFileSync(join(target, 'SHA256SUMS'), manifest, { flag: 'wx' });
console.log(digest(manifest), target);
