// The RTX fixes' map reader for Lua (ADR 0388, ADR 0454): the global table RTXMapReader. See map_reader_lua.h.
#include "map_reader_lua.h"
#include "map_reader.h"

#include <GarrysMod/Lua/Interface.h>
#include <mathlib/vector.h>
#include <tier1/lzmaDecoder.h>

#include <climits>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>

namespace RTXMapReader {
namespace {

using GarrysMod::Lua::ILuaBase;
namespace Type = GarrysMod::Lua::Type;

// Lua may run while a function below builds its answer: pushing a string, a table, a vector or a function can take a
// step of the garbage collector, and finalizers are Lua functions. One may call Unload or Load, or raise an error. So
// (the native loader's ADR 0454):
//  - The map is shared. An answer holds its own share: Unload and Load end the module's, and the map an answer is
//    reading goes when that answer is finished.
//  - An answer is built in a protected call. This module is built with /EHsc: a Lua error that passes a C++ frame skips
//    the frame's destructors, and a share held there would never be released. The share, and whatever else needs a
//    destructor, live in build()'s frame, which no Lua error passes. answer() then raises the error again, from a
//    frame without such an object.
std::shared_ptr<const rtxmap::Map> g_map;
// Reads cost at most this: maps are at most a few hundred MiB and Lua strings of that size are fine.
constexpr double kMaxFileBytes = 4.0 * 1024 * 1024 * 1024;

// The loaded map, for a function that only computes and pushes numbers. Nothing it calls can run Lua, so it needs no
// share of its own.
const rtxmap::Map& current(ILuaBase* L) {
    if (!g_map) L->ThrowError("RTXMapReader: no map is loaded");
    return *g_map;
}

// One answer being built. It lives in build()'s frame.
struct Building {
    std::shared_ptr<const rtxmap::Map> map;
    std::vector<std::shared_ptr<const void>> kept;
    int (*invoke)(ILuaBase*, Building&) = nullptr;
    const void* body = nullptr;
    Building* outer = nullptr;  // the answer this one interrupted, if any
    bool started = false;
    int badArgument = 0;
    char failure[256]{};

