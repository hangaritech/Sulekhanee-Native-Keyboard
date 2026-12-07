import Cocoa
import InputMethodKit

enum SulekhaneePaths {
    static var appSupportDir: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Sulekhanee", isDirectory: true)
    }

    static func customKeysURL(for langId: String) -> URL {
        return appSupportDir.appendingPathComponent("keys_\(langId.lowercased()).txt")
    }
}

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: IMKServer?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundleId = Bundle.main.bundleIdentifier ?? "org.computeraccess.inputmethod.Sulekhanee"
        let connName = Bundle.main.object(forInfoDictionaryKey: "InputMethodConnectionName") as? String
            ?? "Sulekhanee_1_Connection"
        server = IMKServer(name: connName, bundleIdentifier: bundleId)
    }
}
