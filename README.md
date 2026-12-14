<h1 align="center">WinBoot for Mac</h1>

<p align="center">Create a bootable Windows 11 USB drive for your PC, right from your Mac.</p>

<p align="center">
  <a href="https://github.com/salvinoto/winboot-macos/releases/latest/download/WinBoot.dmg"><img src="Docs/download.svg" width="238" alt="Download WinBoot for Mac (.dmg)"></a>
</p>
<p align="center">
  macOS 26 or later · Apple silicon and Intel · <a href="https://github.com/salvinoto/winboot-macos/releases/latest">Release notes</a> · <a href="https://salvinoto.github.io/winboot-macos/">Website</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/WinBoot-dark.png">
    <img src="Docs/WinBoot-light.png" width="546" alt="WinBoot setup showing the Settings gear with two packages selected and drivers excluded from Windows quality updates">
  </picture>
</p>

**WinBoot 1.3.1** fixes Windows Update driver exclusion and delivery of [optional driver tools](#optional-driver-tools) at first sign-in. Create a new USB to use the fixes.

## Install WinBoot

Open [WinBoot.dmg](https://github.com/salvinoto/winboot-macos/releases/latest/download/WinBoot.dmg), drag **WinBoot** into **Applications**, then open it from there.

Apple hasn’t notarized this release. If macOS can’t verify WinBoot on first launch, [review Apple’s guidance](https://support.apple.com/en-us/102445). If you trust the download, choose **System Settings → Privacy & Security → Open Anyway**.

## Make your Windows USB

You’ll need a **16 GB or larger USB flash drive** and about **20 GB of free space** on your Mac.

> [!WARNING]
> **Back up your USB drive first.** WinBoot erases the entire drive, including every partition.

1. **Choose Windows.** Keep **Latest from Microsoft** or select **Source → Choose ISO File**. For downloads, pick your language and the processor of the destination PC. Most PCs use **Intel or AMD (x64)**, even if your Mac has an Apple chip.
2. **Choose any extras.** To include driver tools, click the gear in the upper-right corner, open **Packages**, select the apps you want and click **Done**.
3. **Select your USB drive.** Click **Continue**, choose the drive, then click **Download** or **Continue**. You’ll get a chance to review before anything is erased.
4. **Create the installer.** Check the drive name, size and selected packages, then click **Erase and Create** and confirm. Wait for **Your USB is ready** before unplugging it. Eject it in Finder if prompted.
5. **Start your PC from the USB.** Connect the drive, open the PC’s boot menu during startup and choose the **UEFI** USB entry. Follow Windows Setup.

**Want a local account?** Turn on **Prefer a local account** on the first screen and keep the PC offline until you’ve created your account. Some Windows versions still require Microsoft sign-in. WinBoot saves no passwords on the USB.

**Prefer to install drivers yourself?** Turn on **Do not include drivers with Windows Updates** on the first screen. It’s off by default and works with either account choice. On [supported editions](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-update#excludewudriversinqualityupdate) such as Windows 11 Pro, Windows Update skips driver packages in routine quality updates. Windows Home may ignore this policy. Windows Setup, feature upgrades and [some security or critical updates](https://learn.microsoft.com/en-us/windows/deployment/update/waas-configure-wufb#exclude-drivers-from-quality-updates) can still install drivers.

## Optional driver tools

On the first screen, open **Settings → Packages** with the gear or **⌘,**. All packages are off by default. Going back preserves your choices. **Start Over** clears them.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/images/packages-dark.webp">
    <img src="Docs/images/packages-light.webp" width="546" alt="The Packages tab with DYDUŚ and UniGetUI selected, version links and warnings for unsigned tools">
  </picture>
</p>

WinBoot downloads the selected releases to your Mac during preparation, even with a local ISO. It checks the download sizes and SHA-256 hashes before asking to erase the USB. **Keep the USB connected until the Windows desktop appears.** At first sign-in, Windows copies the portable apps and **Read me.txt** into **WinBoot Packages** on your desktop. Open the apps from that folder. They don’t register in Installed apps or run automatically.

| Tool | PC processor | What to know |
|---|---|---|
| [DYDUŚ 0.6.1](https://github.com/xNexon501/dydus/releases/tag/v0.6.1) | x64 | Unsigned. Checks Microsoft and hardware vendors. Requires administrator privileges. On some AMD systems, [scanning can run an unpacker as SYSTEM](https://github.com/xNexon501/dydus/blob/v0.6.1/src/Dydus.Engine/AmdChipset.cs#L271-L299). |
| [UniGetUI 2027.1.0](https://github.com/Devolutions/UniGetUI/releases/tag/v2027.1.0) | x64, Arm64 | Open `UniGetUI\UniGetUI.exe` and enable **Settings → Extensions → Drivers**. Review preselected [Windows Update drivers](https://devolutions.net/unigetui/release-notes/) individually. |
| [Driver Buddy 1.2.0](https://github.com/Appixo/driver-buddy/releases/tag/v1.2.0) | x64 | Unsigned. Checks Microsoft and NVIDIA. Requires a restore point to install drivers. |
| [TinyNvidiaUpdateChecker 1.30.0](https://github.com/HawaiiBeach/TinyNvidiaUpdateChecker/releases/tag/v1.30.0) | x64 | Unsigned. NVIDIA graphics only. Requires [.NET Desktop Runtime 10 x64](https://github.com/HawaiiBeach/TinyNvidiaUpdateChecker/blob/v1.30.0/README.md#dependencies). Check the NVIDIA driver’s signature before installing. |

Only run tools you trust. A matching hash confirms the file matches the pinned release. It cannot guarantee the program or any drivers it downloads are safe. These tools run in Windows after setup and need internet access to find updates. They won’t supply missing network or storage drivers during Setup.

**Missing the folder?** You can recover the apps without reinstalling Windows. Copy the entire **WinBoot Packages** folder, including its subfolders, to your desktop. Look in these locations.

- On a USB made with WinBoot 1.3, open `sources\$OEM$\$1\Users\Default\Desktop\WinBoot Packages`.
- On a USB made with WinBoot 1.3.1, open `$OEM$\$1\WinBoot Packages`. Windows Setup also stages a copy at `%SystemDrive%\WinBoot Packages`.

Starting with WinBoot 1.3.1, check `%WINDIR%\Panther\WinBoot.log` for copy or policy errors. A non-administrator first sign-in can prevent [first-logon commands](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-firstlogoncommands) from running. If the log is missing, check `%WINDIR%\Panther\UnattendGC\setupact.log`.

## Common questions

<details>
<summary>Why isn’t my drive listed?</summary>

WinBoot shows writable, removable USB flash drives. Internal disks and external drives that report themselves as fixed disks won’t appear. Reconnect your flash drive or try another one.

</details>

<details>
<summary>What if the Windows download fails?</summary>

Download a Windows 11 ISO directly from Microsoft for [Intel or AMD](https://www.microsoft.com/en-us/software-download/windows11) or [Arm](https://www.microsoft.com/en-us/software-download/windows11arm64). In WinBoot, select **Source → Choose ISO File** and open the ISO.

</details>

<details>
<summary>Will this work with my PC?</summary>

Check the [Windows 11 requirements](https://www.microsoft.com/en-us/windows/windows-11-specifications). Choose **Arm (64-bit)** only for a Windows on Arm PC. Some Arm devices need drivers from the manufacturer. You’ll need a Windows license for activation.

</details>

## Technical details

<details>
<summary>Downloads, verification and Windows Setup options</summary>

- To verify the app download, run `shasum -a 256 ~/Downloads/WinBoot.dmg` and compare the result with the checksum on the [release page](https://github.com/salvinoto/winboot-macos/releases/latest).
- The SwiftUI wizard uses WebKit to request a temporary ISO link from Microsoft. WinBoot checks the download against Microsoft’s SHA-256 digest. For a local ISO, it checks the installer structure only. Choose a file you trust.
- WinBoot mounts the ISO read-only and checks the UEFI loader and setup files. It [splits large Windows images](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/install-windows-from-a-usb-flash-drive?view=windows-11) for FAT32. Converting large ESD files can require additional space.
- Before formatting, WinBoot rechecks the drive’s identity. It creates one MBR/FAT32 volume named `WIN11`, copies the files, verifies them with SHA-256 and requests ejection.
- If you enable either setup option or select packages, WinBoot adds one [Autounattend.xml](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview?view=windows-11) to the USB root. To preserve an ISO’s existing setup instructions, leave both switches off and deselect packages. WinBoot detects conflicting instructions and OEM folders before erasing the drive.
- **Packages** enable a [configuration set](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/wsim/distribution-shares-and-configuration-sets-overview) at the USB root. Setup can copy additional installation files to the PC, increasing temporary disk usage. At first sign-in, a PowerShell script reads the staged files or falls back to the connected WinBoot USB. It verifies the manifest and each listed file against SHA-256 hashes before publishing a writable desktop folder. It leaves existing desktop folders alone. Selecting packages alone leaves the driver policy and account setup unchanged.
- **Prefer a local account** asks Windows Setup to hide the [online account](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hideonlineaccountscreens) and [network](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hidewirelesssetupinoobe) screens during a clean installation.
- **Do not include drivers with Windows Updates** sets the machine registry value during the [specialize pass](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-deployment-runsynchronous) and [saves the local computer policy](https://learn.microsoft.com/en-us/windows/win32/api/gpedit/nf-gpedit-igrouppolicyobject-save) on editions that support it. WinBoot checks the local policy again at first sign-in. In `gpedit.msc`, open **Computer Configuration → Administrative Templates → Windows Components → Windows Update → Manage updates offered from Windows Update**. Confirm the driver exclusion is **Enabled**. To check the live registry value separately, run the following command in Windows Terminal and look for `REG_DWORD` and `0x1`.

```cmd
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v ExcludeWUDriversInQualityUpdate
```

</details>

<details>
<summary>Build, test and package WinBoot</summary>

Use macOS 26 or later and Xcode 26 or newer. Open [WinBoot.xcodeproj](WinBoot.xcodeproj) and press **⌘R**, or build a universal app in Terminal.

```sh
git clone https://github.com/salvinoto/winboot-macos.git
cd winboot-macos
xcodebuild -project WinBoot.xcodeproj -scheme WinBoot -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build/Xcode build
open .build/Xcode/Build/Products/Release/WinBoot.app
```

The default checks simulate downloads, validate packages and drive selection, verify all combinations of account, driver and package options on x64 and Arm64, and split a small WIM. With `pwsh` on the path or `WINBOOT_PWSH` set to its executable, they also compile the policy helper and simulate first sign-in, including a failed policy step, corrupted files and USB recovery. The optional checks attach temporary UDF and FAT32 images (`--disk-image`), request Microsoft ISO links and headers (`--live`), and verify real package downloads for both architectures (`--live-packages`). They never format a physical drive or execute the downloaded apps. Verifying Windows Setup and the local Group Policy store requires a Windows installation.

```sh
Scripts/check.sh
Scripts/check.sh --disk-image --live --live-packages
```

The [Windows Setup workflow](.github/workflows/windows-setup.yml) passes a simulated USB from the macOS checks to a disposable Windows runner. It tests the desktop copy with Windows PowerShell and checks whether a computer policy refresh restores the driver exclusion after removing the live value. A full Windows 11 installation is still a separate test.

To package the Release build with Python 3 and dmgbuild, run these commands from the repository root. The default build uses ad hoc signing.

```sh
python3 -m venv .build/packaging
.build/packaging/bin/python -m pip install dmgbuild==2.0.0
swift Scripts/DMGBackground.swift
mkdir -p .build/distribution
.build/packaging/bin/dmgbuild -s Scripts/dmg.json WinBoot .build/distribution/WinBoot.dmg
(cd .build/distribution && shasum -a 256 WinBoot.dmg > WinBoot.dmg.sha256)
```

</details>

<details>
<summary>Preview and publish the website</summary>

Open [Docs/index.html](Docs/index.html) in a browser to preview the site locally. The HTML, styles, scripts and screenshots are self-contained.

For the first deployment, select **GitHub Actions** under **Settings → Pages → Build and deployment → Source**. The [Publish WinBoot website workflow](.github/workflows/pages.yml) publishes `Docs/` when changes to that folder or the workflow reach `main`. You can also run it manually from **Actions**.

The download buttons follow the latest GitHub release. Keep the asset names `WinBoot.dmg` and `WinBoot.dmg.sha256` when publishing a new version.

</details>

<details>
<summary>Credits and bundled software</summary>

WinBoot includes the standalone [wimlib 1.14.5](https://wimlib.net/downloads/wimlib-1.14.5.tar.gz) command-line tool by Eric Biggers and contributors under [GPLv3 or later](Vendor/GPLv3.txt). The repository and app resources include its [source archive](Vendor/wimlib-1.14.5.tar.gz), [license notice](Vendor/wimlib-license.txt) and [build script](Scripts/build-wimlib.sh). The build checks the archive against a SHA-256 digest from [Homebrew](https://formulae.brew.sh/api/formula/wimlib.json).

[Icon artwork and prompt](WinBoot/Resources/Artwork.md) · [Icon Composer project](WinBoot/Resources/AppIcon.icon)

WinBoot is an independent project. Windows installation images come from Microsoft or the user.

</details>
