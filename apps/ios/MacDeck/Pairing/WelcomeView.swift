import SwiftUI

/// First run: one thing to do, which is point the camera at the Mac.
struct WelcomeView: View {
    @Environment(MacSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openness = 0.0
    @State private var isScanning = false
    @State private var isTyping = false
    @State private var isPairing = false
    @State private var problem: String?

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width > proxy.size.height * 1.15
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                FoldMark(openness: openness)
                    .frame(maxWidth: 300, maxHeight: 220)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                words
                    .padding(.horizontal, 32)
                    .padding(.bottom, isWide ? 0 : 28)
                    .frame(maxWidth: .infinity, maxHeight: isWide ? .infinity : nil)
                    // On a short screen, such as a closed Duo's, the drawing gives way and not the words.
                    .layoutPriority(isWide ? 0 : 1)
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 1.5, bounce: 0.18).delay(0.25)) { openness = 1 }
        }
        .fullScreenCover(isPresented: $isScanning) {
            ScannerView { text in
                isScanning = false
                pair(with: text)
            }
        }
        .sheet(isPresented: $isTyping) {
            ManualPairingView { address, pin in
                isTyping = false
                pair(address: address, pin: pin)
            }
        }
    }

    private var words: some View {
        VStack(spacing: 14) {
            Text(session.phase == .rejected ? "Pair again" : "Your Mac, in your hands")
                .font(.system(.largeTitle, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(session.phase == .rejected
                 ? "This device was removed on your Mac. Scan the code to pair it again."
                 : "Get MacDeck on your Mac, click it in the menu bar, and scan the code it shows.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                    .transition(.opacity)
            }

            Button {
                problem = nil
                isScanning = true
            } label: {
                Group {
                    if isPairing {
                        ProgressView().tint(.black)
                    } else {
                        Label("Scan Code", systemImage: "qrcode.viewfinder")
                    }
                }
                .font(.headline)
                .foregroundStyle(.black)
                .frame(maxWidth: 280, minHeight: 34)
            }
            .buttonStyle(.glassProminent)
            .disabled(isPairing)
            .padding(.top, 16)

            Button { session.visitSample() } label: {
                Text("Try a Sample Mac").font(.headline).frame(maxWidth: 280, minHeight: 34)
            }
            .buttonStyle(.glass)
            .disabled(isPairing)

            HStack(spacing: 28) {
                // Sharing it gets the link onto the Mac, by AirDrop or a message.
                ShareLink("Get the Mac App", item: Links.macApp)
                    .labelStyle(.titleOnly)
                Button("Enter Address") {
                    problem = nil
                    isTyping = true
                }
                .disabled(isPairing)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
        }
        .animation(.smooth, value: problem)
    }

    private func pair(with text: String) {
        guard let (address, pin) = MacFinder.parse(text), let pin else {
            problem = MacFinder.PairingError.notMacDeck.localizedDescription
            return
        }
        pair(address: address, pin: pin)
    }

    private func pair(address: URL, pin: String) {
        isPairing = true
        Task {
            defer { isPairing = false }
            do {
                try await session.pair(address: address, pin: pin)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

struct ManualPairingView: View {
    let onPair: (URL, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var pin = ""

    private var parsed: URL? { MacFinder.parse(address)?.address }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tailscale name or address", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("6-digit code", text: $pin)
                        .keyboardType(.numberPad)
                        .monospacedDigit()
                } footer: {
                    Text("Both are in the MacDeck menu on your Mac.")
                }
            }
            .navigationTitle("Enter Address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pair", systemImage: "checkmark") {
                        if let parsed { onPair(parsed, pin) }
                    }
                    .disabled(parsed == nil || pin.count < 4)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
