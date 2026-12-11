// The NikNaks fallback's native half (ADR 0388): the global table RTXMapReader. See map_reader_lua.h.
#include "map_reader_lua.h"
#include "map_reader.h"

#include <GarrysMod/Lua/Interface.h>
#include <mathlib/vector.h>
#include <tier1/lzmaDecoder.h>

#include <cmath>
#include <cstring>
#include <memory>
#include <string>

namespace RTXMapReader {
namespace {

using GarrysMod::Lua::ILuaBase;
namespace Type = GarrysMod::Lua::Type;

std::unique_ptr<rtxmap::Map> g_map;
// Reads cost at most this: maps are at most a few hundred MiB and Lua strings of that size are fine.
constexpr double kMaxFileBytes = 4.0 * 1024 * 1024 * 1024;

const rtxmap::Map* loaded(ILuaBase* L) {
    if (!g_map) L->ThrowError("RTXMapReader: no map is loaded");
    return g_map.get();
}

void setNumber(ILuaBase* L, const char* key, double value) {
    L->PushNumber(value);
    L->SetField(-2, key);
}
void setBool(ILuaBase* L, const char* key, bool value) {
    L->PushBool(value);
    L->SetField(-2, key);
}
void setString(ILuaBase* L, const char* key, const std::string& value) {
    L->PushString(value.c_str(), static_cast<unsigned int>(value.size()));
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
int intArg(ILuaBase* L, int at, int low, int high) {
    const double value = L->CheckNumber(at);
    if (!(value >= low && value <= high) || std::floor(value) != value) L->ArgError(at, "index out of range");
    return static_cast<int>(value);
}

// Load(size, reader): reader(offset, length) returns the map file's bytes there (file:Seek, file:Read).
// Returns true, or false and the reason. The previous map is dropped either way.
LUA_FUNCTION_STATIC(Load) {
    const double size = LUA->CheckNumber(1);
    LUA->CheckType(2, Type::Function);
    g_map.reset();
    if (!(size >= rtxmap::kHeaderBytes && size <= kMaxFileBytes) || std::floor(size) != size) {
        LUA->PushBool(false);
        LUA->PushString("the map file's size is out of range");
        return 2;
    }
    ILuaBase* L = LUA;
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
        g_map = std::make_unique<rtxmap::Map>(rtxmap::Map::read(static_cast<std::uint64_t>(size), readAt, inflate));
    } catch (const std::exception& e) {
        g_map.reset();
        LUA->PushBool(false);
        LUA->PushString(e.what());
        return 2;
    } catch (...) {
        g_map.reset();
        LUA->PushBool(false);
        LUA->PushString("the map could not be read");
        return 2;
    }
    LUA->PushBool(true);
    return 1;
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
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    setNumber(LUA, "version", map->version);
    setNumber(LUA, "revision", map->revision);
    setNumber(LUA, "faces", static_cast<double>(map->faces.size()));
    setNumber(LUA, "leafs", static_cast<double>(map->leafs.size()));
    setNumber(LUA, "nodes", static_cast<double>(map->nodes.size()));
    setNumber(LUA, "models", static_cast<double>(map->models.size()));
    setNumber(LUA, "brushes", static_cast<double>(map->brushes.size()));
    setNumber(LUA, "clusters", map->numClusters);
    setNumber(LUA, "staticPropVersion", map->staticPropVersion);
    return 1;
}

// Entities(): one table per entity, in lump order; each is a list of {key, value} pairs in file order.
LUA_FUNCTION_STATIC(Entities) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    int index = 0;
    for (const auto& entity : map->entities) {
        LUA->CreateTable();
        int pair = 0;
        for (const auto& [key, value] : entity.keys) {
            LUA->CreateTable();
            LUA->PushString(key.c_str(), static_cast<unsigned int>(key.size()));
            append(LUA, 1);
            LUA->PushString(value.c_str(), static_cast<unsigned int>(value.size()));
            append(LUA, 2);
            append(LUA, ++pair);
        }
        append(LUA, ++index);
    }
    return 1;
}

// Textures(): the texdata string table, in order.
LUA_FUNCTION_STATIC(Textures) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    int index = 0;
    for (const auto& name : map->textureNames) {
        LUA->PushString(name.c_str(), static_cast<unsigned int>(name.size()));
        append(LUA, ++index);
    }
    return 1;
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
        setString(L, "texture", std::string(map.texinfoTexture(f.texinfo)));
    } else {
        setNumber(L, "flags", 0);
        setString(L, "texture", "");
    }
}

