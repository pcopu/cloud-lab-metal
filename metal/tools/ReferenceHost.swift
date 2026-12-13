// Validation tool only. No app windows, browser sessions, network or disk cache.
// Compile separately; neither WebKit nor AppKit enters the Metal library.
import AppKit
import Foundation
import WebKit

private func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

@MainActor
private final class Harness: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let output: Capture
    let source: Data
    var web: WKWebView!
    var written = Set<String>()
    var total = 0

    init(output: Capture, source: Data) { self.output = output; self.source = source }

    func start(html: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self, name:"cloudReference")
        web = WKWebView(frame:NSRect(x:0,y:0,width:640,height:360),configuration:config)
        web.navigationDelegate = self
        web.loadHTMLString(html,baseURL:nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        stop("WebKit content process stopped.")
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        if let result = message.body as? String {
            guard result == "done", written.contains("complete.json") else { stop(result) }
            do { try output.seal(backend:"WebGL2/WebKit",source:source) }
            catch { stop(error.localizedDescription) }
            exit(0)
        }
        guard message.frameInfo.isMainFrame,
              let entry = message.body as? [String:String],
              let key = entry["name"], key.range(of:"^[A-Za-z0-9][A-Za-z0-9.-]*$", options:.regularExpression) != nil,
              written.insert(key).inserted, let raw = entry["base64"], let data = Data(base64Encoded:raw)
        else { stop("Unexpected or duplicate WebGL output.") }
        total += data.count
        guard total <= 192 * 1024 * 1024 else { stop("Reference output limit reached.") }
        do {
            try output.emit(key,data)
        } catch { stop(error.localizedDescription) }
    }
}

@main
private struct ReferenceMain {
    @MainActor static func main() {
        let args = CommandLine.arguments
        guard args.count == 5 else { stop("Usage: ReferenceHost reference.html cells.dat request.json output") }
        do {
            let page = try String(contentsOfFile:args[1],encoding:.utf8)
            let noise = try Data(contentsOf:URL(fileURLWithPath:args[2]))
            let frames = try Data(contentsOf:URL(fileURLWithPath:args[3]))
            guard noise.count == 3_538_944, frames.count < 1_000_000 else { stop("Bad replay inputs.") }
            let output = try Capture(URL(fileURLWithPath:args[4],isDirectory:true))
            guard Capture.hash(noise) == CaptureBuild.noise else { stop("Wrong noise tile.") }
            try output.emit("request.json",frames)
            let html = page.replacingOccurrences(of:"__CLOUD_CELLS__",with:noise.base64EncodedString())
                           .replacingOccurrences(of:"__CLOUD_FRAMES__",with:frames.base64EncodedString())
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let runner = Harness(output:output,source:Data(page.utf8))
            runner.start(html:html)
            DispatchQueue.main.asyncAfter(deadline:.now()+180) { stop("Offline WebGL reference timeout.") }
            app.run()
        } catch { stop(error.localizedDescription) }
    }
}
