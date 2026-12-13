@echo off
rem Double-click to start the WARKEY server. Needs Python 3.9 or newer: https://www.python.org/downloads/
cd /d "%~dp0"
title WARKEY server
where py >nul 2>nul && (py -3 server.py & goto end)
where python >nul 2>nul && (python server.py & goto end)
echo Python not found. Install it from https://www.python.org/downloads/ and run this file again.
:end
pause
