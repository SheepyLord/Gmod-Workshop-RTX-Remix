// A reader of Source engine maps for the RTX fixes' NikNaks fallback (ADR 0388). See map_reader.h.
#include "map_reader.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <limits>

namespace rtxmap {
namespace {

void need(bool condition, const char* message) {
    if (!condition) throw Error(message);
}
Bytes slice(Bytes bytes, std::size_t at, std::size_t length) {
    need(at <= bytes.size && length <= bytes.size - at, "map record outside its lump");
    return Bytes(bytes.data + at, length);
}
std::uint32_t u32(Bytes b, std::size_t at) {
    const auto s = slice(b, at, 4).data;
    return std::uint32_t(s[0]) | (std::uint32_t(s[1]) << 8) | (std::uint32_t(s[2]) << 16) | (std::uint32_t(s[3]) << 24);
}
std::int32_t i32(Bytes b, std::size_t at) {
    const std::uint32_t bits = u32(b, at);
    std::int32_t value;
    std::memcpy(&value, &bits, 4);
    return value;
}
unsigned u16(Bytes b, std::size_t at) {
    const auto s = slice(b, at, 2).data;
    return unsigned(s[0]) | (unsigned(s[1]) << 8);
}
int i16(Bytes b, std::size_t at) { return static_cast<std::int16_t>(u16(b, at)); }
unsigned u8(Bytes b, std::size_t at) { return slice(b, at, 1).data[0]; }
// Floats are taken as stored; a value that is not finite becomes 0 so no NaN or infinity reaches Lua or a query.
float f32(Bytes b, std::size_t at) {
    const std::uint32_t bits = u32(b, at);
    float v;
    std::memcpy(&v, &bits, 4);
    return std::isfinite(v) ? v : 0.0f;
}
Vec3 vec(Bytes b, std::size_t at) { return {f32(b, at), f32(b, at + 4), f32(b, at + 8)}; }

std::size_t records(Bytes lump, std::size_t stride, std::size_t limit, const char* message) {
    need(lump.size % stride == 0 && lump.size / stride <= limit, message);
    return lump.size / stride;
}

constexpr std::uint32_t kVBSP = 0x50534256; // "VBSP"
constexpr std::uint32_t kLZMA = 0x414d5a4c; // "LZMA"
constexpr std::uint32_t kSPRP = 0x73707270; // 'sprp'

enum Lump : unsigned {
    kEntities = 0, kPlanes = 1, kTexData = 2, kVertexes = 3, kVisibility = 4, kNodes = 5, kTexInfo = 6, kFaces = 7,
    kLeafs = 10, kEdges = 12, kSurfEdges = 13, kModels = 14, kWorldLights = 15, kLeafFaces = 16, kLeafBrushes = 17,
    kBrushes = 18, kBrushSides = 19, kAreas = 20, kDispInfo = 26, kDispVerts = 33, kGame = 35, kTexDataStringData = 43,
    kTexDataStringTable = 44, kDispTris = 48, kWorldLightsHDR = 54,
};
constexpr std::array<unsigned, 23> kRead{kEntities, kPlanes, kTexData, kVertexes, kVisibility, kNodes, kTexInfo, kFaces,
    kLeafs, kEdges, kSurfEdges, kModels, kWorldLights, kLeafFaces, kLeafBrushes, kBrushes, kBrushSides, kDispInfo,
    kDispVerts, kTexDataStringData, kTexDataStringTable, kDispTris, kWorldLightsHDR};

struct Entry {
    std::uint32_t offset = 0, length = 0, version = 0, fourCC = 0;
};

class Loader {
public:
    Loader(std::uint64_t size, const ReadAt& readAt, const Inflate& inflate)
        : size_(size), readAt_(readAt), inflate_(inflate) {}

