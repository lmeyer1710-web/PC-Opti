@echo off
rem Opens the PC-Opti window. Windows will ask for admin rights.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0PCOpti.ps1" -Gui
