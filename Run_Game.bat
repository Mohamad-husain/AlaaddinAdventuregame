@echo off
rem Aladdin: Battle of Agrabah - double-click to play.
rem Finds Godot 4.7.2, prepares the local AI engine and voice service, and starts the game.
rem The Genie's local model downloads inside the game on first launch (about 1.1 GB, once).
setlocal
rem Use Windows PowerShell's own module path even when started from a PowerShell 7 window.
set "PSModulePath="
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Mode Launch -ProjectDirectory "%~dp0." %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo The game could not be started. Read the message above, then press any key to close.
    pause >nul
)
exit /b %RC%
