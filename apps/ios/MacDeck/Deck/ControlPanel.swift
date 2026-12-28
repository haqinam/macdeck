import SwiftUI
import UniformTypeIdentifiers

/// The Mac's Dock, windows, sound and light, in one place.
struct ControlPanel: View {
    @Environment(MacSession.self) private var session
    @Environment(StageControls.self) private var controls
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsAllApps = false

    /// Four across, so playback and window tiles each stay on a row of their own. Large text gets a named list instead.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 4)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                dock
                QuickReplies()
                HStack(spacing: 10) {
                    LevelSlider(symbol: session.state?.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill", label: "Volume",
                                value: session.state?.volume ?? 50) { session.setVolume($0) }
                    LevelSlider(symbol: "sun.max.fill", label: "Brightness", value: session.state?.brightness ?? 50) { session.setBrightness($0) }
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    media
                    windows
                    actions
                }
                status
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showsAllApps) { AllAppsView() }
    }

    private var dock: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(session.state?.runningApps ?? []) { app in
                    Button { session.activate(app) } label: {
                        VStack(spacing: 5) {
                            AppIcon(key: app.id, name: app.name) { await session.icon(for: app) }
                                .frame(width: 50, height: 50)
                                .opacity(app.isHidden ? 0.45 : 1)
                            Circle().fill(.white).frame(width: 4, height: 4).opacity(app.isActive ? 1 : 0)
                        }
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(app.name)
                    .accessibilityAddTraits(app.isActive ? .isSelected : [])
                    .contextMenu {
                        Button("Hide", systemImage: "eye.slash") { session.hide(app) }
                        Button("Quit", systemImage: "xmark", role: .destructive) { session.quit(app) }
                    }
                }
                Button { showsAllApps = true } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.title3.weight(.medium))
                            .frame(width: 46, height: 46)
                            .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
                            .frame(width: 50, height: 50)
                        Color.clear.frame(width: 4, height: 4)
                    }
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Open an app")
            }
            .animation(.smooth, value: session.state?.runningApps)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder private var media: some View {
        Tile("Previous", "backward.fill") { session.media("prev") }
        Tile("Play or Pause", "playpause.fill") { session.media("play_pause") }
        Tile("Next", "forward.fill") { session.media("next") }
        Tile("Play Mac Sound Here", "airplay.audio", isOn: session.playsSound) { session.playsSound.toggle() }
    }

    @ViewBuilder private var windows: some View {
        Tile("Left Half", "rectangle.lefthalf.filled") { session.tile("left") }
        Tile("Right Half", "rectangle.righthalf.filled") { session.tile("right") }
        Tile("Fill Screen", "rectangle.fill") { session.tile("maximize") }
        Tile("Center Window", "rectangle.center.inset.filled") { session.tile("center") }
    }

    @ViewBuilder private var actions: some View {
        Tile("Files", "folder.fill") { controls.tool = .files }
        Tile("Commands", "apple.terminal.fill") { controls.tool = .commands }
        Tile("Spotlight", "magnifyingglass") { session.shortcut("spotlight") }
        Tile("Mission Control", "rectangle.3.group") { session.gesture("mission_control") }
        Tile("Screenshot", "camera.viewfinder") { session.shortcut("screenshot_ui") }
        Tile("Copy from Mac", "arrow.down.doc") { session.copyFromMac() }
        PasteTile()
        Tile("Keep Mac Awake", "cup.and.saucer.fill", isOn: session.state?.caffeinate == true) {
            session.setKeepAwake(session.state?.caffeinate != true)
        }
        Tile("Lock Mac", "lock.fill") { session.lockMac() }
        if let displays = session.state?.displays, displays.count > 1 {
            Menu {
                ForEach(displays) { display in
                    Button(display.name, systemImage: display.index == session.state?.activeDisplayIndex ? "checkmark" : "display") {
                        session.showDisplay(display.index)
                    }
                }
            } label: {
                TileLabel(title: "Displays", symbol: "display.2", isOn: false)
            }
        }
        if controls.screen.isZoomed {
            Tile("Zoom Out", "minus.magnifyingglass") { controls.screen.resetZoom() }
        }
    }

    private var status: some View {
        let quality = ConnectionQuality(session)
        return HStack(spacing: 8) {
            Circle().fill(quality.color).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.mac?.name ?? "Mac").font(.subheadline.weight(.medium)).lineLimit(1)
                Text(quality.summary).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            if let battery = session.state?.battery, battery.present {
                Label("\(battery.percent)%", systemImage: battery.charging ? "battery.100.bolt" : "battery.75")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Button("Settings", systemImage: "gearshape") { controls.showsSettings = true }
                .labelStyle(.iconOnly)
                .font(.system(size: 17))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .buttonStyle(PressStyle())
                .accessibilityShowsLargeContentViewer { Label("Settings", systemImage: "gearshape") }
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

private struct TileLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let symbol: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
            if typeSize.isAccessibilitySize {
                Text(title)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(isOn ? .black : .white)
        .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 0)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.1)), in: .rect(cornerRadius: 17))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

