// The renderer keeps the one D3D9 device. Only Source's material selection changes between frames.
// Use the shader objects the engine already registered. Never load or unload a shader library here.
//
// Two stages. Remix traces fixed-function draws, and the fixed materials, the engine's effects and the add-ons all met
// a device of DirectX level 80 without shaders or HDR before the renderer could be switched. The first stage selects
// those materials and gives those answers while RTX is selected, so a start that never switches is what it was. It asks
// for as little as it can and stays whatever the second meets. The second is the live switch.
#include "material_mode.h"

#include "decal_cache.h"
#include "eye_alias.h"
#include "game_root.h"
#include "image_memory.h"
#include "mesh_fields.h"
#include "prop_light.h"
#include "queue_check.h"
#include "raster_mode.h"
#include "read_ahead.h"
#include "render_recipes.h"
#include "shader_names.h"
#include "shadow_depth.h"
#include "slot_hooks.h"
#include "source_marker.h"
#include "texture_keep.h"
#include "window_messages.h"
#include "world_lists.h"

#include <intrin.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <span>
#include <string>
#include <string_view>
#include <utility>

namespace nl::engine_guard::material_mode {
namespace {
using namespace std::string_view_literals;
using image_memory::readable;

using Factory = void* (*)(const char*, int*);
using Int = int (*)(void*);
using Query = bool (*)(void*);
using Find = void* (*)(void*, const char*);
using Begin = void (*)(void*, float);
using ClearLists = void (*)();
using Refresh = void (*)(void*, const char*);
using Shadows = void (*)(void*, const void*);
using CountEffects = void (*)(void*, bool);
using Log = void (*)(const char*, ...);
using Bytes = const std::uint8_t*;
using Code = std::span<const std::uint8_t>;
using slot_hooks::hook;

constexpr int kRtxLevel = 80, kNoHdr = 0;

// CHardwareConfig's questions, in the same places in the public, dev and x86-64 builds. kLacking is what the device
// without shaders did not have: vertex and pixel shaders, shader model 3, pixel shaders 1.4 and 2.0, vertex shaders
// 2.0, pixel shaders 2.b and vertex streams with an offset, to which the game says no below the DirectX level beside
// each, and blending in linear light, by which a material chooses its "srgb?" values and "$srgbtint". With stream
// offsets the model renderer leaves the flexes of a mouth, or of a whole face, to a vertex shader.
struct Question {
  std::size_t slot;
  std::uint8_t level;  // 0: the answer depends on no level
};
constexpr Question kLacking[] = {{8, 80}, {64, 95}, {9, 81}, {11, 90}, {12, 90}, {56, 90}, {57, 90}, {63, 0}};
constexpr std::size_t kPrograms = 0, kShaderModel3 = 1;  // the first two
constexpr std::size_t kPixelShaders2b = 56, kStreamOffsets = 57;
constexpr Question kHdrType{54, 90};
constexpr std::size_t kCompression = 6, kLevel = 32, kHardwareHdr = 55, kHdrOn = 69;
constexpr std::size_t kFindShader = 9;  // CShaderSystem's
// Two of the device's caps have the shader API turn the fog's colour to linear light.
constexpr std::uint8_t kLinearFog = 0x30;

// A stretch of code: a module, or one function. Empty until it is set, which happens once.
class Range {
 public:
  void set(Code code) noexcept {
    begin_.store(reinterpret_cast<std::uintptr_t>(code.data()), std::memory_order_relaxed);
    size_.store(code.size(), std::memory_order_release);
  }
  bool has(const void* p) const noexcept {
    const auto size = size_.load(std::memory_order_acquire);
    return reinterpret_cast<std::uintptr_t>(p) - begin_.load(std::memory_order_relaxed) < size;
  }
  bool empty() const noexcept { return !size_.load(std::memory_order_relaxed); }

