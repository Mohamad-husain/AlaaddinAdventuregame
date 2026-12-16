@echo off
rem Prepares everything Run_Game.bat needs without starting the game.
rem Add -DownloadModel to also download the Genie model now (for an offline copy).
setlocal
rem Use Windows PowerShell's own module path even when started from a PowerShell 7 window.
set "PSModulePath="
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Mode Setup -ProjectDirectory "%~dp0." %*
set "SETUP_EXIT=%ERRORLEVEL%"
echo.
if not "%SETUP_EXIT%"=="0" (
    echo Setup failed. Read the error above, then press any key to close.
) else (
    echo Press any key to close this window.
)
pause >nul
exit /b %SETUP_EXIT%
