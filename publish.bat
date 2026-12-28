@echo off
rem Uploads the built XDTools programs to your GitHub and connects them to the launcher.
rem
rem   publish.bat                 package and upload everything in dist\
rem   publish.bat xdphoto xdfilm  only these apps
rem   publish.bat installers      upload the setup installers (run  build.bat installers  first)
rem   publish.bat /package        make the zips, the installers and the catalog, upload nothing
rem
rem Run build.bat first. You must be signed in:  gh auth login
setlocal
cd /d "%~dp0"
if /i "%~1"=="installers" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\publish-installers.ps1"
) else if /i "%~1"=="/package" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\publish.ps1" -PackageOnly
) else if "%~1"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\publish.ps1"
) else (
    set "ONLY=%*"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0tools\publish.ps1' -Only ($env:ONLY -split ' ')"
)
if errorlevel 1 echo publish FAILED
endlocal
