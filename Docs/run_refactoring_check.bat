@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_refactoring_check.ps1" %*
exit /b %ERRORLEVEL%

