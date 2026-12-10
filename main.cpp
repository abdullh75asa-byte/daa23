// Arya - single-file injector
// reads its own exe, unpacks embedded arya.dll into %TEMP%, injects into FiveM
#include <windows.h>
#include <tlhelp32.h>
#include <psapi.h>
#include <shellapi.h>
#include <wctype.h>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <fstream>
#include <filesystem>

#pragma comment(lib, "psapi.lib")
#pragma comment(lib, "shell32.lib")

namespace fs = std::filesystem;

static HANDLE g_con = INVALID_HANDLE_VALUE;

enum : WORD
{
    C_DEF = FOREGROUND_RED | FOREGROUND_GREEN | FOREGROUND_BLUE,
    C_OK = FOREGROUND_GREEN | FOREGROUND_INTENSITY,
    C_WARN = FOREGROUND_RED | FOREGROUND_GREEN | FOREGROUND_INTENSITY,
    C_ERR = FOREGROUND_RED | FOREGROUND_INTENSITY,
    C_DIM = FOREGROUND_INTENSITY,
};

static void say(WORD color, const char* text)
{
    SetConsoleTextAttribute(g_con, color);
    printf("%s\n", text);
    SetConsoleTextAttribute(g_con, C_DEF);
}

static bool is_admin()
{
    BOOL admin = FALSE;
    PSID group = nullptr;
    SID_IDENTIFIER_AUTHORITY nt = { SECURITY_NT_AUTHORITY };

    if (AllocateAndInitializeSid(&nt, 2, SECURITY_BUILTIN_DOMAIN_RID,
        DOMAIN_ALIAS_RID_ADMINS, 0, 0, 0, 0, 0, 0, &group))
    {
        CheckTokenMembership(nullptr, group, &admin);
        FreeSid(group);
    }
    return admin == TRUE;
}

static bool elevate()
{
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(nullptr, path, MAX_PATH);

    SHELLEXECUTEINFOW sei{};
    sei.cbSize = sizeof sei;
    sei.lpVerb = L"runas";
    sei.lpFile = path;
    sei.nShow = SW_SHOWNORMAL;

    return ShellExecuteExW(&sei) == TRUE;
}

static bool enable_debug_privilege()
{
    HANDLE token = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(),
        TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &token))
        return false;

    TOKEN_PRIVILEGES tp{};
    tp.PrivilegeCount = 1;
    LookupPrivilegeValueW(nullptr, SE_DEBUG_NAME, &tp.Privileges[0].Luid);
    tp.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;

    const bool ok = AdjustTokenPrivileges(token, FALSE, &tp, sizeof tp, nullptr, nullptr) == TRUE;
    CloseHandle(token);
    return ok && GetLastError() == ERROR_SUCCESS;
}

static bool wildcard(const wchar_t* text, const wchar_t* pattern)
{
    while (*pattern)
    {
        if (*pattern == L'*')
        {
            while (*pattern == L'*') ++pattern;
            if (!*pattern) return true;
            while (*text) { if (wildcard(text, pattern)) return true; ++text; }
            return false;
        }
        if (towlower(*text) != towlower(*pattern)) return false;
        ++text; ++pattern;
    }
    return *text == 0;
}

static const wchar_t* kTargets[] = {
    L"FiveM_b*_GTAProcess.exe",
    L"FiveM.exe",
};

static DWORD find_process()
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;

    PROCESSENTRY32W pe{};
    pe.dwSize = sizeof pe;

    DWORD best = 0;
    for (auto pattern : kTargets)
    {
        if (Process32FirstW(snap, &pe))
        {
            do
            {
                if (wildcard(pe.szExeFile, pattern))
                {
                    best = pe.th32ProcessID;
                    break;
                }
            } while (Process32NextW(snap, &pe));
        }
        if (best) break;
    }

    CloseHandle(snap);
    return best;
}

static bool module_loaded(DWORD pid, const wchar_t* dllName)
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32, pid);
    if (snap == INVALID_HANDLE_VALUE) return false;

    MODULEENTRY32W me{};
    me.dwSize = sizeof me;

    bool found = false;
    if (Module32FirstW(snap, &me))
        do
        {
            if (wildcard(me.szModule, dllName)) { found = true; break; }
        } while (Module32NextW(snap, &me));

    CloseHandle(snap);
    return found;
}

static bool inject(DWORD pid, const std::wstring& dll)
{
    HANDLE proc = OpenProcess(
        PROCESS_CREATE_THREAD | PROCESS_QUERY_INFORMATION |
        PROCESS_VM_OPERATION | PROCESS_VM_WRITE | PROCESS_VM_READ,
        FALSE, pid);

    if (!proc)
    {
        printf("  OpenProcess failed (error %lu)\n", GetLastError());
        return false;
    }

    const size_t bytes = (dll.size() + 1) * sizeof(wchar_t);

    void* remote = VirtualAllocEx(proc, nullptr, bytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!remote)
    {
        printf("  VirtualAllocEx failed (error %lu)\n", GetLastError());
        CloseHandle(proc);
        return false;
    }

    if (!WriteProcessMemory(proc, remote, dll.c_str(), bytes, nullptr))
    {
        printf("  WriteProcessMemory failed (error %lu)\n", GetLastError());
        VirtualFreeEx(proc, remote, 0, MEM_RELEASE);
        CloseHandle(proc);
        return false;
    }

    const auto loadLib = reinterpret_cast<LPTHREAD_START_ROUTINE>(
        GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "LoadLibraryW"));

    HANDLE thread = CreateRemoteThread(proc, nullptr, 0, loadLib, remote, 0, nullptr);
    if (!thread)
    {
        printf("  CreateRemoteThread failed (error %lu)\n", GetLastError());
        VirtualFreeEx(proc, remote, 0, MEM_RELEASE);
        CloseHandle(proc);
        return false;
    }

    WaitForSingleObject(thread, 15000);

    DWORD exitCode = 0;
    GetExitCodeThread(thread, &exitCode);

    CloseHandle(thread);
    VirtualFreeEx(proc, remote, 0, MEM_RELEASE);
    CloseHandle(proc);

    return exitCode != 0;
}

