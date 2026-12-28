import SwiftUI

/// MacDeck on the Mac, shown from the menu bar and in the window that opens on first run.
struct HostPanel: View {
    static let width: CGFloat = 348

    @ObservedObject var controller: AppController
    @ObservedObject var auth: AuthManager
    /// The window has no backdrop of its own, and its title bar already leaves room at the top.
    let isInWindow: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let markHeight: CGFloat = 124
    private var topPadding: CGFloat { isInWindow ? 2 : 26 }

    @State private var openness = 0.0
    @State private var pairsAnother = false
    @State private var showsSettings = false
    @State private var askedForScreen = false
    @State private var opensAtLogin = false
    @State private var staysReachable = true
    @State private var allowsLocalNetwork = false

    var body: some View {
        GlassGroup { sections }
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
        .padding(.bottom, 14)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        // Behind the glass rather than among it, so the panels pick up its light.
        .background(alignment: .top) {
            CreaseGlow(light: openness).frame(height: markHeight).padding(.top, topPadding)
        }
        .background { backdrop.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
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

    private var sections: some View {
        VStack(spacing: 14) {
            hero
            if let task = controller.assistant.task, !task.isOver { assistantTask(task) }
            if showsSettings {
                settings
            } else if needsPermission {
                permissions
            } else {
                if auth.sessions.isEmpty || pairsAnother { pairing }
                if !auth.sessions.isEmpty { devices }
            }
            if let message = controller.statusMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
            footer
        }
    }

    private var backdrop: some View {
        ZStack {
            if isInWindow { WindowBackdrop() }
            Color.black.opacity(reduceTransparency ? 1 : 0.45)
        }
    }

    private var needsPermission: Bool {
        !controller.permissions.screenRecording || !controller.permissions.accessibility
    }

    private var connected: ConnectedSession? { auth.sessions.first(where: \.isConnected) }

    private func appear() {
        opensAtLogin = HostSettings.opensAtLogin
        staysReachable = HostSettings.staysReachable
        allowsLocalNetwork = HostSettings.allowsLocalNetwork(hasTailscale: TailscaleDiscovery.isInstalled)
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
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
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
        if controller.problem != nil { return "Can't Connect" }
        if needsPermission { return auth.sessions.isEmpty ? "Welcome to MacDeck" : "Permission Needed" }
        if controller.paused { return "Paused" }
        if connected != nil { return "Connected" }
        return auth.sessions.isEmpty ? "Your Mac, in your hands" : "Ready"
    }

    private var detail: String {
        if let problem = controller.problem { return problem }
        if needsPermission {
            let needsBoth = !controller.permissions.screenRecording && !controller.permissions.accessibility
            return "Allow \(needsBoth ? "two things" : "one more thing"), and your Mac is ready to go anywhere with you."
        }
        if controller.paused { return "Your devices can't see or control this Mac." }
        if let connected { return connected.deviceName }
        if !auth.sessions.isEmpty { return "Open MacDeck on any of your devices." }
        return canBeReached ? "Open MacDeck on your phone or tablet and scan this code." : "One step left before you can pair a device."
    }

    // MARK: - Ask Your Mac

    /// Whoever is at the Mac can see what NOCA is doing on it, and stop it.
    private func assistantTask(_ task: AssistantStatus.Task) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.title3).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.request).fontWeight(.medium).lineLimit(2)
                Text(task.ask == nil ? (task.state == .paused ? "Paused" : task.doing) : "Waiting for an answer on your device")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button("Stop") { controller.server.assistant.stop() }
                .buttonStyle(PanelButtonStyle())
                .accessibilityLabel("Stop the task")
        }
        .padding(12)
        .glassPanel()
    }

    // MARK: - First run

    private var permissions: some View {
        VStack(spacing: 0) {
            permissionRow("Screen Recording", detail: "Shows your screen on your device", symbol: "macwindow",
                          isAllowed: controller.permissions.screenRecording) {
                controller.system.requestScreenRecordingPermission()
                askedForScreen = true
            }
            Divider().padding(.leading, 46)
            permissionRow("Accessibility", detail: "Moves the pointer and types for you", symbol: "cursorarrow",
                          isAllowed: controller.permissions.accessibility) {
                controller.system.requestAccessibilityPermission()
            }
            if askedForScreen, !controller.permissions.screenRecording {
                Divider().padding(.leading, 46)
                HStack {
                    Text("Already allowed it?").font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Reopen MacDeck") { controller.reopen() }.buttonStyle(PanelButtonStyle())
                }
                .padding(12)
                .padding(.leading, 34)
            }
        }
        .glassPanel()
    }

    private func permissionRow(_ name: String, detail: String, symbol: String, isAllowed: Bool, allow: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isAllowed {
                Image(systemName: "checkmark").fontWeight(.semibold).accessibilityLabel("Allowed")
            } else {
                Button("Allow", action: allow).buttonStyle(PanelButtonStyle()).accessibilityLabel("Allow \(name)")
            }
        }
        .padding(12)
    }

    // MARK: - Pairing

    private var canBeReached: Bool { controller.network.tailscaleIP != nil || allowsLocalNetwork }

    @ViewBuilder private var pairing: some View {
        let network = controller.network
        if !canBeReached {
            Text("Turn on Tailscale to pair a device, or allow Wi-Fi in Settings.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(16)
                .glassPanel()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                pairingCode(link: "\(network.preferredUrl)/?pin=\(auth.pairingPin)", address: network.typedAddress)
                if network.tailscaleIP == nil {
                    Text("Works on this Wi-Fi only. Turn on Tailscale to use your Mac from anywhere.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .glassPanel(cornerRadius: 26)
        }
    }

    private func pairingCode(link: String, address: String) -> some View {
        HStack(spacing: 16) {
            if let code = controller.makeQRCode(for: link) {
                Image(nsImage: code)
                    .interpolation(.none)
                    .resizable()
                    .padding(9)
                    .frame(width: 136, height: 136)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Pairing code. Scan it with MacDeck on your phone or tablet.")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Or type").font(.callout).foregroundStyle(.secondary)
                Text(address)
                    .font(.caption)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .textSelection(.enabled)
                Text(auth.pairingPin)
                    .font(.system(size: 25, weight: .semibold))
                    .monospacedDigit()
                    .textSelection(.enabled)
                    // One digit at a time, not as a number in the hundred thousands.
                    .accessibilityLabel(auth.pairingPin.map(String.init).joined(separator: " "))
                Spacer(minLength: 0)
                Button("Copy Link") { controller.copyURL(link) }.buttonStyle(PanelButtonStyle())
            }
            .padding(.vertical, 2)
            Spacer(minLength: 0)
        }
        .frame(height: 136)
    }

    private let deviceRowHeight: CGFloat = 38

    private var devices: some View {
        VStack(spacing: 0) {
            if auth.sessions.count > 4 {
                // Half a row shows that there is more to scroll to.
                ScrollView { deviceRows }.frame(height: deviceRowHeight * 4.5)
            } else {
                deviceRows
            }
            Button {
                withAnimation(reduceMotion ? nil : .smoothPanel) { pairsAnother.toggle() }
            } label: {
                Text(pairsAnother ? "Hide Pairing Code" : "Pair Another Device")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 31)
                    .frame(height: deviceRowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .glassPanel()
    }

    private var deviceRows: some View {
        VStack(spacing: 0) {
            ForEach(auth.sessions.filter(\.isConnected) + auth.sessions.filter { !$0.isConnected }) { session in
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color.white.opacity(session.isConnected ? 1 : 0.25))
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
                .frame(height: deviceRowHeight)
                Divider().padding(.leading, 31)
            }
        }
    }

    // MARK: - Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            option("Open at login", detail: "Also reopens MacDeck if it crashes.", isOn: Binding(get: { opensAtLogin }, set: {
                HostSettings.opensAtLogin = $0
                // macOS has the last word on this.
                opensAtLogin = HostSettings.opensAtLogin
            }))
            option("Stay awake when plugged in", isOn: Binding(get: { staysReachable }, set: {
                staysReachable = $0
                HostSettings.staysReachable = $0
                controller.server.wakefulness.settingsChanged()
            }))
            option("Allow Wi-Fi without Tailscale", detail: "This traffic isn't encrypted.", isOn: Binding(get: { allowsLocalNetwork }, set: {
                allowsLocalNetwork = $0
                HostSettings.setAllowsLocalNetwork($0)
            }))
            if controller.network.tailscaleUrl != nil, !controller.network.tailscaleServeActive {
                Button("Turn On HTTPS for the Web App") { controller.enableTailscaleHTTPS() }.buttonStyle(PanelButtonStyle())
            }
            Button("Update MacDeck") { controller.update() }.buttonStyle(PanelButtonStyle())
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
        .tint(Palette.violet)
        .controlSize(.small)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(controller.paused ? "Resume" : "Pause") { controller.togglePause() }
            Spacer()
            Button(showsSettings ? "Done" : "Settings") {
                withAnimation(reduceMotion ? nil : .smoothPanel) { showsSettings.toggle() }
            }
            Button("Quit") {
                Keeper.appWasQuit()
                NSApp.terminate(nil)
            }
        }
        .glassButton()
    }
}

private extension Animation {
    static let smoothPanel = Animation.spring(response: 0.4, dampingFraction: 0.9)
}
