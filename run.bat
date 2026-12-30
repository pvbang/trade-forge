@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul 2>&1
title Quantum Neon v1.25 — EA Command Center & Real-Tick Simulator

cd /d "%~dp0"

set "APP_PORT=%PORT%"
if "%APP_PORT%"=="" set "APP_PORT=3000"
set "APP_URL=http://localhost:%APP_PORT%"

echo ============================================================================
echo   Quantum Neon v1.25 — EA Command Center ^& Real-Tick Visual Simulator
echo   20 Strategies · 16 Exness Real-Tick Markets (2021-2026) · 2 MT5 Presets
echo ============================================================================
echo.

echo [1/5] Checking Node.js runtime...
where node >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Node.js was not found in your system PATH.
    echo         Install Node.js LTS ^(v20 or v22+^) from https://nodejs.org/
    pause
    exit /b 1
)
for /f "delims=" %%v in ('node -v') do set "NODE_FULL=%%v"
echo       OK: Node.js %NODE_FULL% detected.

echo [2/5] Checking Python runtime (real-tick quant bridge)...
where python >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Python 3 was not found in your system PATH.
    echo         Quantum Neon real-tick engine requires Python with numpy/pyarrow/numba.
    pause
    exit /b 1
)
for /f "delims=" %%v in ('python --version') do set "PY_VER=%%v"
echo       OK: %PY_VER% detected.

echo [3/5] Checking project dependencies (node_modules)...
set "NEED_INSTALL=0"
if not exist "node_modules" set "NEED_INSTALL=1"
if not exist "node_modules\.bin\tsx.cmd" set "NEED_INSTALL=1"
if not exist "node_modules\vite\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\express\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\lightweight-charts\package.json" set "NEED_INSTALL=1"

if "%NEED_INSTALL%"=="1" (
    echo       Running "npm install --legacy-peer-deps" — please wait...
    call npm install --legacy-peer-deps
    if errorlevel 1 (
        echo [ERROR] "npm install" failed. Inspect the npm log above.
        pause
        exit /b 1
    )
    echo       OK: Dependencies installed.
) else (
    echo       OK: Core Node dependencies ready.
)

echo [4/5] Checking real-tick catalog & presets...
if not exist "research\lab\phase9\data\v125_web_catalog.json" (
    echo       Building 20-strategy real-tick catalog...
    python research\lab\phase9\scripts\qn_v124_engine_lab.py --remap-from-v124
)
echo       OK: Real-tick catalog & presets ready.

echo [5/5] Starting Quantum Neon Command Center on %APP_URL% ...
netstat -ano 2>nul | findstr /R /C:":%APP_PORT% .*LISTENING" >nul 2>&1
if not errorlevel 1 (
    echo [WARN] Port %APP_PORT% is already in use. Opening %APP_URL% ...
    start "" "%APP_URL%"
    pause
    exit /b 0
)

start "" /B powershell -NoProfile -WindowStyle Hidden -Command ^
  "$url = '%APP_URL%/api/health'; " ^
  "for ($i = 0; $i -lt 45; $i++) { " ^
  "  Start-Sleep -Milliseconds 600; " ^
  "  try { $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { Start-Process '%APP_URL%'; break } } catch {} " ^
  "}"

call npm run dev
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
    echo [ERROR] Server exited with status code %EXIT_CODE%.
)
pause
exit /b %EXIT_CODE%
