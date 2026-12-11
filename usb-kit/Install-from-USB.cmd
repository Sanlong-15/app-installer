@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-from-USB.ps1" -Shop "QF Fix Computer" %*
