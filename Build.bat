@echo off
setlocal
cd /d "%~dp0"
where dotnet >nul 2>&1
if errorlevel 1 (
  echo .NET SDK is not in PATH yet. Close CMD and open a new CMD, then run Build.bat again.
  pause
  exit /b 1
)
dotnet publish -c Release -r win-x64 --self-contained true /p:PublishSingleFile=true
if errorlevel 1 (
  echo Build failed.
  pause
  exit /b 1
)
echo.
echo Build complete:
echo %~dp0bin\Release\net8.0-windows\win-x64\publish\LazyLogout.exe
pause