 private:
  std::atomic<std::uintptr_t> begin_{0}, size_{0};
};
template <std::size_t N>
bool any(const Range (&ranges)[N], const void* p) noexcept {
  for (const auto& range : ranges)
    if (range.has(p)) return true;
  return false;
}

const char* queue_problem(void* system) {
  const auto queue = queue_check::status();
  if (!queue.installed || !queue.queue_flush || !queue.run_check || queue.no_flush) return "queue check unavailable";
  return queue_check::checked_threading(system) ? nullptr : "material threading wrapper unavailable";
}
bool flush_queue() { return queue_check::flush().ok; }
ClearLists world_list_cleanup(bool extended);

struct State {
  StandIns parts{&queue_problem, &flush_queue, &queue_check::checked_threading, &world_list_cleanup, {}};
  Standing standing;
  // Both the names and the IShader instances live in the two pinned shader DLLs.
  std::map<std::string_view, void*, shader_names::Less> bindings;
  void* wireframe = nullptr;
  void* shaders = nullptr;
  void* hardware = nullptr;
  void* materials = nullptr;
  Find find = nullptr;
  Int compression = nullptr, level = nullptr, hdr_type = nullptr, hardware_hdr = nullptr, sort_ids = nullptr;
  Query has[std::size(kLacking)]{};
  Query hdr_on = nullptr, in_frame = nullptr;
  Refresh refresh = nullptr;
  Begin begin = nullptr;
  Shadows shadows = nullptr;
  CountEffects count_effects = nullptr;
  decal_cache::Match decals;
  slot_hooks::Hook clear_model_decals;
  mesh_fields::Places mesh_fields;  // until the first switch
  bool client_known = false;  // client.dll was looked at
  Log log = nullptr;
  ClearLists clear_lists = nullptr;
  void** broadcast = nullptr;  // where the shader API finds the desktop's windows, see window_messages.h
  Range api, dx8, dx9, generic;
  Range game[3];     // client.dll, server.dll and menusystem.dll
  Range no_hdr[3];   // the two functions that read a material's file, and the one that sets the fog's colour
  Range hdr_choice;  // set only where the switch works
  Range fog_switch;  // where the shader API turns the fixed pipeline's fog on and off
  std::uint8_t* fog = nullptr;  // the caps with kLinearFog
  std::uint8_t device_fog = 0;
  slot_hooks::Set<16> hooks;
  DWORD thread = 0;
  bool menu = false;        // installed at the menu, before any map
  bool stale = false;       // the game made materials before this module came: make them once more
  bool can_switch = false;
  bool pending_fixed = true;
  bool changing = false;
  std::atomic<bool> installed{false};
  std::atomic<bool> fixed{false};
  std::atomic<int (*)(int)> elsewhere{nullptr};
};
State g;

void* from(HMODULE dll, const char* version) noexcept {
  const auto factory = dll ? reinterpret_cast<Factory>(GetProcAddress(dll, "CreateInterface")) : nullptr;
  return factory ? factory(version, nullptr) : nullptr;
}

template <class Fn>
Fn slot(void* object, std::size_t index) noexcept {
  return reinterpret_cast<Fn>((*static_cast<void***>(object))[index]);
}

bool in_module(const void* p, HMODULE module, bool code = true, std::size_t size = 1) noexcept {
  return module && readable(p, size, module, code);
}

// The interface objects themselves can live on the heap.
bool table(void* object, HMODULE dll, const char* type, std::size_t last) {
  if (!readable(object, sizeof(void*))) return false;
  const auto* v = *static_cast<void***>(object);
  return in_module(v, dll, false, (last + 1) * sizeof(void*)) &&
         (!type || queue_check::rtti_name(reinterpret_cast<std::uintptr_t>(v)) == type);
}

HMODULE module_at(const void* address, DWORD flag = GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT) noexcept {
  HMODULE module = nullptr;
  flag |= GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS;
  return GetModuleHandleExW(flag, static_cast<LPCWSTR>(address), &module) ? module : nullptr;
}
bool pin(const void* address) noexcept { return module_at(address, GET_MODULE_HANDLE_EX_FLAG_PIN) != nullptr; }

Bytes relative(Bytes operand) noexcept {
  std::int32_t offset = 0;
  std::memcpy(&offset, operand, sizeof(offset));
  const auto next = reinterpret_cast<std::uintptr_t>(operand) + sizeof(offset);
  return reinterpret_cast<Bytes>(next + static_cast<std::uintptr_t>(offset));
}
std::string_view text_of(Code code) noexcept {
  return {reinterpret_cast<const char*>(code.data()), code.size()};
}

struct Image {
  Bytes base = nullptr;
  DWORD size = 0;
  std::span<const RUNTIME_FUNCTION> functions;
};
// A loaded module with the table of its functions, or a base of nullptr.
Image image_of(HMODULE module) noexcept {
  const auto image = reinterpret_cast<Bytes>(module);
  const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
  if (!in_module(dos, module, false, sizeof(*dos)) || dos->e_magic != IMAGE_DOS_SIGNATURE ||
      dos->e_lfanew < static_cast<LONG>(sizeof(*dos)) || dos->e_lfanew > 0x10000) return {};
  const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
  if (!in_module(nt, module, false, sizeof(*nt)) || nt->Signature != IMAGE_NT_SIGNATURE ||
      nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
      nt->FileHeader.SizeOfOptionalHeader < sizeof(nt->OptionalHeader) ||
      nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
      nt->OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_EXCEPTION) return {};
  const auto size = nt->OptionalHeader.SizeOfImage;
  const auto dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
  const auto* functions = reinterpret_cast<const RUNTIME_FUNCTION*>(image + dir.VirtualAddress);
  if (!dir.VirtualAddress || !dir.Size || dir.Size % sizeof(*functions) || dir.VirtualAddress % alignof(RUNTIME_FUNCTION) ||
      dir.Size > size || dir.VirtualAddress > size - dir.Size || !in_module(functions, module, false, dir.Size)) return {};
  return {image, size, {functions, dir.Size / sizeof(*functions)}};
}

// Many small reads of one module. Windows is asked once for each stretch of pages.
class Pages {
 public:
  explicit Pages(HMODULE module) noexcept : module_(module) {}
  bool holds(Bytes p, std::size_t size, bool code) noexcept {
    auto& run = runs_[code];
    const auto inside = [&] {
      const auto offset = reinterpret_cast<std::uintptr_t>(p) - reinterpret_cast<std::uintptr_t>(run.BaseAddress);
      return offset < run.RegionSize && size <= run.RegionSize - offset;
    };
    return inside() || (readable(p, size, module_, code, &run) && inside());
  }