    // Holds `value` until the answer is finished, however its body ends. A body keeps here what needs a destructor.
    template <class T>
    const T& keep(T value) {
        auto held = std::make_shared<const T>(std::move(value));
        const T& reference = *held;
        kept.push_back(std::move(held));
        return reference;
    }
};
Building* g_building = nullptr;  // the innermost

// What a body returns instead of its number of results.
constexpr int kFailed = INT_MIN;
constexpr int outOfRange(int argument) { return -argument; }

// Runs the innermost answer's body inside build()'s protected call. Lua can get hold of this function through the debug
// library, so each answer is taken once and a call without one is an error.
int runBody(lua_State* state) {
    ILuaBase* L = state->luabase;
    L->SetState(state);
    Building* own = g_building;
    if (!own || own->started) L->ThrowError("RTXMapReader: there is no answer to build");
    own->started = true;
    if (!own->map) L->ThrowError("RTXMapReader: no map is loaded");
    const int results = own->invoke(L, *own);
    if (results == kFailed) L->ThrowError(own->failure);
    if (results >= 0) return results;
    own->badArgument = -results;
    return 0;
}

// A body's C++ exceptions end here: only their text goes on, as a Lua error.
template <class Body>
int invokeBody(ILuaBase* L, Building& own) {
    try {
        return (*static_cast<const Body*>(own.body))(L, *own.map, own);
    } catch (const std::exception& e) {
        std::snprintf(own.failure, sizeof(own.failure), "RTXMapReader: %s", e.what());
    } catch (...) {
        std::snprintf(own.failure, sizeof(own.failure), "RTXMapReader: the answer could not be built");
    }
    return kFailed;
}

// Calls runBody, which is on top of the stack: the number of results left there, outOfRange(argument), or kFailed with
// the error left there.
int build(ILuaBase* L, int (*invoke)(ILuaBase*, Building&), const void* body) {
    const int before = L->Top() - 1;
    Building own;
    own.map = g_map;
    own.invoke = invoke;
    own.body = body;
    own.outer = g_building;
    g_building = &own;
    const int error = L->PCall(0, -1, 0);
    g_building = own.outer;
    if (error != 0) return kFailed;
    return own.badArgument ? outOfRange(own.badArgument) : L->Top() - before;
}

// A function's answer: body(L, map, own) pushes it and returns its number of results. Arguments are read before, so that
// their errors name the function; what the map limits is checked by the body, against the map it reads.
template <class Body>
int answer(ILuaBase* L, const Body& body) {
    static_assert(std::is_trivially_destructible_v<Body>, "a Lua error would skip this destructor");
    L->PushCFunction(runBody);  // may run Lua or raise an error itself, so before build() takes its share
    const int results = build(L, &invokeBody<Body>, &body);
    if (results == kFailed) {
        const char* text = L->IsType(-1, Type::String) ? L->GetString(-1) : nullptr;
        L->ThrowError(text ? text : "RTXMapReader: an error without a text");
    }
    if (results < 0) L->ArgError(-results, "index out of range");
    return results;
}

// An exception's text, copied so that the exception is gone before Lua is asked for anything.
struct Reason {
    char text[256]{};
    void set(const char* what) { std::snprintf(text, sizeof(text), "%s", what); }
};

void pushText(ILuaBase* L, std::string_view value) {
    // A length of 0 makes PushString look for the text's end itself.
    if (value.empty()) L->PushString("");
    else L->PushString(value.data(), static_cast<unsigned int>(value.size()));
}

void setNumber(ILuaBase* L, const char* key, double value) {
    L->PushNumber(value);
    L->SetField(-2, key);
}
void setBool(ILuaBase* L, const char* key, bool value) {
    L->PushBool(value);
    L->SetField(-2, key);
}
void setString(ILuaBase* L, const char* key, std::string_view value) {
    pushText(L, value);
    L->SetField(-2, key);
}
void pushVector(ILuaBase* L, const rtxmap::Vec3& v) { L->PushVector(Vector(v.x, v.y, v.z)); }
void setVector(ILuaBase* L, const char* key, const rtxmap::Vec3& v) {
    pushVector(L, v);
    L->SetField(-2, key);
}
void setVector16(ILuaBase* L, const char* key, const std::int16_t (&v)[3]) {
    L->PushVector(Vector(v[0], v[1], v[2]));
    L->SetField(-2, key);
}
// t[index] = the value on top of the stack (the table just below it).
void append(ILuaBase* L, int index) {
    L->PushNumber(index);
    L->Insert(-2);
    L->SetTable(-3);
}
rtxmap::Vec3 vectorArg(ILuaBase* L, int at) {
    L->CheckType(at, Type::Vector);
    const Vector& v = L->GetVector(at);
    if (!std::isfinite(v.x) || !std::isfinite(v.y) || !std::isfinite(v.z)) L->ArgError(at, "the vector is not finite");
    return {v.x, v.y, v.z};
}
// A whole number from 0 to `high`.
int intArg(ILuaBase* L, int at, int high = INT_MAX) {
    const double value = L->CheckNumber(at);
    if (!(value >= 0 && value <= high) || std::floor(value) != value) L->ArgError(at, "index out of range");
    return static_cast<int>(value);
}

// Reads the map through the reader function at stack index 2 into `into`; false with the reason. Every
// call of the reader is protected and nothing else here can raise a Lua error, so the C++ objects are released. The
// reader is Lua: it may call Load or Unload itself, which this map, not yet the module's, does not notice.
bool readMap(ILuaBase* L, double fileSize, rtxmap::Parts parts, std::shared_ptr<const rtxmap::Map>& into, Reason& why) {
    if (!(fileSize >= rtxmap::kHeaderBytes && fileSize <= kMaxFileBytes) || std::floor(fileSize) != fileSize) {
        why.set("the map file's size is out of range");
        return false;
    }
    const auto size = static_cast<std::uint64_t>(fileSize);
    const rtxmap::ReadAt readAt = [L](std::uint64_t offset, std::uint8_t* out, std::size_t length) {
        L->Push(2);
        L->PushNumber(static_cast<double>(offset));
        L->PushNumber(static_cast<double>(length));
        // A protected call: a Lua error must not unwind through this C++ frame.
        if (L->PCall(2, 1, 0) != 0) {
            const char* message = L->IsType(-1, Type::String) ? L->GetString(-1) : "the reader failed";
            const std::string copy = message ? message : "the reader failed";
            L->Pop();
            throw rtxmap::Error("reading the map failed: " + copy);
        }
        unsigned int got = 0;
        const char* bytes = L->IsType(-1, Type::String) ? L->GetString(-1, &got) : nullptr;
        if (!bytes || got != length) {
            L->Pop();
            throw rtxmap::Error("the map file is shorter than its header says");
        }
        std::memcpy(out, bytes, length);
        L->Pop();
    };
    const rtxmap::Inflate inflate = [](rtxmap::Bytes lump, std::uint8_t* out, std::size_t outSize) {
        // The reader checked the header: "LZMA", the actual size (outSize) and the packed size that fills the lump.
        auto* input = const_cast<std::uint8_t*>(lump.data);
        CLZMA lzma;
        if (lump.size < 17 || !lzma.IsCompressed(input) || lzma.GetActualSize(input) != outSize) return false;
        return lzma.Uncompress(input, out) == outSize;
    };
    try {
        auto map = std::make_shared<const rtxmap::Map>(rtxmap::Map::read(size, readAt, inflate, parts));
        into = std::move(map);
        return true;
    } catch (const std::exception& e) {
        why.set(e.what());
    } catch (...) {
        why.set("the map could not be read");
    }
    return false;
}

// Load(size, reader): reader(offset, length) returns the map file's bytes there (file:Seek, file:Read).
// Returns true, or false and the reason. The previous map is dropped either way.
LUA_FUNCTION_STATIC(Load) {
    const double size = LUA->CheckNumber(1);
    LUA->CheckType(2, Type::Function);
    g_map.reset();
    Reason why;
    if (readMap(LUA, size, rtxmap::Parts::All, g_map, why)) {
        LUA->PushBool(true);
        return 1;
    }
    LUA->PushBool(false);
    LUA->PushString(why.text);
    return 2;
}

LUA_FUNCTION_STATIC(Unload) {
    g_map.reset();
    return 0;
}

LUA_FUNCTION_STATIC(IsLoaded) {
    LUA->PushBool(static_cast<bool>(g_map));
    return 1;
}

// Header(): version, revision and the number of each kind of record.
LUA_FUNCTION_STATIC(Header) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        setNumber(L, "version", map.version);
        setNumber(L, "revision", map.revision);
        setNumber(L, "faces", static_cast<double>(map.faces.size()));
        setNumber(L, "leafs", static_cast<double>(map.leafs.size()));
        setNumber(L, "nodes", static_cast<double>(map.nodes.size()));
        setNumber(L, "models", static_cast<double>(map.models.size()));
        setNumber(L, "brushes", static_cast<double>(map.brushes.size()));
        setNumber(L, "clusters", map.numClusters);
        setNumber(L, "staticPropVersion", map.staticPropVersion);
        return 1;
    });
}

