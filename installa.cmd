@echo off
rem Installa o aggiorna SliceSeal in PrusaSlicer 3 (doppio clic).
rem Facoltativo: installa.cmd "C:\percorso\cartella-dati-PrusaSlicer"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\installa.ps1" %1
echo.
pause
