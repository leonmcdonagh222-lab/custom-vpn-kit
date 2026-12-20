@echo off
rem Start the Custom VPN menu for Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows-vpn.ps1" -Action Menu
