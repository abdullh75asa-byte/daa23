@echo off
setlocal enabledelayedexpansion
title Arya Native - Build
cd /d "%~dp0"

call :pick_log

call :log "=================================================="
call :log " Arya Native - Release Build"
call :log " %DATE% %TIME%"
call :log "=================================================="

echo ==================================================
echo   Arya Native  ^|  Release Build
echo ==================================================
echo.

net session >nul 2>&1
if errorlevel 1 (
    echo [!] Not running as administrator - automatic tool install may fail.
    echo.
)

rem ---------------- preflight ----------------
echo [0/4] Checking layout...
call :arrange
call :write_headers

set "MISSING=0"
for %%f in (
    CMakeLists.txt dllmain.cpp launcher\main.cpp src\pch.h
    src\hooks\hooks.cpp src\hooks\hooks.hpp
    src\core\invoker.cpp src\core\invoker.hpp src\core\triggers.cpp src\core\triggers.hpp
    src\core\threads.cpp src\core\config.cpp src\core\config.hpp src\core\auth.cpp
    src\core\auth.hpp src\core\overlay.cpp src\core\overlay.hpp src\core\state.hpp
    src\core\features.hpp src\core\memory.hpp
    src\core\feat_player.cpp src\core\feat_misc.cpp src\core\feat_vehicle.cpp
    src\core\feat_online.cpp src\core\feat_server.cpp src\core\feat_wardrobe.cpp
    src\core\feat_esp.cpp src\core\feat_settings.cpp
    src\ui\widgets.cpp src\ui\widgets.hpp src\ui\menu.cpp src\ui\menu.hpp src\ui\theme.hpp
) do if not exist "%%f" (
    echo   MISSING: %%f
    set "MISSING=1"
)

if "%MISSING%"=="1" (
    echo.
    echo   --- files in this folder ---
    dir /b
    echo   ---------------------------
    echo.
    call :log "[x] sources missing"
    goto fail
)

rem ---------------- locate toolchain ----------------
echo.
echo [1/4] Checking toolchain...

call :find_cmake
if not defined CMAKE (
    call :log "[!] CMake not found"
    call :try_install_cmake
    call :find_cmake
)
if not defined CMAKE goto fail

call :find_git
if not defined GIT (
    call :log "[!] Git not found"
    call :try_install_git
    call :find_git
)
if not defined GIT goto fail

call :find_msvc
if not defined VSDIR (
    where cl >nul 2>&1
    if errorlevel 1 (
        call :log "[!] No MSVC toolchain"
        call :try_install_msvc
        call :find_msvc
    )
)
call :find_msvc
if not defined VSDIR (
    where cl >nul 2>&1
    if errorlevel 1 (
        call :log "[x] MSVC still missing"
        goto fail
    )
)

call :log "[i] cmake: %CMAKE%"
call :log "[i] vsdir: %VSDIR%"

rem ---------------- configure ----------------
echo [2/4] Configuring...
call :run "%CMAKE%" -B build -A x64 -DCMAKE_BUILD_TYPE=Release
if errorlevel 1 (
    call :log "[x] configure failed"
    goto fail
)

if not exist "build\CMakeCache.txt" (
    call :log "[x] configure produced no cache"
    goto fail
)

rem ---------------- build ----------------
echo [3/4] Compiling Release...
call :run "%CMAKE%" --build build --config Release --parallel
if errorlevel 1 (
    call :log "[x] compile failed"
    goto fail
)

rem ---------------- stage ----------------
echo [4/4] Staging output...

if not exist "dist" mkdir "dist"

set "DLL="
set "OK=0"
if exist "build\Release\arya.dll" (
    set "DLL=build\Release\arya.dll"
    set "OK=1"
) else if exist "build\arya.dll" (
    set "DLL=build\arya.dll"
    set "OK=1"
)
if "%OK%"=="0" (
    call :log "[x] build finished but arya.dll was not produced"
    goto fail
)

if exist "build\Release\Arya.exe" (
    copy /y "build\Release\Arya.exe" "dist\Arya.exe" >nul
) else if exist "build\Arya.exe" (
    copy /y "build\Arya.exe" "dist\Arya.exe" >nul
) else (
    call :log "[x] Arya.exe was not produced"
    goto fail
)

set "DLLSIZE=0"
for %%A in ("%DLL%") do set "DLLSIZE=%%~zA"
if "%DLLSIZE%"=="0" (
    call :log "[x] could not read arya.dll size"
    goto fail
)

> "dist\mark.txt" echo.
>>"dist\mark.txt" echo ARYAPAYLOAD
> "dist\size.txt" echo !DLLSIZE!

