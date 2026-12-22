@echo off
rem Opens a local preview of the game website at http://127.0.0.1:8080/ (or the next free port).
rem Serves only site\ and the release ZIPs in dist\, on this computer only. Close this window to stop.
setlocal
cd /d "%~dp0"
set "PY="

rem 1) Python launcher, 2) python on PATH (not the Microsoft Store stub), 3) uv-managed Python,
rem 4) the project's backend virtual environment.
where py >nul 2>nul && py -3 -c "import sys" >nul 2>nul && set "PY=py -3"
if not defined PY (
  for /f "delims=" %%P in ('where python 2^>nul ^| findstr /v /i "WindowsApps"') do if not defined PY set "PY="%%P""
)
if not defined PY (
  for /d %%D in ("%APPDATA%\uv\python\cpython-3.1*") do if exist "%%D\python.exe" set "PY="%%D\python.exe""
)
if not defined PY if exist "backend\.venv\Scripts\python.exe" set "PY="backend\.venv\Scripts\python.exe""

if not defined PY (
  echo Python 3 was not found. Install it from https://www.python.org/downloads/ and run this again.
  pause
  exit /b 1
)

if not exist "dist\Aladdin_Battle_of_Agrabah_Windows_x64.zip" (
  echo Note: dist\ has no release builds yet, so the download buttons keep their GitHub links.
  echo Build them with tools\release\build_release.ps1 to test downloads locally.
  echo.
)

%PY% -I tools\preview\serve_site.py --port 8080 --open
if errorlevel 1 pause
