#pragma once
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d11.h>
#include <dxgi.h>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>
#include <unordered_map>
#include <mutex>
#include <thread>
#include <atomic>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cctype>
#include <iterator>
#include <type_traits>
#include "imgui.h"
#include "imgui_impl_dx11.h"
#include "imgui_impl_win32.h"
using namespace std::chrono_literals;

#ifndef ARYA_VEC3_DEFINED
#define ARYA_VEC3_DEFINED
struct Vec3 { float x, y, z; };
#endif

inline float minf(float a, float b) { return a < b ? a : b; }
inline float maxf(float a, float b) { return a > b ? a : b; }

class NativeContext
{
public:
    void* m_return = nullptr;
    uint32_t m_argCount = 0;
    void* m_args = nullptr;
    uint32_t m_dataCount = 0;
    alignas(16) uint8_t m_vectorData[0xB0]{};
    uint64_t m_argBuf[40]{};
    uint64_t m_retBuf[16]{};
    NativeContext() { m_return = m_retBuf; m_args = m_argBuf; }
    template <typename T> void push(T value) { m_argBuf[m_argCount++] = *reinterpret_cast<uint64_t*>(&value); }
    template <typename T> T result(size_t idx = 0) const { return *reinterpret_cast<const T*>(&m_retBuf[idx]); }
};

namespace invoker
{
    inline void (*g_invoke)(uint64_t, NativeContext*) = nullptr;
    inline void (*g_setVectorResults)(NativeContext*) = nullptr;
    inline std::unordered_map<std::string, uint64_t> g_db;
    inline std::mutex g_dbMutex;

    bool init(const std::filesystem::path& nativesDir);
    uint64_t hash(const char* name);
    void load_database(const std::filesystem::path& dir);
    bool screen_from_world(const Vec3& world, ImVec2& out);

    template <typename R = void, typename... A>
    R call(uint64_t h, A... args)
    {
        if (g_invoke == nullptr || h == 0) return R{};
        NativeContext ctx;
        (ctx.push(args), ...);
        std::reverse(ctx.m_argBuf, ctx.m_argBuf + ctx.m_argCount);
        g_invoke(h, &ctx);
        if (ctx.m_dataCount && g_setVectorResults) g_setVectorResults(&ctx);
        if constexpr (std::is_void_v<R> == false) return ctx.result<R>();
    }

    template <typename... A>
    Vec3 call_vec3(uint64_t h, A... args)
    {
        if (g_invoke == nullptr || h == 0) return {};
        NativeContext ctx;
        ctx.m_return = ctx.m_vectorData;
        (ctx.push(args), ...);
        std::reverse(ctx.m_argBuf, ctx.m_argBuf + ctx.m_argCount);
        g_invoke(h, &ctx);
        if (ctx.m_dataCount && g_setVectorResults) g_setVectorResults(&ctx);
        return *reinterpret_cast<Vec3*>(ctx.m_vectorData);
    }
}

#define NAT(name, ...)  invoker::call<uint64_t>(invoker::hash(name), __VA_ARGS__)
#define NATV(name, ...) invoker::call<void>(invoker::hash(name), __VA_ARGS__)
#define NATF(name, ...) invoker::call<float>(invoker::hash(name), __VA_ARGS__)
#define NATI(name, ...) invoker::call<int>(invoker::hash(name), __VA_ARGS__)
#define NATB(name, ...) invoker::call<bool>(invoker::hash(name), __VA_ARGS__)
#define NATV3(name, ...) invoker::call_vec3(invoker::hash(name), __VA_ARGS__)

namespace mem
{
    inline uintptr_t base(const wchar_t* module)
    {
        return reinterpret_cast<uintptr_t>(GetModuleHandleW(module));
    }

    inline size_t size_of(uintptr_t module)
    {
        auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(module);
        if (dos == nullptr || dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
        auto* nt = reinterpret_cast<IMAGE_NT_HEADERS*>(module + dos->e_lfanew);
        if (nt == nullptr || nt->Signature != IMAGE_NT_SIGNATURE) return 0;
        return nt->OptionalHeader.SizeOfImage;
    }

    inline uintptr_t scan(uintptr_t module, const char* pattern)
    {
        struct byte { uint8_t v; bool wild; };
        std::vector<byte> sig;
        for (const char* p = pattern; *p; )
        {
            if (*p == '?') { sig.push_back(byte{ 0, true }); ++p; continue; }
            sig.push_back(byte{ static_cast<uint8_t>(std::strtoul(p, const_cast<char**>(&p), 16)), false });
            sig.push_back(({ static_cast<uint8_t>(std::strtoul(p, const_cast<char**>(&p), 16)), false }));
        }
        if (sig.empty()) return 0;

        const auto size = size_of(module);
        const auto* data = reinterpret_cast<const uint8_t*>(module);
        for (size_t i = 0; i + sig.size() <= size; ++i)
        {
            bool ok = true;
            for (size_t j = 0; j < sig.size(); ++j)
                if (sig[j].wild == false && data[i + j] != sig[j].v) { ok = false; break; }
            if (ok) return module + i;
        }
        return 0;
    }

    template <typename T = uintptr_t>
    T scan_rel(uintptr_t module, const char* pattern, int offset)
    {
        const auto at = scan(module, pattern);
        if (at == 0) return 0;
        return reinterpret_cast<T>(at + offset);
    }
}
