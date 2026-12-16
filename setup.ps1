<#
Aladdin: Battle of Agrabah - one-click launcher and setup (Windows PowerShell 5.1 and PowerShell 7).

  Run_Game.bat  ->  setup.ps1 -Mode Launch   find Godot, prepare the NobodyWho extension and the
                                             project import, start the game, prepare and start the
                                             local voice service while the game runs, stop that
                                             service when the game closes (only if this launcher
                                             started it).
  setup.bat     ->  setup.ps1 -Mode Setup    the same preparation without starting the game.
                    setup.ps1 -Mode Check    report what is installed; changes nothing.
                    setup.ps1 -Mode StopVoice  stop a voice service a launcher started.

The Genie's language model (~1.1 GB) is downloaded by the game itself on first launch, with a
progress card; -DownloadModel does it here instead (for preparing an offline copy).

Nothing is installed system-wide and nothing needs administrator rights. Downloads are limited
to public files from pinned official sources: Godot (automatically on Launch if not found), the
NobodyWho extension, Python packages for voice input, and the models. No API keys, accounts or
cloud AI services are used.
#>
[CmdletBinding()]
param(
    [ValidateSet('Launch', 'Setup', 'Check', 'StopVoice')]
    [string]$Mode = 'Setup',
    [string]$ProjectDirectory = '',
    [string]$GodotExecutable = '',
    [switch]$DownloadModel,
    [switch]$NoVoice,
    [switch]$NoGame,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
Add-Type -AssemblyName System.Net.Http

$RequiredGodotVersion = '4.7.2'
$GodotZipName = 'Godot_v4.7.2-stable_win64.exe.zip'
$GodotZipUrl = 'https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_win64.exe.zip'
$GodotZipSha512 = '83decd58fdf67b9d657958a1ae6bf1929c20785315a81effe245874cdc57acb709bf868e00778a96984338c1b29dafdb453c6847747694621c6ecf5da2259993'
$NobodyWhoVersion = '13.0.0'
$NobodyWhoTag = "nobodywho-godot-v$NobodyWhoVersion"
$NobodyWhoReleaseApi = "https://api.github.com/repos/nobodywho-ooo/nobodywho/releases/tags/$NobodyWhoTag"
$NobodyWhoWindowsDll = 'libnobodywho-godot-x86_64-pc-windows-msvc-release.dll'
$NobodyWhoWindowsDllSha256 = '19e569784651288ab2aeacde30d7b976aaedc612de00e1b32027180f1bf2ba6c'
$ModelFileName = 'qwen2.5-1.5b-instruct-q4_k_m.gguf'
$ModelUrl = 'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/a615a81362316d7b9f5a7a9c4313adfdf9b54588/qwen2.5-1.5b-instruct-q4_k_m.gguf'
$ModelSha256 = '6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e'
$ModelSizeBytes = 1117320736L
$VoiceModules = 'fastapi, uvicorn, pydantic, numpy, faster_whisper'
$UserAgent = 'AladdinBattleOfAgrabah-Setup/2.0'

function Write-Step([string]$Text) { Write-Host "-> $Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text) { Write-Host "   OK  $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "   $Text" -ForegroundColor Yellow }

function Find-ProjectRoot {
    if ($ProjectDirectory) {
        $candidate = (Resolve-Path -LiteralPath $ProjectDirectory).Path.TrimEnd('\')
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
    throw 'Could not find project.godot. Run the script from the project folder or pass -ProjectDirectory.'
}

function Get-StateDir([string]$Root) {
    $dir = Join-Path $Root '.godot\launcher'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return $dir
}

# ---------------------------------------------------------------------------
# Downloads (streamed to disk, verified, then moved into place)
# ---------------------------------------------------------------------------

function Invoke-Download([string]$Uri, [string]$Destination, [string]$Label) {
    New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force | Out-Null
    $partial = "$Destination.partial"
    # curl handles GitHub release redirects reliably on Windows, where HttpClient can
    # leave an empty partial file while waiting for the response body.
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        Write-Host "   Downloading $Label..."
        & $curl.Source -L --fail --retry 3 --connect-timeout 15 -o $partial $Uri
        if ($LASTEXITCODE -ne 0) { throw "Download failed for $Label (curl exit $LASTEXITCODE)." }
        Move-Item -LiteralPath $partial -Destination $Destination -Force
        return
    }
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromHours(4)
    $client.DefaultRequestHeaders.UserAgent.ParseAdd($UserAgent)
    try {
        Write-Host "   Downloading $Label..."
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
                    Write-Progress -Activity $Label -Status ('{0:N1} / {1:N1} MB' -f ($received / 1MB), ($total / 1MB)) -PercentComplete ([math]::Min(100, [int](100 * $received / $total)))
                }
            }
        } finally {
            $outputStream.Dispose(); $inputStream.Dispose(); $response.Dispose()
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

## Streams the file through .NET's hash (no cmdlet module needed, never loads it all in memory).
function Get-FileDigest([string]$Path, [string]$Algorithm) {
    $hasher = if ($Algorithm -eq 'SHA512') { [System.Security.Cryptography.SHA512]::Create() } else { [System.Security.Cryptography.SHA256]::Create() }
    $stream = [IO.File]::OpenRead($Path)
    try { return ([BitConverter]::ToString($hasher.ComputeHash($stream)) -replace '-', '') } finally { $stream.Dispose(); $hasher.Dispose() }
}

function Test-FileHash([string]$Path, [string]$Algorithm, [string]$Expected) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    return ((Get-FileDigest $Path $Algorithm) -eq $Expected.ToUpperInvariant())
}

# ---------------------------------------------------------------------------
# Godot
# ---------------------------------------------------------------------------

function Get-GodotVersion([string]$Exe) {
    # The GUI build prints nothing to a console; ask the console build next to it when present.
    $probe = $Exe
    $console = $Exe -replace '(?i)(_console)?\.exe$', '_console.exe'
    if (Test-Path -LiteralPath $console -PathType Leaf) { $probe = $console }
    try {
        $out = (& $probe --version 2>$null | Out-String).Trim()
        if ($out -match '^\d+\.\d+') { return $out }
    } catch { }
    $tmp = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process -FilePath $probe -ArgumentList '--version' -RedirectStandardOutput $tmp -WindowStyle Hidden -PassThru -Wait
        return (Get-Content -Raw -LiteralPath $tmp).Trim()
    } catch { return '' } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Test-GodotCandidate([string]$Exe) {
    if (-not $Exe -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return $false }
    if ([IO.Path]::GetFileName($Exe) -match '(?i)mono') { return $false }
    $v = Get-GodotVersion $Exe
    return ($v -match "^$([regex]::Escape($RequiredGodotVersion))(\.|$)")
}

function Get-GodotSearchPaths([string]$Root) {
    $list = New-Object System.Collections.Generic.List[string]
    $saved = Join-Path (Get-StateDir $Root) 'godot-path.txt'
    if ($env:ALADDIN_GODOT) { $list.Add($env:ALADDIN_GODOT) }
    if (Test-Path -LiteralPath $saved) { $list.Add((Get-Content -Raw -LiteralPath $saved).Trim()) }
    $list.Add((Join-Path $Root ".tools\godot\Godot_v$RequiredGodotVersion-stable_win64.exe"))
    foreach ($name in @("Godot_v$RequiredGodotVersion-stable_win64.exe", 'godot4', 'godot')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { $list.Add($cmd.Source) }
    }
    $folders = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'), (Join-Path $env:LOCALAPPDATA 'Godot'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'), (Join-Path $env:USERPROFILE 'Desktop'), (Join-Path $env:USERPROFILE 'Downloads'),
        (Join-Path $env:USERPROFILE 'scoop\apps\godot\current'), 'C:\Godot', 'D:\Godot') | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    foreach ($folder in $folders) {
        Get-ChildItem -LiteralPath $folder -Filter "Godot_v$RequiredGodotVersion-stable_win64.exe" -File -Recurse -Depth 3 -ErrorAction SilentlyContinue |
            ForEach-Object { $list.Add($_.FullName) }
    }
    $steam = Join-Path ${env:ProgramFiles(x86)} 'Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe'
    if (${env:ProgramFiles(x86)} -and (Test-Path -LiteralPath $steam)) { $list.Add($steam) }
    return $list
}

