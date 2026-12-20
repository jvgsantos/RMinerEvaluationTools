@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_regression_test.ps1" %*
exit /b %ERRORLEVEL%