// Entities(): one table per entity, in lump order; each is a list of {key, value} pairs in file order.
LUA_FUNCTION_STATIC(Entities) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        int index = 0;
        for (const auto& entity : map.entities) {
            L->CreateTable();
            int pair = 0;
            for (const auto& [key, value] : entity.keys) {
                L->CreateTable();
                pushText(L, key);
                append(L, 1);
                pushText(L, value);
                append(L, 2);
                append(L, ++pair);
            }
            append(L, ++index);
        }
        return 1;
    });
}

// Textures(): the texdata string table, in order.
LUA_FUNCTION_STATIC(Textures) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        int index = 0;
        for (const auto& name : map.textureNames) {
            pushText(L, name);
            append(L, ++index);
        }
        return 1;
    });
}

void pushFace(ILuaBase* L, const rtxmap::Map& map, std::size_t index) {
    const auto& f = map.faces[index];
    L->CreateTable();
    setNumber(L, "index", static_cast<double>(index));
    setNumber(L, "planenum", f.planenum);
    setNumber(L, "side", f.side);
    setNumber(L, "onNode", f.onNode);
    setNumber(L, "firstedge", f.firstedge);
    setNumber(L, "numedges", f.numedges);
    setNumber(L, "texinfo", f.texinfo);
    setNumber(L, "dispinfo", f.dispinfo);
    setNumber(L, "surfaceFogVolumeID", f.surfaceFogVolumeID);
    setNumber(L, "lightofs", f.lightofs);
    setNumber(L, "area", f.area);
    setNumber(L, "origFace", f.origFace);
    setNumber(L, "smoothingGroups", f.smoothingGroups);
    // The face's normal is its plane's: the map stores each face with the plane it faces (its corners wind against
    // that normal whatever its side), so the side is not applied again.
    const auto& plane = map.planes[f.planenum];
    setVector(L, "normal", plane.normal);
    setNumber(L, "dist", plane.dist);
    if (f.texinfo >= 0 && std::size_t(f.texinfo) < map.texinfo.size()) {
        const auto& t = map.texinfo[std::size_t(f.texinfo)];
        setNumber(L, "flags", t.flags);
        setString(L, "texture", map.texinfoTexture(f.texinfo));
    } else {
        setNumber(L, "flags", 0);
        setString(L, "texture", "");
    }
}

