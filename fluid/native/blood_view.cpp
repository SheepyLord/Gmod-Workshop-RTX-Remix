#include "blood_view.h"

#include <remix_c.h>

#include <algorithm>
#include <cstddef>
#include <cstring>
#include <unordered_map>

namespace nl::fluid::blood {
namespace {

static_assert(sizeof(Corner) == sizeof(remixapi_HardcodedVertex) && offsetof(Corner, normal) == offsetof(remixapi_HardcodedVertex, normal) &&
                offsetof(Corner, texcoord) == offsetof(remixapi_HardcodedVertex, texcoord) && offsetof(Corner, color) == offsetof(remixapi_HardcodedVertex, color) &&
                offsetof(Corner, before) == offsetof(remixapi_HardcodedVertex, _pad1),
              "laid out like the renderer's vertex");

// Names of our own in the renderer's one space of handles.
constexpr std::uint64_t kMesh = 0x6e6c666200000000ull, kMaterial = 0x6e6c666300000000ull;
using MovingMesh = int (*)(const void*, void**);
using MeshLater = int (*)(void*);
using MaterialLater = int (*)(const void*, void**);
// The renderer keeps one version for all its clients, the last one's (ADR 0445). All of the package say 0.1000.1, so this module says so too, and hands over
// surfaces as that version has them: without the two fields that 0.1000.4 put at their end.
constexpr std::uint64_t kApi = REMIXAPI_VERSION_MAKE(0, 1000, 1);
constexpr std::size_t kSurface = offsetof(remixapi_MeshInfoSurfaceTriangles, flags);
static_assert(kSurface == 88, "as long as a surface of 0.1000.1");

template <class T>
bool find(HMODULE module, const char* name, T& out) {
  out = reinterpret_cast<T>(reinterpret_cast<void*>(GetProcAddress(module, name)));
  return out != nullptr;
}

}  // namespace

struct View::Impl {
  struct Shown {
    remixapi_MeshHandle mesh = nullptr;
    remixapi_PersistentInstanceHandle instance = 0;
  };
  remixapi_Interface api{};
  PFN_remixapi_CreatePersistentInstance create = nullptr;
  PFN_remixapi_UpdatePersistentInstance update = nullptr;
  PFN_remixapi_DestroyPersistentInstance destroy = nullptr;
  MovingMesh moving_mesh = nullptr;
  MeshLater forget = nullptr;
  MaterialLater make = nullptr;
  bool open = false;
  std::array<Vec, kMostColours> thin{};
  std::array<remixapi_MaterialHandle, kMostColours> materials{};
  std::unordered_map<std::uint64_t, remixapi_MaterialHandle> made;
  float rough = .08f, deep = .9f, through = 1;
  Shown flying, lying;
  alignas(8) std::byte surfaces[kMostColours * kSurface]{};
  // A mesh's name is free again only with the next picture, and a new map loads this module anew: never the names of the last one.
  std::uint64_t next = GetTickCount64() * 4099;
  Stats stats;

  // Wet, and as dark as blood is where it is thick: what comes back out of it has gone a longer way through it, so each colour is raised to a power. Light
  // from behind comes through the thin parts of it. Every palette can have a different dominant channel.
  remixapi_MaterialHandle material(unsigned number) {
    auto& known = materials[number];
    if (known) return known;
    const Vec c = thin[number];
    const auto step = [](float x) { return static_cast<std::uint64_t>(std::clamp(std::sqrt(x) * 63 + .5f, 0.f, 63.f)); };
    const std::uint64_t key = kMaterial | step(c.x) | step(c.y) << 6 | step(c.z) << 12 | static_cast<std::uint64_t>(rough * 100) << 18 |
                              static_cast<std::uint64_t>(deep * 10) << 25 | static_cast<std::uint64_t>(through * 4) << 29;
    if (const auto it = made.find(key); it != made.end()) return known = it->second;
    const auto dark = [&](float x) { return std::max(std::pow(std::clamp(x, 0.f, 1.f), 1 + deep), .0035f); };
    const auto shines = [&](float x) { return std::clamp(std::pow(std::max(x, .004f), .55f), .02f, .95f); };
    remixapi_MaterialInfoOpaqueSubsurfaceEXT light{};
    light.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_SUBSURFACE_EXT;
    light.subsurfaceTransmittanceColor = {shines(c.x), shines(c.y), shines(c.z)};
    light.subsurfaceMeasurementDistance = .12f;
    const float peak = std::max({c.x, c.y, c.z, .004f});
    const auto scatter = [&](float channel) { return std::min(1.f, through * (.6f + .35f * channel / peak)); };
    light.subsurfaceSingleScatteringAlbedo = {scatter(c.x), scatter(c.y), scatter(c.z)};
    light.subsurfaceVolumetricAnisotropy = .4f;
    light.subsurfaceRadius = {.5f, .5f, .5f};
    remixapi_MaterialInfoOpaqueEXT skin{};
    skin.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_EXT;
    if (through > 0) skin.pNext = &light;
    skin.albedoConstant = {dark(c.x), dark(c.y), dark(c.z)};
    skin.opacityConstant = 1;
    skin.roughnessConstant = rough;
    skin.metallicConstant = 0;
    skin.alphaTestType = 7;  // always
    remixapi_MaterialInfo info{};
    info.sType = REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;
    info.pNext = &skin;
    info.hash = key;
    info.spriteSheetRow = info.spriteSheetCol = 1;
    info.filterMode = 1;
    info.wrapModeU = info.wrapModeV = 1;
    void* out = nullptr;
    if (make(&info, &out) != REMIXAPI_ERROR_CODE_SUCCESS || !out) {
      ++stats.refused;
      return nullptr;
    }
    ++stats.materials;
    known = static_cast<remixapi_MaterialHandle>(out);
    made.emplace(key, known);
    return known;
  }

