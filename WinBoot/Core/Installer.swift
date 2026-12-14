import Foundation
import CryptoKit

struct InstallFile: Sendable {
    let original: URL
    let relativePath: String
    let size: Int64
    var verifiedHash: SHA256.Digest?
}

struct SetupOptions: Sendable, Equatable {
    var preferLocalAccount = false
    var excludeWindowsUpdateDrivers = false
}

struct Installer: Sendable {
    static let fatLimit = Int64(UInt32.max)
    let files: [InstallFile]
    let architecture: Architecture
    var bytes: Int64 { files.reduce(0) { $0 + $1.size } }
    var requiredSpace: Int64 { bytes + 128 * 1024 * 1024 + Int64(files.count) * 32768 }

    /// ISO contents and unpacked tools must both be safe to copy to FAT32.
    static func scanFiles(at root: URL, source: String) throws -> (files: [InstallFile], names: Set<String>) {
        let fm = FileManager.default
        var failure: Error?
        let properties: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let items = fm.enumerator(at: root, includingPropertiesForKeys: Array(properties),
                                        errorHandler: { _, error in failure = error; return false }) else {
            throw WinBootError("WinBoot couldn’t read \(source).")
        }
        var files: [InstallFile] = []
        var seen = Set<String>()
        for case let url as URL in items {
            try Task.checkCancellation()
            let metadata = try url.resourceValues(forKeys: properties)
            guard metadata.isSymbolicLink != true else { throw WinBootError("Unexpected symbolic link in \(source).") }
            let path = url.pathComponents.suffix(items.level).joined(separator: "/")
            let key = path.lowercased()
            guard !path.isEmpty, !path.contains("\\"), !path.contains(":"),
                  !path.split(separator: "/").contains(".."), seen.insert(key).inserted else {
                throw WinBootError("Invalid or duplicate file name in \(source).")
            }
            if metadata.isDirectory == true { continue }
            guard metadata.isRegularFile == true, let length = metadata.fileSize else {
                throw WinBootError("Can’t read \(path) in \(source).")
            }
            files.append(InstallFile(original: url, relativePath: path, size: Int64(length)))
        }
        if let failure { throw failure }
        return (files, seen)
    }

    static func inspect(at root: URL, scratch: URL, helper: URL, expected: Architecture?,
                        setup: SetupOptions = SetupOptions(), packages: [DriverPackage] = [],
                        configuration: URLSessionConfiguration = .ephemeral,
                        maxFileSize: Int64 = fatLimit, report: @escaping Reporter) async throws -> Installer {
        report(JobProgress(title: "Checking the installer", detail: "Looking for Windows Setup and UEFI boot files…"))
        let (contents, seen) = try scanFiles(at: root, source: "the Windows ISO")
        var files: [InstallFile] = []
        var image: InstallFile?
        for item in contents {
            let key = item.relativePath.lowercased()
            if ["sources/install.wim", "sources/install.esd"].contains(key) {
                guard image == nil else { throw WinBootError("There are multiple installation images in this ISO.") }
                image = item
            } else {
                guard item.size <= fatLimit else { throw WinBootError("\(item.relativePath) is too large for FAT32.") }
                files.append(item)
            }
        }
        let names = Set(files.filter { $0.size > 0 }.map { $0.relativePath.lowercased() })
        guard let image, image.size > 0, names.contains("sources/boot.wim"), names.contains("setup.exe"),
              let architecture = Architecture.allCases.first(where: { names.contains("efi/boot/" + $0.loader) }),
              expected == nil || architecture == expected else {
            throw WinBootError("Choose a Windows 11 ISO with Windows Setup, an installation image and the correct UEFI boot loader.")
        }
        if setup != SetupOptions() || !packages.isEmpty {
            let existing = ["autounattend.xml", "unattend.xml", "sources/autounattend.xml", "sources/unattend.xml",
                            "sources/$oem$/$$/panther/unattend.xml", "sources/$oem$/$$/panther/unattend/unattend.xml",
                            "$oem$/$$/panther/unattend.xml", "$oem$/$$/panther/unattend/unattend.xml"]
            guard seen.isDisjoint(with: existing) else {
                throw WinBootError("This ISO already contains Windows Setup instructions. Turn off both setup options and deselect packages to keep them, or choose a standard Windows 11 ISO.")
            }
            var manifestHash: String?
            if !packages.isEmpty {
                // Enabling a configuration set can activate other OEM content.
                // Don't silently merge it with the user's selection.
                guard seen.isDisjoint(with: ["$oem$", "sources/$oem$"]) else {
                    throw PackageError(detail: "This ISO already contains an $OEM$ folder. Deselect the packages or choose a standard Windows ISO.")
                }
                guard !Architecture.allCases.contains(where: { $0 != architecture && seen.contains("efi/boot/" + $0.loader) }) else {
                    throw PackageError(detail: "This ISO has multiple PC architectures. Choose a single-architecture ISO or deselect the packages.")
                }
                do {
                    let payload = try await preparePackages(packages, architecture: architecture, in: scratch,
                                                            configuration: configuration, report: report)
                    files += payload.files
                    manifestHash = payload.manifestHash
                } catch {
                    try Task.checkCancellation()
                    throw PackageError(detail: error.localizedDescription)
                }
            }
            files.append(try setupAnswer(in: scratch, architecture: architecture, setup: setup, manifestHash: manifestHash))
        }
        if image.size > maxFileSize {
            guard !seen.contains(where: { $0.wholeMatch(of: /sources\/install[0-9]*\.swm/) != nil }) else {
                throw WinBootError("This ISO already contains split images.")
            }
            let partMiB = min(3800, Int(maxFileSize / (1024 * 1024)))
            let parts = try split(image, scratch: scratch, helper: helper, partMiB: partMiB, report: report)
            files.append(contentsOf: parts)
        } else {
            files.append(image)
        }
        return Installer(files: files, architecture: architecture)
    }

