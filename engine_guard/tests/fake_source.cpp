// Stand-ins of the game's modules for the material switch's test (test_material_mode.cpp). CMake builds this file once
// for each of them with NL_FAKE_ROLE. Their classes have the game's names, and their code is the compiler's own for the
// same questions, so the checks in material_mode.cpp meet what they meet in the game.
#include "fake_source.h"

#include <windows.h>

#include <cstdint>
#include <cstring>
#include <initializer_list>
#include <utility>

#define ROLE_MATERIALS 1  // materialsystem.dll
#define ROLE_API 2        // shaderapidx9.dll
#define ROLE_RUNTIME 3    // the Remix runtime's d3d9.dll; NL_FAKE_NO_SWITCH: one without a renderer switch
#define ROLE_ENGINE 4     // engine.dll
#define ROLE_CALLER 5     // any module that asks; NL_FAKE_SHADOWS: client.dll, with the shadow manager
#define ROLE_COPY 6       // the other copy of the engine guard
#define ROLE_FIXES 7      // the RTX fixes' client module; NL_FAKE_OLDER: one from before its hold
// 60, 70, 80, 90: stdshader_dx6.dll to dx9; 100: game_shader_generic_garrysmod.dll

// The same code in a Debug build.
#pragma runtime_checks("", off)
#pragma optimize("gt", on)

#define EXPORT extern "C" __declspec(dllexport)

using fake::Config;
using fake::Slot;

namespace {
char g_hidden[64];
volatile int g_calls = 0;  // written after a question, which keeps it from being a jump out of this module
[[maybe_unused]] bool hidden(const char* name) { return !std::strcmp(name, g_hidden); }

template <class R>
int ask(void* config, int slot) {
  const auto question = reinterpret_cast<R (*)(void*)>((*static_cast<void***>(config))[slot]);
  const int answer = question(config);
  g_calls = g_calls + 1;
  return answer;
}
}  // namespace

EXPORT void nl_hide(const char* name) { strcpy_s(g_hidden, name); }
EXPORT int nl_ask_int(void* config, int slot) { return ask<int>(config, slot); }
EXPORT int nl_ask_bool(void* config, int slot) { return ask<bool>(config, slot); }

#if NL_FAKE_ROLE == ROLE_API
class CHardwareConfig : public Config {
 public:
  using Config::at;
  int level = 95;
  bool programs = true;
  bool sm3 = true;
  char other_caps[0x800] = {};
  int hdr = 1;  // HDR_TYPE_INTEGER
  unsigned char hdr_enabled = 1;

  int at(Slot<6>) override { return 1; }
  int at(Slot<8>) override { return at(Slot<32>{}) >= 80 && programs; }
  int at(Slot<9>) override { return at(Slot<32>{}) >= 81 && programs; }
  int at(Slot<11>) override { return at(Slot<32>{}) >= 90 && programs; }
  int at(Slot<12>) override { return at(Slot<32>{}) >= 90 && programs; }
  int at(Slot<32>) override { return level; }
  int at(Slot<54>) override {
    const unsigned char on = hdr_enabled;
    const bool high = at(Slot<32>{}) >= 90;
    return on && high ? hdr : 0;
  }
  int at(Slot<55>) override { return hdr; }
  int at(Slot<56>) override { return at(Slot<32>{}) >= 90 && programs; }
  int at(Slot<57>) override { return at(Slot<32>{}) >= 90 && programs; }
  int at(Slot<63>) override { return programs; }
  int at(Slot<64>) override { return at(Slot<32>{}) >= 95 && sm3; }
  int at(Slot<69>) override { return hdr_enabled; }
  int at(Slot<70> want) override {
    hdr_enabled = want.on;
    return 0;
  }
};
class CDeviceConfig : public Config {};  // another class of the same shape
CHardwareConfig g_config;
CDeviceConfig g_other;

