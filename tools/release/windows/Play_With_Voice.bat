@echo off
rem Aladdin: Battle of Agrabah - start the game with optional local voice input.
rem To play without voice, double-click AladdinBattleOfAgrabah.exe instead.
setlocal
set "PSModulePath="
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0voice\start_with_voice.ps1" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo The game could not be started. Read the message above, then press any key to close.
    pause >nul
)
exit /b %RC%