copy /b "dist\Arya.exe" + "dist\mark.txt" + "dist\size.txt" + "%DLL%" "dist\Arya_final.exe" >nul
if errorlevel 1 (
    call :log "[x] payload append failed"
    goto fail
)
move /y "dist\Arya_final.exe" "dist\Arya.exe" >nul
del /q "dist\mark.txt" "dist\size.txt" 2>nul

if not exist "dist\Arya.exe" (
    call :log "[x] final exe missing"
    goto fail
)

call :log "[ok] ready: dist\Arya.exe (payload %DLLSIZE% bytes)"
call :trim_log

echo.
echo ==================================================
echo   BUILD OK   -^>   dist\Arya.exe
echo.
echo   1. open FiveM and join the server
echo   2. run dist\Arya.exe as administrator
echo   3. press INSERT in game
echo.
echo ==================================================
echo.
pause
exit /b 0

rem =================== helpers ===================

:arrange
for %%d in (src\core src\hooks src\ui launcher) do if not exist "%%d" mkdir "%%d"

for %%f in (hooks.cpp hooks.hpp) do (
    if exist "%%f" if not exist "src\hooks\%%f" move /y "%%f" "src\hooks\%%f" >nul
)
for %%f in (invoker.cpp invoker.hpp triggers.cpp triggers.hpp threads.cpp config.cpp config.hpp auth.cpp auth.hpp overlay.cpp overlay.hpp state.hpp features.hpp memory.hpp feat_player.cpp feat_misc.cpp feat_vehicle.cpp feat_online.cpp feat_server.cpp feat_wardrobe.cpp feat_esp.cpp feat_settings.cpp) do (
    if exist "%%f" if not exist "src\core\%%f" move /y "%%f" "src\core\%%f" >nul
)
for %%f in (widgets.cpp widgets.hpp menu.cpp menu.hpp theme.hpp) do (
    if exist "%%f" if not exist "src\ui\%%f" move /y "%%f" "src\ui\%%f" >nul
)
if exist "main.cpp" if not exist "launcher\main.cpp" move /y "main.cpp" "launcher\main.cpp" >nul
if exist "pch.h" if not exist "src\pch.h" move /y "pch.h" "src\pch.h" >nul
exit /b 0