    std::vector<std::uint8_t> read(std::uint64_t offset, std::size_t length) {
        need(offset <= size_ && length <= size_ - offset, "map range outside the file");
        std::vector<std::uint8_t> out(length);
        if (length) readAt_(offset, out.data(), out.size());
        return out;
    }
    // A lump's bytes, inflated when stored with LZMA, counted against the budget.
    std::vector<std::uint8_t> lump(const Entry& e) {
        if (!e.length) return {};
        auto stored = read(e.offset, e.length);
        if (stored.size() >= 4 && u32(stored, 0) == kLZMA) return inflated(stored, e.fourCC);
        charge(stored.size());
        return stored;
    }
    std::vector<std::uint8_t> inflated(const std::vector<std::uint8_t>& stored, std::size_t expected) {
        need(stored.size() >= 17 && u32(stored, 0) == kLZMA, "invalid LZMA lump header");
        const std::size_t actual = u32(stored, 4), packed = u32(stored, 8);
        need(actual > 0 && packed == stored.size() - 17 && (!expected || expected == actual),
             "LZMA lump sizes do not match");
        need(stored[12] < 9 * 5 * 5 && u32(stored, 13) <= 64u * 1024 * 1024, "LZMA lump properties out of range");
        charge(actual);
        need(static_cast<bool>(inflate_), "the map stores a lump compressed and no decoder is available");
        std::vector<std::uint8_t> out(actual);
        need(inflate_(Bytes(stored), out.data(), out.size()), "an LZMA lump of the map is corrupt");
        return out;
    }
    void charge(std::size_t bytes) {
        need(bytes <= kMaxLoadedBytes - used_, "the map's lumps exceed the reader's 256 MiB budget");
        used_ += bytes;
    }

private:
    std::uint64_t size_;
    const ReadAt& readAt_;
    const Inflate& inflate_;
    std::size_t used_ = 0;
};

std::array<Entry, 64> directory(Bytes header, std::uint64_t fileSize, int& version, int& revision) {
    need(header.size >= kHeaderBytes && u32(header, 0) == kVBSP, "not a VBSP map");
    version = i32(header, 4);
    need(version >= 19 && version <= 21, "unsupported map version (expected 19 to 21)");
    // Left 4 Dead 2's version 21 stores version, offset, length; every other game offset, length, version.
    const bool swapped = version == 21 && u32(header, 8) < kHeaderBytes && u32(header, 12) >= kHeaderBytes;
    std::array<Entry, 64> entries{};
    for (unsigned i = 0; i < entries.size(); ++i) {
        const std::size_t at = 8 + i * 16;
        auto& e = entries[i];
        e.offset = u32(header, at + (swapped ? 4 : 0));
        e.length = u32(header, at + (swapped ? 8 : 4));
        e.version = u32(header, at + (swapped ? 0 : 8));
        e.fourCC = u32(header, at + 12);
        need(!e.length || (e.offset >= kHeaderBytes && e.offset <= fileSize && e.length <= fileSize - e.offset),
             "a lump lies outside the map file");
    }
    revision = i32(header, 1032);
    return entries;
}

void readPlanes(Bytes b, Map& map) {
    map.planes.resize(records(b, 20, 1u << 20, "invalid plane lump"));
    for (std::size_t n = 0; n < map.planes.size(); ++n)
        map.planes[n] = {vec(b, n * 20), f32(b, n * 20 + 12), i32(b, n * 20 + 16)};
}

// The tree that splits the world into leafs. The planes come first.
void readTree(Bytes nodes, Bytes leafs, std::uint32_t leafVersion, Map& map) {
    {
        const auto b = nodes;
        map.nodes.resize(records(b, 32, 1u << 21, "invalid node lump"));
        for (std::size_t n = 0; n < map.nodes.size(); ++n) {
            auto& node = map.nodes[n];
            const auto at = n * 32;
            node.planenum = i32(b, at);
            node.children[0] = i32(b, at + 4);
            node.children[1] = i32(b, at + 8);
            for (unsigned a = 0; a < 3; ++a) {
                node.mins[a] = static_cast<std::int16_t>(i16(b, at + 12 + a * 2));
                node.maxs[a] = static_cast<std::int16_t>(i16(b, at + 18 + a * 2));
            }
            node.firstface = u16(b, at + 24);
            node.numfaces = u16(b, at + 26);
            node.area = i16(b, at + 28);
            need(node.planenum >= 0 && std::size_t(node.planenum) < map.planes.size(), "node plane index");
        }
    }
    {
        const auto b = leafs;
        need(leafVersion <= 1, "unsupported leaf lump version");
        // Version 0 keeps each leaf's ambient light cube inside the record (56 bytes); version 1 does not (32).
        const std::size_t stride = leafVersion == 0 ? 56 : 32;
        map.leafs.resize(records(b, stride, 1u << 21, "invalid leaf lump"));
        for (std::size_t n = 0; n < map.leafs.size(); ++n) {
            auto& leaf = map.leafs[n];
            const auto at = n * stride;
            leaf.contents = i32(b, at);
            leaf.cluster = i16(b, at + 4);
            const unsigned bits = u16(b, at + 6);
            leaf.area = static_cast<int>(bits & 0x1ff); // area:9
            leaf.flags = static_cast<int>(bits >> 9);   // flags:7
            for (unsigned a = 0; a < 3; ++a) {
                leaf.mins[a] = static_cast<std::int16_t>(i16(b, at + 8 + a * 2));
                leaf.maxs[a] = static_cast<std::int16_t>(i16(b, at + 14 + a * 2));
            }
            leaf.firstleafface = u16(b, at + 20);
            leaf.numleaffaces = u16(b, at + 22);
            leaf.firstleafbrush = u16(b, at + 24);
            leaf.numleafbrushes = u16(b, at + 26);
            leaf.leafWaterDataID = i16(b, at + 28);
        }
    }
    for (const auto& node : map.nodes)
        for (const int child : node.children) {
            if (child >= 0) need(std::size_t(child) < map.nodes.size(), "node child index");
            else need(std::size_t(-std::int64_t(child) - 1) < map.leafs.size(), "node leaf index");
        }
}

// How many area portals lead out of each area. A map without them has one area, or areas sealed from each other.
void readAreas(Bytes b, Map& map) {
    map.areaPortals.resize(records(b, 8, 512, "invalid area lump"));
    for (std::size_t n = 0; n < map.areaPortals.size(); ++n) map.areaPortals[n] = i32(b, n * 8);
}

// The entity lump: text, ended by a NUL.
void readEntities(Bytes b, Map& map) {
    std::string_view text(reinterpret_cast<const char*>(b.data), b.size);
    if (const auto nul = text.find('\0'); nul != std::string_view::npos) text = text.substr(0, nul);
    map.entities = parseEntities(text);
}

void readStaticProps(Loader& loader, Bytes game, Map& map) {
    if (game.size < 4) return;
    const auto count = u32(game, 0);
    need(count <= 128 && 4 + std::size_t(count) * 16 <= game.size, "invalid game lump directory");
    for (std::size_t at = 4; at < 4 + std::size_t(count) * 16; at += 16) {
        if (u32(game, at) != kSPRP) continue;
        const unsigned flags = u16(game, at + 4), version = u16(game, at + 6);
        const std::uint32_t offset = u32(game, at + 8), length = u32(game, at + 12);
        need(version >= 4 && version <= 12 && !(flags & ~1u), "unsupported static prop lump");
        std::vector<std::uint8_t> payload;
        if (flags & 1) {
            const auto head = loader.read(offset, 17);
            need(u32(head, 0) == kLZMA, "invalid compressed static prop lump");
            // The directory holds the packed or the actual length, as the game that wrote it did.
            const std::size_t packed = std::size_t(u32(head, 8)) + 17;
            need(length == packed || length == u32(head, 4), "compressed static prop lump size mismatch");
            payload = loader.inflated(loader.read(offset, packed), 0);
        } else {
            payload = loader.read(offset, length);
            loader.charge(payload.size());
        }
        const Bytes data(payload);
        const auto names = u32(data, 0);
        need(names <= 65536, "too many static prop models");
        std::size_t cursor = 4;
        map.staticPropModels.reserve(names);
        for (unsigned n = 0; n < names; ++n, cursor += 128) {
            const auto raw = slice(data, cursor, 128);
            const auto end = std::find(raw.data, raw.data + raw.size, std::uint8_t(0));
            map.staticPropModels.emplace_back(reinterpret_cast<const char*>(raw.data), std::size_t(end - raw.data));
        }
        const auto leafs = u32(data, cursor);
        cursor += 4;
        need(leafs <= 4u * 1024 * 1024, "too many static prop leafs");
        const auto leafBytes = slice(data, cursor, std::size_t(leafs) * 2);
        map.staticPropLeafs.resize(leafs);
        for (unsigned l = 0; l < leafs; ++l) map.staticPropLeafs[l] = u16(leafBytes, std::size_t(l) * 2);
        cursor += std::size_t(leafs) * 2;
        const auto props = u32(data, cursor);
        cursor += 4;
        need(props <= 1024u * 1024, "too many static props");
        map.staticPropVersion = static_cast<int>(version);
        if (!props) return;
        const std::size_t rest = data.size - std::min(cursor, data.size);
        need(rest % props == 0, "static prop records do not fill their lump");
        const std::size_t stride = rest / props;
        need(stride >= 56 && stride <= 128 && stride % 4 == 0, "unsupported static prop record size");
        map.staticProps.resize(props);
        for (unsigned p = 0; p < props; ++p) {
            const auto r = slice(data, cursor + std::size_t(p) * stride, stride);
            auto& s = map.staticProps[p];
            s.origin = vec(r, 0);
            s.angles = vec(r, 12);
            s.propType = u16(r, 24);
            s.firstLeaf = u16(r, 26);
            s.leafCount = u16(r, 28);
            s.solid = u8(r, 30);
            s.flags = u8(r, 31);
            s.skin = i32(r, 32);
            s.fadeMinDist = f32(r, 36);
            s.fadeMaxDist = f32(r, 40);
            s.lightingOrigin = vec(r, 44);
            if (stride >= 60) s.forcedFadeScale = f32(r, 56);
            // Source 2013's version 10 (and TF2's version 7) keep DirectX levels, then 32-bit flags and the
            // lightmap resolution: 72 bytes. Left 4 Dead's 7 and 8 have levels or CPU/GPU levels, then a colour;
            // 9 adds the Xbox 360 switch; CS:GO's 10 adds wider flags and its 11 a uniform scale.
            const bool source2013 = stride == 72 && (version == 10 || version == 7);
            if (version <= 7 || source2013) {
                if (stride >= 64) {
                    s.minDXLevel = u16(r, 60);
                    s.maxDXLevel = u16(r, 62);
                }
            } else if (stride >= 64) {
                s.minCPULevel = u8(r, 60);
                s.maxCPULevel = u8(r, 61);
                s.minGPULevel = u8(r, 62);
                s.maxGPULevel = u8(r, 63);
            }
            if (source2013) {
                s.flags = u32(r, 64);
                s.lightmapResX = u16(r, 68);
                s.lightmapResY = u16(r, 70);
            } else {
                if (stride >= 68 && version >= 7)
                    for (unsigned c = 0; c < 4; ++c) s.diffuseModulation[c] = static_cast<std::uint8_t>(u8(r, 64 + c));
                if (stride >= 72 && version >= 9) s.disableX360 = u8(r, 68);
                if (stride >= 76 && version >= 10) s.flagsEx = u32(r, 72);
                if (stride >= 80 && version >= 11) {
                    const float scale = f32(r, 76);
                    s.uniformScale = scale > 0 ? scale : 1;
                }
            }
        }
        return; // a map has one static prop lump
    }
}

std::string lower(std::string_view text) {
    std::string out(text);
    for (auto& c : out) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return out;
}

} // namespace

const std::string* Entity::find(std::string_view key) const {
    for (const auto& [k, v] : keys) {
        if (k.size() != key.size()) continue;
        bool same = true;
        for (std::size_t i = 0; i < k.size() && same; ++i)
            same = std::tolower(static_cast<unsigned char>(k[i])) == std::tolower(static_cast<unsigned char>(key[i]));
        if (same) return &v;
    }
    return nullptr;
}

std::vector<Entity> parseEntities(std::string_view text) {
    std::vector<Entity> out;
    std::size_t i = 0;
    auto skip = [&] {
        while (i < text.size() && (std::isspace(static_cast<unsigned char>(text[i])) || text[i] == '\0')) ++i;
    };
    auto token = [&](std::string& value) {
        skip();
        need(i < text.size(), "entity text ends inside an entity");
        if (text[i] == '"') {
            const auto end = text.find('"', i + 1);
            need(end != std::string_view::npos, "entity text has an unterminated string");
            value.assign(text.substr(i + 1, end - i - 1));
            i = end + 1;
        } else {
            const auto start = i;
            while (i < text.size() && !std::isspace(static_cast<unsigned char>(text[i])) && text[i] != '"' &&
                   text[i] != '{' && text[i] != '}' && text[i] != '\0')
                ++i;
            need(i > start, "entity text has an empty token");
            value.assign(text.substr(start, i - start));
        }
    };
    while (true) {
        skip();
        if (i >= text.size()) break;
        need(text[i] == '{', "entity text expected '{'");
        ++i;
        Entity entity;
        while (true) {
            skip();
            need(i < text.size(), "entity text ends inside an entity");
            if (text[i] == '}') {
                ++i;
                break;
            }
            std::string key, value;
            token(key);
            token(value);
            entity.keys.emplace_back(std::move(key), std::move(value));
            need(entity.keys.size() <= 65536, "an entity has too many keys");
        }
        out.push_back(std::move(entity));
        need(out.size() <= 1024u * 1024, "too many entities");
    }
    return out;
}

void readTextureNames(Bytes table, Bytes data, Map& map) {
    const auto n = records(table, 4, 65536, "invalid texture name table");
    map.textureNames.resize(n);
    for (std::size_t t = 0; t < n; ++t) {
        const auto at = u32(table, t * 4);
        need(at < data.size, "texture name outside its lump");
        const auto* begin = data.data + at;
        const auto* end = std::find(begin, data.data + data.size, std::uint8_t(0));
        map.textureNames[t].assign(reinterpret_cast<const char*>(begin), std::size_t(end - begin));
    }
}

Map Map::read(std::uint64_t fileSize, const ReadAt& readAt, const Inflate& inflate, Parts parts) {
    Loader loader(fileSize, readAt, inflate);
    Map map;
    const auto header = loader.read(0, kHeaderBytes);
    const auto entries = directory(header, fileSize, map.version, map.revision);
    if (parts == Parts::Places) {
        readPlanes(Bytes(loader.lump(entries[kPlanes])), map);
        const auto nodes = loader.lump(entries[kNodes]), leafs = loader.lump(entries[kLeafs]);
        readTree(Bytes(nodes), Bytes(leafs), entries[kLeafs].version, map);
        readAreas(Bytes(loader.lump(entries[kAreas])), map);
        readEntities(Bytes(loader.lump(entries[kEntities])), map);
        return map;
    }
    if (parts == Parts::Names) {
        const auto table = loader.lump(entries[kTexDataStringTable]), data = loader.lump(entries[kTexDataStringData]);
        readTextureNames(Bytes(table), Bytes(data), map);
        // What follows is worth having, not needed: a map with an odd entity or prop still has its walls.
        try { readEntities(Bytes(loader.lump(entries[kEntities])), map); } catch (const Error&) { map.entities.clear(); }
        try {
            if (entries[kGame].length) { const auto game = loader.lump(entries[kGame]); readStaticProps(loader, Bytes(game), map); }
        } catch (const Error&) {}
        return map;
    }
    std::array<std::vector<std::uint8_t>, 64> lumps;
    for (const unsigned i : kRead) lumps[i] = loader.lump(entries[i]);
    auto get = [&](unsigned i) { return Bytes(lumps[i]); };

    // Planes, vertexes, edges, surfedges. Compilers leave edges that name no vertex, edge 0 among them, and surfedges of
    // such edges. No face uses them, so they are kept as stored: faceVertices() checks what a face does use.
    readPlanes(get(kPlanes), map);
    {
        const auto b = get(kVertexes);
        map.vertexes.resize(records(b, 12, 1u << 21, "invalid vertex lump"));
        for (std::size_t n = 0; n < map.vertexes.size(); ++n) map.vertexes[n] = vec(b, n * 12);
    }
    {
        const auto b = get(kEdges);
        map.edges.resize(records(b, 4, 1u << 22, "invalid edge lump"));
        for (std::size_t n = 0; n < map.edges.size(); ++n) map.edges[n] = {u16(b, n * 4), u16(b, n * 4 + 2)};
    }
    {
        const auto b = get(kSurfEdges);
        map.surfedges.resize(records(b, 4, 1u << 23, "invalid surfedge lump"));
        for (std::size_t n = 0; n < map.surfedges.size(); ++n) map.surfedges[n] = i32(b, n * 4);
    }
    // Texture names, texdata, texinfo.
    readTextureNames(get(kTexDataStringTable), get(kTexDataStringData), map);
    {
        const auto b = get(kTexData);
        map.texdata.resize(records(b, 32, 65536, "invalid texdata lump"));
        for (std::size_t n = 0; n < map.texdata.size(); ++n) {
            auto& t = map.texdata[n];
            const auto at = n * 32;
            t.reflectivity = vec(b, at);
            t.nameId = i32(b, at + 12);
            t.width = i32(b, at + 16);
            t.height = i32(b, at + 20);
            t.viewWidth = i32(b, at + 24);
            t.viewHeight = i32(b, at + 28);
        }
    }
    {
        const auto b = get(kTexInfo);
        map.texinfo.resize(records(b, 72, 1u << 20, "invalid texinfo lump"));
        for (std::size_t n = 0; n < map.texinfo.size(); ++n) {
            auto& t = map.texinfo[n];
            const auto at = n * 72;
            for (unsigned r = 0; r < 2; ++r)
                for (unsigned c = 0; c < 4; ++c) {
                    t.textureVecs[r][c] = f32(b, at + (r * 4 + c) * 4);
                    t.lightmapVecs[r][c] = f32(b, at + 32 + (r * 4 + c) * 4);
                }
            t.flags = i32(b, at + 64);
            t.texdata = i32(b, at + 68);
        }
    }
    // Faces.
    {
        const auto b = get(kFaces);
        need(entries[kFaces].version <= 2, "unsupported face lump version");
        map.faces.resize(records(b, 56, 1u << 21, "invalid face lump"));
        for (std::size_t n = 0; n < map.faces.size(); ++n) {
            auto& f = map.faces[n];
            const auto at = n * 56;
            f.planenum = u16(b, at);
            f.side = u8(b, at + 2);
            f.onNode = u8(b, at + 3);
            f.firstedge = i32(b, at + 4);
            f.numedges = i16(b, at + 8);
            f.texinfo = i16(b, at + 10);
            f.dispinfo = i16(b, at + 12);
            f.surfaceFogVolumeID = i16(b, at + 14);
            for (unsigned s = 0; s < 4; ++s) f.styles[s] = static_cast<std::uint8_t>(u8(b, at + 16 + s));
            f.lightofs = i32(b, at + 20);
            f.area = f32(b, at + 24);
            f.lightmapMins[0] = i32(b, at + 28);
            f.lightmapMins[1] = i32(b, at + 32);
            f.lightmapSize[0] = i32(b, at + 36);
            f.lightmapSize[1] = i32(b, at + 40);
            f.origFace = i32(b, at + 44);
            f.numPrims = u16(b, at + 48);
            f.firstPrimID = u16(b, at + 50);
            f.smoothingGroups = u32(b, at + 52);
            need(f.planenum < map.planes.size(), "face plane index");
            need(f.firstedge >= 0 && f.numedges >= 0 &&
                     std::size_t(f.firstedge) + std::size_t(f.numedges) <= map.surfedges.size(),
                 "face edge range");
        }
    }
    readTree(get(kNodes), get(kLeafs), entries[kLeafs].version, map);
    {
        const auto b = get(kLeafFaces);
        map.leafFaces.resize(records(b, 2, 1u << 22, "invalid leaf face lump"));
        for (std::size_t n = 0; n < map.leafFaces.size(); ++n) map.leafFaces[n] = u16(b, n * 2);
    }
    {
        const auto b = get(kLeafBrushes);
        map.leafBrushes.resize(records(b, 2, 1u << 22, "invalid leaf brush lump"));
        for (std::size_t n = 0; n < map.leafBrushes.size(); ++n) map.leafBrushes[n] = u16(b, n * 2);
    }
    for (const auto& leaf : map.leafs) {
        need(std::size_t(leaf.firstleafface) + leaf.numleaffaces <= map.leafFaces.size(), "leaf face range");
        need(std::size_t(leaf.firstleafbrush) + leaf.numleafbrushes <= map.leafBrushes.size(), "leaf brush range");
    }
    // Models, brushes, brush sides.
    {
        const auto b = get(kModels);
        map.models.resize(records(b, 48, 1u << 16, "invalid model lump"));
        need(!map.models.empty(), "the map has no world model");
        for (std::size_t n = 0; n < map.models.size(); ++n) {
            auto& m = map.models[n];
            const auto at = n * 48;
            m.mins = vec(b, at);
            m.maxs = vec(b, at + 12);
            m.origin = vec(b, at + 24);
            m.headnode = i32(b, at + 36);
            m.firstface = i32(b, at + 40);
            m.numfaces = i32(b, at + 44);
            need(m.headnode >= 0 && (map.nodes.empty() || std::size_t(m.headnode) < map.nodes.size()),
                 "model head node index");
            need(m.firstface >= 0 && m.numfaces >= 0 &&
                     std::size_t(m.firstface) + std::size_t(m.numfaces) <= map.faces.size(),
                 "model face range");
        }
    }
    {
        const auto b = get(kBrushes);
        map.brushes.resize(records(b, 12, 1u << 20, "invalid brush lump"));
        for (std::size_t n = 0; n < map.brushes.size(); ++n)
            map.brushes[n] = {i32(b, n * 12), i32(b, n * 12 + 4), i32(b, n * 12 + 8)};
    }
    {
        const auto b = get(kBrushSides);
        map.brushSides.resize(records(b, 8, 1u << 22, "invalid brush side lump"));
        for (std::size_t n = 0; n < map.brushSides.size(); ++n) {
            map.brushSides[n] = {u16(b, n * 8), i16(b, n * 8 + 2), i16(b, n * 8 + 4), i16(b, n * 8 + 6)};
            need(map.brushSides[n].planenum < map.planes.size(), "brush side plane index");
        }
    }
    for (const auto& brush : map.brushes)
        need(brush.firstside >= 0 && brush.numsides >= 0 &&
                 std::size_t(brush.firstside) + std::size_t(brush.numsides) <= map.brushSides.size(),
             "brush side range");
    for (const auto index : map.leafBrushes) need(index < map.brushes.size(), "leaf brush index");
    for (const auto index : map.leafFaces) need(index < map.faces.size(), "leaf face index");
    // Displacements.
    {
        const auto b = get(kDispInfo);
        map.dispInfos.resize(records(b, 176, 1u << 16, "invalid displacement lump"));
        for (std::size_t n = 0; n < map.dispInfos.size(); ++n) {
            auto& d = map.dispInfos[n];
            const auto at = n * 176;
            d.startPosition = vec(b, at);
            d.dispVertStart = i32(b, at + 12);
            d.dispTriStart = i32(b, at + 16);
            d.power = i32(b, at + 20);
            d.minTess = i32(b, at + 24);
            d.smoothingAngle = f32(b, at + 28);
            d.contents = i32(b, at + 32);
            d.mapFace = u16(b, at + 36);
            d.lightmapAlphaStart = i32(b, at + 40);
            d.lightmapSamplePositionStart = i32(b, at + 44);
            for (unsigned v = 0; v < 10; ++v) d.allowedVerts[v] = u32(b, at + 136 + v * 4);
        }
    }
    {
        const auto b = get(kDispVerts);
        map.dispVerts.resize(records(b, 20, 1u << 23, "invalid displacement vertex lump"));
        for (std::size_t n = 0; n < map.dispVerts.size(); ++n)
            map.dispVerts[n] = {vec(b, n * 20), f32(b, n * 20 + 12), f32(b, n * 20 + 16)};
    }
    {
        const auto b = get(kDispTris);
        map.dispTris.resize(records(b, 2, 1u << 24, "invalid displacement triangle lump"));
        for (std::size_t n = 0; n < map.dispTris.size(); ++n) map.dispTris[n] = static_cast<std::uint16_t>(u16(b, n * 2));
    }
    // World lights: 88 bytes with flags; the early 84-byte record has none. GMod's version 20 maps store 88-byte
    // records under lump version 0, so the record size follows the lump's length where only one size fits.
    auto lights = [&](unsigned lump, std::vector<WorldLight>& out) {
        const auto b = get(lump);
        if (b.empty()) return;
        std::size_t stride = entries[lump].version >= 1 ? 88 : (b.size % 88 == 0 ? 88 : 84);
        if (entries[lump].version == 0 && b.size % 88 == 0 && b.size % 84 == 0 && map.version < 20) stride = 84;
        out.resize(records(b, stride, 1u << 16, "invalid world light lump"));
        for (std::size_t n = 0; n < out.size(); ++n) {
            auto& l = out[n];
            const auto at = n * stride;
            l.origin = vec(b, at);
            l.intensity = vec(b, at + 12);
            l.normal = vec(b, at + 24);
            l.cluster = i32(b, at + 36);
            l.type = i32(b, at + 40);
            l.style = i32(b, at + 44);
            l.stopdot = f32(b, at + 48);
            l.stopdot2 = f32(b, at + 52);
            l.exponent = f32(b, at + 56);
            l.radius = f32(b, at + 60);
            l.constantAttn = f32(b, at + 64);
            l.linearAttn = f32(b, at + 68);
            l.quadraticAttn = f32(b, at + 72);
            const std::size_t tail = stride == 88 ? 80 : 76;
            if (stride == 88) l.flags = i32(b, at + 76);
            l.texinfo = i32(b, at + tail);
            l.owner = i32(b, at + tail + 4);
        }
    };
    lights(kWorldLights, map.worldLights);
    lights(kWorldLightsHDR, map.worldLightsHDR);
    // Visibility.
    {
        const auto b = get(kVisibility);
        if (b.size >= 4) {
            const auto clusters = i32(b, 0);
            need(clusters >= 0 && clusters <= (1 << 20) && 4 + std::size_t(clusters) * 8 <= b.size,
                 "invalid visibility lump");
            map.numClusters = clusters;
            map.visOffsets.resize(std::size_t(clusters));
            for (std::size_t c = 0; c < map.visOffsets.size(); ++c) {
                map.visOffsets[c] = {u32(b, 4 + c * 8), u32(b, 8 + c * 8)};
                need(map.visOffsets[c][0] <= b.size && map.visOffsets[c][1] <= b.size, "visibility offset");
            }
            map.visData.assign(b.data, b.data + b.size);
        }
    }
    readEntities(get(kEntities), map);
    // The game lump: only the static props.
    if (entries[kGame].length) {
        const auto game = loader.lump(entries[kGame]);
        readStaticProps(loader, Bytes(game), map);
    }
    for (const auto& prop : map.staticProps) {
        need(prop.propType < map.staticPropModels.size() || map.staticPropModels.empty(), "static prop model index");
        need(std::size_t(prop.firstLeaf) + prop.leafCount <= map.staticPropLeafs.size(), "static prop leaf range");
    }
    return map;
}

std::string_view Map::texinfoTexture(int index) const {
    if (index < 0 || std::size_t(index) >= texinfo.size()) return {};
    const int data = texinfo[std::size_t(index)].texdata;
    if (data < 0 || std::size_t(data) >= texdata.size()) return {};
    const int name = texdata[std::size_t(data)].nameId;
    if (name < 0 || std::size_t(name) >= textureNames.size()) return {};
    return textureNames[std::size_t(name)];
}

std::vector<Vec3> Map::faceVertices(std::size_t index) const {
    std::vector<Vec3> out;
    if (index >= faces.size()) return out;
    const auto& f = faces[index];
    out.reserve(std::size_t(f.numedges));
    for (int e = 0; e < f.numedges; ++e) {
        const int side = surfedges[std::size_t(f.firstedge + e)];
        const auto edge = std::size_t(side < 0 ? -std::int64_t(side) : std::int64_t(side));
        // read() leaves this to here: a face has no corners when a side of it is no edge of the map or lacks a vertex.
        if (edge >= edges.size() || edges[edge][0] >= vertexes.size() || edges[edge][1] >= vertexes.size()) return {};
        out.push_back(vertexes[edges[edge][side < 0 ? 1 : 0]]);
    }
    return out;
}

int Map::leafAt(const Vec3& p, int node) const {
    if (nodes.empty()) return leafs.empty() ? -1 : 0;
    if (node < 0) return -1 - node;
    std::size_t steps = 0;
    while (node >= 0) {
        if (std::size_t(node) >= nodes.size() || ++steps > nodes.size()) return -1;
        const auto& n = nodes[std::size_t(node)];
        const auto& plane = planes[std::size_t(n.planenum)];
        const float d = plane.normal.x * p.x + plane.normal.y * p.y + plane.normal.z * p.z - plane.dist;
        node = n.children[d >= 0 ? 0 : 1];
    }
    return -1 - node;
}

int Map::contentsAt(const Vec3& p) const {
    const int leaf = leafAt(p);
    if (leaf < 0 || std::size_t(leaf) >= leafs.size()) return 0;
    const auto& l = leafs[std::size_t(leaf)];
    int contents = l.contents;
    for (unsigned i = 0; i < l.numleafbrushes; ++i) {
        const auto& brush = brushes[leafBrushes[l.firstleafbrush + i]];
        bool inside = brush.numsides > 0;
        for (int s = 0; s < brush.numsides && inside; ++s) {
            const auto& plane = planes[brushSides[std::size_t(brush.firstside + s)].planenum];
            inside = plane.normal.x * p.x + plane.normal.y * p.y + plane.normal.z * p.z - plane.dist <= 0;
        }
        if (inside) contents |= brush.contents;
    }
    return contents;
}

std::vector<int> Map::leafsInBox(const Vec3& mins, const Vec3& maxs, int node) const {
    std::vector<int> out;
    if (nodes.empty()) {
        if (!leafs.empty()) out.push_back(0);
        return out;
    }
    std::vector<int> stack{node};
    std::vector<bool> seen(leafs.size());
    std::size_t steps = 0;
    while (!stack.empty()) {
        const int current = stack.back();
        stack.pop_back();
        if (++steps > nodes.size() + leafs.size() + 1) break;
        if (current < 0) {
            const auto leaf = std::size_t(-std::int64_t(current) - 1);
            if (leaf < leafs.size() && !seen[leaf]) {
                seen[leaf] = true;
                out.push_back(static_cast<int>(leaf));
            }
            continue;
        }
        if (std::size_t(current) >= nodes.size()) continue;
        const auto& n = nodes[std::size_t(current)];
        const auto& pl = planes[std::size_t(n.planenum)];
        // The box's extent along the plane's normal: the nearest and farthest corners.
        float nearD = -pl.dist, farD = -pl.dist;
        const float normal[3] = {pl.normal.x, pl.normal.y, pl.normal.z};
        const float lo[3] = {mins.x, mins.y, mins.z}, hi[3] = {maxs.x, maxs.y, maxs.z};
        for (unsigned a = 0; a < 3; ++a) {
            nearD += normal[a] * (normal[a] >= 0 ? lo[a] : hi[a]);
            farD += normal[a] * (normal[a] >= 0 ? hi[a] : lo[a]);
        }
        // Pushed in reverse so the front child is walked first. A box that touches the plane counts on both sides.
        if (nearD <= 0) stack.push_back(n.children[1]);
        if (farD >= 0) stack.push_back(n.children[0]);
    }
    return out;
}

std::vector<std::uint8_t> Map::visibleClusters(int cluster, bool pas) const {
    std::vector<std::uint8_t> row;
    if (cluster < 0 || cluster >= numClusters || visData.empty()) return row;
    const std::size_t bytes = (std::size_t(numClusters) + 7) / 8;
    row.assign(bytes, 0);
    std::size_t in = visOffsets[std::size_t(cluster)][pas ? 1 : 0], out = 0;
    // Run-length coding of zero bytes: a 0 is followed by how many zero bytes it stands for.
    while (out < bytes && in < visData.size()) {
        const std::uint8_t value = visData[in++];
        if (value) {
            row[out++] = value;
            continue;
        }
        if (in >= visData.size()) break;
        out += visData[in++];
    }
    return row;
}

Map::DispSurface Map::displacement(std::size_t index) const {
    DispSurface s;
    if (index >= dispInfos.size()) return s;
    const auto& info = dispInfos[index];
    need(info.power >= 2 && info.power <= 4, "unsupported displacement power");
    need(info.mapFace < faces.size(), "displacement face index");
    const auto corners = faceVertices(info.mapFace);
    need(corners.size() == 4, "a displacement's face is not a quad");
    const int side = (1 << info.power) + 1;
    const std::size_t count = std::size_t(side) * std::size_t(side);
    need(info.dispVertStart >= 0 && std::size_t(info.dispVertStart) + count <= dispVerts.size(),
         "displacement vertex range");
    // The grid starts at the corner nearest the stored start position and runs around the quad's winding.
    unsigned first = 0;
    auto distance = [&](const Vec3& v) {
        const float dx = v.x - info.startPosition.x, dy = v.y - info.startPosition.y, dz = v.z - info.startPosition.z;
        return dx * dx + dy * dy + dz * dz;
    };
    for (unsigned c = 1; c < 4; ++c)
        if (distance(corners[c]) < distance(corners[first])) first = c;
    const Vec3 c0 = corners[first], c1 = corners[(first + 1) % 4], c2 = corners[(first + 2) % 4],
               c3 = corners[(first + 3) % 4];
    s.side = side;
    s.positions.resize(count);
    s.alphas.resize(count);
    for (int y = 0; y < side; ++y)
        for (int x = 0; x < side; ++x) {
            const float u = float(x) / float(side - 1), v = float(y) / float(side - 1);
            // Rows run from c0 towards c1 and from c3 towards c2; columns from the c0-c3 edge to the c1-c2 edge.
            const Vec3 a{c0.x + (c3.x - c0.x) * u, c0.y + (c3.y - c0.y) * u, c0.z + (c3.z - c0.z) * u};
            const Vec3 b{c1.x + (c2.x - c1.x) * u, c1.y + (c2.y - c1.y) * u, c1.z + (c2.z - c1.z) * u};
            const Vec3 base{a.x + (b.x - a.x) * v, a.y + (b.y - a.y) * v, a.z + (b.z - a.z) * v};
            const auto& dv = dispVerts[std::size_t(info.dispVertStart) + std::size_t(y) * side + x];
            s.positions[std::size_t(y) * side + x] = {base.x + dv.vec.x * dv.dist, base.y + dv.vec.y * dv.dist,
                                                      base.z + dv.vec.z * dv.dist};
            s.alphas[std::size_t(y) * side + x] = dv.alpha;
        }
    for (int y = 0; y + 1 < side; ++y)
        for (int x = 0; x + 1 < side; ++x) {
            const unsigned a = unsigned(y * side + x), b = a + 1, c = a + unsigned(side), d = c + 1;
            if ((x + y) & 1) {
                s.triangles.push_back({a, c, b});
                s.triangles.push_back({b, c, d});
            } else {
                s.triangles.push_back({a, c, d});
                s.triangles.push_back({a, d, b});
            }
        }
    // Each vertex's normal: the sum of its triangles' normals (each as long as twice its area), made unit length;
    // turned to the base face's side, the side the map's own normal points to.
    s.normals.assign(count, Vec3{});
    for (const auto& t : s.triangles) {
        const auto& p0 = s.positions[t[0]];
        const auto& p1 = s.positions[t[1]];
        const auto& p2 = s.positions[t[2]];
        const Vec3 e1{p1.x - p0.x, p1.y - p0.y, p1.z - p0.z}, e2{p2.x - p0.x, p2.y - p0.y, p2.z - p0.z};
        const Vec3 n{e1.y * e2.z - e1.z * e2.y, e1.z * e2.x - e1.x * e2.z, e1.x * e2.y - e1.y * e2.x};
        for (const auto v : t) s.normals[v] = {s.normals[v].x + n.x, s.normals[v].y + n.y, s.normals[v].z + n.z};
    }
    const auto& plane = planes[faces[info.mapFace].planenum];
    for (auto& n : s.normals) {
        const float length = std::sqrt(n.x * n.x + n.y * n.y + n.z * n.z);
        n = length > 0 ? Vec3{n.x / length, n.y / length, n.z / length} : plane.normal;
        if (n.x * plane.normal.x + n.y * plane.normal.y + n.z * plane.normal.z < 0) n = {-n.x, -n.y, -n.z};
    }
    return s;
}

std::vector<std::vector<unsigned>> Map::displacementLeafs() const {
    std::vector<std::vector<unsigned>> out(leafs.size());
    for (const auto& info : dispInfos) {
        if (info.mapFace >= faces.size()) continue;
        const auto corners = faceVertices(info.mapFace);
        if (corners.empty()) continue;
        // The base face's box: a displacement lives in the leafs around the face it replaces.
        Vec3 lo = corners[0], hi = lo;
        for (const auto& p : corners) {
            lo = {std::min(lo.x, p.x), std::min(lo.y, p.y), std::min(lo.z, p.z)};
            hi = {std::max(hi.x, p.x), std::max(hi.y, p.y), std::max(hi.z, p.z)};
        }
        for (const int leaf : leafsInBox(lo, hi)) out[std::size_t(leaf)].push_back(info.mapFace);
    }
    return out;
}

bool Map::boxOutside(const Vec3& mins, const Vec3& maxs) const {
    const auto touched = leafsInBox(mins, maxs);
    if (touched.empty()) return true;
    for (const int leaf : touched) {
        const auto& l = leafs[std::size_t(leaf)];
        if ((l.contents & 1) && l.cluster < 0) return true;
    }
    return false;
}

bool Map::worldFaceBounds(Vec3& mins, Vec3& maxs, bool skip, const Vec3& skipMins, const Vec3& skipMaxs) const {
    bool any = false;
    const auto& world = models[0];
    for (int f = world.firstface; f < world.firstface + world.numfaces; ++f) {
        const auto& face = faces[std::size_t(f)];
        const int flags = face.texinfo >= 0 && std::size_t(face.texinfo) < texinfo.size()
                              ? texinfo[std::size_t(face.texinfo)].flags
                              : 0;
        if (flags & 0x6) continue; // SKY2D, SKY
        const auto corners = faceVertices(std::size_t(f));
        if (corners.empty()) continue;
        if (skip) {
            bool inside = true;
            for (const auto& p : corners)
                inside = inside && p.x >= skipMins.x && p.y >= skipMins.y && p.z >= skipMins.z && p.x <= skipMaxs.x &&
                         p.y <= skipMaxs.y && p.z <= skipMaxs.z;
            if (inside) continue;
        }
        for (const auto& p : corners) {
            if (!any) {
                mins = maxs = p;
                any = true;
            }
            mins = {std::min(mins.x, p.x), std::min(mins.y, p.y), std::min(mins.z, p.z)};
            maxs = {std::max(maxs.x, p.x), std::max(maxs.y, p.y), std::max(maxs.z, p.z)};
        }
    }
    return any;
}

ModelBoxes modelBoxes(Bytes mdl) {
    need(mdl.size >= 152 && u32(mdl, 0) == 0x54534449, "not a compiled model (IDST)");
    return {vec(mdl, 104), vec(mdl, 116), vec(mdl, 128), vec(mdl, 140)};
}

} // namespace rtxmap
