// The renderer's rtxfluid_* functions. See renderer.h.
#include "renderer.h"

namespace nl::fluid {
namespace {
template <class T>
bool get(HMODULE module, const char* name, T& out) noexcept {
  out = reinterpret_cast<T>(reinterpret_cast<void*>(GetProcAddress(module, name)));
  return out != nullptr;
}
}  // namespace

bool Renderer::open(const char*& why) noexcept {
  if (found_) return true;
  const auto now = GetTickCount64();
  if (why_ && now < next_) return why = why_, false;
  next_ = now + 1000;
  const auto module = GetModuleHandleW(L"d3d9.dll");
  if (!module) return why = why_ = "there is no renderer yet", false;
  rtxfluid_GetApiVersionFn version = nullptr;
  if (!get(module, "rtxfluid_GetApiVersion", version)) return why = why_ = "the renderer cannot simulate fire and smoke", false;
  // (a newer one reads how long what it gets is)
  if (version() < RTXFLUID_API_VERSION) return why = why_ = "the renderer's fire and smoke is an older one", false;
  const bool all = get(module, "rtxfluid_SetSource", set_source) && get(module, "rtxfluid_Explode", explode) && get(module, "rtxfluid_SetBodies", set_bodies) &&
                   get(module, "rtxfluid_SetSprites", set_sprites) && get(module, "rtxfluid_GetSourceState", source_state) && get(module, "rtxfluid_Clear", clear) &&
                   get(module, "rtxfluid_SetTimeScale", time_scale) &&
                   get(module, "rtxfluid_GetStats", stats);
  if (!all) return why = why_ = "a part of the renderer's fire and smoke is missing", false;
  why_ = nullptr;
  return found_ = true;
}

const char* reason(int result) noexcept {
  switch (result) {
    case RTXFLUID_E_ARGUMENT: return "the renderer refused the numbers";
    case RTXFLUID_E_LIMIT: return "the renderer's list is full";
    case RTXFLUID_E_OFF: return "simulated fire and smoke are off";
    default: return "the renderer refused";
  }
}

}  // namespace nl::fluid
