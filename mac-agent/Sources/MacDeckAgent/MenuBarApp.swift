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

struct MenuBarPopoverView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var auth: AuthManager

    var pairingLink: String {
        "\(controller.network.preferredUrl)/?pin=\(auth.pairingPin)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "macbook.and.iphone")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacDeck Host")
                        .font(.headline)
                    Text(controller.paused ? "Remote Control Paused" : "Ready on port \(controller.port)")
                        .font(.caption)
                        .foregroundColor(controller.paused ? .orange : .green)
                }
                Spacer()
                Button(controller.paused ? "Resume" : "Pause") {
                    controller.togglePause()
                }
                .controlSize(.small)
            }

            Divider()

            // Permissions check
            if !controller.permissions.screenRecording || !controller.permissions.accessibility {
                VStack(alignment: .leading, spacing: 6) {
                    Text("macOS Permissions Needed")
                        .font(.caption.bold())
                        .foregroundColor(.orange)
                    if !controller.permissions.screenRecording {
                        Button("Grant Screen Recording") {
                            controller.system.requestScreenRecordingPermission()
                        }
                        .controlSize(.small)
                    }
                    if !controller.permissions.accessibility {
                        Button("Grant Accessibility Control") {
                            controller.system.requestAccessibilityPermission()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(8)
            }

            // QR Code & Pairing PIN
            HStack(alignment: .top, spacing: 12) {
                if let qr = controller.makeQRCode(for: pairingLink) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 112, height: 112)
                        .background(Color.white)
                        .cornerRadius(8)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("PAIRING PIN")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                    Text(auth.pairingPin)
                        .font(.system(size: 24, weight: .bold, design: .monospaced))
                    Button("New PIN") { auth.rotatePin() }
                        .controlSize(.mini)
                    Button("Copy Pairing URL") { controller.copyURL(pairingLink) }
                        .controlSize(.mini)
                }
            }

            // Network / Tailscale
            VStack(alignment: .leading, spacing: 4) {
                if let ts = controller.network.tailscaleUrl {
                    HStack {
                        Label("Tailscale", systemImage: "network")
                            .font(.caption.bold())
                        Spacer()
                        Button("Copy") { controller.copyURL(ts) }
                            .controlSize(.mini)
                    }
                    Text(ts)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                    if !controller.network.tailscaleServeActive {
                        Button("Enable Tailscale HTTPS (PWA Ready)") {
                            controller.enableTailscaleHTTPS()
                        }
                        .controlSize(.small)
                    }
                } else {
                    Text("Tailscale not detected — LAN mode active")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let lan = controller.network.lanUrl {
                    HStack {
                        Text("LAN: \(lan)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Copy") { controller.copyURL(lan) }
                            .controlSize(.mini)
                    }
                }
            }

            if let msg = controller.statusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Divider()

            // Paired Devices
            VStack(alignment: .leading, spacing: 4) {
                Text("Paired Devices (\(auth.sessions.count))")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                if auth.sessions.isEmpty {
                    Text("Scan QR code on iPhone or Galaxy Z Fold 7")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(auth.sessions) { session in
                        HStack {
                            Circle()
                                .fill(session.isConnected ? Color.green : Color.gray)
                                .frame(width: 7, height: 7)
                            Text(session.deviceName)
                                .font(.caption)
                            Spacer()
                            Button("Revoke") { controller.revokeSession(session) }
                                .controlSize(.mini)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("Refresh") { controller.refresh() }
                    .controlSize(.small)
                Button("Update") {
                    controller.statusMessage = "Updating MacDeck (~15s)..."
                    controller.system.triggerSelfUpdate()
                }
                .controlSize(.small)
                Spacer()
                Button("Quit MacDeck") {
                    controller.server.stop()
                    NSApp.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}

final class MenuBarDelegate: NSObject, NSApplicationDelegate {
    let controller: AppController
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()

    init(controller: AppController) {
        self.controller = controller
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            btn.image = NSImage(systemSymbolName: "macbook.and.iphone", accessibilityDescription: "MacDeck")
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }
        self.statusItem = item

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(controller: controller, auth: controller.auth)
        )
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let btn = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            controller.refresh()
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