// Faces(): every face, 1-based in Lua (field `index` is the map's 0-based index).
LUA_FUNCTION_STATIC(Faces) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.faces.size(); ++i) {
            pushFace(L, map, i);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// Face(index): one face by its 0-based index, or nil.
LUA_FUNCTION_STATIC(Face) {
    const double value = LUA->CheckNumber(1);
    return answer(LUA, [value](ILuaBase* L, const rtxmap::Map& map, Building&) {
        if (value >= 0 && value < static_cast<double>(map.faces.size()) && std::floor(value) == value)
            pushFace(L, map, static_cast<std::size_t>(value));
        else
            L->PushNil();
        return 1;
    });
}

// FaceVertices(index): a face's corners in winding order.
LUA_FUNCTION_STATIC(FaceVertices) {
    const auto index = static_cast<std::size_t>(intArg(LUA, 1));
    return answer(LUA, [index](ILuaBase* L, const rtxmap::Map& map, Building& own) {
        if (index >= map.faces.size()) return outOfRange(1);
        const auto& corners = own.keep(map.faceVertices(index));
        L->CreateTable();
        int n = 0;
        for (const auto& v : corners) {
            pushVector(L, v);
            append(L, ++n);
        }
        return 1;
    });
}

// TexInfo(index): a texinfo record (texture and lightmap vectors as 4-number lists), or nil.
LUA_FUNCTION_STATIC(TexInfo) {
    const double value = LUA->CheckNumber(1);
    return answer(LUA, [value](ILuaBase* L, const rtxmap::Map& map, Building&) {
        if (!(value >= 0 && value < static_cast<double>(map.texinfo.size())) || std::floor(value) != value) {
            L->PushNil();
            return 1;
        }
        const auto& t = map.texinfo[static_cast<std::size_t>(value)];
        L->CreateTable();
        auto rows = [L](const char* key, const float (&m)[2][4]) {
            L->CreateTable();
            for (int r = 0; r < 2; ++r) {
                L->CreateTable();
                for (int c = 0; c < 4; ++c) {
                    L->PushNumber(m[r][c]);
                    append(L, c + 1);
                }
                append(L, r + 1);
            }
            L->SetField(-2, key);
        };
        rows("textureVecs", t.textureVecs);
        rows("lightmapVecs", t.lightmapVecs);
        setNumber(L, "flags", t.flags);
        setNumber(L, "texdata", t.texdata);
        setString(L, "texture", map.texinfoTexture(static_cast<int>(value)));
        if (t.texdata >= 0 && std::size_t(t.texdata) < map.texdata.size()) {
            const auto& d = map.texdata[std::size_t(t.texdata)];
            setVector(L, "reflectivity", d.reflectivity);
            setNumber(L, "width", d.width);
            setNumber(L, "height", d.height);
        }
        return 1;
    });
}

void pushLeaf(ILuaBase* L, const rtxmap::Map& map, std::size_t index) {
    const auto& l = map.leafs[index];
    L->CreateTable();
    setNumber(L, "index", static_cast<double>(index));
    setNumber(L, "contents", l.contents);
    setNumber(L, "cluster", l.cluster);
    setNumber(L, "area", l.area);
    setNumber(L, "flags", l.flags);
    setVector16(L, "mins", l.mins);
    setVector16(L, "maxs", l.maxs);
    setNumber(L, "firstleafface", l.firstleafface);
    setNumber(L, "numleaffaces", l.numleaffaces);
    setNumber(L, "firstleafbrush", l.firstleafbrush);
    setNumber(L, "numleafbrushes", l.numleafbrushes);
    setNumber(L, "leafWaterDataID", l.leafWaterDataID);
}

// Leafs(): every leaf, 1-based in Lua (field `index` is the map's 0-based index).
LUA_FUNCTION_STATIC(Leafs) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.leafs.size(); ++i) {
            pushLeaf(L, map, i);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// LeafFaces(index): the 0-based indices of a leaf's faces.
LUA_FUNCTION_STATIC(LeafFaces) {
    const auto index = static_cast<std::size_t>(intArg(LUA, 1));
    return answer(LUA, [index](ILuaBase* L, const rtxmap::Map& map, Building&) {
        if (index >= map.leafs.size()) return outOfRange(1);
        const auto& l = map.leafs[index];
        L->CreateTable();
        for (unsigned i = 0; i < l.numleaffaces; ++i) {
            L->PushNumber(map.leafFaces[l.firstleafface + i]);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// Models(): the brush models, 1-based in Lua (`index` is 0-based; model 0 is the world).
LUA_FUNCTION_STATIC(Models) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.models.size(); ++i) {
            const auto& m = map.models[i];
            L->CreateTable();
            setNumber(L, "index", static_cast<double>(i));
            setVector(L, "mins", m.mins);
            setVector(L, "maxs", m.maxs);
            setVector(L, "origin", m.origin);
            setNumber(L, "headnode", m.headnode);
            setNumber(L, "firstface", m.firstface);
            setNumber(L, "numfaces", m.numfaces);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// StaticProps(): every static prop, 1-based in Lua (`index` is the map's 0-based index), with its model's name.
LUA_FUNCTION_STATIC(StaticProps) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.staticProps.size(); ++i) {
            const auto& p = map.staticProps[i];
            L->CreateTable();
            setNumber(L, "index", static_cast<double>(i));
            setString(L, "model", p.propType < map.staticPropModels.size()
                                      ? std::string_view(map.staticPropModels[p.propType])
                                      : std::string_view());
            setVector(L, "origin", p.origin);
            L->PushAngle(QAngle(p.angles.x, p.angles.y, p.angles.z));
            L->SetField(-2, "angles");
            setNumber(L, "propType", p.propType);
            setNumber(L, "firstLeaf", p.firstLeaf);
            setNumber(L, "leafCount", p.leafCount);
            setNumber(L, "solid", p.solid);
            setNumber(L, "flags", p.flags);
            setNumber(L, "skin", p.skin);
            setNumber(L, "fadeMinDist", p.fadeMinDist);
            setNumber(L, "fadeMaxDist", p.fadeMaxDist);
            setVector(L, "lightingOrigin", p.lightingOrigin);
            setNumber(L, "forcedFadeScale", p.forcedFadeScale);
            setNumber(L, "minDXLevel", p.minDXLevel);
            setNumber(L, "maxDXLevel", p.maxDXLevel);
            setNumber(L, "minCPULevel", p.minCPULevel);
            setNumber(L, "maxCPULevel", p.maxCPULevel);
            setNumber(L, "minGPULevel", p.minGPULevel);
            setNumber(L, "maxGPULevel", p.maxGPULevel);
            L->CreateTable();
            for (int c = 0; c < 4; ++c) {
                L->PushNumber(p.diffuseModulation[c]);
                append(L, c + 1);
            }
            L->SetField(-2, "diffuseModulation");
            setNumber(L, "disableX360", p.disableX360);
            setNumber(L, "flagsEx", p.flagsEx);
            setNumber(L, "uniformScale", p.uniformScale);
            setNumber(L, "lightmapResX", p.lightmapResX);
            setNumber(L, "lightmapResY", p.lightmapResY);
            L->CreateTable();
            for (unsigned l = 0; l < p.leafCount; ++l) {
                L->PushNumber(map.staticPropLeafs[p.firstLeaf + l]);
                append(L, static_cast<int>(l + 1));
            }
            L->SetField(-2, "leafs");
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// StaticPropModels(): the static prop model dictionary, in order.
LUA_FUNCTION_STATIC(StaticPropModels) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        int index = 0;
        for (const auto& name : map.staticPropModels) {
            pushText(L, name);
            append(L, ++index);
        }
        return 1;
    });
}

// WorldLights(hdr): the world lights of the LDR (false) or HDR (true) lump, 1-based in Lua.
LUA_FUNCTION_STATIC(WorldLights) {
    const bool hdr = LUA->IsType(1, Type::Bool) && LUA->GetBool(1);
    return answer(LUA, [hdr](ILuaBase* L, const rtxmap::Map& map, Building&) {
        const auto& lights = hdr ? map.worldLightsHDR : map.worldLights;
        L->CreateTable();
        for (std::size_t i = 0; i < lights.size(); ++i) {
            const auto& l = lights[i];
            L->CreateTable();
            setVector(L, "origin", l.origin);
            setVector(L, "intensity", l.intensity);
            setVector(L, "normal", l.normal);
            setNumber(L, "cluster", l.cluster);
            setNumber(L, "type", l.type);
            setNumber(L, "style", l.style);
            setNumber(L, "stopdot", l.stopdot);
            setNumber(L, "stopdot2", l.stopdot2);
            setNumber(L, "exponent", l.exponent);
            setNumber(L, "radius", l.radius);
            setNumber(L, "constant_attn", l.constantAttn);
            setNumber(L, "linear_attn", l.linearAttn);
            setNumber(L, "quadratic_attn", l.quadraticAttn);
            setNumber(L, "flags", l.flags);
            setNumber(L, "texinfo", l.texinfo);
            setNumber(L, "owner", l.owner);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// DispInfos(): every displacement's record, 1-based in Lua (`index` 0-based).
LUA_FUNCTION_STATIC(DispInfos) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.dispInfos.size(); ++i) {
            const auto& d = map.dispInfos[i];
            L->CreateTable();
            setNumber(L, "index", static_cast<double>(i));
            setVector(L, "startPosition", d.startPosition);
            setNumber(L, "dispVertStart", d.dispVertStart);
            setNumber(L, "dispTriStart", d.dispTriStart);
            setNumber(L, "power", d.power);
            setNumber(L, "minTess", d.minTess);
            setNumber(L, "smoothingAngle", d.smoothingAngle);
            setNumber(L, "contents", d.contents);
            setNumber(L, "mapFace", d.mapFace);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// DispVerts(): every displacement vertex record, 1-based in Lua: {vec = Vector, dist, alpha}.
LUA_FUNCTION_STATIC(DispVerts) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building&) {
        L->CreateTable();
        for (std::size_t i = 0; i < map.dispVerts.size(); ++i) {
            const auto& v = map.dispVerts[i];
            L->CreateTable();
            setVector(L, "vec", v.vec);
            setNumber(L, "dist", v.dist);
            setNumber(L, "alpha", v.alpha);
            append(L, static_cast<int>(i + 1));
        }
        return 1;
    });
}

// Displacement(index): a displacement's surface: side, positions and normals (Vectors, rows of side), alphas, triangles
// (each three 1-based indices into positions), or nil and the reason.
LUA_FUNCTION_STATIC(Displacement) {
    const auto index = static_cast<std::size_t>(intArg(LUA, 1));
    return answer(LUA, [index](ILuaBase* L, const rtxmap::Map& map, Building& own) {
        if (index >= map.dispInfos.size()) return outOfRange(1);
        const rtxmap::Map::DispSurface* s = nullptr;
        Reason why;
        try {
            s = &own.keep(map.displacement(index));
        } catch (const std::exception& e) {
            why.set(e.what());
        }
        if (!s) {
            L->PushNil();
            L->PushString(why.text);
            return 2;
        }
        L->CreateTable();
        setNumber(L, "side", s->side);
        L->CreateTable();
        for (std::size_t i = 0; i < s->positions.size(); ++i) {
            pushVector(L, s->positions[i]);
            append(L, static_cast<int>(i + 1));
        }
        L->SetField(-2, "positions");
        L->CreateTable();
        for (std::size_t i = 0; i < s->normals.size(); ++i) {
            pushVector(L, s->normals[i]);
            append(L, static_cast<int>(i + 1));
        }
        L->SetField(-2, "normals");
        L->CreateTable();
        for (std::size_t i = 0; i < s->alphas.size(); ++i) {
            L->PushNumber(s->alphas[i]);
            append(L, static_cast<int>(i + 1));
        }
        L->SetField(-2, "alphas");
        L->CreateTable();
        for (std::size_t i = 0; i < s->triangles.size(); ++i) {
            L->CreateTable();
            for (int c = 0; c < 3; ++c) {
                L->PushNumber(s->triangles[i][static_cast<std::size_t>(c)] + 1);
                append(L, c + 1);
            }
            append(L, static_cast<int>(i + 1));
        }
        L->SetField(-2, "triangles");
        return 1;
    });
}

// LeafAt(position[, node]): the 0-based index of the leaf holding the position, walking from `node` (0).
LUA_FUNCTION_STATIC(LeafAt) {
    const auto p = vectorArg(LUA, 1);
    const auto& map = current(LUA);
    const int node = LUA->IsType(2, Type::Number) ? intArg(LUA, 2, static_cast<int>(map.nodes.size())) : 0;
    LUA->PushNumber(map.leafAt(p, node));
    return 1;
}

// ContentsAt(position): the contents at a position (its leaf's, with those of its brushes that hold it).
LUA_FUNCTION_STATIC(ContentsAt) {
    const auto p = vectorArg(LUA, 1);
    LUA->PushNumber(current(LUA).contentsAt(p));
    return 1;
}

// LeafsInBox(mins, maxs[, node]): the 0-based indices of the leafs a box touches.
LUA_FUNCTION_STATIC(LeafsInBox) {
    const auto mins = vectorArg(LUA, 1), maxs = vectorArg(LUA, 2);
    const int node = LUA->IsType(3, Type::Number) ? intArg(LUA, 3) : 0;
    return answer(LUA, [=](ILuaBase* L, const rtxmap::Map& map, Building& own) {
        if (std::size_t(node) > map.nodes.size()) return outOfRange(3);
        const auto& leafs = own.keep(map.leafsInBox(mins, maxs, node));
        L->CreateTable();
        int n = 0;
        for (const int leaf : leafs) {
            L->PushNumber(leaf);
            append(L, ++n);
        }
        return 1;
    });
}

// VisibleClusters(cluster[, pas]): the clusters a cluster can see (or hear), as a list of 0-based numbers; an
// empty list without visibility data or for a cluster outside the map.
LUA_FUNCTION_STATIC(VisibleClusters) {
    const double value = LUA->CheckNumber(1);
    const bool pas = LUA->IsType(2, Type::Bool) && LUA->GetBool(2);
    return answer(LUA, [=](ILuaBase* L, const rtxmap::Map& map, Building& own) {
        const int cluster = value > -1 && value < map.numClusters ? static_cast<int>(value) : -1;
        const auto& row = own.keep(map.visibleClusters(cluster, pas));
        L->CreateTable();
        int n = 0;
        for (std::size_t byte = 0; byte < row.size(); ++byte)
            for (int bit = 0; bit < 8; ++bit)
                if (row[byte] & (1u << bit)) {
                    L->PushNumber(static_cast<double>(byte * 8 + static_cast<std::size_t>(bit)));
                    append(L, ++n);
                }
        return 1;
    });
}

// Clusters(): the number of clusters (0 without visibility data).
LUA_FUNCTION_STATIC(Clusters) {
    LUA->PushNumber(current(LUA).numClusters);
    return 1;
}

struct Hit {
    float fraction = 2;
    int face = -1;
    int dispinfo = -1;
    rtxmap::Vec3 normal;
};

// Moeller-Trumbore, both sides: the segment's fraction where it meets the triangle, or a value above 1.
float segmentTriangle(const rtxmap::Vec3& o, const rtxmap::Vec3& d, const rtxmap::Vec3& a, const rtxmap::Vec3& b,
                      const rtxmap::Vec3& c, rtxmap::Vec3& normal) {
    const rtxmap::Vec3 e1{b.x - a.x, b.y - a.y, b.z - a.z}, e2{c.x - a.x, c.y - a.y, c.z - a.z};
    const rtxmap::Vec3 p{d.y * e2.z - d.z * e2.y, d.z * e2.x - d.x * e2.z, d.x * e2.y - d.y * e2.x};
    const float det = e1.x * p.x + e1.y * p.y + e1.z * p.z;
    if (std::fabs(det) < 1e-9f) return 2;
    const float inv = 1 / det;
    const rtxmap::Vec3 t{o.x - a.x, o.y - a.y, o.z - a.z};
    const float u = (t.x * p.x + t.y * p.y + t.z * p.z) * inv;
    if (u < 0 || u > 1) return 2;
    const rtxmap::Vec3 q{t.y * e1.z - t.z * e1.y, t.z * e1.x - t.x * e1.z, t.x * e1.y - t.y * e1.x};
    const float v = (d.x * q.x + d.y * q.y + d.z * q.z) * inv;
    if (v < 0 || u + v > 1) return 2;
    const float f = (e2.x * q.x + e2.y * q.y + e2.z * q.z) * inv;
    if (f < 0 || f > 1) return 2;
    normal = {e1.y * e2.z - e1.z * e2.y, e1.z * e2.x - e1.x * e2.z, e1.x * e2.y - e1.y * e2.x};
    const float length = std::sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z);
    if (length > 0) normal = {normal.x / length, normal.y / length, normal.z / length};
    return f;
}

// The first world face the segment from `start` along `dir` meets; `face` is -1 when it meets none.
Hit nearestFace(const rtxmap::Map& map, const rtxmap::Vec3& start, const rtxmap::Vec3& dir) {
    Hit best;
    const auto& world = map.models[0];
    for (int f = world.firstface; f < world.firstface + world.numfaces; ++f) {
        const auto& face = map.faces[std::size_t(f)];
        rtxmap::Vec3 normal;
        if (face.dispinfo >= 0 && std::size_t(face.dispinfo) < map.dispInfos.size()) {
            rtxmap::Map::DispSurface s;
            try {
                s = map.displacement(std::size_t(face.dispinfo));
            } catch (const std::exception&) {
                continue;
            }
            for (const auto& tri : s.triangles) {
                const float t = segmentTriangle(start, dir, s.positions[tri[0]], s.positions[tri[1]],
                                                s.positions[tri[2]], normal);
                if (t < best.fraction) best = {t, f, face.dispinfo, normal};
            }
            continue;
        }
        const auto corners = map.faceVertices(std::size_t(f));
        for (std::size_t c = 1; c + 1 < corners.size(); ++c) {
            const float t = segmentTriangle(start, dir, corners[0], corners[c], corners[c + 1], normal);
            if (t < best.fraction) best = {t, f, -1, normal};
        }
    }
    return best;
}

// TraceFaces(start, end): the first world face the segment meets (displacements by their surfaces), or nil.
// Returns {fraction, position = Vector, normal = Vector, face = 0-based index, dispinfo (or -1), texture, flags}.
LUA_FUNCTION_STATIC(TraceFaces) {
    const auto start = vectorArg(LUA, 1), end = vectorArg(LUA, 2);
    return answer(LUA, [=](ILuaBase* L, const rtxmap::Map& map, Building&) {
        const rtxmap::Vec3 dir{end.x - start.x, end.y - start.y, end.z - start.z};
        const Hit best = nearestFace(map, start, dir);
        if (best.face < 0) {
            L->PushNil();
            return 1;
        }
        const auto& face = map.faces[std::size_t(best.face)];
        // The face's normal faces the segment's start.
        rtxmap::Vec3 n = best.normal;
        if (n.x * dir.x + n.y * dir.y + n.z * dir.z > 0) n = {-n.x, -n.y, -n.z};
        L->CreateTable();
        setNumber(L, "fraction", best.fraction);
        setVector(L, "position", {start.x + dir.x * best.fraction, start.y + dir.y * best.fraction,
                                  start.z + dir.z * best.fraction});
        setVector(L, "normal", n);
        setNumber(L, "face", best.face);
        setNumber(L, "dispinfo", best.dispinfo);
        setString(L, "texture", map.texinfoTexture(face.texinfo));
        setNumber(L, "flags", face.texinfo >= 0 && std::size_t(face.texinfo) < map.texinfo.size()
                                  ? map.texinfo[std::size_t(face.texinfo)].flags
                                  : 0);
        return 1;
    });
}

// LeafDisplacements(): for each leaf a displacement's base face's box touches, keyed by the leaf's 0-based index,
// the 0-based indices of those displacements' faces.
LUA_FUNCTION_STATIC(LeafDisplacements) {
    return answer(LUA, [](ILuaBase* L, const rtxmap::Map& map, Building& own) {
        const auto& leafs = own.keep(map.displacementLeafs());
        L->CreateTable();
        for (std::size_t leaf = 0; leaf < leafs.size(); ++leaf) {
            if (leafs[leaf].empty()) continue;
            L->PushNumber(static_cast<double>(leaf));
            L->CreateTable();
            int n = 0;
            for (const auto face : leafs[leaf]) {
                L->PushNumber(face);
                append(L, ++n);
            }
            L->SetTable(-3);
        }
        return 1;
    });
}

// BoxOutside(mins, maxs): true when a leaf the box touches is solid outside any cluster.
LUA_FUNCTION_STATIC(BoxOutside) {
    const auto mins = vectorArg(LUA, 1), maxs = vectorArg(LUA, 2);
    LUA->PushBool(current(LUA).boxOutside(mins, maxs));
    return 1;
}

// WorldFaceBounds([skipMins, skipMaxs]): the box of the world's faces that are not sky, leaving out faces wholly
// inside the given box (the 3D sky box); nil when no face counts.
LUA_FUNCTION_STATIC(WorldFaceBounds) {
    const bool skip = LUA->IsType(1, Type::Vector) && LUA->IsType(2, Type::Vector);
    rtxmap::Vec3 skipMins, skipMaxs, mins, maxs;
    if (skip) {
        skipMins = vectorArg(LUA, 1);
        skipMaxs = vectorArg(LUA, 2);
    }
    // Everything read from the map is in these vectors before the first push.
    if (!current(LUA).worldFaceBounds(mins, maxs, skip, skipMins, skipMaxs)) {
        LUA->PushNil();
        return 1;
    }
    pushVector(LUA, mins);
    pushVector(LUA, maxs);
    return 2;
}

// ModelBoxes(mdl): a compiled model's hull and view boxes from its header bytes (hullMin, hullMax, viewMin,
// viewMax), or nil and the reason. Needs no map.
LUA_FUNCTION_STATIC(ModelBoxes) {
    LUA->CheckString(1);
    unsigned int length = 0;
    const char* bytes = LUA->GetString(1, &length);
    rtxmap::ModelBoxes boxes;
    Reason why;
    try {
        boxes = rtxmap::modelBoxes(rtxmap::Bytes(reinterpret_cast<const std::uint8_t*>(bytes), length));
    } catch (const std::exception& e) {
        why.set(*e.what() ? e.what() : "the model could not be read");
    }
    if (*why.text) {
        LUA->PushNil();
        LUA->PushString(why.text);
        return 2;
    }
    pushVector(LUA, boxes.hullMin);
    pushVector(LUA, boxes.hullMax);
    pushVector(LUA, boxes.viewMin);
    pushVector(LUA, boxes.viewMax);
    return 4;
}

} // namespace

std::shared_ptr<const rtxmap::Map> ReadPlaces(ILuaBase* lua, double size, char (&why)[256]) {
    std::shared_ptr<const rtxmap::Map> map;
    Reason reason;
    if (!readMap(lua, size, rtxmap::Parts::Places, map, reason)) std::snprintf(why, sizeof(why), "%s", reason.text);
    return map;
}

void RegisterLua(ILuaBase* lua) {
    if (!lua) return;
    lua->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
    lua->CreateTable();
    setNumber(lua, "API_VERSION", 1);
    struct Entry {
        const char* name;
        GarrysMod::Lua::CFunc function;
    };
    for (const auto& e : {Entry{"Load", Load}, Entry{"Unload", Unload}, Entry{"IsLoaded", IsLoaded},
                          Entry{"Header", Header}, Entry{"Entities", Entities}, Entry{"Textures", Textures},
                          Entry{"Faces", Faces}, Entry{"Face", Face}, Entry{"FaceVertices", FaceVertices},
                          Entry{"TexInfo", TexInfo}, Entry{"Leafs", Leafs}, Entry{"LeafFaces", LeafFaces},
                          Entry{"Models", Models}, Entry{"StaticProps", StaticProps},
                          Entry{"StaticPropModels", StaticPropModels}, Entry{"WorldLights", WorldLights},
                          Entry{"DispInfos", DispInfos}, Entry{"DispVerts", DispVerts},
                          Entry{"Displacement", Displacement}, Entry{"LeafAt", LeafAt}, Entry{"ContentsAt", ContentsAt},
                          Entry{"LeafsInBox", LeafsInBox}, Entry{"VisibleClusters", VisibleClusters},
                          Entry{"Clusters", Clusters}, Entry{"TraceFaces", TraceFaces},
                          Entry{"LeafDisplacements", LeafDisplacements}, Entry{"BoxOutside", BoxOutside},
                          Entry{"WorldFaceBounds", WorldFaceBounds}, Entry{"ModelBoxes", ModelBoxes}}) {
        lua->PushCFunction(e.function);
        lua->SetField(-2, e.name);
    }
    lua->SetField(-2, "RTXMapReader");
    lua->Pop();
}

} // namespace RTXMapReader
