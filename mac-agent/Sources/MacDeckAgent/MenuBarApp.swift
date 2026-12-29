import Foundation
import AppKit
import SwiftUI
import Combine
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
    /// What keeps devices from connecting, if anything does.
    @Published private(set) var problem: String?
    /// The outcome of something the person just did.
    @Published private(set) var statusMessage: String?
    @Published private(set) var assistant = AssistantStatus()
    private var pairingCode: (link: String, image: NSImage)?

    init(port: UInt16, webRoot: URL, customPin: String?) {
        self.port = port
        self.auth = AuthManager(customPin: customPin)
        self.input = InputController()
        self.system = SystemController(input: input)
        self.streamer = ScreenStreamer()
        self.server = WebServer(port: port, webRoot: webRoot, auth: auth, input: input, system: system, streamer: streamer)
        self.network = server.networkInfo
        self.permissions = system.permissions()

        server.onNetworkChange = { [weak self] network in
            DispatchQueue.main.async { self?.network = network }
        }
        server.onProblem = { [weak self] problem in
            DispatchQueue.main.async { if self?.problem != problem { self?.problem = problem } }
        }
        server.assistant.onChange = { [weak self] status in
            self?.server.broadcast(status)
            DispatchQueue.main.async { if self?.assistant != status { self?.assistant = status } }
        }
        server.start()
    }

    func refresh() {
        server.refreshNetworkInfo()
        refreshPermissions()
    }

    func refreshPermissions() {
        let current = system.permissions()
        if current != permissions { permissions = current }
    }

    func togglePause() {
        paused.toggle()
        server.setPaused(paused)
    }

    /// Shows a message for long enough to read it.
    func say(_ message: String) {
        statusMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.statusMessage == message { self?.statusMessage = nil }
        }
    }

    /// macOS often applies Screen Recording only to a fresh start. The new copy closes this one.
    func reopen() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    func update() {
        if SystemController.isDownload {
            SystemController.openDownloadPage()
            say("Download the new version and put it in Applications.")
            return
        }
        statusMessage = "Looking for a newer version. MacDeck reopens by itself if there is one."
        system.triggerSelfUpdate { reason in
            DispatchQueue.main.async { [weak self] in self?.say(reason) }
        }
    }

    func enableTailscaleHTTPS() {
        say("Asking Tailscale to turn on HTTPS")
        let port = Int(port)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = TailscaleDiscovery.enableTailscaleServe(port: port)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.say(result.ok ? "HTTPS is on." : result.output.isEmpty ? "Tailscale didn't answer. Try again." : result.output)
                self.refresh()
            }
        }
    }

    func copyURL(_ url: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url, forType: .string)
        say("Link copied")
    }

    func revokeSession(_ session: ConnectedSession) {
        if let token = auth.revoke(sessionId: session.id) {
            server.disconnectToken(token)
        }
    }

    func makeQRCode(for string: String) -> NSImage? {
        if let pairingCode, pairingCode.link == string { return pairingCode.image }
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 7, y: 7))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: 168, height: 168))
        pairingCode = (string, image)
        return image
    }
}

final class MenuBarDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let controller: AppController
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var window: NSWindow?
    private var iconUpdates: AnyCancellable?

    init(controller: AppController) {
        self.controller = controller
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        HostSettings.enableLoginItemOnFirstLaunch()
        Keeper.appOpened()
        Keeper.follow(opensAtLogin: HostSettings.opensAtLogin)
        Keeper.repairIfStuck()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }
        self.statusItem = item
        iconUpdates = controller.$paused.combineLatest(controller.auth.$sessions)
            .map { paused, sessions in MenuBarIcon(isPaused: paused, isInUse: sessions.contains(where: \.isConnected)) }
            .removeDuplicates()
            .sink { [weak item] in item?.button?.image = $0.image }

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

    func applicationWillTerminate(_ notification: Notification) { controller.server.stop() }

    private func panel(isInWindow: Bool) -> NSHostingController<HostPanel> {
        let host = NSHostingController(rootView: HostPanel(controller: controller, auth: controller.auth, isInWindow: isInWindow))
        // A popover follows the preferred size. A window follows the limits, which here are equal.
        host.sizingOptions = isInWindow ? [.standardBounds, .preferredContentSize] : .preferredContentSize
        return host
    }

    private func showWindow() {
        controller.refresh()
        if window == nil {
            let made = NSWindow(contentViewController: panel(isInWindow: true))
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
        shown.contentViewController = panel(isInWindow: false)
        shown.delegate = self
        shown.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        popover = shown
        NSApp.activate(ignoringOtherApps: true)
    }

    // A closed panel is let go, so it isn't kept up to date while nobody is looking.
    func popoverDidClose(_ notification: Notification) { popover = nil }
}

/// The folding Mac at menu bar size: lid up when ready, lit when a device is using it, shut when paused.
struct MenuBarIcon: Equatable {
    let isPaused: Bool
    let isInUse: Bool

    var image: NSImage {
        let isPaused = isPaused, isInUse = isInUse
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 2, width: 18, height: 2), xRadius: 1, yRadius: 1).fill()
            if isPaused {
                NSBezierPath(roundedRect: NSRect(x: 2.5, y: 5.2, width: 15, height: 1.6), xRadius: 0.8, yRadius: 0.8).fill()
            } else {
                let lid = NSBezierPath(roundedRect: NSRect(x: 3.7, y: 5.7, width: 12.6, height: 8.3), xRadius: 1.8, yRadius: 1.8)
                lid.lineWidth = 1.4
                lid.stroke()
                if isInUse { lid.fill() }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = isPaused ? "MacDeck, paused" : isInUse ? "MacDeck, connected" : "MacDeck"
        return image
    }
}