EXPORT void nl_device(int level, bool programs, bool sm3) {
  g_config.level = level;
  g_config.programs = programs;
  g_config.sm3 = sm3;
  *reinterpret_cast<int*>(reinterpret_cast<char*>(&g_config) + 0x4F8) = level;  // for nl_switch_fog
}
EXPORT void* nl_other_object() { return &g_other; }
// Among the other caps: the byte that the game's code reads for the fog's colour (nl_set_fog).
EXPORT unsigned char* nl_fog() { return reinterpret_cast<unsigned char*>(&g_config) + 0x5BF; }
extern "C" void nl_compare_constants();
extern "C" void nl_set_fog();
extern "C" void nl_switch_fog();
EXPORT void* nl_fog_code() { return reinterpret_cast<void*>(&nl_set_fog); }
EXPORT void* nl_fog_switch_code() { return reinterpret_cast<void*>(&nl_switch_fog); }
// The object that nl_compare_fields asks for the number of bones, in its place 34.
namespace {
int g_bones = 1;
int bones(void*) { return g_bones; }
void* g_drawing_table[35] = {};
void* g_drawing = g_drawing_table;
}
extern "C" void nl_compare_fields();
extern "C" void* nl_drawing = &g_drawing;
EXPORT void* nl_fields_code(int number_of_bones) {
  g_bones = number_of_bones;
  g_drawing_table[34] = reinterpret_cast<void*>(&bones);
  return reinterpret_cast<void*>(&nl_compare_fields);
}
EXPORT void* nl_constants() { return reinterpret_cast<void*>(&nl_compare_constants); }
EXPORT void* CreateInterface(const char* name, int*) {
  return !std::strcmp(name, "MaterialSystemHardwareConfig012") && !hidden(name) ? &g_config : nullptr;
}

#elif NL_FAKE_ROLE == ROLE_MATERIALS
#ifdef NL_FAKE_EXTENDED
constexpr int kMore = 4;
#else
constexpr int kMore = 0;
#endif
extern "C" void nl_begin_frame();
extern "C" void nl_reload();
extern "C" void nl_reload_textures();
extern "C" bool nl_in_main_thread() { return true; }

namespace {
fake::Materials g_state;
}

class CTextureManager {
 public:
  virtual void c0() {}
  virtual void c1() {}
  virtual void c2() {}
  virtual void c3() {}
  virtual void c4() {}
  virtual void c5() {}
  virtual void c6() {}
  virtual void c7() {}
  virtual void c8() {}
  virtual void c9() {}
  virtual void ReleaseTextures() { ++g_state.released; }
  virtual void RestoreRenderTargets() { ++g_state.targets; }
  virtual void RestoreNonRenderTargetTextures() { ++g_state.restored; }
  virtual void RemoveUnusedTextures() { ++g_state.dropped; }
};
namespace {
CTextureManager g_textures;
}
extern "C" {
bool (*nl_main_thread)() = &nl_in_main_thread;
CTextureManager* nl_texture_manager = &g_textures;
}

class CMaterialSystem : public fake::Slots<133> {
 public:
  using fake::Slots<133>::at;
  int at(Slot<93 + kMore>) override { return g_state.sort_ids; }
  int at(Slot<115 + kMore>) override { return g_state.in_frame; }
};

