@echo off
rem Builds the XDTools programs (.exe) from source.
rem
rem   build.bat                 build every app, then the launcher
rem   build.bat xdslides        build only the named app(s), e.g.  build.bat xdphoto xdfilm
rem   build.bat launcher        build only the launcher
rem   build.bat installers      make a setup installer (.msi) for every built program
rem   build.bat installers xdphoto xdtools-launcher     only for the named ones
rem
rem Several apps are built at the same time: 2 on a PC with 24-47 GB of memory, 3 with more.
rem To choose yourself:   set XDTOOLS_JOBS=3   and then run build.bat
rem
rem Finished programs are copied to  dist\<app>\<app>.exe
rem Installers are written to        dist\packages\<app>-<version>-windows-x64.msi
rem Build logs are written to        dist\logs\<app>.log
rem Needs the Rust toolchain (cargo) and the Visual Studio C++ build tools; installers need the .NET SDK.

setlocal
cd /d "%~dp0"

where cargo >nul 2>nul
if errorlevel 1 (
    echo cargo was not found. Install Rust from https://rustup.rs and run this again.
    exit /b 1
)

if /i "%~1"=="launcher" goto launcher
if /i "%~1"=="installers" goto installers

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
cargo build --release -p xdtools-launcher -p xdtools-launcher-helper > "..\dist\logs\xdtools-launcher.log" 2>&1
set "CODE=%errorlevel%"
popd
if not "%CODE%"=="0" (
    echo xdtools-launcher  FAILED  - see dist\logs\xdtools-launcher.log
    goto done
)
if not exist "dist\xdtools-launcher" mkdir "dist\xdtools-launcher"
copy /y "%CARGO_TARGET_DIR%\release\xdtools-launcher.exe" "dist\xdtools-launcher\" >nul
copy /y "%CARGO_TARGET_DIR%\release\xdtools-launcher-helper.exe" "dist\xdtools-launcher\" >nul
echo xdtools-launcher  OK
rem A full build also makes the installers; "build.bat launcher" stops here.
if not "%~1"=="" goto done

:installers
echo.
echo Making the installers...
set "ONLY=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$only = @($env:ONLY -split ' ' | Where-Object { $_ } | Select-Object -Skip 1); & '%~dp0tools\make-installers.ps1' -Only $only | Out-Null"
if errorlevel 1 (
    echo installers  FAILED
    goto done
)

:done
echo.
echo Programs are in "%~dp0dist"
endlocal