    /// Keep the scripts inside Setup's cached answer file. Never execute a
    /// script from removable media or depend on $OEM$ to deliver the policy.
    private static func setupAnswer(in scratch: URL, architecture: Architecture, setup: SetupOptions,
                                    manifestHash: String?) throws -> InstallFile {
        let processor = architecture == .x64 ? "amd64" : "arm64"
        var scripts = [String]()
        var tasks = [String]()
        func addScript(_ name: String, argument: String = "") throws {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ps1") else {
                throw WinBootError("The Windows Setup script \(name) is missing. Reinstall WinBoot.")
            }
            let script = try String(contentsOf: url, encoding: .utf8)
            scripts.append("    <\(name)>\(xmlText(script))</\(name)>")
            tasks.append(#"& ([scriptblock]::Create($u.unattend.Extensions.\#(name)))"# + argument)
        }
        // Windows starts separate FirstLogonCommands concurrently. Use one
        // invocation so the independent steps can report to the same log.
        func command() -> String {
            let steps = tasks.map { "try { \($0) } catch { $_ }" }.joined(separator: "; ")
            return xmlText(#"powershell.exe -NoProfile -NonInteractive -Command "& { $u=[xml]::new(); $u.Load($env:windir+'/Panther/unattend.xml'); \#(steps) } *>> ($env:windir+'/Panther/WinBoot.log'); exit 0""#)
        }
        var sections = ["""
        <?xml version="1.0" encoding="utf-8"?>
        <unattend xmlns="urn:schemas-microsoft-com:unattend">
          <settings pass="windowsPE">
            <component name="Microsoft-Windows-Setup" processorArchitecture="\(processor)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
              <UseConfigurationSet>\(manifestHash != nil)</UseConfigurationSet>
            </component>
          </settings>
        """]
        if setup.excludeWindowsUpdateDrivers {
            // Make the DWORD effective immediately, even on editions without
            // gpedit. Persist it in the local GPO and check again at sign-in.
            try addScript("DriverPolicy")
            sections.append(#"""
              <settings pass="specialize" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <component name="Microsoft-Windows-Deployment" processorArchitecture="\#(processor)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
                  <RunSynchronous>
                    <RunSynchronousCommand wcm:action="add">
                      <Order>1</Order>
                      <Path>%SystemRoot%\System32\reg.exe add HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate /v ExcludeWUDriversInQualityUpdate /t REG_DWORD /d 1 /f</Path>
                    </RunSynchronousCommand>
                    <RunSynchronousCommand wcm:action="add">
                      <Order>2</Order>
                      <Path>\#(command())</Path>
                    </RunSynchronousCommand>
                  </RunSynchronous>
                </component>
              </settings>
            """#)
        }
        if let manifestHash { try addScript("CopyPackages", argument: " '\(manifestHash)'") }
        if setup.preferLocalAccount || !tasks.isEmpty {
            sections.append("""
              <settings pass="oobeSystem" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="\(processor)" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            """)
            if setup.preferLocalAccount {
                sections.append("""
                      <OOBE>
                        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
                        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
                      </OOBE>
                """)
            }
            if !tasks.isEmpty {
                sections.append("""
                      <FirstLogonCommands>
                        <SynchronousCommand wcm:action="add">
                          <Order>1</Order>
                          <CommandLine>\(command())</CommandLine>
                        </SynchronousCommand>
                      </FirstLogonCommands>
                """)
            }
            sections.append("""
                </component>
              </settings>
            """)
        }
        if !scripts.isEmpty {
            sections.append(#"  <Extensions xmlns="urn:winboot:setup">"#)
            sections += scripts
            sections.append("  </Extensions>")
        }
        sections.append("</unattend>")
        let file = scratch.appending(path: "Autounattend.xml")
        let bytes = Data(sections.joined(separator: "\n").utf8)
        try bytes.write(to: file, options: .withoutOverwriting)
        return InstallFile(original: file, relativePath: file.lastPathComponent, size: Int64(bytes.count),
                           verifiedHash: SHA256.hash(data: bytes))
    }

    private static func xmlText(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func split(_ image: InstallFile, scratch: URL, helper: URL,
                              partMiB: Int, report: @escaping Reporter) throws -> [InstallFile] {
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw WinBootError("The bundled Windows image tool is missing. Reinstall WinBoot.")
        }
        let folder = scratch.appending(path: "Parts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var wim = image.original
        if wim.pathExtension.lowercased() == "esd" {
            try Transfer.checkSpace(at: scratch, required: image.size * 3)
            report(JobProgress(title: "Preparing the installer", detail: "Converting the compressed Windows image…"))
            wim = scratch.appending(path: "install.wim")
            try SystemTool.run(helper, ["export", image.original.path, "all", wim.path, "--compress=LZX", "--threads=4"],
                               cancellable: true, output: { _ in })
        }
        let total = try Transfer.fileSize(wim)
        try Transfer.checkSpace(at: scratch, required: total + 256 * 1024 * 1024)
        let first = folder.appending(path: "install.swm")
        let title = "Preparing the installer"
        let detail = "Splitting the Windows image for FAT32…"
        report(JobProgress(title: title, detail: detail))
        try SystemTool.run(helper, ["split", wim.path, first.path, String(partMiB), "--check"], cancellable: true) { chunk in
            let line = String(decoding: chunk, as: UTF8.self)
            if let percent = line.matches(of: /([0-9]+)%/).last, let value = Double(percent.1) {
                report(JobProgress(title: title, detail: detail, fraction: value / 100))
            }
        }
        let count = try FileManager.default.contentsOfDirectory(atPath: folder.path).count
        guard count > 0 else { throw WinBootError("The Windows image couldn’t be split.") }
        let prefix = image.relativePath.split(separator: "/")[0]
        return try (1...count).map { n in
            let name = n == 1 ? "install.swm" : "install\(n).swm"
            let part = folder.appending(path: name)
            let size = try Transfer.fileSize(part)
            guard size > 0, size <= fatLimit else { throw WinBootError("A Windows image part won’t fit on FAT32.") }
            return InstallFile(original: part, relativePath: "\(prefix)/\(name)", size: size)
        }
    }

    func checkSources() throws {
        for file in files {
            guard try Transfer.fileSize(file.original) == file.size else {
                throw WinBootError("The Windows files changed after preparation. Choose the installer again.")
            }
            if let expected = file.verifiedHash, try Transfer.stream(file.original, progress: { _ in }) != expected {
                throw WinBootError("\(file.original.lastPathComponent) changed after verification. Prepare the installer again.")
            }
        }
    }

    func write(to volume: URL, report: Reporter) throws {
        let fm = FileManager.default
        let volumeNumber = try fm.attributesOfItem(atPath: volume.path)[.systemNumber] as? NSNumber
        guard let volumeNumber else { throw WinBootError("Can’t identify the destination volume.") }
        let total = bytes
        var written: Int64 = 0
        var checksums: [SHA256.Digest] = []
        var directories = Set<URL>()
        for file in files {
            let target = volume.appending(path: file.relativePath)
            let directory = target.deletingLastPathComponent()
            guard try fm.attributesOfItem(atPath: volume.path)[.systemNumber] as? NSNumber == volumeNumber else {
                throw WinBootError("The USB volume changed during the copy.")
            }
            if directories.insert(directory).inserted {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let hash = try Transfer.stream(file.original, to: target) { bytes in
                report(JobProgress(title: "Creating the installer", detail: "\(byteCount(written + bytes)) of \(byteCount(total))",
                                   fraction: Double(written + bytes) / Double(total)))
            }
            if let expected = file.verifiedHash, hash != expected {
                throw WinBootError("\(file.original.lastPathComponent) changed during the copy.")
            }
            checksums.append(hash)
            written += file.size
        }

        var checked: Int64 = 0
        for (file, hash) in zip(files, checksums) {
            let target = volume.appending(path: file.relativePath)
            let actual = try Transfer.stream(target) { bytes in
                report(JobProgress(title: "Verifying the USB drive", detail: "\(byteCount(checked + bytes)) of \(byteCount(total))",
                                   fraction: Double(checked + bytes) / Double(total)))
            }
            guard actual == hash, try Transfer.fileSize(target) == file.size else {
                throw WinBootError("Verification failed for \(file.relativePath). Try a different USB drive.")
            }
            checked += file.size
        }
    }
}
