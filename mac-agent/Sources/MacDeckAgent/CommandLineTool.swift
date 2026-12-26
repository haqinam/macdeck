import Foundation

enum CommandLineTool {
    /// Runs a tool and waits for it, but never longer than `timeout`. Tools that ask macOS or a
    /// network service for something can wait forever, and would take their queue with them.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 5, includesErrors: Bool = false) -> (status: Int32, output: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = includesErrors ? pipe : FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }

        let timer = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timer.cancel()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
