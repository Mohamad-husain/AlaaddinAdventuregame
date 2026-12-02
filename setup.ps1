[CmdletBinding()]
param(
    [string]$ProjectDirectory = '',
    [string]$GodotExecutable = ''
)

$ErrorActionPreference = 'Stop'
$RequiredGodotVersion = '4.7.2'
$NobodyWhoVersion = '13.0.0'
$NobodyWhoTag = "nobodywho-godot-v$NobodyWhoVersion"
$NobodyWhoReleaseApi = "https://api.github.com/repos/nobodywho-ooo/nobodywho/releases/tags/$NobodyWhoTag"
$ModelFileName = 'qwen2.5-1.5b-instruct-q4_k_m.gguf'
$ModelUrl = 'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/a615a81362316d7b9f5a7a9c4313adfdf9b54588/qwen2.5-1.5b-instruct-q4_k_m.gguf'
$ModelSha256 = '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e'
$ModelSizeBytes = 1117320736L

function Find-ProjectRoot {
    if ($ProjectDirectory) {
        $candidate = (Resolve-Path -LiteralPath $ProjectDirectory).Path
        if (Test-Path -LiteralPath (Join-Path $candidate 'project.godot') -PathType Leaf) { return $candidate }
        throw "The specified directory does not contain project.godot: $candidate"
    }

    $directory = $PSScriptRoot
    while ($directory) {
        if (Test-Path -LiteralPath (Join-Path $directory 'project.godot') -PathType Leaf) { return $directory }
        $parent = Split-Path -Parent $directory
        if (-not $parent -or $parent -eq $directory) { break }
        $directory = $parent
    }
    throw 'Could not find project.godot above setup.ps1. Run the script from the project or pass -ProjectDirectory.'
}

function Get-HostTarget {
    $runtime = [System.Runtime.InteropServices.RuntimeInformation]
    $architecture = $runtime::OSArchitecture.ToString()
    if ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Windows)) { $operatingSystem = 'Windows' }
    elseif ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Linux)) { $operatingSystem = 'Linux' }
    elseif ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::OSX)) { $operatingSystem = 'macOS' }
    else { throw 'Unsupported operating system. NobodyWho v13.0.0 is configured here for Windows, Linux, and macOS desktop.' }

    $libraryName = switch ("$operatingSystem/$architecture") {
        'Windows/X64' { 'libnobodywho-godot-x86_64-pc-windows-msvc-release.dll'; break }
        'Linux/X64' { 'libnobodywho-godot-x86_64-unknown-linux-gnu-release.so'; break }
        'Linux/Arm64' { 'libnobodywho-godot-aarch64-unknown-linux-gnu-release.so'; break }
        'macOS/X64' { 'libnobodywho-godot-x86_64-apple-darwin-release.dylib'; break }
        'macOS/Arm64' { 'libnobodywho-godot-aarch64-apple-darwin-release.dylib'; break }
        default { throw "No NobodyWho v$NobodyWhoVersion desktop library is configured for $operatingSystem/$architecture." }
    }
    [pscustomobject]@{ OperatingSystem = $operatingSystem; Architecture = $architecture; Library = $libraryName }
}

function Resolve-GodotExecutable {
    if ($GodotExecutable) {
        if (Test-Path -LiteralPath $GodotExecutable -PathType Leaf) { return (Resolve-Path -LiteralPath $GodotExecutable).Path }
        $command = Get-Command $GodotExecutable -ErrorAction SilentlyContinue
        if ($command) { return $command.Source }
        throw "Godot executable not found: $GodotExecutable"
    }

    foreach ($name in @('godot', 'godot4', 'Godot_v4.7.2-stable_win64.exe', 'Godot_v4.7.2-stable_win64_console.exe')) {
        $command = Get-Command $name -ErrorAction SilentlyContinue
        if ($command) { return $command.Source }
    }
    throw "Godot $RequiredGodotVersion Standard was not found on PATH. Install the official Godot $RequiredGodotVersion Standard edition, then rerun setup. You may pass -GodotExecutable <path>."
}