function Install-PortableGodot([string]$Root) {
    $target = Join-Path $Root '.tools\godot'
    Write-Note "Godot $RequiredGodotVersion was not found on this PC."
    if (-not $Yes -and $Mode -ne 'Launch') {
        $answer = Read-Host "   Download the official portable Godot $RequiredGodotVersion (about 70 MB) into this project's .tools folder? [Y/n]"
        if ($answer -and $answer -notmatch '^(y|yes)$') { return $null }
    }
    $zip = Join-Path $target $GodotZipName
    Invoke-Download $GodotZipUrl $zip "Godot $RequiredGodotVersion (official build)"
    if (-not (Test-FileHash $zip 'SHA512' $GodotZipSha512)) {
        Remove-Item -LiteralPath $zip -Force
        throw 'The downloaded Godot archive failed its SHA-512 check against the official release; it was deleted.'
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $target -Force
    Remove-Item -LiteralPath $zip -Force
    Write-Ok "Portable Godot installed in $target (no system changes)."
    return (Join-Path $target "Godot_v$RequiredGodotVersion-stable_win64.exe")
}

function Resolve-Godot([string]$Root, [bool]$AllowInstall) {
    if ($GodotExecutable) {
        $explicit = $GodotExecutable
        if (-not (Test-Path -LiteralPath $explicit)) {
            $cmd = Get-Command $explicit -ErrorAction SilentlyContinue
            if ($cmd) { $explicit = $cmd.Source }
        }
        if (Test-GodotCandidate $explicit) { return (Resolve-Path -LiteralPath $explicit).Path }
        throw "The Godot executable passed with -GodotExecutable is missing or not Godot $RequiredGodotVersion Standard: $GodotExecutable"
    }
    $seen = @{}
    foreach ($candidate in (Get-GodotSearchPaths $Root)) {
        if (-not $candidate -or $seen.ContainsKey($candidate.ToLowerInvariant())) { continue }
        $seen[$candidate.ToLowerInvariant()] = $true
        $exe = $candidate -replace '(?i)_console\.exe$', '.exe'
        if (Test-GodotCandidate $exe) {
            try { Set-Content -LiteralPath (Join-Path (Get-StateDir $Root) 'godot-path.txt') -Value $exe -NoNewline } catch { Write-Note "Could not cache Godot path: $($_.Exception.Message)" }
            return $exe
        }
    }
    if ($AllowInstall) {
        $installed = Install-PortableGodot $Root
        if ($installed -and (Test-GodotCandidate $installed)) {
            try { Set-Content -LiteralPath (Join-Path (Get-StateDir $Root) 'godot-path.txt') -Value $installed -NoNewline } catch { Write-Note "Could not cache Godot path: $($_.Exception.Message)" }
            return $installed
        }
    }
    throw ("Godot $RequiredGodotVersion Standard (not .NET) was not found. Install it from " +
        "https://godotengine.org/download/archive/$RequiredGodotVersion-stable/ and run this again, " +
        'or set ALADDIN_GODOT to its .exe, or pass -GodotExecutable "C:\path\Godot_v4.7.2-stable_win64.exe".')
}

function Get-ConsoleGodot([string]$Exe) {
    $console = $Exe -replace '(?i)\.exe$', '_console.exe'
    if (Test-Path -LiteralPath $console -PathType Leaf) { return $console }
    return $Exe
}

## First launch (or after pulling new assets): let Godot import the project, headless.
function Update-ProjectImport([string]$Root, [string]$Godot) {
    $marker = Join-Path (Get-StateDir $Root) 'last-import.txt'
    $needed = -not (Test-Path -LiteralPath (Join-Path $Root '.godot\imported')) -or
              -not (Test-Path -LiteralPath (Join-Path $Root '.godot\global_script_class_cache.cfg')) -or
              -not (Test-Path -LiteralPath $marker)
    if (-not $needed) {
        $since = (Get-Item -LiteralPath $marker).LastWriteTimeUtc
        $folders = @('assets', 'scenes', 'scripts', 'autoload', 'resources', 'shaders', 'addons') | ForEach-Object { Join-Path $Root $_ } | Where-Object { Test-Path -LiteralPath $_ }
        $newer = $folders | ForEach-Object { Get-ChildItem -LiteralPath $_ -File -Recurse -ErrorAction SilentlyContinue } |
            Where-Object { $_.LastWriteTimeUtc -gt $since -and $_.Extension -notin '.import', '.uid' } | Select-Object -First 1
        $needed = $null -ne $newer -or (Get-Item -LiteralPath (Join-Path $Root 'project.godot')).LastWriteTimeUtc -gt $since
    }
    if (-not $needed) { Write-Ok 'Project assets already imported.'; return }
    Write-Step 'Importing project assets (first launch or new files; may take a minute)...'
    $console = Get-ConsoleGodot $Godot
    $log = Join-Path (Get-StateDir $Root) 'import.log'
    $p = Start-Process -FilePath $console -ArgumentList "--headless --path `"$Root`" --import" -RedirectStandardOutput $log -RedirectStandardError "$log.err" -WindowStyle Hidden -PassThru -Wait
    if ($p.ExitCode -ne 0) { throw "Godot import failed with code $($p.ExitCode); see $log" }
    Set-Content -LiteralPath $marker -Value (Get-Date -Format o) -NoNewline
    Write-Ok 'Project imported.'
}

# ---------------------------------------------------------------------------
# NobodyWho (local LLM engine)
# ---------------------------------------------------------------------------

function Install-NobodyWho([string]$Root) {
    $pluginDirectory = Join-Path $Root 'addons\nobodywho'
    $libraryPath = Join-Path $pluginDirectory $NobodyWhoWindowsDll
    $markerPath = Join-Path $Root '.godot\setup\nobodywho-version.txt'
    if (Test-FileHash $libraryPath 'SHA256' $NobodyWhoWindowsDllSha256) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $markerPath) -Force | Out-Null
        Set-Content -LiteralPath $markerPath -Value "$NobodyWhoVersion|$NobodyWhoWindowsDll" -NoNewline
        Write-Ok "NobodyWho $NobodyWhoVersion engine present and verified."
        return
    }
    if (-not (Test-Path -LiteralPath (Join-Path $pluginDirectory 'nobodywho.gdextension') -PathType Leaf)) {
        throw "The NobodyWho descriptor is missing from $pluginDirectory. Clone the complete project."
    }
    Write-Step "Installing the NobodyWho $NobodyWhoVersion local-AI engine (official release)..."
    $work = Join-Path ([IO.Path]::GetTempPath()) ('alaaddin-nobodywho-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $release = Invoke-RestMethod -Uri $NobodyWhoReleaseApi -Headers @{ 'User-Agent' = $UserAgent }
        if ($release.tag_name -ne $NobodyWhoTag) { throw "Release tag mismatch: expected $NobodyWhoTag, got '$($release.tag_name)'." }
        $zipAssets = @($release.assets | Where-Object { $_.name -match '(?i)\.zip$' })
        if ($zipAssets.Count -ne 1) { throw "Expected one ZIP asset in the official $NobodyWhoTag release; found $($zipAssets.Count)." }
        $archive = Join-Path $work $zipAssets[0].name
        Invoke-Download $zipAssets[0].browser_download_url $archive "NobodyWho $NobodyWhoVersion"
        if ([string]$zipAssets[0].digest -match '^sha256:([0-9a-fA-F]{64})$') {
            if (-not (Test-FileHash $archive 'SHA256' $Matches[1])) { throw 'NobodyWho release ZIP failed the official SHA-256 digest.' }
        }
        Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $work 'x')
        $source = Get-ChildItem -LiteralPath (Join-Path $work 'x') -Filter $NobodyWhoWindowsDll -File -Recurse | Select-Object -First 1
        if (-not $source) { throw "The official release does not contain $NobodyWhoWindowsDll." }
        if (-not (Test-FileHash $source.FullName 'SHA256' $NobodyWhoWindowsDllSha256)) { throw 'The NobodyWho DLL does not match the pinned SHA-256.' }
        $staged = "$libraryPath.setup-new"
        Copy-Item -LiteralPath $source.FullName -Destination $staged -Force
        Move-Item -LiteralPath $staged -Destination $libraryPath -Force
        New-Item -ItemType Directory -Path (Split-Path -Parent $markerPath) -Force | Out-Null
        Set-Content -LiteralPath $markerPath -Value "$NobodyWhoVersion|$NobodyWhoWindowsDll" -NoNewline
        Write-Ok "NobodyWho $NobodyWhoVersion installed."
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------------------
# Optional model pre-download (the game normally does this itself)
# ---------------------------------------------------------------------------

function Install-Model([string]$Root) {
    $modelPath = Join-Path $Root "models\$ModelFileName"
    if ((Test-Path -LiteralPath $modelPath) -and (Get-Item -LiteralPath $modelPath).Length -eq $ModelSizeBytes -and (Test-FileHash $modelPath 'SHA256' $ModelSha256)) {
        Write-Ok "Model already installed and SHA-256 verified: $modelPath"
        return
    }
    $download = "$modelPath.download"
    Invoke-Download $ModelUrl $download 'Qwen2.5-1.5B-Instruct Q4_K_M (1.12 GB)'
    if ((Get-Item -LiteralPath $download).Length -ne $ModelSizeBytes -or -not (Test-FileHash $download 'SHA256' $ModelSha256)) {
        Remove-Item -LiteralPath $download -Force
        throw 'The downloaded model failed its size/SHA-256 check and was deleted.'
    }
    if (Test-Path -LiteralPath $modelPath) {
        Move-Item -LiteralPath $modelPath -Destination ("$modelPath.invalid-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    Move-Item -LiteralPath $download -Destination $modelPath
    Write-Ok "Model installed and verified: $modelPath"
}

# ---------------------------------------------------------------------------
# Local voice service (Python, loopback only)
# ---------------------------------------------------------------------------

function Get-PythonVersion([string[]]$Command) {
    try {
        $exe = $Command[0]
        $rest = @()
        if ($Command.Count -gt 1) { $rest = $Command[1..($Command.Count - 1)] }
        $out = (& $exe @rest -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $out -match '^3\.(\d+)$') { return [int]$Matches[1] }
    } catch { }
    return -1
}

## A Python 3.9-3.13 interpreter (faster-whisper wheels), as an argument list; $null if none.
function Find-Python {
    $candidates = @()
    if (Get-Command py -ErrorAction SilentlyContinue) {
        foreach ($v in '3.12', '3.11', '3.13', '3.10', '3.9') { $candidates += , @('py', "-$v") }
    }
    foreach ($name in 'python', 'python3') {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -notmatch '\\WindowsApps\\') { $candidates += , @($cmd.Source) }
    }
    foreach ($c in $candidates) {
        $minor = Get-PythonVersion $c
        if ($minor -ge 9 -and $minor -le 13) { return , $c }
    }
    return $null
}

function Test-VoiceModules([string]$VenvPython) {
    if (-not (Test-Path -LiteralPath $VenvPython -PathType Leaf)) { return $false }
    & $VenvPython -c "import $VoiceModules" 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

## Creates backend\.venv when missing and installs only what is missing. Returns the venv python or $null.
function Initialize-VoiceEnvironment([string]$Root) {
    $backend = Join-Path $Root 'backend'
    $venvPython = Join-Path $backend '.venv\Scripts\python.exe'
    if (Test-VoiceModules $venvPython) { Write-Ok 'Voice service packages already installed.'; return $venvPython }
    if (-not (Test-Path -LiteralPath $venvPython -PathType Leaf)) {
        $python = Find-Python
        if (-not $python) {
            Write-Note 'Voice input is off: Python 3.9-3.13 was not found. The game and the typed Genie chat work without it.'
            Write-Note 'To enable voice input, install Python 3.12 from https://www.python.org/downloads/ (or: winget install Python.Python.3.12), then start the game again.'
            return $null
        }
        Write-Step 'Creating the voice service environment (backend\.venv)...'
        $exe = $python[0]
        $rest = @()
        if ($python.Count -gt 1) { $rest = $python[1..($python.Count - 1)] }
        & $exe @rest -m venv (Join-Path $backend '.venv')
        if ($LASTEXITCODE -ne 0) { Write-Note 'Could not create the Python environment; voice input stays off.'; return $null }
    }
    Write-Step 'Installing voice service packages (first time only; about 200 MB)...'
    $requirements = Join-Path $backend 'requirements.txt'
    & $venvPython -m pip --version 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { & $venvPython -m ensurepip --upgrade 2>$null | Out-Null }
    & $venvPython -m pip --version 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        & $venvPython -m pip install --disable-pip-version-check --quiet -r $requirements
    } elseif (Get-Command uv -ErrorAction SilentlyContinue) {
        & uv pip install --python $venvPython -r $requirements
    }
    if (Test-VoiceModules $venvPython) { Write-Ok 'Voice service packages installed.'; return $venvPython }
    Write-Note 'Installing the voice packages failed (see the messages above); voice input stays off. Typing still works.'
    return $null
}

function Get-VoiceHealth([int]$Port) {
    try {
        $req = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$Port/health")
        $req.Proxy = $null
        $req.Timeout = 1500
        $resp = $req.GetResponse()
        try { $text = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } finally { $resp.Close() }
        $data = $text | ConvertFrom-Json
        if ($data.service -eq 'genie-voice') { return $data }
    } catch { }
    return $null
}

function Test-PortFree([int]$Port) {
    $listener = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $Port)
    try { $listener.Start(); return $true } catch { return $false } finally { try { $listener.Stop() } catch { } }
}

function Get-RuntimeFile([string]$Root) {
    $dir = Join-Path $Root 'backend\.runtime'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return (Join-Path $dir 'voice-service.json')
}

## The voice service process recorded by a launcher, if it is still that same process.
function Get-RecordedVoiceProcess([string]$Root) {
    $file = Get-RuntimeFile $Root
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    try { $info = Get-Content -Raw -LiteralPath $file | ConvertFrom-Json } catch { return $null }
    $proc = Get-Process -Id ([int]$info.pid) -ErrorAction SilentlyContinue
    if (-not $proc) { return $null }
    try { if ($proc.StartTime.ToUniversalTime().Ticks -ne [long]$info.startTicks) { return $null } } catch { return $null }
    $cim = Get-CimInstance Win32_Process -Filter "ProcessId = $($proc.Id)" -ErrorAction SilentlyContinue
    if (-not $cim -or $cim.CommandLine -notmatch 'main\.py') { return $null }
    return [pscustomobject]@{ Process = $proc; Port = [int]$info.port }
}

## Picks the port for the voice service: reuse a running one, else the first free port from 8000.
function Select-VoicePort([string]$Root) {
    $recorded = Get-RecordedVoiceProcess $Root
    if ($recorded -and (Get-VoiceHealth $recorded.Port)) { return [pscustomobject]@{ Port = $recorded.Port; Running = $true; Owned = $true } }
    foreach ($port in 8000..8010) {
        if (Get-VoiceHealth $port) { return [pscustomobject]@{ Port = $port; Running = $true; Owned = $false } }
        if (Test-PortFree $port) { return [pscustomobject]@{ Port = $port; Running = $false; Owned = $false } }
    }
    return $null
}

function Start-VoiceService([string]$Root, [string]$VenvPython, [int]$Port) {
    $backend = Join-Path $Root 'backend'
    $logs = Join-Path $backend '.runtime'
    # No stream redirection here: the service writes its own log, so it never holds this
    # window's (or a caller's) output handles open.
    $log = Join-Path $logs 'voice-service.log'
    $proc = Start-Process -FilePath $VenvPython -ArgumentList "`"$(Join-Path $backend 'main.py')`" --host 127.0.0.1 --port $Port --prepare --log-file `"$log`"" `
        -WorkingDirectory $backend -WindowStyle Hidden -PassThru
    $info = @{ pid = $proc.Id; port = $Port; startTicks = $proc.StartTime.ToUniversalTime().Ticks; launcherPid = $PID }
    Set-Content -LiteralPath (Get-RuntimeFile $Root) -Value ($info | ConvertTo-Json -Compress)
    $deadline = (Get-Date).AddSeconds(40)
    while ((Get-Date) -lt $deadline) {
        if ($proc.HasExited) { break }
        $health = Get-VoiceHealth $Port
        if ($health) { return $proc }
        Start-Sleep -Milliseconds 400
    }
    if ($proc.HasExited) {
        Write-Note "The voice service stopped during startup; see backend\.runtime\voice-service.log. Typing still works."
    } else {
        Write-Note 'The voice service did not answer in time; it keeps starting in the background.'
        return $proc
    }
    return $null
}

## Child processes of $ParentId whose command line runs the voice service (a venv's python.exe
## is a small launcher that starts the real interpreter as a child).
function Get-VoiceChildren([int]$ParentId) {
    $out = @()
    foreach ($c in @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $ParentId" -ErrorAction SilentlyContinue)) {
        if ($c.CommandLine -match 'main\.py') {
            $out += Get-VoiceChildren ([int]$c.ProcessId)
            $out += [int]$c.ProcessId
        }
    }
    return $out
}

## Stops only the voice service this launcher recorded (same pid, same start time, main.py),
## together with its own main.py child processes. Never touches anything else.
function Stop-OwnedVoiceService([string]$Root) {
    $recorded = Get-RecordedVoiceProcess $Root
    if ($recorded) {
        $ids = @(Get-VoiceChildren $recorded.Process.Id) + @($recorded.Process.Id)
        foreach ($id in $ids) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
        Write-Ok 'Local voice service stopped.'
    }
    Remove-Item -LiteralPath (Get-RuntimeFile $Root) -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------------------
# Modes
# ---------------------------------------------------------------------------

function Show-Status([string]$Root) {
    Write-Step 'Checking (nothing is changed)'
    try { $g = Resolve-Godot $Root $false; Write-Ok "Godot: $g" } catch { Write-Note $_.Exception.Message }
    $dll = Join-Path $Root "addons\nobodywho\$NobodyWhoWindowsDll"
    if (Test-FileHash $dll 'SHA256' $NobodyWhoWindowsDllSha256) { Write-Ok "NobodyWho $NobodyWhoVersion engine verified" } else { Write-Note 'NobodyWho engine missing (installed automatically on launch)' }
    $model = Join-Path $Root "models\$ModelFileName"
    if ((Test-Path -LiteralPath $model) -and (Get-Item -LiteralPath $model).Length -eq $ModelSizeBytes) { Write-Ok "Model present: $model (the game verifies its SHA-256)" } else { Write-Note 'Model not in models\ (the game downloads it, or checks user:// and the game folder)' }
    $venvPython = Join-Path $Root 'backend\.venv\Scripts\python.exe'
    if (Test-VoiceModules $venvPython) { Write-Ok 'Voice service packages installed' } elseif (Find-Python) { Write-Note 'Voice packages missing (installed automatically on launch)' } else { Write-Note 'Python 3.9-3.13 not found: voice input off' }
    $sel = Select-VoicePort $Root
    if ($sel -and $sel.Running) { Write-Ok "Voice service running on 127.0.0.1:$($sel.Port)" } else { Write-Note 'Voice service not running' }
}

try {
    $root = Find-ProjectRoot
    Write-Host "Aladdin: Battle of Agrabah ($Mode) - $root" -ForegroundColor Cyan

    if ($Mode -eq 'Check') { Show-Status $root; exit 0 }
    if ($Mode -eq 'StopVoice') {
        if (Get-RecordedVoiceProcess $root) { Stop-OwnedVoiceService $root } else { Write-Ok 'No launcher-started voice service is running.' }
        exit 0
    }

    Write-Step "Looking for Godot $RequiredGodotVersion"
    $godot = Resolve-Godot $root $true
    Write-Ok "Godot: $godot"

    Install-NobodyWho $root
    Update-ProjectImport $root $godot
    if ($DownloadModel) { Install-Model $root }

    if ($Mode -eq 'Setup') {
        if (-not $NoVoice) { [void](Initialize-VoiceEnvironment $root) }
        Write-Host ''
        Write-Host 'Setup complete. Start the game with Run_Game.bat (or open project.godot in Godot and press F5).' -ForegroundColor Green
        exit 0
    }

    # ---- Launch -------------------------------------------------------------
    $voice = $null
    if (-not $NoVoice) { $voice = Select-VoicePort $root }
    $gameArgs = "--path `"$root`""
    if ($voice) { $gameArgs += " -- --voice-port=$($voice.Port)" }

    $game = $null
    if (-not $NoGame) {
        Write-Step 'Starting the game'
        $game = Start-Process -FilePath $godot -ArgumentList $gameArgs -PassThru
        Write-Ok "Game started (process $($game.Id))."
        if (-not (Test-Path -LiteralPath (Join-Path $root "models\$ModelFileName"))) {
            Write-Note 'First launch: the game downloads the Genie''s local model (~1.1 GB, once) in the background; you can play meanwhile.'
        }
    }

    # Voice setup happens while the game is already running.
    $ownService = $false
    if ($voice) {
        if ($voice.Running) {
            Write-Ok "Local voice service already running on 127.0.0.1:$($voice.Port); reusing it."
            $ownService = $voice.Owned
        } else {
            $venvPython = Initialize-VoiceEnvironment $root
            if ($venvPython) {
                Write-Step "Starting the local voice service on 127.0.0.1:$($voice.Port)"
                if (Start-VoiceService $root $venvPython $voice.Port) {
                    $ownService = $true
                    Write-Ok 'Voice service running (the Whisper speech model downloads once if missing).'
                }
            }
        }
    } elseif (-not $NoVoice) {
        Write-Note 'No free local port in 8000-8010 for the voice service; voice input is off this time.'
    }

    if ($game) {
        Write-Host ''
        Write-Host 'Have fun! Keep this window open; closing the game also stops the voice service.' -ForegroundColor Green
        $game.WaitForExit()
        if ($ownService) { Stop-OwnedVoiceService $root }
    } elseif ($ownService) {
        Write-Ok 'Prepared without starting the game (-NoGame); the voice service keeps running.'
    }
    exit 0
} catch {
    Write-Host "`nSTARTUP FAILED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
