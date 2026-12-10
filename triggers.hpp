#pragma once
#include "pch.h"

namespace triggers
{
    bool init();                                     // ÙŠÙ‡ÙˆÙƒ lua_pcallk Ù„Ø§Ù„ØªÙ‚Ø§Ø· lua_State
    bool run(const std::string& lua);
    bool server_event(const char* name, const std::string& args = "");
}