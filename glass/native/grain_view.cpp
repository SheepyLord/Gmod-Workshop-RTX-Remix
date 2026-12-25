#include "grain_view.h"
#include <remix_c.h>
#include <chrono>
#include <cstring>
#include <filesystem>
#include <unordered_map>

namespace nl::glass {
namespace {
static_assert(sizeof(GrainVertex)==sizeof(remixapi_HardcodedVertex) && offsetof(GrainVertex,normal)==offsetof(remixapi_HardcodedVertex,normal) &&
  offsetof(GrainVertex,texcoord)==offsetof(remixapi_HardcodedVertex,texcoord) && offsetof(GrainVertex,color)==offsetof(remixapi_HardcodedVertex,color) &&
  offsetof(GrainVertex,previous)==offsetof(remixapi_HardcodedVertex,_pad1),"laid out like the renderer's vertex");
// Names of our own in the renderer's one space of handles.
constexpr std::uint64_t kMaterial=0x6e6c676c61737301ull,kWeb=0x6e6c676c61737310ull,kClearDice=0x6e6c676c61737302ull,kThin=0x6e6c676c61737303ull,kMesh=0x6e6c676c00000000ull;
using MovingMesh=int(*)(const void*,void**);
using MeshLater=int(*)(void*);
using MaterialLater=int(*)(const void*,void**);
// The renderer keeps one version for all its clients, the last one's (ADR 0445). RTX Water, the RTX fixes and the debug module say 0.1000.1, so this module
// says so too, and hands over surfaces as that version has them: without the two fields that 0.1000.4 put at their end.
constexpr std::uint64_t kApi=REMIXAPI_VERSION_MAKE(0,1000,1);
struct Surfaces {
  static constexpr std::size_t kOne=offsetof(remixapi_MeshInfoSurfaceTriangles,flags);
  static_assert(kOne==88,"as long as a surface of 0.1000.1");
  alignas(8) std::byte bytes[3*kOne]{};unsigned count=0;
  void add(const GrainMesh& m,const std::vector<std::uint32_t>& indices,remixapi_MaterialHandle of) {
    remixapi_MeshInfoSurfaceTriangles t{};t.vertices_values=reinterpret_cast<const remixapi_HardcodedVertex*>(m.vertices.data());t.vertices_count=m.vertices.size();
    t.indices_values=indices.data();t.indices_count=indices.size();t.material=of;std::memcpy(bytes+kOne*count++,&t,kOne);
  }
  const remixapi_MeshInfoSurfaceTriangles* all() const { return reinterpret_cast<const remixapi_MeshInfoSurfaceTriangles*>(bytes); }
};
template<class T> bool find(HMODULE module,const char* name,T& out) {
  out=reinterpret_cast<T>(reinterpret_cast<void*>(GetProcAddress(module,name)));return out!=nullptr;
}
}
struct GrainView::Impl {
  struct Shown { remixapi_MeshHandle mesh=nullptr;remixapi_PersistentInstanceHandle instance=0; };
  remixapi_Interface api{};
  PFN_remixapi_CreatePersistentInstance create=nullptr;
  PFN_remixapi_UpdatePersistentInstance update=nullptr;
  PFN_remixapi_DestroyPersistentInstance destroy=nullptr;
  MovingMesh moving_mesh=nullptr;
  MeshLater forget=nullptr;
  MaterialLater make=nullptr;
  remixapi_MaterialHandle material=nullptr,clear=nullptr,thin=nullptr;
  std::array<remixapi_MaterialHandle,8> webs{}; // of a sheet of tempered glass, by its tint
  std::wstring web,web_normal;
  std::unordered_map<std::uint64_t,Shown> squares,plates;
  std::unordered_map<std::uint32_t,Shown> loads; // what lies on things, each in its thing's own frame
  Shown moving;
  std::vector<Grains::Square> changed;
  std::vector<Grains::Load> loaded;
  GrainMesh mesh;
  // A mesh's name is free again only with the next picture, and a new map loads this module anew: never the names of the last one.
  std::uint64_t next=GetTickCount64()*4099;
  Stats stats;

