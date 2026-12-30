#pragma once
// What the stand-ins of the game's modules for the material switch (fake_source.cpp) share with its test
// (test_material_mode.cpp): the shape of the game's interfaces, and the functions each stand-in exports.
#include <cstddef>

namespace fake {

// One virtual function for each slot, all of one name. A class overrides the slots it needs by their numbers.
template <int N>
struct Slot {};
template <>
struct Slot<70> {  // SetHDREnabled(bool)
  bool on = false;
};
template <int N>
class Slots : public Slots<N - 1> {
 public:
  using Slots<N - 1>::at;
  virtual int at(Slot<N>) { return 0; }
};
template <>
class Slots<0> {
 public:
  virtual int at(Slot<0>) { return 0; }
};
using Config = Slots<77>;  // CHardwareConfig's 78 questions

// What happens to stand-in materials, in materialsystem.dll.
struct Materials {
  int sort_ids = 0;  // above 0: a map's geometry is loaded
  bool in_frame = false;
  int frames = 0;
  int reloads = 0;
  // What the last reload found: the shader for LightmappedGeneric, and the DirectX level.
  void* shader = nullptr;
  int level = 0;
  // What reached the texture manager: drop the unused ones; release all; restore the render targets, and the others.
  int dropped = 0, released = 0, targets = 0, restored = 0;
  void (*reading)() = nullptr;  // what the engine reads while the materials are made
};

using Create = void* (*)(const char* name, int* code);     // CreateInterface
using Hide = void (*)(const char* name);                   // nl_hide: an interface or a shader that is not there
using Materials_ = Materials* (*)();                       // nl_materials
using Ask = int (*)(void* config, int slot);               // nl_ask_int, nl_ask_bool: from this module's own code
using Parse = int (*)(void* config);                       // nl_parse_block, nl_parse_condition, nl_lightmaps
using ChooseHdr = bool (*)(void* config, bool map_has_it);  // nl_choose_hdr, in engine.dll
using Raster = void (*)(unsigned long long flags);         // nl_raster, in d3d9.dll
using Other = void (*)(int answer);                        // nl_other_copy, in the other copy of the engine guard
using Asked = int (*)();                                   // nl_asked: the last command that copy got
using Object = void* (*)();                                // nl_shadows in client.dll, nl_textures in materialsystem.dll
using Draw = int (*)();                                    // nl_draw_shadows in client.dll: the depth passes so far;
                                                           // nl_light_computed in engine.dll: of each prop
using Effects = int (*)(void* config, int count);          // nl_effects, there too: a map starts (1), ends (-1); references
using Holds = int (*)();                                   // nl_holds, in the RTX fixes' module: 1 while it is held
using Busy = void (*)(bool busy);                          // nl_busy, there too: it cannot be held now

}  // namespace fake
