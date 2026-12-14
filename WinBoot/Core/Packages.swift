import Foundation
import CryptoKit

/// Only reviewed, versioned assets belong here. Never resolve "latest" at runtime.
struct DriverPackage: Identifiable, Hashable, Sendable {
    struct Asset: Hashable, Sendable {
        let filename: String
        let bytes: Int64
        let sha256: String
        var expandedBytes: Int64 = 0
    }

    let name: String
    let version: String
    let repository: String
    let summary: String
    let instructions: String
    let unsigned: Bool
    let x64: Asset
    var arm64: Asset?

    var id: String { repository }
    var releasePage: URL { URL(string: "https://github.com/\(repository)/releases/tag/v\(version)")! }

    func asset(for architecture: Architecture) -> Asset? {
        architecture == .x64 ? x64 : arm64
    }

    static let catalog = [
        DriverPackage(
            name: "DYDUŚ", version: "0.6.1", repository: "xNexon501/dydus",
            summary: "Checks Microsoft, PC makers and GPU vendors. Scans can run with system privileges.",
            instructions: "Open Dydus-0.6.1-portable.exe. This early release needs administrator access. On some AMD PCs a scan can run a chipset unpacker as SYSTEM.",
            unsigned: true,
            x64: Asset(filename: "Dydus-0.6.1-portable.exe", bytes: 72_292_555,
                       sha256: "a38dffc52014aebd103e336d93869266f9a2ca5f954bf7526345ff1268e152a4")),
        DriverPackage(
            name: "UniGetUI", version: "2027.1.0", repository: "Devolutions/UniGetUI",
            summary: "Lists Windows Update drivers. Enable Drivers in Settings → Extensions.",
            instructions: #"Open UniGetUI\UniGetUI.exe. In Settings > Extensions, enable Drivers. Review preselected updates before installing."#,
            unsigned: false,
            x64: Asset(filename: "UniGetUI.x64.zip", bytes: 63_683_493,
                       sha256: "c5cba7e3435b7204f54b36b6a2149b14e6a4297d37eb0fab4f8081d908b30b5c",
                       expandedBytes: 168_257_040),
            arm64: Asset(filename: "UniGetUI.arm64.zip", bytes: 60_679_411,
                         sha256: "e2eacbc009af86e7e0727e0140109026e6e0cabd60fb51fc4f9404a61cbe8caa",
                         expandedBytes: 166_587_432)),
        DriverPackage(
            name: "Driver Buddy", version: "1.2.0", repository: "Appixo/driver-buddy",
            summary: "Checks Microsoft and NVIDIA. Requires a restore point before installing drivers.",
            instructions: "Open DriverBuddy.exe. The app may offer to install itself. Driver updates require System Protection and a restore point.",
            unsigned: true,
            x64: Asset(filename: "DriverBuddy.exe", bytes: 15_714_304,
                       sha256: "2384469928594b5b18bc91c586c49c7a0521e7c639771cb29d524be9b6608bf8")),
        DriverPackage(
            name: "TinyNvidiaUpdateChecker", version: "1.30.0", repository: "HawaiiBeach/TinyNvidiaUpdateChecker",
            summary: "Downloads NVIDIA Game Ready or Studio drivers. Requires .NET Desktop Runtime 10.",
            instructions: "Open TinyNvidiaUpdateChecker.exe on a PC with an NVIDIA GPU. It may prompt for .NET Desktop Runtime 10 x64. Check the driver’s NVIDIA signature before installing.",
            unsigned: true,
            x64: Asset(filename: "TinyNvidiaUpdateChecker.exe", bytes: 3_994_424,
                       sha256: "63c28fde4d8c6d2fcb1c26585d81367975457c8417974267bc204297a4c5bcae"))
    ]
}

extension Installer {
    /// The configuration set lives beside Autounattend.xml. $1 maps to the
    /// Windows drive, independent of the user's name or desktop location.
    static let packageFolder = "$OEM$/$1/WinBoot Packages"