 private:
  HMODULE module_;
  MEMORY_BASIC_INFORMATION runs_[2]{};
};

// The one function whose code `is_it` accepts. Empty without one, and with several.
template <class IsIt>
Code find_function(HMODULE module, IsIt is_it) {
  const Image image = image_of(module);
  Pages pages(module);
  Code found;
  for (const auto& entry : image.functions) {
    if (entry.BeginAddress >= entry.EndAddress || entry.EndAddress > image.size) continue;
    const Code code(image.base + entry.BeginAddress, entry.EndAddress - entry.BeginAddress);
    if (!pages.holds(code.data(), code.size(), true) || !is_it(code, pages)) continue;
    if (!found.empty()) return {};
    found = code;
  }
  return found;
}

// A function that says `text`: lea register, [rip + text].
auto says(std::string_view text) noexcept {
  return [text](Code code, Pages& pages) noexcept {
    for (std::size_t i = 0; i + 7 <= code.size(); ++i) {
      if ((code[i] & 0xFB) != 0x48 || code[i + 1] != 0x8D || (code[i + 2] & 0xC7) != 0x05) continue;
      const auto* at = relative(&code[i + 3]);
      if (pages.holds(at, text.size() + 1, false) && !std::memcmp(at, text.data(), text.size() + 1)) return true;
    }
    return false;
  };
}

// The engine turns HDR on or off for each map: GetDXSupportLevel() >= 90, GetHDREnabled(), SetHDREnabled().
bool chooses_hdr(Code code, Pages&) noexcept {
  const auto body = text_of(code);
  return body.find("\xff\x90\x30\x02\x00\x00"sv) != body.npos && body.find("\xff\x90\x28\x02\x00\x00"sv) != body.npos &&
         body.find("\xff\x90\x00\x01\x00\x00\x83\xf8\x5a"sv) != body.npos;
}

// The shader API reads the caps with kLinearFog itself as it sets the fog's colour: movzx eax, byte ptr [rcx + caps];
// test al, 20h; ...; test al, 10h; ...; GetHDRType(). With HDR it multiplies the colour by the exposure, too.
constexpr auto kSetsFog =
    "\xa8\x20\x75\x28\x80\xbc\x24\xa0\x00\x00\x00\x00\x74\x19\xa8\x10\x75\x1a\x48\x8b\x01\xff\x90\xb0\x01\x00\x00"sv;
bool sets_fog(Code code, Pages&) noexcept { return text_of(code).find(kSetsFog) != std::string_view::npos; }
std::uint8_t* fog_caps(Code code, HMODULE api, void* hardware) noexcept {
  const auto body = text_of(code);
  const auto at = body.find(kSetsFog);
  if (at == body.npos || at < 7 || body.substr(at - 7, 3) != "\x0f\xb6\x81"sv) return nullptr;
  std::uint32_t offset = 0;
  std::memcpy(&offset, body.data() + at - 4, sizeof(offset));
  auto* const caps = static_cast<std::uint8_t*>(hardware) + offset;
  return offset < 0x1000 && in_module(caps, api, false) ? caps : nullptr;
}

// Where pixel shaders draw the fog (r_pixelfog), the shader API turns the fixed pipeline's off: cmp dword ptr [r9 + level],
// 90, twice, then SupportsPixelShaders_2_b().
bool switches_fog(Code code, Pages&) noexcept {
  constexpr auto kLevelTest = "\x41\x83\xb9\xf8\x04\x00\x00\x5a"sv;
  const auto body = text_of(code);
  const auto first = body.find(kLevelTest), second = first == body.npos ? first : body.find(kLevelTest, first + 1);
  return second != body.npos && body.find("\xff\x90\xc0\x01\x00\x00"sv, second) != body.npos;
}

// ShaderDLL004 exposes count and index. DX7 takes precedence over DX6, as in Source's ordinary
// last-library-first walk.
bool collect(const wchar_t* name, decltype(State::bindings)& bindings) {
  const auto module = GetModuleHandleW(name);
  auto* library = from(module, "ShaderDLL004");
  if (!table(library, module, ".?AVCShaderDLL@@", 3) || !in_module(slot<void*>(library, 2), module) ||
      !in_module(slot<void*>(library, 3), module) || !pin(module)) return false;
  const int count = slot<Int>(library, 2)(library);
  if (count < 1 || count > 1024) return false;
  const auto at = slot<void* (*)(void*, int)>(library, 3);
  for (int i = 0; i < count; ++i) {
    auto* shader = at(library, i);
    if (!table(shader, module, nullptr, 0) || !in_module(slot<void*>(shader, 0), module)) return false;
    const auto* key = slot<const char* (*)(void*)>(shader, 0)(shader);
    if (!in_module(key, module, false, 256) || !*key || strnlen_s(key, 256) == 256) return false;
    bindings[key] = shader;
  }
  return true;
}

// Everything else resolves with Source's complete stock registry. What only its DX8 and DX9 libraries know was unknown
// to the game before the switch, and it drew such a surface with its fixed Wireframe, base texture and all.
void* find_shader(void* self, const char* name) {
  if (self != g.shaders || !name || !g.fixed.load(std::memory_order_acquire)) return g.find(self, name);
  if (const auto it = g.bindings.find(name); it != g.bindings.end()) return it->second;
  void* const stock = g.find(self, name);
  if (!g.dx9.has(stock) && !g.dx8.has(stock)) return stock;
  if (const auto it = g.bindings.find(shader_names::base(name)); it != g.bindings.end()) return it->second;
  return shader_names::helper(name) ? stock : g.wireframe;
}

bool rtx(void* self) noexcept { return self == g.hardware && g.fixed.load(std::memory_order_acquire); }
// The libraries whose shaders run programs with RTX selected too, the screen effects and the engine's helpers, choose
// them by the device they run on.
bool runs_programs(const void* caller) noexcept {
  return g.dx9.has(caller) || g.dx8.has(caller) || g.generic.has(caller);
}

// A model's cached vertex buffers must work with either family. DX7 cannot decode compressed vertices.
int compression(void* self) { return self == g.hardware ? 0 : g.compression(self); }

// The shader API keeps the device's state. A few draws run programs with RTX selected too, the interface's older
// pictures among them. If it did not know of programs it would leave the last one on the device for the next draw, whose
// letters are solid blocks then, and never send the brightness that those pictures are multiplied with. But the fog is the
// fixed pipeline's with RTX: Remix lays it over the picture.
template <std::size_t I>
bool has(void* self) {
  const void* const caller = _ReturnAddress();
  constexpr auto kSlot = kLacking[I].slot;
  const bool api = kSlot != kStreamOffsets && g.api.has(caller) && !(kSlot == kPixelShaders2b && g.fog_switch.has(caller));
  const bool device = !rtx(self) || runs_programs(caller) || api;
  return device && g.has[I](self);
}

// The shader API itself lays out buffers and answers GetHDRType() by the device's own level. The third exception is the
// engine's choice of HDR for a map that can be shown with Source later: its lightmaps have to serve both.
int level(void* self) {
  const void* const caller = _ReturnAddress();
  const bool device = !rtx(self) || g.api.has(caller) || runs_programs(caller) || g.hdr_choice.has(caller);
  return device ? g.level(self) : kRtxLevel;
}

// Lightmaps keep the device's HDR format across a switch. The game's own code has no HDR effects with RTX, and the
// parser reads a material's file as it did: "hdr" blocks and conditions belong to the programmable shaders. The
// exposure that Source left behind does not reach the fog.
int hdr_type(void* self) {
  const void* const caller = _ReturnAddress();
  return rtx(self) && (any(g.game, caller) || any(g.no_hdr, caller)) ? kNoHdr : g.hdr_type(self);
}
int hardware_hdr(void* self) { return rtx(self) && any(g.game, _ReturnAddress()) ? kNoHdr : g.hardware_hdr(self); }
bool hdr_on(void* self) { return !(rtx(self) && any(g.game, _ReturnAddress())) && g.hdr_on(self); }

// The path tracer reads no shadow depth (shadow_depth.h).
void shadows(void* self, const void* view) {
  if (!g.fixed.load(std::memory_order_acquire)) g.shadows(self, view);
}

// What a search in an image looks at can be on separate mappings. Never assume that a VirtualQuery on one function
// describes all of the engine's code.
bool code_of(Bytes image, Bytes p, std::size_t bytes) {
  return in_module(p, reinterpret_cast<HMODULE>(const_cast<std::uint8_t*>(image)), true, bytes);
}

// Start at IVRenderView::CreateWorldList. Its wrapper calls the current renderer's
// factory. Find the engine's own cleanup for exactly that factory's free-list pool.
ClearLists world_list_cleanup(bool extended) {
  const auto refused = [](const char* part) -> ClearLists {
    if (g.log) g.log("[NativeLoader] World-list check failed at %s\n", part);
    return nullptr;
  };
  const auto engine = GetModuleHandleW(L"engine.dll");
  auto* view = from(engine, "VEngineRenderView014");
  if (!table(view, engine, ".?AVCVRenderView@@", 11)) return refused("render view");
  const auto wrapper = slot<Bytes>(view, 11);
  if (!in_module(wrapper, engine, true, 14) || std::memcmp(wrapper, "\x48\x8b\x0d", 3) ||
      std::memcmp(wrapper + 7, "\x48\x8b\x01\x48\xff\x60\x30", 7)) return refused("world-list entry");
  const auto global = relative(wrapper + 3);
  void* renderer = nullptr;
  if (!in_module(global, engine, false, sizeof(renderer))) return refused("renderer pointer");
  std::memcpy(&renderer, global, sizeof(renderer));
  if (!in_module(renderer, engine, false, sizeof(void*)) || !table(renderer, engine, nullptr, 6))
    return refused("renderer interface");
  const auto jump = slot<Bytes>(renderer, 6);
  if (!in_module(jump, engine, true, 5) || *jump != 0xe9) return refused("list factory entry");
  const auto factory = relative(jump + 1);
  if (!in_module(factory, engine)) return refused("list factory");

  const Image image = image_of(engine);
  if (!image.base) return refused("image layout");
  const auto match = world_lists::locate({image.base, image.size}, code_of, image.functions,
                                         static_cast<DWORD>(factory - image.base), extended);
  if (!match.clear || match.pool > image.size - sizeof(void*) ||
      !in_module(image.base + match.pool, engine, false, sizeof(void*))) return refused("pool and cleanup");
  return reinterpret_cast<ClearLists>(const_cast<std::uint8_t*>(image.base + match.clear));
}

// The fixed pipeline's fog, which Remix lays over the traced picture, keeps the colour that the map asks for.
void select(bool fixed) noexcept {
  if (g.fog) *g.fog = static_cast<std::uint8_t>((*g.fog & ~kLinearFog) | (fixed ? 0 : g.device_fog));
  g.fixed.store(fixed, std::memory_order_release);
}

// The RTX fixes look at materials on a thread of their own, and it would set one up again that the reload has just
// undone: that crashed the game. While this lives the thread rests, and the fixes hold no texture. Their module comes
// and goes with the client's Lua, so it is looked up each time. Its contract: 1 waits for the material in hand and
// answers 1, or nothing is held and the materials have to be left alone for now; 0 lets the thread go on.
class FixesHeld {
 public:
  FixesHeld() noexcept {
    auto module = GetModuleHandleA(eye_alias::kFixesMain);
    if (!module) module = GetModuleHandleA(eye_alias::kFixesX86);
    if (module) hold_ = reinterpret_cast<int (*)(int)>(GetProcAddress(module, "nl_rtx_fixes_material_hold_v1"));
    if (module && !hold_ && g.log) g.log("[NativeLoader] These RTX fixes do not rest while materials are made again\n");
    ready_ = !hold_ || hold_(1) == 1;
  }
  ~FixesHeld() {
    if (hold_ && ready_) hold_(0);
  }
  FixesHeld(const FixesHeld&) = delete;
  FixesHeld& operator=(const FixesHeld&) = delete;
  bool ready() const noexcept { return ready_; }

