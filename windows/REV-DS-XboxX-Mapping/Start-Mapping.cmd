@echo off
setlocal
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0REV-DS-XboxX-Mapping.ps1"
if errorlevel 1 (
    echo.
    echo The app could not start. Ask a mentor for help.
    pause
)