function Test-GodotVersion {
    $exe = Resolve-GodotExecutable
    if ([IO.Path]::GetFileName($exe) -match '(?i)mono') { throw 'This project requires Godot Standard, not the .NET/Mono edition.' }
    $versionText = (& $exe --version 2>&1 | Out-String).Trim()
    $godotExitCode = if ($null -eq $LASTEXITCODE) { 0 } else { $LASTEXITCODE }
    if ($godotExitCode -ne 0 -or $versionText -notmatch "^$([regex]::Escape($RequiredGodotVersion))(\.|$)") {
        throw "Godot version mismatch. Required $RequiredGodotVersion Standard; found '$versionText' at '$exe'."
    }
    Write-Host "Godot $RequiredGodotVersion Standard verified: $exe" -ForegroundColor Green
}

function Invoke-DownloadWithProgress([string]$Uri, [string]$Destination, [string]$Label) {
    $parent = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $client = [System.Net.Http.HttpClient]::new()
    $client.Timeout = [TimeSpan]::FromHours(4)
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('AlaaddinAdventure-Setup/1.0')
    $partial = "$Destination.partial"
    try {
        Write-Host "Downloading $Label..."
        $response = $client.GetAsync($Uri, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        [void]$response.EnsureSuccessStatusCode()
        $total = $response.Content.Headers.ContentLength
        $inputStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $outputStream = [IO.File]::Open($partial, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $buffer = New-Object byte[] (1MB)
            [long]$received = 0
            while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $outputStream.Write($buffer, 0, $read)
                $received += $read
                if ($total -and $total -gt 0) {
                    $percent = [math]::Min(100, [int](100 * $received / $total))
                    Write-Progress -Activity $Label -Status ("{0:N1} / {1:N1} MiB" -f ($received / 1MB), ($total / 1MB)) -PercentComplete $percent
                } else {
                    Write-Progress -Activity $Label -Status ("{0:N1} MiB received" -f ($received / 1MB))
                }
            }
        } finally {
            $outputStream.Dispose()
            $inputStream.Dispose()
            $response.Dispose()
        }
        Write-Progress -Activity $Label -Completed
        Move-Item -LiteralPath $partial -Destination $Destination -Force
    } catch {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        throw "Download failed for $Label ($Uri): $($_.Exception.Message)"
    } finally {
        $client.Dispose()
    }
}

function Get-ReleaseAsset([object]$Release) {
    $zipAssets = @($Release.assets | Where-Object { $_.name -match '(?i)\.zip$' })
    if ($zipAssets.Count -ne 1) {
        throw "Expected one ZIP asset in the official $NobodyWhoTag release; found $($zipAssets.Count). Review the official release before changing the installer."
    }
    return $zipAssets[0]
}

function Verify-AssetDigest([string]$FilePath, [object]$Asset, [object]$Release) {
    $expected = ''
    if ([string]$Asset.digest -match '^sha256:([0-9a-fA-F]{64})$') { $expected = $Matches[1] }
    if (-not $expected) {
        $checksumAsset = @($Release.assets | Where-Object { $_.name -match '(?i)(sha256|checksums?)' } | Select-Object -First 1)
        if ($checksumAsset.Count -gt 0) {
            $checksumPath = Join-Path ([IO.Path]::GetDirectoryName($FilePath)) $checksumAsset[0].name
            Invoke-DownloadWithProgress $checksumAsset[0].browser_download_url $checksumPath 'official NobodyWho checksum file'
            $checksumContent = Get-Content -Raw -LiteralPath $checksumPath
            $checksumMatch = [regex]::Match($checksumContent, '(?im)^\s*([0-9a-f]{64})\s+\*?' + [regex]::Escape($Asset.name) + '\s*$')
            if (-not $checksumMatch.Success) { throw 'Official NobodyWho checksum file does not contain the downloaded release ZIP checksum.' }
            $expected = $checksumMatch.Groups[1].Value
        }
    }
    if ($expected) {
        $actual = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash
        if ($actual -ne $expected) { throw 'NobodyWho release ZIP SHA-256 does not match the official release digest.' }
        Write-Host 'NobodyWho official SHA-256 verified.' -ForegroundColor Green
    } else {
        Write-Warning 'The official release publishes no checksum for its ZIP asset; downloaded over HTTPS from the pinned official release.'
    }
}

