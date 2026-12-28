import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Keeps the Mac reachable: fully awake while a device is connected, and out of idle sleep on power.
final class Wakefulness {
    private let queue = DispatchQueue(label: "com.macdeck.wakefulness")
    private var display: IOPMAssertionID?
    private var system: IOPMAssertionID?
    private var isConnected = false
    private var timer: DispatchSourceTimer?

    init() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 30)
        timer.setEventHandler { [weak self] in self?.update() }
        timer.resume()
        self.timer = timer
    }

    func clientsChanged(anyConnected: Bool) {
        queue.async {
            if anyConnected && !self.isConnected { Self.wakeDisplay() }
            self.isConnected = anyConnected
            self.update()
        }
    }

    func settingsChanged() { queue.async { self.update() } }

    private func update() {
        Self.set(&display, kIOPMAssertPreventUserIdleDisplaySleep, on: isConnected, reason: "A device is using this Mac")
        Self.set(&system, kIOPMAssertPreventUserIdleSystemSleep, on: isConnected || (HostSettings.staysReachable && Self.isOnPower),
                 reason: "Staying reachable for your devices")
    }

    private static func set(_ assertion: inout IOPMAssertionID?, _ type: String, on: Bool, reason: String) {
        if on, assertion == nil {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "MacDeck: \(reason)" as CFString, &id) == kIOReturnSuccess {
                assertion = id
            }
        } else if !on, let id = assertion {
            IOPMAssertionRelease(id)
            assertion = nil
        }
    }

    private static func wakeDisplay() {
        var id = IOPMAssertionID(0)
        IOPMAssertionDeclareUserActivity("MacDeck connected" as CFString, kIOPMUserActiveLocal, &id)
    }

    static var hasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return !sources.isEmpty
    }

    static var isOnPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return source == kIOPSACPowerValue
    }
}
