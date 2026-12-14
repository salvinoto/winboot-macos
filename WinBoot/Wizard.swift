import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Wizard {
    enum Screen {
        case setup, drives, preparing, review, writing, done
        var step: Int {
            switch self {
            case .setup: 1
            case .drives, .preparing: 2
            case .review, .writing, .done: 3
            }
        }
    }

    struct Problem: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        var offerISO = false
    }

    var screen = Screen.setup
    var language = "English"
    var architecture = Architecture.x64 {
        didSet { checkPackageCompatibility() }
    }
    var setup = SetupOptions()
    var iso: URL? {
        didSet { checkPackageCompatibility() }
    }
    var packages = Set<DriverPackage>()
    var showSettings = false
    var devices: [USBDrive] = []
    var selected: USBDrive?
    var scanError: String?
    var scanning = false
    var problem: Problem?
    var showHelp = false
    var progress = JobProgress(title: "Preparing the installer")
    var summary: InstallerSummary?
    var isEjected = false
    var cancelling = false

    @ObservationIgnored private let catalog = MicrosoftCatalog()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var job: InstallJob?
    var hasWork: Bool { work != nil || job != nil }

    // Local ISO architecture is determined from the boot loader during preparation.
    var targetArchitecture: Architecture? { iso == nil ? architecture : nil }

    private func checkPackageCompatibility() {
        guard let targetArchitecture else { return }
        let removed = packages.filter { $0.asset(for: targetArchitecture) == nil }
        guard !removed.isEmpty else { return }
        packages.subtract(removed)
        problem = Problem(title: "Some packages require x64 Windows",
                          detail: "WinBoot removed \(removed.map(\.name).sorted().joined(separator: ", ")) from this Arm64 installer.")
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Select a Windows 11 ISO"
        panel.prompt = "Choose"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "iso") ?? .diskImage]
        if panel.runModal() == .OK, let url = panel.url { iso = url }
    }

    func watchDrives() async {
        guard screen == .drives else { return }
        scanning = true
        while screen == .drives && !Task.isCancelled {
            do {
                let result = try await Task.detached(priority: .userInitiated) { try USBDrive.scan() }.value
                guard !Task.isCancelled else { return }
                devices = result
                if let selected, !result.contains(selected) { self.selected = nil }
                scanError = nil
            } catch {
                devices = []
                selected = nil
                scanError = error.localizedDescription
            }
            scanning = false
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func fits(_ drive: USBDrive) -> Bool {
        drive.size >= (summary?.requiredSpace ?? 8_000_000_000)
    }

    func back() {
        switch screen {
        case .review:
            screen = .drives
        case .drives:
            selected = nil
            summary = nil
            screen = .setup
            if let job {
                self.job = nil
                work = Task {
                    await clean(job)
                    work = nil
                }
            }
        default: break
        }
    }

    func advance() {
        switch screen {
        case .setup:
            devices = []
            scanning = true
            screen = .drives
        case .drives:
            guard let selected, devices.contains(selected), fits(selected), work == nil else { return }
            if summary != nil {
                screen = .review
            } else {
                prepare()
            }
        default: break
        }
    }

    func cancel() {
        guard screen == .preparing, !cancelling else { return }
        cancelling = true
        work?.cancel()
    }

    private func prepare() {
        let job = InstallJob()
        self.job = job
        let local = iso
        let options = setup
        let selection = DriverPackage.catalog.filter(packages.contains)
        if let local {
            progress = JobProgress(title: "Reading the ISO", detail: local.lastPathComponent)
        } else {
            progress = JobProgress(title: "Finding Windows 11", detail: "Requesting the latest release from Microsoft…")
        }
        screen = .preparing
        work = Task {
            defer { work = nil; cancelling = false }
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Preparing Windows 11")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            let (report, consumer) = progressUpdates()
            defer { consumer.cancel() }
            do {
                let source: InstallSource
                if let local {
                    source = .local(local)
                } else {
                    let release = try await catalog.resolve(architecture: architecture, language: language)
                    source = .download(release, architecture)
                }
                let info = try await job.prepare(source, setup: options, packages: selection, report: report)
                try Task.checkCancellation()
                summary = info
                guard let selected, fits(selected) else {
                    problem = Problem(title: "Choose a larger drive",
                                      detail: "This installer needs \(byteCount(info.requiredSpace)). Your files are unchanged.")
                    self.selected = nil
                    screen = .drives
                    return
                }
                do {
                    try await Task.detached { try selected.checkIdentity() }.value
                    try Task.checkCancellation()
                    screen = .review
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    problem = Problem(title: "Select the drive again", detail: error.localizedDescription)
                    self.selected = nil
                    screen = .drives
                }
            } catch {
                if !Task.isCancelled {
                    if error is PackageError {
                        problem = Problem(title: "Couldn’t prepare the packages", detail: error.localizedDescription)
                    } else {
                        problem = Problem(title: "Couldn’t prepare Windows 11", detail: error.localizedDescription,
                                          offerISO: local == nil)
                    }
                }
                await clean(job)
                summary = nil
                self.job = nil
                screen = Task.isCancelled ? .drives : .setup
            }
        }
    }

    func create() {
        guard screen == .review, let job, let selected, summary != nil, fits(selected), work == nil else { return }
        screen = .writing
        progress = JobProgress(title: "Checking the USB drive", detail: selected.description)
        work = Task {
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Creating a Windows USB installer")
            defer { ProcessInfo.processInfo.endActivity(activity); work = nil }
            let (report, consumer) = progressUpdates()
            defer { consumer.cancel() }
            do {
                isEjected = try await job.create(on: selected, report: report)
                await clean(job)
                self.job = nil
                screen = .done
            } catch {
                problem = Problem(title: "Couldn’t finish the USB drive", detail: error.localizedDescription)
                self.selected = nil
                screen = .drives
            }
        }
    }

    private func progressUpdates() -> (Reporter, Task<Void, Never>) {
        let (stream, channel) = AsyncStream<JobProgress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let consumer = Task {
            for await update in stream {
                guard !Task.isCancelled else { break }
                progress = update
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        return ({ channel.yield($0) }, consumer)
    }

    private func clean(_ job: InstallJob) async {
        do { try await job.cleanUp() }
        catch { problem = Problem(title: "Couldn’t remove temporary files", detail: error.localizedDescription) }
    }

    func shutdown() async {
        work?.cancel()
        await work?.value
        if let job { await clean(job) }
        job = nil
    }

    func startOver() {
        guard screen == .done else { return }
        selected = nil
        summary = nil
        packages.removeAll()
        screen = .setup
    }
}
