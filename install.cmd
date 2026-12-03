@echo off
rem Installs or updates SliceSeal in PrusaSlicer 3 (double-click).
rem Optional: install.cmd "C:\path\to\PrusaSlicer-data-folder"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\installa.ps1" %1
echo.
pause
