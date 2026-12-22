# Builds the downloadable Windows release ZIP into dist\v<Version>\.
# Needs Godot 4.7.2 (console exe) with the official 4.7.2 export templates, the NobodyWho 13.0.0
# Windows DLL in addons\nobodywho, and CPython 3.12 (only to BUILD the voice runtime: players
# never need Python).
#
# The macOS package cannot be built on Windows: its native voice runtimes (Apple silicon and
# Intel) are built, packaged, signed and validated by .github/workflows/macos-release.yml on
# GitHub's macOS runners. Add its ZIP to the same dist folder with:
#   python -I tools\release\package_release.py --project . --version <v> --mac-package <zip> --out dist\v<v>
#
# Usage: powershell -ExecutionPolicy Bypass -File tools\release\build_release.ps1 -Godot "C:\...\Godot_v4.7.2-stable_win64_console.exe" -Python "C:\...\python.exe"
param(
    [Parameter(Mandatory = $true)][string]$Godot,
    [Parameter(Mandatory = $true)][string]$Python,
    [string]$Version = '1.0.1',
    [switch]$ReuseVoiceVenv
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Win = Join-Path $Root 'exports\windows'
$Dist = Join-Path $Root "dist\v$Version"
$Voice = Join-Path $Root 'build\voice-runtime\dist\genie-voice'

$dll = Join-Path $Root 'addons\nobodywho\libnobodywho-godot-x86_64-pc-windows-msvc-release.dll'
if (-not (Test-Path $dll)) { throw "Missing $dll (official NobodyWho 13.0.0 release; Run_Game.bat installs it)." }

# 1. Self-contained voice runtime (PyInstaller, pinned versions, self-tested).
$voiceArgs = @('-I', (Join-Path $PSScriptRoot 'voice\build_voice_runtime.py'), '--python', $Python)
if ($ReuseVoiceVenv) { $voiceArgs += '--reuse-venv' }
& $Python @voiceArgs
if ($LASTEXITCODE -ne 0) { throw 'Building the voice runtime failed.' }

# 2. Godot export.
if (Test-Path $Win) { Remove-Item $Win -Recurse -Force }
New-Item -ItemType Directory $Win | Out-Null
& $Godot --headless --path $Root --import | Out-Null
& $Godot --headless --path $Root --export-release 'Windows Desktop' (Join-Path $Win 'AladdinBattleOfAgrabah.exe')
if ($LASTEXITCODE -ne 0) { throw 'Windows export failed.' }

# 3. ZIP + SHA256SUMS.txt.
& $Python -I (Join-Path $PSScriptRoot 'package_release.py') --project $Root --version $Version --win-dir $Win --win-voice $Voice --out $Dist
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed.' }
Get-Content (Join-Path $Dist 'SHA256SUMS.txt')
