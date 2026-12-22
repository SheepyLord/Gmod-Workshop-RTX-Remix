// SPDX-License-Identifier: GPL-2.0-only
// Included by the GPL module-open host only. Exercise registered Lua callbacks
// from the actual DLLs with local, deterministic providers and a small Lua stack.
#include <functional>
#include <map>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace behavior {
using Fn = GarrysMod::Lua::CFunc;
namespace Type = GarrysMod::Lua::Type;
struct V {
    int type = Type::Nil;
    double n = 0;
    std::string text;
    Fn fn = nullptr;
    std::shared_ptr<std::map<std::string,V>> fields;
    static V number(double n) { V v; v.type=Type::Number; v.n=n; return v; }
    static V boolean(bool b) { auto v=number(b); v.type=Type::Bool; return v; }
    static V str(std::string s) { V v; v.type=Type::String; v.text=std::move(s); return v; }
    static V function(Fn f) { V v; v.type=Type::Function; v.fn=f; return v; }
    static V table() { V v; v.type=Type::Table; v.fields=std::make_shared<std::map<std::string,V>>(); return v; }
    static V array(std::initializer_list<V> args) {
        auto v=table(); int i=0;
        for(const auto& a:args) (*v.fields)["#"+std::to_string(++i)]=a;
        return v;
    }
    static std::string key(const V& k) { return k.type==Type::Number ? "#"+std::to_string(static_cast<int>(k.n)) : k.text; }
    V get(const std::string& key) const {
        if (fields) { auto it=fields->find(key); if(it!=fields->end()) return it->second; }
        return {};
    }
};
inline void check(bool ok,const char* what) { if (!ok) throw std::runtime_error(what); }
struct Realm {
    const void** table;
    lua_State* stateptr;
    lua_State state{};
    std::array<const void*,64> methods{};
    std::vector<V> stack;
    V globals=V::table();
    bool rawOnly=false;
    std::string setting;
    std::function<void()> inside;  // what RemixConfig.SetConfigVariable, a Lua function, does first; once
    int applied=0;                 // how often it was called
    V& at(int i) {
        if(i==GarrysMod::Lua::INDEX_GLOBAL) return globals;
        return stack.at(i<0 ? stack.size()+i : static_cast<size_t>(i-1));
    }
    V take() { V v=stack.back(); stack.pop_back(); return v; }
    static int top(Realm* r) { return static_cast<int>(r->stack.size()); }
    static void push(Realm* r,int i) { V v=r->at(i); r->stack.push_back(v); }
    static void pop(Realm* r,int n) { check(n>=0 && n<=top(r),"bad Lua pop");r->stack.resize(r->stack.size()-n); }
    static void rawget(Realm* r,int i) { V t=r->at(i);V k=r->take();r->stack.push_back(t.get(V::key(k))); }
    static void get(Realm* r,int i) { check(!r->rawOnly,"array lookup permitted metamethods");rawget(r,i); }
    static void field(Realm* r,int i,const char* k) {
        check(!r->rawOnly,"field lookup permitted metamethods"); V v=r->at(i).get(k);r->stack.push_back(v);
    }
    static void setfield(Realm* r,int i,const char* name) { auto t=r->at(i).fields; (*t)[name]=r->take(); }
    static void create(Realm* r) { r->stack.push_back(V::table()); }
    static void rawset(Realm* r,int i) { auto t=r->at(i).fields;V v=r->take(),k=r->take();(*t)[V::key(k)]=v; }
    static void insert(Realm* r,int i) { auto pos=top(r)+i; V v=r->take(); r->stack.insert(r->stack.begin()+pos,v); }
    static void remove(Realm* r,int i) { auto pos=i<0?top(r)+i:i-1; r->stack.erase(r->stack.begin()+pos); }
    static void err(Realm*,const char* why) { throw std::runtime_error(why); }
    static int type(Realm* r,int i) { if(i!=GarrysMod::Lua::INDEX_GLOBAL && (i>top(r)||i < -top(r)))return Type::None;return r->at(i).type; }
    static bool is(Realm* r,int i,int t) {return type(r,i)==t;}
    static void expect(Realm* r,int i,int t) {check(is(r,i,t),"unexpected Lua type");}
    static const char* string(Realm* r,int i,unsigned* len) {
        const auto& s=r->at(i).text;if(len)*len=static_cast<unsigned>(s.size());return s.c_str();
    }
    static double num(Realm* r,int i) { return r->at(i).n; }
    static bool boolean(Realm* r,int i) { return num(r,i)!=0; }
    static void nil(Realm* r) {r->stack.emplace_back();}
    static void str(Realm* r,const char* s,unsigned n) { r->stack.push_back(V::str(n?std::string(s,n):s)); }
    static void number(Realm* r,double n) {r->stack.push_back(V::number(n));}
    static void flag(Realm* r,bool b) {r->stack.push_back(V::boolean(b));}
    static void cfunc(Realm* r,Fn cb) {r->stack.push_back(V::function(cb));}
    static void special(Realm* r,int) {r->stack.push_back(r->globals);}
    static int length(Realm* r,int i) {
        const auto& v=r->at(i); int n=0;
        while(v.fields && v.fields->count("#"+std::to_string(n+1)))++n;
        return n;
    }
    static void setstate(Realm* r,lua_State* s) {r->stateptr=s;}
    static int setConfig(lua_State*) {return 0;}
    static int pcall(Realm* r,int args,int results,int) {
        check(args==2 && results==1 && r->at(-3).fn==&setConfig,"unexpected Lua protected call");
        if(r->inside) {
            auto action=std::move(r->inside);r->inside=nullptr;
            auto outer=std::move(r->stack);r->stack.clear();
            action();
            r->stack=std::move(outer);
        }
        ++r->applied;r->setting=r->at(-1).text;pop(r,3);flag(r,true);return 0;
    }
    Realm() : table(methods.data()), stateptr(&state) {
        methods.fill(reinterpret_cast<const void*>(&UnexpectedCall));
        auto bind=[&](size_t slot,auto f){methods[slot]=reinterpret_cast<const void*>(f);};
        bind(0,&top);bind(1,&push);bind(2,&pop);bind(3,&get);bind(4,&field);bind(5,&setfield);bind(6,&create);
        bind(7,&rawset);bind(11,&pcall);bind(14,&insert);bind(15,&remove);bind(18,&err);bind(19,&expect);
        bind(21,&rawget);bind(22,&rawset);bind(23,&string);bind(24,&num);bind(25,&boolean);
        bind(28,&nil);bind(29,&str);bind(30,&number);bind(31,&flag);bind(32,&cfunc);
        bind(38,&special);bind(39,&is);bind(40,&type);bind(44,&num);bind(45,&length);bind(50,&setstate);
        state.luabase=reinterpret_cast<GarrysMod::Lua::ILuaBase*>(this);
        auto config=V::table();(*config.fields)["SetConfigVariable"]=V::function(&setConfig);
        (*globals.fields)["RemixConfig"]=config;
    }
    std::vector<V> call(V api,const char* name,std::initializer_list<V> args={}) {
        auto function=api.get(name).fn;check(function!=nullptr,name);
        stack=args;int n=function(&state);
        check(n>=0 && n<=top(this),"bad result count");
        return {stack.end()-n,stack.end()};
    }
};
inline bool yes(const std::vector<V>& v) { return !v.empty() && v[0].type==Type::Bool && v[0].n!=0; }

