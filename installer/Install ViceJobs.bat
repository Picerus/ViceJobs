@echo off
rem ViceJobs installer: double-click. You can also drag the mods folder (next to vodka.exe) onto this file.
rem Needs ViceHook 0.9.0+ (ViceMenu.asi in the mods folder). Close the game first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-vicejobs.ps1" %*
echo.
pause
