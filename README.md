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

**New in WinBoot 1.3** · Choose [optional driver tools](#optional-driver-tools) to have them ready on the Windows desktop after setup.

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

WinBoot downloads the selected releases to your Mac during preparation, even with a local ISO. It checks the download sizes and SHA-256 hashes before asking to erase the USB. After a clean Windows installation, open **WinBoot Packages** on the Windows desktop. The folder includes the portable apps and a **Read me.txt** with instructions. You decide when to run a tool and which drivers to install.

| Tool | PC processor | What to know |
|---|---|---|
| [DYDUŚ 0.6.1](https://github.com/xNexon501/dydus/releases/tag/v0.6.1) | x64 | Unsigned. Checks Microsoft and hardware vendors. Requires administrator privileges. On some AMD systems, [scanning can run an unpacker as SYSTEM](https://github.com/xNexon501/dydus/blob/v0.6.1/src/Dydus.Engine/AmdChipset.cs#L271-L299). |
| [UniGetUI 2027.1.0](https://github.com/Devolutions/UniGetUI/releases/tag/v2027.1.0) | x64, Arm64 | Open `UniGetUI\UniGetUI.exe` and enable **Settings → Extensions → Drivers**. Review preselected [Windows Update drivers](https://devolutions.net/unigetui/release-notes/) individually. |
| [Driver Buddy 1.2.0](https://github.com/Appixo/driver-buddy/releases/tag/v1.2.0) | x64 | Unsigned. Checks Microsoft and NVIDIA. Requires a restore point to install drivers. |
| [TinyNvidiaUpdateChecker 1.30.0](https://github.com/HawaiiBeach/TinyNvidiaUpdateChecker/releases/tag/v1.30.0) | x64 | Unsigned. NVIDIA graphics only. Requires [.NET Desktop Runtime 10 x64](https://github.com/HawaiiBeach/TinyNvidiaUpdateChecker/blob/v1.30.0/README.md#dependencies). Check the NVIDIA driver’s signature before installing. |

Only run tools you trust. A matching hash confirms the file matches the pinned release. It cannot guarantee the program or any drivers it downloads are safe. These tools run in Windows after setup and need internet access to find updates. They won’t supply missing network or storage drivers during Setup.

If the desktop folder is missing, copy the entire `sources\$OEM$\$1\Users\Default\Desktop\WinBoot Packages` folder from the USB to your Windows desktop. WinBoot uses the [Windows Setup $OEM$ folder layout](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/wsim/distribution-shares-and-configuration-sets-overview) to include these files in the default profile. New accounts can inherit a copy. Selecting packages alone adds no answer file, startup commands or driver policy.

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
- If you enable either setup option, WinBoot adds one [Autounattend.xml](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview?view=windows-11) to the USB root. If the ISO already has conflicting setup instructions, WinBoot stops before erasing the drive. Leave both switches off to keep the ISO’s own instructions.
- **Prefer a local account** asks Windows Setup to hide the [online account](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hideonlineaccountscreens) and [network](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hidewirelesssetupinoobe) screens during a clean installation.
- **Do not include drivers with Windows Updates** sets the machine-wide policy during the [specialize pass](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-deployment-runsynchronous), before first sign-in. To check the value after installing Windows, run the following command in Windows Terminal. Look for `REG_DWORD` and `0x1`.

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

The default checks simulate downloads, test package validation and drive selection, verify all combinations of the account and driver options on x64 and Arm64, and split a small WIM. The optional checks attach temporary UDF and FAT32 images (`--disk-image`), request Microsoft ISO links and headers (`--live`), and verify real package downloads for both architectures (`--live-packages`). They never format a physical drive or execute the downloaded apps. Booting a physical PC remains unverified.

```sh
Scripts/check.sh
Scripts/check.sh --disk-image --live --live-packages
```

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