  // False: it was refused, and what it showed before stays.
  bool build(const GrainMesh& m,bool moves,remixapi_MeshHandle& made) {
    if(!m.empty()) {
      Surfaces surfaces;
      if(!m.indices.empty())surfaces.add(m,m.indices,material);
      if(!m.clear_ones.empty())surfaces.add(m,m.clear_ones,clear?clear:material);
      if(!m.thin_ones.empty())surfaces.add(m,m.thin_ones,thin?thin:material);
      remixapi_MeshInfo info{};
      info.sType=REMIXAPI_STRUCT_TYPE_MESH_INFO;info.hash=kMesh|(next++&0xffffffffull);info.surfaces_values=surfaces.all();info.surfaces_count=surfaces.count;
      void* out=nullptr;
      const int result=moves?moving_mesh(&info,&out):static_cast<int>(api.CreateMeshBatched(&info,reinterpret_cast<remixapi_MeshHandle*>(&out)));
      if(result!=REMIXAPI_ERROR_CODE_SUCCESS || !out) { ++stats.refused;return false; }
      made=static_cast<remixapi_MeshHandle>(out);++stats.meshes;
    }
    return true;
  }
  void place(Shown& s,remixapi_MeshHandle body,const std::array<float,12>& at) {
    if(body) {
      remixapi_InstanceInfo info{};
      info.sType=REMIXAPI_STRUCT_TYPE_INSTANCE_INFO;info.mesh=body;info.doubleSided=1;
      for(unsigned r=0;r<3;++r)for(unsigned c=0;c<4;++c)info.transform.matrix[r][c]=at[r*4+c];
      const auto result=s.instance?update(s.instance,&info):create(&info,&s.instance);
      if(result!=REMIXAPI_ERROR_CODE_SUCCESS) { ++stats.refused;s.instance=0; }
    } else if(s.instance) { destroy(s.instance);s.instance=0; }
    if(s.mesh && s.mesh!=body)forget(s.mesh); // after its instance has gone on to the next one
    s.mesh=body;
  }
  void show(Shown& s,const GrainMesh& m,bool moves) {
    remixapi_MeshHandle made=nullptr;if(build(m,moves,made))place(s,made,{1,0,0,0,0,1,0,0,0,0,1,0});
  }
  void show(const Grains::Load& l) {
    if(l.gone && !loads.contains(l.thing))return;
    auto& s=loads[l.thing];remixapi_MeshHandle body=l.changed || l.gone?nullptr:s.mesh;
    if(l.changed && !l.gone && !build(l.mesh,false,body))body=s.mesh;
    if(body || l.gone || l.changed)place(s,body,l.place);
    if(!body && !s.instance)loads.erase(l.thing);
  }
  void hide() {
    for(auto& [k,s]:squares)show(s,{},false);
    for(auto& [k,s]:plates)show(s,{},false);
    for(auto& [k,s]:loads)show(s,{},false);
    squares.clear();plates.clear();loads.clear();show(moving,{},true);stats.squares=stats.moving=stats.plates=0;
  }
  // Clear dice in a net of white cracks; what is behind them breaks up in it (tools/glass/materials.py, craze).
  remixapi_MaterialHandle web_of(unsigned tint) {
    auto& m=webs[tint&7];if(m)return m;
    static constexpr float colours[8][4]={{.10f,.45f,.25f,48},{.04f,.42f,.16f,12},{.34f,.20f,.11f,8},{.18f,.19f,.20f,8},{.08f,.24f,.42f,12},{.10f,.45f,.25f,48},{.10f,.45f,.25f,48},{.10f,.45f,.25f,48}};
    remixapi_MaterialInfoTranslucentEXT glass{};
    glass.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_TRANSLUCENT_EXT;glass.refractiveIndex=1.517f;
    glass.transmittanceColor={colours[tint&7][0],colours[tint&7][1],colours[tint&7][2]};glass.transmittanceMeasurementDistance=colours[tint&7][3];
    glass.transmittanceTexture=web.c_str();glass.useDiffuseLayer=1;
    remixapi_MaterialInfo info{};
    info.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;info.pNext=&glass;info.hash=kWeb+(tint&7);info.normalTexture=web_normal.c_str();
    info.spriteSheetRow=info.spriteSheetCol=1;info.filterMode=1;info.wrapModeU=info.wrapModeV=1;
    void* made=nullptr;if(make(&info,&made)==REMIXAPI_ERROR_CODE_SUCCESS)m=static_cast<remixapi_MaterialHandle>(made);
    return m;
  }
  void show(const PlateShown& p) {
    const auto it=plates.find(p.key);
    if(p.gone || (p.changed && p.faces.indices.empty())) {
      if(it==plates.end())return;
      if(it->second.instance)destroy(it->second.instance);
      if(it->second.mesh)forget(it->second.mesh);
      plates.erase(it);return;
    }
    auto& s=it==plates.end()?plates[p.key]:it->second;auto body=s.mesh;
    if(p.changed || !body) {
      if(p.faces.indices.empty())return;
      Surfaces surfaces;surfaces.add(p.faces,p.faces.indices,web_of(p.tint));if(!p.edge.indices.empty())surfaces.add(p.edge,p.edge.indices,material);
      remixapi_MeshInfo info{};info.sType=REMIXAPI_STRUCT_TYPE_MESH_INFO;info.hash=kMesh|(next++&0xffffffffull);info.surfaces_values=surfaces.all();info.surfaces_count=surfaces.count;
      remixapi_MeshHandle made=nullptr;
      if(api.CreateMeshBatched(&info,&made)!=REMIXAPI_ERROR_CODE_SUCCESS || !made) { ++stats.refused;return; }
      ++stats.meshes;body=made;
    }
    remixapi_InstanceInfo info{};info.sType=REMIXAPI_STRUCT_TYPE_INSTANCE_INFO;info.mesh=body;info.doubleSided=0;
    for(unsigned r=0;r<3;++r)for(unsigned c=0;c<4;++c)info.transform.matrix[r][c]=p.place[r*4+c];
    const auto result=s.instance?update(s.instance,&info):create(&info,&s.instance);
    if(result!=REMIXAPI_ERROR_CODE_SUCCESS) { ++stats.refused;s.instance=0; }
    if(s.mesh && s.mesh!=body)forget(s.mesh);
    s.mesh=body;
  }
};
GrainView::GrainView():impl_(std::make_unique<Impl>()) {}
GrainView::~GrainView() { if(impl_->material)impl_->hide(); }
bool GrainView::opened() const { return impl_->material!=nullptr; }
GrainView::Stats GrainView::stats() const { return impl_->stats; }
bool GrainView::open(const std::wstring& pictures,std::string& why) {
  auto& v=*impl_;if(v.material)return true;
  const auto d3d9=GetModuleHandleW(L"d3d9.dll");
  PFN_remixapi_InitializeLibrary begin=nullptr;auto& make=v.make;
  if(!d3d9 || !find(d3d9,"remixapi_InitializeLibrary",begin)) { why="the path tracer does not run";return false; }
  if(!find(d3d9,"remixapi_CreatePersistentInstance",v.create) || !find(d3d9,"remixapi_UpdatePersistentInstance",v.update) ||
    !find(d3d9,"remixapi_DestroyPersistentInstance",v.destroy) || !find(d3d9,"rtxwater_CreateMovingMesh",v.moving_mesh) ||
    !find(d3d9,"rtxwater_DestroyMeshLater",v.forget) || !find(d3d9,"rtxwater_CreateMaterialLater",make)) { why="the renderer is an older one";return false; }
  remixapi_InitializeLibraryInfo library{};
  library.sType=REMIXAPI_STRUCT_TYPE_INITIALIZE_LIBRARY_INFO;
  library.version=kApi;
  if(const auto result=begin(&library,&v.api);result!=REMIXAPI_ERROR_CODE_SUCCESS || !v.api.CreateMeshBatched) {
    why="the path tracer refused its interface ("+std::to_string(static_cast<int>(result))+")";return false;
  }
  // The crumbs' own material (tools/glass/materials.py): thin and rough, half of the light on its back comes out in front.
  const std::filesystem::path folder(pictures);std::error_code ignored;
  const auto albedo=(folder/L"crumb.a.rtex.dds").wstring(),metal=(folder/L"crumb.m.rtex.dds").wstring(),rough=(folder/L"crumb.r.rtex.dds").wstring();
  const bool there=std::filesystem::exists(albedo,ignored) && std::filesystem::exists(metal,ignored) && std::filesystem::exists(rough,ignored);
  remixapi_MaterialInfoOpaqueSubsurfaceEXT light{};
  light.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_SUBSURFACE_EXT;light.subsurfaceTransmittanceColor={.74f,.84f,.80f};
  light.subsurfaceMeasurementDistance=1;light.subsurfaceSingleScatteringAlbedo={1,1,1};light.subsurfaceVolumetricAnisotropy=.35f;
  light.subsurfaceRadius={.5f,.5f,.5f};
  remixapi_MaterialInfoOpaqueEXT opaque{};
  opaque.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_OPAQUE_EXT;opaque.pNext=&light;
  opaque.albedoConstant={.9f,.965f,.94f};opaque.opacityConstant=1;opaque.roughnessConstant=.3f;opaque.metallicConstant=0;
  if(there) { opaque.roughnessTexture=rough.c_str();opaque.metallicTexture=metal.c_str(); }
  opaque.alphaTestType=7;opaque.textureScale_hasvalue=0; // always
  remixapi_MaterialInfo info{};
  info.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO;info.pNext=&opaque;info.hash=kMaterial;
  if(there)info.albedoTexture=albedo.c_str();
  info.spriteSheetRow=info.spriteSheetCol=1;info.filterMode=1;info.wrapModeU=info.wrapModeV=1;
  void* made=nullptr;
  if(const int result=make(&info,&made);result!=REMIXAPI_ERROR_CODE_SUCCESS || !made) {
    why="the path tracer refused the material ("+std::to_string(result)+")";return false;
  }
  // A die that is all glass, with a breath of green in its depth.
  remixapi_MaterialInfoTranslucentEXT glass{};
  glass.sType=REMIXAPI_STRUCT_TYPE_MATERIAL_INFO_TRANSLUCENT_EXT;glass.refractiveIndex=1.517f;glass.transmittanceColor={.10f,.45f,.25f};
  glass.transmittanceMeasurementDistance=8;info.pNext=&glass;info.hash=kClearDice;info.albedoTexture=nullptr;
  void* die=nullptr;if(make(&info,&die)==REMIXAPI_ERROR_CODE_SUCCESS)v.clear=static_cast<remixapi_MaterialHandle>(die);
  // And a splinter: one thin sheet that lets nearly all of it through.
  glass.transmittanceColor={.94f,.98f,.96f};glass.transmittanceMeasurementDistance=1;glass.thinWallThickness_hasvalue=1;glass.thinWallThickness_value=.1f;
  info.hash=kThin;void* splinter=nullptr;if(make(&info,&splinter)==REMIXAPI_ERROR_CODE_SUCCESS)v.thin=static_cast<remixapi_MaterialHandle>(splinter);
  v.web=(folder/L"craze.a.rtex.dds").wstring();v.web_normal=(folder/L"craze.n.rtex.dds").wstring();
  v.material=static_cast<remixapi_MaterialHandle>(made);return true;
}
void GrainView::show(std::span<const PlateShown> plates) {
  auto& v=*impl_;if(!v.material)return;
  for(const auto& p:plates)v.show(p);
  v.stats.plates=static_cast<unsigned>(v.plates.size());
}
void GrainView::hide() { if(impl_->material)impl_->hide(); }
void GrainView::show(Grains& grains) {
  auto& v=*impl_;if(!v.material)return;
  const auto start=std::chrono::steady_clock::now();
  grains.draw(v.changed,v.mesh);grains.draw_loads(v.loaded,v.mesh);
  // What came to lie is in its still mesh before it leaves the moving one, and what was woken in the moving one before it leaves
  // the still: a picture taken in between shows a die twice in its place, never none.
  for(auto& s:v.changed)if(!s.lost)v.show(v.squares[s.key],s.mesh,false);
  for(const auto& l:v.loaded)if(!l.lost)v.show(l);
  if(!v.mesh.empty() || v.moving.mesh)v.show(v.moving,v.mesh,true);
  for(auto& s:v.changed)if(s.lost) {
    v.show(v.squares[s.key],s.mesh,false);if(s.mesh.empty())v.squares.erase(s.key);
  }
  for(const auto& l:v.loaded)if(l.lost)v.show(l);
  v.changed.clear();v.loaded.clear();v.stats.squares=static_cast<unsigned>(v.squares.size()+v.loads.size());v.stats.moving=static_cast<unsigned>(v.mesh.vertices.size());
  v.stats.ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
}
}