// Faces(): every face, 1-based in Lua (field `index` is the map's 0-based index).
LUA_FUNCTION_STATIC(Faces) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->faces.size(); ++i) {
        pushFace(LUA, *map, i);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// Face(index): one face by its 0-based index, or nil.
LUA_FUNCTION_STATIC(Face) {
    const auto* map = loaded(LUA);
    const double value = LUA->CheckNumber(1);
    if (!(value >= 0 && value < static_cast<double>(map->faces.size())) || std::floor(value) != value) {
        LUA->PushNil();
        return 1;
    }
    pushFace(LUA, *map, static_cast<std::size_t>(value));
    return 1;
}

// FaceVertices(index): a face's corners in winding order.
LUA_FUNCTION_STATIC(FaceVertices) {
    const auto* map = loaded(LUA);
    const int index = intArg(LUA, 1, 0, static_cast<int>(map->faces.size()) - 1);
    LUA->CreateTable();
    int n = 0;
    for (const auto& v : map->faceVertices(static_cast<std::size_t>(index))) {
        pushVector(LUA, v);
        append(LUA, ++n);
    }
    return 1;
}

// TexInfo(index): a texinfo record (texture and lightmap vectors as 4-number lists), or nil.
LUA_FUNCTION_STATIC(TexInfo) {
    const auto* map = loaded(LUA);
    const double value = LUA->CheckNumber(1);
    if (!(value >= 0 && value < static_cast<double>(map->texinfo.size())) || std::floor(value) != value) {
        LUA->PushNil();
        return 1;
    }
    const auto& t = map->texinfo[static_cast<std::size_t>(value)];
    LUA->CreateTable();
    auto rows = [&](const char* key, const float (&m)[2][4]) {
        LUA->CreateTable();
        for (int r = 0; r < 2; ++r) {
            LUA->CreateTable();
            for (int c = 0; c < 4; ++c) {
                LUA->PushNumber(m[r][c]);
                append(LUA, c + 1);
            }
            append(LUA, r + 1);
        }
        LUA->SetField(-2, key);
    };
    rows("textureVecs", t.textureVecs);
    rows("lightmapVecs", t.lightmapVecs);
    setNumber(LUA, "flags", t.flags);
    setNumber(LUA, "texdata", t.texdata);
    setString(LUA, "texture", std::string(map->texinfoTexture(static_cast<int>(value))));
    if (t.texdata >= 0 && std::size_t(t.texdata) < map->texdata.size()) {
        const auto& d = map->texdata[std::size_t(t.texdata)];
        setVector(LUA, "reflectivity", d.reflectivity);
        setNumber(LUA, "width", d.width);
        setNumber(LUA, "height", d.height);
    }
    return 1;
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
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->leafs.size(); ++i) {
        pushLeaf(LUA, *map, i);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// LeafFaces(index): the 0-based indices of a leaf's faces.
LUA_FUNCTION_STATIC(LeafFaces) {
    const auto* map = loaded(LUA);
    const int index = intArg(LUA, 1, 0, static_cast<int>(map->leafs.size()) - 1);
    const auto& l = map->leafs[static_cast<std::size_t>(index)];
    LUA->CreateTable();
    for (unsigned i = 0; i < l.numleaffaces; ++i) {
        LUA->PushNumber(map->leafFaces[l.firstleafface + i]);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// Models(): the brush models, 1-based in Lua (`index` is 0-based; model 0 is the world).
LUA_FUNCTION_STATIC(Models) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->models.size(); ++i) {
        const auto& m = map->models[i];
        LUA->CreateTable();
        setNumber(LUA, "index", static_cast<double>(i));
        setVector(LUA, "mins", m.mins);
        setVector(LUA, "maxs", m.maxs);
        setVector(LUA, "origin", m.origin);
        setNumber(LUA, "headnode", m.headnode);
        setNumber(LUA, "firstface", m.firstface);
        setNumber(LUA, "numfaces", m.numfaces);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// StaticProps(): every static prop, 1-based in Lua (`index` is the map's 0-based index), with its model's name.
LUA_FUNCTION_STATIC(StaticProps) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->staticProps.size(); ++i) {
        const auto& p = map->staticProps[i];
        LUA->CreateTable();
        setNumber(LUA, "index", static_cast<double>(i));
        setString(LUA, "model", p.propType < map->staticPropModels.size() ? map->staticPropModels[p.propType] : "");
        setVector(LUA, "origin", p.origin);
        LUA->PushAngle(QAngle(p.angles.x, p.angles.y, p.angles.z));
        LUA->SetField(-2, "angles");
        setNumber(LUA, "propType", p.propType);
        setNumber(LUA, "firstLeaf", p.firstLeaf);
        setNumber(LUA, "leafCount", p.leafCount);
        setNumber(LUA, "solid", p.solid);
        setNumber(LUA, "flags", p.flags);
        setNumber(LUA, "skin", p.skin);
        setNumber(LUA, "fadeMinDist", p.fadeMinDist);
        setNumber(LUA, "fadeMaxDist", p.fadeMaxDist);
        setVector(LUA, "lightingOrigin", p.lightingOrigin);
        setNumber(LUA, "forcedFadeScale", p.forcedFadeScale);
        setNumber(LUA, "minDXLevel", p.minDXLevel);
        setNumber(LUA, "maxDXLevel", p.maxDXLevel);
        setNumber(LUA, "minCPULevel", p.minCPULevel);
        setNumber(LUA, "maxCPULevel", p.maxCPULevel);
        setNumber(LUA, "minGPULevel", p.minGPULevel);
        setNumber(LUA, "maxGPULevel", p.maxGPULevel);
        LUA->CreateTable();
        for (int c = 0; c < 4; ++c) {
            LUA->PushNumber(p.diffuseModulation[c]);
            append(LUA, c + 1);
        }
        LUA->SetField(-2, "diffuseModulation");
        setNumber(LUA, "disableX360", p.disableX360);
        setNumber(LUA, "flagsEx", p.flagsEx);
        setNumber(LUA, "uniformScale", p.uniformScale);
        setNumber(LUA, "lightmapResX", p.lightmapResX);
        setNumber(LUA, "lightmapResY", p.lightmapResY);
        LUA->CreateTable();
        for (unsigned l = 0; l < p.leafCount; ++l) {
            LUA->PushNumber(map->staticPropLeafs[p.firstLeaf + l]);
            append(LUA, static_cast<int>(l + 1));
        }
        LUA->SetField(-2, "leafs");
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// StaticPropModels(): the static prop model dictionary, in order.
LUA_FUNCTION_STATIC(StaticPropModels) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    int index = 0;
    for (const auto& name : map->staticPropModels) {
        LUA->PushString(name.c_str(), static_cast<unsigned int>(name.size()));
        append(LUA, ++index);
    }
    return 1;
}

// WorldLights(hdr): the world lights of the LDR (false) or HDR (true) lump, 1-based in Lua.
LUA_FUNCTION_STATIC(WorldLights) {
    const auto* map = loaded(LUA);
    const bool hdr = LUA->IsType(1, Type::Bool) && LUA->GetBool(1);
    const auto& lights = hdr ? map->worldLightsHDR : map->worldLights;
    LUA->CreateTable();
    for (std::size_t i = 0; i < lights.size(); ++i) {
        const auto& l = lights[i];
        LUA->CreateTable();
        setVector(LUA, "origin", l.origin);
        setVector(LUA, "intensity", l.intensity);
        setVector(LUA, "normal", l.normal);
        setNumber(LUA, "cluster", l.cluster);
        setNumber(LUA, "type", l.type);
        setNumber(LUA, "style", l.style);
        setNumber(LUA, "stopdot", l.stopdot);
        setNumber(LUA, "stopdot2", l.stopdot2);
        setNumber(LUA, "exponent", l.exponent);
        setNumber(LUA, "radius", l.radius);
        setNumber(LUA, "constant_attn", l.constantAttn);
        setNumber(LUA, "linear_attn", l.linearAttn);
        setNumber(LUA, "quadratic_attn", l.quadraticAttn);
        setNumber(LUA, "flags", l.flags);
        setNumber(LUA, "texinfo", l.texinfo);
        setNumber(LUA, "owner", l.owner);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// DispInfos(): every displacement's record, 1-based in Lua (`index` 0-based).
LUA_FUNCTION_STATIC(DispInfos) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->dispInfos.size(); ++i) {
        const auto& d = map->dispInfos[i];
        LUA->CreateTable();
        setNumber(LUA, "index", static_cast<double>(i));
        setVector(LUA, "startPosition", d.startPosition);
        setNumber(LUA, "dispVertStart", d.dispVertStart);
        setNumber(LUA, "dispTriStart", d.dispTriStart);
        setNumber(LUA, "power", d.power);
        setNumber(LUA, "minTess", d.minTess);
        setNumber(LUA, "smoothingAngle", d.smoothingAngle);
        setNumber(LUA, "contents", d.contents);
        setNumber(LUA, "mapFace", d.mapFace);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// DispVerts(): every displacement vertex record, 1-based in Lua: {vec = Vector, dist, alpha}.
LUA_FUNCTION_STATIC(DispVerts) {
    const auto* map = loaded(LUA);
    LUA->CreateTable();
    for (std::size_t i = 0; i < map->dispVerts.size(); ++i) {
        const auto& v = map->dispVerts[i];
        LUA->CreateTable();
        setVector(LUA, "vec", v.vec);
        setNumber(LUA, "dist", v.dist);
        setNumber(LUA, "alpha", v.alpha);
        append(LUA, static_cast<int>(i + 1));
    }
    return 1;
}

// Displacement(index): a displacement's surface: side, positions and normals (Vectors, rows of side), alphas, triangles
// (each three 1-based indices into positions), or nil and the reason.
LUA_FUNCTION_STATIC(Displacement) {
    const auto* map = loaded(LUA);
    const int index = intArg(LUA, 1, 0, static_cast<int>(map->dispInfos.size()) - 1);
    rtxmap::Map::DispSurface s;
    try {
        s = map->displacement(static_cast<std::size_t>(index));
    } catch (const std::exception& e) {
        LUA->PushNil();
        LUA->PushString(e.what());
        return 2;
    }
    LUA->CreateTable();
    setNumber(LUA, "side", s.side);
    LUA->CreateTable();
    for (std::size_t i = 0; i < s.positions.size(); ++i) {
        pushVector(LUA, s.positions[i]);
        append(LUA, static_cast<int>(i + 1));
    }
    LUA->SetField(-2, "positions");
    LUA->CreateTable();
    for (std::size_t i = 0; i < s.normals.size(); ++i) {
        pushVector(LUA, s.normals[i]);
        append(LUA, static_cast<int>(i + 1));
    }
    LUA->SetField(-2, "normals");
    LUA->CreateTable();
    for (std::size_t i = 0; i < s.alphas.size(); ++i) {
        LUA->PushNumber(s.alphas[i]);
        append(LUA, static_cast<int>(i + 1));
    }
    LUA->SetField(-2, "alphas");
    LUA->CreateTable();
    for (std::size_t i = 0; i < s.triangles.size(); ++i) {
        LUA->CreateTable();
        for (int c = 0; c < 3; ++c) {
            LUA->PushNumber(s.triangles[i][static_cast<std::size_t>(c)] + 1);
            append(LUA, c + 1);
        }
        append(LUA, static_cast<int>(i + 1));
    }
    LUA->SetField(-2, "triangles");
    return 1;
}

// LeafAt(position[, node]): the 0-based index of the leaf holding the position, walking from `node` (0).
LUA_FUNCTION_STATIC(LeafAt) {
    const auto* map = loaded(LUA);
    const auto p = vectorArg(LUA, 1);
    const int node = LUA->IsType(2, Type::Number) ? intArg(LUA, 2, 0, static_cast<int>(map->nodes.size())) : 0;
    LUA->PushNumber(map->leafAt(p, node));
    return 1;
}

// ContentsAt(position): the contents at a position (its leaf's, with those of its brushes that hold it).
LUA_FUNCTION_STATIC(ContentsAt) {
    const auto* map = loaded(LUA);
    LUA->PushNumber(map->contentsAt(vectorArg(LUA, 1)));
    return 1;
}

// LeafsInBox(mins, maxs[, node]): the 0-based indices of the leafs a box touches.
LUA_FUNCTION_STATIC(LeafsInBox) {
    const auto* map = loaded(LUA);
    const auto mins = vectorArg(LUA, 1), maxs = vectorArg(LUA, 2);
    const int node = LUA->IsType(3, Type::Number) ? intArg(LUA, 3, 0, static_cast<int>(map->nodes.size())) : 0;
    LUA->CreateTable();
    int n = 0;
    for (const int leaf : map->leafsInBox(mins, maxs, node)) {
        LUA->PushNumber(leaf);
        append(LUA, ++n);
    }
    return 1;
}

// VisibleClusters(cluster[, pas]): the clusters a cluster can see (or hear), as a list of 0-based numbers; an
// empty list without visibility data or for a cluster outside the map.
LUA_FUNCTION_STATIC(VisibleClusters) {
    const auto* map = loaded(LUA);
    const int cluster = static_cast<int>(LUA->CheckNumber(1));
    const bool pas = LUA->IsType(2, Type::Bool) && LUA->GetBool(2);
    const auto row = map->visibleClusters(cluster, pas);
    LUA->CreateTable();
    int n = 0;
    for (std::size_t byte = 0; byte < row.size(); ++byte)
        for (int bit = 0; bit < 8; ++bit)
            if (row[byte] & (1u << bit)) {
                LUA->PushNumber(static_cast<double>(byte * 8 + static_cast<std::size_t>(bit)));
                append(LUA, ++n);
            }
    return 1;
}

// Clusters(): the number of clusters (0 without visibility data).
LUA_FUNCTION_STATIC(Clusters) {
    LUA->PushNumber(loaded(LUA)->numClusters);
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

// TraceFaces(start, end): the first world face the segment meets (displacements by their surfaces), or nil.
// Returns {fraction, position = Vector, normal = Vector, face = 0-based index, dispinfo (or -1), texture, flags}.
LUA_FUNCTION_STATIC(TraceFaces) {
    const auto* map = loaded(LUA);
    const auto start = vectorArg(LUA, 1), end = vectorArg(LUA, 2);
    const rtxmap::Vec3 dir{end.x - start.x, end.y - start.y, end.z - start.z};
    Hit best;
    const auto& world = map->models[0];
    for (int f = world.firstface; f < world.firstface + world.numfaces; ++f) {
        const auto& face = map->faces[std::size_t(f)];
        rtxmap::Vec3 normal;
        if (face.dispinfo >= 0 && std::size_t(face.dispinfo) < map->dispInfos.size()) {
            rtxmap::Map::DispSurface s;
            try {
                s = map->displacement(std::size_t(face.dispinfo));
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
        const auto corners = map->faceVertices(std::size_t(f));
        for (std::size_t c = 1; c + 1 < corners.size(); ++c) {
            const float t = segmentTriangle(start, dir, corners[0], corners[c], corners[c + 1], normal);
            if (t < best.fraction) best = {t, f, -1, normal};
        }
    }
    if (best.face < 0) {
        LUA->PushNil();
        return 1;
    }
    const auto& face = map->faces[std::size_t(best.face)];
    // The face's normal faces the segment's start.
    rtxmap::Vec3 n = best.normal;
    if (n.x * dir.x + n.y * dir.y + n.z * dir.z > 0) n = {-n.x, -n.y, -n.z};
    LUA->CreateTable();
    setNumber(LUA, "fraction", best.fraction);
    setVector(LUA, "position", {start.x + dir.x * best.fraction, start.y + dir.y * best.fraction,
                                start.z + dir.z * best.fraction});
    setVector(LUA, "normal", n);
    setNumber(LUA, "face", best.face);
    setNumber(LUA, "dispinfo", best.dispinfo);
    setString(LUA, "texture", std::string(map->texinfoTexture(face.texinfo)));
    setNumber(LUA, "flags", face.texinfo >= 0 && std::size_t(face.texinfo) < map->texinfo.size()
                                ? map->texinfo[std::size_t(face.texinfo)].flags
                                : 0);
    return 1;
}

// LeafDisplacements(): for each leaf a displacement's base face's box touches, keyed by the leaf's 0-based index,
// the 0-based indices of those displacements' faces.
LUA_FUNCTION_STATIC(LeafDisplacements) {
    const auto* map = loaded(LUA);
    const auto leafs = map->displacementLeafs();
    LUA->CreateTable();
    for (std::size_t leaf = 0; leaf < leafs.size(); ++leaf) {
        if (leafs[leaf].empty()) continue;
        LUA->PushNumber(static_cast<double>(leaf));
        LUA->CreateTable();
        int n = 0;
        for (const auto face : leafs[leaf]) {
            LUA->PushNumber(face);
            append(LUA, ++n);
        }
        LUA->SetTable(-3);
    }
    return 1;
}

// BoxOutside(mins, maxs): true when a leaf the box touches is solid outside any cluster.
LUA_FUNCTION_STATIC(BoxOutside) {
    const auto* map = loaded(LUA);
    const auto mins = vectorArg(LUA, 1), maxs = vectorArg(LUA, 2);
    LUA->PushBool(map->boxOutside(mins, maxs));
    return 1;
}

// WorldFaceBounds([skipMins, skipMaxs]): the box of the world's faces that are not sky, leaving out faces wholly
// inside the given box (the 3D sky box); nil when no face counts.
LUA_FUNCTION_STATIC(WorldFaceBounds) {
    const auto* map = loaded(LUA);
    const bool skip = LUA->IsType(1, Type::Vector) && LUA->IsType(2, Type::Vector);
    rtxmap::Vec3 skipMins, skipMaxs, mins, maxs;
    if (skip) {
        skipMins = vectorArg(LUA, 1);
        skipMaxs = vectorArg(LUA, 2);
    }
    if (!map->worldFaceBounds(mins, maxs, skip, skipMins, skipMaxs)) {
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
    try {
        boxes = rtxmap::modelBoxes(rtxmap::Bytes(reinterpret_cast<const std::uint8_t*>(bytes), length));
    } catch (const std::exception& e) {
        LUA->PushNil();
        LUA->PushString(e.what());
        return 2;
    }
    pushVector(LUA, boxes.hullMin);
    pushVector(LUA, boxes.hullMax);
    pushVector(LUA, boxes.viewMin);
    pushVector(LUA, boxes.viewMax);
    return 4;
}

} // namespace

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
