@echo off
setlocal
set "TCL_LIBRARY=%~dp0runtime\tcl\tcl8.6"
set "TK_LIBRARY=%~dp0runtime\tcl\tk8.6"
if /i "%~1"=="--check" goto check
"%~dp0runtime\python.exe" -I -B -X utf8 -m astrohunter.desktop
set "code=%errorlevel%"
if not "%code%"=="0" pause
exit /b %code%
:check
"%~dp0runtime\python.exe" -I -B -X utf8 "%~dp0check.py"
exit /b %errorlevel%
