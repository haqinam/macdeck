import Foundation
import AppKit

func parseArgs() -> (port: UInt16, webRoot: URL, headless: Bool, pin: String?) {
    let args = CommandLine.arguments
    var port: UInt16 = 9455
    var webRootPath: String? = ProcessInfo.processInfo.environment["MACDECK_WEB_ROOT"]
    var headless = args.contains("--headless")
    var pin: String? = ProcessInfo.processInfo.environment["MACDECK_PIN"]

    var i = 1
    while i < args.count {
        switch args[i] {
        case "--port":
            if i + 1 < args.count, let p = UInt16(args[i + 1]) { port = p; i += 1 }
        case "--web-root":
            if i + 1 < args.count { webRootPath = args[i + 1]; i += 1 }
        case "--pin":
            if i + 1 < args.count { pin = args[i + 1]; i += 1 }
        case "--headless":
            headless = true
        default:
            break
        }
        i += 1
    }

    let resolvedWebRoot: URL
    if let custom = webRootPath {
        resolvedWebRoot = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
    } else if let bundleRes = Bundle.main.resourceURL?.appendingPathComponent("web-client"),
              FileManager.default.fileExists(atPath: bundleRes.appendingPathComponent("index.html").path) {
        resolvedWebRoot = bundleRes
    } else {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidate1 = cwd.appendingPathComponent("web-client")
        let candidate2 = cwd.deletingLastPathComponent().appendingPathComponent("web-client")
        resolvedWebRoot = FileManager.default.fileExists(atPath: candidate1.path) ? candidate1 : candidate2
    }

    return (port, resolvedWebRoot, headless, pin)
}

let opts = parseArgs()
let controller = AppController(port: opts.port, webRoot: opts.webRoot, customPin: opts.pin)

print("==================================================")
print("  MacDeck Host Agent v2.0.0")
print("  Web Client : \(opts.webRoot.path)")
print("  Pairing PIN: \(controller.auth.pairingPin)")
if let ts = controller.network.tailscaleUrl {
    print("  Tailscale  : \(ts)/?pin=\(controller.auth.pairingPin)")
}
if let lan = controller.network.lanUrl {
    print("  Local WiFi : \(lan)/?pin=\(controller.auth.pairingPin)")
}
print("  Permissions: ScreenRecording=\(controller.permissions.screenRecording), Accessibility=\(controller.permissions.accessibility)")
print("==================================================")

if opts.headless {
    RunLoop.main.run()
} else {
    let app = NSApplication.shared
    let delegate = MenuBarDelegate(controller: controller)
    app.delegate = delegate
    app.run()
}
