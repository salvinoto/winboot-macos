param(
    [string]$ManifestHash,
    [string]$Desktop = [Environment]::GetFolderPath('DesktopDirectory', 'Create'),
    [string]$SystemDrive = $env:SystemDrive,
    $Drives = [IO.DriveInfo]::GetDrives()
)
$ErrorActionPreference = 'Stop'

# Publish only a complete, verified folder. Don't run anything, merge into
# an existing desktop folder, or copy files added to the USB after creation.
function Copy-WinBootPackages([string]$Source, [string]$Destination) {
    $manifest = Join-Path $Source 'WinBoot.json'
    if (![IO.File]::Exists($manifest)) { return $false }
    $bytes = [IO.File]::ReadAllBytes($manifest)
    $stream = [IO.MemoryStream]::new($bytes)
    try {
        if ((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ne $ManifestHash) {
            throw 'The package manifest does not match this installer.'
        }
    } finally { $stream.Dispose() }
    $files = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    $temp = $Destination + '-' + [guid]::NewGuid()
    [void][IO.Directory]::CreateDirectory($temp)
    try {
        foreach ($file in $files.PSObject.Properties) {
            $target = Join-Path $temp $file.Name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            [IO.File]::Copy((Join-Path $Source $file.Name), $target)
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $file.Value) {
                throw "Checksum mismatch for $($file.Name)."
            }
        }
        [IO.Directory]::Move($temp, $Destination)
        return $true
    } finally {
        if ([IO.Directory]::Exists($temp)) { [IO.Directory]::Delete($temp, $true) }
    }
}

if (!$Desktop) { throw 'Windows could not locate the desktop.' }
$destination = Join-Path $Desktop 'WinBoot Packages'
if (Test-Path -LiteralPath $destination) { throw "Keeping existing $destination." }

# Prefer the offline configuration set. If Setup skipped it or copied only
# part of it, try the matching installer regardless of its drive letter.
$sources = @(Join-Path ($SystemDrive + '/') 'WinBoot Packages')
foreach ($drive in $Drives) {
    if ($drive.DriveType -in 'Removable', 'Fixed' -and $drive.IsReady -and $drive.VolumeLabel -eq 'WIN11') {
        $sources += Join-Path $drive.Name '$OEM$/$1/WinBoot Packages'
    }
}
foreach ($source in $sources) {
    try {
        if (Copy-WinBootPackages $source $destination) {
            "$(Get-Date -Format s) Verified and copied $source to $destination."
            return
        }
    } catch { "Could not copy from $source. $_" }
}
throw 'No complete WinBoot package set found. Check the installer USB.'
