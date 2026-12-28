import Foundation

enum FramePacketType: UInt8 {
    case jpeg = 0x01
    case h264 = 0x02
    case pcmAudio = 0x03
    case hevc = 0x04
}

struct FrameHeader {
    static let byteLength = 16

    let type: FramePacketType
    let flags: UInt8
    let displayId: UInt16
    let width: UInt16
    let height: UInt16
    let seq: UInt32
    let timestampMs: UInt32

    func encode(with payload: Data) -> Data {
        var data = Data(capacity: Self.byteLength + payload.count)
        data.append(type.rawValue)
        data.append(flags)
        var d = displayId.bigEndian
        var w = width.bigEndian
        var h = height.bigEndian
        var s = seq.bigEndian
        var ts = timestampMs.bigEndian
        withUnsafeBytes(of: &d) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &w) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &h) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &s) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &ts) { data.append(contentsOf: $0) }
        data.append(payload)
        return data
    }
}

struct DisplayInfo: Codable {
    let index: Int
    let id: UInt32
    let name: String
    let width: Int
    let height: Int
    let scale: Double
    let isPrimary: Bool
}

struct RunningAppInfo: Codable {
    let name: String
    let bundleId: String
    let pid: Int32
    let isActive: Bool
    let isHidden: Bool
}

struct InstalledAppInfo: Codable {
    let name: String
    let path: String
}

struct BatteryInfo: Codable {
    let present: Bool
    let percent: Int
    let charging: Bool
    let source: String
}

struct TelemetryInfo: Codable {
    let cpuPercent: Double
    let memoryUsedGB: Double
    let memoryTotalGB: Double
    let uptimeSec: Int
}

struct NetworkInfo: Codable {
    let hostname: String
    let port: Int
    let lanIP: String?
    let lanUrl: String?
    let tailscaleIP: String?
    let tailscaleDNS: String?
    let tailscaleUrl: String?
    let tailscaleServeActive: Bool
    let preferredUrl: String

    /// The address to type by hand. Clients fill in "http://" and the usual port themselves.
    var typedAddress: String {
        let host = tailscaleIP ?? tailscaleDNS ?? lanIP ?? hostname
        return port == 9455 ? host : "\(host):\(port)"
    }
}

struct PermissionsInfo: Codable, Equatable {
    let screenRecording: Bool
    let accessibility: Bool
}

struct StreamConfig: Codable {
    var displayIndex: Int = 0
    var fps: Int = 60
    var quality: Int = 82
    var scale: Double = 1.35
    var codec: String = "auto"
    var audio: Bool = false
    /// False when every client draws the pointer itself.
    var showsCursor: Bool = true
}

struct SystemStateSnapshot: Codable {
    let app: String
    let version: String
    let mode: String
    let hostname: String
    let osVersion: String
    let paused: Bool
    let activeDisplayIndex: Int
    let displays: [DisplayInfo]
    let volume: Int
    let muted: Bool
    let brightness: Int
    let darkMode: Bool
    let caffeinate: Bool
    let battery: BatteryInfo
    let telemetry: TelemetryInfo
    let activeApp: String
    let runningApps: [RunningAppInfo]
    let installedApps: [InstalledAppInfo]
    let clipboardPreview: String
    let network: NetworkInfo
    let permissions: PermissionsInfo
    let stream: StreamConfig
}

struct FileEntry: Codable {
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modifiedAt: String
}

struct DirectoryListing: Codable {
    let path: String
    let parent: String?
    let home: String
    let entries: [FileEntry]
    /// Why the folder couldn't be read. An empty list would look like an empty folder.
    var problem: String?
}

struct PairRequest: Codable {
    let pin: String
    let deviceName: String?
}

struct PairResponse: Codable {
    let token: String
    let sessionId: String
    let deviceName: String
    let hostname: String
}

struct TerminalExecRequest: Codable {
    let command: String
    let cwd: String?
}

struct TerminalExecResponse: Codable {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let cwd: String
}

struct ConnectedSession: Codable, Identifiable {
    let id: String
    let token: String
    var deviceName: String
    let createdAt: Date
    var lastSeenAt: Date
    var remoteAddress: String
    var isConnected: Bool
    /// Where Apple delivers this device's notifications. Missing on devices that don't want any.
    var pushToken: String?
}
