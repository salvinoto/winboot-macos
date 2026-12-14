import SwiftUI

struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 17)
            .padding(.vertical, 2)
            .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

struct GroupDivider: View {
    var body: some View { Divider().opacity(0.7).padding(.leading, 32) }
}

struct DetailRow<Value: View>: View {
    let icon: String
    let title: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.blue)
                .frame(width: 21)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .fixedSize()
            Spacer(minLength: 6)
            value
                .font(.system(size: 14))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.primary.opacity(0.78))
        }
        .frame(height: 49)
        .contentShape(Rectangle())
    }
}

struct SourceOptions: View {
    @Bindable var wizard: Wizard

    var body: some View {
        GlassGroup {
            option(icon: wizard.iso == nil ? "arrow.down.circle" : "opticaldisc",
                   title: "Source", value: wizard.iso?.lastPathComponent ?? "Latest from Microsoft") {
                Button { wizard.iso = nil } label: {
                    if wizard.iso == nil {
                        Label("Latest from Microsoft", systemImage: "checkmark")
                    } else {
                        Text("Latest from Microsoft")
                    }
                }
                Divider()
                Button("Choose ISO File…", action: wizard.chooseFile)
            }
            GroupDivider()
            if let iso = wizard.iso {
                DetailRow(icon: "folder", title: "Location") {
                    Text(iso.deletingLastPathComponent().path(percentEncoded: false)).help(iso.path(percentEncoded: false))
                }
                GroupDivider()
                DetailRow(icon: "cpu", title: "PC processor") { Text("Detected from ISO") }
            } else {
                option(icon: "globe", title: "Language", value: WindowsRelease.displayName(wizard.language)) {
                    Picker("Language", selection: $wizard.language) {
                        ForEach(WindowsRelease.languages, id: \.self) { name in
                            Text(WindowsRelease.displayName(name)).tag(name)
                        }
                    }
                    .pickerStyle(.inline)
                }
                GroupDivider()
                option(icon: "cpu", title: "PC processor", value: wizard.architecture.name) {
                    Picker("PC processor", selection: $wizard.architecture) {
                        ForEach(Architecture.allCases) { arch in Text(arch.name).tag(arch) }
                    }
                    .pickerStyle(.inline)
                }
            }
            GroupDivider()
            SetupToggles(setup: $wizard.setup)
        }
    }

    private func option<Content: View>(icon: String, title: String, value: String,
                                       @ViewBuilder options: () -> Content) -> some View {
        Menu(content: options) {
            DetailRow(icon: icon, title: title) {
                HStack(spacing: 8) {
                    Text(value)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

struct SetupToggles: View {
    @Binding var setup: SetupOptions

    var body: some View {
        setupToggle(icon: "person.crop.circle", title: "Prefer a local account",
                    detail: "Ask Windows to skip Microsoft sign-in during setup.",
                    isOn: $setup.preferLocalAccount)
            .accessibilityHint("Keep the PC offline and choose your username and password during Windows Setup.")
            .help("Ask Windows Setup to skip Microsoft sign-in and network setup. Keep the PC offline until you create your account. Support varies by Windows version.")
        GroupDivider()
        setupToggle(icon: "arrow.triangle.2.circlepath", title: "Do not include drivers with Windows Updates",
                    detail: "Install drivers manually on supported Windows editions.",
                    isOn: $setup.excludeWindowsUpdateDrivers)
            .accessibilityHint("Exclude drivers from routine Windows quality updates. Windows Home may ignore this policy.")
            .help("Skip driver packages in Windows quality updates. Windows Home may ignore this policy. Setup, feature upgrades and some security updates can still install drivers.")
    }

    private func setupToggle(icon: String, title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.blue)
                    .frame(width: 21)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .toggleStyle(.switch)
        .frame(height: 62)
        .accessibilityLabel(title)
    }
}

struct DrivePicker: View {
    @Bindable var wizard: Wizard
    var body: some View {
        if wizard.devices.isEmpty {
            VStack(spacing: 10) {
                if wizard.scanning {
                    ProgressView().controlSize(.small)
                    Text("Looking for USB drives…")
                } else {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.system(size: 27))
                        .foregroundStyle(.secondary)
                    Text(wizard.scanError == nil ? "Connect a USB flash drive" : "Can’t read external drives")
                        .font(.headline)
                    Text(wizard.scanError ?? "Removable USB drives will appear here automatically.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 147)
            .glassEffect(in: .rect(cornerRadius: 22))
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(wizard.devices) { drive in
                        let isSelected = wizard.selected == drive
                        let fits = wizard.fits(drive)
                        Button { wizard.selected = drive } label: {
                            HStack(spacing: 13) {
                                Image(systemName: "externaldrive.fill")
                                    .font(.system(size: 28))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.blue)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(drive.name).font(.system(size: 15, weight: .semibold))
                                    Text(fits ? drive.description : "\(byteCount(drive.size)) · Too small")
                                        .foregroundStyle(.primary.opacity(0.75))
                                }
                                .lineLimit(1)
                                .truncationMode(.middle)
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(isSelected ? Color.blue : Color.secondary.opacity(0.55))
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 72)
                            .contentShape(Rectangle())
                            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
                            .overlay {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 20).strokeBorder(.blue, lineWidth: 2)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .disabled(!fits)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled(false)
            .frame(maxHeight: 166)
        }
    }
}

struct HelpView: View {
    let architecture: Architecture
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What you’ll need")
                .font(.title2.bold())
            requirement("externaldrive", "A USB flash drive",
                        "Use a removable drive with 16 GB or more. Back up every partition first. WinBoot erases the entire drive.")
            requirement("desktopcomputer", "A compatible PC",
                        "Choose x64 for Intel or AMD PCs and Arm64 for Windows on Arm. Some Arm PCs need extra drivers from the manufacturer.")
            requirement("arrow.down.circle", "Windows 11",
                        "Allow about 20 GB of free space on this Mac. WinBoot verifies Microsoft downloads. To use an ISO you already trust, choose it from the Source menu.")
            requirement("person.crop.circle", "Local account setup",
                        "Turn on “Prefer a local account” and stay offline until you create it. Some versions still require Microsoft sign-in. WinBoot saves no passwords on the USB.")
            requirement("arrow.triangle.2.circlepath", "Driver updates",
                        "Exclude driver packages from Windows quality updates to install them yourself. Windows Home may ignore this policy. Setup, feature upgrades and some security updates can still install drivers.")
            requirement("shippingbox", "Optional driver tools",
                        "Open Settings → Packages on the first screen. WinBoot downloads the tools you select. After setup, open WinBoot Packages on the Windows desktop. Only run apps you trust.")
            Text("You’ll need a Windows license to activate Windows on your PC.")
                .foregroundStyle(.secondary)
            HStack {
                Link("Microsoft download page", destination: architecture.page)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(26)
        .frame(width: 508)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func requirement(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.blue).frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
