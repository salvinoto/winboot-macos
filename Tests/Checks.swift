import Foundation
import AppKit
import CryptoKit
import Synchronization

// URLSession runs the real download and hash path without transferring a Windows ISO.
private final class MockISO: URLProtocol, @unchecked Sendable {
    static let data = Data(repeating: 0x31, count: 2 * 1024 * 1024)
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Length": String(Self.data.count)])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct Checks {
    static func check(_ condition: Bool, _ reason: String) throws {
        if !condition { throw WinBootError(reason) }
    }

    static func mustFail(_ reason: String, _ work: () throws -> Void) throws {
        do { try work() } catch { return }
        throw WinBootError(reason)
    }

    static func diskSafety() throws {
        let valid: [String: Any] = [
            "DeviceIdentifier": "disk4", "DeviceNode": "/dev/disk4", "Internal": false, "WholeDisk": true,
            "RemovableMedia": true, "WritableMedia": true, "Ejectable": true, "BusProtocol": "USB",
            "VirtualOrPhysical": "Physical"
        ]
        try check(USBDrive.eligible(valid, disk: "disk4"), "Valid removable flash drive rejected")
        for key in valid.keys {
            var incomplete = valid
            incomplete[key] = nil
            try check(!USBDrive.eligible(incomplete, disk: "disk4"), "Missing \(key) allowed")
        }
        let changed: [String: Any] = [
            "Internal": true, "WholeDisk": false, "RemovableMedia": false, "WritableMedia": false,
            "Ejectable": false, "BusProtocol": "Thunderbolt", "VirtualOrPhysical": "Virtual", "OSInternalMedia": true
        ]
        for (key, value) in changed {
            var unsafe = valid
            unsafe[key] = value
            try check(!USBDrive.eligible(unsafe, disk: "disk4"), "Unsafe \(key) allowed")
        }
        for invalid in ["disk0", "disk", "disk2s1", "disk 3", "/dev/disk1", "disk-1", "disk1\n", "disk16x"] {
            try check(!USBDrive.isWholeDisk(invalid), "Unsafe identifier \(invalid) allowed")
        }
        try check(!USBDrive.eligible(valid, disk: "disk5"), "Mismatched device allowed")
        let one = USBDrive(disk: "disk4", id: 1, model: "Drive", size: 16_000_000_000, volumes: [])
        let two = USBDrive(disk: "disk4", id: 2, model: "Drive", size: 16_000_000_000, volumes: [])
        try check(one != two, "Reused device number was treated as the same drive")
        print("PASS  Removable disk safety and identity")
    }

    static func links() throws {
        let hash = String(repeating: "A", count: 64)
        let url = "https://software.download.prss.microsoft.com/windows.iso?key=x"
        let release = try WindowsRelease(result: ["url": url, "hash": hash])
        try check(release.sha256 == hash.lowercased(), "SHA-256 normalization failed")
        for invalid in ["http://microsoft.com/file.iso", "https://notmicrosoft.com/file.iso",
                        "https://microsoft.com.example.net/file.iso", "https://microsoft.com/file.exe",
                        "https://user@microsoft.com/file.iso", "file:///tmp/image.iso"] {
            try mustFail("Allowed \(invalid)") { _ = try WindowsRelease(result: ["url": invalid, "hash": hash]) }
        }
        try mustFail("Missing checksum allowed") { _ = try WindowsRelease(result: ["url": url]) }
        print("PASS  Microsoft download URL and checksum constraints")
    }