inline int run(char** argv) {
    const std::string family=argv[5],scenario=argv[4]; const bool classic=std::strcmp(argv[2],"VEngineCvar004")==0;
    Realm lua,other;
    auto load=[](const std::string& path) {
        HMODULE m=LoadLibraryA(path.c_str());check(m!=nullptr,path.c_str());return m;
    };
    std::vector<HMODULE> all;
    auto provider=[&](const char* path) {
        HMODULE m=load(path);Export<void(*)(bool,void*)>(m,"ConfigureOptional")(classic,&lua);
        all.push_back(m);return m;
    };
    auto tier=provider("bin\\win64\\tier0.dll"), cvar=provider("bin\\win64\\vstdlib.dll");
    auto mat=provider("bin\\win64\\materialsystem.dll"), eng=provider("bin\\win64\\engine.dll");
    auto api=provider("bin\\win64\\d3d9.dll");
    provider(classic?"garrysmod\\bin\\win64\\lua_shared.dll":"bin\\win64\\lua_shared.dll");
    load(classic?"garrysmod\\lua\\bin\\gmcl_RTXFixesBinaryMain_win64.dll":"garrysmod\\lua\\bin\\gmcl_RTXFixesBinary_win64.dll");
    Export<void(*)(const char*)>(cvar,"SetCvarVersion")(argv[2]);
    Export<void(*)(unsigned,unsigned,const void*,const void**)>(mat,"SetMaterialTable")(classic?147:151,100,nullptr,nullptr);
    const auto dll=load(std::string("garrysmod\\lua\\bin\\")+argv[1]);
    auto open=Export<int(*)(lua_State*)>(dll,"gmod13_open"),close=Export<int(*)(lua_State*)>(dll,"gmod13_close");
    auto evidence=[](HMODULE m,int n) {return Export<int(*)(int)>(m,"Evidence")(n);};
    auto session=[&](bool f,bool l,bool c) {for(auto m:all)Export<void(*)(bool,bool,bool)>(m,"SetSession")(f,l,c);};
    auto waterContext=Export<void(*)(bool,bool)>(mat,"SetWaterContext");
    auto setContext=[&](bool valid,bool fail) {waterContext(valid,false);Export<void(*)(bool,bool)>(api,"SetWaterContext")(true,fail);};
    session(false,false,false);
    check(open(&lua.state)==0,"open");
    if(family=="debug") {
        const auto debug=lua.globals.get("RTXDebug"), engine=debug.get("Engine"),remix=debug.get("Remix");
        if(scenario=="flag" || scenario=="neighbor") {
            if(scenario=="neighbor") Export<void(*)()>(tier,"UseNeighbor")();
            for(bool f : {false,true,false}) {
                session(f,true,true);int before=evidence(tier,0);
                auto status=lua.call(debug,"Status").at(0);
                check(evidence(tier,0)>before && bool(status.get("insecure_launch").n)==f,"native FindParm result");
                check(bool(status.get("can_mutate").n)==f,"developer gate");
            }
        } else if(scenario=="lifetime") {
            lua.call(debug,"Status");
            close(&lua.state);
            check(FreeLibrary(cvar) && !GetModuleHandleW(L"vstdlib.dll"),"provider reference survived native close");
        } else if(scenario=="privacy") {
            for(int i=0;i<8;++i) {
                session(i&1,i&2,i&4);int before=evidence(eng,1);
                auto world=lua.call(engine,"World").at(0);
                check((world.get("game_directory").type==Type::String)==(i==7),"private World field");
                check((world.get("map").type==Type::String)==(i==7),"private text in other diagnostic fields");
                check(evidence(eng,1)-before==(i==7),"private engine method called");
            }
        } else if(scenario=="restore" || scenario=="owner") {
            auto r=lua.call(remix,"SetConfig",{V::str("rtx.fixture"),V::str("changed"),V::str("baseline")});
            check(yes(r) && lua.setting=="changed","override application");
            if (scenario=="owner") {
                check(open(&lua.state)==0,"repeat debug open");
                bool refused=false;try { open(&other.state); } catch(const std::exception&) { refused=true; }
                check(refused,"second debug owner accepted");
                close(&other.state);check(lua.setting=="changed","foreign close restored the override");
            }
            close(&lua.state);check(lua.setting=="baseline","matching owner failed to restore on native close");
        } else if(scenario=="reenter") {
            // RemixConfig is Lua: it may come back into the module and change its list of options while one is set or
            // restored (the native loader's ADR 0454).
            auto set=[&](const std::string& key,const char* value) {
                return yes(lua.call(remix,"SetConfig",{V::str(key),V::str(value),V::str("baseline")}));
            };
            auto last=[&](const char* key) {return lua.call(remix,"SessionConfig",{V::str(key)}).at(0).get("last_set_value").text;};
            auto count=[&] {
                const auto all=lua.call(remix,"Overrides").at(0);int n=0;
                while(all.get("#"+std::to_string(n+1)).type==Type::Table)++n;
                return n;
            };
            check(set("rtx.first","one") && last("rtx.first")=="one","first override");
            lua.inside=[&] {for(int i=0;i<64;++i)check(set("rtx.inside"+std::to_string(i),"x"),"an override set inside");};
            check(set("rtx.first","two"),"an override around others");
            check(last("rtx.first")=="two" && count()==65,"the list lost a value while it grew");
            lua.inside=[&] {
                for(int i=0;i<60;++i)
                    check(yes(lua.call(remix,"RestoreConfig",{V::str("rtx.inside"+std::to_string(i))})),"a restore inside");
            };
            check(yes(lua.call(remix,"RestoreConfig",{V::str("rtx.first")})) && lua.setting=="baseline","a restore around others");
            check(last("rtx.first").empty() && last("rtx.inside63")=="x" && count()==4,"the list lost another entry than the restored");
            // Not one line of plain text: refused, and not recorded.
            for(const char* value : {"a\nb","a\rb","a\tb","a\"b"}) check(!set("rtx.plain",value),"a value of more than one plain line");
            check(count()==4,"a refused value was recorded");
            // Close restores what is left, each once, whatever Lua asks for in the middle of it. It takes nothing new.
            const int before=lua.applied;
            lua.inside=[&] {
                check(!set("rtx.late","x"),"an override set during the close");
                lua.call(remix,"RestoreConfig",{V::str("rtx.inside61")});
                lua.call(debug,"RestoreAll");
            };
            close(&lua.state);
            check(lua.setting=="baseline" && lua.applied-before==4,"close did not restore each override once");
        } else check(false,"unknown debug case");
    } else {
        auto water=lua.globals.get("RTXWaterNative");
        check(yes(lua.call(water,"Init")),"Water.Init");
        auto material=[&] {check(yes(lua.call(water,"SetMaterial",{V::table()})),"Water.SetMaterial");};
        auto flush=[&](int frame) {return lua.call(water,"Flush",{V::number(frame)});};
        auto surface=[&](double end) {
            auto poly=V::array({V::number(end-64),V::number(0),V::number(end),V::number(0),
                                V::number(end),V::number(64),V::number(end-64),V::number(64)});
            auto plane=V::table();(*plane.fields)["polys"]=V::array({poly});
            return lua.call(water,"SetSurface",{V::array({plane}),V::number(256)});
        };
        material();check(yes(flush(1)),"initial material flush");
        if(scenario=="repeat") {
            check(open(&lua.state)==0,"repeat Water open");
            bool refused=false;try { open(&other.state); } catch(const std::exception&) { refused=true; }
            check(refused,"second Water owner accepted");
            close(&other.state);material();
            check(yes(flush(2)) && evidence(api,2)==2,"repeat open or foreign close invalidated initialized surface");
        } else if(scenario=="surface") {
            lua.rawOnly=true;
            auto n=surface(64);check(n.at(0).type==Type::Number && n[0].n==1,"bounded surface");
            check(surface(65537).at(0).type==Type::Nil,"out-of-range coordinate");
            auto settings=V::table();(*settings.fields)["strength"]=V::number(1.5);
            check(lua.call(water,"SetWaves",{settings}).empty(),"raw wave options");
            lua.rawOnly=false;setContext(true,true);
            check(surface(128).at(0).type==Type::Nil,"renderer declined the replacement");
            auto stats=lua.call(water,"Stats").at(0);
            check(stats.get("tilesTotal").n==1 && stats.get("staticMeshes").n==1 && evidence(api,5)==0,"lost previous surface");
        } else if(scenario=="cleanup") {
            check(surface(64).at(0).n==1,"cleanup surface");
            material();setContext(false,false);check(!yes(flush(2)),"expected refusal");
            lua.call(water,"Shutdown");check(!yes(flush(3)),"unverified cleanup accepted");
            setContext(true,false);std::vector<V> done;
            for(int i=4;i<12;++i) done=flush(i);
            check(yes(done) && done.size()==2 && done[1].n,"cleanup did not drain");
            check(evidence(api,2)==1 && evidence(api,3)==1 && evidence(api,4)==1 && evidence(api,5)==1,
                  "cleanup did not cancel the pending material update or retire every resource");
        } else check(false,"unknown Water case");
    }
    close(&lua.state);
    std::puts("PASS linked behavior");return 0;
}
}

