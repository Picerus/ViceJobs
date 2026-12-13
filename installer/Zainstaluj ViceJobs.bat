@echo off
rem Instalator ViceJobs: dwuklik. Folder mods (obok vodka.exe) mozna tez przeciagnac na ten plik.
rem Wymaga ViceHook 0.9.0+ (ViceMenu.asi w folderze mods).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-vicejobs.ps1" %*
echo.
pause