    static func download(in folder: URL) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockISO.self]
        let link = "https://software.download.prss.microsoft.com/test.iso"
        let hash = SHA256.hash(data: MockISO.data).map { String(format: "%02x", $0) }.joined()
        let target = folder.appending(path: "Download.iso")
        let release = try WindowsRelease(result: ["url": link, "hash": hash])
        let progress = Mutex(false)
        try await Transfer.download(release, to: target, configuration: config) { event in
            if event.title == "Downloading Windows 11", event.fraction != nil { progress.withLock { $0 = true } }
        }
        try check(try Data(contentsOf: target) == MockISO.data, "Download changed")
        try check(progress.withLock { $0 }, "No download progress received")
        try FileManager.default.removeItem(at: target)
        let wrong = try WindowsRelease(result: ["url": link, "hash": String(repeating: "0", count: 64)])
        do {
            try await Transfer.download(wrong, to: target, configuration: config, report: { _ in })
            throw WinBootError("Corrupt download accepted")
        } catch let error as WinBootError where error.message.contains("SHA-256") {}
        try check(!FileManager.default.fileExists(atPath: target.path), "Corrupt ISO was kept")
        print("PASS  Download, progress and rejection of a mismatched SHA-256")
    }

    static var mockConfig: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockISO.self]
        return config
    }

    static func fixture(bytes: Int64 = Int64(MockISO.data.count), hash: String? = nil) -> DriverPackage {
        let digest = hash ?? SHA256.hash(data: MockISO.data).map { String(format: "%02x", $0) }.joined()
        let asset = DriverPackage.Asset(filename: "Test.exe", bytes: bytes, sha256: digest)
        return DriverPackage(name: "Test", version: "1", repository: "example/fixture", summary: "",
                             instructions: "Test guide", unsigned: true, x64: asset, arm64: asset)
    }

    static func checkPackages(in folder: URL, source: URL, helper: URL) async throws {
        let github = VerifiedDownload.Provider.github
        for url in ["https://github.com/a", "https://release-assets.githubusercontent.com/a"] {
            try check(github.accepts(URL(string: url)!) && !WindowsRelease.isMicrosoft(URL(string: url)!),
                      "Incorrect provider for \(url)")
        }
        for url in ["http://github.com/a", "https://github.com.example.net/a", "https://user@github.com/a",
                    "https://github.com:8080/a", "https://raw.githubusercontent.com/a", "https://microsoft.com/a"] {
            try check(!github.accepts(URL(string: url)!), "Invalid package redirect allowed")
        }
        let fm = FileManager.default
        let good = fixture()
        let file = folder.appending(path: "Test.exe")
        func prepare(_ packages: [DriverPackage]) async throws -> Installer {
            try await Installer.inspect(at: source, scratch: folder, helper: helper, expected: nil,
                                        packages: packages, configuration: mockConfig, report: { _ in })
        }
        func rejected(_ package: DriverPackage, reason: String) async throws {
            do {
                _ = try await prepare([package])
                throw WinBootError("Package validation failed open")
            } catch let error as PackageError where error.detail.contains(reason) {}
            try check(!fm.fileExists(atPath: file.path) && !fm.fileExists(atPath: file.path + ".partial"),
                      "Rejected package was kept")
        }
        let arm = source.appending(path: "efi/boot/bootaa64.efi")
        let x64 = source.appending(path: "efi/boot/bootx64.efi")
        try fm.moveItem(at: x64, to: arm)
        try await rejected(DriverPackage.catalog[0], reason: "x64 Windows")
        try fm.copyItem(at: arm, to: x64)
        try await rejected(good, reason: "multiple PC architectures")
        try fm.removeItem(at: arm)
        for path in ["$Oem$", "sources/$OEM$"] {
            let conflict = source.appending(path: path)
            try fm.createDirectory(at: conflict, withIntermediateDirectories: false)
            try await rejected(good, reason: "$OEM$")
            try fm.removeItem(at: conflict)
        }
        try await rejected(fixture(bytes: good.x64.bytes + 1), reason: "size")
        try await rejected(fixture(hash: String(repeating: "0", count: 64)), reason: "SHA-256")
        let base = try await prepare([])
        try check(!base.files.contains { $0.relativePath.contains("$OEM$") }, "Packages added without consent")
        let installer = try await prepare([good])
        let path = "$OEM$/$1/WinBoot Packages"
        let files = installer.files.filter { $0.relativePath.hasPrefix("$OEM$") }
        try check(files.map(\.relativePath) == [path + "/Test.exe", path + "/Read me.txt", path + "/WinBoot.json"],
                  "Unexpected package layout")
        let guide = try String(contentsOf: folder.appending(path: "Read me.txt"), encoding: .utf8)
        try check(guide.contains(good.x64.sha256) && guide.contains(good.instructions) && !guide.contains("UniGetUI"),
                  "Package instructions must match the selection")
        try check(installer.requiredSpace > base.requiredSpace + good.x64.bytes, "Package sizes missing from drive preflight")
        try installer.checkSources()
        try Data(repeating: 0, count: MockISO.data.count).write(to: file)
        try mustFail("Same-size change in verified package accepted") { try installer.checkSources() }
        print("PASS  Package sources, opt-in, architecture, OEM collisions, checksum, size, layout and tamper checks")
    }

    static func validateAnswer(_ file: URL, processor: String, setup: SetupOptions, manifest: URL? = nil) throws {
        let document = try XMLDocument(contentsOf: file, options: [.nodeLoadExternalEntitiesNever])
        guard let root = document.rootElement(), root.name == "unattend",
              root.uri == "urn:schemas-microsoft-com:unattend" else {
            throw WinBootError("Invalid Windows answer file")
        }
        let drivers = setup.excludeWindowsUpdateDrivers
        let firstLogon = drivers || manifest != nil
        var passes = [("windowsPE", "Microsoft-Windows-Setup")]
        if drivers { passes.append(("specialize", "Microsoft-Windows-Deployment")) }
        if setup.preferLocalAccount || firstLogon { passes.append(("oobeSystem", "Microsoft-Windows-Shell-Setup")) }
        let components = try root.nodes(forXPath: "./*[local-name()='settings']/*[local-name()='component']") as? [XMLElement] ?? []
        try check(components.count == passes.count, "Unexpected number of setup components")
        for (element, (pass, name)) in zip(components, passes) {
            try check((element.parent as? XMLElement)?.attribute(forName: "pass")?.stringValue == pass &&
                      element.attribute(forName: "name")?.stringValue == name &&
                      element.attribute(forName: "processorArchitecture")?.stringValue == processor,
                      "Wrong Windows pass, component or architecture")
            let actions = try element.nodes(forXPath: ".//@*[local-name()='action']")
            let count = pass == "specialize" ? 2 : (pass == "oobeSystem" && firstLogon ? 1 : 0)
            try check(actions.count == count && actions.allSatisfy {
                $0.uri == "http://schemas.microsoft.com/WMIConfig/2002/State" && $0.stringValue == "add"
            }, "Missing Windows Setup command action")
        }

        func values(_ path: String) throws -> [String] {
            let xpath = path.split(separator: "/").map { "/*[local-name()='\($0)']" }.joined()
            return try root.nodes(forXPath: "." + xpath).compactMap(\.stringValue)
        }
        let componentsPath = "settings/component/"
        try check(try values(componentsPath + "UseConfigurationSet") == [String(manifest != nil)],
                  "Only package selections should enable the root configuration set")
        for screen in ["HideOnlineAccountScreens", "HideWirelessSetupInOOBE"] {
            try check(try values(componentsPath + "OOBE/" + screen) == (setup.preferLocalAccount ? ["true"] : []),
                      "Unexpected local account setting")
        }
        let specialize = componentsPath + "RunSynchronous/RunSynchronousCommand/"
        let login = componentsPath + "FirstLogonCommands/SynchronousCommand/"
        let paths = try values(specialize + "Path")
        let commands = try values(login + "CommandLine")
        try check(try values(specialize + "Order") == (drivers ? ["1", "2"] : []), "Wrong specialize order")
        try check(try values(login + "Order") == (firstLogon ? ["1"] : []), "Wrong first-logon order")
        try check(paths.count == (drivers ? 2 : 0) && paths.allSatisfy { $0.utf16.count <= 259 },
                  "Invalid RunSynchronous command count or length")
        try check(commands.count == (firstLogon ? 1 : 0) && commands.allSatisfy { $0.utf16.count <= 1024 },
                  "First-logon tasks must share a single valid command")
        let policy = try values("Extensions/DriverPolicy")
        let copy = try values("Extensions/CopyPackages")
        try check(policy.count == (drivers ? 1 : 0) && copy.count == (manifest == nil ? 0 : 1),
                  "Included an unrequested setup script")
        if drivers {
            let reg = #"%SystemRoot%\System32\reg.exe add HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate /v ExcludeWUDriversInQualityUpdate /t REG_DWORD /d 1 /f"#
            try check(paths[0] == reg && paths[1].contains("Extensions.DriverPolicy") && !paths[1].contains("CopyPackages"),
                      "Driver policy must apply before sign-in without copying to the SYSTEM desktop")
            try check(policy[0].contains("ExcludeWUDriversInQualityUpdate") &&
                      policy[0].contains("OpenLocalMachineGPO(1)") && policy[0].contains("GetRegistryKey(2,") &&
                      policy[0].contains("policy.Save(true, true,"), "Missing computer GPO save")
        }
        if let command = commands.first {
            try check(command.contains("Extensions.DriverPolicy") == drivers &&
                      command.contains("Extensions.CopyPackages") == (manifest != nil) &&
                      command.contains("WinBoot.log"), "Wrong first-logon tasks")
        }
        if let manifest {
            let hash = try Transfer.stream(manifest) { _ in }.map { String(format: "%02x", $0) }.joined()
            try check(commands[0].contains("'\(hash)'") && copy[0].contains("DesktopDirectory") &&
                      copy[0].contains("$OEM$/$1/WinBoot Packages"), "Desktop copy isn't bound to the selected package set")
        }
        let leaves = try root.nodes(forXPath: "./*[local-name()='settings']//*[not(*)]")
        try check(leaves.count == 1 + (drivers ? 4 : 0) + (setup.preferLocalAccount ? 2 : 0) + (firstLogon ? 2 : 0),
                  "Unexpected setup settings")
    }

    static func exerciseFiles(in temp: URL, helper: URL, diskImage: Bool, livePackages: Bool) async throws {
        let fm = FileManager.default
        let source = temp.appending(path: "Tree")
        let data = temp.appending(path: "Data")
        let parts = temp.appending(path: "Staging")
        for folder in [data, parts, source.appending(path: "sources"), source.appending(path: "efi/boot")] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for n in 1...6 {
            try Data(repeating: UInt8(n), count: 640 * 1024).write(to: data.appending(path: "\(n).bin"))
        }
        try SystemTool.run(helper, ["capture", data.path, source.appending(path: "sources/install.wim").path,
                                   "Test", "--compress=none", "--check"])
        try Data("test boot image".utf8).write(to: source.appending(path: "sources/boot.wim"))
        try Data("test setup".utf8).write(to: source.appending(path: "setup.exe"))
        func inspect(_ arch: Architecture, setup: SetupOptions = SetupOptions(), packages: [DriverPackage] = [],
                     scratch: URL = parts, live: Bool = false, limit: Int64 = Installer.fatLimit) async throws -> Installer {
            try await Installer.inspect(at: source, scratch: scratch, helper: helper, expected: arch,
                                        setup: setup, packages: packages, configuration: live ? .ephemeral : mockConfig,
                                        maxFileSize: limit, report: { _ in })
        }
        func reject(_ reason: String, arch: Architecture = .x64, setup: SetupOptions = SetupOptions(),
                    packages: [DriverPackage] = []) async throws {
            do { _ = try await inspect(arch, setup: setup, packages: packages) } catch is WinBootError { return }
            throw WinBootError(reason)
        }
        try await reject("Missing loader accepted")
        try Data("test loader".utf8).write(to: source.appending(path: "efi/boot/bootx64.efi"))
        try await reject("Wrong architecture accepted", arch: .arm64)
        let link = source.appending(path: "link")
        try fm.createSymbolicLink(at: link, withDestinationURL: data)
        try await reject("Symbolic link accepted")
        try fm.removeItem(at: link)
        let packageTests = temp.appending(path: "Packages")
        try fm.createDirectory(at: packageTests, withIntermediateDirectories: false)
        try await checkPackages(in: packageTests, source: source, helper: helper)
        let local = SetupOptions(preferLocalAccount: true)
        let drivers = SetupOptions(excludeWindowsUpdateDrivers: true)
        let both = SetupOptions(preferLocalAccount: true, excludeWindowsUpdateDrivers: true)
        let options = [local, drivers, both]
        try check(SetupOptions() == SetupOptions(preferLocalAccount: false, excludeWindowsUpdateDrivers: false),
                  "Setup changes must be opt-in")
        let existing = source.appending(path: "AUTOUNATTEND.XML")
        let custom = Data("Custom setup".utf8)
        try custom.write(to: existing)
        for setup in options {
            try await reject("Replaced a custom answer file", setup: setup)
        }
        try await reject("Packages replaced a custom answer file", packages: [fixture()])
        let preserved = try await inspect(.x64).files.first { $0.relativePath.lowercased() == "autounattend.xml" }
        try check(preserved != nil && (try Data(contentsOf: preserved!.original)) == custom, "Lost custom setup")
        try fm.removeItem(at: existing)

        func checkOptions(_ arch: Architecture, processor: String) async throws {
            let standard = try await inspect(arch)
            try check(!standard.files.contains { $0.relativePath.lowercased() == "autounattend.xml" },
                      "Default settings added an answer file")
            for packages in [[], [fixture()]] {
                for setup in packages.isEmpty ? options : options + [SetupOptions()] {
                    let scratch = temp.appending(path: UUID().uuidString)
                    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
                    let installer = try await inspect(arch, setup: setup, packages: packages, scratch: scratch)
                    let answers = installer.files.filter { $0.relativePath.lowercased() == "autounattend.xml" }
                    try check(answers.count == 1, "Expected one \(arch) answer file")
                    let manifest = packages.isEmpty ? nil : scratch.appending(path: "WinBoot.json")
                    try validateAnswer(answers[0].original, processor: processor, setup: setup, manifest: manifest)
                    try fm.removeItem(at: scratch)
                }
            }
        }
        let x64Loader = source.appending(path: "efi/boot/bootx64.efi")
        let armLoader = source.appending(path: "efi/boot/bootaa64.efi")
        try fm.moveItem(at: x64Loader, to: armLoader)
        try await checkOptions(.arm64, processor: "arm64")
        let catalog = DriverPackage.catalog
        let armPackages = catalog.filter { $0.asset(for: .arm64) != nil }
        try check(armPackages.map(\.name) == ["UniGetUI"], "Unexpected Arm64 packages")
        if livePackages {
            let staged = try await inspect(.arm64, packages: armPackages, scratch: temp, live: true)
            try staged.checkSources()
            try check(staged.files.contains { $0.relativePath.hasSuffix("/UniGetUI/UniGetUI.exe") },
                      "Missing Arm64 executable")
            print("PASS  Live Arm64 package download, verification and extraction")
        }
        try fm.moveItem(at: armLoader, to: x64Loader)
        try await checkOptions(.x64, processor: "amd64")
        let installer = try await inspect(.x64, setup: both, packages: livePackages ? catalog : [fixture()],
                                          live: livePackages, limit: 1024 * 1024)
        try check(!fm.fileExists(atPath: source.appending(path: "Autounattend.xml").path), "Changed the ISO source")
        print("PASS  All x64 and Arm64 account, driver and package combinations and custom answer file protection")
        try check(installer.files.filter { $0.relativePath.hasSuffix(".swm") }.count > 1, "Image not split")
        try check(!installer.files.contains { $0.relativePath == "sources/install.wim" }, "Original WIM still being copied")

        func verifyCopy(_ target: URL) throws {
            try installer.checkSources()
            try installer.write(to: target, report: { _ in })
            let desktop = target.appending(path: Installer.packageFolder)
            let manifest = desktop.appending(path: "WinBoot.json")
            try validateAnswer(target.appending(path: "Autounattend.xml"), processor: "amd64", setup: both, manifest: manifest)
            let hashes = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifest))
            try check(hashes.count == installer.files.filter { $0.relativePath.hasPrefix(Installer.packageFolder + "/") }.count - 1,
                      "Incomplete package manifest")
            for (path, expected) in hashes {
                let hash = try Transfer.stream(desktop.appending(path: path)) { _ in }
                try check(hash.map { String(format: "%02x", $0) }.joined() == expected, "Manifest mismatch for \(path)")
            }
            if let pwsh = ProcessInfo.processInfo.environment["WINBOOT_PWSH"] {
                try SystemTool.run(URL(filePath: pwsh), ["-NoProfile", "-NonInteractive", "-File",
                                                        "Tests/CheckSetup.ps1", target.path, temp.path])
                print("PASS  PowerShell policy helper compilation, desktop copy, USB recovery and tamper rejection")
            }
            if livePackages {
                for file in ["Dydus-0.6.1-portable.exe", "DriverBuddy.exe", "TinyNvidiaUpdateChecker.exe",
                             "UniGetUI/UniGetUI.exe", "UniGetUI/ForceUniGetUIPortable", "Read me.txt"] {
                    try check(fm.fileExists(atPath: desktop.appending(path: file).path), "Missing \(file)")
                }
                print("PASS  Live x64 catalog verified, unpacked and copied with both setup options")
            }
            print("PASS  Local setup and Windows Update driver policy together at the root of the target")
            let swm = target.appending(path: "sources/install.swm")
            try SystemTool.run(helper, ["verify", swm.path, "--ref=" + target.appending(path: "sources/install*.swm").path])
            try mustFail("Overwrote an existing installation") { try installer.write(to: target, report: { _ in }) }
            print("PASS  Windows image split, copy, read-back checksums, wimlib verification and overwrite refusal")
        }

        if !diskImage {
            let target = temp.appending(path: "Target")
            try fm.createDirectory(at: target, withIntermediateDirectories: false)
            try verifyCopy(target)
            // Pass the actual answer file and inert payload to the Windows
            // runner. Never export a real download or the mock OS image.
            if !livePackages, let path = ProcessInfo.processInfo.environment["WINBOOT_SETUP_FIXTURE"] {
                let destination = URL(filePath: path, directoryHint: .isDirectory)
                try fm.createDirectory(at: destination, withIntermediateDirectories: false)
                for name in ["Autounattend.xml", "$OEM$"] {
                    try fm.copyItem(at: target.appending(path: name), to: destination.appending(path: name))
                }
            }
            return
        }

        // Only create and attach private images. There is no eraseDisk call in this test.
        let iso = temp.appending(path: "fixture.iso")
        try SystemTool.run(SystemTool.hdiutil, ["makehybrid", "-udf", "-o", iso.path, source.path])
        let job = InstallJob()
        do {
            let selection = livePackages ? catalog.filter { $0.name == "TinyNvidiaUpdateChecker" } : []
            let result = try await job.prepare(.local(iso), setup: drivers, packages: selection, report: { _ in })
            try check(result.architecture == .x64 && result.setup == drivers && result.packages == selection,
                      "Wrong setup options or packages in review")
            try await job.cleanUp()
        } catch {
            try? await job.cleanUp()
            throw error
        }
        print("PASS  UDF ISO snapshot, read-only mount, preflight and cleanup")
        let sparse = temp.appending(path: "usb.sparseimage")
        try SystemTool.run(SystemTool.hdiutil, ["create", "-size", "512m", "-layout", "MBRSPUD",
                                              "-fs", "MS-DOS FAT32", "-type", "SPARSE", "-volname", "WIN11", sparse.path])
        let attached = try SystemTool.plist(SystemTool.hdiutil, ["attach", "-nobrowse", "-plist", sparse.path])
        let entities = attached["system-entities"] as! [[String: Any]]
        let mount = entities.compactMap { $0["mount-point"] as? String }.first!
        defer { _ = try? SystemTool.run(SystemTool.hdiutil, ["detach", mount]) }
        let info = try SystemTool.plist(SystemTool.diskutil, ["info", "-plist", mount])
        let disk = info["ParentWholeDisk"] as! String
        try check(info["BusProtocol"] as? String == "Disk Image", "Expected disposable disk image")
        try check(!USBDrive.eligible(info, disk: disk), "Disk image allowed in drive picker")
        let destination = try USBDrive.destination(for: info, disk: disk)
        try check(destination.path == mount, "Incorrect destination")
        try verifyCopy(destination)
        print("PASS  Temporary MBR/FAT32 disk image")
    }

    @MainActor static func main() async {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "WinBoot-Tests-" + UUID().uuidString)
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: root) }
            try diskSafety()
            try links()
            try await download(in: root)
            let executable = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent()
            try await exerciseFiles(in: root, helper: executable.appending(path: "wimlib-imagex"),
                                    diskImage: CommandLine.arguments.contains("--disk-image"),
                                    livePackages: CommandLine.arguments.contains("--live-packages"))
            if CommandLine.arguments.contains("--live") {
                _ = NSApplication.shared
                for arch in Architecture.allCases {
                    let release = try await MicrosoftCatalog().resolve(architecture: arch, language: "English")
                    var request = URLRequest(url: release.url)
                    request.httpMethod = "HEAD"
                    let (_, response) = try await URLSession.shared.data(for: request)
                    try check((response as? HTTPURLResponse)?.statusCode == 200, "ISO link unavailable")
                    print("PASS  \(arch) \(release.version ?? "")  \(byteCount(response.expectedContentLength))")
                }
            }
        } catch {
            print("FAIL ", error.localizedDescription)
            exit(1)
        }
    }
}
