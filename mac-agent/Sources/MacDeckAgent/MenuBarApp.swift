import Foundation
import AppKit
import SwiftUI
import CoreImage.CIFilterBuiltins

final class AppController: ObservableObject {
    let port: UInt16
    let auth: AuthManager
    let input: InputController
    let system: SystemController
    let streamer: ScreenStreamer
    let server: WebServer

    @Published var paused: Bool = false
    @Published var network: NetworkInfo
    @Published var permissions: PermissionsInfo
    @Published var statusMessage: String?

    init(port: UInt16, webRoot: URL, customPin: String?) {
        self.port = port
        self.auth = AuthManager(customPin: customPin)
        self.input = InputController()
        self.system = SystemController(input: input)
        self.streamer = ScreenStreamer()
        self.server = WebServer(port: port, webRoot: webRoot, auth: auth, input: input, system: system, streamer: streamer)
        self.network = server.networkInfo
        self.permissions = system.permissions()

        do {
            try server.start()
        } catch {
            self.statusMessage = "Server error: \(error.localizedDescription)"
        }
    }

    func refresh() {
        server.refreshNetworkInfo()
        network = server.networkInfo
        permissions = system.permissions()
    }

    func refreshPermissions() {
        let current = system.permissions()
        if current != permissions { permissions = current }
    }

    func togglePause() {
        paused.toggle()
        server.isPaused = paused
    }

    func enableTailscaleHTTPS() {
        let result = TailscaleDiscovery.enableTailscaleServe(port: Int(port))
        statusMessage = result.ok ? "Tailscale HTTPS enabled!" : result.output
        refresh()
    }

    func copyURL(_ url: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url, forType: .string)
        statusMessage = "Copied URL to clipboard"
    }

    func revokeSession(_ session: ConnectedSession) {
        if let token = auth.revoke(sessionId: session.id) {
            server.disconnectToken(token)
        }
    }

    func makeQRCode(for string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 7, y: 7))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 168, height: 168))
    }
}

final class MenuBarDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let controller: AppController
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var window: NSWindow?

    init(controller: AppController) {
        self.controller = controller
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        HostSettings.enableLoginItemOnFirstLaunch()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            btn.image = NSImage(systemSymbolName: "macbook.and.iphone", accessibilityDescription: "MacDeck")
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }
        self.statusItem = item

        let permissions = controller.permissions
        if controller.auth.sessions.isEmpty || !permissions.screenRecording || !permissions.accessibility {
            showWindow()
        }
    }

    /// Opening MacDeck again from Finder or Spotlight shows it, for menu bars too full to find it in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    private func panel() -> NSHostingController<HostPanel> {
        let host = NSHostingController(rootView: HostPanel(controller: controller, auth: controller.auth))
        host.sizingOptions = .preferredContentSize
        return host
    }

    private func showWindow() {
        controller.refresh()
        if window == nil {
            let host = panel()
            let made = NSWindow(contentViewController: host)
            made.styleMask = [.titled, .closable, .fullSizeContentView]
            made.title = "MacDeck"
            made.titleVisibility = .hidden
            made.titlebarAppearsTransparent = true
            made.isMovableByWindowBackground = true
            made.isReleasedWhenClosed = false
            made.appearance = NSAppearance(named: .darkAqua)
            made.isOpaque = false
            made.backgroundColor = .clear
            made.delegate = self
            let backdrop = NSVisualEffectView(frame: host.view.bounds)
            backdrop.material = .hudWindow
            backdrop.blendingMode = .behindWindow
            backdrop.state = .active
            backdrop.autoresizingMask = [.width, .height]
            made.contentView?.superview?.addSubview(backdrop, positioned: .below, relativeTo: made.contentView)
            made.center()
            window = made
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { window = nil }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let btn = statusItem?.button else { return }
        if let popover, popover.isShown {
            popover.performClose(sender)
            return
        }
        controller.refresh()
        let shown = NSPopover()
        shown.behavior = .transient
        shown.appearance = NSAppearance(named: .darkAqua)
        shown.contentViewController = panel()
        shown.delegate = self
        shown.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        popover = shown
        NSApp.activate(ignoringOtherApps: true)
    }

    // A closed panel is let go, so it isn't kept up to date while nobody is looking.
    func popoverDidClose(_ notification: Notification) { popover = nil }
}
