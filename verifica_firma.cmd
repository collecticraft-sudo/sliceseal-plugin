@echo off
rem Trascina un STL esportato da PrusaSlicer su questo file per controllare che contenga la firma.
if "%~1"=="" (
    echo Trascina un file .stl esportato su verifica_firma.cmd
    pause
    exit /b 1
)
node "%~dp0tools\verifica_firma.js" "%~1"
echo.
pause