// FindShader() is the tenth function of the first interface; the game hands out the second.
class IShaderSystemInternal {
 public:
  virtual int a0() { return 0; }
  virtual int a1() { return 0; }
  virtual int a2() { return 0; }
  virtual int a3() { return 0; }
  virtual int a4() { return 0; }
  virtual int a5() { return 0; }
  virtual int a6() { return 0; }
  virtual int a7() { return 0; }
  virtual int a8() { return 0; }
  virtual void* FindShader(const char* name) = 0;
};
class IShaderSystem {
 public:
  virtual int b0() { return 0; }
};
class CShaderSystem : public IShaderSystemInternal, public IShaderSystem {
 public:
  // The library that was loaded last answers first.
  void* FindShader(const char* name) override {
    for (const wchar_t* library : {L"game_shader_generic_garrysmod.dll", L"stdshader_dx9.dll", L"stdshader_dx8.dll",
                                   L"stdshader_dx7.dll", L"stdshader_dx6.dll"}) {
      const auto module = GetModuleHandleW(library);
      const auto find = module ? GetProcAddress(module, "nl_find") : nullptr;
      if (void* shader = find ? reinterpret_cast<void* (*)(const char*)>(find)(name) : nullptr) return shader;
    }
    return nullptr;
  }
};
class COtherSystem : public IShaderSystemInternal {
 public:
  void* FindShader(const char*) override { return nullptr; }
};
namespace {
CMaterialSystem g_materials;
CShaderSystem g_shaders;
COtherSystem g_other;

// The compiler cannot be asked for the exact code of these two.
void put(int slot, void (*code)()) {
  void** place = *reinterpret_cast<void***>(&g_materials) + slot;
  DWORD old = 0;
  VirtualProtect(place, sizeof(void*), PAGE_READWRITE, &old);
  *place = reinterpret_cast<void*>(code);
  VirtualProtect(place, sizeof(void*), old, &old);
}
void* config() {
  using Create = fake::Create;
  return reinterpret_cast<Create>(GetProcAddress(GetModuleHandleW(L"shaderapidx9.dll"), "CreateInterface"))(
      "MaterialSystemHardwareConfig012", nullptr);
}
}  // namespace

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    put(37 + kMore, &nl_begin_frame);
    put(68 + kMore, &nl_reload_textures);
    put(69 + kMore, &nl_reload);
  }
  return TRUE;
}

extern "C" void nl_frame_begun(void*, float) { ++g_state.frames; }
// Every material is made again: its shader by name, and its file by the level. The textures that none holds meanwhile go,
// and then all of them as for a lost device.
extern "C" void nl_reloaded(void*, const char* only) {
  if (only) return;
  ++g_state.reloads;
  if (auto engine = GetModuleHandleW(L"engine.dll")) {
    if (auto clear = GetProcAddress(engine, "nl_clear_model_decals")) reinterpret_cast<fake::Draw>(clear)();
    if (auto light = GetProcAddress(engine, "nl_light_props")) reinterpret_cast<fake::Draw>(light)();
  }
  CTextureManager* volatile const textures = nl_texture_manager;
  textures->RemoveUnusedTextures();
  IShaderSystemInternal* const shaders = &g_shaders;
  g_state.shader = shaders->FindShader("LightmappedGeneric");
  g_state.level = nl_ask_int(config(), 32);
  if (g_state.reading) g_state.reading();
  textures->ReleaseTextures();
  textures->RestoreRenderTargets();
  textures->RestoreNonRenderTargetTextures();
}
EXPORT fake::Materials* nl_materials() { return &g_state; }
EXPORT void* nl_textures() { return nl_texture_manager; }
EXPORT void* nl_other_object() { return &g_other; }

// The two places of the material file's parser that look at HDR, and a lightmap page.
namespace {
const char* volatile g_block = nullptr;
}
EXPORT int nl_parse_block(void* object) {
  const int hdr = static_cast<Config*>(object)->at(Slot<54>{});
  g_block = hdr ? "hdr_dx9" : "ldr";
  return hdr;
}
EXPORT int nl_parse_condition(void* object) {
  const int hdr = static_cast<Config*>(object)->at(Slot<54>{});
  char problem[80];
  if (g_calls < 0) wsprintfA(problem, "unrecognized conditional test %s in %s\n", "hdr", "ldr");
  return hdr;
}
EXPORT int nl_lightmaps(void* object) { return ask<int>(object, 54); }

EXPORT void* CreateInterface(const char* name, int*) {
  if (hidden(name)) return nullptr;
  if (!std::strcmp(name, "ShaderSystem002")) return static_cast<IShaderSystem*>(&g_shaders);
  return !std::strcmp(name, "VMaterialSystem080") ? &g_materials : nullptr;
}

