@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul 2>&1
title AurumQuant — Quantitative Trading Terminal Launcher

cd /d "%~dp0"

set "APP_PORT=%PORT%"
if "%APP_PORT%"=="" set "APP_PORT=3000"
set "APP_URL=http://localhost:%APP_PORT%"

echo ============================================================================
echo   AurumQuant — Trading Knowledge Codex ^& Pine Script Terminal
echo   One-Click Dependency Check ^& Quick Launcher
echo ============================================================================
echo.

:: ---------------------------------------------------------------------------
:: 1. Verify Node.js installation and version (>= 18)
:: ---------------------------------------------------------------------------
echo [1/5] Checking Node.js runtime...
where node >nul 2>&1
if errorlevel 1 (
    echo.
    echo [ERROR] Node.js was not found in your system PATH.
    echo         Please install Node.js LTS ^(v20 or v22+^) from:
    echo         https://nodejs.org/
    echo.
    echo         After installation, close and re-run this script.
    echo.
    pause
    exit /b 1
)

for /f "tokens=1 delims=." %%v in ('node -v') do set "NODE_MAJOR=%%v"
set "NODE_MAJOR=%NODE_MAJOR:v=%"
for /f "delims=" %%v in ('node -v') do set "NODE_FULL=%%v"

if %NODE_MAJOR% LSS 18 (
    echo.
    echo [ERROR] Detected Node.js %NODE_FULL%, but AurumQuant requires Node.js v18+.
    echo         Please upgrade to Node.js LTS ^(v20 or v22+^) from https://nodejs.org/
    echo.
    pause
    exit /b 1
)
echo       OK: Node.js %NODE_FULL% detected.

:: ---------------------------------------------------------------------------
:: 2. Verify npm availability
:: ---------------------------------------------------------------------------
echo [2/5] Checking package manager ^(npm^)...
where npm >nul 2>&1
if errorlevel 1 (
    echo.
    echo [ERROR] npm was not found in your system PATH.
    echo         Reinstall Node.js LTS from https://nodejs.org/ with npm included.
    echo.
    pause
    exit /b 1
)
for /f "delims=" %%v in ('npm -v') do set "NPM_VER=%%v"
echo       OK: npm v%NPM_VER% detected.

:: ---------------------------------------------------------------------------
:: 3. Check & install required libraries if missing or incomplete
:: ---------------------------------------------------------------------------
echo [3/5] Checking project dependencies ^(node_modules^)...
set "NEED_INSTALL=0"

if not exist "node_modules" set "NEED_INSTALL=1"
if not exist "node_modules\.bin\tsx.cmd" set "NEED_INSTALL=1"
if not exist "node_modules\vite\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\express\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\lightweight-charts\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\@nullarch\resin\package.json" set "NEED_INSTALL=1"
if not exist "node_modules\pinets\package.json" set "NEED_INSTALL=1"

if "%NEED_INSTALL%"=="1" (
    echo       Missing or incomplete dependencies detected.
    echo       Running "npm install" — please wait...
    echo.
    call npm install
    if errorlevel 1 (
        echo.
        echo [ERROR] "npm install" failed. Please check your internet connection
        echo         or inspect the npm error log above.
        echo.
        pause
        exit /b 1
    )
    echo.
    echo       OK: All dependencies installed successfully.
) else (
    echo       OK: All core dependencies are already installed.
)

:: ---------------------------------------------------------------------------
:: 4. Ensure .env configuration exists (optional keys; live feeds need none)
:: ---------------------------------------------------------------------------
echo [4/5] Checking environment configuration...
if not exist ".env" (
    if exist ".env.example" (
        copy /Y ".env.example" ".env" >nul
        echo       Created ".env" from ".env.example" ^(no API key required for live feeds^).
    ) else (
        echo       No .env file found; continuing with built-in defaults.
    )
) else (
    echo       OK: ".env" file found.
)

:: ---------------------------------------------------------------------------
:: 5. Check port availability & launch AurumQuant server
:: ---------------------------------------------------------------------------
echo [5/5] Starting AurumQuant on %APP_URL% ...
netstat -ano 2>nul | findstr /R /C:":%APP_PORT% .*LISTENING" >nul 2>&1
if not errorlevel 1 (
    echo.
    echo [WARN] Port %APP_PORT% appears to be in use already.
    echo        If AurumQuant is already running, opening %APP_URL% in your browser...
    start "" "%APP_URL%"
    echo        To run on another port, set PORT=3001 before running run.bat.
    echo.
    pause
    exit /b 0
)

echo.
echo ============================================================================
echo   Server URL : %APP_URL%
echo   Press Ctrl+C in this window to stop AurumQuant cleanly.
echo ============================================================================
echo.

:: Open default browser automatically once the local server responds
start "" /B powershell -NoProfile -WindowStyle Hidden -Command ^
  "$url = '%APP_URL%/api/market/instruments'; " ^
  "for ($i = 0; $i -lt 45; $i++) { " ^
  "  Start-Sleep -Milliseconds 600; " ^
  "  try { $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { Start-Process '%APP_URL%'; break } } catch {} " ^
  "}"

call npm run dev
set "EXIT_CODE=%ERRORLEVEL%"

echo.
if not "%EXIT_CODE%"=="0" (
    echo [ERROR] AurumQuant exited with status code %EXIT_CODE%.
) else (
    echo AurumQuant server stopped.
)
pause
exit /b %EXIT_CODE%
