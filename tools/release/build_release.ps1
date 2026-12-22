# Builds the downloadable Windows and macOS release ZIPs into dist/.
# Needs Godot 4.7.2 (console exe) with the official 4.7.2 export templates installed, the
# NobodyWho 13.0.0 libraries in addons/nobodywho (Windows DLL + both macOS dylibs), and Python 3.
# Usage: powershell -ExecutionPolicy Bypass -File tools\release\build_release.ps1 -Godot "C:\...\Godot_v4.7.2-stable_win64_console.exe" -Python "C:\...\python.exe"
param(
    [Parameter(Mandatory = $true)][string]$Godot,
    [Parameter(Mandatory = $true)][string]$Python,
    [string]$Version = '1.0.0'
)
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Win = Join-Path $Root 'exports\windows'
$Mac = Join-Path $Root 'exports\macos'
$Dist = Join-Path $Root 'dist'

foreach ($lib in 'libnobodywho-godot-x86_64-pc-windows-msvc-release.dll', 'libnobodywho-godot-x86_64-apple-darwin-release.dylib', 'libnobodywho-godot-aarch64-apple-darwin-release.dylib') {
    if (-not (Test-Path (Join-Path $Root "addons\nobodywho\$lib"))) { throw "Missing native library addons\nobodywho\$lib (official NobodyWho 13.0.0 release)." }
}
foreach ($d in $Win, $Mac) { if (Test-Path $d) { Remove-Item $d -Recurse -Force }; New-Item -ItemType Directory $d | Out-Null }

& $Godot --headless --path $Root --import | Out-Null
& $Godot --headless --path $Root --export-release 'Windows Desktop' (Join-Path $Win 'AladdinBattleOfAgrabah.exe')
if ($LASTEXITCODE -ne 0) { throw 'Windows export failed.' }
& $Godot --headless --path $Root --export-release 'macOS' (Join-Path $Mac 'Aladdin_Battle_of_Agrabah.zip')
if ($LASTEXITCODE -ne 0) { throw 'macOS export failed.' }

& $Python -I (Join-Path $PSScriptRoot 'package_release.py') --project $Root --version $Version --win-dir $Win --mac-zip (Join-Path $Mac 'Aladdin_Battle_of_Agrabah.zip') --out $Dist
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed.' }
Get-Content (Join-Path $Dist 'SHA256SUMS.txt')
