// GMod MCP: a binary module built while the game runs (tools/gmod_mcp/mcp_modules.py; see mcp_modules.py.md).
//
// The build defines GMOD_MCP_MODULE_NAME (the module's base name, also the global table it fills) and
// GMOD_MCP_BUILD (the build's number) in a forced header, compiles this file with MSVC against the Lua interface
// headers in third_party/gmod/include (garrysmod_common a854f237, BSD-3-Clause) and copies it to garrysmod/lua/bin as
// gmcl_ or gmsv_<name>_b<build>_win64.dll. Each build gets a fresh file name, because a loaded module stays loaded
// until its Lua state closes; each build fills the same global table, so Lua keeps calling <name>.<Function>().
//
// An agent's own source keeps this shape: GMOD_MODULE_OPEN fills the table, GMOD_MODULE_CLOSE frees what it made.
#include "GarrysMod/Lua/Interface.h"

#include <string>

#ifndef GMOD_MCP_MODULE_NAME
#define GMOD_MCP_MODULE_NAME "live"
#endif
#ifndef GMOD_MCP_BUILD
#define GMOD_MCP_BUILD 0
#endif

using namespace GarrysMod::Lua;

// <name>.Build(): which build is answering.
LUA_FUNCTION(Build)
{
    LUA->PushNumber(GMOD_MCP_BUILD);
    return 1;
}

// <name>.Hello(who): a greeting from native code.
LUA_FUNCTION(Hello)
{
    const char* who = LUA->CheckString(1);
    const std::string text = std::string("hello, ") + who + ", from " GMOD_MCP_MODULE_NAME " build " +
                             std::to_string(GMOD_MCP_BUILD);
    LUA->PushString(text.c_str());
    return 1;
}

// <name>.Sum(a, b, ...): numbers added in native code.
LUA_FUNCTION(Sum)
{
    double total = 0;
    const int count = LUA->Top();
    for (int index = 1; index <= count; ++index)
        total += LUA->CheckNumber(index);
    LUA->PushNumber(total);
    return 1;
}

GMOD_MODULE_OPEN()
{
    LUA->PushSpecial(SPECIAL_GLOB);
    LUA->CreateTable();
    LUA->PushCFunction(Build);
    LUA->SetField(-2, "Build");
    LUA->PushCFunction(Hello);
    LUA->SetField(-2, "Hello");
    LUA->PushCFunction(Sum);
    LUA->SetField(-2, "Sum");
    LUA->SetField(-2, GMOD_MCP_MODULE_NAME);
    LUA->Pop();
    return 0;
}

GMOD_MODULE_CLOSE()
{
    return 0;
}
