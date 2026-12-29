import StoreKit
import SwiftUI

/// What the unlock adds, what it costs, and how to try it first.
struct UnlockView: View {
    @Environment(Store.self) private var store
    @Environment(\.purchase) private var purchase
    @State private var isBusy = false

    private var days: Int { Access.trialDays }

    var body: some View {
        ViewThatFits(in: [.horizontal, .vertical]) {
            tall
            // An open Duo is too short for the drawing.
            VStack(spacing: 16) {
                title
                extras(spacing: 12)
            }
            .frame(maxWidth: 380)
            .padding(12)
            ScrollView { tall.frame(maxWidth: .infinity) }
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Outside the scrolling part, so the price and buttons show on a closed Duo too.
        .safeAreaInset(edge: .bottom) { offers }
        // A closed Duo keeps a whole side clear for its camera, which would push this off center. It never reaches the camera.
        .ignoresSafeArea(.container, edges: .horizontal)
        .task { await store.load() }
    }

    private var tall: some View {
        VStack(spacing: 24) {
            FoldMark(openness: 1)
                .frame(width: 104, height: 76)
            title
            extras(spacing: 16)
        }
        .frame(maxWidth: 380)
        .padding(24)
    }

    private var title: some View {
        VStack(spacing: 8) {
            Text(store.canStartTrial ? "Your Mac is ready" : "Unlock MacDeck").font(.system(.title, weight: .semibold))
            Text(summary).foregroundStyle(.white.opacity(0.85))
        }
        .multilineTextAlignment(.center)
    }

    private func extras(spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            Extra("Your Mac's screen, trackpad and keyboard", "macbook")
            Extra("Apps, windows, volume and playback", "square.grid.2x2")
            Extra("Ask Your Mac", "sparkles")
            Extra("Your Mac's sound, played here", "airplay.audio")
            Extra("Copy and paste between devices", "doc.on.clipboard")
        }
    }

    private var summary: String {
        if let left = store.daysLeft {
            return left == 1 ? "This is the last day of your trial." : "Your trial has \(left) days left."
        }
        if store.canStartTrial { return "Use everything free for \(days) days." }
        return store.access.trialStart == nil ? "Pay once and keep it." : "Your trial is over. Pay once and keep MacDeck."
    }

    private var offers: some View {
        VStack(spacing: 10) {
            if let message = store.message {
                Text(message).font(.callout).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            if let unlock = store.unlock {
                if store.canStartTrial, let trial = store.trial {
                    offer("Start \(days)-Day Trial", isMain: true) { await store.buy(trial, with: purchase) }
                    offer("Unlock for \(unlock.displayPrice)", isMain: false) { await store.buy(unlock, with: purchase) }
                } else {
                    offer("Unlock for \(unlock.displayPrice)", isMain: true) { await store.buy(unlock, with: purchase) }
                }
            } else if store.isLoading {
                ProgressView().frame(minHeight: 44)
            } else {
                Text("The App Store isn't answering right now.").foregroundStyle(.secondary)
                offer("Try Again", isMain: true) { await store.load() }
            }
            Text(terms).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Restore Purchases") { run { await store.restore() } }
                .font(.footnote)
                .frame(minHeight: 36)
        }
        .disabled(isBusy)
        .frame(maxWidth: 380)
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var terms: String {
        let once = "One payment, no subscription. It covers your iPhone and iPad."
        guard store.canStartTrial else { return once }
        return "The trial never charges you. When it ends, MacDeck locks until you unlock it. \(once)"
    }

    @ViewBuilder private func offer(_ title: String, isMain: Bool, action: @escaping () async -> Void) -> some View {
        let button = Button { run(action) } label: {
            Text(title)
                .font(.headline)
                .foregroundStyle(isMain ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        if isMain { button.buttonStyle(.glassProminent) } else { button.buttonStyle(.glass) }
    }

    private func run(_ action: @escaping () async -> Void) {
        isBusy = true
        Task {
            await action()
            isBusy = false
        }
    }
}

private struct Extra: View {
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        Label { Text(title) } icon: { Image(systemName: symbol).frame(width: 30) }
            .accessibilityElement(children: .combine)
    }
}

/// The same offer from Settings, during the trial. It closes itself once there's nothing left to ask.
struct UnlockSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            UnlockView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
        }
        .onChange(of: store.access) { old, new in
            if new.isUnlocked, !old.isUnlocked { dismiss() }
        }
    }
}
