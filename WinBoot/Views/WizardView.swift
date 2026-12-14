import SwiftUI

struct WizardView: View {
    @Bindable var wizard: Wizard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmErase = false

    var body: some View {
        VStack(spacing: 0) {
            DriveArtwork(screen: wizard.screen)
                .padding(.top, 12)
            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 27, weight: .bold))
                    .tracking(-0.55)
                    .accessibilityAddTraits(.isHeader)
                    .contentTransition(.opacity)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary.opacity(0.74))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: false)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
            .padding(.horizontal, 30)
            content
                .frame(width: 478)
                .padding(.top, 26)
                .id(wizard.screen)
                .transition(.opacity)
            Spacer(minLength: 10)
            footer
        }
        .frame(width: 614, height: 622)
        .background { Backdrop() }
        .overlay(alignment: .topTrailing) {
            if wizard.screen == .setup {
                Button { wizard.showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
                .controlSize(.large)
                .overlay(alignment: .topTrailing) {
                    if !wizard.packages.isEmpty {
                        Text("\(wizard.packages.count)")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(.blue, in: .circle)
                            .offset(x: 4, y: -3)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Settings")
                .accessibilityValue(wizard.packages.count == 1 ? "1 package selected" : "\(wizard.packages.count) packages selected")
                .help("Settings and optional Windows packages (⌘,)")
                .padding(.trailing, 24)
                .padding(.top, 6)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: wizard.screen)
        .task(id: wizard.screen) { await wizard.watchDrives() }
        .sheet(isPresented: $wizard.showHelp) { HelpView(architecture: wizard.architecture) }
        .sheet(isPresented: $wizard.showSettings) { SettingsView(wizard: wizard) }
        .alert(item: $wizard.problem) { issue in
            if issue.offerISO {
                return Alert(title: Text(issue.title), message: Text(issue.detail + "\n\nYou can also download an ISO from Microsoft and choose it as the source."),
                             primaryButton: .default(Text("Open Microsoft")) { NSWorkspace.shared.open(wizard.architecture.page) },
                             secondaryButton: .cancel(Text("Close")))
            }
            return Alert(title: Text(issue.title), message: Text(issue.detail))
        }
        .alert("Erase the entire USB drive?", isPresented: $confirmErase, presenting: wizard.selected) { _ in
            Button("Cancel", role: .cancel) { }.keyboardShortcut(.defaultAction)
            Button("Erase and Create", role: .destructive) { wizard.create() }
        } message: { drive in
            let volumes = drive.volumes.isEmpty ? "" : "\n\(drive.volumes.joined(separator: " · "))"
            Text("\(drive.description)\(volumes)\n\nAll files and partitions on this drive will be permanently erased. This can’t be undone.")
        }
    }

    private var title: String {
        switch wizard.screen {
        case .setup: "Create a Windows 11 USB"
        case .drives: "Choose a USB drive"
        case .preparing, .writing: wizard.cancelling ? "Cancelling…" : wizard.progress.title
        case .review: "Ready to create your USB?"
        case .done: "Your USB is ready"
        }
    }

    private var subtitle: String {
        switch wizard.screen {
        case .setup: "Make a bootable installer for your PC with a 16 GB or larger USB drive."
        case .drives: "Select a removable drive. You’ll confirm before anything is erased."
        case .preparing: wizard.cancelling ? "Removing temporary files…" : wizard.progress.detail
        case .writing: "Keep your USB drive connected until WinBoot finishes."
        case .review: "All files on the selected drive will be permanently erased."
        case .done: wizard.isEjected
            ? "The installer has been verified and ejected. You can unplug it now."
            : "The installer has been verified. Eject the drive in Finder before unplugging it."
        }
    }

    @ViewBuilder private var content: some View {
        switch wizard.screen {
        case .setup: SourceOptions(wizard: wizard)
        case .drives: DrivePicker(wizard: wizard)
        case .review:
            if let drive = wizard.selected, let summary = wizard.summary {
                GlassGroup {
                    DetailRow(icon: wizard.iso == nil ? "checkmark.seal" : "opticaldisc", title: "Installer") {
                        Text(wizard.iso?.lastPathComponent ?? ["Windows 11", summary.version, summary.architecture.rawValue]
                            .compactMap { $0 }.joined(separator: " · "))
                    }
                    GroupDivider()
                    DetailRow(icon: "externaldrive", title: "USB drive") { Text(drive.description) }
                    GroupDivider()
                    DetailRow(icon: "internaldrive", title: "New volume") { Text("WIN11 · FAT32") }
                    GroupDivider()
                    DetailRow(icon: "person.crop.circle", title: "Account setup") {
                        Text(summary.setup.preferLocalAccount ? "Prefer a local account" : "Installer default")
                    }
                    GroupDivider()
                    DetailRow(icon: "arrow.triangle.2.circlepath", title: "Driver updates") {
                        Text(summary.setup.excludeWindowsUpdateDrivers ? "Exclude from quality updates" : "Installer default")
                    }
                    if !summary.packages.isEmpty {
                        GroupDivider()
                        DetailRow(icon: "shippingbox", title: "Packages") {
                            Text(summary.packages.map(\.name).joined(separator: ", "))
                                .lineLimit(2)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
            }
        case .preparing, .writing:
            VStack(spacing: 14) {
                if let fraction = wizard.progress.fraction, !wizard.cancelling {
                    ProgressView(value: min(1, max(0, fraction)))
                        .progressViewStyle(.linear)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                HStack {
                    Text(wizard.screen == .writing ? wizard.progress.detail : "Your USB drive hasn’t been changed.")
                        .lineLimit(1)
                    Spacer()
                    if let fraction = wizard.progress.fraction, !wizard.cancelling {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.secondary)
            }
            .padding(22)
            .glassEffect(in: .rect(cornerRadius: 22))
            .padding(.top, 17)
        case .done:
            let setup = wizard.summary?.setup ?? SetupOptions()
            let hasPackages = wizard.summary?.packages.isEmpty == false
            GlassGroup {
                instruction(1, setup.preferLocalAccount
                    ? "Keep the PC offline and connect the USB drive."
                    : "Connect the USB drive to your PC.")
                GroupDivider()
                instruction(2, "Start the PC and open its boot menu.")
                GroupDivider()
                instruction(3, hasPackages
                    ? "Boot from the UEFI USB. Leave it in through sign-in."
                    : "Select the UEFI USB drive to start Windows Setup.")
                if setup.preferLocalAccount {
                    GroupDivider()
                    instruction(4, "Create your local account before going online.")
                }
                if hasPackages {
                    GroupDivider()
                    instruction(setup.preferLocalAccount ? 5 : 4, "Open WinBoot Packages on the Windows desktop.")
                } else if setup.excludeWindowsUpdateDrivers {
                    GroupDivider()
                    instruction(setup.preferLocalAccount ? 5 : 4, "Install your preferred drivers after Windows Setup.")
                }
            }
        }
    }

    private func instruction(_ step: Int, _ text: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "\(step).circle.fill")
                .foregroundStyle(.blue)
                .font(.system(size: 19))
                .frame(width: 21)
            Text(text).font(.system(size: 14))
            Spacer()
        }
        .frame(height: 49)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            switch wizard.screen {
            case .setup:
                Button { wizard.showHelp = true } label: {
                    Image(systemName: "questionmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityLabel("Help")
                .help("What you need")
                Spacer()
                primary("Continue", action: wizard.advance)
            case .drives, .review:
                Button("Back", action: wizard.back)
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if wizard.screen == .review {
                    Button("Erase and Create…") { confirmErase = true }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                } else {
                    let download = wizard.summary == nil && (wizard.iso == nil || !wizard.packages.isEmpty)
                    primary(download ? "Download" : "Continue", action: wizard.advance)
                        .disabled(wizard.selected.map(wizard.fits) != true)
                }
            case .preparing:
                Spacer()
                Button("Cancel", action: wizard.cancel)
                    .buttonStyle(.glass).keyboardShortcut(.cancelAction)
                    .disabled(wizard.cancelling)
            case .writing: Spacer()
            case .done:
                Button("Start Over", action: wizard.startOver).buttonStyle(.glass)
                Spacer()
                primary("Done") { NSApplication.shared.terminate(nil) }
            }
        }
        .controlSize(.extraLarge)
        .frame(height: 38)
        .overlay {
            if wizard.screen != .done {
                HStack(spacing: 7) {
                    ForEach(1...3, id: \.self) { step in
                        Capsule()
                            .fill(step == wizard.screen.step ? Color.blue : Color.secondary.opacity(0.28))
                            .frame(width: step == wizard.screen.step ? 18 : 7, height: 7)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Step \(wizard.screen.step) of 3")
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 21)
    }

    private func primary(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).frame(minWidth: 80)
        }
        .buttonStyle(.glassProminent)
        .keyboardShortcut(.defaultAction)
    }
}