// ------------------------------------------------------------- payload
static const char kMark[] = "\r\nARYAPAYLOAD\r\n";
static constexpr size_t kMarkLen = sizeof(kMark) - 1;

static bool read_self(std::vector<uint8_t>& out)
{
    wchar_t path[MAX_PATH * 2]{};
    if (!GetModuleFileNameW(nullptr, path, MAX_PATH * 2)) return false;

    HANDLE f = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;

    LARGE_INTEGER sz{};
    if (!GetFileSizeEx(f, &sz) || sz.QuadPart <= 0 || sz.QuadPart > (96ll << 20))
    {
        CloseHandle(f);
        return false;
    }

    out.resize((size_t)sz.QuadPart);
    DWORD read = 0;
    const bool ok = ReadFile(f, out.data(), (DWORD)out.size(), &read, nullptr) && read == out.size();
    CloseHandle(f);
    return ok;
}

static bool extract_payload(const std::vector<uint8_t>& exe, fs::path& dllPath)
{
    if (exe.size() < kMarkLen + 2) return false;

    const size_t lim = exe.size() - kMarkLen;
    const size_t floor = lim > (2u << 20) ? lim - (2u << 20) : 0;

    size_t pos = SIZE_MAX;
    for (size_t i = lim + 1; i-- > floor;)
        if (memcmp(exe.data() + i, kMark, kMarkLen) == 0) { pos = i; break; }
    if (pos == SIZE_MAX) return false;

    size_t p = pos + kMarkLen;

    uint64_t dllSize = 0;
    size_t digits = 0;
    while (p < exe.size() && exe[p] >= '0' && exe[p] <= '9' && digits < 20)
    {
        dllSize = dllSize * 10 + (exe[p] - '0');
        ++p;
        ++digits;
    }
    if (!dllSize || p + dllSize > exe.size()) return false;

    std::error_code ec;
    const fs::path dir = fs::temp_directory_path() / ("arya_" + std::to_string(GetTickCount64()));
    fs::create_directories(dir, ec);
    if (ec) return false;

    dllPath = dir / "arya.dll";
    std::ofstream f(dllPath, std::ios::binary);
    f.write(reinterpret_cast<const char*>(exe.data() + p), static_cast<std::streamsize>(dllSize));
    return static_cast<bool>(f);
}

int main()
{
    g_con = GetStdHandle(STD_OUTPUT_HANDLE);
    SetConsoleTitleW(L"Arya");

    printf("\n");
    say(C_DEF, "  ==========================================");
    say(C_DEF, "    Arya Native - Single File Loader");
    say(C_DEF, "  ==========================================");
    printf("\n");

    if (!is_admin())
    {
        say(C_WARN, "  Elevation required - relaunching as administrator...");
        if (!elevate())
            say(C_ERR, "  Elevation cancelled. Run this file as administrator.");
        else
            Sleep(400);
        return 0;
    }

    if (!enable_debug_privilege())
        say(C_DIM, "  note: SeDebugPrivilege not enabled (may still work)");

    std::vector<uint8_t> self;
    if (!read_self(self))
    {
        say(C_ERR, "  could not read own executable.");
        printf("\n  press enter to exit...");
        getchar();
        return 1;
    }

    fs::path dll;
    if (!extract_payload(self, dll))
    {
        say(C_ERR, "  no embedded payload found (rebuild with build.bat).");
        printf("\n  press enter to exit...");
        getchar();
        return 1;
    }

    say(C_DIM, "  payload unpacked");
    say(C_DIM, "  waiting for FiveM... (start the game if it is closed)");

    DWORD pid = 0;
    for (int i = 0; i < 240 && !pid; ++i)
    {
        pid = find_process();
        if (!pid)
        {
            if (i % 10 == 0) printf("  ... searching (%ds)\n", i / 2);
            Sleep(500);
        }
    }

    if (!pid)
    {
        say(C_ERR, "  FiveM process not found after 120 seconds.");
        printf("\n  press enter to exit...");
        getchar();
        return 1;
    }

    printf("\n");
    say(C_OK, "  process found");
    printf("  pid: %lu\n", pid);

    Sleep(1500);

    if (module_loaded(pid, L"arya.dll"))
        say(C_WARN, "  arya.dll is already loaded - reinjecting anyway");

    say(C_DIM, "  injecting...");

    if (!inject(pid, dll.wstring()))
    {
        say(C_ERR, "  injection failed.");
        printf("\n  press enter to exit...");
        getchar();
        return 1;
    }

    Sleep(800);

    if (module_loaded(pid, L"arya.dll"))
        say(C_OK, "  injected successfully - press INSERT in game");
    else
        say(C_WARN, "  thread returned but module not listed yet - check in game");

    printf("\n  payload dir: %s\n", dll.parent_path().string().c_str());
    printf("  press enter to close...");
    getchar();
    return 0;
}