import Foundation

/// Run a known executable directly. Disk identifiers, ISO paths, and volume labels
/// never enter a shell. Commands that return plists must keep stderr separate.
enum SystemTool {
    static let diskutil = URL(filePath: "/usr/sbin/diskutil")
    static let hdiutil = URL(filePath: "/usr/bin/hdiutil")

    @discardableResult
    static func run(
        _ tool: URL, _ arguments: [String],
        cancellable: Bool = false, output: ((Data) -> Void)? = nil
    ) throws -> Data {
        if cancellable { try Task.checkCancellation() }
        let command = Process()
        command.executableURL = tool
        command.arguments = arguments
        command.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        command.standardOutput = pipe
        let errors = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        guard FileManager.default.createFile(atPath: errors.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw WinBootError("Can’t create a temporary file on this Mac.")
        }
        defer { try? FileManager.default.removeItem(at: errors) }
        let log = try FileHandle(forWritingTo: errors)
        defer { try? log.close() }
        command.standardError = log
        try command.run()
        var data = Data()
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if cancellable && Task.isCancelled && command.isRunning { command.terminate() }
            if let output { output(chunk) } else { data.append(chunk) }
        }
        command.waitUntilExit()
        if cancellable { try Task.checkCancellation() }
        guard command.terminationStatus == 0 else {
            let message = (try? String(contentsOf: errors, encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = message.flatMap { $0.isEmpty ? nil : String($0.suffix(480)) } ?? "The operation couldn’t be completed."
            throw WinBootError("\(tool.lastPathComponent) \(arguments.first ?? "") failed. \(detail)")
        }
        return data
    }

    static func plist(_ tool: URL, _ arguments: [String]) throws -> [String: Any] {
        let data = try run(tool, arguments)
        guard let result = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw WinBootError("macOS returned unexpected disk information.")
        }
        return result
    }
}

func byteCount(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

struct JobProgress: Sendable {
    let title: String
    var detail = ""
    var fraction: Double?
}
typealias Reporter = @Sendable (JobProgress) -> Void
