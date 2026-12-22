@echo off
setlocal
set "GODOT_EXE=C:\Users\Haoxuan\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"
set "PROJECT_DIR=%~dp0"
if "%PROJECT_DIR:~-1%"=="\" set "PROJECT_DIR=%PROJECT_DIR:~0,-1%"

if not exist "%GODOT_EXE%" (
    echo [ERROR] Godot executable not found:
    echo   %GODOT_EXE%
    echo Please edit Play_Jinbei_Regiment.bat and update GODOT_EXE to your Godot 4.7.2 path.
    pause
    exit /b 1
)

start "" "%GODOT_EXE%" --path "%PROJECT_DIR%"
endlocal
