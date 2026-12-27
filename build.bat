@echo off
rem Builds the XDTools programs (.exe) from source.
rem
rem   build.bat                 build every app, then the launcher
rem   build.bat xdslides        build only the named app(s), e.g.  build.bat xdphoto xdfilm
rem   build.bat launcher        build only the launcher
rem
rem Finished programs are copied to  dist\<app>\<app>.exe
rem Build logs are written to        dist\logs\<app>.log
rem Needs the Rust toolchain (cargo) and the Visual Studio C++ build tools.

setlocal
cd /d "%~dp0"

where cargo >nul 2>nul
if errorlevel 1 (
    echo cargo was not found. Install Rust from https://rustup.rs and run this again.
    exit /b 1
)

if /i "%~1"=="launcher" goto launcher

if "%~1"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build-apps.ps1"
) else (
    set "ONLY=%*"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0tools\build-apps.ps1' -Only ($env:ONLY -split ' ')"
    goto done
)

:launcher
echo.
echo Building the launcher...
set "CARGO_TARGET_DIR=%USERPROFILE%\.xdtools\target\launcher"
set "CARGO_PROFILE_RELEASE_LTO=off"
set "CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16"
if not exist "dist\logs" mkdir "dist\logs"
pushd launcher
cargo build --release -p xdtools-launcher > "..\dist\logs\xdtools-launcher.log" 2>&1
set "CODE=%errorlevel%"
popd
if not "%CODE%"=="0" (
    echo xdtools-launcher  FAILED  - see dist\logs\xdtools-launcher.log
    goto done
)
if not exist "dist\xdtools-launcher" mkdir "dist\xdtools-launcher"
copy /y "%CARGO_TARGET_DIR%\release\xdtools-launcher.exe" "dist\xdtools-launcher\" >nul
echo xdtools-launcher  OK

:done
echo.
echo Programs are in "%~dp0dist"
endlocal
