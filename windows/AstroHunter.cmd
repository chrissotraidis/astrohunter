@echo off
setlocal
pushd "%~dp0.." || exit /b 1
where uv >nul 2>&1 || (echo Install uv first. See windows\README.md. & pause & exit /b 1)
uv run --locked --no-dev --python 3.12 python -m astrohunter.desktop
if errorlevel 1 pause
popd
