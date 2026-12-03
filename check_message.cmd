@echo off
rem Drop an STL on this file to check if there is a message inside.
if "%~1"=="" (
    echo Drop an .stl file on check_message.cmd
    pause
    exit /b 1
)
node "%~dp0tools\verifica_firma.js" "%~1"
echo.
pause
