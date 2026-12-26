import SwiftUI

/// MacDeck on the Mac, shown from the menu bar and in the window that opens on first run.
struct HostPanel: View {
    static let width: CGFloat = 348

    @ObservedObject var controller: AppController
    @ObservedObject var auth: AuthManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var openness = 0.0
    @State private var pairsAnother = false
    @State private var showsSettings = false
    @State private var opensAtLogin = HostSettings.opensAtLogin
    @State private var staysReachable = HostSettings.staysReachable
    @State private var allowsLocalNetwork = false

    private let markHeight: CGFloat = 124
    private let topPadding: CGFloat = 26

    var body: some View {
        VStack(spacing: 14) {
            hero
            if needsPermission {
                permissions
            } else {
                if auth.sessions.isEmpty || pairsAnother { pairing }
                if !auth.sessions.isEmpty { devices }
            }
            if showsSettings { settings }
            if let message = controller.statusMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            footer
        }
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                Color.black.opacity(0.45)
                CreaseGlow(light: openness, crease: topPadding + markHeight * FoldingMac.creaseHeight)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .tint(Palette.violet)
        .onAppear(perform: appear)
        .onChange(of: controller.paused) { _ in settleLid() }
        .onChange(of: auth.sessions.count) { _ in pairsAnother = false }
        .task {
            // Permissions are granted in System Settings, which doesn't tell us when it happens.
            while !Task.isCancelled {
                controller.refreshPermissions()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private var needsPermission: Bool {
        !controller.permissions.screenRecording || !controller.permissions.accessibility
    }

    private var connected: ConnectedSession? { auth.sessions.first(where: \.isConnected) }

    private func appear() {
        opensAtLogin = HostSettings.opensAtLogin
        staysReachable = HostSettings.staysReachable
        allowsLocalNetwork = HostSettings.allowsLocalNetwork(hasTailscale: controller.network.tailscaleIP != nil)
        openness = reduceMotion ? (controller.paused ? 0 : 1) : 0
        settleLid()
    }

    private func settleLid() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.75, dampingFraction: 0.72)) {
            openness = controller.paused ? 0 : 1
        }
    }

    // MARK: - Status

    private var hero: some View {
        VStack(spacing: 14) {
            FoldingMac(openness: openness, isInUse: connected != nil)
                .frame(width: 190, height: markHeight)
            VStack(spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 4)
    }

    private var title: String {
        if needsPermission { return "Welcome to MacDeck" }
        if controller.paused { return "Paused" }
        if connected != nil { return "Connected" }
        return auth.sessions.isEmpty ? "Your Mac, in your hands" : "Ready"
    }

    private var detail: String {
        if needsPermission { return "Allow two things, and your Mac is ready to go anywhere with you." }
        if controller.paused { return "Your devices can't see or control this Mac." }
        if let connected { return connected.deviceName }
        return auth.sessions.isEmpty ? "Open MacDeck on your phone or tablet and scan this code." : "Open MacDeck on any of your devices."
    }

    // MARK: - First run

    private var permissions: some View {
        VStack(spacing: 0) {
            permissionRow("Screen Recording", detail: "Shows your screen on your device", symbol: "macwindow",
                          isAllowed: controller.permissions.screenRecording) {
                controller.system.requestScreenRecordingPermission()
            }
            Divider().padding(.leading, 46)
            permissionRow("Accessibility", detail: "Moves the pointer and types for you", symbol: "cursorarrow",
                          isAllowed: controller.permissions.accessibility) {
                controller.system.requestAccessibilityPermission()
            }
        }
        .glassPanel()
    }

    private func permissionRow(_ name: String, detail: String, symbol: String, isAllowed: Bool, allow: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isAllowed {
                Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel("Allowed")
            } else {
                Button("Allow", action: allow).glassButton().accessibilityLabel("Allow \(name)")
            }
        }
        .padding(12)
    }

    // MARK: - Pairing

    private var address: String {
        allowsLocalNetwork && controller.network.tailscaleUrl == nil
            ? controller.network.lanUrl ?? controller.network.preferredUrl
            : controller.network.preferredUrl
    }

    private var pairing: some View {
        let link = "\(address)/?pin=\(auth.pairingPin)"
        return HStack(spacing: 16) {
            if let code = controller.makeQRCode(for: link) {
                Image(nsImage: code)
                    .interpolation(.none)
                    .resizable()
                    .padding(9)
                    .frame(width: 136, height: 136)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Pairing code")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Or type").font(.callout).foregroundStyle(.secondary)
                Text(auth.pairingPin)
                    .font(.system(size: 25, weight: .semibold))
                    .monospacedDigit()
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                Button("Copy Link") { controller.copyURL(link) }.glassButton()
            }
            .padding(.vertical, 4)
            Spacer(minLength: 0)
        }
        .frame(height: 136)
        .padding(12)
        .glassPanel(cornerRadius: 26)
    }

    private var devices: some View {
        VStack(spacing: 0) {
            ForEach(auth.sessions) { session in
                HStack(spacing: 10) {
                    Circle()
                        .fill(session.isConnected ? Color.white : .white.opacity(0.25))
                        .frame(width: 7, height: 7)
                        .shadow(color: .white.opacity(session.isConnected ? 0.9 : 0), radius: 5)
                        .accessibilityLabel(session.isConnected ? "Connected" : "Not connected")
                    Text(session.deviceName).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Remove") { controller.revokeSession(session) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Remove \(session.deviceName)")
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                Divider().padding(.leading, 31)
            }
            Button {
                withAnimation(reduceMotion ? nil : .smoothPanel) { pairsAnother.toggle() }
            } label: {
                Text(pairsAnother ? "Hide Pairing Code" : "Pair Another Device")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 31)
                    .frame(height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .glassPanel()
    }

    // MARK: - Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            option("Open at login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { HostSettings.opensAtLogin = $0 }
            option("Stay awake when plugged in", isOn: $staysReachable)
                .onChange(of: staysReachable) {
                    HostSettings.staysReachable = $0
                    controller.server.wakefulness.settingsChanged()
                }
            option("Allow Wi-Fi without Tailscale", detail: "This traffic isn't encrypted.", isOn: $allowsLocalNetwork)
                .onChange(of: allowsLocalNetwork) { HostSettings.setAllowsLocalNetwork($0) }
            if controller.network.tailscaleUrl != nil, !controller.network.tailscaleServeActive {
                Button("Turn On HTTPS for the Web App") { controller.enableTailscaleHTTPS() }.glassButton()
            }
            Button("Update MacDeck") {
                controller.statusMessage = "Updating MacDeck. It reopens by itself."
                controller.system.triggerSelfUpdate()
            }
            .glassButton()
        }
        .padding(14)
        .glassPanel()
    }

    private func option(_ name: String, detail: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(controller.paused ? "Resume" : "Pause") { controller.togglePause() }
            Spacer()
            Button(showsSettings ? "Hide Settings" : "Settings") {
                withAnimation(reduceMotion ? nil : .smoothPanel) { showsSettings.toggle() }
            }
            Button("Quit") {
                controller.server.stop()
                NSApp.terminate(nil)
            }
        }
        .glassButton()
    }
}

private extension Animation {
    static let smoothPanel = Animation.spring(response: 0.4, dampingFraction: 0.9)
}