:write_headers
setlocal disabledelayedexpansion
(
echo #pragma once
echo #define WIN32_LEAN_AND_MEAN
echo #define NOMINMAX
echo #include ^<windows.h^>
echo #include ^<d3d11.h^>
echo #include ^<dxgi.h^>
echo #include ^<filesystem^>
echo #include ^<fstream^>
echo #include ^<string^>
echo #include ^<vector^>
echo #include ^<unordered_map^>
echo #include ^<mutex^>
echo #include ^<thread^>
echo #include ^<atomic^>
echo #include ^<algorithm^>
echo #include ^<chrono^>
echo #include ^<cmath^>
echo #include ^<cstdio^>
echo #include ^<cstdint^>
echo #include ^<cstdlib^>
echo #include ^<cctype^>
echo #include ^<iterator^>
echo #include ^<type_traits^>
echo #include "imgui.h"
echo #include "imgui_impl_dx11.h"
echo #include "imgui_impl_win32.h"
echo using namespace std::chrono_literals;
echo.
echo #ifndef ARYA_VEC3_DEFINED
echo #define ARYA_VEC3_DEFINED
echo struct Vec3 { float x, y, z; };
echo #endif
echo.
echo inline float minf^(float a, float b^) { return a ^< b ? a : b; }
echo inline float maxf^(float a, float b^) { return a ^> b ? a : b; }
echo.
echo class NativeContext
echo {
echo public:
echo     void* m_return = nullptr;
echo     uint32_t m_argCount = 0;
echo     void* m_args = nullptr;
echo     uint32_t m_dataCount = 0;
echo     alignas^(16^) uint8_t m_vectorData[0xB0]{};
echo     uint64_t m_argBuf[40]{};
echo     uint64_t m_retBuf[16]{};
echo     NativeContext^(^) { m_return = m_retBuf; m_args = m_argBuf; }
echo     template ^<typename T^> void push^(T value^) { m_argBuf[m_argCount++] = *reinterpret_cast^<uint64_t*^>^(^&value^); }
echo     template ^<typename T^> T result^(size_t idx = 0^) const { return *reinterpret_cast^<const T*^>^(^&m_retBuf[idx]^); }
echo };
echo.
echo namespace invoker
echo {
echo     inline void ^(*g_invoke^)^(uint64_t, NativeContext*^) = nullptr;
echo     inline void ^(*g_setVectorResults^)^(NativeContext*^) = nullptr;
echo     inline std::unordered_map^<std::string, uint64_t^> g_db;
echo     inline std::mutex g_dbMutex;
echo.
echo     bool init^(const std::filesystem::path^& nativesDir^);
echo     uint64_t hash^(const char* name^);
echo     void load_database^(const std::filesystem::path^& dir^);
echo     bool screen_from_world^(const Vec3^& world, ImVec2^& out^);
echo.
echo     template ^<typename R = void, typename... A^>
echo     R call^(uint64_t h, A... args^)
echo     {
echo         if ^(g_invoke == nullptr ^|^| h == 0^) return R{};
echo         NativeContext ctx;
echo         ^(ctx.push^(args^), ...^);
echo         std::reverse^(ctx.m_argBuf, ctx.m_argBuf + ctx.m_argCount^);
echo         g_invoke^(h, ^&ctx^);
echo         if ^(ctx.m_dataCount ^&^& g_setVectorResults^) g_setVectorResults^(^&ctx^);
echo         if constexpr ^(std::is_void_v^<R^> == false^) return ctx.result^<R^>^(^);
echo     }
echo.
echo     template ^<typename... A^>
echo     Vec3 call_vec3^(uint64_t h, A... args^)
echo     {
echo         if ^(g_invoke == nullptr ^|^| h == 0^) return {};
echo         NativeContext ctx;
echo         ctx.m_return = ctx.m_vectorData;
echo         ^(ctx.push^(args^), ...^);
echo         std::reverse^(ctx.m_argBuf, ctx.m_argBuf + ctx.m_argCount^);
echo         g_invoke^(h, ^&ctx^);
echo         if ^(ctx.m_dataCount ^&^& g_setVectorResults^) g_setVectorResults^(^&ctx^);
echo         return *reinterpret_cast^<Vec3*^>^(ctx.m_vectorData^);
echo     }
echo }
echo.
echo #define NAT^(name, ...^)  invoker::call^<uint64_t^>^(invoker::hash^(name^), __VA_ARGS__^)
echo #define NATV^(name, ...^) invoker::call^<void^>^(invoker::hash^(name^), __VA_ARGS__^)
echo #define NATF^(name, ...^) invoker::call^<float^>^(invoker::hash^(name^), __VA_ARGS__^)
echo #define NATI^(name, ...^) invoker::call^<int^>^(invoker::hash^(name^), __VA_ARGS__^)
echo #define NATB^(name, ...^) invoker::call^<bool^>^(invoker::hash^(name^), __VA_ARGS__^)
echo #define NATV3^(name, ...^) invoker::call_vec3^(invoker::hash^(name^), __VA_ARGS__^)
echo.
echo namespace mem
echo {
echo     inline uintptr_t base^(const wchar_t* module^)
echo     {
echo         return reinterpret_cast^<uintptr_t^>^(GetModuleHandleW^(module^)^);
echo     }
echo.
echo     inline size_t size_of^(uintptr_t module^)
echo     {
echo         auto* dos = reinterpret_cast^<IMAGE_DOS_HEADER*^>^(module^);
echo         if ^(dos == nullptr ^|^| dos-^>e_magic != IMAGE_DOS_SIGNATURE^) return 0;
echo         auto* nt = reinterpret_cast^<IMAGE_NT_HEADERS*^>^(module + dos-^>e_lfanew^);
echo         if ^(nt == nullptr ^|^| nt-^>Signature != IMAGE_NT_SIGNATURE^) return 0;
echo         return nt-^>OptionalHeader.SizeOfImage;
echo     }
echo.
echo     inline uintptr_t scan^(uintptr_t module, const char* pattern^)
echo     {
echo         struct byte { uint8_t v; bool wild; };
echo         std::vector^<byte^> sig;
echo         for ^(const char* p = pattern; *p; ^)
echo         {
echo             if ^(*p == '?'^) { sig.push_back^(byte{ 0, true }^); ++p; continue; }
echo             sig.push_back^(byte{ static_cast^<uint8_t^>^(std::strtoul^(p, const_cast^<char**^>^(^&p^), 16^)^), false }^);
echo             sig.push_back^(^({ static_cast^<uint8_t^>^(std::strtoul^(p, const_cast^<char**^>^(^&p^), 16^)^), false }^)^);
echo         }
echo         if ^(sig.empty^(^)^) return 0;
echo.
echo         const auto size = size_of^(module^);
echo         const auto* data = reinterpret_cast^<const uint8_t*^>^(module^);
echo         for ^(size_t i = 0; i + sig.size^(^) ^<= size; ++i^)
echo         {
echo             bool ok = true;
echo             for ^(size_t j = 0; j ^< sig.size^(^); ++j^)
echo                 if ^(sig[j].wild == false ^&^& data[i + j] != sig[j].v^) { ok = false; break; }
echo             if ^(ok^) return module + i;
echo         }
echo         return 0;
echo     }
echo.
echo     template ^<typename T = uintptr_t^>
echo     T scan_rel^(uintptr_t module, const char* pattern, int offset^)
echo     {
echo         const auto at = scan^(module, pattern^);
echo         if ^(at == 0^) return 0;
echo         return reinterpret_cast^<T^>^(at + offset^);
echo     }
echo }
) > "src\pch.h"
echo #pragma once > "src\core\invoker.hpp"
echo #pragma once > "src\core\memory.hpp"
endlocal
call :log "[i] headers written"
exit /b 0

