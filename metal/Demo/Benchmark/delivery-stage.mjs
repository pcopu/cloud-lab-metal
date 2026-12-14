// Isolate queue depth from render cost. This benchmark-only adapter consumes
// the sealed, instrumented current arm of realtime-stage.mjs --share-noise.
// It never changes a camera, shader, resolution or engine scheduling decision.
import { strict as assert } from 'node:assert';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { digest } from '../../tools/pin.mjs';

const [input, target] = process.argv.slice(2);
assert(input && target && process.argv.length===4,'Expected a shared-noise realtime stage and an empty output path');
function read(name, pin) {
  const content=readFileSync(join(input,name),'utf8');
  assert.equal(digest(content),pin,'Re-audit changed live harness: '+name);
  return content;
}
function change(s,before,after) {
  assert.equal(s.split(before).length,2,'Missing or repeated hook: '+before);
  return s.replace(before,()=>after);
}

let sky=read('After.swift','ad2e90adbe424021111884bddcd1db3125d9647490d8235b230c07601ae3163d');
sky=change(sky,'        surface.isOpaque = true',`        surface.isOpaque = true
        if Delivery.request == .duo { surface.maximumDrawableCount = 2 }
        Delivery.verifiedDepth = surface.maximumDrawableCount`);
sky=change(sky,'            let clock = displayLink(target:self,selector:#selector(onDisplayRefresh(_:)))',`            if let latency = Delivery.request.frames {
                let clock = CAMetalDisplayLink(metalLayer:surface)
                clock.preferredFrameLatency = latency
                clock.delegate = self
                Delivery.requestedFrames = clock.preferredFrameLatency
                clock.add(to:.main,forMode:.common)
                cancelClock = { clock.invalidate() }
                return
            }
            let clock = displayLink(target:self,selector:#selector(onDisplayRefresh(_:)))`);
sky=change(sky,'private func advance(now: CFTimeInterval) {',
    'private func advance(now: CFTimeInterval, supplied: CAMetalDrawable? = nil) {');
sky=change(sky,'guard let drawable = surface.nextDrawable() else {',
    'guard let drawable = supplied ?? surface.nextDrawable() else {');
sky=change(sky,'                command.present(drawable)\n            }',`                if supplied == nil { command.present(drawable) }
            }
            // CloudRenderer.draw commits its buffer before returning. A Metal
            // display link must present its own drawable *after* that commit.
            supplied?.present()`);
// The test runs on the main run loop only, as does Sky's existing clock.
sky+='\n'+`#if os(macOS)
enum Delivery: String {
    case standard, duo, metal1, metal2
    @MainActor static let request = Delivery(rawValue:CommandLine.arguments[1])!
    @MainActor static var verifiedDepth = 0
    @MainActor static var requestedFrames: Float = 0
    @MainActor static var suppliedCount = 0
    var frames: Float? {
        switch self {
        case .standard, .duo: return nil
        case .metal1: return 1
        case .metal2: return 2
        }
    }
}

@available(macOS 14.0, *)
extension Sky: @preconcurrency CAMetalDisplayLinkDelegate {
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        precondition(Thread.isMainThread)
        Delivery.suppliedCount += 1
        advance(now:update.targetPresentationTimestamp,supplied:update.drawable)
    }
}
#endif
`;

let live=read('Live.swift','292f1937cf5ad4a255233d72dde89fc8f45ba3f7c26178ad7cd1b4b54a681896');
const end=live.indexOf('\n#if os(macOS)\n@MainActor\nprivate final class Browser:');
assert(end>0);
live=live.slice(0,end).replace('import WebKit\n','');
const start=live.indexOf('            if CommandLine.arguments.count == 2');
const finish=live.indexOf('        } catch { Probe.fail(error.localizedDescription) }',start);
assert(start>0 && finish>start);
live=live.slice(0,start)+`            guard #available(macOS 14.0, *), CommandLine.arguments.count == 2,
                  Delivery(rawValue:CommandLine.arguments[1]) != nil,
                  let device = MTLCreateSystemDefaultDevice()
                else { Probe.fail("Expected standard, duo, metal1 or metal2 and macOS 14+ with Metal.") }
            try Live.shared.launch(device)
            app.run()
`+live.slice(finish);
live=change(live,'        output["engine"] = flightEngineSHA',`        output["engine"] = flightEngineSHA
        output["clockMode"] = Delivery.request.rawValue
        output["drawableLimit"] = Delivery.verifiedDepth
        output["requestedFrames"] = Delivery.requestedFrames
        output["suppliedCount"] = Delivery.suppliedCount`);
assert(!live.includes('Browser') && !live.includes('WKWebView'));
let assemble=read('assemble.sh','ec2cde35e3a52496736326714e4b3e05ac280632fdfe710ee5d24a4f412ee17b');
assemble=change(assemble,'cp "$fixture/reference.html" .\nfor name in Before After; do','for name in After; do');

mkdirSync(target);
const sums=[];
for(const [name,body] of [['After.swift',sky],['Live.swift',live],['assemble.sh',assemble]]) {
  writeFileSync(join(target,name),body,{flag:'wx'});
  sums.push(digest(body)+'  '+name);
}
writeFileSync(join(target,'SHA256SUMS'),sums.join('\n')+'\n',{flag:'wx'});