private struct Tile: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void
    @Environment(Preferences.self) private var preferences
    @State private var presses = 0

    init(_ title: String, _ symbol: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button {
            presses += 1
            action()
        } label: {
            TileLabel(title: title, symbol: symbol, isOn: isOn)
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: presses) { _, _ in preferences.haptics }
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .hoverEffect(.highlight)
    }
}

/// Uses the system's paste button, which doesn't have to ask for permission each time.
private struct PasteTile: View {
    @Environment(MacSession.self) private var session

    var body: some View {
        PasteButton(payloadType: String.self) { texts in
            if let text = texts.first { session.pasteToMac(text) }
        }
        .labelStyle(.iconOnly)
        .buttonBorderShape(.roundedRectangle(radius: 17))
        .tint(.white.opacity(0.1))
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(.white.opacity(0.1), in: .rect(cornerRadius: 17))
        .accessibilityLabel("Paste to Mac")
    }
}

/// A thick bar you drag, like the ones in Control Center.
private struct LevelSlider: View {
    let symbol: String
    let label: String
    let value: Int
    let onChange: (Int) -> Void

    @State private var dragged: Double?
    @State private var start = 0.0
    @State private var lastSent = -1

    var body: some View {
        GeometryReader { proxy in
            let level = dragged ?? Double(value) / 100
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.1))
                Rectangle().fill(.white.opacity(0.9)).frame(width: proxy.size.width * level)
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(level > 0.2 ? .black : .white)
                    .padding(.leading, 16)
            }
            .clipShape(.rect(cornerRadius: 17))
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { drag in
                        if dragged == nil { start = level }
                        let next = min(max(start + drag.translation.width / proxy.size.width, 0), 1)
                        dragged = next
                        let percent = Int((next * 100).rounded())
                        if abs(percent - lastSent) >= 3 || percent == 0 || percent == 100, percent != lastSent {
                            lastSent = percent
                            onChange(percent)
                        }
                    }
                    .onEnded { _ in
                        onChange(Int(((dragged ?? level) * 100).rounded()))
                        // Hold the new level until the Mac reports it, so the bar doesn't jump back.
                        Task {
                            try? await Task.sleep(for: .seconds(1))
                            dragged = nil
                        }
                    }
            )
        }
        .frame(height: 52)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(value) percent")
        .accessibilityAdjustableAction { onChange(min(max(value + ($0 == .increment ? 10 : -10), 0), 100)) }
    }
}

struct AppIcon: View {
    let key: String
    let name: String
    let load: () async -> UIImage?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.1))
                    .overlay { Text(name.prefix(1)).font(.title3.weight(.medium)) }
                    .padding(3)
            }
        }
        .animation(.easeOut(duration: 0.2), value: image)
        .task(id: key) { image = await load() }
    }
}

private struct AllAppsView: View {
    @Environment(MacSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var apps: [MacState.InstalledApp] {
        let all = session.state?.installedApps ?? []
        return search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 14)], spacing: 20) {
                    ForEach(apps) { app in
                        Button {
                            session.launch(app)
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                AppIcon(key: app.id, name: app.name) { await session.icon(for: app) }
                                    .frame(width: 60, height: 60)
                                Text(app.name).font(.caption).lineLimit(1)
                            }
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding()
            }
            .overlay { if apps.isEmpty { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, prompt: "Apps on your Mac")
            .navigationTitle("Open App")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
