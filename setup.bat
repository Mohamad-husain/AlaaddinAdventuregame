@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -ProjectDirectory "%~dp0"
set "SETUP_EXIT=%ERRORLEVEL%"
if not "%SETUP_EXIT%"=="0" (
    echo.
    echo Setup failed. Read the error above, then press any key to close.
    pause >nul
    exit /b %SETUP_EXIT%
)
echo.
echo Setup complete. Press any key to close this window.
pause >nul
exit /b 0
