import Foundation

enum InstallSource: Sendable {
    case download(WindowsRelease, Architecture)
    case local(URL)
}

struct InstallerSummary: Sendable {
    let architecture: Architecture
    let requiredSpace: Int64
    let version: String?
    let setup: SetupOptions
    let packages: [DriverPackage]
}

struct PackageError: LocalizedError {
    let detail: String
    var errorDescription: String? { detail }
}

/// Owns the private working directory and read-only disk image from download
/// through confirmation. No physical disk is modified during prepare().
actor InstallJob {
    private let workspace = FileManager.default.temporaryDirectory
        .appending(path: "WinBoot-" + UUID().uuidString, directoryHint: .isDirectory)
    private var mount: URL?
    private var installer: Installer?

    func prepare(_ source: InstallSource, setup: SetupOptions = SetupOptions(), packages: [DriverPackage] = [],
                 report: @escaping Reporter) async throws -> InstallerSummary {
        let fm = FileManager.default
        try fm.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let iso = workspace.appending(path: "Windows.iso")
        let version: String?
        let expected: Architecture?
        switch source {
        case let .download(release, architecture):
            version = release.version
            expected = architecture
            try Transfer.checkSpace(at: workspace, required: 18_000_000_000)
            try await Transfer.download(release, to: iso, report: report)
        case let .local(url):
            expected = nil
            version = nil
            // Snapshot the user's ISO so it cannot change between review and write.
            let size = try Transfer.fileSize(url)
            guard size > 0, url.pathExtension.lowercased() == "iso",
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw WinBootError("Select a Windows 11 ISO file.")
            }
            if clonefile(url.path, iso.path, 0) != 0 {
                try Transfer.checkSpace(at: workspace, required: size)
                try Transfer.stream(url, to: iso) { bytes in
                    report(JobProgress(title: "Reading the ISO", detail: url.lastPathComponent,
                                       fraction: Double(bytes) / Double(size)))
                }
            }
        }

        try Task.checkCancellation()
        report(JobProgress(title: "Opening the ISO", detail: "Mounting the installer read-only…"))
        let root = workspace.appending(path: "Image", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        try SystemTool.run(SystemTool.hdiutil, ["attach", "-readonly", "-nobrowse", "-mountpoint", root.path, iso.path])
        mount = root
        try Task.checkCancellation()
        guard let helper = Bundle.main.url(forAuxiliaryExecutable: "wimlib-imagex") else {
            throw WinBootError("The Windows image tool is missing from this copy of WinBoot.")
        }
        let base = try Installer.inspect(at: root, scratch: workspace, helper: helper, expected: expected,
                                         setup: setup, report: report)
        let result: Installer
        do {
            result = try await base.addingPackages(packages, in: workspace, report: report)
        } catch {
            try Task.checkCancellation()
            throw PackageError(detail: error.localizedDescription)
        }
        try Task.checkCancellation()
        installer = result
        return InstallerSummary(architecture: result.architecture, requiredSpace: result.requiredSpace,
                                version: version, setup: setup, packages: packages)
    }

    func create(on drive: USBDrive, report: @escaping Reporter) throws -> Bool {
        guard let installer, installer.requiredSpace <= drive.size else {
            throw WinBootError("The installer doesn’t fit on this drive.")
        }
        try installer.checkSources()
        report(JobProgress(title: "Erasing the USB drive", detail: "Formatting \(drive.model) as FAT32…"))
        let destination = try drive.eraseAndMount()
        try installer.write(to: destination, report: report)
        report(JobProgress(title: "Finishing up", detail: "Ejecting the USB drive…"))
        return drive.eject()
    }

    func cleanUp() throws {
        installer = nil
        if let mount {
            do { try SystemTool.run(SystemTool.hdiutil, ["detach", mount.path]) }
            catch {
                // This path belongs to the private, read-only image, never the USB.
                try SystemTool.run(SystemTool.hdiutil, ["detach", "-force", mount.path])
            }
            self.mount = nil
        }
        if FileManager.default.fileExists(atPath: workspace.path) {
            try FileManager.default.removeItem(at: workspace)
        }
    }
}
