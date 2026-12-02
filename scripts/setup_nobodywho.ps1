[CmdletBinding()]
param(
    [string]$ProjectDirectory = ""
)

$ErrorActionPreference = 'Stop'
$Version = '13.0.0'
$Tag = "nobodywho-godot-v$Version"
$ReleaseApi = "https://api.github.com/repos/nobodywho-ooo/nobodywho/releases/tags/$Tag"

function Find-ProjectRoot([string]$StartPath) {
    if ($StartPath) {
        $candidate = (Resolve-Path -LiteralPath $StartPath).Path
        if (Test-Path -LiteralPath (Join-Path $candidate 'project.godot')) { return $candidate }
        throw "No project.godot found in -ProjectDirectory '$candidate'."
    }

    $dir = $PSScriptRoot
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir 'project.godot')) { return $dir }
        $parent = Split-Path -Parent $dir
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    throw 'Could not find project.godot above the scripts directory. Pass -ProjectDirectory.'
}

function Get-PlatformInfo {
    $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    $os = if ($IsWindows -or $env:OS -eq 'Windows_NT') { 'Windows' }
          elseif ($IsMacOS) { 'macOS' }
          elseif ($IsLinux) { 'Linux' }
          else { 'Unknown' }
    [pscustomobject]@{ OS = $os; Architecture = $arch }
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("nobodywho-$Tag-" + [guid]::NewGuid().ToString('N'))

try {
    $projectRoot = Find-ProjectRoot $ProjectDirectory
    $platform = Get-PlatformInfo
    Write-Host "Project: $projectRoot"
    Write-Host "Platform: $($platform.OS) / $($platform.Architecture)"
    Write-Host "Installing official NobodyWho Godot $Version release..."

    New-Item -ItemType Directory -Path $tempRoot | Out-Null
    $release = Invoke-RestMethod -Uri $ReleaseApi -Headers @{ 'User-Agent' = 'AlaaddinAdventure-NobodyWho-Setup' }
    if ($release.tag_name -ne $Tag) { throw "Official release tag mismatch: expected $Tag, received $($release.tag_name)." }

    $zipAssets = @($release.assets | Where-Object { $_.name -match '\.zip$' })
    if ($zipAssets.Count -ne 1) {
        throw "Expected one ZIP asset for $Tag, found $($zipAssets.Count). Check the official release page and update the installer deliberately."
    }
    $asset = $zipAssets[0]
    $archive = Join-Path $tempRoot $asset.name
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive -Headers @{ 'User-Agent' = 'AlaaddinAdventure-NobodyWho-Setup' }

    $digest = [string]$asset.digest
    if ($digest -match '^sha256:([0-9a-fA-F]{64})$') {
        $actualDigest = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
        if ($actualDigest -ne $Matches[1]) { throw 'NobodyWho release ZIP failed its official SHA-256 digest check.' }
        Write-Host 'Official SHA-256 digest verified.'
    } else {
        $checksumAsset = @($release.assets | Where-Object { $_.name -match '(sha256|checksums?)' }) | Select-Object -First 1
        if ($checksumAsset) {
            $checksumFile = Join-Path $tempRoot $checksumAsset.name
            Invoke-WebRequest -Uri $checksumAsset.browser_download_url -OutFile $checksumFile -Headers @{ 'User-Agent' = 'AlaaddinAdventure-NobodyWho-Setup' }
            $checksumText = Get-Content -Raw -LiteralPath $checksumFile
            $expected = [regex]::Match($checksumText, '(?i)\b([0-9a-f]{64})\b(?=[^\r\n]*' + [regex]::Escape($asset.name) + ')')
            if (-not $expected.Success) { throw 'Could not find the release ZIP checksum in the official checksum asset.' }
            if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $expected.Groups[1].Value) { throw 'NobodyWho release ZIP failed its official SHA-256 checksum check.' }
            Write-Host 'Official SHA-256 checksum verified.'
        } else {
            Write-Warning 'This official release provides no detectable SHA-256 checksum; transport uses HTTPS and the pinned official release asset.'
        }
    }

    $extractRoot = Join-Path $tempRoot 'extracted'
    Expand-Archive -LiteralPath $archive -DestinationPath $extractRoot
    $descriptor = Get-ChildItem -LiteralPath $extractRoot -Filter 'nobodywho.gdextension' -File -Recurse | Select-Object -First 1
    if (-not $descriptor) { throw 'The official release archive did not contain nobodywho.gdextension.' }
    $sourcePlugin = $descriptor.Directory.FullName
    $targetPlugin = Join-Path $projectRoot 'addons/nobodywho'
    New-Item -ItemType Directory -Path $targetPlugin -Force | Out-Null

    # Copy only native runtime files; preserve project-specific descriptor, UID, scripts, and assets.
    $nativeFiles = @(Get-ChildItem -LiteralPath $sourcePlugin -File | Where-Object { $_.Extension -in '.dll', '.so', '.dylib', '.pdb' })
    if (-not ($nativeFiles | Where-Object { $_.Extension -in '.dll', '.so', '.dylib' })) {
        throw 'The official release archive contains no native libraries.'
    }
    foreach ($file in $nativeFiles) {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $targetPlugin $file.Name) -Force
    }

    $windowsLibrary = Join-Path $targetPlugin 'libnobodywho-godot-x86_64-pc-windows-msvc-release.dll'
    if (-not (Test-Path -LiteralPath $windowsLibrary -PathType Leaf)) {
        throw "Installation did not provide required Windows library: $windowsLibrary"
    }
    if ((Get-Item -LiteralPath $windowsLibrary).Length -eq 0) { throw 'Required Windows library is empty.' }

    Write-Host "NobodyWho $Version installed successfully to $targetPlugin" -ForegroundColor Green
    Write-Host 'Restart Godot after installation so the GDExtension loads.'
} catch {
    Write-Error "NobodyWho installation failed: $($_.Exception.Message)"
    exit 1
} finally {
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