 private:
  int (*hold_)(int) = nullptr;
  bool ready_ = false;
};

// IVModelRender::RemoveAllDecalsFromAllModels is part of the engine's device restore. Switching shaders keeps the
// model instances and their decal lists. Never intercept the per-instance removal used by clean-up and entity reuse.
void keep_model_decals(void* self) {
  if (GetCurrentThreadId() != g.thread || !g.changing)
    reinterpret_cast<void (*)(void*)>(g.clear_model_decals.original)(self);
}

slot_hooks::Hook model_decals(HMODULE engine) {
  constexpr std::size_t kClearAll = 11;  // GMod's VEngineModel016 includes GMODAddDecal before both clear methods.
  auto* model = from(engine, "VEngineModel016");
  if (!table(model, engine, ".?AVCModelRender@@", kClearAll + 1)) return {};
  for (const auto index : {kClearAll - 1, kClearAll, kClearAll + 1})
    if (!in_module(slot<void*>(model, index), engine)) return {};
  return hook(model, kClearAll, reinterpret_cast<void*>(&keep_model_decals));
}

// Where the engine keeps the light of props (prop_light.h).
const char* prop_light_of(HMODULE engine) {
  constexpr std::size_t kRestoreColours = 16;
  auto* model = from(engine, "VEngineModel016");
  if (!table(model, engine, ".?AVCModelRender@@", kRestoreColours)) return "unknown model renderer";
  return prop_light::prepare(engine, slot<const void*>(model, kRestoreColours));
}

class ModelDecalsHeld {
 public:
  ModelDecalsHeld() noexcept {
    if (g.clear_model_decals.address && !g.stale && g.can_switch)
      active_ = g.clear_model_decals.swap(true);
  }
  ~ModelDecalsHeld() {
    if (active_) g.clear_model_decals.swap(false);
  }
  ModelDecalsHeld(const ModelDecalsHeld&) = delete;
  ModelDecalsHeld& operator=(const ModelDecalsHeld&) = delete;

