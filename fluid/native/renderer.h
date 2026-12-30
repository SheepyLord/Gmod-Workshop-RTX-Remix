#pragma once
// The renderer's part of simulated fire and smoke: the rtxfluid_* functions of d3d9.dll (rtx_fluid_api.h), looked for while the game runs. An older renderer,
// or a start without one that traces paths, has none of them.
#include "rtx_fluid_api.h"

#include <windows.h>

namespace nl::fluid {

struct Renderer {
  rtxfluid_SetSourceFn set_source = nullptr;
  rtxfluid_ExplodeFn explode = nullptr;
  rtxfluid_SetBodiesFn set_bodies = nullptr;
  rtxfluid_SetSpritesFn set_sprites = nullptr;
  rtxfluid_GetSourceStateFn source_state = nullptr;
  rtxfluid_ClearFn clear = nullptr;
  rtxfluid_SetTimeScaleFn time_scale = nullptr;
  rtxfluid_GetStatsFn stats = nullptr;

  // Looks for all of them, at most once a second while they are not there. `why`: what is missing.
  bool open(const char*& why) noexcept;
  void close() noexcept { *this = {}; }

 private:
  bool found_ = false;
  ULONGLONG next_ = 0;
  const char* why_ = nullptr;
};

// What a call that did nothing says: "refused", ...
const char* reason(int result) noexcept;

}  // namespace nl::fluid
