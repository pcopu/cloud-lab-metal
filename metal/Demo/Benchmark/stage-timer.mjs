// Attach counter samples to the existing encoders in an isolated binary.
// The regular timing executable and the shipping renderer remain uninstrumented.
export function instrument(text,read) {
  function once(a,b) {
    if(text.split(a).length!==2) throw Error('Drift: '+a);
    text = text.replace(a,()=>b);
  }
  once('final class Resources {','final class Resources {\n    var stageTimer: CloudStageTimer?');
  once('_ target: MTLTexture, clear: Bool = false) throws -> MTLRenderCommandEncoder','_ target: MTLTexture, clear: Bool = false, lens: Bool? = nil) throws -> MTLRenderCommandEncoder');
  once('        color.storeAction = .store\n        return try required(command.makeRenderCommandEncoder(descriptor:pass),"render encoder")','        color.storeAction = .store\n        if let lens { stageTimer?.mark(pass,lens:lens) }\n        return try required(command.makeRenderCommandEncoder(descriptor:pass),"render encoder")');
  once('let render = try encoder(command,target)','let render = try encoder(command,target,lens:false)');
  once('let lens = try encoder(command,destination)','let lens = try encoder(command,destination,lens:true)');
  once('let encoder = try required(command.makeBlitCommandEncoder(),"mipmap generator")',
  `let encoder: MTLBlitCommandEncoder
        if texture.textureType == .type2D, let pass = stageTimer?.historyPass() {
            encoder = try required(command.makeBlitCommandEncoder(descriptor:pass),"marked mipmap generator")
        } else {
            encoder = try required(command.makeBlitCommandEncoder(),"mipmap generator")
        }`);
  once('let ready = clock()-begin\n        var records',`let ready = clock()-begin
        let profile = CloudStageTimer(device:device,frames:plan.frames.count)
        renderer.resources?.stageTimer = profile
        var records`);
  once('        renderer.dispose()\n        try finish(["backend":"Metal","device":device.name,"ready":ready,"records":records])',
  `        let marks = profile.report()
        renderer.dispose()
        try finish(["backend":"Metal","device":device.name,"ready":ready,"records":records,"stageDiagnostic":marks])`);
  once('result["variant"] = variant','result["variant"] = report["stageDiagnostic"] == nil ? variant : variant + "-stages"');
  return text+'\n'+read('Demo/Benchmark/CloudStageTimer.swift');
}
