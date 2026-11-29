@echo off
rem One-command FraudGraph setup for Windows: picks WSL or native Windows by itself.
rem Usage: setup.cmd [-Run] [-SkipChecks] [-Mode auto^|wsl^|native] [-DryRun]
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\windows\setup.ps1" %*
exit /b %ERRORLEVEL%