#elif NL_FAKE_ROLE == ROLE_RUNTIME
EXPORT int remixapi_InitializeLibrary(const void*, void*) { return 1; }
#ifndef NL_FAKE_NO_SWITCH
namespace {
std::uint64_t g_flags = 0;
bool g_follow = false;
}
EXPORT void nl_raster(unsigned long long flags) { g_flags = flags; }
EXPORT std::uint64_t NativeLoaderRasterV1(std::uint32_t action) {
  if (action == 6) g_follow = true;
  return g_flags;
}
// Whether the guard has said that Source's materials follow a request. The question takes it back.
EXPORT bool nl_materials_follow() { return std::exchange(g_follow, false); }
#endif

#elif NL_FAKE_ROLE == ROLE_ENGINE
class CModelRender : public fake::Slots<9> {
 public:
  virtual void RemoveAllDecals(unsigned short) { ++single; }
  virtual void RemoveAllDecalsFromAllModels() { ++all; }
  virtual void Next() {}
  virtual void n13() {}
  virtual void n14() {}
  virtual void n15() {}
  virtual void RestoreAllStaticPropColorData() {}  // nl_restore_prop_colours takes this place
  int all = 0, single = 0;
};
CModelRender g_models;
// Three static props with the fields that both functions use.
struct Prop {
  unsigned char before[0x1e8];
  unsigned flags;
  unsigned char between[0x218 - 0x1ec];
  Prop* next;
  unsigned asked;
};
Prop g_props[3] = {{{}, 0, {}, &g_props[1], 0}, {{}, 0, {}, &g_props[2], 0}, {}};
int g_computed = 0;
extern "C" Prop* nl_first_prop = g_props;
extern "C" void* nl_world = &g_props;
extern "C" void nl_compute_light(Prop* prop, void*, unsigned purpose) {
  if (prop->asked != purpose && !(prop->flags & 4)) ++g_computed;
  prop->asked = purpose;
  prop->flags |= 4;
}
extern "C" void nl_invalidate_light();
extern "C" void nl_restore_prop_colours();
// What the engine does with the props' light after a reload. How often it was computed for one prop so far.
EXPORT int nl_light_props() {
  nl_invalidate_light();
  auto** methods = *reinterpret_cast<void***>(&g_models);
  reinterpret_cast<void (*)(void*)>(methods[16])(&g_models);
  return g_computed / 3;
}
EXPORT int nl_light_computed() { return g_computed / 3; }
BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
  DWORD old = 0;
  void** const place = *reinterpret_cast<void***>(&g_models) + 16;
  if (reason == DLL_PROCESS_ATTACH && VirtualProtect(place, sizeof(void*), PAGE_READWRITE, &old))
    *place = reinterpret_cast<void*>(&nl_restore_prop_colours);
  return TRUE;
}
EXPORT void* CreateInterface(const char* name, int*) {
  return !hidden(name) && !std::strcmp(name, "VEngineModel016") ? &g_models : nullptr;
}
EXPORT int nl_clear_model_decals() {
  auto** methods = *reinterpret_cast<void***>(&g_models);
  reinterpret_cast<void (*)(void*)>(methods[11])(&g_models);
  return g_models.all;
}

// Before each map: HDR for a map that has HDR light, on a device that can show it.
#pragma comment(linker, "/EXPORT:nl_choose_hdr")  // fake_source.asm

#elif NL_FAKE_ROLE == ROLE_CALLER
#ifdef NL_FAKE_SHADOWS
namespace {
int g_passes = 0;
void (*volatile g_scope)(void* profile, const char* name) = [](void*, const char*) {};
}  // namespace
class CClientShadowMgr {
 public:
  virtual void d0() {}
  virtual void ComputeShadowDepthTextures(const void* view) {
    g_scope(nullptr, "CClientShadowMgr::ComputeShadowDepthTextures");
    if (view) ++g_passes;
  }
  virtual void d2() { g_scope(nullptr, "CClientShadowMgr::DrawFlashlights"); }
};
namespace {
CClientShadowMgr g_shadows;
}
EXPORT void* nl_shadows() { return &g_shadows; }

