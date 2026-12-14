import SwiftUI

struct SettingsView: View {
    private enum Section { case packages, setup }
    @State private var section = Section.packages
    @Bindable var wizard: Wizard
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            tabs
                .frame(width: 300)
                .frame(maxWidth: .infinity)
            Group {
                switch section {
                case .packages: packages
                case .setup: setup
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 18))
            HStack {
                Text(selectionSummary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 544, height: 584)
    }

    @ViewBuilder private var tabs: some View {
        let picker = Picker("Settings", selection: $section) {
            Text("Packages").tag(Section.packages)
            Text("Windows Setup").tag(Section.setup)
        }
        .labelsHidden()
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            picker.pickerStyle(.tabs)
        } else {
            picker.pickerStyle(.segmented)
        }
        #else
        picker.pickerStyle(.segmented)
        #endif
    }

    private var selectionSummary: String {
        let count = wizard.packages.count
        guard count > 0 else { return "No packages selected" }
        let selection = count == 1 ? "1 package" : "\(count) packages"
        guard let arch = wizard.targetArchitecture else { return selection + " · Processor detected from ISO" }
        let bytes = wizard.packages.reduce(0) { $0 + ($1.asset(for: arch)?.bytes ?? 0) }
        return "\(selection) · \(byteCount(bytes)) download"
    }

    private var packages: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("At first sign-in, Windows copies the portable apps to **WinBoot Packages** on your desktop. You choose when to run them.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(DriverPackage.catalog) { package in
                    if package != DriverPackage.catalog.first { Divider() }
                    packageRow(package)
                }
            }
            Label("WinBoot checks each download’s SHA-256 hash. Only run apps you trust, especially unsigned ones.", systemImage: "checkmark.shield")
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.74))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func packageRow(_ package: DriverPackage) -> some View {
        let available = wizard.targetArchitecture.map { package.asset(for: $0) != nil } ?? true
        let detail = available ? package.summary : "Requires an Intel or AMD PC running x64 Windows."
        let selection = Binding(
            get: { wizard.packages.contains(package) },
            set: { enabled in
                if enabled { wizard.packages.insert(package) }
                else { wizard.packages.remove(package) }
            }
        )
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(package.name).font(.headline)
                    Link(destination: package.releasePage) {
                        HStack(spacing: 2) {
                            Text(package.version)
                            Image(systemName: "arrow.up.right").font(.caption2)
                        }
                    }
                    .font(.callout)
                    .accessibilityLabel("\(package.name) \(package.version) release notes on GitHub")
                    .help("View release on GitHub")
                    if package.unsigned {
                        Text("Unsigned")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(scheme == .dark ? Color.orange : Color(red: 0.63, green: 0.28, blue: 0.02))
                    }
                    if wizard.targetArchitecture == nil && package.arm64 == nil {
                        Text("x64 only")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(package.name, isOn: selection)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!available)
                .accessibilityHint(detail)
                .help(package.instructions)
        }
        .frame(minHeight: 72)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("These options also appear on the start page. You can use either one with any package selection.")
            GlassGroup { SetupToggles(setup: $wizard.setup) }
            Text("Local account").font(.headline)
            Text("Keep the PC offline until you create your account. Some Windows versions still require Microsoft sign-in.")
                .foregroundStyle(.secondary)
            Text("Driver updates").font(.headline)
            Text("The driver policy applies to routine quality updates on supported editions. Windows Home may ignore it. Setup and feature updates can still install drivers.")
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
