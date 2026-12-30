// The looks of "Glass & Optics" on their way to the renderer: the slots' names, and every row checked before it goes on.
#include "fake_lua.h"
#include "nl_test.h"
#include "optics.h"
#include <set>
#include <vector>

extern "C" int gmod13_open(lua_State*);
extern "C" int gmod13_close(lua_State*);
namespace nl::glass { extern OpticsRenderer (*find_optics_renderer)(); }
using namespace nl::glass::test;
namespace {
std::vector<rtxoptics_Material> told;unsigned calls=0;int answer=RTXOPTICS_OK;
std::uint32_t version() { return RTXOPTICS_API_VERSION; }
int take(const rtxoptics_Material* all,std::uint32_t count) { ++calls;told.assign(all,all+count);return answer; }
nl::glass::OpticsRenderer there() { return {version,take}; }
nl::glass::OpticsRenderer missing() { return {}; }
struct Client {
  Lua lua;lua_State state{};Value api;
  explicit Client(nl::glass::OpticsRenderer (*renderer)()) {
    nl::glass::find_optics_renderer=renderer;told.clear();calls=0;answer=RTXOPTICS_OK;
    state.luabase=&lua;(*lua.globals.table)["sCLIENT"]=Value::boolean(true);
    if(gmod13_open(&state)!=1)throw std::runtime_error("module open failed");
    api=lua.at(-1);lua.stack.clear();
  }
  ~Client() { gmod13_close(&state);nl::glass::find_optics_renderer=nl::glass::optics_renderer; }
  std::vector<Value> set(Value rows) {
    lua.stack={std::move(rows)};const int returns=api.table->at("sSetOptics").f(&state);
    if(lua.Top()!=1+returns)throw std::runtime_error("binding stack imbalance");
    return {lua.stack.end()-returns,lua.stack.end()};
  }
};
Value num(double v) { return Value::num(v); }
Value row(Value texture,double flags=0,double index=1.517,double dispersion=.0081,double red=.9,double distance=200,double rough=0,double wall=0) {
  return Value::array({std::move(texture),num(flags),num(index),num(dispersion),num(red),num(1),num(.5),num(distance),num(rough),num(wall)});
}
bool refused(const std::vector<Value>& v) { return v.size()>=2 && v[0].type==Type::Nil && v[1].type==Type::String; }
}
TEST_CASE("every slot has a texture name of its own") {
  std::set<std::uint64_t> seen;for(unsigned i=0;i<nl::glass::kOpticSlots;++i)seen.insert(nl::glass::optic_slot(i));
  CHECK(seen.size()==std::size_t(nl::glass::kOpticSlots));CHECK(!seen.contains(0));CHECK(nl::glass::optic_slot(nl::glass::kOpticSlots)==std::uint64_t(0));
}
TEST_CASE("the looks reach the renderer as they were written, by slot or by hash") {
  Client c(there);
  auto got=c.set(Value::array({row(num(5)),row(Value::text("0xFEDCBA9876543210"),RTXOPTICS_METAL|RTXOPTICS_NO_CAUSTICS,1.5,0,1,1,.35),row(Value::text("18364758544493064720"),0,2.417,.0255,1,1000,0,.25)}));
  CHECK(got.size()==1 && got[0].b);CHECK(calls==1u);CHECK(told.size()==std::size_t(3));
  CHECK(told[0].structSize==sizeof(rtxoptics_Material));CHECK(told[0].texture==nl::glass::optic_slot(5));CHECK(told[0].flags==0u);
  CHECK(told[0].refractiveIndex==1.517f && told[0].dispersion==.0081f && told[0].color[0]==.9f && told[0].color[1]==1 && told[0].color[2]==.5f && told[0].distance==200);
  CHECK(told[1].texture==0xFEDCBA9876543210ull);CHECK(told[1].flags==3u);CHECK(told[1].roughness==.35f);
  CHECK(told[2].texture==0xFEDCBA9876543210ull);CHECK(told[2].wall==.25f && told[2].refractiveIndex==2.417f);
  got=c.set(Value::object());CHECK(got.size()==1 && got[0].b && told.empty()); // none: all are forgotten
}
TEST_CASE("nonsense reaches no renderer") {
  Client c(there);
  for(auto& bad:{row(num(96)),row(num(-1)),row(num(1.5)),row(Value::text("0x")),row(Value::text("12G4")),row(Value::text("0")),row(Value::text("0x1FEDCBA9876543210")),
      row(num(1),4),row(num(1),0,.99),row(num(1),0,3.01),row(num(1),0,1.5,.21),row(num(1),0,1.5,0,1.01),row(num(1),0,1.5,0,1,0),row(num(1),0,1.5,0,1,1,1.1),row(num(1),0,1.5,0,1,1,0,-1),num(3)})
    CHECK(refused(c.set(Value::array({bad}))));
  CHECK(refused(c.set(num(1))));
  auto many=Value::object();for(unsigned i=1;i<=RTXOPTICS_MATERIALS+1;++i)(*many.table)["n"+std::to_string(i)]=row(num(1));
  CHECK(refused(c.set(many)));CHECK(calls==0u);
}
TEST_CASE("an older renderer, and one that is not ready, say so") {
  { Client c(missing);const auto got=c.set(Value::array({row(num(1))}));CHECK(refused(got) && got.size()==3 && !got[2].b); }
  Client c(there);answer=RTXOPTICS_E_NO_DEVICE;auto got=c.set(Value::array({row(num(1))}));CHECK(refused(got) && got.size()==3 && got[2].b);
  answer=RTXOPTICS_E_ARGUMENT;got=c.set(Value::array({row(num(1))}));CHECK(refused(got) && !got[2].b);
}
