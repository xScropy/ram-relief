@echo off
start "" conhost.exe powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0RamRelief.ps1"