  void show(Shown& s, const Mesh& m, bool moves) {
    remixapi_MeshHandle body = nullptr;
    if (!m.empty()) {
      unsigned count = 0;
      for (unsigned i = 0; i < m.part_count; ++i) {
        const auto& p = m.parts[i];
        const auto of = material(p.colour & (kMostColours - 1));
        if (!of || !p.count) continue;
        remixapi_MeshInfoSurfaceTriangles t{};
        t.vertices_values = reinterpret_cast<const remixapi_HardcodedVertex*>(m.corners.data() + p.first_corner);
        t.vertices_count = p.corners;
        t.indices_values = m.faces.data() + p.first;
        t.indices_count = p.count;
        t.material = of;
        std::memcpy(surfaces + kSurface * count++, &t, kSurface);
      }
      remixapi_MeshInfo info{};
      info.sType = REMIXAPI_STRUCT_TYPE_MESH_INFO;
      info.hash = kMesh | (next++ & 0xffffffffull);
      info.surfaces_values = reinterpret_cast<const remixapi_MeshInfoSurfaceTriangles*>(surfaces);
      info.surfaces_count = count;
      void* out = nullptr;
      const int result = !count ? -1 : moves ? moving_mesh(&info, &out) : static_cast<int>(api.CreateMeshBatched(&info, reinterpret_cast<remixapi_MeshHandle*>(&out)));
      if (result != REMIXAPI_ERROR_CODE_SUCCESS || !out) {
        ++stats.refused;  // and what it showed before must not hang in the air
      } else {
        body = static_cast<remixapi_MeshHandle>(out);
        ++stats.meshes;
      }
    }
    if (body) {
      remixapi_InstanceInfo info{};
      info.sType = REMIXAPI_STRUCT_TYPE_INSTANCE_INFO;
      info.mesh = body;
      info.doubleSided = 0;
      for (unsigned k = 0; k < 3; ++k) info.transform.matrix[k][k] = 1;
      const auto result = s.instance ? update(s.instance, &info) : create(&info, &s.instance);
      if (result != REMIXAPI_ERROR_CODE_SUCCESS) {
        ++stats.refused;
        s.instance = 0;
      }
    } else if (s.instance) {
      destroy(s.instance);
      s.instance = 0;
    }
    if (s.mesh && s.mesh != body) forget(s.mesh);  // after its instance has gone on to the next one
    s.mesh = body;
  }
};

View::View() : impl_(std::make_unique<Impl>()) {}
View::~View() { hide(); }
bool View::opened() const { return impl_->open; }
View::Stats View::stats() const { return impl_->stats; }

bool View::open(const char*& why) {
  auto& v = *impl_;
  if (v.open) return true;
  const auto d3d9 = GetModuleHandleW(L"d3d9.dll");
  PFN_remixapi_InitializeLibrary begin = nullptr;
  if (!d3d9 || !find(d3d9, "remixapi_InitializeLibrary", begin)) {
    why = "the path tracer does not run";
    return false;
  }
  if (!find(d3d9, "remixapi_CreatePersistentInstance", v.create) || !find(d3d9, "remixapi_UpdatePersistentInstance", v.update) ||
      !find(d3d9, "remixapi_DestroyPersistentInstance", v.destroy) || !find(d3d9, "rtxwater_CreateMovingMesh", v.moving_mesh) ||
      !find(d3d9, "rtxwater_DestroyMeshLater", v.forget) || !find(d3d9, "rtxwater_CreateMaterialLater", v.make)) {
    why = "the renderer is an older one";
    return false;
  }
  remixapi_InitializeLibraryInfo library{};
  library.sType = REMIXAPI_STRUCT_TYPE_INITIALIZE_LIBRARY_INFO;
  library.version = kApi;
  if (begin(&library, &v.api) != REMIXAPI_ERROR_CODE_SUCCESS || !v.api.CreateMeshBatched) {
    why = "the path tracer refused its interface";
    return false;
  }
  // Its interface is there before its device is, and Lua leaves the drops of before out as soon as this is open: first something that is drawn has to be taken.
  if (!v.material(0)) {
    why = "the path tracer takes no materials yet";
    return false;
  }
  return v.open = true;
}

bool View::colour(unsigned number, Vec thin) {
  auto& v = *impl_;
  number &= kMostColours - 1;
  if (!thin.valid(1)) return false;
  const Vec d = thin - v.thin[number];
  if (d.dot(d) < 1e-9f) return false;
  v.thin[number] = thin;
  v.materials[number] = nullptr;  // with the next mesh
  return true;
}

void View::style(float rough, float deep, float through) {
  auto& v = *impl_;
  v.rough = std::clamp(rough, .02f, 1.f);
  v.deep = std::clamp(deep, 0.f, 1.5f);
  v.through = std::clamp(through, 0.f, 1.5f);
  v.materials.fill(nullptr);
}

void View::moving(const Mesh& mesh) {
  auto& v = *impl_;
  if (v.open && (!mesh.empty() || v.flying.mesh)) v.show(v.flying, mesh, true);
}
void View::lying(const Mesh& mesh) {
  auto& v = *impl_;
  if (v.open && (!mesh.empty() || v.lying.mesh)) v.show(v.lying, mesh, false);
}
void View::hide() {
  auto& v = *impl_;
  if (!v.open) return;
  const Mesh none;
  if (v.flying.mesh || v.flying.instance) v.show(v.flying, none, true);
  if (v.lying.mesh || v.lying.instance) v.show(v.lying, none, false);
}

}  // namespace nl::fluid::blood
