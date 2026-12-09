@echo off
setlocal
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Flutter SDK was not found in PATH.
  echo Install Flutter 3.11.4 or newer and reopen this window.
  pause
  exit /b 1
)

where cmake >nul 2>nul
if errorlevel 1 (
  echo [ERROR] CMake was not found. Install Visual Studio 2022 Desktop development with C++.
  pause
  exit /b 1
)

where powershell >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Windows PowerShell was not found.
  pause
  exit /b 1
)

echo [1/4] Resolving Flutter packages...
call flutter pub get
if errorlevel 1 goto :failed

echo [2/4] Downloading and verifying Windows native WASM runtime...
powershell -NoProfile -ExecutionPolicy Bypass -File "tools\windows\prefetch_wasm_run.ps1" -Architecture x64
if errorlevel 1 goto :failed

echo [3/4] Building IllustrationHub for Windows x64...
call flutter build windows --release
if errorlevel 1 goto :failed

set BUILD_DIR=build\windows\x64\runner\Release
if not exist "%BUILD_DIR%\IllustrationHub.exe" (
  echo [ERROR] Build output was not found: %BUILD_DIR%\IllustrationHub.exe
  goto :failed
)

echo [4/4] Packaging portable ZIP...
if not exist dist mkdir dist
set STAGE=dist\IllustrationHub-Windows-x64
if exist "%STAGE%" rmdir /s /q "%STAGE%"
mkdir "%STAGE%"
xcopy "%BUILD_DIR%\*" "%STAGE%\" /E /I /H /Y >nul
(
  echo IllustrationHub 1.4.1+24 - Windows x64
  echo.
  echo Run IllustrationHub.exe to start.
  echo Windows 10/11 x64 recommended.
  echo Microsoft Edge WebView2 Runtime is required for embedded browser and Cloudflare verification features.
) > "%STAGE%\使用说明.txt"
if exist "dist\IllustrationHub-1.4.1+24-Windows-x64.zip" del /q "dist\IllustrationHub-1.4.1+24-Windows-x64.zip"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path '%STAGE%\*' -DestinationPath 'dist\IllustrationHub-1.4.1+24-Windows-x64.zip' -Force"
if errorlevel 1 goto :failed

echo.
echo [SUCCESS] dist\IllustrationHub-1.4.1+24-Windows-x64.zip
pause
exit /b 0

:failed
echo.
echo [FAILED] Please read the error above. No successful Windows build is claimed.
pause
exit /b 1
