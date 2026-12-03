// SPDX-License-Identifier: GPL-2.0-only
// Only the synthetic host links this file. A wrong virtual call terminates the case.
#include <Windows.h>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

extern "C" void* ContextX(void*);
extern "C" void* ContextClassic(void*);
extern "C" void* ImmediateQueue(void*);
namespace {
using Slot = const void*;
template<size_t N> struct Object {
    std::array<Slot,N> methods{};
    Slot* table = methods.data();
    void* self() { return &table; }
};
Object<234> context;
Object<16> commandLine;
Object<48> cvars;
Object<112> engine;
Object<10> channel, luaShared;
Object<32> varMethods;
alignas(16) std::array<unsigned char,160> variable{};
bool classic, flag, local, cheats, validContext = true, failMesh = false;
int flagCalls, directoryCalls, creates, destroys, meshes, retired;
void* clientLua;
[[noreturn]] void Wrong() { ExitProcess(53); }
void* Nothing() { return nullptr; }
void Noop() {}
int One() { return 1; }
int FindParm(void*, const char* name) {
    if (std::strcmp(name,"-insecure")) Wrong();
    ++flagCalls; return flag ? 2 : 0;
}
void* FindVar(void*,const char* name) { return !std::strcmp(name,"sv_cheats") ? variable.data() : nullptr; }
int GetInt() { return cheats ? 1 : 0; }
bool Connected() { return true; }
bool Loopback() { return local; }
bool NoDemo() { return false; }
void* Channel() { return channel.self(); }
void Screen(void*,int& width,int& height) { width=800; height=600; }
const char* Map() {
    static const std::string diagnostic = std::string(1, 'Q') + ":/fixture/map.bsp";
    return diagnostic.c_str();
}
const char* Directory() { ++directoryCalls; return "fixture-installation"; }
void* Realm(void*,unsigned char realm) { return realm == 0 ? clientLua : nullptr; }
int MakeMaterial(const void*,void** handle) { ++creates; *handle=&creates; return 0; }
int DropMaterial(void*) { ++destroys; return 0; }
int MakeMesh(const void*,void** handle) { if (failMesh) return 1; ++meshes; *handle=&meshes; return 0; }
int DropMesh(void*) { ++retired; return 0; }
template<size_t N> void Clear(Object<N>& o) { o.methods.fill(reinterpret_cast<Slot>(&Wrong)); }
}

extern "C" {
void* FixtureTlsGet() { return validContext ? context.self() : nullptr; }
void FixtureTlsSet() { Wrong(); }
__declspec(dllexport) void ConfigureOptional(bool isClassic,void* lua) {
    classic=isClassic; clientLua=lua;
    Clear(commandLine); Clear(cvars); Clear(engine); Clear(channel); Clear(luaShared); Clear(context); Clear(varMethods);
    commandLine.methods[classic ? 10 : 11] = reinterpret_cast<Slot>(&FindParm);
    for (int i : {classic?10:14,classic?11:15}) cvars.methods[i]=reinterpret_cast<Slot>(&Nothing);
    for (int i : {classic?12:16,classic?13:17}) cvars.methods[i]=reinterpret_cast<Slot>(&FindVar);
    for (int i : {classic?6:10,classic?7:11}) cvars.methods[i]=reinterpret_cast<Slot>(&Noop);
    varMethods.methods[13]=reinterpret_cast<Slot>(&GetInt);
    auto table=varMethods.table; void* parent=variable.data();
    std::memcpy(variable.data(),&table,sizeof(table)); std::memcpy(variable.data()+56,&parent,sizeof(parent));
    engine.methods[5]=reinterpret_cast<Slot>(&Screen);
    for (int i : {12,21,52}) engine.methods[i]=reinterpret_cast<Slot>(&One);
    for (int i : {26,27}) engine.methods[i]=reinterpret_cast<Slot>(&Connected);
    engine.methods[35]=reinterpret_cast<Slot>(&Directory); engine.methods[51]=reinterpret_cast<Slot>(&Map);
    engine.methods[72]=reinterpret_cast<Slot>(&Channel); engine.methods[76]=reinterpret_cast<Slot>(&NoDemo);
    channel.methods[6]=reinterpret_cast<Slot>(&Loopback); luaShared.methods[6]=reinterpret_cast<Slot>(&Realm);
    context.methods[145]=reinterpret_cast<Slot>(&ImmediateQueue);
}
__declspec(dllexport) void UseNeighbor() {
    // Model the neighboring parameter-count operation. It is executable, and
    // its nonzero answer must never be interpreted as a flag match.
    commandLine.methods[classic ? 10 : 11] = reinterpret_cast<Slot>(&One);
}
__declspec(dllexport) void SetSession(bool launch,bool loopback,bool allowCheats) {
    flag=launch;local=loopback;cheats=allowCheats;
    const int value=classic ? int(cheats) : (int(cheats)^static_cast<int>(reinterpret_cast<uintptr_t>(variable.data())));
    std::memcpy(variable.data()+88,&value,sizeof(value));
}
__declspec(dllexport) int Evidence(int which) {
    const int values[]={flagCalls,directoryCalls,creates,destroys,meshes,retired};
    return values[which];
}
__declspec(dllexport) void SetWaterContext(bool valid,bool fail) {
    // Leave the object readable in refusal tests. Its method simply has the wrong shape.
    validContext=true; failMesh=fail;
    context.methods[145]= valid ? reinterpret_cast<Slot>(&ImmediateQueue) : reinterpret_cast<Slot>(&Wrong);
}
__declspec(dllexport) void* CommandLine() { return classic ? nullptr : commandLine.self(); }
__declspec(dllexport) void* CommandLine_Tier0() { return classic ? commandLine.self() : nullptr; }
void* OptionalInterface(const char* name) {
    if (!std::strcmp(name,classic?"VEngineCvar004":"VEngineCvar007")) return cvars.self();
    if (!std::strcmp(name,"VEngineClient015")) return engine.self();
    if (!std::strcmp(name,"LUASHARED003")) return luaShared.self();
    return nullptr;
}
void* OptionalContextGetter() { return reinterpret_cast<void*>(classic ? &ContextClassic : &ContextX); }
// First six entries of the pinned Remix C API 0.1000.1. The consumer zero-initializes the table.
__declspec(dllexport) int remixapi_InitializeLibrary(const void*,Slot* out) {
    out[1]=reinterpret_cast<Slot>(&MakeMaterial);out[2]=reinterpret_cast<Slot>(&DropMaterial);
    out[4]=reinterpret_cast<Slot>(&MakeMesh);out[5]=reinterpret_cast<Slot>(&DropMesh);return 0;
}
__declspec(dllexport) int remixapi_CreatePersistentInstance(const void*,uint64_t* handle) { *handle=1; return 0; }
__declspec(dllexport) int remixapi_UpdatePersistentInstance(uint64_t,const void*) { return 0; }
__declspec(dllexport) int remixapi_DestroyPersistentInstance(uint64_t) { return 0; }
}

