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
    @State private var opensAtLogin = HostSettings.opensAtLogin
    @State private var staysReachable = HostSettings.staysReachable
    @State private var allowsLocalNetwork = false

    private var address: String {
        allowsLocalNetwork && controller.network.tailscaleUrl == nil
            ? controller.network.lanUrl ?? controller.network.preferredUrl
            : controller.network.preferredUrl
    }

    private var pairingLink: String { "\(address)/?pin=\(auth.pairingPin)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !controller.permissions.screenRecording || !controller.permissions.accessibility { permissions }
            pairing
            if !auth.sessions.isEmpty { devices }
            options
            if let message = controller.statusMessage {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
            footer
        }
        .padding(18)
        .frame(width: 340)
        .onAppear {
            opensAtLogin = HostSettings.opensAtLogin
            allowsLocalNetwork = HostSettings.allowsLocalNetwork(hasTailscale: controller.network.tailscaleIP != nil)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("MacDeck").font(.headline)
                Text(status).font(.subheadline).foregroundColor(.secondary)
            }
            Spacer()
            Button(controller.paused ? "Resume" : "Pause") { controller.togglePause() }
        }
    }

    private var status: String {
        if controller.paused { return "Paused" }
        if let device = auth.sessions.first(where: \.isConnected) { return "\(device.deviceName) is connected" }
        return "Ready for your devices"
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MacDeck needs your permission to show and control this Mac.").font(.subheadline)
            HStack {
                if !controller.permissions.screenRecording {
                    Button("Allow Screen Recording") { controller.system.requestScreenRecordingPermission() }
                }
                if !controller.permissions.accessibility {
                    Button("Allow Accessibility") { controller.system.requestAccessibilityPermission() }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private var pairing: some View {
        HStack(spacing: 16) {
            if let code = controller.makeQRCode(for: pairingLink) {
                Image(nsImage: code)
                    .interpolation(.none)
                    .resizable()
                    .padding(8)
                    .frame(width: 132, height: 132)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Pairing code")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Pair a device").font(.headline)
                Text("Scan this in MacDeck on your phone or tablet.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(auth.pairingPin)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .textSelection(.enabled)
                Button("Copy Link") { controller.copyURL(pairingLink) }.controlSize(.small)
            }
        }
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your devices").font(.headline)
            ForEach(auth.sessions) { session in
                HStack(spacing: 8) {
                    Circle()
                        .fill(session.isConnected ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                    Text(session.deviceName)
                    Spacer()
                    Button("Remove") { controller.revokeSession(session) }.controlSize(.small)
                }
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Open at login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { HostSettings.opensAtLogin = $0 }
            Toggle("Stay awake when plugged in", isOn: $staysReachable)
                .onChange(of: staysReachable) {
                    HostSettings.staysReachable = $0
                    controller.server.wakefulness.settingsChanged()
                }
            Toggle("Allow Wi-Fi without Tailscale (not encrypted)", isOn: $allowsLocalNetwork)
                .onChange(of: allowsLocalNetwork) { HostSettings.setAllowsLocalNetwork($0) }
            if controller.network.tailscaleUrl == nil {
                Text("Tailscale isn't running, so devices can only connect on this Wi-Fi network.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else if !controller.network.tailscaleServeActive {
                Button("Turn On HTTPS for the Web App") { controller.enableTailscaleHTTPS() }.controlSize(.small)
            }
        }
        .toggleStyle(.checkbox)
    }

    private var footer: some View {
        HStack {
            Button("Update") {
                controller.statusMessage = "Updating MacDeck. It reopens by itself."
                controller.system.triggerSelfUpdate()
            }
            Spacer()
            Button("Quit") {
                controller.server.stop()
                NSApp.terminate(nil)
            }
        }
        .controlSize(.small)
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
        HostSettings.enableLoginItemOnFirstLaunch()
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
