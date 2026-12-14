# Run against only the disposable installer and working folder from Checks.swift.
# No registry calls, real desktops, attached drives or package executables.
param([string]$Media, [string]$Scratch)
$ErrorActionPreference = 'Stop'
$answer = [xml]::new()
$answer.Load((Join-Path $Media 'Autounattend.xml'))
$extensions = $answer.unattend.Extensions
$tokens = $errors = $null
[void][Management.Automation.Language.Parser]::ParseInput($extensions.DriverPolicy, [ref]$tokens, [ref]$errors)
if ($errors) { throw $errors[0] }
$csharp = $tokens | Where-Object Kind -eq HereStringLiteral
Add-Type -TypeDefinition $csharp.Value
$copy = [scriptblock]::Create($extensions.CopyPackages)

$source = Join-Path $Media '$OEM$/$1/WinBoot Packages'
$manifest = Join-Path $source 'WinBoot.json'
$hash = (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
$files = [IO.File]::ReadAllText($manifest) | ConvertFrom-Json
$system = Join-Path $Scratch 'Windows drive'
$desktop = Join-Path $Scratch 'Redirected desktop'
$usb = [pscustomobject]@{ Name = $Media; IsReady = $true; DriveType = 'Removable'; VolumeLabel = 'WIN11' }
$staged = Join-Path $system 'WinBoot Packages'
[void][IO.Directory]::CreateDirectory($system)
Copy-Item -LiteralPath $source -Destination $staged -Recurse
Set-Content -LiteralPath (Join-Path $staged 'Extra.exe') -Value 'Unexpected file'

function Check-Desktop([string]$Folder) {
    $packages = Join-Path $Folder 'WinBoot Packages'
    foreach ($file in $files.PSObject.Properties) {
        $path = Join-Path $packages $file.Name
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.Value) {
            throw "Desktop copy mismatch for $path"
        }
    }
    if (Test-Path -LiteralPath (Join-Path $packages 'Extra.exe')) { throw 'Unlisted file copied' }
}

# Offline staging, including a custom desktop and a file that isn't on the manifest.
& $copy $hash $desktop $system @()
Check-Desktop $desktop
try {
    & $copy $hash $desktop $system @()
    throw 'Overwrote the existing desktop folder'
} catch { if ($_ -notmatch 'Keeping existing') { throw } }

# A failed copy must leave no partial apps. A different manifest must be rejected.
$desktop = Join-Path $Scratch 'Second desktop'
Set-Content -LiteralPath (Join-Path $staged 'Read me.txt') -Value 'Damaged'
foreach ($expected in @($hash, ('0' * 64))) {
    try {
        & $copy $expected $desktop $system @()
        throw 'Accepted corrupted files'
    } catch { if ($_ -notmatch 'No complete WinBoot') { throw } }
    if ([IO.Directory]::Exists($desktop) -and [IO.Directory]::GetFileSystemEntries($desktop).Length) {
        throw 'Partial desktop folder left behind'
    }
}

# Exercise the generated command and its log against a simulated Panther cache.
# Substitute a failing policy and inject the temporary paths into the copy step.
$env:windir = $system
$panther = Join-Path $system 'Panther'
[void][IO.Directory]::CreateDirectory($panther)
$extensions.DriverPolicy = "throw 'Simulated GPO failure'"
$extensions.CopyPackages = 'param($digest) & $copy $digest $desktop $system @($usb)'
$answer.Save((Join-Path $panther 'unattend.xml'))
$line = $answer.SelectSingleNode("//*[local-name()='CommandLine']").InnerText
if ($line -notmatch '^powershell.exe -NoProfile -NonInteractive -Command "(.+); exit 0"$') {
    throw 'Unexpected first-logon command'
}
& ([scriptblock]::Create($Matches[1]))
Check-Desktop $desktop
$log = Get-Content -LiteralPath (Join-Path $panther 'WinBoot.log') -Raw
if ($log -notmatch 'Simulated GPO failure' -or $log -notmatch 'Verified and copied') {
    throw 'First-logon diagnostics missing'
}
