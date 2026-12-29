import Foundation
import Darwin
import AppKit
import CoreGraphics
import ApplicationServices
import IOKit.ps

final class SystemController {
    private let input: InputController
    private var caffeinateProcess: Process?
    private var cachedBrightness: Int = 75
    private var prevCPUInfo: (user: UInt32, sys: UInt32, idle: UInt32, nice: UInt32)?

    init(input: InputController) {
        self.input = input
    }

    deinit {
        caffeinateProcess?.terminate()
    }

    // MARK: - Permissions

    func permissions() -> PermissionsInfo {
        PermissionsInfo(
            screenRecording: CGPreflightScreenCaptureAccess(),
            accessibility: AXIsProcessTrusted()
        )
    }

    func requestScreenRecordingPermission() {
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Displays

    func displays() -> [DisplayInfo] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        guard count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)

        let mainId = CGMainDisplayID()
        let screens = NSScreen.screens

        return ids.enumerated().map { idx, id in
            let mode = CGDisplayCopyDisplayMode(id)
            let width = mode?.pixelWidth ?? Int(CGDisplayPixelsWide(id))
            let height = mode?.pixelHeight ?? Int(CGDisplayPixelsHigh(id))
            let bounds = CGDisplayBounds(id)
            let scale = bounds.width > 0 ? Double(width) / Double(bounds.width) : 1.0
            let matchingScreen = screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }
            let name = matchingScreen?.localizedName ?? (id == mainId ? "Built-in Display" : "Display \(idx + 1)")
            return DisplayInfo(
                index: idx,
                id: id,
                name: name,
                width: width,
                height: height,
                scale: (scale * 10).rounded() / 10,
                isPrimary: id == mainId
            )
        }
    }

    // MARK: - Volume, Brightness, Media

    func volumeState() -> (volume: Int, muted: Bool) {
        let out = runAppleScript("get {output volume, output muted} of (get volume settings)")
        let parts = out.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let vol = parts.first.flatMap { Int($0) } ?? 50
        let muted = parts.count > 1 ? (parts[1] == "true") : false
        return (vol, muted)
    }

    func setVolume(_ value: Int) {
        let clamped = max(0, min(100, value))
        _ = runAppleScript("set volume output volume \(clamped)")
    }

    func setMuted(_ muted: Bool) {
        _ = runAppleScript("set volume output muted \(muted ? "true" : "false")")
    }

    func setBrightness(_ value: Int) {
        let clamped = max(0, min(100, value))
        let deltaSteps = (clamped - cachedBrightness) / 6
        cachedBrightness = clamped

        // Step via native macOS hardware brightness keys (works across Apple Silicon & external displays)
        let keyType: Int32 = deltaSteps >= 0 ? 2 : 3 // NX_KEYTYPE_BRIGHTNESS_UP = 2, DOWN = 3
        let steps = min(16, abs(deltaSteps))
        if steps > 0 {
            for _ in 0..<steps {
                input.postMediaKey(keyType)
            }
        }
    }

    func mediaAction(_ action: String) {
        switch action {
        case "play_pause": input.postMediaKey(16) // NX_KEYTYPE_PLAY
        case "next":       input.postMediaKey(17) // NX_KEYTYPE_NEXT
        case "prev":       input.postMediaKey(18) // NX_KEYTYPE_PREVIOUS
        case "stop":       input.postMediaKey(16)
        default: break
        }
    }

    // MARK: - System Toggles & Power

    func isDarkMode() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    func toggleDarkMode(to explicit: Bool? = nil) {
        let target = explicit ?? !isDarkMode()
        _ = runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(target ? "true" : "false")")
    }

    func isCaffeinateActive() -> Bool {
        caffeinateProcess?.isRunning == true
    }

    func setCaffeinate(_ enabled: Bool) {
        if enabled {
            if caffeinateProcess?.isRunning == true { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            // Ends with MacDeck, even if MacDeck crashes. Otherwise the Mac would never sleep again.
            proc.arguments = ["-di", "-w", "\(ProcessInfo.processInfo.processIdentifier)"]
            try? proc.run()
            caffeinateProcess = proc
        } else {
            caffeinateProcess?.terminate()
            caffeinateProcess = nil
        }
    }

    func powerAction(_ action: String, confirmed: Bool) -> Bool {
        switch action {
        case "lock":
            input.triggerShortcut("lock_screen")
            return true
        case "sleep_display":
            runShell("/usr/bin/pmset", args: ["displaysleepnow"])
            return true
        case "sleep":
            runShell("/usr/bin/pmset", args: ["sleepnow"])
            return true
        case "restart":
            guard confirmed else { return false }
            _ = runAppleScript("tell application \"System Events\" to restart")
            return true
        case "shutdown":
            guard confirmed else { return false }
            _ = runAppleScript("tell application \"System Events\" to shut down")
            return true
        default:
            return false
        }
    }

    // MARK: - Apps & Window Management

    func runningApps() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            .map { app in
                RunningAppInfo(
                    name: app.localizedName ?? "App",
                    bundleId: app.bundleIdentifier ?? "",
                    pid: app.processIdentifier,
                    isActive: app.isActive,
                    isHidden: app.isHidden
                )
            }
    }

    private let iconCache = NSCache<NSString, NSData>()

    /// A 128 px PNG of an app's icon, by bundle identifier or by path to a .app bundle.
    func appIcon(bundleId: String?, path: String?) -> Data? {
        let appPath: String?
        if let bundleId, !bundleId.isEmpty {
            appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)?.path
        } else if let path, path.hasSuffix(".app") {
            appPath = path
        } else {
            appPath = nil
        }
        guard let appPath, FileManager.default.fileExists(atPath: appPath) else { return nil }
        if let cached = iconCache.object(forKey: appPath as NSString) { return cached as Data }

        let edge = 128
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: edge, pixelsHigh: edge, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: appPath).draw(in: NSRect(x: 0, y: 0, width: edge, height: edge))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        iconCache.setObject(png as NSData, forKey: appPath as NSString)
        return png
    }

    private var installedAppsCache: (apps: [InstalledAppInfo], at: Date)?

    func installedApps() -> [InstalledAppInfo] {
        if let cache = installedAppsCache, Date().timeIntervalSince(cache.at) < 60 { return cache.apps }
        let apps = scanInstalledApps()
        installedAppsCache = (apps, Date())
        return apps
    }

    private func scanInstalledApps() -> [InstalledAppInfo] {
        let dirs = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
        var results: [InstalledAppInfo] = []
        let fm = FileManager.default
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let name = String(item.dropLast(4))
                results.append(InstalledAppInfo(name: name, path: "\(dir)/\(item)"))
            }
        }
        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func activateApp(bundleId: String) {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
            app.unhide()
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func hideApp(bundleId: String) {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
            app.hide()
        }
    }

    func quitApp(bundleId: String) {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
            app.terminate()
        }
    }

    func launchApp(nameOrPath: String) {
        if nameOrPath.hasPrefix("/") {
            NSWorkspace.shared.open(URL(fileURLWithPath: nameOrPath))
            return
        }
        let candidates = [
            "/Applications/\(nameOrPath).app",
            "/System/Applications/\(nameOrPath).app",
            NSHomeDirectory() + "/Applications/\(nameOrPath).app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
        runShell("/usr/bin/open", args: ["-a", nameOrPath])
    }

    func tileFocusedWindow(layout: String) {
        switch layout {
        case "minimize":
            input.triggerShortcut("minimize")
            return
        case "close":
            input.triggerShortcut("close_window")
            return
        case "fullscreen":
            input.triggerShortcut("fullscreen")
            return
        default:
            break
        }

        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication else { return }

        let appElem = AXUIElementCreateApplication(frontApp.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let window = winRef else { return }

        let axWin = window as! AXUIElement
        guard let screen = NSScreen.main, let primaryHeight = NSScreen.screens.first?.frame.height else { return }
        let visible = screen.visibleFrame
        // Convert Cocoa bottom-left Y to Quartz top-left Y
        let topOffset = primaryHeight - visible.maxY
        let area = CGRect(x: visible.origin.x, y: topOffset, width: visible.width, height: visible.height)

        var targetRect = area
        switch layout {
        case "left":
            targetRect = CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height)
        case "right":
            targetRect = CGRect(x: area.minX + area.width / 2, y: area.minY, width: area.width / 2, height: area.height)
        case "top":
            targetRect = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height / 2)
        case "bottom":
            targetRect = CGRect(x: area.minX, y: area.minY + area.height / 2, width: area.width, height: area.height / 2)
        case "center":
            let w = area.width * 0.72
            let h = area.height * 0.78
            targetRect = CGRect(x: area.minX + (area.width - w) / 2, y: area.minY + (area.height - h) / 2, width: w, height: h)
        case "maximize":
            targetRect = area
        default:
            return
        }

        var origin = targetRect.origin
        var size = targetRect.size
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWin, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(axWin, kAXSizeAttribute as CFString, sizeVal)
        }
    }

    /// Whether typing would currently go into a text field.
    func isTextFocused() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXRoleAttribute as CFString, &role)
        return ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role as? String ?? "")
    }

    // MARK: - Clipboard

    func getClipboard() -> String {
        NSPasteboard.general.string(forType: .string) ?? ""
    }

    private var previewCache: (change: Int, text: String)?

    /// The start of the clipboard. Read again only when it changes, because macOS may
    /// tell the person each time an app looks at it.
    private func clipboardPreview() -> String {
        let change = NSPasteboard.general.changeCount
        if let previewCache, previewCache.change == change { return previewCache.text }
        let start = getClipboard().prefix(241)
        let text = start.count > 240 ? String(start.prefix(240)) + "…" : String(start)
        previewCache = (change, text)
        return text
    }

    func setClipboard(_ text: String, andPaste: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        if andPaste {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.input.triggerShortcut("paste")
            }
        }
    }

    // MARK: - Files & Terminal

    func listDirectory(path requestedPath: String?) -> DirectoryListing {
        let home = NSHomeDirectory()
        let raw = (requestedPath?.isEmpty == false ? requestedPath! : home)
        let expanded = (raw as NSString).expandingTildeInPath
        let resolved = URL(fileURLWithPath: expanded).standardizedFileURL
        let fm = FileManager.default
        let iso = ISO8601DateFormatter()

        var entries: [FileEntry] = []
        var problem: String?
        do {
            let items = try fm.contentsOfDirectory(at: resolved, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
            for item in items {
                let vals = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                entries.append(FileEntry(
                    name: item.lastPathComponent,
                    path: item.path,
                    isDirectory: vals?.isDirectory ?? false,
                    size: Int64(vals?.fileSize ?? 0),
                    modifiedAt: iso.string(from: vals?.contentModificationDate ?? Date())
                ))
            }
        } catch {
            problem = error.localizedDescription
        }

        entries.sort {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        let parent = resolved.path == "/" ? nil : resolved.deletingLastPathComponent().path
        return DirectoryListing(path: resolved.path, parent: parent, home: home, entries: entries, problem: problem)
    }

    func saveUploadedFile(data: Data, directory: String?, fileName: String) throws -> URL {
        let targetDir = (directory?.isEmpty == false ? directory! : (NSHomeDirectory() + "/Downloads"))
        let cleanName = URL(fileURLWithPath: fileName).lastPathComponent
        let dest = URL(fileURLWithPath: (targetDir as NSString).expandingTildeInPath)
            .appendingPathComponent(cleanName.isEmpty ? "upload-\(Int(Date().timeIntervalSince1970))" : cleanName)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func executeShell(command: String, cwd: String?) -> TerminalExecResponse {
        let workingDir = (cwd?.isEmpty == false ? cwd! : NSHomeDirectory())
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-lc", command]
        proc.currentDirectoryURL = URL(fileURLWithPath: (workingDir as NSString).expandingTildeInPath)
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
            // Drain both pipes while the command runs. A full pipe blocks the command forever.
            var outData = Data()
            var errData = Data()
            let readers = DispatchGroup()
            DispatchQueue.global().async(group: readers) { outData = outPipe.fileHandleForReading.readDataToEndOfFile() }
            DispatchQueue.global().async(group: readers) { errData = errPipe.fileHandleForReading.readDataToEndOfFile() }
            if readers.wait(timeout: .now() + 20) == .timedOut {
                proc.terminate()
                if readers.wait(timeout: .now() + 2) == .timedOut {
                    return TerminalExecResponse(exitCode: 124, stdout: "", stderr: "Timed out after 20 seconds", cwd: workingDir)
                }
            }
            proc.waitUntilExit()
            return TerminalExecResponse(
                exitCode: proc.terminationStatus,
                stdout: String(data: outData, encoding: .utf8) ?? "",
                stderr: String(data: errData, encoding: .utf8) ?? "",
                cwd: workingDir
            )
        } catch {
            return TerminalExecResponse(exitCode: 1, stdout: "", stderr: error.localizedDescription, cwd: workingDir)
        }
    }

    /// Whether this is the app people download. Building its own update would sign it differently, and macOS would
    /// ask for every permission again.
    static let isDownload = Bundle.main.object(forInfoDictionaryKey: "MacDeckDownload") as? Bool == true

    static func openDownloadPage() {
        NSWorkspace.shared.open(URL(string: "https://github.com/haqinam/macdeck/releases/latest")!)
    }

    /// The commit this app was built from, written by install-mac.sh.
    private static let commit = Bundle.main.object(forInfoDictionaryKey: "MacDeckCommit") as? String ?? ""

    /// Builds and installs the newest version, which replaces this app and opens the new one.
    /// `onFailure` says why, if this copy is still the one running at the end.
    ///
    /// It only ever goes forward. This copy may be newer than what is published, and an older one would be signed
    /// in another way, so macOS would ask for every permission again.
    func triggerSelfUpdate(onFailure: @escaping (String) -> Void) {
        let failed = "The update didn't finish. This version keeps working."
        guard Self.commit.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil else {
            onFailure("This copy can't update itself.")
            return
        }
        let script = """
        trap '' HUP
        exec >/tmp/macdeck-update.log 2>&1 </dev/null
        set -e
        sleep 0.4
        if [ -d "$HOME/macdeck/.git" ]; then
          cd "$HOME/macdeck"
        elif [ -e "$HOME/macdeck" ]; then
          echo "$HOME/macdeck exists but is not a git checkout; leaving it alone."
          exit 1
        else
          git clone https://github.com/haqinam/macdeck.git "$HOME/macdeck"
          cd "$HOME/macdeck"
        fi
        git fetch origin main
        newest="$(git rev-parse FETCH_HEAD)"
        if [ "$newest" = "\(Self.commit)" ] || ! git merge-base --is-ancestor "\(Self.commit)" "$newest"; then
          echo "Nothing newer than \(Self.commit) is published."
          exit 3
        fi
        git checkout main
        git merge --ff-only "$newest"
        bash "$HOME/macdeck/scripts/install-mac.sh"
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = ["-c", script]
        proc.terminationHandler = {
            if $0.terminationStatus == 3 { onFailure("You have the newest version.") } else if $0.terminationStatus != 0 { onFailure(failed) }
        }
        do { try proc.run() } catch { onFailure(failed) }
    }

    // MARK: - Telemetry & Snapshot

    func batteryInfo() -> BatteryInfo {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any] else {
            return BatteryInfo(present: false, percent: 100, charging: true, source: "AC Power")
        }
        let capacity = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
        let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
        let source = (desc[kIOPSPowerSourceStateKey] as? String) ?? "AC Power"
        return BatteryInfo(present: true, percent: capacity, charging: charging, source: source)
    }

    /// Asked for once: each call to `mach_host_self` takes a reference that is never given back.
    private let host = mach_host_self()

    func telemetryInfo() -> TelemetryInfo {
        let totalMem = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        var usedMem = totalMem * 0.45
        let res = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if res == KERN_SUCCESS {
            let pageSize = Double(getpagesize())
            let active = (Double(vmStats.active_count) + Double(vmStats.wire_count) + Double(vmStats.compressor_page_count)) * pageSize
            usedMem = active / 1_073_741_824.0
        }

        // CPU sample delta
        var cpuLoad = host_cpu_load_info()
        var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        var cpuPct = 12.0
        let cpuRes = withUnsafeMutablePointer(to: &cpuLoad) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &cpuCount)
            }
        }
        if cpuRes == KERN_SUCCESS {
            let u = cpuLoad.cpu_ticks.0
            let s = cpuLoad.cpu_ticks.1
            let i = cpuLoad.cpu_ticks.2
            let n = cpuLoad.cpu_ticks.3
            if let prev = prevCPUInfo {
                let du = Double(u &- prev.user)
                let ds = Double(s &- prev.sys)
                let di = Double(i &- prev.idle)
                let dn = Double(n &- prev.nice)
                let total = du + ds + di + dn
                if total > 0 {
                    cpuPct = ((du + ds + dn) / total) * 100.0
                }
            }
            prevCPUInfo = (u, s, i, n)
        }

        return TelemetryInfo(
            cpuPercent: (cpuPct * 10).rounded() / 10,
            memoryUsedGB: (usedMem * 10).rounded() / 10,
            memoryTotalGB: (totalMem * 10).rounded() / 10,
            uptimeSec: Int(ProcessInfo.processInfo.systemUptime)
        )
    }

    func snapshot(paused: Bool, network: NetworkInfo, streamConfig: StreamConfig) -> SystemStateSnapshot {
        let vol = volumeState()
        let activeApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Finder"
        return SystemStateSnapshot(
            app: "MacDeck",
            version: "1.0.0",
            mode: "macos-native",
            hostname: network.hostname,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            paused: paused,
            activeDisplayIndex: streamConfig.displayIndex,
            displays: displays(),
            volume: vol.volume,
            muted: vol.muted,
            brightness: cachedBrightness,
            darkMode: isDarkMode(),
            caffeinate: isCaffeinateActive(),
            battery: batteryInfo(),
            telemetry: telemetryInfo(),
            activeApp: activeApp,
            runningApps: runningApps(),
            installedApps: installedApps(),
            clipboardPreview: paused ? "" : clipboardPreview(),
            network: network,
            permissions: permissions(),
            stream: streamConfig
        )
    }

    // MARK: - Helpers

    @discardableResult
    private func runAppleScript(_ script: String) -> String {
        // Long enough to answer the dialog macOS shows the first time.
        CommandLineTool.run("/usr/bin/osascript", ["-e", script], timeout: 20)?.output ?? ""
    }

    private func runShell(_ executable: String, args: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        try? proc.run()
    }
}