// A material of a screen effect and who counts its references, at the level that the engine has for the client.
namespace {
void* g_config = nullptr;
int g_references = 0;
class Engine : public fake::Slots<47> {
 public:
  using fake::Slots<47>::at;
  int at(Slot<47>) override { return g_config ? ask<int>(g_config, 32) : 0; }
} g_engine;
class Effect : public fake::Slots<13> {
 public:
  using fake::Slots<13>::at;
  int at(Slot<12>) override { return ++g_references; }
  int at(Slot<13>) override { return --g_references; }
} g_effect;
}  // namespace
extern "C" {
void* nl_engine_client = &g_engine;
void* nl_effect = &g_effect;
void nl_count_effects(void*, bool up);
}
EXPORT int nl_effects(void* config, int count) {
  g_config = config;
  if (count) nl_count_effects(nullptr, count > 0);
  return g_references;
}
EXPORT void* nl_effects_code() { return reinterpret_cast<void*>(&nl_count_effects); }
EXPORT int nl_draw_shadows() {
  CClientShadowMgr* volatile const shadows = &g_shadows;
  shadows->ComputeShadowDepthTextures(&g_shadows);
  return g_passes;
}
#endif

#elif NL_FAKE_ROLE == ROLE_FIXES
#ifndef NL_FAKE_OLDER
namespace {
int g_held = 0;
bool g_busy = false;
}
EXPORT int nl_holds() { return g_held; }
EXPORT void nl_busy(bool busy) { g_busy = busy; }
EXPORT int nl_rtx_fixes_material_hold_v1(int hold) {
  if ((hold != 0 && hold != 1) || (hold && g_busy)) return -1;
  return g_held = hold;
}
#endif

#elif NL_FAKE_ROLE == ROLE_COPY
namespace {
int g_answer = -1, g_asked = 0;
}
EXPORT void nl_other_copy(int answer) { g_answer = answer; }
EXPORT int nl_asked() { return g_asked; }
EXPORT int NativeLoaderSourceMaterialV1(int command) {
  g_asked = command;
  return g_answer;
}
EXPORT const char* NativeLoaderSourceStateV1(int what) { return what ? "said by the other copy" : "switchable"; }

#elif NL_FAKE_ROLE >= 60
namespace {
constexpr const char* kNames[] = {
#if NL_FAKE_ROLE == 60
    "LightmappedGeneric", "VertexLitGeneric", "UnlitGeneric", "Water", "Refract", "Wireframe", "UnlitTwoTexture"
#elif NL_FAKE_ROLE == 70
    "VertexLitGeneric", "VertexLitGeneric_DX7"
#elif NL_FAKE_ROLE == 80
    "LightmappedGeneric", "LightmappedGeneric_NoBump_DX8", "UnlitGeneric", "WriteStencil", "WriteStencil_DX8", "Detail"
#elif NL_FAKE_ROLE == 90
    "LightmappedGeneric", "VertexLitGeneric", "UnlitGeneric", "Water", "Refract", "Refract_DX90", "UnlitTwoTexture_DX9",
    "LightmappedReflective", "LightmappedReflective_DX90", "SolidEnergy", "DepthWrite", "screenspace_general_8tex", "Engine_Post"
#else
    "g_sky", "g_premultiplied", "g_blurx", "gmodscreenspace"
#endif
};
constexpr int kCount = static_cast<int>(sizeof(kNames) / sizeof(kNames[0]));
}  // namespace

class CShader {
 public:
  virtual const char* GetName() { return hidden(kNames[index]) ? "hidden" : kNames[index]; }
  int index = 0;
};
class CShaderDLL {
 public:
  virtual int a0() { return 0; }
  virtual int a1() { return 0; }
  virtual int ShaderCount() { return kCount; }
  virtual CShader* GetShader(int index) {
    shaders[index].index = index;
    return &shaders[index];
  }
  CShader shaders[kCount];
};
namespace {
CShaderDLL g_library;
}
EXPORT void* CreateInterface(const char* name, int*) {
  return !std::strcmp(name, "ShaderDLL004") && !hidden(name) ? &g_library : nullptr;
}
EXPORT void* nl_find(const char* name) {
  for (int i = 0; i < kCount; ++i)
    if (!_stricmp(name, kNames[i])) return g_library.GetShader(i);
  return nullptr;
}
#endif
