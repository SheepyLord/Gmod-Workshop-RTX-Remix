#include "optics.h"
#include "world.h"
#include <GarrysMod/Lua/Interface.h>
namespace nl::glass { int push_source_mesh(GarrysMod::Lua::ILuaBase* l,const SourceMesh& m); OpticsRenderer (*find_optics_renderer)()=optics_renderer; } // (both also of the tests)
#include <array>
#include <charconv>
#include <functional>
#include <cstring>
#include <limits>
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

// What SourceMesh answers to Lua (debris_grains.lua, take): which kind, its key, whether it takes the place of what the key had, whether no more of it follows, its
// origin (three), how far its corners lie from there, what one of their numbers is, and those. Not of this file alone: tests/test_binding.cpp calls it.
int nl::glass::push_source_mesh(GarrysMod::Lua::ILuaBase* l,const SourceMesh& m) {
  l->PushNumber(m.kind);l->PushNumber(static_cast<double>(m.key));l->PushBool(m.whole);l->PushBool(m.last);
  l->PushNumber(m.origin.x);l->PushNumber(m.origin.y);l->PushNumber(m.origin.z);l->PushNumber(m.reach);l->PushNumber(m.unit);
  l->PushString(m.quads.empty()?"":reinterpret_cast<const char*>(m.quads.data()),static_cast<unsigned>(m.quads.size()));return 10;
}
namespace {
using GarrysMod::Lua::ILuaBase;
namespace Type=GarrysMod::Lua::Type;
using namespace nl::glass;
std::unique_ptr<World> world;
ILuaBase* owner=nullptr;
struct MapReadScope {
  static inline bool reading=false;
  MapReadScope() { reading=true; }
  ~MapReadScope() { reading=false; }
};
void need(bool c,const char* message) { if(!c)throw Error(message); }
int absolute(ILuaBase* l,int index) { return index>0?index:l->Top()+index+1; }
void get(ILuaBase* l,int index,unsigned key) {
  index=absolute(l,index);l->PushNumber(key);l->RawGet(index);
}
void set(ILuaBase* l,int index,const char* key) {
  index=absolute(l,index);l->PushString(key);l->Insert(-2);l->RawSet(index);
}
void set(ILuaBase* l,int index,unsigned key) {
  index=absolute(l,index);l->PushNumber(key);l->Insert(-2);l->RawSet(index);
}
double number(ILuaBase* l,int index,double low,double high) {
  need(l->IsType(index,Type::Number),"expected number");const double n=l->GetNumber(index);
  need(std::isfinite(n) && n>=low && n<=high,"number outside allowed range");return n;
}
unsigned integer(ILuaBase* l,int index,unsigned low,unsigned high) {
  const double n=number(l,index,low,high);need(n==std::floor(n),"expected integer");return static_cast<unsigned>(n);
}
std::string string(ILuaBase* l,int index,unsigned limit) {
  need(l->IsType(index,Type::String),"expected string");unsigned len=0;const auto* text=l->GetString(index,&len);
  need(text && len>0 && len<=limit && !std::memchr(text,0,len),"invalid string length/NUL");return std::string(text,len);
}
V3 vector(ILuaBase* l,int index,float bound,bool angle=false) {
  V3 v;
  if(l->IsType(index,angle?Type::Angle:Type::Vector)) {
    const auto& source=angle?l->GetAngle(index):l->GetVector(index);v={source.x,source.y,source.z};
  } else {
    need(l->IsType(index,Type::Table),"expected Vector/Angle or three-number array");index=absolute(l,index);
    get(l,index,1);v.x=static_cast<float>(number(l,-1,-bound,bound));l->Pop();
    get(l,index,2);v.y=static_cast<float>(number(l,-1,-bound,bound));l->Pop();
    get(l,index,3);v.z=static_cast<float>(number(l,-1,-bound,bound));l->Pop();
  }
  need(v.valid(bound),"nonfinite/out-of-range vector");return v;
}
Hull hull(ILuaBase* l,int index,bool require_volume=true) {
  need(l->IsType(index,Type::Table),"expected hull point array");index=absolute(l,index);
  const int count=l->ObjLen(index);need(count>=4 && count<=static_cast<int>(kMaxHullPoints),"hull requires 4-256 points");
  Hull h;h.reserve(count);for(int i=1;i<=count;++i) { get(l,index,i);h.push_back(vector(l,-1,kCoordinateLimit));l->Pop(); }
  need(!require_volume || valid_hull(h),"flat/invalid hull");return h;
}
std::uint32_t id(ILuaBase* l,int index=1) { return integer(l,index,1,std::numeric_limits<std::uint32_t>::max()); }
World& active(ILuaBase* l) { need(l==owner && world!=nullptr,"nlglass is not initialized in this client realm");return *world; }
template<class F> int guarded(ILuaBase* l,F&& f) noexcept {
  const int top=l->Top();
  try {
    need(l==owner,"nlglass is client-only");
    need(!MapReadScope::reading,"nlglass is reading BSP collision data");
    return f();
  }
  catch(const std::exception& e) {
    if(l->Top()>top)l->Pop(l->Top()-top);l->PushNil();l->PushString(e.what());return 2;
  } catch(...) {
    if(l->Top()>top)l->Pop(l->Top()-top);l->PushNil();l->PushString("nlglass internal failure");return 2;
  }
}
int success(ILuaBase* l) { l->PushBool(true);return 1; }
int prop_table(ILuaBase* l,const std::vector<StaticProp>& props) {
  auto* LUA=l;LUA->CreateTable();unsigned index=0;
  for(const auto& p:props) {
    LUA->CreateTable();LUA->PushString(p.model.c_str());set(LUA,-2,"model");
    auto addvec=[&](V3 v,const char* field) {
      LUA->CreateTable();LUA->PushNumber(v.x);set(LUA,-2,1);LUA->PushNumber(v.y);set(LUA,-2,2);LUA->PushNumber(v.z);set(LUA,-2,3);set(LUA,-2,field);
    };
    addvec(p.position,"position");addvec(p.angles,"angles");LUA->PushNumber(p.solid);set(LUA,-2,"solid");
    LUA->PushNumber(p.scale);set(LUA,-2,"scale");set(LUA,-2,++index);
  }
  return 1;
}
std::span<const std::uint8_t> map_bytes(ILuaBase* l) {
  need(l->IsType(1,Type::String),"expected BSP byte string");unsigned len=0;
  const auto* data=l->GetString(1,&len);need(data && len<=kMaxMapBytes,"BSP input size limit");
  return {reinterpret_cast<const std::uint8_t*>(data),len};
}
LUA_FUNCTION_STATIC(Init) { return guarded(LUA,[&] {
  const auto budget=integer(LUA,1,1,kMaxBudget);const auto gravity=static_cast<float>(number(LUA,2,0,10000));
  world.reset();world=std::make_unique<World>(budget,gravity);return success(LUA);
}); }
LUA_FUNCTION_STATIC(LoadMap) { return guarded(LUA,[&] {
  auto& w=active(LUA);return prop_table(LUA,w.load_map(map_bytes(LUA)));
}); }
LUA_FUNCTION_STATIC(BeginLoadMap) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto bytes=map_bytes(LUA);w.begin_load({bytes.begin(),bytes.end()});return success(LUA);
}); }
LUA_FUNCTION_STATIC(BeginLoadMapFile) { return guarded(LUA,[&] {
  need(!active(LUA).busy(),"world worker is busy; poll before access");
  const auto size=number(LUA,1,0,9007199254740991.0);
  need(size==std::floor(size) && LUA->IsType(2,Type::Function),"expected BSP size and range reader");
  // The reader is a Lua function. Prevent it from opening a second import or replacing the world
  // while the first import holds its collision budget.
  MapReadScope reading;
  auto bytes=collect_bsp_collision(static_cast<std::size_t>(size),[&](std::size_t offset,std::span<std::uint8_t> out) {
    // Only this client-thread call touches Lua. Keep even a large lump's temporary Lua string small.
    while(!out.empty()) {
      const auto length=std::min<std::size_t>(out.size(),1024*1024);
      LUA->Push(2);LUA->PushNumber(static_cast<double>(offset));LUA->PushNumber(static_cast<double>(length));
      need(LUA->PCall(2,1,0)==0 && LUA->IsType(-1,Type::String),"cannot read BSP collision data from GAME");
      unsigned received=0;const char* data=LUA->GetString(-1,&received);
      need(data && received==length,"short BSP collision read from GAME");
      std::memcpy(out.data(),data,length);LUA->Pop();
      offset+=length;out=out.subspan(length);
    }
  });
  active(LUA).begin_load(std::move(bytes));return success(LUA);
}); }
LUA_FUNCTION_STATIC(PollLoadMap) { return guarded(LUA,[&] {
  std::vector<StaticProp> props;
  if(!active(LUA).poll_load(props)) { LUA->PushBool(false);return 1; }
  return prop_table(LUA,props);
}); }
LUA_FUNCTION_STATIC(AddModel) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto model=string(LUA,1,128);need(LUA->IsType(2,Type::Table),"expected convex array");
  const int count=LUA->ObjLen(2);need(count>0 && count<=128,"prop model requires 1-128 convexes");
  std::vector<Hull> convexes;convexes.reserve(count);
  for(int i=1;i<=count;++i) { get(LUA,2,i);convexes.push_back(hull(LUA,-1,false));LUA->Pop(); }
  LUA->PushBool(w.add_model(model,convexes));return 1;
}); }
LUA_FUNCTION_STATIC(AddProp) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto model=string(LUA,1,128);const auto p=vector(LUA,2,kCoordinateLimit),a=vector(LUA,3,36000,true);
  LUA->PushBool(w.add_prop(model,p,a,static_cast<float>(number(LUA,4,.001,16))));return 1;
}); }
LUA_FUNCTION_STATIC(FinishWorld) { return guarded(LUA,[&] { active(LUA).finish();return success(LUA); }); }
LUA_FUNCTION_STATIC(BeginFinishWorld) { return guarded(LUA,[&] { active(LUA).begin_finish();return success(LUA); }); }
LUA_FUNCTION_STATIC(PollFinishWorld) { return guarded(LUA,[&] { LUA->PushBool(active(LUA).poll_finish());return 1; }); }
LUA_FUNCTION_STATIC(Spawn) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto points=hull(LUA,1);const auto p=vector(LUA,2,kCoordinateLimit),a=vector(LUA,3,36000,true);
  const auto v=vector(LUA,4,100000),spin=vector(LUA,5,36000);
  const float minimum=LUA->Top()>=6?static_cast<float>(number(LUA,6,1,64)):4;
  LUA->PushNumber(w.spawn(points,p,a,v,spin,minimum));return 1;
}); }
LUA_FUNCTION_STATIC(SpawnGroup) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table),"expected group hulls");
  const auto n=LUA->ObjLen(1);need(n>=2 && n<=8,"group hull count limit");
  std::vector<Hull> hulls;std::size_t points=0;
  for(int i=1;i<=n;++i) {
    get(LUA,1,i);auto h=hull(LUA,-1);LUA->Pop();points+=h.size();need(points<=512,"group point limit");hulls.push_back(std::move(h));
  }
  const auto p=vector(LUA,2,kCoordinateLimit),a=vector(LUA,3,36000,true),v=vector(LUA,4,100000),spin=vector(LUA,5,36000);
  LUA->PushNumber(w.spawn_group(hulls,p,a,v,spin));return 1;
}); }
LUA_FUNCTION_STATIC(Remove) { return guarded(LUA,[&] { LUA->PushBool(active(LUA).remove(id(LUA)));return 1; }); }
LUA_FUNCTION_STATIC(Impulse) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto origin=vector(LUA,1,kCoordinateLimit);
  const auto radius=static_cast<float>(number(LUA,2,.001,131072)),speed=static_cast<float>(number(LUA,3,0,100000));
  w.impulse(origin,radius,speed);return success(LUA);
}); }
LUA_FUNCTION_STATIC(SetCollide) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Bool),"expected collide boolean");active(LUA).set_collide(LUA->GetBool(1));return success(LUA);
}); }
LUA_FUNCTION_STATIC(SetGravity) { return guarded(LUA,[&] {
  active(LUA).set_gravity(static_cast<float>(number(LUA,1,0,10000)));return success(LUA);
}); }
void push_vector(ILuaBase* l,V3 v) {
  l->CreateTable();const double values[]{v.x,v.y,v.z};
  for(unsigned i=0;i<3;++i) { l->PushNumber(values[i]);set(l,-2,i+1); }
}
LUA_FUNCTION_STATIC(SetInteraction) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Bool),"expected interaction boolean");active(LUA).set_interaction(LUA->GetBool(1));return success(LUA);
}); }
LUA_FUNCTION_STATIC(SetSounds) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Bool),"expected sound boolean");active(LUA).set_sounds(LUA->GetBool(1));return success(LUA);
}); }
LUA_FUNCTION_STATIC(ReadSounds) { return guarded(LUA,[&] {
  const auto events=active(LUA).take_sounds();if(events.empty()) { LUA->PushBool(false);return 1; }
  LUA->CreateTable();unsigned i=0;
  for(const auto& e:events) {
    LUA->CreateTable();LUA->PushNumber(e.id);set(LUA,-2,1);push_vector(LUA,e.position);set(LUA,-2,2);
    LUA->PushNumber(e.speed);set(LUA,-2,3);LUA->PushNumber(e.mass);set(LUA,-2,4);LUA->PushNumber(e.kind);set(LUA,-2,5);set(LUA,-2,++i);
  }
  return 1;
}); }
LUA_FUNCTION_STATIC(ReadMotion) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table),"expected piece ids");
  const int n=LUA->ObjLen(1);need(n>=0 && n<=256,"motion diagnostic limit");
  std::vector<std::pair<std::uint32_t,Motion>> rows;rows.reserve(n);
  for(int i=1;i<=n;++i) { get(LUA,1,i);const auto token=id(LUA,-1);LUA->Pop();rows.emplace_back(token,w.motion(token)); }
  LUA->CreateTable();unsigned i=0;
  for(const auto& [token,m]:rows) {
    LUA->CreateTable();LUA->PushNumber(token);set(LUA,-2,1);push_vector(LUA,m.position);set(LUA,-2,2);
    push_vector(LUA,m.velocity);set(LUA,-2,3);push_vector(LUA,m.spin);set(LUA,-2,4);set(LUA,-2,++i);
  }
  return 1;
}); }
LUA_FUNCTION_STATIC(SetCollisionFlags) { return guarded(LUA,[&] {
  active(LUA).set_collision_flags(integer(LUA,1,0,31));return success(LUA);
}); }
LUA_FUNCTION_STATIC(SyncBodies) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table),"expected scene snapshot");
  const int count=LUA->ObjLen(1);need(count>=0 && count<=static_cast<int>(kMaxSceneBodies),"scene body limit");
  const auto dt=number(LUA,2,.001,.25);std::vector<SceneBody> bodies;bodies.reserve(count);unsigned cooks=0;
  for(int i=1;i<=count;++i) {
    get(LUA,1,i);need(LUA->IsType(-1,Type::Table),"expected scene row");const int row=LUA->Top();SceneBody s;
    get(LUA,row,1);s.key=integer(LUA,-1,1,0xffffffffu);LUA->Pop();
    get(LUA,row,2);s.position=vector(LUA,-1,kCoordinateLimit);LUA->Pop();
    get(LUA,row,3);s.angles=vector(LUA,-1,36000,true);LUA->Pop();
    get(LUA,row,4);s.half=vector(LUA,-1,1024);LUA->Pop();
    get(LUA,row,5);s.mass=static_cast<float>(number(LUA,-1,.01,50000));LUA->Pop();
    get(LUA,row,6);
    if(!LUA->IsType(-1,Type::Nil)) {
      need(LUA->IsType(-1,Type::Table) && ++cooks<=2,"scene cooking budget exceeded");
      const auto n=LUA->ObjLen(-1);need(n>0 && n<=16,"scene convex count limit");const int convexes=LUA->Top();
      unsigned points=0;
      for(int j=1;j<=n;++j) {
        get(LUA,convexes,j);auto h=hull(LUA,-1);LUA->Pop();points+=static_cast<unsigned>(h.size());need(points<=512,"scene point limit");
        if(valid_hull(h))s.convexes.push_back(std::move(h)); // (a flat one is left out, the others stand for the thing)
      }
    }
    LUA->Pop();get(LUA,row,7);s.velocity=vector(LUA,-1,100000);LUA->Pop();
    get(LUA,row,8);if(!LUA->IsType(-1,Type::Nil))s.kind=integer(LUA,-1,1,16);
    LUA->Pop();get(LUA,row,9);if(!LUA->IsType(-1,Type::Nil))s.thing=integer(LUA,-1,0,0xffffffffu); // loose glass may lie on it
    LUA->Pop();get(LUA,row,10);if(!LUA->IsType(-1,Type::Nil))s.looks=integer(LUA,-1,0,0xffffffffu); // and what one sees of it
    LUA->Pop(2);bodies.push_back(std::move(s));
  }
  if(LUA->Top()>=3 && LUA->IsType(3,Type::Table)) { // what is no longer there
    const int n=std::min(LUA->ObjLen(3),256);std::vector<std::uint32_t> gone;gone.reserve(std::max(0,n));
    for(int i=1;i<=n;++i) { get(LUA,3,i);gone.push_back(integer(LUA,-1,1,0xffffffffu));LUA->Pop(); }
    w.grains_lost(gone);
  }
  LUA->PushNumber(w.sync_bodies(bodies,dt));return 1;
}); }
LUA_FUNCTION_STATIC(ReadRegions) { return guarded(LUA,[&] {
  const auto focus=LUA->Top()?vector(LUA,1,kCoordinateLimit):V3{};
  const auto regions=active(LUA).regions(focus);LUA->CreateTable();unsigned i=0;
  for(const auto& r:regions) {
    LUA->CreateTable();push_vector(LUA,r.minimum);set(LUA,-2,1);push_vector(LUA,r.maximum);set(LUA,-2,2);set(LUA,-2,++i);
  }
  return 1;
}); }
LUA_FUNCTION_STATIC(MeleeCast) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto from=vector(LUA,1,kCoordinateLimit),to=vector(LUA,2,kCoordinateLimit);
  const auto energy=static_cast<float>(number(LUA,3,0,1e9)),speed=static_cast<float>(number(LUA,4,0,2000));
  LUA->PushNumber(w.melee(from,to,energy,speed,static_cast<float>(number(LUA,5,1,16))));return 1;
}); }
LUA_FUNCTION_STATIC(ReadDamage) { return guarded(LUA,[&] {
  const auto events=active(LUA).take_damage();if(events.empty()) { LUA->PushBool(false);return 1; }
  LUA->CreateTable();unsigned i=0;
  for(const auto& e:events) {
    LUA->CreateTable();LUA->PushNumber(e.id);set(LUA,-2,1);LUA->PushNumber(e.energy);set(LUA,-2,2);
    LUA->PushNumber(e.kinds);set(LUA,-2,3);set(LUA,-2,++i);
  }
  return 1;
}); }
LUA_FUNCTION_STATIC(Ray) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto from=vector(LUA,1,kCoordinateLimit),to=vector(LUA,2,kCoordinateLimit);
  const float energy=static_cast<float>(number(LUA,3,0,1e9)),speed=static_cast<float>(number(LUA,4,0,2000));
  LUA->PushNumber(w.ray(from,to,energy,speed));return 1;
}); }
LUA_FUNCTION_STATIC(Split) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto token=id(LUA);const auto minimum=static_cast<float>(number(LUA,2,1,64));
  const auto maximum=LUA->Top()>=3?integer(LUA,3,2,6):6;
  const auto fragments=w.split(token,minimum,maximum);if(fragments.empty()) { LUA->PushBool(false);return 1; }
  LUA->CreateTable();unsigned i=0;
  for(const auto& f:fragments) {
    LUA->CreateTable();LUA->PushNumber(f.id);set(LUA,-2,"id");LUA->PushNumber(f.thickness);set(LUA,-2,"thickness");
    push_vector(LUA,f.position);set(LUA,-2,"position");push_vector(LUA,f.angles);set(LUA,-2,"angles");
    push_vector(LUA,f.velocity);set(LUA,-2,"velocity");push_vector(LUA,f.spin);set(LUA,-2,"spin");
    LUA->CreateTable();unsigned vertex=0;
    for(auto p:f.polygon) {
      LUA->CreateTable();LUA->PushNumber(p.x);set(LUA,-2,1);LUA->PushNumber(p.y);set(LUA,-2,2);set(LUA,-2,++vertex);
    }
    set(LUA,-2,"poly");set(LUA,-2,++i);
  }
  return 1;
}); }
LUA_FUNCTION_STATIC(CanSplit) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto token=id(LUA);const float minimum=static_cast<float>(number(LUA,2,1,64));
  LUA->PushBool(w.can_split(token,minimum));return 1;
}); }
LUA_FUNCTION_STATIC(Step) { return guarded(LUA,[&] { active(LUA).step(number(LUA,1,0,10));return success(LUA); }); }
LUA_FUNCTION_STATIC(BeginStep) { return guarded(LUA,[&] { active(LUA).begin_step(number(LUA,1,0,10));return success(LUA); }); }
LUA_FUNCTION_STATIC(PollStep) { return guarded(LUA,[&] { LUA->PushBool(active(LUA).poll_step());return 1; }); }
LUA_FUNCTION_STATIC(ReadPoses) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table) && LUA->IsType(2,Type::Table),"expected reusable poses and changed-id tables");
  const auto poses=w.poses();
  for(const auto& p:poses) {
    get(LUA,1,p.id);need(LUA->IsType(-1,Type::Table),"missing reusable pose row for live id");LUA->Pop();
  }
  unsigned count=0;
  for(const auto& p:poses) {
    get(LUA,1,p.id);
    const double fields[]{p.position.x,p.position.y,p.position.z,p.angles.x,p.angles.y,p.angles.z};
    for(unsigned i=0;i<6;++i) { LUA->PushNumber(fields[i]);set(LUA,-2,i+1); }
    LUA->PushBool(p.sleeping);set(LUA,-2,7);LUA->Pop();LUA->PushNumber(p.id);set(LUA,2,++count);
  }
  LUA->PushNumber(count);return 1;
}); }
// Loose glass. The pictures are looked for beside this module, never where a caller says: <game>/garrysmod/lua/bin/<module>.
std::wstring pictures() {
  HMODULE self=nullptr;std::array<wchar_t,1024> path{};
  if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,reinterpret_cast<LPCWSTR>(&pictures),&self))return {};
  const auto n=GetModuleFileNameW(self,path.data(),static_cast<DWORD>(path.size()));if(!n || n==path.size())return {};
  std::wstring root(path.data(),n);
  for(int i=0;i<4;++i) { const auto cut=root.find_last_of(L"\\/");if(cut==std::wstring::npos)return {};root.resize(cut); }
  return root+L"\\rtx-remix\\mods\\nlglass_rtx\\textures";
}
LUA_FUNCTION_STATIC(OpenGrains) { return guarded(LUA,[&] {
  std::string why;if(!active(LUA).grains_open(pictures(),why))throw Error(why.empty()?"the loose glass cannot be drawn":why);
  return success(LUA);
}); }
// One flat table, eleven numbers a grain: place, velocity, size, 0 for a die or 1 for a flake, look, how much longer than wide, and
// the seconds until it is gone (0: it stays).
LUA_FUNCTION_STATIC(AddGrains) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table),"expected grains");const auto n=integer(LUA,2,0,2048);
  std::vector<Grain> grains(n);
  for(unsigned i=0;i<n;++i) {
    float v[11];for(unsigned k=0;k<11;++k) { get(LUA,1,i*11+k+1);v[k]=static_cast<float>(number(LUA,-1,-131072,131072));LUA->Pop(); }
    auto& g=grains[i];g.position={v[0],v[1],v[2]};g.velocity={v[3],v[4],v[5]};g.size=v[6];g.shape=v[7]>0?GrainShape::Flake:GrainShape::Die;
    g.look=static_cast<std::uint8_t>(std::clamp(v[8],1.0f,4.0f));g.longer=std::max(1.0f,v[9]);g.gone=std::max(0.0f,v[10]);
  }
  w.grains_add(grains);return success(LUA);
}); }
LUA_FUNCTION_STATIC(ViewGrains) { return guarded(LUA,[&] {
  active(LUA).grains_view(vector(LUA,1,kCoordinateLimit),static_cast<float>(number(LUA,2,0,86400)),integer(LUA,3,0,kMostLying),static_cast<float>(number(LUA,4,0,4)));return success(LUA);
}); }
// What one sees of a model (its triangles, nine numbers each, in its own frame), under a number that SyncBodies may then give for a thing.
LUA_FUNCTION_STATIC(AddLooks) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto number_of=integer(LUA,1,1,0xffffffffu);need(LUA->IsType(2,Type::Table),"expected the corners of triangles");
  const int count=LUA->ObjLen(2);need(count>=9 && count%9==0 && count<=static_cast<int>(kMostLooks*9),"invalid count of corners");
  std::vector<V3> corners(static_cast<std::size_t>(count/3));
  for(int i=0;i<count;++i) { get(LUA,2,i+1);const auto v=static_cast<float>(number(LUA,-1,-4096,4096));LUA->Pop();auto& p=corners[static_cast<std::size_t>(i/3)];(i%3==0?p.x:i%3==1?p.y:p.z)=v; }
  LUA->PushBool(w.add_looks(number_of,std::move(corners)));return 1;
}); }
LUA_FUNCTION_STATIC(Shed) { return guarded(LUA,[&] {
  active(LUA).shed(id(LUA),integer(LUA,2,0,256),static_cast<float>(number(LUA,3,0,2000)));return success(LUA);
}); }
// A pane of tempered glass comes down (sheet.h). Its outline as flat numbers x, y; its place and angles; the blow in its own axes: x, y, the push (three),
// speed, 1 for a bullet, then x, y, radius of each part that came through; then thickness, how thick it is drawn, tint, dice, seed. False: do it the old way.
LUA_FUNCTION_STATIC(Sheet) { return guarded(LUA,[&] {
  auto& w=active(LUA);need(LUA->IsType(1,Type::Table) && LUA->IsType(4,Type::Table) && LUA->IsType(5,Type::Table),"expected a sheet");
  auto read=[&](int table,int i,double low,double high) { get(LUA,table,i);const auto v=number(LUA,-1,low,high);LUA->Pop();return static_cast<float>(v); };
  SheetInfo info;const int corners=LUA->ObjLen(1),blows=LUA->ObjLen(4);
  need(corners>=6 && corners<=128 && corners%2==0 && blows>=7 && (blows-7)%3==0 && blows<=7+16*3,"invalid sheet");
  for(int i=0;i<corners;i+=2)info.outline.push_back({read(1,i+1,-2048,2048),read(1,i+2,-2048,2048)});
  info.origin=vector(LUA,2,kCoordinateLimit);info.angles=vector(LUA,3,36000,true);
  auto& b=info.blow;b.at={read(4,1,-4096,4096),read(4,2,-4096,4096)};b.push={read(4,3,-1.01,1.01),read(4,4,-1.01,1.01),read(4,5,-1.01,1.01)};
  b.speed=read(4,6,0,100000);b.sharp=read(4,7,0,1)>0;
  for(int i=8;i<=blows;i+=3)b.parts[b.count++]={read(4,i,-4096,4096),read(4,i+1,-4096,4096),read(4,i+2,0,4096)};
  info.thickness=read(5,1,.05,16);info.drawn=read(5,2,.02,8);info.tint=static_cast<unsigned>(read(5,3,0,7));info.dice=static_cast<unsigned>(read(5,4,0,20000));
  get(LUA,5,5);info.seed=static_cast<std::uint32_t>(number(LUA,-1,0,4294967295.0));LUA->Pop();
  if(LUA->ObjLen(5)>=6)info.swell=read(5,6,1,2);
  LUA->PushBool(w.sheet(std::move(info)));return 1;
}); }
// Whether another step is wanted for them; what happened since the last time: rows of kind, place, how many, how heavy, whose; how many lie; how many of those lie on things.
LUA_FUNCTION_STATIC(ReadGrains) { return guarded(LUA,[&] {
  auto& w=active(LUA);LUA->PushBool(w.grains_busy());
  const auto events=w.take_grain_events();const auto s=w.stats();
  if(events.empty()) { LUA->PushBool(false);LUA->PushNumber(s.grains_lying);LUA->PushNumber(s.grains_carried);return 4; }
  LUA->CreateTable();unsigned i=0;
  for(const auto& e:events) {
    LUA->CreateTable();LUA->PushNumber(e.kind);set(LUA,-2,1);push_vector(LUA,e.position);set(LUA,-2,2);
    LUA->PushNumber(e.count);set(LUA,-2,3);LUA->PushNumber(e.mass);set(LUA,-2,4);LUA->PushNumber(e.key);set(LUA,-2,5);set(LUA,-2,++i);
  }
  LUA->PushNumber(s.grains_lying);LUA->PushNumber(s.grains_carried);return 4;
}); }
// What Source is shown of loose glass and of sheets (world.h). Only while it draws the world; the path tracer needs none of these.
LUA_FUNCTION_STATIC(SourceView) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Bool),"expected whether Source is shown the glass");active(LUA).source_view(LUA->GetBool(1));return success(LUA);
}); }
LUA_FUNCTION_STATIC(SourceChanges) { return guarded(LUA,[&] { LUA->PushNumber(active(LUA).source_changes());return 1; }); }
LUA_FUNCTION_STATIC(SourcePlan) { return guarded(LUA,[&] {
  auto& w=active(LUA);const auto eye=vector(LUA,1,kCoordinateLimit),ahead=vector(LUA,2,2);
  LUA->PushNumber(w.source_plan(eye,ahead,number(LUA,3,-1e12,1e12),integer(LUA,4,0,kMostAwake)));return 1;
}); }
LUA_FUNCTION_STATIC(NextSourceMesh) { return guarded(LUA,[&] {
  static SourceMesh m;return active(LUA).source_mesh(m,integer(LUA,1,0,8191))?nl::glass::push_source_mesh(LUA,m):0;
}); }
// Where plates and things are now that have moved since the last time: two strings (Grains::Placed::pack).
LUA_FUNCTION_STATIC(SourcePlaces) { return guarded(LUA,[&] {
  static std::vector<Grains::Placed> plates,things;active(LUA).source_places(plates,things);
  for(const auto* all:{&plates,&things}) {
    std::vector<std::uint8_t> o;o.reserve(all->size()*34);for(const auto& p:*all)p.pack(o);
    LUA->PushString(o.empty()?"":reinterpret_cast<const char*>(o.data()),static_cast<unsigned>(o.size()));
  }
  return 2;
}); }
LUA_FUNCTION_STATIC(IsSleeping) { return guarded(LUA,[&] { LUA->PushBool(active(LUA).sleeping(id(LUA)));return 1; }); }
LUA_FUNCTION_STATIC(ReadStats) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Table),"expected reusable statistics table");const auto s=active(LUA).stats();
  auto add=[&](const char* key,double v) { LUA->PushNumber(v);set(LUA,1,key); };
  add("live",s.live);add("awake",s.awake);add("statics",s.statics);add("models",s.models);add("workers",s.workers);
  add("substeps",s.substeps);add("step_ms",s.step_ms);add("dropped_seconds",s.dropped_seconds);
  add("brushes",s.brushes);add("skipped_brushes",s.skipped_brushes);
  add("refused_brushes",s.refused_brushes);add("refused_convexes",s.refused_convexes);
  add("refused_meshes",s.refused_meshes);add("skipped_props",s.skipped_props);
  add("contact_overflows",s.contact_overflows);add("manifold_overflows",s.manifold_overflows);
  add("pair_overflows",s.pair_overflows);add("constraint_overflows",s.constraint_overflows);
  add("temp_reserved_bytes",static_cast<double>(s.temp_reserved_bytes));add("temp_peak_bytes",static_cast<double>(s.temp_peak_bytes));
  add("pose_visits",s.pose_visits);
  add("scene_bodies",s.scene_bodies);add("scene_moves",s.scene_moves);add("scene_cooks",s.scene_cooks);
  add("scene_sweeps",s.scene_sweeps);add("scene_sweep_hits",s.scene_sweep_hits);add("scene_sweep_limited",s.scene_sweep_limited);
  add("damage_dropped",s.damage_dropped);add("ray_hits",s.ray_hits);add("splits",s.splits);
  add("collision_flags",s.collision_flags);
  add("melee_hits",s.melee_hits);add("melee_limited",s.melee_limited);
  add("sound_events",s.sound_events);add("sound_dropped",s.sound_dropped);
  add("water_volumes",s.water_volumes);add("water_tests",s.water_tests);add("water_applied",s.water_applied);
  add("water_entries",s.water_entries);add("water_ms",s.water_ms);add("overlap_suppressed",s.overlap_suppressed);
  add("grains_awake",s.grains_awake);add("grains_lying",s.grains_lying);add("grains_carried",s.grains_carried);add("plates",s.plates);add("grain_ms",s.grain_ms);add("grain_draw_ms",s.grain_draw_ms);
  add("grain_squares",s.grain_squares);add("grain_refused",s.grain_refused);
  LUA->PushBool(s.interaction);set(LUA,1,"interaction");
  LUA->PushBool(s.ready);set(LUA,1,"ready");LUA->PushBool(s.busy);set(LUA,1,"busy");return success(LUA);
}); }
// The texture that a look is drawn with: the number of a slot, or a hash of one's own as text, in sixteen hexadecimal digits at most after 0x, or decimal.
std::uint64_t optic_texture(ILuaBase* l,int index) {
  if(l->IsType(index,Type::Number))return optic_slot(integer(l,index,0,kOpticSlots-1));
  const auto text=string(l,index,20);const bool hex=text.size()>2 && text[0]=='0' && (text[1]=='x' || text[1]=='X');
  std::uint64_t value=0;const auto* first=text.data()+(hex?2:0);const auto* last=text.data()+text.size();
  const auto read=std::from_chars(first,last,value,hex?16:10);
  need(read.ec==std::errc{} && read.ptr==last && value!=0,"expected a slot or a texture hash");return value;
}
// What each look is made of: rows of texture, flags, index, dispersion, red, green, blue, units until that colour, roughness, wall (nlglass/optics.lua, X.Numbers).
// The whole list each time. True, or nothing, why not, and whether it may work later. It needs no world of broken glass.
LUA_FUNCTION_STATIC(SetOptics) { return guarded(LUA,[&] {
  need(LUA->IsType(1,Type::Table),"expected the looks");const int count=LUA->ObjLen(1);
  need(count>=0 && count<=static_cast<int>(RTXOPTICS_MATERIALS),"too many looks");
  std::vector<rtxoptics_Material> all;all.reserve(static_cast<std::size_t>(count));
  for(int i=1;i<=count;++i) {
    get(LUA,1,i);need(LUA->IsType(-1,Type::Table),"expected a look");const int row=LUA->Top();
    rtxoptics_Material m{};m.structSize=sizeof m;
    get(LUA,row,1);m.texture=optic_texture(LUA,LUA->Top());LUA->Pop();
    get(LUA,row,2);m.flags=integer(LUA,LUA->Top(),0,RTXOPTICS_METAL|RTXOPTICS_NO_CAUSTICS);LUA->Pop();
    auto read=[&](unsigned key,double low,double high) { get(LUA,row,key);const auto v=static_cast<float>(number(LUA,LUA->Top(),low,high));LUA->Pop();return v; };
    m.refractiveIndex=read(3,1,3);m.dispersion=read(4,0,.2);
    for(unsigned c=0;c<3;++c)m.color[c]=read(5+c,0,1);
    m.distance=read(8,.001,1e6);m.roughness=read(9,0,1);m.wall=read(10,0,1024);
    LUA->Pop();all.push_back(m);
  }
  std::string why;bool later=false;
  if(optics_send(all,find_optics_renderer(),why,later))return success(LUA);
  LUA->PushNil();LUA->PushString(why.c_str());LUA->PushBool(later);return 3;
}); }
LUA_FUNCTION_STATIC(Clear) { return guarded(LUA,[&] { active(LUA).clear();return success(LUA); }); }
LUA_FUNCTION_STATIC(Shutdown) { return guarded(LUA,[&] { world.reset();return success(LUA); }); }
}
GMOD_MODULE_OPEN() {
  // Raw realm lookup avoids any server-installed _G metamethods.
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);LUA->PushString("CLIENT");LUA->RawGet(-2);
  const bool client=LUA->IsType(-1,Type::Bool) && LUA->GetBool(-1);LUA->Pop(2);
  if(!client || (owner && owner!=LUA)) { LUA->PushNil();return 1; }
  owner=LUA;
  return guarded(LUA,[&] {
    LUA->CreateTable();
    const std::pair<const char*,GarrysMod::Lua::CFunc> functions[]{
      {"Init",Init},{"LoadMap",LoadMap},{"AddModel",AddModel},{"AddProp",AddProp},{"FinishWorld",FinishWorld},
      {"BeginLoadMap",BeginLoadMap},{"BeginLoadMapFile",BeginLoadMapFile},{"PollLoadMap",PollLoadMap},{"BeginFinishWorld",BeginFinishWorld},{"PollFinishWorld",PollFinishWorld},
      {"BeginStep",BeginStep},{"PollStep",PollStep},
      {"SetInteraction",SetInteraction},{"SetCollisionFlags",SetCollisionFlags},{"SyncBodies",SyncBodies},{"AddLooks",AddLooks},{"ReadRegions",ReadRegions},
      {"ReadDamage",ReadDamage},{"Ray",Ray},{"Melee",MeleeCast},{"Split",Split},{"CanSplit",CanSplit},
      {"GrainOpen",OpenGrains},{"GrainAdd",AddGrains},{"GrainView",ViewGrains},{"Sheet",Sheet},{"Shed",Shed},{"ReadGrains",ReadGrains},
      {"SourceView",SourceView},{"SourceChanges",SourceChanges},{"SourcePlan",SourcePlan},{"SourceMesh",NextSourceMesh},{"SourcePlaces",SourcePlaces},
      {"SetSounds",SetSounds},{"ReadSounds",ReadSounds},{"ReadMotion",ReadMotion},{"SetOptics",SetOptics},
      {"Spawn",Spawn},{"SpawnGroup",SpawnGroup},{"Remove",Remove},{"Impulse",Impulse},{"SetCollide",SetCollide},{"SetGravity",SetGravity},
      {"Step",Step},{"ReadPoses",ReadPoses},{"IsSleeping",IsSleeping},{"Stats",ReadStats},{"Clear",Clear},{"Shutdown",Shutdown}};
    for(const auto& [name,fn]:functions) { LUA->PushCFunction(fn);set(LUA,-2,name); }
    LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);LUA->PushString("nlglass");LUA->Push(-3);LUA->RawSet(-3);LUA->Pop();
    return 1;
  });
}
GMOD_MODULE_CLOSE() {
  if(LUA==owner) { world.reset();owner=nullptr; }return 0;
}
