import Foundation

/// The parts of the Mac's state the app shows. Unknown fields are ignored.
struct MacState: Decodable, Equatable {
    struct Display: Decodable, Equatable, Identifiable {
        let index: Int
        let name: String
        let width: Double
        let height: Double
        let scale: Double
        var id: Int { index }
        /// Size in the points that pointer movement is measured in.
        var pointSize: CGSize { CGSize(width: width / max(scale, 1), height: height / max(scale, 1)) }
    }

    struct App: Decodable, Equatable, Identifiable {
        let name: String
        let bundleId: String
        let isActive: Bool
        let isHidden: Bool
        var id: String { bundleId.isEmpty ? name : bundleId }
    }

    struct InstalledApp: Decodable, Equatable, Identifiable {
        let name: String
        let path: String
        var id: String { path }
    }

    struct Battery: Decodable, Equatable {
        let present: Bool
        let percent: Int
        let charging: Bool
    }

    struct Permissions: Decodable, Equatable {
        let screenRecording: Bool
        let accessibility: Bool
    }

    let hostname: String
    let paused: Bool
    let activeDisplayIndex: Int
    let displays: [Display]
    let volume: Int
    let muted: Bool
    let brightness: Int
    let darkMode: Bool
    let caffeinate: Bool
    let battery: Battery
    let activeApp: String
    let runningApps: [App]
    let installedApps: [InstalledApp]
    let permissions: Permissions

    var activeDisplay: Display? {
        displays.first { $0.index == activeDisplayIndex } ?? displays.first
    }
}
