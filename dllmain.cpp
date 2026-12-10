#include "src/pch.h"
#include "src/hooks/hooks.hpp"
#include "src/core/invoker.hpp"
#include "src/core/triggers.hpp"
#include "src/core/features.hpp"
#include "src/core/config.hpp"
#include "src/core/auth.hpp"

static DWORD WINAPI bootstrap(LPVOID param)
{
    const auto mod = static_cast<HMODULE>(param);

    while (!GetModuleHandleW(L"citizen-scripting-core.dll")) Sleep(500);

    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(mod, path, MAX_PATH);
    const std::filesystem::path natives = std::filesystem::path(path).parent_path() / "natives";

    auth::load_key();

    if (!invoker::init(natives)) return 1;
    triggers::init();
    config::load();

    if (!hooks::init()) return 1;

    std::thread(feat::tick).detach();
    return 0;
}

BOOL APIENTRY DllMain(HMODULE mod, DWORD reason, LPVOID)
{
    if (reason == DLL_PROCESS_ATTACH)
    {
        DisableThreadLibraryCalls(mod);
        CloseHandle(CreateThread(nullptr, 0, bootstrap, mod, 0, nullptr));
    }
    return TRUE;
}