 private:
  bool active_ = false;
};

// Selects the pending family and has the engine make every material again, or changes nothing and leaves it to a later
// frame. Only on the owner thread and between two frames, never from a draw or a cvar callback.
void rebuild(void* self) {
  g.changing = true;
  // Before the queue is drained: what that thread has in hand can wait for the render thread.
  const FixesHeld fixes;
  // A map needs the queue drained and its world lists retired. The menu comes before the first map, and the engine
  // allows no render thread before a map is complete.
  const auto allow = g.clear_lists ? g.parts.threading(self) : nullptr;
  if (fixes.ready() && (g.clear_lists ? allow && g.parts.flush() : g.sort_ids(self) <= 0)) {
    const bool fixed = g.pending_fixed;
    const auto start = GetTickCount64();
    const bool threaded = allow && allow(self, false, -1);
    select(fixed);
    if (!fixed && mesh_fields::let_through(g.mesh_fields)) g.mesh_fields = {};
    {
      // The device stays, so its textures do too. What only one family uses is read when a material asks for it.
      const texture_keep::Held textures;
      // Every model's files are read again, which takes seconds where a map holds them packed.
      const read_ahead::During files;
      // Nor is there anything to tell other copies of the game, or to wait for from any window.
      const window_messages::Silent windows(g.broadcast);
      const ModelDecalsHeld model_marks;
      const prop_light::During light(!fixed);
      // ReloadMaterials(nullptr) uses the engine's release/restore notifications, including
      // MATERIAL_RESTORE_VERTEX_FORMAT_CHANGED. Collision meshes and the map remain live.
      g.refresh(self, nullptr);
    }
    // The lightmaps are laid out anew, and the finished vertices of decals point into the old layout.
    decal_cache::forget(reinterpret_cast<std::uint8_t*>(GetModuleHandleW(L"engine.dll")), g.decals);
    if (!fixed && g.count_effects) g.count_effects(nullptr, true);
    // Idle lists still have the previous lightmap layout. Retire them while the
    // queue is drained, before any worker can reuse one with the new sort IDs.
    if (g.clear_lists) g.clear_lists();
    if (threaded) allow(self, true, -1);
    g.stale = false;
    if (g.log) {
      g.log("[NativeLoader] %s materials ready in %llu ms\n", fixed ? "Fixed-function RTX" : "Source DX9",
            GetTickCount64() - start);
      if (const auto files = read_ahead::counts(); files.ahead)
        g.log("[NativeLoader] Files of a packed map: %u read ahead, %u in turn\n", files.ahead, files.asked);
    }
  }
  g.changing = false;
}

void begin_frame(void* self, float time) {
  if (((g.stale && g.menu) || g.fixed.load(std::memory_order_relaxed) != g.pending_fixed) && self == g.materials &&
      g.thread == GetCurrentThreadId() && !g.changing && !g.in_frame(self)) rebuild(self);
  g.begin(self, time);
}

// The code of a slot's function, to its end in the module's own table. Empty for a function that calls no other.
std::string_view body_of(void* object, std::size_t index, HMODULE module) noexcept {
  const auto* code = slot<Bytes>(object, index);
  if (!in_module(code, module)) return {};
  DWORD64 image = 0;
  const auto* entry = RtlLookupFunctionEntry(reinterpret_cast<DWORD64>(code), &image, nullptr);
  if (!entry || reinterpret_cast<Bytes>(image + entry->BeginAddress) != code || entry->EndAddress <= entry->BeginAddress)
    return {};
  const std::size_t size = entry->EndAddress - entry->BeginAddress;
  return in_module(code, module, true, size) ? text_of({code, size}) : std::string_view();
}
// The slot asks GetDXSupportLevel() and compares it with the level that names the question. Another order of the
// questions in another build must not be answered.
bool asks(void* hardware, const Question& question, HMODULE api) noexcept {
  if (!question.level) return in_module(slot<void*>(hardware, question.slot), api);
  const auto body = body_of(hardware, question.slot, api);
  const auto call = body.find("\xff\x90\x00\x01\x00\x00"sv);  // call [rax + 32 * 8]
  const auto compare = call == body.npos ? call : body.find("\x83\xf8"sv, call);  // cmp eax, level
  return compare < body.size() - 2 && static_cast<std::uint8_t>(body[compare + 2]) == question.level;
}
// GetHDREnabled() returns the flag that GetHDRType() looks at first: movzx eax, byte ptr [rcx + flag]; ret. And
// GetHardwareHDRType() the type that it returns: mov eax, dword ptr [rcx + type]; ret.
bool asks_hdr(void* hardware, HMODULE api) noexcept {
  const auto body = body_of(hardware, kHdrType.slot, api);
  const auto returns = [&](std::size_t index, std::string_view load) noexcept {
    const auto* code = slot<Bytes>(hardware, index);
    const auto size = load.size();
    return in_module(code, api, true, size + 5) && text_of({code, size}) == load && code[size + 4] == 0xc3 &&
           body.find(text_of({code + size, 4})) != body.npos;
  };
  return asks(hardware, kHdrType, api) && returns(kHdrOn, "\x0f\xb6\x81"sv) && returns(kHardwareHdr, "\x8b\x81"sv);
}

// What the first stage needs. Looking changes nothing in the game.
struct Fixed {
  decltype(State::bindings) bindings;
  void* shaders = nullptr;
  void* hardware = nullptr;
};
const char* look(Fixed& to) {
  const auto engine = GetModuleHandleW(L"materialsystem.dll");
  const auto api = GetModuleHandleW(L"shaderapidx9.dll");
  // ShaderSystem002 is the second interface on this class in both supported ABIs.
  auto* const pub = from(engine, "ShaderSystem002");
  if (!pub || !in_module(pub, engine, false)) return "missing shader system";
  to.shaders = static_cast<unsigned char*>(pub) - sizeof(void*);
  if (!table(to.shaders, engine, ".?AVCShaderSystem@@", kFindShader) ||
      !in_module(slot<void*>(to.shaders, kFindShader), engine)) return "unknown shader system";
  to.hardware = from(api, "MaterialSystemHardwareConfig012");
  if (!table(to.hardware, api, ".?AVCHardwareConfig@@", kHdrOn)) return "missing hardware config";
  for (const auto i : {kCompression, kLevel})
    if (!in_module(slot<void*>(to.hardware, i), api)) return "unknown hardware config";
  for (const auto& question : kLacking)
    if (!asks(to.hardware, question, api)) return "unknown hardware config";
  if (!asks_hdr(to.hardware, api)) return "unknown hardware config";
  if (!collect(L"stdshader_dx6.dll", to.bindings) || !collect(L"stdshader_dx7.dll", to.bindings))
    return "missing fixed shaders";
  for (const char* name : {"LightmappedGeneric", "VertexLitGeneric", "UnlitGeneric", "Water", "VertexLitGeneric_DX7",
                           "Wireframe"}) {
    if (!to.bindings.contains(name)) return "incomplete fixed shader catalog";
  }
  // The painted sky has a baked base texture for capture and a SkyPaint proxy for Source.
  // Only the fixed family needs the baked equivalent of the game's programmable sky.
  to.bindings["g_sky"] = to.bindings.at("UnlitGeneric");
  // Chromium supplies the menu as one transparent texture. Its programmable
  // material has no entry in the fixed catalogs, so it would otherwise be drawn
  // with the stock program while the rest of VGUI uses fixed-function draws.
  to.bindings["g_premultiplied"] = to.bindings.at("UnlitGeneric");
  return nullptr;
}

// The way from one family to the other, and for the materials from before this module: the start of a frame and the
// engine's own reload of every material.
struct Frame {
  void* materials = nullptr;
  bool modern = false;
  // Four more IAppSystem members on x86-64.
  std::size_t at(std::size_t index) const noexcept { return index + (modern ? 4 : 0); }
};
const char* look(Frame& to) {
  const auto engine = GetModuleHandleW(L"materialsystem.dll");
  const auto vars = GetModuleHandleW(L"vstdlib.dll");
  to.modern = from(vars, "VEngineCvar007") != nullptr;
  if (!to.modern && !from(vars, "VEngineCvar004")) return "unsupported engine";
  to.materials = from(engine, "VMaterialSystem080");
  if (!table(to.materials, engine, ".?AVCMaterialSystem@@", to.at(115))) return "missing material system";
  for (const auto i : {37u, 69u, 93u, 115u}) {
    if (!in_module(slot<void*>(to.materials, to.at(i)), engine)) return "unknown material system";
  }
  // Validate BeginFrame's IsInFrame call and the reload's single-threaded entry on both lines.
  const auto* begin = slot<Bytes>(to.materials, to.at(37));
  const auto* reload = slot<Bytes>(to.materials, to.at(69));
  if (!in_module(begin, engine, true, 43) || !in_module(reload, engine, true, 37) ||
      std::memcmp(begin + 14, "\x0f\x28\xf1\xff\x15", 5) ||
      std::memcmp(begin + 37, to.modern ? "\xff\x90\xb8\x03\x00\x00" : "\xff\x90\x98\x03\x00\x00", 6) ||
      std::memcmp(reload + (to.modern ? 24 : 31),
                  to.modern ? "\xff\x90\x08\x04\x00\x00" : "\xff\x90\xe8\x03\x00\x00", 6))
    return "material frame layout changed";
  return nullptr;
}

void find_module(const wchar_t* name, Range& range) noexcept {
  const auto module = range.empty() ? GetModuleHandleW(name) : nullptr;
  if (const auto id = source_marker::identify(module)) range.set({reinterpret_cast<Bytes>(module), id->size});
}

template <std::size_t... I>
constexpr std::array<Query, sizeof...(I)> questions(std::index_sequence<I...>) noexcept {
  return {&has<I>...};
}
// What the first stage replaces in the game's tables, and the one place of the second.
constexpr std::size_t kOthers = 6;
std::array<slot_hooks::Hook, kOthers + std::size(kLacking)> hooks_of(const Fixed& found) noexcept {
  constexpr auto kHas = questions(std::make_index_sequence<std::size(kLacking)>());
  std::array<slot_hooks::Hook, kOthers + std::size(kLacking)> all{
      hook(found.shaders, kFindShader, reinterpret_cast<void*>(&find_shader)),
      hook(found.hardware, kCompression, reinterpret_cast<void*>(&compression)),
      hook(found.hardware, kLevel, reinterpret_cast<void*>(&level)),
      hook(found.hardware, kHdrType.slot, reinterpret_cast<void*>(&hdr_type)),
      hook(found.hardware, kHardwareHdr, reinterpret_cast<void*>(&hardware_hdr)),
      hook(found.hardware, kHdrOn, reinterpret_cast<void*>(&hdr_on))};
  for (std::size_t i = 0; i < kHas.size(); ++i)
    all[kOthers + i] = hook(found.hardware, kLacking[i].slot, reinterpret_cast<void*>(kHas[i]));
  return all;
}
std::array<slot_hooks::Hook, 1> hooks_of(const Frame& frame) noexcept {
  return {hook(frame.materials, frame.at(37), reinterpret_cast<void*>(&begin_frame))};
}

// The client's function that counts a reference to the materials of the game's own screen effects (bloom and others): up
// when a map starts, down when it ends, and both only at level 90 or more. void (void* never read, bool up).
bool counts_effects(Code code, Pages& pages) noexcept {
  constexpr std::size_t kHead = 34, kWhole = 0xb8;  // the rest belongs to further entries of the table of functions
  if (code.size() < kHead || !pages.holds(code.data(), kWhole, true)) return false;
  const auto all = text_of({code.data(), kWhole});
  return all.starts_with("\x40\x55\x48\x83\xec\x30\x48\x8b\x0d"sv) &&
         all.substr(13, 17) == "\x0f\xb6\xea\x48\x8b\x01\xff\x90\x78\x01\x00\x00\x83\xf8\x5a\x0f\x8c"sv &&
         all.find("\x40\x84\xed\x74\x05\xff\x50\x60\xeb\x03\xff\x50\x68"sv, kHead) != all.npos;
}

// What the switch needs from the client, which can come later than this module.
void find_in_client() {
  const auto client = g.client_known ? nullptr : GetModuleHandleW(L"client.dll");
  if (!client) return;
  g.client_known = true;
  // A map that began with RTX (level 80) and ends with Source (95) takes back references that nobody counted. After the
  // second such map the engine deletes those materials, and Source draws them as missing. So each change to Source counts
  // once more. One too many only keeps them.
  g.count_effects = reinterpret_cast<CountEffects>(find_function(client, counts_effects).data());
  if (!g.count_effects && g.log) g.log("[NativeLoader] Source can lose its screen effects after some maps\n");
  // Leaves the shadow depth passes out while RTX is selected. Without this they only cost time.
  if (void** const place = shadow_depth::locate(client)) {
    g.shadows = reinterpret_cast<Shadows>(*place);
    const slot_hooks::Hook hooks[] = {{place, *place, reinterpret_cast<void*>(&shadows)}};
    if (g.hooks.add(hooks)) return;
  }
  if (g.log) g.log("[NativeLoader] Projected lights with shadows cost time with RTX: unknown shadow manager\n");
}

// Stage one. From here on RTX has its materials.
const char* select_fixed(Fixed& found) {
  const auto engine = GetModuleHandleW(L"materialsystem.dll");
  const auto api = GetModuleHandleW(L"shaderapidx9.dll");
  find_module(L"shaderapidx9.dll", g.api);
  find_module(L"stdshader_dx8.dll", g.dx8);
  find_module(L"stdshader_dx9.dll", g.dx9);
  find_module(L"game_shader_generic_garrysmod.dll", g.generic);
  g.no_hdr[0].set(find_function(engine, says("hdr_dx9")));
  g.no_hdr[1].set(find_function(engine, says("unrecognized conditional test %s in %s\n")));
  g.bindings = std::move(found.bindings);
  g.wireframe = g.bindings.at("Wireframe");
  g.shaders = found.shaders;
  g.hardware = found.hardware;
  g.find = slot<Find>(g.shaders, kFindShader);
  g.compression = slot<Int>(g.hardware, kCompression);
  g.level = slot<Int>(g.hardware, kLevel);
  g.hdr_type = slot<Int>(g.hardware, kHdrType.slot);
  g.hardware_hdr = slot<Int>(g.hardware, kHardwareHdr);
  g.hdr_on = slot<Query>(g.hardware, kHdrOn);
  for (std::size_t i = 0; i < std::size(kLacking); ++i) g.has[i] = slot<Query>(g.hardware, kLacking[i].slot);
  if (!pin(reinterpret_cast<const void*>(&begin_frame))) return "cannot pin this module";
  if (!g.hooks.add(hooks_of(found))) return "could not register the fixed materials";
  g.fog_switch.set(find_function(api, switches_fog));
  if (g.fog_switch.empty() && g.log) g.log("[NativeLoader] Maps have no fog of their own with RTX\n");
  const Code fog = find_function(api, sets_fog);
  g.fog = fog_caps(fog, api, g.hardware);
  if (g.fog) {
    g.device_fog = *g.fog & kLinearFog;
    g.no_hdr[2].set(fog);
  } else if (g.log) {
    g.log("[NativeLoader] The colour of the map's fog can be darker with RTX\n");
  }
  select(true);
  return nullptr;
}

// Stage two. A map's materials can be made again as soon as the cleanup of its world lists is known.
const char* add_switch(const Frame& frame, bool constants) {
  // A player can select level 90 on a fully programmable device. Source still
  // allocates HDR lightmaps there. Let the game's DX9 shaders decode them at the
  // chosen level. Never change mat_dxlevel or the player's launch arguments.
  const int dx = g.level(g.hardware);
  const bool dx9 = g.has[kPrograms](g.hardware), sm3 = g.has[kShaderModel3](g.hardware);
  if (g.log) g.log("[NativeLoader] Source level %d, programmable %d, SM3 %d\n", dx, dx9, sm3);
  g.sort_ids = slot<Int>(g.materials, frame.at(93));
  g.begin = slot<Begin>(g.materials, frame.at(37));
  g.in_frame = slot<Query>(g.materials, frame.at(115));
  g.refresh = slot<Refresh>(g.materials, frame.at(69));
  if (!g.hooks.add(hooks_of(frame))) return "could not register the frame callback";
  const char* reads = "switched off";
  if (!queue_check::launched_with(L"-nl_reload_textures"))
    reads = texture_keep::prepare(GetModuleHandleW(L"materialsystem.dll"), slot<const void*>(g.materials, frame.at(68)));
  if (reads && g.log) g.log("[NativeLoader] A renderer switch reads every texture again: %s\n", reads);
  const char* packed = "switched off";
  if (!queue_check::launched_with(L"-nl_no_read_ahead")) packed = read_ahead::prepare(GetModuleHandleW(L"filesystem_stdio.dll"));
  if (packed && g.log) g.log("[NativeLoader] A renderer switch on a packed map takes longer: %s\n", packed);
  const Image engine = image_of(GetModuleHandleW(L"engine.dll"));
  g.clear_model_decals = model_decals(GetModuleHandleW(L"engine.dll"));
  if (!g.clear_model_decals.address && g.log) g.log("[NativeLoader] Model decals can be lost on a renderer switch\n");
  if (const char* why = prop_light_of(GetModuleHandleW(L"engine.dll")); why && g.log)
    g.log("[NativeLoader] A renderer switch takes longer on a map with many props: %s\n", why);
  if (const char* why = prop_light::prepare_variables(GetModuleHandleW(L"vstdlib.dll"), frame.modern); why && g.log)
    g.log("[NativeLoader] A renderer switch computes the light of props again: %s\n", why);
  if (engine.base) g.decals = decal_cache::locate({engine.base, engine.size}, code_of, engine.functions);
  if (!g.decals.cache && g.log) g.log("[NativeLoader] Decals from before a renderer switch can be dark in Source\n");
  const Image api = image_of(GetModuleHandleW(L"shaderapidx9.dll"));
  if (api.base) g.mesh_fields = mesh_fields::locate({const_cast<std::uint8_t*>(api.base), api.size}, code_of, api.functions);
  if (!g.mesh_fields && g.log) g.log("[NativeLoader] Meshes that Lua made before a renderer switch can be missing after it\n");
  g.broadcast = window_messages::find(GetModuleHandleW(L"shaderapidx9.dll"));
  if (!g.broadcast && g.log) g.log("[NativeLoader] A renderer switch waits for every window on the desktop\n");
  g.stale = g.menu;
  if (const char* why = g.parts.queue(g.materials)) return why;
  g.clear_lists = g.parts.world_lists(frame.modern);
  if (!g.clear_lists) return "unrecognised world-list cache";
  g.stale = true;
  if (!constants) return "shader constant uploads unavailable";
  if (!raster::control()) return "no renderer switch in the runtime";
  if (dx < 90 || !dx9 || (dx >= 95 && !sm3)) return "the selected DirectX level";
  g.hdr_choice.set(find_function(GetModuleHandleW(L"engine.dll"), chooses_hdr));
  if (g.hdr_choice.empty() && g.log)
    g.log("[NativeLoader] Maps loaded with RTX selected have no HDR light in Source\n");
  g.can_switch = true;
  raster::control()(raster::materials_follow);
  return nullptr;
}

std::wstring note_path() { return g.parts.note.empty() ? source_marker::path(garrysmod_folder()) : g.parts.note; }
source_marker::Identity identity(const wchar_t* module) noexcept {
  return source_marker::identify(GetModuleHandleW(module)).value_or(source_marker::Identity{});
}
// With a reason the next start gets a device without shaders, which is what RTX had before the switch.
void tell_next_start(const char* reason) noexcept {
  try {
    const auto path = note_path();
    if (reason ? source_marker::write(path, {reason, identity(L"materialsystem.dll"), identity(L"shaderapidx9.dll")})
               : source_marker::remove(path)) return;
  } catch (...) {
  }
  if (g.log) g.log("[NativeLoader] The note to the next start could not be changed\n");
}
// Whether a start with shaders would leave no note on this build of the game. Looking changes nothing.
bool knows_this_game(Realm realm) {
  Fixed fixed;
  Frame frame;
  if (look(fixed) || look(frame)) return false;
  if (!slot_hooks::replaceable(hooks_of(fixed)) || !slot_hooks::replaceable(hooks_of(frame))) return false;
  // Without a menu the interface's materials are made again in a map, which takes two parts of the switch.
  return realm == Realm::menu || (!g.parts.queue(frame.materials) && g.parts.world_lists(frame.modern));
}

bool stand(const char* state, const char* reason) noexcept {
  const bool changed = std::strcmp(state, g.standing.state) || std::strcmp(reason, g.standing.reason);
  g.standing = {state, reason};
  return changed;
}
bool refuse(const char* problem) noexcept {
  tell_next_start(problem);
  return stand("refused", problem);
}

// Each realm's module is a file of its own. The one that opened first holds the hooks.
HMODULE owner_elsewhere() noexcept {
  const auto self = module_at(reinterpret_cast<const void*>(&begin_frame));
  for (const auto* copy : {L"gmsv_nlengineguard_win64.dll", L"gmcl_nlengineguard_win64.dll"}) {
    const auto module = GetModuleHandleW(copy);
    const auto ask = module && module != self
        ? reinterpret_cast<int (*)(int)>(GetProcAddress(module, "NativeLoaderSourceMaterialV1")) : nullptr;
    if (ask && ask(static_cast<int>(Family::own)) != static_cast<int>(Family::unavailable)) return module;
  }
  return nullptr;
}

bool set_up(Realm realm) {
  find_module(L"client.dll", g.game[0]);
  find_module(L"server.dll", g.game[1]);
  find_module(L"menusystem.dll", g.game[2]);
  if (g.installed.load()) find_in_client();
  if (g.installed.load() || owner_elsewhere()) return false;
  const auto runtime = GetModuleHandleW(L"d3d9.dll");
  if (!runtime || !GetProcAddress(runtime, "remixapi_InitializeLibrary")) {
    stand("fixed", "not a Remix start");
    return false;
  }
  g.log = reinterpret_cast<Log>(GetProcAddress(GetModuleHandleW(L"tier0.dll"), "Msg"));
  if (!GetModuleHandleW(L"stdshader_dx9.dll") && !GetModuleHandleW(L"stdshader_dx8.dll")) {
    // The device offers no shaders: an older runtime, or one that read a note. A note counts only as long as this
    // module agrees with it, whoever wrote it: an updated module can know this build of the game, and a server's script
    // can put a file there. Then the next start gets its shaders back.
    if (source_marker::exists(note_path()) && knows_this_game(realm)) tell_next_start(nullptr);
    stand("fixed", "no shaders in this start");
    return false;
  }
  Fixed fixed;
  Frame frame;
  const char* problem = look(fixed);
  const char* const stuck = look(frame);
  // The loader stops the uploads of shader constants for RTX. The runtime has put them back as it created its device;
  // this is the second look. Programs draw nothing without them, whatever follows.
  using render_recipes::Outcome;
  const auto outcome = render_recipes::shader_constants(GetModuleHandleW(L"shaderapidx9.dll"));
  const bool constants = outcome == Outcome::applied || outcome == Outcome::already;
  if (!problem) problem = select_fixed(fixed);
  if (problem) return refuse(problem);
  g.menu = realm == Realm::menu;
  g.materials = frame.materials;
  g.thread = GetCurrentThreadId();
  g.installed.store(true, std::memory_order_release);
  find_in_client();
  const char* refusal = stuck;
  try {
    if (!refusal) refusal = add_switch(frame, constants);
  } catch (...) {
    refusal = "cannot set up the live switch";
  }
  // Interface materials from before this module still run programs. Where they cannot be made again, part of the
  // interface is missing from the traced picture, and the next start does better without shaders as well.
  tell_next_start(g.stale ? nullptr : refusal);
  if (refusal) return stand("fixed", refusal);
  return stand("switchable", g.level(g.hardware) >= 95 ? "fixed and SM3 materials"
                                                       : "fixed and DX9 materials at the selected DirectX level");
}
}  // namespace

// No path, resource, address or arbitrary console command crosses this boundary.
// A request only schedules work for a normal top-level frame on the owning thread.
extern "C" __declspec(dllexport) int NativeLoaderSourceMaterialV1(int command) {
  constexpr auto unavailable = static_cast<int>(Family::unavailable);
  const auto wanted = static_cast<Family>(command);
  if (!g.installed.load(std::memory_order_acquire)) {
    if (wanted == Family::own) return unavailable;
    auto other = g.elsewhere.load(std::memory_order_acquire);
    if (!other) {
      const auto module = owner_elsewhere();  // which is pinned
      if (!module) return unavailable;
      other = reinterpret_cast<int (*)(int)>(GetProcAddress(module, "NativeLoaderSourceMaterialV1"));
      g.elsewhere.store(other, std::memory_order_release);
    }
    return other(command);
  }
  // Consumers of the live family, including the Model Hotloader, still need the
  // fixed result. Suppress the switch binding itself on a lower-level device.
  const bool about_switch = wanted == Family::fixed || wanted == Family::source || wanted == Family::probe;
  if (!g.can_switch && about_switch) return unavailable;
  if (GetCurrentThreadId() == g.thread) {
    if (wanted == Family::fixed) g.pending_fixed = true;
    if (wanted == Family::source) {
      const auto control = raster::control();
      constexpr auto ready = raster::active | raster::requested;
      if (control && (control(raster::read) & ready) == ready) g.pending_fixed = false;
    }
    // Without a menu this module came with a game. The client realm starts when the map's geometry is complete, and
    // this is before any other Lua there has changed a material.
    if (wanted == Family::opened && g.stale && !g.menu && !g.changing && g.sort_ids(g.materials) > 0 &&
        !g.in_frame(g.materials)) rebuild(g.materials);
  }
  return static_cast<int>(g.fixed.load() ? Family::fixed : Family::source);
}

// The standing of the copy that owns the hooks, for the other one: the state for 0, the reason for 1.
extern "C" __declspec(dllexport) const char* NativeLoaderSourceStateV1(int what) {
  return what ? g.standing.reason : g.standing.state;
}

bool install(Realm realm) noexcept {
  // Another copy of the game that starts beside this one would have it drop and read again all its textures.
  window_messages::leave();
  bool changed = false;
  try {
    changed = set_up(realm);
  } catch (...) {
    if (!g.installed.load()) changed = refuse("cannot build the shader catalog");
  }
  if (realm == Realm::client) request(Family::opened);
  return changed;
}

Standing standing() noexcept {
  if (!g.installed.load(std::memory_order_acquire)) {
    using Ask = const char* (*)(int);
    const auto module = owner_elsewhere();
    const auto ask = module ? reinterpret_cast<Ask>(GetProcAddress(module, "NativeLoaderSourceStateV1")) : nullptr;
    if (ask) return {ask(0), ask(1)};
  }
  return g.standing;
}

Family request(Family to) noexcept { return static_cast<Family>(NativeLoaderSourceMaterialV1(static_cast<int>(to))); }

void use_for_test(const StandIns& stand_ins) { g.parts = stand_ins; }
void reset_for_test() noexcept {
  g.hooks.undo();
  select(false);
  std::destroy_at(&g);
  std::construct_at(&g);
}

}  // namespace nl::engine_guard::material_mode
