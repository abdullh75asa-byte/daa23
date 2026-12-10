@echo off
setlocal
cd /d "%~dp0"

echo ==========================================
echo   Arya - clean build (no header rewrite)
echo ==========================================
echo.

echo [1/4] cmake configure...
cmake -B build -A x64 -DCMAKE_BUILD_TYPE=Release
if errorlevel 1 goto :fail

echo [2/4] removing old launcher exe...
if exist "build\Release\Arya.exe" del /q "build\Release\Arya.exe"

echo [3/4] compiling...
cmake --build build --config Release --parallel
if errorlevel 1 goto :fail

echo [4/4] embedding payload...
if not exist "build\Release\arya.dll" (
    echo [!] arya.dll missing
    goto :fail
)
if not exist "build\Release\Arya.exe" (
    echo [!] Arya.exe missing
    goto :fail
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0embed_payload.ps1" -exe "%~dp0build\Release\Arya.exe" -dll "%~dp0build\Release\arya.dll"
if errorlevel 1 goto :fail

echo.
echo ==========================================
echo   BUILD OK
echo   output: build\Release\Arya.exe
echo ==========================================
start "" "%~dp0build\Release"
pause
exit /b 0

:fail
echo.
echo BUILD FAILED
pause
exit /b 1