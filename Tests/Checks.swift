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

    static func validateAnswer(_ file: URL, processor: String, setup: SetupOptions) throws {
        let document = try XMLDocument(contentsOf: file, options: [.nodeLoadExternalEntitiesNever])
        guard let root = document.rootElement(), root.name == "unattend",
              root.uri == "urn:schemas-microsoft-com:unattend" else {
            throw WinBootError("Invalid Windows answer file")
        }
        var passes = [("windowsPE", "Microsoft-Windows-Setup")]
        var expected = ["UseConfigurationSet": ("component", "false")]
        if setup.excludeWindowsUpdateDrivers {
            passes.append(("specialize", "Microsoft-Windows-Deployment"))
            expected["Order"] = ("RunSynchronousCommand", "1")
            expected["Path"] = ("RunSynchronousCommand", #"%SystemRoot%\System32\reg.exe add HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate /v ExcludeWUDriversInQualityUpdate /t REG_DWORD /d 1 /f"#)
        }
        if setup.preferLocalAccount {
            passes.append(("oobeSystem", "Microsoft-Windows-Shell-Setup"))
            expected["HideOnlineAccountScreens"] = ("OOBE", "true")
            expected["HideWirelessSetupInOOBE"] = ("OOBE", "true")
        }
        let components = try root.nodes(forXPath: "./*[local-name()='settings']/*[local-name()='component']") as? [XMLElement] ?? []
        try check(components.count == passes.count, "Unexpected number of setup components")
        for (element, (pass, name)) in zip(components, passes) {
            try check((element.parent as? XMLElement)?.attribute(forName: "pass")?.stringValue == pass &&
                      element.attribute(forName: "name")?.stringValue == name &&
                      element.attribute(forName: "processorArchitecture")?.stringValue == processor,
                      "Wrong Windows pass, component or architecture")
            if pass == "specialize" {
                let actions = try element.nodes(forXPath: "./*[local-name()='RunSynchronous']/*[local-name()='RunSynchronousCommand']/@*[local-name()='action']")
                try check(actions.count == 1 && actions[0].uri == "http://schemas.microsoft.com/WMIConfig/2002/State" &&
                          actions[0].stringValue == "add", "Missing Windows Setup command action")
            }
        }
        let leaves = try root.nodes(forXPath: ".//*[not(*)]")
        try check(leaves.count == expected.count && Set(leaves.compactMap(\.name)) == Set(expected.keys),
                  "The answer file must contain only the requested settings")
        for leaf in leaves {
            let setting = expected[leaf.name ?? ""]
            try check(leaf.parent?.name == setting?.0 && leaf.stringValue == setting?.1, "Unexpected answer value")
        }
    }

    static func exerciseFiles(in temp: URL, helper: URL, diskImage: Bool) async throws {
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
        func inspect(_ arch: Architecture, setup: SetupOptions = SetupOptions(), limit: Int64 = Installer.fatLimit) throws -> Installer {
            try Installer.inspect(at: source, scratch: parts, helper: helper, expected: arch,
                                  setup: setup, maxFileSize: limit, report: { _ in })
        }
        try mustFail("Missing loader accepted") { _ = try inspect(.x64) }
        try Data("test loader".utf8).write(to: source.appending(path: "efi/boot/bootx64.efi"))
        try mustFail("Wrong architecture accepted") { _ = try inspect(.arm64) }
        let link = source.appending(path: "link")
        try fm.createSymbolicLink(at: link, withDestinationURL: data)
        try mustFail("Symbolic link accepted") { _ = try inspect(.x64) }
        try fm.removeItem(at: link)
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
            try mustFail("Replaced a custom answer file") { _ = try inspect(.x64, setup: setup) }
        }
        let preserved = try inspect(.x64).files.first { $0.relativePath.lowercased() == "autounattend.xml" }
        try check(preserved != nil && (try Data(contentsOf: preserved!.original)) == custom, "Lost custom setup")
        try fm.removeItem(at: existing)

        func checkOptions(_ arch: Architecture, processor: String) throws {
            let standard = try inspect(arch)
            try check(!standard.files.contains { $0.relativePath.lowercased() == "autounattend.xml" },
                      "Default settings added an answer file")
            for setup in options {
                let installer = try inspect(arch, setup: setup)
                let answers = installer.files.filter { $0.relativePath.lowercased() == "autounattend.xml" }
                try check(answers.count == 1, "Expected one \(arch) answer file")
                try validateAnswer(answers[0].original, processor: processor, setup: setup)
                try fm.removeItem(at: answers[0].original)
            }
        }
        let x64Loader = source.appending(path: "efi/boot/bootx64.efi")
        let armLoader = source.appending(path: "efi/boot/bootaa64.efi")
        try fm.moveItem(at: x64Loader, to: armLoader)
        try checkOptions(.arm64, processor: "arm64")
        try fm.moveItem(at: armLoader, to: x64Loader)
        try checkOptions(.x64, processor: "amd64")
        let installer = try inspect(.x64, setup: both, limit: 1024 * 1024)
        try check(!fm.fileExists(atPath: source.appending(path: "Autounattend.xml").path), "Changed the ISO source")
        print("PASS  All x64 and Arm64 account and driver options, standard setup and custom answer file protection")
        try check(installer.files.filter { $0.relativePath.hasSuffix(".swm") }.count > 1, "Image not split")
        try check(!installer.files.contains { $0.relativePath == "sources/install.wim" }, "Original WIM still being copied")

        func verifyCopy(_ target: URL) throws {
            try installer.checkSources()
            try installer.write(to: target, report: { _ in })
            try validateAnswer(target.appending(path: "Autounattend.xml"), processor: "amd64", setup: both)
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
            return
        }

        // Only create and attach private images. There is no eraseDisk call in this test.
        let iso = temp.appending(path: "fixture.iso")
        try SystemTool.run(SystemTool.hdiutil, ["makehybrid", "-udf", "-o", iso.path, source.path])
        let job = InstallJob()
        do {
            let result = try await job.prepare(.local(iso), setup: drivers, report: { _ in })
            try check(result.architecture == .x64 && result.setup == drivers, "Wrong setup options in review")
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
                                    diskImage: CommandLine.arguments.contains("--disk-image"))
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
