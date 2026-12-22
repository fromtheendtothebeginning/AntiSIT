@echo off
cd /d "%~dp0"
where node >nul 2>nul
if errorlevel 1 (
  echo.
  echo [ERROR] Node.js not found. Please install Node.js LTS from https://nodejs.org
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -Command "try{(Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 http://127.0.0.1:5178/api/health)|Out-Null;exit 0}catch{exit 1}"
if not errorlevel 1 (
  echo Workbench is already running, opening browser...
  start "" "http://127.0.0.1:5178/studio/"
  exit /b 0
)
echo Starting AntiSIT design workbench...
echo Keep this window open while editing. Close it to stop.
echo.
cd studio
node server.mjs
if errorlevel 1 (
  echo.
  echo Failed to start. Please screenshot the error above.
  pause
)