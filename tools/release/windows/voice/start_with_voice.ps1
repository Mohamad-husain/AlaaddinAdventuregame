# Aladdin: Battle of Agrabah - exported-build launcher with optional local voice input.
# Starts the game immediately, then (if Python 3.9-3.13 is installed) prepares and starts the
# local speech-to-text service on 127.0.0.1. Everything it creates lives in
# %LOCALAPPDATA%\AladdinBattleOfAgrabah\voice (never in the game folder, never system-wide).
# The game itself never needs this script: AladdinBattleOfAgrabah.exe runs on its own.
param([switch]$NoVoice)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

$VoiceModules = 'fastapi, uvicorn, pydantic, numpy, faster_whisper'
$AppDir = Split-Path -Parent $PSScriptRoot
$GameExe = Join-Path $AppDir 'AladdinBattleOfAgrabah.exe'
$ServiceDir = Join-Path $PSScriptRoot 'service'
$DataDir = Join-Path $env:LOCALAPPDATA 'AladdinBattleOfAgrabah\voice'
$VenvDir = Join-Path $DataDir '.venv'
$VenvPython = Join-Path $VenvDir 'Scripts\python.exe'
$RuntimeFile = Join-Path $DataDir 'voice-service.json'
$LogFile = Join-Path $DataDir 'voice-service.log'

function Write-Step([string]$t) { Write-Host "-> $t" -ForegroundColor Cyan }
function Write-Ok([string]$t) { Write-Host "   OK  $t" -ForegroundColor Green }
function Write-Note([string]$t) { Write-Host "   $t" -ForegroundColor Yellow }

function Get-PythonMinor([string[]]$Cmd) {
    try {
        $rest = @(); if ($Cmd.Count -gt 1) { $rest = $Cmd[1..($Cmd.Count - 1)] }
        # No double quotes inside -c: Windows PowerShell 5.1 strips them from native arguments.
        $out = (& $Cmd[0] @rest -c 'import sys; print(sys.version_info[0] * 100 + sys.version_info[1])' 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $out -match '^3(\d\d)$') { return [int]$Matches[1] }
    } catch { }
    return -1
}

function Find-Python {
    $candidates = @()
    if (Get-Command py -ErrorAction SilentlyContinue) {
        foreach ($v in '3.12', '3.11', '3.13', '3.10', '3.9') { $candidates += , @('py', "-$v") }
    }
    foreach ($name in 'python', 'python3') {
        $c = Get-Command $name -ErrorAction SilentlyContinue
        if ($c -and $c.Source -notmatch '\\WindowsApps\\') { $candidates += , @($c.Source) }
    }
    foreach ($c in $candidates) { $m = Get-PythonMinor $c; if ($m -ge 9 -and $m -le 13) { return , $c } }
    return $null
}

function Test-VoiceModules {
    if (-not (Test-Path -LiteralPath $VenvPython -PathType Leaf)) { return $false }
    & $VenvPython -c "import $VoiceModules" 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

function Initialize-Voice {
    if (Test-VoiceModules) { Write-Ok 'Voice packages already installed.'; return $true }
    if (-not (Test-Path -LiteralPath $VenvPython -PathType Leaf)) {
        $py = Find-Python
        if (-not $py) {
            Write-Note 'Voice input is off: Python 3.9-3.13 was not found. The game and the typed Genie chat work without it.'
            Write-Note 'To enable it, install Python 3.12 from https://www.python.org/downloads/ and run this launcher again.'
            return $false
        }
        Write-Step "Creating the voice environment in $VenvDir"
        $rest = @(); if ($py.Count -gt 1) { $rest = $py[1..($py.Count - 1)] }
        & $py[0] @rest -m venv $VenvDir
        if ($LASTEXITCODE -ne 0) { Write-Note 'Could not create the Python environment; voice input stays off.'; return $false }
    }
    Write-Step 'Installing voice packages (first time only, about 200 MB; needs internet)...'
    & $VenvPython -m pip install --disable-pip-version-check --quiet -r (Join-Path $ServiceDir 'requirements.txt')
    if (Test-VoiceModules) { Write-Ok 'Voice packages installed.'; return $true }
    Write-Note 'Installing the voice packages failed; voice input stays off. Typing still works.'
    return $false
}

function Get-VoiceHealth([int]$Port) {
    try {
        $req = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$Port/health")
        $req.Proxy = $null; $req.Timeout = 1500
        $resp = $req.GetResponse()
        try { $text = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } finally { $resp.Close() }
        $data = $text | ConvertFrom-Json
        if ($data.service -eq 'genie-voice') { return $data }
    } catch { }
    return $null
}

function Test-PortFree([int]$Port) {
    $l = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $Port)
    try { $l.Start(); return $true } catch { return $false } finally { try { $l.Stop() } catch { } }
}

