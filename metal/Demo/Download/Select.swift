#if os(macOS)
import AppKit

@MainActor
private enum SelectSource {
    static let preference = "LastVerifiedSource"

    static func open() -> Bool {
        let settings = UserDefaults.standard
        if let url = settings.url(forKey:preference) {
            do { try LocalSession.load(url); return true }
            catch { settings.removeObject(forKey:preference) }
        }
        let dialog = NSOpenPanel()
        dialog.canCreateDirectories = false
        dialog.canChooseFiles = false
        dialog.canChooseDirectories = true
        dialog.allowsMultipleSelection = false
        dialog.resolvesAliases = false
        dialog.title = "Choose Cloud Lab source"
        dialog.message = "Select your local copy of Cloud Lab (f248776), containing engine and examples. The app checks it offline and remembers this folder. Nothing is downloaded."
        dialog.prompt = "Use this folder"
        while dialog.runModal() == .OK, let url = dialog.url {
            do {
                try LocalSession.load(url)
                settings.set(url,forKey:preference)
                return true
            } catch {
                let alert = NSAlert()
                alert.messageText = "This folder can’t be used."
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle:"Choose Another")
                alert.addButton(withTitle:"Cancel")
                if alert.runModal() != .alertFirstButtonReturn { return false }
            }
        }
        return false
    }
}
#endif
