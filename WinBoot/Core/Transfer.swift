import Foundation
import CryptoKit

struct VerifiedDownload: Sendable {
    enum Provider: String, Sendable {
        case microsoft = "Microsoft"
        case github = "GitHub"

        func accepts(_ url: URL) -> Bool {
            switch self {
            case .microsoft: return WindowsRelease.isMicrosoft(url)
            case .github:
                guard url.scheme == "https", url.user == nil, url.password == nil,
                      url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
                return host == "github.com" || host == "release-assets.githubusercontent.com"
            }
        }
    }

    let provider: Provider
    let name: String
    let url: URL
    let sha256: String
    let size: Int64?
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let download: VerifiedDownload
    let report: Reporter
    let partial: URL
    let completion: AsyncThrowingStream<Void, Error>.Continuation

    init(_ download: VerifiedDownload, partial: URL, completion: AsyncThrowingStream<Void, Error>.Continuation,
         report: @escaping Reporter) {
        self.download = download
        self.partial = partial
        self.completion = completion
        self.report = report
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(download.provider.accepts) == true ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200,
              response.url.map(download.provider.accepts) == true else {
            completion.finish(throwing: WinBootError("\(download.provider.rawValue) couldn’t deliver \(download.name). Try again later."))
            return
        }
        do {
            // The system removes its temporary file as soon as this method returns.
            try FileManager.default.moveItem(at: location, to: partial)
        } catch {
            completion.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        completion.finish(throwing: error)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if let limit = download.size, totalBytesWritten > limit {
            completion.finish(throwing: WinBootError("\(download.name) exceeds the expected download size."))
            downloadTask.cancel()
            return
        }
        let total = download.size ?? totalBytesExpectedToWrite
        // Don't format byte counts for every network packet.
        let stride: Int64 = 512 * 1024
        guard totalBytesWritten == total || totalBytesWritten / stride != (totalBytesWritten - bytesWritten) / stride else { return }
        report(JobProgress(title: "Downloading \(download.name)",
                           detail: total > 0 ? "\(byteCount(totalBytesWritten)) of \(byteCount(total))" : byteCount(totalBytesWritten),
                           fraction: total > 0 ? Double(totalBytesWritten) / Double(total) : nil))
    }
}

enum Transfer {
    static func download(_ release: WindowsRelease, to destination: URL,
                         configuration: URLSessionConfiguration = .ephemeral, report: @escaping Reporter) async throws {
        let request = VerifiedDownload(provider: .microsoft, name: "Windows 11", url: release.url,
                                       sha256: release.sha256, size: nil)
        try await download(request, to: destination, configuration: configuration, report: report)
    }

    @discardableResult
    static func download(_ request: VerifiedDownload, to destination: URL,
                         configuration: URLSessionConfiguration = .ephemeral,
                         report: @escaping Reporter) async throws -> SHA256.Digest {
        try Task.checkCancellation()
        guard request.provider.accepts(request.url) else { throw WinBootError("Unexpected download source for \(request.name).") }
        report(JobProgress(title: "Downloading \(request.name)", detail: "Connecting to \(request.provider.rawValue)…"))
        let file = destination.appendingPathExtension("partial")
        let (completion, continuation) = AsyncThrowingStream<Void, Error>.makeStream()
        let delegate = DownloadProgress(request, partial: file, completion: continuation, report: report)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer {
            session.invalidateAndCancel()
            try? FileManager.default.removeItem(at: file)
        }
        let task = session.downloadTask(with: request.url)
        continuation.onTermination = { @Sendable reason in
            if case .cancelled = reason { task.cancel() }
        }
        task.resume()
        for try await _ in completion {}
        try Task.checkCancellation()
        let size = try fileSize(file)
        guard size > 0, request.size == nil || request.size == size else {
            throw WinBootError("The download size for \(request.name) is incorrect. The file was discarded.")
        }
        let hash = try stream(file) { bytes in
            report(JobProgress(title: "Checking the download", detail: "Checking the SHA-256 checksum for \(request.name)",
                               fraction: Double(bytes) / Double(size)))
        }
        guard hash.map({ String(format: "%02x", $0) }).joined() == request.sha256 else {
            throw WinBootError("The SHA-256 checksum for \(request.name) didn’t match. The download was discarded.")
        }
        try FileManager.default.moveItem(at: file, to: destination)
        return hash
    }

    static func fileSize(_ url: URL) throws -> Int64 {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            throw WinBootError("Can’t read the size of \(url.lastPathComponent).")
        }
        return Int64(size)
    }

    static func checkSpace(at folder: URL, required: Int64) throws {
        if let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
           Int64(free) < required {
            throw WinBootError("WinBoot needs \(byteCount(required)) of temporary space on this Mac. Free up space and try again.")
        }
    }

    /// Bounded memory for multi-gigabyte images. Exclusive creation prevents both
    /// following a destination symlink and replacing a file in case of a collision.
    @discardableResult
    static func stream(_ file: URL, to target: URL? = nil, progress: (Int64) -> Void) throws -> SHA256.Digest {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        _ = fcntl(input.fileDescriptor, F_NOCACHE, 1)
        var output: FileHandle?
        if let target {
            let fd = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        }
        defer { try? output?.close() }
        var sha = SHA256()
        var bytes: Int64 = 0
        while let block = try input.read(upToCount: 4 * 1024 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            try output?.write(contentsOf: block)
            sha.update(data: block)
            bytes += Int64(block.count)
            progress(bytes)
        }
        try output?.close()
        output = nil
        return sha.finalize()
    }
}
