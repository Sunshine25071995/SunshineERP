@echo off
set "VBS_PATH=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\SunshinePrintAgent.vbs"
if exist "%VBS_PATH%" (
    del "%VBS_PATH%"
    echo Auto-Start removed.
) else (
    echo Auto-Start shortcut was not installed.
)
pause