:pick_log
set "LOG=%~dp0build.log"
set /a LOGTRY=0
:pick_log_retry
del /q "%LOG%" 2>nul
if exist "%LOG%" (
    del /q "%LOG%.old" 2>nul
    move /y "%LOG%" "%LOG%.old" >nul 2>&1
    del /q "%LOG%" 2>nul
)
if exist "%LOG%" (
    set /a LOGTRY+=1
    if !LOGTRY! GEQ 6 (
        set "LOG="
        exit /b 0
    )
    set "LOG=%~dp0build_!LOGTRY!.log"
    goto :pick_log_retry
)
exit /b 0

:find_cmake
set "CMAKE="
where cmake >nul 2>&1
if not errorlevel 1 (
    set "CMAKE=cmake"
    exit /b 0
)
for %%p in (
    "%ProgramFiles%\CMake\bin\cmake.exe"
    "%ProgramFiles(x86)%\CMake\bin\cmake.exe"
    "%LOCALAPPDATA%\Programs\CMake\bin\cmake.exe"
) do if exist "%%~p" (
    set "CMAKE=%%~p"
    exit /b 0
)
exit /b 1

:find_git
set "GIT="
where git >nul 2>&1
if not errorlevel 1 (
    set "GIT=git"
    exit /b 0
)
for %%p in (
    "%ProgramFiles%\Git\cmd\git.exe"
    "%ProgramFiles(x86)%\Git\cmd\git.exe"
    "%LOCALAPPDATA%\Programs\Git\cmd\git.exe"
) do if exist "%%~p" (
    set "GIT=%%~p"
    exit /b 0
)
exit /b 1

:find_msvc
set "VSDIR="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" exit /b 1
for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSDIR=%%i"
exit /b 0

:try_install_cmake
where winget >nul 2>&1
if errorlevel 1 exit /b 1
set /p "ANS=     Install CMake via winget? [Y/N] "
if /i not "%ANS%"=="Y" exit /b 1
winget install --id Kitware.CMake -e --accept-source-agreements --accept-package-agreements >>"%LOG%" 2>&1
exit /b 0

:try_install_git
where winget >nul 2>&1
if errorlevel 1 exit /b 1
set /p "ANS2=     Install Git via winget? [Y/N] "
if /i not "%ANS2%"=="Y" exit /b 1
winget install --id Git.Git -e --accept-source-agreements --accept-package-agreements >>"%LOG%" 2>&1
exit /b 0

:try_install_msvc
where winget >nul 2>&1
if errorlevel 1 exit /b 1
set /p "ANS3=     Install VS Build Tools via winget? [Y/N] "
if /i not "%ANS3%"=="Y" exit /b 1
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-source-agreements --accept-package-agreements --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended" >>"%LOG%" 2>&1
exit /b 0

:run
call :log "run: %*"
call %* >>"%LOG%" 2>&1
exit /b %errorlevel%

:log
echo(%~1
if defined LOG >>"%LOG%" 2>nul echo(%~1
exit /b 0

:trim_log
if not defined LOG exit /b 0
for %%A in ("%LOG%") do if %%~zA GTR 2000000 (
    powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 150 | Set-Content -LiteralPath '%LOG%'" >nul 2>&1
)
exit /b 0

:diag
call :log "----------- diagnostics -----------"
call :log "date : %DATE% %TIME%"
call :log "cwd  : %CD%"
call :log "cmake: %CMAKE%"
call :log "vsdir: %VSDIR%"
call :log "arch : %PROCESSOR_ARCHITECTURE%"
call :log "-----------------------------------"
exit /b 0

:fail
echo.
echo [x] Build failed.
call :diag
if defined LOG (
    echo.
    echo ---------- last 40 log lines ----------
    powershell -NoProfile -Command "Get-Content -LiteralPath '%LOG%' -Tail 40"
    start "" notepad "%LOG%"
)
echo.
pause
exit /b 1