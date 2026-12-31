// Offline regression of the NikNaks fallback's map reader (ADR 0388): a small map built in memory, read back
// through the reader, and every query checked; malformed input must throw rtxmap::Error, never crash. What a map's
// compiler leaves behind unused must not cost the map (ADR 0512).
#include "../source/map_reader.cpp"

#include <cstdio>
#include <cstdlib>
#include <map>

namespace {

int failures = 0;
#define CHECK(condition)                                                                       \
    do {                                                                                       \
        if (!(condition)) {                                                                    \
            std::printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #condition);                   \
            ++failures;                                                                        \
        }                                                                                      \
    } while (0)

struct Writer {
    std::vector<std::uint8_t> bytes;
    void u8(unsigned v) { bytes.push_back(static_cast<std::uint8_t>(v)); }
    void u16(unsigned v) {
        u8(v & 0xff);
        u8((v >> 8) & 0xff);
    }
    void u32(std::uint32_t v) {
        for (int i = 0; i < 4; ++i) u8((v >> (8 * i)) & 0xff);
    }
    void i32(std::int32_t v) {
        std::uint32_t bits;
        std::memcpy(&bits, &v, 4);
        u32(bits);
    }
    void f32(float v) {
        std::uint32_t bits;
        std::memcpy(&bits, &v, 4);
        u32(bits);
    }
    void vec(float x, float y, float z) {
        f32(x);
        f32(y);
        f32(z);
    }
    void text(const std::string& s, std::size_t pad = 0) {
        for (char c : s) u8(static_cast<unsigned char>(c));
        for (std::size_t i = s.size(); i < pad; ++i) u8(0);
    }
};

// A map: a world 256 units wide split at x = 0 by node 0. Leaf 0 is solid outside (cluster -1), leaf 1 empty
// (cluster 0) for x < 0, leaf 2 empty (cluster 1) for x >= 0 behind node 1 at z = 64. One floor face, a 5x5
// displacement on it, one brush, two lights, a static prop and the entities a sky box needs.
struct Lumps {
    std::map<unsigned, std::vector<std::uint8_t>> data;
    std::map<unsigned, unsigned> versions;
    int version = 20;
};

std::vector<std::uint8_t> assemble(const Lumps& lumps) {
    Writer w;
    w.u32(0x50534256);
    w.i32(lumps.version);
    std::vector<std::uint8_t> body;
    std::array<std::array<std::uint32_t, 4>, 64> dir{};
    for (const auto& [index, bytes] : lumps.data) {
        const auto at = rtxmap::kHeaderBytes + body.size();
        dir[index] = {static_cast<std::uint32_t>(at), static_cast<std::uint32_t>(bytes.size()),
                      lumps.versions.count(index) ? lumps.versions.at(index) : 0u, 0u};
        body.insert(body.end(), bytes.begin(), bytes.end());
        while (body.size() % 4) body.push_back(0);
    }
    for (const auto& e : dir)
        for (auto v : e) w.u32(v);
    w.i32(77); // map revision
    w.bytes.insert(w.bytes.end(), body.begin(), body.end());
    return w.bytes;
}

Lumps sampleLumps(int propVersion = 6, std::size_t propStride = 64, std::size_t lightStride = 88) {
    Lumps l;
    { // planes: 0: x = 0, 1: z = 64, 2-7: a brush box x -32..-16, y -8..8, z 0..16
        Writer w;
        auto plane = [&](float nx, float ny, float nz, float d) {
            w.vec(nx, ny, nz);
            w.f32(d);
            w.i32(0);
        };
        plane(1, 0, 0, 0);
        plane(0, 0, 1, 64);
        plane(1, 0, 0, -16);  // x <= -16
        plane(-1, 0, 0, 32);  // x >= -32
        plane(0, 1, 0, 8);    // y <= 8
        plane(0, -1, 0, 8);   // y >= -8
        plane(0, 0, 1, 16);   // z <= 16
        plane(0, 0, -1, 0);   // z >= 0
        l.data[1] = w.bytes;
    }
    { // vertexes: the floor quad at z = 0
        Writer w;
        w.vec(-128, -128, 0);
        w.vec(-128, 128, 0);
        w.vec(128, 128, 0);
        w.vec(128, -128, 0);
        l.data[3] = w.bytes;
    }
    { // edges and surfedges: 0-1, 1-2, 2-3, 3-0; the face walks edge 3 backwards to test the sign
        Writer e;
        e.u16(0); e.u16(1);
        e.u16(1); e.u16(2);
        e.u16(2); e.u16(3);
        e.u16(0); e.u16(3);
        l.data[12] = e.bytes;
        Writer s;
        s.i32(0); s.i32(1); s.i32(2); s.i32(-3);
        l.data[13] = s.bytes;
    }
    { // texture names, texdata, texinfo
        Writer strings;
        strings.text("DEV/DEV_MEASUREGENERIC01B");
        strings.u8(0);
        strings.text("TOOLS/TOOLSSKYBOX");
        strings.u8(0);
        l.data[43] = strings.bytes;
        Writer table;
        table.u32(0);
        table.u32(26);
        l.data[44] = table.bytes;
        Writer td;
        for (int n = 0; n < 2; ++n) {
            td.vec(0.5f, 0.5f, 0.5f);
            td.i32(n);
            td.i32(512); td.i32(512); td.i32(512); td.i32(512);
        }
        l.data[2] = td.bytes;
        Writer ti;
        for (int n = 0; n < 2; ++n) {
            for (int v = 0; v < 16; ++v) ti.f32(v == 0 || v == 5 ? 1.0f : 0.0f);
            ti.i32(n == 1 ? 0x4 : 0); // SURF_SKY on the second
            ti.i32(n);
        }
        l.data[6] = ti.bytes;
    }
    { // faces: one floor quad using displacement 0
        Writer w;
        w.u16(1); w.u8(0); w.u8(0);
        w.i32(0); w.u16(4); w.u16(0); w.u16(0); w.u16(0xffff);
        w.u8(0); w.u8(255); w.u8(255); w.u8(255);
        w.i32(-1); w.f32(65536);
        w.i32(0); w.i32(0); w.i32(16); w.i32(16);
        w.i32(-1); w.u16(0); w.u16(0); w.u32(0);
        l.data[7] = w.bytes;
        l.versions[7] = 1;
    }
    { // nodes: 0 splits x, front (x >= 0) -> node 1, back -> leaf 1; node 1 splits z = 64: front leaf 0, back leaf 2
        Writer w;
        auto node = [&](int plane, int front, int back) {
            w.i32(plane);
            w.i32(front);
            w.i32(back);
            for (int i = 0; i < 3; ++i) w.u16(static_cast<std::uint16_t>(-128));
            for (int i = 0; i < 3; ++i) w.u16(128);
            w.u16(0); w.u16(0); w.u16(0); w.u16(0);
        };
        node(0, 1, -2);
        node(1, -1, -3);
        l.data[5] = w.bytes;
    }
    { // leafs (version 1, 32 bytes): 0 solid outside, 1 empty x < 0 (area 1, holds the brush), 2 empty x >= 0
        Writer w;
        auto leaf = [&](int contents, int cluster, unsigned area, unsigned firstBrush, unsigned numBrushes) {
            w.i32(contents);
            w.u16(static_cast<std::uint16_t>(cluster));
            w.u16(area | (1u << 9));
            for (int i = 0; i < 3; ++i) w.u16(static_cast<std::uint16_t>(-128));
            for (int i = 0; i < 3; ++i) w.u16(128);
            w.u16(0); w.u16(cluster == 0 ? 1 : 0);
            w.u16(firstBrush); w.u16(numBrushes);
            w.u16(0xffff); w.u16(0);
        };
        leaf(1, -1, 0, 0, 0);
        leaf(0, 0, 1, 0, 1);
        leaf(0, 1, 2, 0, 0);
        l.data[10] = w.bytes;
        l.versions[10] = 1;
        Writer lf;
        lf.u16(0);
        l.data[16] = lf.bytes;
        Writer lb;
        lb.u16(0);
        l.data[17] = lb.bytes;
    }
    { // models: the world
        Writer w;
        w.vec(-128, -128, -16);
        w.vec(128, 128, 128);
        w.vec(0, 0, 0);
        w.i32(0); w.i32(0); w.i32(1);
        l.data[14] = w.bytes;
    }
    { // brushes and sides: one water box (contents 0x20)
        Writer b;
        b.i32(0); b.i32(6); b.i32(0x20);
        l.data[18] = b.bytes;
        Writer s;
        for (unsigned p = 2; p < 8; ++p) {
            s.u16(p); s.u16(0); s.u16(0); s.u16(0);
        }
        l.data[19] = s.bytes;
    }
    { // displacement 0: power 2 on face 0, started at corner (-128, 128, 0); its vertices rise by row
        Writer w;
        w.vec(-128, 128, 0);
        w.i32(0); w.i32(0); w.i32(2); w.i32(0);
        w.f32(0); w.i32(1); w.u16(0); w.u16(0);
        w.i32(0); w.i32(0);
        for (int i = 0; i < 136 - 48; ++i) w.u8(0); // edge and corner neighbours
        for (int i = 0; i < 10; ++i) w.u32(0xffffffffu);
        l.data[26] = w.bytes;
        Writer v;
        for (int y = 0; y < 5; ++y)
            for (int x = 0; x < 5; ++x) {
                v.vec(0, 0, 1);
                v.f32(float(y * 10));
                v.f32(float(x));
            }
        l.data[33] = v.bytes;
        Writer t;
        for (int i = 0; i < 32; ++i) t.u16(0);
        l.data[48] = t.bytes;
    }
    { // world lights: a point light and a spot light
        Writer w;
        auto light = [&](float x, int type, int flags) {
            w.vec(x, 0, 32);
            w.vec(10, 20, 30);
            w.vec(0, 0, -1);
            w.i32(0); w.i32(type); w.i32(0);
            w.f32(0.9f); w.f32(0.8f); w.f32(1); w.f32(0);
            w.f32(0); w.f32(0); w.f32(1);
            if (lightStride == 88) w.i32(flags);
            w.i32(-1); w.i32(0);
        };
        light(-64, 1, 0);
        light(64, 2, 2);
        l.data[15] = w.bytes;
        l.data[54] = w.bytes;
    }
    { // visibility: 2 clusters; cluster 0 sees 0 and 1, cluster 1 sees itself; the PAS of 0 is RLE (0 then 1)
        Writer w;
        w.i32(2);
        w.u32(20); w.u32(21);
        w.u32(23); w.u32(23);
        w.u8(0x03);           // row 0 PVS
        w.u8(0x00); w.u8(1);  // row 0 PAS: one zero byte
        w.u8(0x02);           // row 1
        l.data[4] = w.bytes;
    }
    { // entities
        const std::string text =
            "{\n\"classname\" \"worldspawn\"\n\"skyname\" \"sky_day01_01\"\n}\n"
            "{\n\"classname\" \"sky_camera\"\n\"origin\" \"-64 0 32\"\n\"scale\" \"16\"\n}\n"
            "{\n\"classname\" \"light\"\n\"origin\" \"-64 0 32\"\n\"_light\" \"255 255 255 200\"\n"
            "\"OnTrigger\" \"a\"\n\"OnTrigger\" \"b\"\n}\n";
        Writer w;
        w.text(text);
        w.u8(0);
        l.data[0] = w.bytes;
    }
    { // game lump: one sprp entry
        Writer prop;
        prop.u32(2);
        prop.text("models/props_c17/oildrum001.mdl", 128);
        prop.text("models/props_junk/wood_crate001a.mdl", 128);
        prop.u32(2);
        prop.u16(2); prop.u16(1);
        prop.u32(1);
        const std::size_t start = prop.bytes.size();
        prop.vec(64, 16, 0);
        prop.vec(0, 90, 0);
        prop.u16(1); prop.u16(0); prop.u16(2);
        prop.u8(6); prop.u8(1);
        prop.i32(2);
        prop.f32(100); prop.f32(200);
        prop.vec(64, 16, 8);
        if (propStride >= 60) prop.f32(1);
        if (propVersion == 10 && propStride == 72) {
            prop.u16(80); prop.u16(95);
            prop.u32(0x103);
            prop.u16(32); prop.u16(32);
        } else {
            if (propStride >= 64) { prop.u16(80); prop.u16(95); }
            while (prop.bytes.size() - start < propStride - (propStride == 80 ? 4 : 0)) prop.u8(0);
            if (propStride == 80) prop.f32(2.5f);
        }
        Writer game;
        game.u32(1);
        game.u32(0x73707270);
        game.u16(0);
        game.u16(static_cast<unsigned>(propVersion));
        game.u32(0); // offset patched below
        game.u32(static_cast<std::uint32_t>(prop.bytes.size()));
        game.bytes.insert(game.bytes.end(), prop.bytes.begin(), prop.bytes.end());
        l.data[35] = game.bytes;
    }
    return l;
}

// The game lump's sprp offset is absolute: assemble, then patch it to where the payload landed.
std::vector<std::uint8_t> finished(const Lumps& lumps) {
    auto bytes = assemble(lumps);
    const auto at = 8 + 35 * 16;
    const std::uint32_t gameOffset = std::uint32_t(bytes[at]) | (std::uint32_t(bytes[at + 1]) << 8) |
                                     (std::uint32_t(bytes[at + 2]) << 16) | (std::uint32_t(bytes[at + 3]) << 24);
    const std::uint32_t payload = gameOffset + 4 + 16;
    for (int i = 0; i < 4; ++i) bytes[gameOffset + 4 + 8 + i] = static_cast<std::uint8_t>(payload >> (8 * i));
    return bytes;
}

std::vector<std::uint8_t> sampleMap(int propVersion = 6, std::size_t propStride = 64, std::size_t lightStride = 88,
                                    int bspVersion = 20) {
    auto lumps = sampleLumps(propVersion, propStride, lightStride);
    lumps.version = bspVersion;
    return finished(lumps);
}

rtxmap::Map readBytes(const std::vector<std::uint8_t>& bytes) {
    const rtxmap::ReadAt readAt = [&](std::uint64_t offset, std::uint8_t* out, std::size_t length) {
        if (offset > bytes.size() || length > bytes.size() - offset) throw rtxmap::Error("short read");
        std::memcpy(out, bytes.data() + offset, length);
    };
    return rtxmap::Map::read(bytes.size(), readAt, {});
}

bool near(float a, float b) { return std::fabs(a - b) < 1e-3f; }

void testStructure() {
    const auto map = readBytes(sampleMap());
    CHECK(map.version == 20 && map.revision == 77);
    CHECK(map.planes.size() == 8 && map.vertexes.size() == 4 && map.faces.size() == 1 && map.leafs.size() == 3);
    CHECK(map.nodes.size() == 2 && map.models.size() == 1 && map.brushes.size() == 1 && map.brushSides.size() == 6);
    CHECK(map.textureNames.size() == 2 && map.textureNames[1] == "TOOLS/TOOLSSKYBOX");
    CHECK(map.texinfoTexture(0) == "DEV/DEV_MEASUREGENERIC01B" && map.texinfoTexture(1) == "TOOLS/TOOLSSKYBOX");
    CHECK(map.texinfoTexture(7).empty() && map.texinfoTexture(-1).empty());
    CHECK(map.texinfo[1].flags == 4);
    CHECK(map.leafs[1].area == 1 && map.leafs[1].flags == 1 && map.leafs[0].cluster == -1);
    const auto corners = map.faceVertices(0);
    CHECK(corners.size() == 4);
    CHECK(near(corners[3].x, 128) && near(corners[3].y, -128)); // edge 3 walked backwards starts at vertex 3
    CHECK(map.faces[0].dispinfo == 0 && map.faces[0].surfaceFogVolumeID == -1 && map.faces[0].styles[1] == 255);
}

void testQueries() {
    const auto map = readBytes(sampleMap());
    CHECK(map.leafAt({-10, 0, 0}) == 1);
    CHECK(map.leafAt({10, 0, 0}) == 2);
    CHECK(map.leafAt({10, 0, 100}) == 0);
    CHECK(map.leafAt({0, 0, 0}) == 2); // on the plane: front
    CHECK(map.contentsAt({10, 0, 100}) == 1);
    CHECK(map.contentsAt({-20, 0, 8}) == 0x20); // inside the water brush of leaf 1
    CHECK(map.contentsAt({-40, 0, 8}) == 0);
    auto leafs = map.leafsInBox({-10, -10, -10}, {10, 10, 10});
    std::sort(leafs.begin(), leafs.end());
    CHECK((leafs == std::vector<int>{1, 2}));
    leafs = map.leafsInBox({10, -10, 50}, {20, 10, 70});
    std::sort(leafs.begin(), leafs.end());
    CHECK((leafs == std::vector<int>{0, 2}));
    CHECK((map.leafsInBox({-20, -1, -1}, {-10, 1, 1}) == std::vector<int>{1}));
    CHECK((map.visibleClusters(0) == std::vector<std::uint8_t>{3}));
    CHECK((map.visibleClusters(1) == std::vector<std::uint8_t>{2}));
    CHECK((map.visibleClusters(0, true) == std::vector<std::uint8_t>{0}));
    CHECK(map.visibleClusters(-1).empty() && map.visibleClusters(2).empty());
    // A box is outside when any leaf it touches is solid in no cluster.
    CHECK(map.boxOutside({10, -1, 99}, {12, 1, 101}));
    CHECK(!map.boxOutside({8, -1, -1}, {12, 1, 1}));
    CHECK(map.boxOutside({10, -1, 50}, {12, 1, 70}));
    // A box that touches a node's plane counts on both sides.
    auto touching = map.leafsInBox({10, -1, 60}, {12, 1, 64});
    std::sort(touching.begin(), touching.end());
    CHECK((touching == std::vector<int>{0, 2}));
}

void testDisplacement() {
    const auto map = readBytes(sampleMap());
    const auto s = map.displacement(0);
    CHECK(s.side == 5 && s.positions.size() == 25 && s.triangles.size() == 32);
    // Start corner (-128, 128); rows walk towards the next corner of the winding (128, 128), columns towards the
    // previous one (-128, -128); each row rises 10 units.
    CHECK(near(s.positions[0].x, -128) && near(s.positions[0].y, 128) && near(s.positions[0].z, 0));
    CHECK(near(s.positions[4].x, -128) && near(s.positions[4].y, -128));
    CHECK(near(s.positions[20].x, 128) && near(s.positions[20].y, 128) && near(s.positions[20].z, 40));
    CHECK(near(s.alphas[3], 3));
    CHECK(s.normals.size() == 25);
    for (const auto& n : s.normals) CHECK(near(n.x * n.x + n.y * n.y + n.z * n.z, 1) && n.z > 0);
    // Rows run along +x and each rises 10 units over 64: the surface faces back towards -x.
    CHECK(s.normals[12].x < -0.1f && near(s.normals[12].y, 0));
    bool threw = false;
    try {
        (void)map.displacement(0);
        auto broken = map;
        broken.dispInfos[0].dispVertStart = 10;
        (void)broken.displacement(0);
    } catch (const rtxmap::Error&) {
        threw = true;
    }
    CHECK(threw);
}

void testLightsAndEntities() {
    for (const std::size_t stride : {std::size_t(88), std::size_t(84)}) {
        const auto map = readBytes(sampleMap(6, 64, stride, stride == 84 ? 19 : 20));
        CHECK(map.worldLights.size() == 2 && map.worldLightsHDR.size() == 2);
        CHECK(map.worldLights[1].type == 2 && near(map.worldLights[1].origin.x, 64));
        CHECK(map.worldLights[1].flags == (stride == 88 ? 2 : 0));
        CHECK(map.worldLights[0].texinfo == -1 && near(map.worldLights[0].quadraticAttn, 1));
    }
    const auto map = readBytes(sampleMap());
    CHECK(map.entities.size() == 3);
    CHECK(*map.entities[1].find("CLASSNAME") == "sky_camera" && *map.entities[1].find("scale") == "16");
    CHECK(map.entities[2].keys.size() == 5 && map.entities[2].keys[4].second == "b");
    CHECK(map.entities[0].find("missing") == nullptr);
    const auto loose = rtxmap::parseEntities("{ classname info_target \"origin\" \"1 2 3\" }");
    CHECK(loose.size() == 1 && *loose[0].find("classname") == "info_target");
    bool threw = false;
    try {
        (void)rtxmap::parseEntities("{ \"classname\" \"x\"");
    } catch (const rtxmap::Error&) {
        threw = true;
    }
    CHECK(threw);
}

void testStaticProps() {
    struct Case { int version; std::size_t stride; };
    for (const auto& c : {Case{4, 56}, Case{5, 60}, Case{6, 64}, Case{10, 72}, Case{11, 80}}) {
        const auto map = readBytes(sampleMap(c.version, c.stride));
        CHECK(map.staticPropVersion == c.version);
        CHECK(map.staticPropModels.size() == 2 && map.staticPropModels[1] == "models/props_junk/wood_crate001a.mdl");
        CHECK(map.staticPropLeafs.size() == 2 && map.staticPropLeafs[0] == 2);
        CHECK(map.staticProps.size() == 1);
        const auto& p = map.staticProps[0];
        CHECK(near(p.origin.x, 64) && near(p.angles.y, 90) && p.propType == 1 && p.leafCount == 2 && p.solid == 6);
        CHECK(p.skin == 2 && near(p.fadeMinDist, 100) && near(p.fadeMaxDist, 200) && near(p.lightingOrigin.z, 8));
        if (c.version == 10) CHECK(p.flags == 0x103 && p.lightmapResX == 32 && p.minDXLevel == 80);
        else CHECK(p.flags == 1);
        if (c.version == 6) CHECK(p.minDXLevel == 80 && p.maxDXLevel == 95);
        CHECK(near(p.uniformScale, c.version == 11 ? 2.5f : 1.0f));
    }
}

void testDerived() {
    const auto map = readBytes(sampleMap());
    // The displacement on the floor face: in the leafs its base face's box touches.
    const auto byLeaf = map.displacementLeafs();
    CHECK(byLeaf.size() == 3 && byLeaf[0].empty());
    CHECK((byLeaf[1] == std::vector<unsigned>{0}) && (byLeaf[2] == std::vector<unsigned>{0}));
    // The world's faces without the sky flag: the floor.
    rtxmap::Vec3 mins, maxs;
    CHECK(map.worldFaceBounds(mins, maxs, false, {}, {}));
    CHECK(near(mins.x, -128) && near(mins.y, -128) && near(mins.z, 0) && near(maxs.x, 128) && near(maxs.z, 0));
    CHECK(!map.worldFaceBounds(mins, maxs, true, {-200, -200, -10}, {200, 200, 10}));
}

void setU16(std::vector<std::uint8_t>& bytes, std::size_t at, unsigned value) {
    bytes[at] = static_cast<std::uint8_t>(value);
    bytes[at + 1] = static_cast<std::uint8_t>(value >> 8);
}
void setI32(std::vector<std::uint8_t>& bytes, std::size_t at, int value) {
    setU16(bytes, at, static_cast<std::uint32_t>(value) & 0xffff);
    setU16(bytes, at + 2, static_cast<std::uint32_t>(value) >> 16);
}

// The sample map with one more edge (number 4), which names the vertexes `a` and `b`, and one more surfedge that names
// that edge; no face uses either.
Lumps withLeftovers(unsigned a, unsigned b) {
    auto lumps = sampleLumps();
    lumps.data[12].resize(5 * 4);
    setU16(lumps.data[12], 16, a);
    setU16(lumps.data[12], 18, b);
    lumps.data[13].resize(5 * 4);
    setU16(lumps.data[13], 16, 4);
    return lumps;
}

// ADR 0512: compilers leave edges that name no vertex (65535) and surfedges of such edges. No face uses them.
void testLeftoverEdges() {
    const auto expected = readBytes(finished(sampleLumps()));
    const std::pair<unsigned, unsigned> leftovers[] = {{65535, 65535}, {65535, 2}, {2, 65535}, {4, 4}};
    for (const auto& [a, b] : leftovers) {
        const auto map = readBytes(finished(withLeftovers(a, b)));
        CHECK(map.edges.size() == 5 && map.surfedges.size() == 5);
        const auto corners = map.faceVertices(0), before = expected.faceVertices(0);
        CHECK(corners.size() == 4);
        for (std::size_t c = 0; c < corners.size() && c < before.size(); ++c)
            CHECK(near(corners[c].x, before[c].x) && near(corners[c].y, before[c].y) && near(corners[c].z, before[c].z));
        CHECK(map.displacement(0).positions.size() == 25);
        CHECK(map.displacementLeafs()[1].size() == 1 && map.leafAt({-10, 0, 0}) == 1);
    }
    // Edge 0 names no vertex in any of the maps this was found in. A surfedge cannot walk it backwards (there is no -0),
    // so compilers give it to no face.
    auto lumps = withLeftovers(0, 1);
    setU16(lumps.data[12], 0, 65535);
    setU16(lumps.data[12], 2, 65535);
    lumps.data[13][0] = 4;  // the face takes its first side from the new edge
    CHECK(readBytes(finished(lumps)).faceVertices(0).size() == 4);
    // A surfedge no face uses may name an edge the map does not have.
    for (const int edge : {5, 1 << 30, -5, std::numeric_limits<int>::min()}) {
        lumps = withLeftovers(0, 1);
        setI32(lumps.data[13], 16, edge);
        CHECK(readBytes(finished(lumps)).faceVertices(0).size() == 4);
    }
}

// The same edges under a face, as only a crafted map has them: that face has no corners, nothing is read past the
// vertexes, and the rest of the map answers as before.
void testBadEdgeOfAFace() {
    const auto expectNoCorners = [](const Lumps& lumps, int line) {
        const auto map = readBytes(finished(lumps));
        bool threw = false;
        try {
            (void)map.displacement(0);
        } catch (const rtxmap::Error&) {
            threw = true;
        }
        rtxmap::Vec3 mins, maxs;
        const bool good = map.faces.size() == 2 && map.faceVertices(0).empty() && map.faceVertices(1).size() == 4 && threw &&
                          map.displacementLeafs()[1].empty() && map.worldFaceBounds(mins, maxs, false, {}, {}) &&
                          near(maxs.x, 64) && map.leafAt({-10, 0, 0}) == 1;
        if (!good) {
            std::printf("FAIL line %d: a face of a bad edge\n", line);
            ++failures;
        }
    };
    // A second face of the world, half as large, on edges of its own.
    auto two = sampleLumps();
    for (const float x : {-64.0f, 64.0f})
        for (const float y : {-64.0f, 64.0f}) {
            Writer w;
            w.vec(x, x < 0 ? y : -y, 0);
            two.data[3].insert(two.data[3].end(), w.bytes.begin(), w.bytes.end());
        }
    for (unsigned side = 0; side < 4; ++side) {
        Writer edge, surfedge;
        edge.u16(4 + side);
        edge.u16(4 + (side + 1) % 4);
        surfedge.i32(static_cast<int>(4 + side));
        two.data[12].insert(two.data[12].end(), edge.bytes.begin(), edge.bytes.end());
        two.data[13].insert(two.data[13].end(), surfedge.bytes.begin(), surfedge.bytes.end());
    }
    auto second = two.data[7];
    second[4] = 4;              // its first surfedge
    setU16(second, 12, 65535);  // and no displacement
    two.data[7].insert(two.data[7].end(), second.begin(), second.end());
    two.data[14][44] = 2;  // the world's faces
    const auto whole = readBytes(finished(two));
    CHECK(whole.faceVertices(0).size() == 4 && whole.faceVertices(1).size() == 4 && whole.displacement(0).side == 5);

    // Each edge of the first face, either end or both, just past the last vertex and as far as an edge can say.
    for (std::size_t edge = 0; edge < 4; ++edge)
        for (const unsigned vertex : {8u, 65535u})
            for (int ends = 1; ends < 4; ++ends) {
                auto lumps = two;
                if (ends & 1) setU16(lumps.data[12], edge * 4, vertex);
                if (ends & 2) setU16(lumps.data[12], edge * 4 + 2, vertex);
                expectNoCorners(lumps, __LINE__);
            }
    // And a side that is no edge of the map, walked forwards and backwards.
    for (const int edge : {8, 1 << 30, -8, std::numeric_limits<int>::max(), std::numeric_limits<int>::min()}) {
        auto lumps = two;
        setI32(lumps.data[13], 4, edge);
        expectNoCorners(lumps, __LINE__);
    }
    // Without vertexes no face has corners.
    auto none = sampleLumps();
    none.data.erase(3);
    CHECK(readBytes(finished(none)).faceVertices(0).empty());
}

void testMalformed() {
    auto expectThrow = [&](std::vector<std::uint8_t> bytes, const char* what, const std::string& reason) {
        std::string got = "no error";
        try {
            (void)readBytes(bytes);
        } catch (const rtxmap::Error& e) {
            got = e.what();
        }
        if (got != reason) std::printf("%s: %s\n", what, got.c_str());
        CHECK(got == reason);
    };
    const auto good = sampleMap();
    auto bad = good;
    bad[0] = 'X';
    expectThrow(bad, "a bad ident", "not a VBSP map");
    bad = good;
    bad[4] = 30;
    expectThrow(bad, "an unknown version", "unsupported map version (expected 19 to 21)");
    expectThrow(std::vector<std::uint8_t>(good.begin(), good.begin() + 500), "a short header", "map range outside the file");
    bad = good;
    bad[8 + 7 * 16 + 4] = 0xff; // the face lump's length beyond the file
    bad[8 + 7 * 16 + 5] = 0xff;
    bad[8 + 7 * 16 + 6] = 0xff;
    expectThrow(bad, "a lump past the end of the file", "a lump lies outside the map file");
    { // a node child pointing at a missing leaf
        auto lumps = sampleLumps();
        auto& nodes = lumps.data[5];
        nodes[8] = 0xf0; // node 0's back child: leaf 15
        expectThrow(finished(lumps), "a bad node child", "node leaf index");
    }
    { // a face whose edges run past the surfedges
        auto lumps = sampleLumps();
        lumps.data[7][8] = 40;
        expectThrow(finished(lumps), "a bad face edge range", "face edge range");
    }
    { // a static prop lump whose records do not fill it
        auto lumps = sampleLumps();
        lumps.data[35].push_back(0);
        lumps.data[35].push_back(0);
        bool threw = false;
        try {
            auto bytes = assemble(lumps);
            const auto at = 8 + 35 * 16;
            std::uint32_t gameOffset = 0;
            for (int i = 0; i < 4; ++i) gameOffset |= std::uint32_t(bytes[at + i]) << (8 * i);
            const std::uint32_t payload = gameOffset + 20, length = std::uint32_t(lumps.data[35].size() - 20);
            for (int i = 0; i < 4; ++i) {
                bytes[gameOffset + 12 + i] = static_cast<std::uint8_t>(payload >> (8 * i));
                bytes[gameOffset + 16 + i] = static_cast<std::uint8_t>(length >> (8 * i));
            }
            (void)readBytes(bytes);
        } catch (const rtxmap::Error&) {
            threw = true;
        }
        CHECK(threw);
    }
    { // an LZMA lump without a decoder is refused, not misread
        auto lumps = sampleLumps();
        Writer z;
        z.u32(0x414d5a4c);
        z.u32(4);
        z.u32(1);
        for (int i = 0; i < 5; ++i) z.u8(0);
        z.u8(0);
        lumps.data[44] = z.bytes;
        expectThrow(finished(lumps), "a compressed lump without a decoder",
                    "the map stores a lump compressed and no decoder is available");
    }
}

} // namespace

int main() {
    for (auto* test : {testStructure, testQueries, testDisplacement, testLightsAndEntities, testStaticProps,
                       testDerived, testLeftoverEdges, testBadEdgeOfAFace, testMalformed}) {
        try {
            test();
        } catch (const std::exception& e) {
            std::printf("FAIL: an unexpected error: %s\n", e.what());
            ++failures;
        }
    }
    if (failures) {
        std::printf("%d failure(s)\n", failures);
        return 1;
    }
    std::printf("PASS map reader\n");
    return 0;
}
