<p align="center">
  <img src="WinBoot/Resources/AppIcon.icon/Assets/Drive.png" width="116" height="116" alt="Blue WinBoot USB drive">
</p>

<h1 align="center">WinBoot for Mac</h1>

<p align="center"><strong>Create a bootable Windows 11 USB drive on your Mac.</strong></p>
<p align="center">macOS 26+ · Apple silicon and Intel · SwiftUI and Liquid Glass</p>

WinBoot downloads the latest Windows 11 ISO from Microsoft or uses an ISO you already have. Its three-step wizard prepares the installer, lets you review the destination, and verifies the files after copying them to the USB drive.

- Choose the language and processor of the target PC, either x64 or Arm64.
- Verify Microsoft downloads against their published SHA-256 checksums.
- Split large Windows images automatically for FAT32.
- Optionally ask Windows Setup to offer a local account during a clean install.

## Build WinBoot

You need a Mac running macOS 26 or later and Xcode 26 or newer. The project includes the source for the Windows image tool. You can build it without Homebrew or a paid developer account.

Clone the repository, open [WinBoot.xcodeproj](WinBoot.xcodeproj), select the **WinBoot** scheme and press **⌘R**. You can also build and open the universal app from Terminal.

```sh
git clone https://github.com/salvinoto/winboot-macos.git
cd winboot-macos
xcodebuild -project WinBoot.xcodeproj -scheme WinBoot -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build/Xcode build
open .build/Xcode/Build/Products/Release/WinBoot.app
```

The build uses local ad hoc signing. This repository provides source code and build instructions.

## Make an installer

> [!WARNING]
> **WinBoot erases every partition on the selected USB drive.** Back up the drive first. Check the model, capacity and volume names before confirming.

Have a removable USB flash drive of 16 GB or more and about 20 GB of temporary space on the Mac. The destination PC must support UEFI and meet the [Windows 11 requirements](https://www.microsoft.com/en-us/windows/windows-11-specifications).

1. **Choose Windows.** Keep **Latest from Microsoft** or select **Source → Choose ISO File**. Pick the processor of the PC that will run Windows. Choose x64 for an Intel or AMD PC, even when using an Apple silicon Mac.
2. **Select the USB drive.** Click **Download** for a Microsoft image or **Continue** for a local ISO. WinBoot prepares the files before asking to erase the drive.
3. **Review and create.** Check the installer, USB drive and account setup. Click **Erase and Create** and confirm. Leave the drive connected until verification finishes.

Start the PC from the USB entry in its UEFI boot menu. You’ll need a Windows license for activation. Some Arm PCs need [additional drivers from the manufacturer](https://www.microsoft.com/en-us/software-download/windows11arm64).

## Prefer a local account

Enable **Prefer a local account** on the first screen for a fresh installation. Keep the PC disconnected from Ethernet and Wi-Fi until you create your username and password in Windows Setup. You can reconnect afterward.

With this option enabled, WinBoot adds [Autounattend.xml to the root of the USB drive](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-setup-automation-overview?view=windows-11). It asks Windows to hide the [online account](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hideonlineaccountscreens) and [network setup](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-shell-setup-oobe-hidewirelesssetupinoobe) screens. The file contains no credentials, keys or installation commands. WinBoot stops before formatting if it detects conflicting setup files in a custom ISO.

This option is off by default. Behavior varies by edition and build. [Microsoft lists internet access and a Microsoft account](https://www.microsoft.com/en-us/windows/windows-11-specifications) as requirements for standard personal setup of Windows 11 Home and Pro.

## How it works

- **Download.** WebKit requests a temporary ISO link from Microsoft’s [x64](https://www.microsoft.com/en-us/software-download/windows11) or [Arm64](https://www.microsoft.com/en-us/software-download/windows11arm64) download page. The transfer uses HTTPS and Microsoft domains. If the form changes or Microsoft declines a request, download the ISO directly and select it locally. WinBoot checks local files for installer structure only, so use a trusted ISO.
- **Prepare.** WinBoot mounts the ISO read-only, checks the UEFI boot loader and Windows Setup files, then stages [split images for FAT32](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/install-windows-from-a-usb-flash-drive?view=windows-11). Large ESD files require extra temporary space for conversion to WIM.
- **Write and verify.** Only writable, removable physical USB drives appear. WinBoot rechecks the device identity immediately before formatting. It creates a single MBR/FAT32 volume named WIN11, copies the files, compares their SHA-256 digests and requests ejection. macOS may ask for removable-volume access.

## Run checks

```sh
Scripts/check.sh
Scripts/check.sh --disk-image --live
```

The default checks simulate downloads, inspect disk selection rules, validate local account settings and split a small real WIM. The optional disk-image tests attach disposable UDF and MBR/FAT32 images. The live checks request fresh Microsoft links and read only the HTTP headers of each ISO.

The checks never format a physical drive. A complete installation on a physical PC remains unverified.

## Included resources

[Icon artwork and prompt](WinBoot/Resources/Artwork.md) · [Icon Composer project](WinBoot/Resources/AppIcon.icon)

WinBoot bundles the standalone [wimlib 1.14.5](https://wimlib.net/downloads/wimlib-1.14.5.tar.gz) command-line tool by Eric Biggers and contributors under [GPLv3 or later](Vendor/GPLv3.txt). The project and the built app’s Resources folder include the original source archive, [license notice](Vendor/wimlib-license.txt) and [build script](Scripts/build-wimlib.sh). The build verifies the archive against a SHA-256 digest from [Homebrew’s formula metadata](https://formulae.brew.sh/api/formula/wimlib.json).

WinBoot is an independent project. Windows installation images are downloaded directly from Microsoft or supplied by the user.
