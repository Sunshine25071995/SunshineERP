@echo off
set "STARTUP_DIR=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"
set "VBS_PATH=%STARTUP_DIR%\SunshinePrintAgent.vbs"
set "PS1_PATH=%~dp0sunshine-print-agent.ps1"

(
echo Set WshShell = CreateObject^("WScript.Shell"^)
echo WshShell.Run "powershell.exe -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File """ ^& "%PS1_PATH%" ^& """", 0, False
) > "%VBS_PATH%"

echo.
echo ========================================================
echo   Sunshine Print Agent Auto-Start Installed!
echo   Ab PC ON hote hi Print Agent apne aap background me
echo   chalu ho jayega (Startup folder me add ho gaya).
echo ========================================================
echo.
echo Starting Sunshine Print Agent silently right now...
wscript.exe "%VBS_PATH%"
timeout /t 2 /nobreak >nul
echo Done!
pause