function Install-NobodyWho([string]$Root, [object]$Target) {
    $pluginDirectory = Join-Path $Root 'addons/nobodywho'
    $libraryPath = Join-Path $pluginDirectory $Target.Library
    $markerPath = Join-Path $Root '.godot/setup/nobodywho-version.txt'
    $markerMatches = (Test-Path -LiteralPath $markerPath) -and ((Get-Content -Raw -LiteralPath $markerPath).Trim() -eq "$NobodyWhoVersion|$($Target.Library)")
    if ($markerMatches -and (Test-Path -LiteralPath $libraryPath -PathType Leaf) -and (Get-Item -LiteralPath $libraryPath).Length -gt 0) {
        Write-Host "NobodyWho $NobodyWhoVersion native library already installed and valid for $($Target.OperatingSystem)/$($Target.Architecture); skipping." -ForegroundColor Green
        return
    }

    if (-not (Test-Path -LiteralPath (Join-Path $pluginDirectory 'nobodywho.gdextension') -PathType Leaf)) {
        throw "The tracked NobodyWho descriptor is missing: $pluginDirectory. Clone the complete project before setup."
    }
    $work = Join-Path ([IO.Path]::GetTempPath()) ("alaaddin-nobodywho-$([guid]::NewGuid().ToString('N'))")
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        Write-Host "Fetching official NobodyWho Godot $NobodyWhoVersion release metadata..."
        $release = Invoke-RestMethod -Uri $NobodyWhoReleaseApi -Headers @{ 'User-Agent' = 'AlaaddinAdventure-Setup/1.0' }
        if ($release.tag_name -ne $NobodyWhoTag) { throw "Release tag mismatch: expected $NobodyWhoTag, got '$($release.tag_name)'." }
        $asset = Get-ReleaseAsset $release
        $archivePath = Join-Path $work $asset.name
        Invoke-DownloadWithProgress $asset.browser_download_url $archivePath "NobodyWho $NobodyWhoVersion release ZIP"
        Verify-AssetDigest $archivePath $asset $release

        $extractPath = Join-Path $work 'extracted'
        Expand-Archive -LiteralPath $archivePath -DestinationPath $extractPath
        $sourceDescriptor = Get-ChildItem -LiteralPath $extractPath -Filter 'nobodywho.gdextension' -File -Recurse | Select-Object -First 1
        if (-not $sourceDescriptor) { throw 'Official release ZIP does not contain the NobodyWho GDExtension descriptor.' }
        $sourceLibrary = Join-Path $sourceDescriptor.Directory.FullName $Target.Library
        if (-not (Test-Path -LiteralPath $sourceLibrary -PathType Leaf) -or (Get-Item -LiteralPath $sourceLibrary).Length -le 0) {
            throw "Official release ZIP is missing the required $($Target.Library) for $($Target.OperatingSystem)/$($Target.Architecture)."
        }

        New-Item -ItemType Directory -Path $pluginDirectory -Force | Out-Null
        New-Item -ItemType Directory -Path (Split-Path -Parent $markerPath) -Force | Out-Null
        $stagedLibrary = Join-Path $pluginDirectory ($Target.Library + '.setup-new.dll')
        Copy-Item -LiteralPath $sourceLibrary -Destination $stagedLibrary -Force
        if ((Get-Item -LiteralPath $stagedLibrary).Length -ne (Get-Item -LiteralPath $sourceLibrary).Length) { throw 'Staged NobodyWho library size verification failed.' }
        Move-Item -LiteralPath $stagedLibrary -Destination $libraryPath -Force
        Set-Content -LiteralPath $markerPath -Value "$NobodyWhoVersion|$($Target.Library)" -NoNewline
        Write-Host "NobodyWho $NobodyWhoVersion installed: $libraryPath" -ForegroundColor Green
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-Model([string]$Root) {
    $modelsDirectory = Join-Path $Root 'models'
    $modelPath = Join-Path $modelsDirectory $ModelFileName
    New-Item -ItemType Directory -Path $modelsDirectory -Force | Out-Null
    if (Test-Path -LiteralPath $modelPath -PathType Leaf) {
        $current = Get-Item -LiteralPath $modelPath
        if ($current.Length -eq $ModelSizeBytes -and (Get-FileHash -LiteralPath $modelPath -Algorithm SHA256).Hash -eq $ModelSha256) {
            Write-Host "GGUF model already installed and SHA-256 verified; skipping: $modelPath" -ForegroundColor Green
            return
        }
        Write-Warning 'An existing model file is incomplete or does not match the pinned official model. It will be preserved as a timestamped backup after the verified download completes.'
    }

    $partialPath = "$modelPath.download"
    Invoke-DownloadWithProgress $ModelUrl $partialPath 'Qwen2.5-1.5B-Instruct Q4_K_M model (about 1.04 GiB)'
    $downloaded = Get-Item -LiteralPath $partialPath
    if ($downloaded.Length -ne $ModelSizeBytes) {
        Remove-Item -LiteralPath $partialPath -Force
        throw "Model size verification failed: expected $ModelSizeBytes bytes, received $($downloaded.Length)."
    }
    $modelHash = (Get-FileHash -LiteralPath $partialPath -Algorithm SHA256).Hash
    if ($modelHash -ne $ModelSha256) {
        Remove-Item -LiteralPath $partialPath -Force
        throw 'Model SHA-256 verification failed against the official Hugging Face file metadata.'
    }

    if (Test-Path -LiteralPath $modelPath -PathType Leaf) {
        $backupPath = "$modelsDirectory/$([IO.Path]::GetFileNameWithoutExtension($ModelFileName)).backup-$(Get-Date -Format 'yyyyMMdd-HHmmss').gguf"
        Move-Item -LiteralPath $modelPath -Destination $backupPath
        Write-Warning "Preserved the previous model as $backupPath"
    }
    Move-Item -LiteralPath $partialPath -Destination $modelPath
    Write-Host "GGUF model installed and verified: $modelPath" -ForegroundColor Green
}

try {
    $root = Find-ProjectRoot
    Write-Host "Alaaddin Adventure setup: $root" -ForegroundColor Cyan
    Test-GodotVersion
    $target = Get-HostTarget
    Write-Host "Detected platform: $($target.OperatingSystem) / $($target.Architecture)"
    Install-NobodyWho $root $target
    Install-Model $root

    $requiredLibrary = Join-Path $root "addons/nobodywho/$($target.Library)"
    $requiredModel = Join-Path $root "models/$ModelFileName"
    if (-not (Test-Path -LiteralPath $requiredLibrary -PathType Leaf) -or (Get-Item -LiteralPath $requiredLibrary).Length -le 0) { throw "Required native library is missing: $requiredLibrary" }
    if (-not (Test-Path -LiteralPath $requiredModel -PathType Leaf) -or (Get-Item -LiteralPath $requiredModel).Length -ne $ModelSizeBytes) { throw "Required model is missing or invalid: $requiredModel" }
    if (-not (Test-Path -LiteralPath (Join-Path $root 'addons/nobodywho/nobodywho.gdextension') -PathType Leaf)) { throw 'NobodyWho descriptor verification failed.' }
    Write-Host ''
    Write-Host 'Setup completed successfully. Open project.godot in Godot 4.7.2 Standard and press F5.' -ForegroundColor Green
} catch {
    Write-Host "`nSETUP FAILED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