    static func preparePackages(_ packages: [DriverPackage], architecture: Architecture, in scratch: URL,
                                configuration: URLSessionConfiguration, report: @escaping Reporter) async throws
        -> (files: [InstallFile], manifestHash: String) {
        let folder = packageFolder
        let assets = try packages.map { package in
            guard let asset = package.asset(for: architecture) else {
                throw WinBootError("\(package.name) requires x64 Windows. Deselect it in Settings → Packages or choose an x64 ISO.")
            }
            return asset
        }
        try Transfer.checkSpace(at: scratch, required: assets.reduce(0) { $0 + $1.bytes + $1.expandedBytes })
        var additions = [InstallFile]()
        var guide = [
            "WinBoot Packages",
            "Connect to the internet, then open a tool you trust. No driver tool runs automatically. Review updates one at a time. A matching SHA-256 checksum confirms the downloaded file matches the release. It does not guarantee safety."
        ]
        for (package, asset) in zip(packages, assets) {
            try Task.checkCancellation()
            let base = "https://github.com/\(package.repository)/releases/download/v\(package.version)"
            let request = VerifiedDownload(provider: .github, name: package.name, url: URL(string: "\(base)/\(asset.filename)")!,
                                           sha256: asset.sha256, size: asset.bytes)
            let file = scratch.appending(path: asset.filename)
            let digest: SHA256.Digest
            do {
                digest = try await Transfer.download(request, to: file, configuration: configuration, report: report)
            } catch let error as URLError {
                try Task.checkCancellation()
                throw WinBootError("Couldn’t download \(package.name) from GitHub. \(error.localizedDescription) Try again or deselect it in Settings → Packages.")
            }
            if asset.expandedBytes > 0 {
                report(JobProgress(title: "Preparing \(package.name)", detail: "Unpacking the verified portable app…"))
                additions += try unpackUniGetUI(file, into: scratch.appending(path: "UniGetUI"),
                                                 prefix: folder, expectedSize: asset.expandedBytes)
            } else {
                additions.append(InstallFile(original: file, relativePath: "\(folder)/\(asset.filename)",
                                             size: asset.bytes, verifiedHash: digest))
            }
            let heading = "\(package.name) \(package.version)" + (package.unsigned ? " (unsigned)" : "")
            guide.append([heading, package.instructions, package.releasePage.absoluteString,
                          "SHA-256 (\(asset.filename))  \(asset.sha256)"].joined(separator: "\r\n"))
        }
        let readme = scratch.appending(path: "Read me.txt")
        let data = Data(guide.joined(separator: "\r\n\r\n").utf8)
        try data.write(to: readme, options: .withoutOverwriting)
        additions.append(InstallFile(original: readme, relativePath: "\(folder)/\(readme.lastPathComponent)",
                                     size: Int64(data.count), verifiedHash: SHA256.hash(data: data)))

        // Bind the first-logon copy to this selection, including every file
        // inside the verified portable ZIP and its zero-length marker.
        var hashes = [String: String]()
        for file in additions {
            let path = String(file.relativePath.dropFirst(folder.count + 1))
            guard let digest = file.verifiedHash, hashes[path] == nil else {
                throw WinBootError("Invalid package file \(path).")
            }
            hashes[path] = digest.map { String(format: "%02x", $0) }.joined()
        }
        let manifest = try JSONSerialization.data(withJSONObject: hashes, options: [.sortedKeys])
        let file = scratch.appending(path: "WinBoot.json")
        try manifest.write(to: file, options: .withoutOverwriting)
        let hash = SHA256.hash(data: manifest)
        additions.append(InstallFile(original: file, relativePath: "\(folder)/\(file.lastPathComponent)",
                                     size: Int64(manifest.count), verifiedHash: hash))
        return (additions, hash.map { String(format: "%02x", $0) }.joined())
    }

    /// Only reached after verifying the entire pinned ZIP. Keep zero-byte
    /// files, in particular ForceUniGetUIPortable, and reject links.
    private static func unpackUniGetUI(_ archive: URL, into directory: URL, prefix: String,
                                       expectedSize: Int64) throws -> [InstallFile] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try SystemTool.run(URL(filePath: "/usr/bin/tar"), ["-xkf", archive.path, "-C", directory.path], cancellable: true)
        let entries = try Self.scanFiles(at: directory, source: "the UniGetUI package").files
        guard entries.reduce(0, { $0 + $1.size }) == expectedSize, expectedSize <= Self.fatLimit,
              entries.contains(where: { $0.relativePath == "UniGetUI.exe" && $0.size > 0 }),
              entries.contains(where: { $0.relativePath == "ForceUniGetUIPortable" }) else {
            throw WinBootError("UniGetUI didn’t unpack completely. Try again.")
        }
        return try entries.map { file in
            let hash = try Transfer.stream(file.original) { _ in }
            return InstallFile(original: file.original, relativePath: "\(prefix)/UniGetUI/\(file.relativePath)",
                               size: file.size, verifiedHash: hash)
        }
    }
}
