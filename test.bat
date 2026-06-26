@echo off
setlocal enabledelayedexpansion

cd /d "%~dp0"

echo ==========================================
echo   WPS ^> DOCX Converter - Test Script
echo ==========================================

:: ---- 1. Build ----
echo.
echo [1/5] Building Docker image...
docker compose build
if %errorlevel% neq 0 ( echo FAILED: build & exit /b 1 )

:: ---- 2. Start ----
echo.
echo [2/5] Starting container...
docker compose up -d
if %errorlevel% neq 0 ( echo FAILED: start & exit /b 1 )

:: ---- 3. Wait for service ----
echo.
echo [3/5] Waiting for service ready...
for /l %%i in (1,1,30) do (
    docker compose exec wps2docx curl -sf http://localhost:8000/health >nul 2>&1
    if !errorlevel! equ 0 (
        echo       Service ready after %%i seconds
        goto :ready
    )
    timeout /t 1 /nobreak >nul
)
echo FAILED: service timeout
docker compose logs
exit /b 1

:ready

:: ---- 4. Get host port ----
echo.
echo [4/5] Getting host port...
for /f "tokens=2 delims=:" %%a in ('docker compose port wps2docx 8000 2^>nul') do set HOST_PORT=%%a
set HOST_PORT=!HOST_PORT: =!
if "!HOST_PORT!"=="" set HOST_PORT=8000
echo       Host port: !HOST_PORT!

:: ---- 5. Convert ----
echo.
echo [5/5] Converting WPSTEST.wps...
echo.

curl -s -o output.docx -w %%{http_code} -X POST -F "file=@WPSTEST.wps" http://localhost:!HOST_PORT!/convert > .http_code.tmp
set /p HTTP_CODE=<.http_code.tmp
del .http_code.tmp

if "!HTTP_CODE!"=="200" (
    for %%i in (output.docx) do set OUT_SIZE=%%~zi
    echo       HTTP !HTTP_CODE! - SUCCESS
    echo       Output: output.docx (!OUT_SIZE! bytes)
    echo.
    echo ==========================================
    echo   TEST PASSED
    echo ==========================================
    echo.
    echo Test other files:
    echo   curl -X POST -F "file=@your-file.wps" http://localhost:!HOST_PORT!/convert -o result.docx
) else (
    echo       HTTP !HTTP_CODE!
    type output.docx 2>nul
    echo.
    echo   TEST FAILED
    exit /b 1
)