function Select-VoicePort {
    foreach ($port in 8000..8010) {
        if (Get-VoiceHealth $port) { return [pscustomobject]@{ Port = $port; Running = $true } }
        if (Test-PortFree $port) { return [pscustomobject]@{ Port = $port; Running = $false } }
    }
    return $null
}

function Stop-Tree([int]$ParentId) {
    foreach ($c in @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $ParentId" -ErrorAction SilentlyContinue)) {
        if ($c.CommandLine -match 'main\.py') { Stop-Tree ([int]$c.ProcessId); Stop-Process -Id $c.ProcessId -Force -ErrorAction SilentlyContinue }
    }
}

try {
    if (-not (Test-Path -LiteralPath $GameExe -PathType Leaf)) { throw "AladdinBattleOfAgrabah.exe was not found next to this launcher ($AppDir). Extract the whole ZIP first." }
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null

    $voice = $null
    if (-not $NoVoice) { $voice = Select-VoicePort }
    $gameArgs = @()
    if ($voice) { $gameArgs = @('--', "--voice-port=$($voice.Port)") }

    Write-Step 'Starting Aladdin: Battle of Agrabah'
    $game = if ($gameArgs.Count) { Start-Process -FilePath $GameExe -ArgumentList $gameArgs -WorkingDirectory $AppDir -PassThru } else { Start-Process -FilePath $GameExe -WorkingDirectory $AppDir -PassThru }
    Write-Ok "Game started (process $($game.Id))."

    $service = $null
    if ($voice -and $voice.Running) {
        Write-Ok "A local voice service is already running on 127.0.0.1:$($voice.Port); reusing it."
    } elseif ($voice) {
        if (Initialize-Voice) {
            Write-Step "Starting the local voice service on 127.0.0.1:$($voice.Port)"
            $env:PYTHONDONTWRITEBYTECODE = '1'
            $service = Start-Process -FilePath $VenvPython -ArgumentList "`"$(Join-Path $ServiceDir 'main.py')`" --host 127.0.0.1 --port $($voice.Port) --prepare --log-file `"$LogFile`"" `
                -WorkingDirectory $ServiceDir -WindowStyle Hidden -PassThru
            Set-Content -LiteralPath $RuntimeFile -Value (@{ pid = $service.Id; port = $voice.Port } | ConvertTo-Json -Compress)
            $deadline = (Get-Date).AddSeconds(40)
            while ((Get-Date) -lt $deadline -and -not $service.HasExited -and -not (Get-VoiceHealth $voice.Port)) { Start-Sleep -Milliseconds 400 }
            if ($service.HasExited) { Write-Note "The voice service stopped during startup; see $LogFile. Typing still works."; $service = $null }
            else { Write-Ok 'Voice service running (the Whisper speech model, about 486 MB, downloads once if missing).' }
        }
    } elseif (-not $NoVoice) {
        Write-Note 'No free local port in 8000-8010; voice input is off this time.'
    }

    Write-Host ''
    Write-Host 'Have fun! Keep this window open; closing the game also stops the voice service.' -ForegroundColor Green
    $game.WaitForExit()
    if ($service -and -not $service.HasExited) {
        Stop-Tree $service.Id
        Stop-Process -Id $service.Id -Force -ErrorAction SilentlyContinue
        Write-Ok 'Local voice service stopped.'
    }
    Remove-Item -LiteralPath $RuntimeFile -Force -ErrorAction SilentlyContinue
    exit 0
} catch {
    Write-Host "`nSTARTUP FAILED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
