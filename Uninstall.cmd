@echo off
rem Runs from a copy, on one line, because this file is removed too.
copy /y "%~dp0Setup.ps1" "%TEMP%\RamReliefSetup.ps1" >nul
cd /d "%TEMP%" & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\RamReliefSetup.ps1" -Uninstall & del "%TEMP%\RamReliefSetup.ps1" & pause & exit
