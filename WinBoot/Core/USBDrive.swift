import Foundation
import IOKit

struct USBDrive: Equatable, Identifiable, Sendable {
    let disk: String
    let id: UInt64
    let model: String
    let size: Int64
    let volumes: [String]
    var name: String { volumes.first ?? model }
    var description: String { "\(model) · \(byteCount(size)) · \(disk)" }

    // A kernel registry ID changes on unplug/replug, even if the new disk has
    // the same model, capacity, label, and reused /dev/disk number.
    static func registryID(_ disk: String) -> UInt64? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, disk))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var identifier: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &identifier) == KERN_SUCCESS, identifier != 0 else { return nil }
        return identifier
    }

    static func isWholeDisk(_ disk: String) -> Bool {
        disk.wholeMatch(of: /disk[1-9][0-9]*/) != nil
    }

    static func eligible(_ info: [String: Any], disk: String) -> Bool {
        isWholeDisk(disk) &&
        info["DeviceIdentifier"] as? String == disk &&
        info["DeviceNode"] as? String == "/dev/\(disk)" &&
        info["WholeDisk"] as? Bool == true &&
        info["Internal"] as? Bool == false &&
        info["OSInternalMedia"] as? Bool != true &&
        info["VirtualOrPhysical"] as? String == "Physical" &&
        info["BusProtocol"] as? String == "USB" &&
        info["RemovableMedia"] as? Bool == true &&
        info["WritableMedia"] as? Bool == true &&
        info["Ejectable"] as? Bool == true
    }

    static func scan() throws -> [USBDrive] {
        let listing = try SystemTool.plist(SystemTool.diskutil, ["list", "-plist", "external", "physical"])
        let disks = listing["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        return disks.compactMap { entry in
            guard let disk = entry["DeviceIdentifier"] as? String,
                  isWholeDisk(disk), let id = registryID(disk),
                  let info = try? SystemTool.plist(SystemTool.diskutil, ["info", "-plist", disk]),
                  eligible(info, disk: disk), registryID(disk) == id,
                  let size = info["TotalSize"] as? Int64, size > 0 else { return nil }
            let partitions = entry["Partitions"] as? [[String: Any]] ?? []
            guard !partitions.contains(where: { $0["MountPoint"] as? String == "/" }) else { return nil }
            let labels = partitions.compactMap { $0["VolumeName"] as? String }
                .filter { !$0.isEmpty && $0 != "EFI" }
            return USBDrive(disk: disk, id: id, model: info["MediaName"] as? String ?? "USB drive",
                            size: size, volumes: labels)
        }
    }

    func checkIdentity() throws {
        guard try Self.scan().contains(self), Self.registryID(disk) == id else {
            throw WinBootError("The selected drive changed or was disconnected. Select the USB drive again.")
        }
    }

    func eraseAndMount() throws -> URL {
        // This is the sole destructive operation. Keep the identity check next to it.
        try checkIdentity()
        try SystemTool.run(SystemTool.diskutil, ["eraseDisk", "MS-DOS FAT32", "WIN11", "MBRFormat", disk])
        for _ in 0..<16 {
            guard Self.registryID(disk) == id else { break }
            if let info = try? SystemTool.plist(SystemTool.diskutil, ["info", "-plist", disk + "s1"]),
               let mount = try? Self.destination(for: info, disk: disk) {
                return mount
            }
            Thread.sleep(forTimeInterval: 0.35)
        }
        throw WinBootError("The new WIN11 volume wasn’t mounted on the selected drive. No files were copied.")
    }

    static func destination(for info: [String: Any], disk: String) throws -> URL {
        guard isWholeDisk(disk),
              info["DeviceIdentifier"] as? String == disk + "s1",
              info["ParentWholeDisk"] as? String == disk,
              info["VolumeName"] as? String == "WIN11",
              info["FilesystemType"] as? String == "msdos",
              info["FilesystemName"] as? String == "MS-DOS FAT32",
              info["WritableVolume"] as? Bool == true,
              let path = info["MountPoint"] as? String,
              path.hasPrefix("/Volumes/"), URL(filePath: path).deletingLastPathComponent().path == "/Volumes"
        else { throw WinBootError("macOS couldn’t confirm the FAT32 volume on the selected USB drive.") }
        let url = URL(filePath: path, directoryHint: .isDirectory)
        guard url.resolvingSymlinksInPath().path == path,
              try url.resourceValues(forKeys: [.isVolumeKey]).isVolume == true else {
            throw WinBootError("The destination is no longer mounted.")
        }
        return url
    }

    func eject() -> Bool {
        guard Self.registryID(disk) == id else { return false }
        return (try? SystemTool.run(SystemTool.diskutil, ["eject", disk])) != nil
    }
}
