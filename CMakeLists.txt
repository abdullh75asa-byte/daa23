cmake_minimum_required(VERSION 3.24)
project(arya_native C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

include(FetchContent)
FetchContent_Declare(imgui GIT_REPOSITORY https://github.com/ocornut/imgui.git GIT_TAG v1.91.5)
FetchContent_Declare(minhook GIT_REPOSITORY https://github.com/TsudaKageyu/minhook.git GIT_TAG v1.3.4)
FetchContent_MakeAvailable(imgui minhook)

# ------------------------------------------------------------------ payload
add_library(arya SHARED
    dllmain.cpp
    src/hooks/hooks.cpp
    src/core/invoker.cpp
    src/core/triggers.cpp
    src/core/threads.cpp
    src/core/config.cpp
    src/core/auth.cpp
    src/core/overlay.cpp
    src/core/feat_player.cpp
    src/core/feat_misc.cpp
    src/core/feat_vehicle.cpp
    src/core/feat_online.cpp
    src/core/feat_server.cpp
    src/core/feat_wardrobe.cpp
    src/core/feat_esp.cpp
    src/core/feat_settings.cpp
    src/ui/widgets.cpp
    src/ui/menu.cpp
    ${minhook_SOURCE_DIR}/src/buffer.c
    ${minhook_SOURCE_DIR}/src/hook.c
    ${minhook_SOURCE_DIR}/src/trampoline.c
    ${minhook_SOURCE_DIR}/src/hde/hde32.c
    ${minhook_SOURCE_DIR}/src/hde/hde64.c
    ${imgui_SOURCE_DIR}/imgui.cpp
    ${imgui_SOURCE_DIR}/imgui_draw.cpp
    ${imgui_SOURCE_DIR}/imgui_tables.cpp
    ${imgui_SOURCE_DIR}/imgui_widgets.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_dx11.cpp
    ${imgui_SOURCE_DIR}/backends/imgui_impl_win32.cpp)

target_include_directories(arya PRIVATE
    src
    src/core
    src/ui
    src/hooks
    ${imgui_SOURCE_DIR}
    ${imgui_SOURCE_DIR}/backends
    ${minhook_SOURCE_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR})

target_compile_definitions(arya PRIVATE
    _CRT_SECURE_NO_WARNINGS
    UNICODE
    _UNICODE
    IMGUI_DEFINE_MATH_OPERATORS
    MH_STATIC)

target_link_libraries(arya PRIVATE
    d3d11 dxgi d3dcompiler dwmapi winhttp)

set_target_properties(arya PROPERTIES
    PREFIX ""
    OUTPUT_NAME "arya"
    SUFFIX ".dll")

# ------------------------------------------------------------------ launcher (single exe)
add_executable(arya_launcher launcher/main.cpp)

target_compile_definitions(arya_launcher PRIVATE UNICODE _UNICODE)

target_link_libraries(arya_launcher PRIVATE psapi shell32)

target_link_options(arya_launcher PRIVATE
    "/MANIFESTUAC:level='requireAdministrator'")

set_target_properties(arya_launcher PROPERTIES
    OUTPUT_NAME "Arya"
    SUFFIX ".exe")