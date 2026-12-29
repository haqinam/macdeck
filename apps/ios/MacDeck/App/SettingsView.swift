import SwiftUI

struct SettingsView: View {
    @Environment(MacSession.self) private var session
    @Environment(Preferences.self) private var preferences
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmsForget = false
    @State private var showsUnlock = false

    var body: some View {
        @Bindable var preferences = preferences
        let quality = ConnectionQuality(session)
        NavigationStack {
            Form {
                purchase
                Section("Pointer") {
                    Picker("Touching the Mac's screen", selection: $preferences.touchStyle) {
                        ForEach(Preferences.TouchStyle.allCases) { Text($0.title).tag($0) }
                    }
                    VStack(alignment: .leading) {
                        Text("Pointer speed")
                        Slider(value: $preferences.pointerSpeed, in: 0.5...2) {
                            Text("Pointer speed")
                        } minimumValueLabel: {
                            Image(systemName: "tortoise")
                        } maximumValueLabel: {
                            Image(systemName: "hare")
                        }
                    }
                    Toggle("Natural scrolling", isOn: $preferences.naturalScrolling)
                    Toggle("Haptics", isOn: $preferences.haptics)
                    NavigationLink("Gestures") { GesturesView() }
                }
                Section {
                    Toggle("Raise when I click into text", isOn: $preferences.raisesKeyboard)
                } header: {
                    Text("Keyboard")
                }
                Section {
                    Toggle("Extra smooth motion", isOn: $preferences.smoothMotion)
                    NavigationLink("Staying Connected") { StayingConnectedView() }
                    LabeledContent("Speed", value: quality.summary)
                    LabeledContent("Picture", value: "\(Int(session.pictureSize.width)) × \(Int(session.pictureSize.height))")
                } header: {
                    Text("Connection")
                } footer: {
                    Text(quality.advice ?? "Extra smooth motion shows up to 120 frames a second and uses more battery. It applies the next time you connect.")
                }
                if canGetAlerts {
                    Section {
                        Toggle("Questions from your Mac", isOn: $preferences.wantsAlerts)
                        if Alerts.shared.status == .denied, preferences.wantsAlerts {
                            Button("Turn On in iOS Settings") {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            }
                        }
                    } header: {
                        Text("Notifications")
                    } footer: {
                        Text(alertsAdvice)
                    }
                }
                Section {
                    Toggle("Ask to unlock", isOn: $preferences.requiresUnlock)
                } footer: {
                    Text("Asks for Touch ID, Face ID or your passcode each time you open MacDeck.")
                }
                Section {
                    Link("Help", destination: Links.help)
                    Link("Privacy Policy", destination: Links.privacy)
                }
                Section {
                    if session.isSample {
                        Button("Pair Your Own Mac") {
                            dismiss()
                            session.forgetMac()
                        }
                    } else {
                        Button("Unpair \(session.mac?.name ?? "Mac")", role: .destructive) { confirmsForget = true }
                            .confirmationDialog("Unpair this Mac?", isPresented: $confirmsForget, titleVisibility: .visible) {
                                Button("Unpair", role: .destructive) {
                                    dismiss()
                                    session.forgetMac()
                                }
                            } message: {
                                Text("To control it again, you'll scan the code on your Mac.")
                            }
                    }
                } footer: {
                    if session.isSample { Text("The sample Mac lives inside this app. Nothing you do on it leaves this device.") }
                }
            }
            // The app is tinted white, which would hide the white knob of a switch that is on.
            .toggleStyle(SwitchToggleStyle(tint: .green))
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showsUnlock) { UnlockSheet() }
    }

    /// Only when the Mac can send them. Don't offer what would never come.
    private var canGetAlerts: Bool { ![.unknown, .macNotReady].contains(Alerts.shared.status) && !session.isSample }

    private var alertsAdvice: String {
        guard preferences.wantsAlerts else { return "Your Mac won't tell you when an app is stuck waiting for permission." }
        switch Alerts.shared.status {
        case .denied: return "Notifications are off for MacDeck on this device."
        case .macNotReady: return "Your Mac isn't set up to send notifications yet."
        case .macTooOld: return "Update MacDeck on your Mac to get these."
        case .unknown, .on, .off:
            return "When an app on your Mac is stuck waiting for permission, answer from your Lock Screen or Apple Watch. The question is sent through Apple."
        }
    }

    private var purchase: some View {
        Section {
            if store.access.isTestBuild {
                LabeledContent("MacDeck", value: "Test build, everything included")
            } else if store.access.isUnlocked {
                LabeledContent("MacDeck", value: "Unlocked")
            } else {
                Button { showsUnlock = true } label: {
                    LabeledContent("Unlock MacDeck") {
                        if let left = store.daysLeft { Text(left == 1 ? "Last day of trial" : "\(left) days left") }
                    }
                }
            }
        }
    }
}

/// Everything the trackpad understands, in one short list.
private struct GesturesView: View {
    var body: some View {
        Form {
            Section("One finger") {
                LabeledContent("Click", value: "Tap")
                LabeledContent("Drag", value: "Hold, then move")
            }
            Section("Two fingers") {
                LabeledContent("Right-click", value: "Tap")
                LabeledContent("Scroll", value: "Slide")
                LabeledContent("Zoom the picture", value: "Pinch")
            }
            Section("Three fingers") {
                LabeledContent("Mission Control", value: "Swipe up")
                LabeledContent("App windows", value: "Swipe down")
                LabeledContent("Switch spaces", value: "Swipe left or right")
            }
            Section("Keys") {
                LabeledContent("Keep ⌘ or another key on", value: "Tap twice")
                LabeledContent("Move the pointer", value: "Slide on the space bar")
            }
        }
        .navigationTitle("Gestures")
        .navigationBarTitleDisplayMode(.inline)
    }
}
