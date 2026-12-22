@echo off
rem Game Booster HIGH - opens the HIGH window. Plain text: open this file and GameBooster-HIGH.ps1 in Notepad to read them.
rem GameBooster.bat and the "high" folder must be next to this file: the HIGH window uses GameBooster.bat's exact functions.
rem No admin rights now. Windows asks for them only when you press BOOST or RESTORE NOW.
rem Options: -Tier low / -Tier mid / -Tier high (force a tier), -Preview (made-up PC, nothing can be applied).
setlocal
title Game Booster HIGH
if not exist "%~dp0GameBooster-HIGH.ps1" (
    echo GameBooster-HIGH.ps1 is missing. Put it in the same folder as this file.
    pause
    exit /b 1
)
if not exist "%~dp0GameBooster.bat" (
    echo GameBooster.bat is missing. Put it in the same folder as this file.
    pause
    exit /b 1
)
if not exist "%~dp0high\Picture.ps1" (
    echo The "high" folder is missing. Extract the whole ZIP, then start this file again.
    pause
    exit /b 1
)
echo Opening the Game Booster HIGH window. This console closes with it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameBooster-HIGH.ps1" %*
if errorlevel 1 pause
exit /b
