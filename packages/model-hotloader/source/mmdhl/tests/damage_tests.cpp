// Bullet damage on imported characters (native/damage.cpp, GitHub issue 41 of the RTX package): the hit search on the
// chunk index, the per-texel brush, the gutters beside UV islands, the masks' uploads and the damaged-triangle sets, on
// made-up meshes only (a plane, a two-layer sleeve, mirrored UVs, a buckle that fills its texture, cloth that repeats it, a
// moving bone, a UV seam, a skinned body shot standing and painted lying down), with a stand-in for RTX Remix's mask exports. A plain main(): every failed check is printed, and the exit code is 0 only when all pass.
#include "damage.hpp"
#include "rig.hpp"
#include "secondary.hpp"
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <thread>
#include <utility>
#include <vector>

using namespace mmd;
using namespace mmd::damage;

namespace {
int failures = 0;
long long checks = 0;
void report(bool ok, const char* what, const char* file, int line) {
    ++checks;
    if (ok) return;
    ++failures;
    std::printf("FAIL %s:%d: %s\n", file, line, what);
    std::fflush(stdout);
}
#define CHECK(...) report(static_cast<bool>(__VA_ARGS__), #__VA_ARGS__, __FILE__, __LINE__)

constexpr float Pi = 3.14159265f;
using UV = std::pair<float, float>;

// A made-up character: drawn vertices (Source units, current UVs), their rest positions and bones, parts as index ranges.
struct Mesh {
    std::vector<DrawVertex> vertices;
    std::vector<btVector3> rest;
    std::vector<int> bone;
    std::vector<unsigned> indices;
    std::vector<std::pair<unsigned, unsigned>> parts;
    std::vector<std::string> names;
    // A grid of nx by ny quads over pos(s, t) with uv(s, t), s and t in [0, 1]: a new part, or more of the last one.
    // posed maps a rest position to where it is drawn.
    template <typename P, typename U, typename Q>
    void posedGrid(const std::string& name, int nx, int ny, P pos, U uv, Q posed, int boneIndex = 0, bool samePart = false) {
        const unsigned base = unsigned(vertices.size()), first = unsigned(indices.size());
        for (int j = 0; j <= ny; ++j)
            for (int i = 0; i <= nx; ++i) {
                const float s = float(i) / float(nx), t = float(j) / float(ny);
                const btVector3 r = pos(s, t), p = posed(r);
                const UV w = uv(s, t);
                DrawVertex d;
                d.x = p.x(); d.y = p.y(); d.z = p.z(); d.u = w.first; d.v = w.second;
                vertices.push_back(d);
                rest.push_back(r);
                bone.push_back(boneIndex);
            }
        for (int j = 0; j < ny; ++j)
            for (int i = 0; i < nx; ++i) {
                const unsigned a = base + unsigned(j * (nx + 1) + i), b = a + 1, c = a + unsigned(nx + 1), d = c + 1;
                indices.insert(indices.end(), {a, b, d, a, d, c});
            }
        if (samePart && !parts.empty()) parts.back().second += unsigned(indices.size()) - first;
        else { parts.push_back({first, unsigned(indices.size()) - first}); names.push_back(name); }
    }
    template <typename P, typename U>
    void grid(const std::string& name, int nx, int ny, P pos, U uv, int boneIndex = 0, bool samePart = false) {
        posedGrid(name, nx, ny, pos, uv, [](const btVector3& r) { return r; }, boneIndex, samePart);
    }
    Surface surface() const {
        Surface s;
        s.vertices = vertices;
        s.indices = indices;
        s.parts = parts;
        return s;
    }
    ChunkIndex index() const { return ChunkIndex::build(rest, indices, bone); }
    unsigned triangles() const { return unsigned(indices.size() / 3); }
};

BoneMap identity() {
    return [](int, float m[12]) {
        const float id[12] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0};
        std::memcpy(m, id, sizeof id);
        return true;
    };
}

Ray ray(btVector3 origin, btVector3 direction, float length = 4096.f) {
    return Ray{origin, direction / direction.length(), length};
}

const uint8_t* texelAt(const MaskImage& image, float u, float v) {
    const long long size = image.size;
    long long x = (long long)std::floor(u * float(size)), y = (long long)std::floor(v * float(size));
    x = ((x % size) + size) % size;
    y = ((y % size) + size) % size;
    return &image.pixels[(size_t(y) * size_t(size) + size_t(x)) * 4];
}
uint8_t alphaAt(const MaskImage& image, float u, float v) { return texelAt(image, u, v)[3]; }
uint8_t shadeAt(const MaskImage& image, float u, float v) { return texelAt(image, u, v)[0]; }

// Masks made on request, each with its coverage, as InstanceDamage makes them.
struct Masks {
    const Surface& surface;
    unsigned size = 512;
    std::map<unsigned, MaskImage> images;
    std::set<unsigned> asked;
    MaskImage& operator()(unsigned part) {
        asked.insert(part);
        auto [it, fresh] = images.try_emplace(part);
        if (fresh) { it->second.reset(size); cover(it->second, surface, part); }
        return it->second;
    }
    std::function<MaskImage&(unsigned)> fn() { return [this](unsigned part) -> MaskImage& { return (*this)(part); }; }
};

Options roundHole(float radius = 1.f) {
    Options o;
    o.radius = radius;
    o.fray = 0;
    o.fringe = .5f;
    o.darkness = .4f;
    o.depth = 2;
    o.seed = 7;
    return o;
}

// The plane x = 10, y and z from -10 to 10, facing the origin. Its UVs are stretched: u spans its 20 units along y, v
// only half the texture along z, so a texel is twice as tall on the cloth as it is wide.
void plane(Mesh& m, int n = 20, const std::string& name = "shirt") {
    m.grid(name, n, n, [](float s, float t) { return btVector3(10, -10 + 20 * s, -10 + 20 * t); },
           [](float s, float t) { return UV{s, .5f * t}; });
}
UV planeUV(float y, float z) { return {(y + 10) / 20, .5f * (z + 10) / 20}; }

void testPlane() {
    Mesh m;
    plane(m);
    Surface s = m.surface();
    ChunkIndex index = m.index();
    CHECK(!index.chunks.empty());
    size_t listed = 0;
    for (auto& c : index.chunks) listed += c.count;
    CHECK(listed == m.triangles());

    // A shot from the origin side meets the plane at x = 10.
    HitResult h = firstHit(s, index, identity(), ray({0, 1.3f, 2.7f}, {1, 0, 0}));
    CHECK(h.hit);
    CHECK(std::abs(h.t - 10) < 1e-3f);
    CHECK(h.part == 0);
    CHECK(h.tear && h.tearPart == 0 && std::abs(h.tearT - 10) < 1e-3f);
    CHECK((h.point - btVector3(10, 1.3f, 2.7f)).length() < 1e-3f);
    // From behind (both windings), beside it, and too short.
    CHECK(firstHit(s, index, identity(), ray({20, 0, 0}, {-1, 0, 0})).hit);
    CHECK(!firstHit(s, index, identity(), ray({0, 50, 0}, {1, 0, 0})).hit);
    CHECK(!firstHit(s, index, identity(), ray({0, 0, 0}, {1, 0, 0}, 5)).hit);

    Masks masks{s};
    paint(s, index, identity(), ray({0, 1.3f, 2.7f}, {1, 0, 0}), roundHole(), h, masks.fn());
    CHECK(h.painted.size() == 1);
    if (h.painted.size() != 1) return;
    const MaskImage& image = masks.images.at(0);
    auto [hu, hv] = planeUV(1.3f, 2.7f);
    CHECK(alphaAt(image, hu, hv) == 0);
    // Round on the cloth although its texels are not square: cut at 0.7 units along y and along z, whole at 1.4.
    const std::pair<float, float> cut[] = {{.7f, 0.f}, {-.7f, 0.f}, {0.f, .7f}, {0.f, -.7f}};
    const std::pair<float, float> whole[] = {{1.4f, 0.f}, {-1.4f, 0.f}, {0.f, 1.4f}, {0.f, -1.4f}};
    for (auto [dy, dz] : cut) {
        auto [u, v] = planeUV(1.3f + dy, 2.7f + dz);
        CHECK(alphaAt(image, u, v) < 128);
    }
    for (auto [dy, dz] : whole) {
        auto [u, v] = planeUV(1.3f + dy, 2.7f + dz);
        CHECK(alphaAt(image, u, v) == 255);
    }
    // The fringe darkens the cloth beside the hole, less with distance, and not beyond it.
    {
        auto [u1, v1] = planeUV(1.3f + 1.15f, 2.7f);
        auto [u2, v2] = planeUV(1.3f + 1.35f, 2.7f);
        auto [u3, v3] = planeUV(1.3f + 1.7f, 2.7f);
        CHECK(shadeAt(image, u1, v1) < shadeAt(image, u2, v2));
        CHECK(shadeAt(image, u2, v2) < 255);
        CHECK(shadeAt(image, u1, v1) >= uint8_t(.4f * 255) - 1);
        CHECK(shadeAt(image, u3, v3) == 255);
    }
    // The rectangle holds every changed texel and is tight.
    const Rect r = h.painted[0].rect;
    CHECK(!r.empty());
    bool outside = false, top = false, bottom = false, left = false, right = false;
    unsigned changed = 0;
    for (unsigned y = 0; y < image.size; ++y)
        for (unsigned x = 0; x < image.size; ++x) {
            const uint8_t* t = &image.pixels[(size_t(y) * image.size + x) * 4];
            if (t[0] == 255 && t[1] == 255 && t[2] == 255 && t[3] == 255) continue;
            changed++;
            if (x < r.x0 || x >= r.x1 || y < r.y0 || y >= r.y1) outside = true;
            top |= y == r.y0; bottom |= y + 1 == r.y1; left |= x == r.x0; right |= x + 1 == r.x1;
        }
    CHECK(!outside);
    CHECK(top && bottom && left && right);
    // Each texel counts, and is kept, once, though two triangles share the one on their edge.
    CHECK(h.painted[0].texels == changed && h.painted[0].stamp.size() == changed);
    CHECK(r.x1 - r.x0 < 128 && r.y1 - r.y0 < 128);
    // The triangles the shot touched are damaged, a far corner's are not.
    const auto& touched = h.painted[0].triangles;
    CHECK(!touched.empty());
    CHECK(std::find(touched.begin(), touched.end(), uint32_t(h.triangle)) != touched.end());
    CHECK(std::find(touched.begin(), touched.end(), 0u) == touched.end());
    CHECK(touched.size() < m.triangles() / 8);
    // A second shot on the same spot changes nothing more.
    HitResult again = firstHit(s, index, identity(), ray({0, 1.3f, 2.7f}, {1, 0, 0}));
    paint(s, index, identity(), ray({0, 1.3f, 2.7f}, {1, 0, 0}), roundHole(), again, masks.fn());
    CHECK(again.painted.size() == 1 && again.painted[0].texels == 0 && again.painted[0].rect.empty());
    CHECK(again.painted.size() == 1 && !again.painted[0].triangles.empty());
}

// A sleeve (r = 3, cloth) over an arm (r = 2.6, skin) along z, 12 units long; u goes round, v along.
void sleeve(Mesh& m) {
    auto cylinder = [](float r) { return [r](float s, float t) { const float a = 2 * Pi * s; return btVector3(r * std::cos(a), r * std::sin(a), -6 + 12 * t); }; };
    auto uv = [](float s, float t) { return UV{s, t}; };
    m.grid("Sleeve", 48, 12, cylinder(3), uv);
    m.grid("arm skin", 48, 12, cylinder(2.6f), uv);
}
UV cylinderUV(float angle, float z) {
    float s = angle / (2 * Pi);
    s -= std::floor(s);
    return {s, (z + 6) / 12};
}

void testSleeve() {
    Mesh m;
    sleeve(m);
    Surface s = m.surface();
    ChunkIndex index = m.index();
    // The default rule: the sleeve tears, the arm is skin.
    s.tearableParts = {uint8_t(tearableByDefault(m.names[0], false)), uint8_t(tearableByDefault(m.names[1], false))};
    CHECK(s.tearableParts[0] == 1 && s.tearableParts[1] == 0);
    const Ray shot = ray({-20, .4f, .3f}, {1, 0, 0});
    HitResult h = firstHit(s, index, identity(), shot);
    CHECK(h.hit && h.part == 0 && h.tear && h.tearPart == 0);
    CHECK(std::abs(h.t - 17.03f) < .05f);
    Masks masks{s};
    paint(s, index, identity(), shot, roundHole(), h, masks.fn());
    CHECK(masks.asked.count(1) == 0);  // the arm is never painted
    CHECK(masks.images.count(0) == 1);
    if (!masks.images.count(0)) return;
    const MaskImage& cloth = masks.images.at(0);
    auto [fu, fv] = cylinderUV(Pi - std::asin(.4f / 3), .3f);
    CHECK(alphaAt(cloth, fu, fv) == 0);
    // The far side of the sleeve, 6 units behind, keeps its cloth: the cut ends at the depth behind the first layer.
    auto [bu, bv] = cylinderUV(std::asin(.4f / 3), .3f);
    CHECK(alphaAt(cloth, bu, bv) == 255);
    for (const auto& p : h.painted) for (uint32_t t : p.triangles) CHECK(s.partOf(t) == 0);

    // Every part tearing: the arm under the sleeve, 0.4 units in, is cut too; its far side is not.
    Surface every = m.surface();
    every.tearableParts = {1, 1};
    HitResult e = firstHit(every, index, identity(), shot);
    Masks all{every};
    paint(every, index, identity(), shot, roundHole(), e, all.fn());
    CHECK(all.images.count(0) == 1 && all.images.count(1) == 1);
    if (all.images.count(1)) {
        auto [iu, iv] = cylinderUV(Pi - std::asin(.4f / 2.6f), .3f);
        CHECK(alphaAt(all.images.at(1), iu, iv) == 0);
        auto [ju, jv] = cylinderUV(std::asin(.4f / 2.6f), .3f);
        CHECK(alphaAt(all.images.at(1), ju, jv) == 255);
    }

    // With inner layers left whole, only the part the cut starts in is painted.
    HitResult f = firstHit(every, index, identity(), shot);
    Masks first{every};
    Options outer = roundHole();
    outer.firstPartOnly = true;
    paint(every, index, identity(), shot, outer, f, first.fn());
    CHECK(first.images.count(0) == 1 && first.asked.count(1) == 0);

    // A bare arm in front does not stop the shot: the shirt behind it tears where the line meets it.
    Mesh front;
    front.grid("skin", 4, 4, [](float s, float t) { return btVector3(9, -2 + 4 * s, -2 + 4 * t); }, [](float s, float t) { return UV{s, t}; });
    plane(front, 20, "shirt");
    Surface fs = front.surface();
    fs.tearableParts = {uint8_t(tearableByDefault("skin", false)), uint8_t(tearableByDefault("shirt", false))};
    ChunkIndex fi = front.index();
    const Ray through = ray({0, .5f, .5f}, {1, 0, 0});
    HitResult fh = firstHit(fs, fi, identity(), through);
    CHECK(fh.hit && fh.part == 0 && std::abs(fh.t - 9) < 1e-3f);
    CHECK(fh.tear && fh.tearPart == 1 && std::abs(fh.tearT - 10) < 1e-3f);
    Masks fm{fs};
    paint(fs, fi, identity(), through, roundHole(), fh, fm.fn());
    CHECK(fm.images.count(1) == 1 && fm.asked.count(0) == 0);
    if (fm.images.count(1)) {
        auto [u, v] = planeUV(.5f, .5f);
        CHECK(alphaAt(fm.images.at(1), u, v) == 0);
    }
    // ...but only within its reach through: a shirt 1 unit behind the arm is past a reach of half a unit.
    Options shallow = roundHole();
    shallow.through = .5f;
    HitResult sh = firstHit(fs, fi, identity(), through);
    Masks sm{fs};
    paint(fs, fi, identity(), through, shallow, sh, sm.fn());
    CHECK(sm.asked.empty() && sh.painted.empty());
}

// Two patches of one part side by side on the cloth (y from 2 to 10 and from -2 to -10), mapped mirrored onto the same
// texels, as many characters map their two sleeves.
void mirrored(Mesh& m) {
    auto uv = [](float s, float t) { return UV{s, t}; };
    m.grid("sleeves", 16, 16, [](float s, float t) { return btVector3(10, 2 + 8 * s, -4 + 8 * t); }, uv);
    m.grid("sleeves", 16, 16, [](float s, float t) { return btVector3(10, -2 - 8 * s, -4 + 8 * t); }, uv, 0, true);
}

// The stand-in for the runtime's exports: masks as byte arrays, every call counted.
struct Fake {
    uint64_t next = 100;
    std::map<uint64_t, std::vector<uint8_t>> masks;
    std::map<uint64_t, uint32_t> sizes;
    int creates = 0, updates = 0, destroys = 0, sets = 0;
    bool failCreate = false;
    std::vector<std::array<uint32_t, 4>> rects;
} fake;
int fakeCreate(uint32_t size, const void* pixels, uint32_t, uint64_t* out) {
    *out = 0;
    if (fake.failCreate) return RTXMASK_E_LIMIT;
    if ((size != RTXMASK_SIZE_SMALL && size != RTXMASK_SIZE_LARGE) || pixels) return RTXMASK_E_ARGUMENT;
    *out = ++fake.next;
    fake.masks[*out].assign(size_t(size) * size * 4, 255);
    fake.sizes[*out] = size;
    fake.creates++;
    return RTXMASK_OK;
}
int fakeUpdate(uint64_t handle, uint32_t x, uint32_t y, uint32_t w, uint32_t h, const void* pixels, uint32_t pitch) {
    auto it = fake.masks.find(handle);
    if (it == fake.masks.end()) return RTXMASK_E_NOT_FOUND;
    const uint32_t size = fake.sizes[handle];
    if (!w || !h || x + w > size || y + h > size || pitch < w * 4) return RTXMASK_E_ARGUMENT;
    for (uint32_t r = 0; r < h; ++r)
        std::memcpy(&it->second[(size_t(y + r) * size + x) * 4], static_cast<const uint8_t*>(pixels) + size_t(r) * pitch, size_t(w) * 4);
    fake.updates++;
    fake.rects.push_back({x, y, w, h});
    return RTXMASK_OK;
}
int fakeDestroy(uint64_t handle) {
    if (!fake.masks.erase(handle)) return RTXMASK_E_NOT_FOUND;
    fake.destroys++;
    return RTXMASK_OK;
}
int fakeSet(uint64_t) { fake.sets++; return RTXMASK_OK; }
uint32_t fakeVersion() { return RTXMASK_API_VERSION; }
const MaskApi fakeApi{fakeVersion, fakeCreate, fakeUpdate, fakeDestroy, fakeSet, nullptr};

uint8_t fakeAlpha(uint64_t handle, float u, float v) {
    const uint32_t size = fake.sizes[handle];
    long long x = (long long)std::floor(u * float(size)), y = (long long)std::floor(v * float(size));
    x = ((x % size) + size) % size;
    y = ((y % size) + size) % size;
    return fake.masks[handle][(size_t(y) * size + size_t(x)) * 4 + 3];
}

InstanceView viewOf(const Mesh& m, const ChunkIndex& index) {
    InstanceView v;
    v.surface = m.surface();
    v.surface.tearableParts.assign(m.parts.size(), 1);
    v.index = std::make_shared<const ChunkIndex>(index);
    v.bones = identity();
    v.partNames = m.names;
    return v;
}

void testMirrored() {
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    mirrored(m);
    const unsigned leftTriangles = 16 * 16 * 2;
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    InstanceDamage d;
    Json r = d.hit(v, ray({0, 6, 0}, {1, 0, 0}), roundHole());
    CHECK(r.value("hit", false));
    CHECK(fake.creates == 1 && fake.updates == 1);
    auto state = d.drawState();
    CHECK(state && state->parts.size() == 1);
    if (!state || state->parts.size() != 1) { overrideMaskApi(nullptr); return; }
    const auto& part = state->parts[0];
    CHECK(part.part == 0 && part.mask == fake.next && part.revision > 0);
    CHECK(part.triangles && part.triangles->size() == m.triangles());
    // Only the left patch's triangles are damaged; the right one shares the cut texels and is drawn without the mask.
    unsigned left = 0, right = 0;
    for (unsigned t = 0; t < part.triangles->size(); ++t)
        if ((*part.triangles)[t]) (t < leftTriangles ? left : right)++;
    CHECK(left > 0 && right == 0);
    CHECK(fakeAlpha(part.mask, .5f, .5f) == 0);
    // The upload is the touched rectangle, not the mask.
    CHECK(fake.rects.size() == 1 && fake.rects[0][2] < 256 && fake.rects[0][3] < 256);

    // A shot on the right patch elsewhere: no new mask, a new revision, the right triangles near it join, and the left
    // patch's triangles over that spot's texels stay undamaged.
    const uint64_t firstRevision = part.revision;
    const auto firstList = part.triangles;
    Json r2 = d.hit(v, ray({0, -4, 2}, {1, 0, 0}), roundHole());
    CHECK(r2.value("hit", false));
    auto state2 = d.drawState();
    CHECK(fake.creates == 1 && fake.updates == 2);
    CHECK(state2 && state2 != state && state2->parts.size() == 1);
    if (!state2 || state2->parts.size() != 1) { overrideMaskApi(nullptr); return; }
    const auto& part2 = state2->parts[0];
    CHECK(part2.revision > firstRevision);
    CHECK(part2.triangles != firstList);
    unsigned right2 = 0, leftKept = 0;
    for (unsigned t = 0; t < part2.triangles->size(); ++t) {
        if (!(*part2.triangles)[t]) continue;
        if (t >= leftTriangles) right2++;
        else leftKept += (*firstList)[t] ? 1 : 0;
    }
    CHECK(right2 > 0 && leftKept == left);
    unsigned leftNow = 0;
    for (unsigned t = 0; t < leftTriangles; ++t) leftNow += (*part2.triangles)[t];
    CHECK(leftNow == left);
    // The earlier list is unchanged: a queued draw still holds it.
    unsigned firstCount = 0;
    for (auto f : *firstList) firstCount += f;
    CHECK(firstCount == left);
    // A miss changes nothing.
    Json miss = d.hit(v, ray({0, 50, 0}, {1, 0, 0}), roundHole());
    CHECK(!miss.value("hit", true));
    CHECK(d.drawState() == state2);
    Json info = d.info(m.names);
    CHECK(info["parts"].size() == 1 && info["parts"][0]["name"] == "sleeves");
    // Clearing frees the mask.
    d.clear();
    CHECK(fake.destroys == 1 && !d.drawState() && fake.masks.empty());

    // A mask the runtime refuses is reported, and nothing is drawn with it.
    fake.failCreate = true;
    InstanceDamage refused;
    Json bad = refused.hit(v, ray({0, 6, 0}, {1, 0, 0}), roundHole());
    CHECK(bad.contains("error"));
    CHECK(!refused.drawState());
    fake.failCreate = false;
    // An instance's masks go with it.
    {
        InstanceDamage scoped;
        scoped.hit(v, ray({0, 6, 0}, {1, 0, 0}), roundHole());
        CHECK(fake.masks.size() == 1);
    }
    CHECK(fake.masks.empty());
    // Without the runtime's masks a shot is refused.
    const MaskApi none{};
    overrideMaskApi(&none);
    bool threw = false;
    try { InstanceDamage x; x.hit(v, ray({0, 6, 0}, {1, 0, 0}), roundHole()); } catch (const std::exception&) { threw = true; }
    CHECK(threw);
    overrideMaskApi(nullptr);
}

void testUnusedMaskReleased() {
    // A second cloth part lies along the shot, 1.6 units from its line: its two big triangles come near enough to be
    // asked for a mask, but the hole and its fringe (1.5 units) never reach them. The mask it got is released.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    m.grid("cape", 1, 1, [](float s, float t) { return btVector3(5 + 10 * s, -5 + 10 * t, 1.6f); }, [](float s, float t) { return UV{s, t}; });
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    InstanceDamage d;
    Json r = d.hit(v, ray({0, 0, 0}, {1, 0, 0}), roundHole());
    CHECK(r.value("hit", false));
    CHECK(fake.creates == 2 && fake.destroys == 1 && fake.masks.size() == 1);
    auto state = d.drawState();
    CHECK(state && state->parts.size() == 1 && state->parts[0].part == 0);
    CHECK(r["painted"].size() == 1);
    overrideMaskApi(nullptr);
}

void testRefusedMask() {
    // The runtime has no room for another mask. A rebuild then leaves a part the one it has, with every hole in it; the next
    // one that gets a mask goes on from the shots it was to keep.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    InstanceDamage d;
    d.hit(v, ray({0, -5, 0}, {1, 0, 0}), roundHole());
    const uint64_t second = d.hit(v, ray({0, 5, 0}, {1, 0, 0}), roundHole()).value("shot", uint64_t(0));
    const auto before = d.drawState();
    CHECK(second > 0 && before && before->parts.size() == 1);
    if (!before || before->parts.size() != 1) { overrideMaskApi(nullptr); return; }
    auto [au, av] = planeUV(-5, 0);
    auto [bu, bv] = planeUV(5, 0);
    fake.failCreate = true;
    const Json r = d.rebuild({second});
    fake.failCreate = false;
    auto after = d.drawState();
    CHECK(!r["errors"].empty() && r.value("parts", 0u) == 1u && d.retiredMasks() == 0);
    CHECK(after && after->parts.size() == 1 && after->parts[0].mask == before->parts[0].mask && *after->parts[0].triangles == *before->parts[0].triangles);
    CHECK(fakeAlpha(before->parts[0].mask, au, av) == 0 && fakeAlpha(before->parts[0].mask, bu, bv) == 0);
    CHECK(d.rebuild({second})["errors"].empty());
    after = d.drawState();
    CHECK(after && after->parts.size() == 1 && after->parts[0].mask != before->parts[0].mask && d.retiredMasks() == 1);
    if (after && after->parts.size() == 1) CHECK(fakeAlpha(after->parts[0].mask, au, av) == 255 && fakeAlpha(after->parts[0].mask, bu, bv) == 0);
    overrideMaskApi(nullptr);
}

void testRevisionsNeverReturn() {
    // Holes cleared and shot again. The renderer keeps a damaged part's index lists and vertex buffers by instance, part and
    // revision: one that came back with other triangles would have those written into buffers made for the old ones.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    std::set<uint64_t> seen;
    for (int i = 0; i < 3; ++i) {
        InstanceDamage d;   // clearing a character drops its record, and its next hole makes another
        for (float y : {-5.f, 5.f}) {
            d.hit(v, ray({0, y + float(i), 0}, {1, 0, 0}), roundHole());
            auto state = d.drawState();
            CHECK(state && state->parts.size() == 1);
            if (state && !state->parts.empty()) CHECK(seen.insert(state->parts[0].revision).second);
            d.clear();
        }
    }
    CHECK(seen.size() == 6);
    overrideMaskApi(nullptr);
}

void testRebuild() {
    // Two holes, then a rebuild that keeps only the second shot: a new mask holds its hole alone, the old one is retired
    // until its moment has passed (draws already queued may still name it), and the rebuild uploads each part once.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    InstanceDamage d;
    const Ray a = ray({0, -5, 0}, {1, 0, 0}), b = ray({0, 5, 0}, {1, 0, 0});
    const uint64_t first = d.hit(v, a, roundHole()).value("shot", uint64_t(0)), second = d.hit(v, b, roundHole()).value("shot", uint64_t(0));
    CHECK(first > 0 && second > first);
    // A shot past the cloth paints nothing and is not remembered.
    CHECK(!d.hit(v, ray({0, 0, 0}, {-1, 0, 0}), roundHole()).contains("shot"));
    auto before = d.drawState();
    CHECK(before && before->parts.size() == 1 && fake.creates == 1 && fake.updates == 2);
    if (!before || before->parts.size() != 1) { overrideMaskApi(nullptr); return; }
    const uint64_t oldMask = before->parts[0].mask;
    auto [au, av] = planeUV(-5, 0);
    auto [bu, bv] = planeUV(5, 0);
    CHECK(fakeAlpha(oldMask, au, av) == 0 && fakeAlpha(oldMask, bu, bv) == 0);
    Json r = d.rebuild({second});
    CHECK(r.value("shots", 0u) == 1u && r["errors"].empty());
    auto after = d.drawState();
    CHECK(after && after->parts.size() == 1);
    if (!after || after->parts.size() != 1) { overrideMaskApi(nullptr); return; }
    const uint64_t newMask = after->parts[0].mask;
    CHECK(newMask != oldMask && fake.creates == 2 && fake.updates == 3);
    CHECK(fakeAlpha(newMask, au, av) == 255 && fakeAlpha(newMask, bu, bv) == 0);
    CHECK(after->parts[0].revision > before->parts[0].revision);
    // Only the kept hole's triangles are damaged.
    Surface s = m.surface();
    const int ta = firstHit(s, index, identity(), a).triangle, tb = firstHit(s, index, identity(), b).triangle;
    CHECK(ta >= 0 && tb >= 0);
    if (ta >= 0 && tb >= 0) CHECK((*after->parts[0].triangles)[size_t(ta)] == 0 && (*after->parts[0].triangles)[size_t(tb)] == 1);
    // Retired, then destroyed only when asked for all (the moment, half a second, has not passed).
    CHECK(fake.masks.count(oldMask) == 1 && d.retiredMasks() == 1);
    d.collect(false);
    CHECK(fake.masks.count(oldMask) == 1);
    CHECK(d.info({"shirt"}).value("retired", 0u) == 1u);
    d.collect(true);
    CHECK(fake.masks.count(oldMask) == 0 && d.retiredMasks() == 0);
    // An empty rebuild leaves no holes; clearing destroys what is retired too.
    d.rebuild({});
    CHECK(!d.drawState() && d.retiredMasks() == 1);
    CHECK(d.info({"shirt"}).value("shots", 1u) == 0u && d.info({"shirt"}).value("shotBytes", 1u) == 0u);
    d.clear();
    CHECK(fake.masks.empty() && d.retiredMasks() == 0);
    overrideMaskApi(nullptr);
}

void testFineTexture() {
    // A buckle of a unit and a half that fills its texture has texels ten times finer than a hole's edge needs: its holes
    // are painted in cells of eight by eight, and the mask it is drawn with is the same but for that.
    auto patch = [](Mesh& m, float across, float turns, float at, bool same = false) {
        m.grid("buckle", 16, 16, [=](float s, float t) { return btVector3(10, at + across * s, across * t); }, [=](float s, float t) { return UV{turns * s, turns * t}; }, 0, same);
    };
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh cloth, buckle, both, belt;
    plane(cloth);
    patch(buckle, 1.5f, 1, 0);
    patch(both, 20, 1, 0);          // cloth with a buckle in one part: its texels are the cloth's
    patch(both, 1.5f, 1, 30, true);
    patch(belt, 8, 6, 0);           // a belt whose texture repeats, a scrap of plain cloth sewn to it
    patch(belt, 1.5f, .05f, 30, true);
    CHECK(grainOf(cloth.surface(), 0, 512) == 1 && grainOf(cloth.surface(), 0, 1024) == 1);
    CHECK(grainOf(buckle.surface(), 0, 512) == 8 && grainOf(buckle.surface(), 0, 1024) == 8);
    CHECK(grainOf(both.surface(), 0, 512) == 1 && grainOf(belt.surface(), 0, 512) == 8);
    CHECK(grainOf(cloth.surface(), 7, 512) == 1);
    const ChunkIndex index = buckle.index();
    const InstanceView v = viewOf(buckle, index);
    for (unsigned size : {512u, 1024u}) {
        InstanceDamage d;
        Options o = roundHole(.3f);
        o.fringe = .1f;
        o.maskSize = size;
        const Json r = d.hit(v, ray({0, .8f, .7f}, {1, 0, 0}), o);
        const auto state = d.drawState();
        CHECK(r.contains("shot") && r["painted"][0].value("grain", 0u) == 8u && state && state->parts.size() == 1);
        if (!state || state->parts.empty()) continue;
        const uint64_t mask = state->parts[0].mask;
        CHECK(fake.sizes[mask] == size && d.info({"buckle"})["parts"][0].value("size", 0u) == size);
        // Its copy in memory is that of the cells.
        CHECK(d.bytes() < size_t(size) * size / 8);
        for (const auto& rect : fake.rects) for (uint32_t n : rect) CHECK(n % 8 == 0);
        const auto& pixels = fake.masks[mask];
        size_t uneven = 0;
        for (unsigned y = 0; y < size; ++y) for (unsigned x = 0; x < size; ++x)
            uneven += std::memcmp(&pixels[(size_t(y) * size + x) * 4], &pixels[(size_t(y / 8 * 8) * size + x / 8 * 8) * 4], 4) != 0;
        CHECK(uneven == 0);
        for (float a = 0; a < 6.2f; a += .4f) {
            const float y = std::cos(a), z = std::sin(a);
            CHECK(fakeAlpha(mask, (.8f + .24f * y) / 1.5f, (.7f + .24f * z) / 1.5f) < 128);
            CHECK(fakeAlpha(mask, (.8f + .37f * y) / 1.5f, (.7f + .37f * z) / 1.5f) == 255);
        }
        // A rebuild puts the same cells into another mask.
        const auto painted = pixels;
        CHECK(d.rebuild({r.value("shot", uint64_t(0))})["errors"].empty());
        const auto again = d.drawState();
        CHECK(again && again->parts.size() == 1 && again->parts[0].mask != mask && fake.masks[again->parts[0].mask] == painted);
        fake.rects.clear();
    }
    overrideMaskApi(nullptr);
}

void testRepeatedTexture() {
    // Cloth that repeats its texture every half unit: a hole a unit wide takes all of it, once, and tears the triangles it
    // meets, a big one it only passes through the middle of too (its texels were all gone by then).
    auto tiled = [](float repeats) { return [=](float s, float t) { return UV{repeats * s, repeats * t}; }; };
    Mesh m;
    m.grid("cloth", 40, 40, [](float s, float t) { return btVector3(10, 20 * s, 20 * t); }, tiled(40));
    const uint32_t big = m.triangles();
    m.grid("cloth", 1, 1, [](float s, float t) { return btVector3(10.2f, 20 * s, 20 * t); }, tiled(40), 1, true);
    const ChunkIndex index = m.index();
    const Surface s = m.surface();
    const Ray shot = ray({0, 16.6f, 3.4f}, {1, 0, 0});
    HitResult h = firstHit(s, index, identity(), shot);
    Masks masks{s, 64};
    paint(s, index, identity(), shot, roundHole(), h, masks.fn());
    CHECK(h.painted.size() == 1);
    if (h.painted.size() != 1) return;
    const MaskImage& image = masks.images.at(0);
    size_t gone = 0;
    for (size_t i = 3; i < image.pixels.size(); i += 4) gone += image.pixels[i] == 0;
    if (gone != 64 * 64) std::printf("  a repeated texture: %zu of %d texels gone, %u changed, %zu kept\n", gone, 64 * 64, h.painted[0].texels, h.painted[0].stamp.size());
    CHECK(gone == 64 * 64 && h.painted[0].texels == 64 * 64 && h.painted[0].stamp.size() == 64 * 64);
    CHECK(std::count(h.painted[0].triangles.begin(), h.painted[0].triangles.end(), big) == 1);
    CHECK(std::count(h.painted[0].triangles.begin(), h.painted[0].triangles.end(), big + 1) == 0);

    // One that repeats it past all reason is not painted to its last copy; its triangles are still listed.
    Mesh plain, dense;
    plain.grid("cloth", 40, 40, [](float s, float t) { return btVector3(10, 20 * s, 20 * t); }, tiled(1));
    dense.grid("cloth", 40, 40, [](float s, float t) { return btVector3(10, 20 * s, 20 * t); }, tiled(400));
    std::vector<uint32_t> listed[2];
    for (const Mesh* mesh : {&plain, &dense}) {
        const Surface surface = mesh->surface();
        const ChunkIndex chunks = mesh->index();
        HitResult r = firstHit(surface, chunks, identity(), shot);
        Masks sheets{surface};
        paint(surface, chunks, identity(), shot, roundHole(3), r, sheets.fn());
        CHECK(r.painted.size() == 1 && r.painted[0].texels > 0);
        if (r.painted.size() == 1) listed[mesh == &dense] = r.painted[0].triangles;
    }
    std::sort(listed[0].begin(), listed[0].end());
    std::sort(listed[1].begin(), listed[1].end());
    CHECK(!listed[0].empty() && listed[0] == listed[1]);

    // Finding out what a part covers of its texture ends too: two thousand triangles, each over eighteen hundred copies, would
    // take a minute, and as many rows of slivers that pass between the texels' middles. The time allowed is a loaded machine's.
    Mesh lace, slivers;
    lace.grid("cloth", 25, 40, [](float s, float t) { return btVector3(10, 20 * s, 20 * t); }, [](float s, float t) { return UV{60 * 25 * s, 60 * 40 * t}; });
    slivers.grid("cloth", 400, 250, [](float s, float t) { return btVector3(10, 2 * s, 2 * t); }, [](float s, float t) { return UV{(.2f + .1f * s) / 512, 60 * 250 * t}; });
    for (const Mesh* mesh : {&lace, &slivers}) {
        const Surface surface = mesh->surface();
        MaskImage sheet;
        sheet.size = 512;
        const auto started = std::chrono::steady_clock::now();
        cover(sheet, surface, 0);
        CHECK(std::chrono::steady_clock::now() - started < std::chrono::seconds(12));
        CHECK(size_t(std::count(sheet.covered.begin(), sheet.covered.end(), uint8_t(1))) == (mesh == &lace ? size_t(512) * 512 : 0));
    }
}

void testRaggedEdge() {
    // A ragged hole's edge is three waves all the way round, and nothing else: no step, no part of it round or turned over.
    Mesh m;
    m.grid("shirt", 1, 1, [](float s, float t) { return btVector3(10, -4 + 8 * s, -4 + 8 * t); }, [](float s, float t) { return UV{s, t}; });
    const Surface s = m.surface();
    const ChunkIndex index = m.index();
    const Ray shot = ray({0, 0, 0}, {1, 0, 0});
    Options o = roundHole(2);
    o.fray = .25f;
    HitResult h = firstHit(s, index, identity(), shot);
    Masks masks{s, 1024};
    paint(s, index, identity(), shot, o, h, masks.fn());
    const MaskImage& image = masks.images.at(0);
    auto alpha = [&](double y, double z) {
        const double u = (y + 4) / 8 * 1024 - .5, v = (z + 4) / 8 * 1024 - .5;
        const int x0 = int(std::floor(u)), y0 = int(std::floor(v));
        const double fx = u - x0, fy = v - y0;
        auto at = [&](int x, int y) { return double(image.pixels[(size_t(y) * 1024 + size_t(x)) * 4 + 3]) / 255; };
        return (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy;
    };
    constexpr int Sides = 720;
    std::vector<double> edge(Sides);
    double mean = 0;
    for (int k = 0; k < Sides; ++k) {
        const double a = 2 * 3.14159265358979 * k / Sides;
        while (edge[size_t(k)] < 3.5 && alpha(edge[size_t(k)] * std::cos(a), edge[size_t(k)] * std::sin(a)) < .5) edge[size_t(k)] += .002;
        mean += edge[size_t(k)] / Sides;
    }
    std::vector<double> rest = edge;
    for (const auto& [waves, share] : {std::pair{3, .55}, std::pair{5, .3}, std::pair{11, .15}}) {
        double c = 0, d = 0;
        for (int k = 0; k < Sides; ++k) { const double a = 2 * 3.14159265358979 * waves * k / Sides; c += edge[size_t(k)] * std::cos(a) * 2 / Sides; d += edge[size_t(k)] * std::sin(a) * 2 / Sides; }
        for (int k = 0; k < Sides; ++k) { const double a = 2 * 3.14159265358979 * waves * k / Sides; rest[size_t(k)] -= c * std::cos(a) + d * std::sin(a); }
        CHECK(std::abs(std::sqrt(c * c + d * d) - 2 * .25 * share) < .02);
    }
    double most = 0;
    for (const double r : rest) most = std::max(most, std::abs(r - mean));
    if (!(most < .03)) std::printf("  a ragged edge: up to %.3f units beside its waves\n", most);
    CHECK(std::abs(mean - 2) < .02 && most < .03);
}

void testForgottenShots() {
    // More holes than their record has room for: the first are forgotten, and a rebuild that is asked for one of them leaves
    // the masks as they are. Asked for those it still has, it does its work.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    InstanceDamage d;
    Options o = roundHole(5);
    o.maskSize = 1024;
    std::vector<uint64_t> ids;
    for (int i = 0; i < 32; ++i) ids.push_back(d.hit(v, ray({0, -5.f + .3f * float(i), 0}, {1, 0, 0}), o).value("shot", uint64_t(0)));
    const Json info = d.info(m.names);
    const size_t kept = info.value("shots", size_t(0));
    CHECK(kept > 4 && kept < 31 && info.value("shotBytes", size_t(0)) <= MaxShotBytesPerInstance);
    const auto before = d.drawState();
    const auto painted = fake.masks[before->parts[0].mask];
    const std::vector<uint64_t> newest(ids.end() - ptrdiff_t(kept), ids.end()), older(ids.end() - ptrdiff_t(kept) - 1, ids.end());
    const Json refused = d.rebuild(older);
    CHECK(refused.value("forgotten", false) && d.drawState() == before && d.retiredMasks() == 0 && fake.masks[before->parts[0].mask] == painted);
    CHECK(d.info(m.names).value("shots", size_t(0)) == kept);
    const Json done = d.rebuild({newest.begin() + 1, newest.end()});
    CHECK(!done.contains("forgotten") && done.value("shots", size_t(0)) == kept - 1 && d.drawState() != before);
    overrideMaskApi(nullptr);
}

void testStampsOverlap() {
    // Two holes that overlap: with the first gone, the second is whole again, texel for texel the one a clean plane
    // gets, though the first had already taken the texels they share.
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    Mesh m;
    plane(m, 20, "shirt");
    ChunkIndex index = m.index();
    InstanceView v = viewOf(m, index);
    Options o = roundHole(1.5f);
    o.fray = .3f;
    const Ray a = ray({0, -.8f, .3f}, {1, 0, 0}), b = ray({0, .4f, 0}, {1, 0, 0});
    InstanceDamage both, alone;
    both.hit(v, a, o);
    const uint64_t kept = both.hit(v, b, o).value("shot", uint64_t(0));
    alone.hit(v, b, o);
    CHECK(kept > 0);
    auto shared = both.drawState(), clean = alone.drawState();
    CHECK(shared && clean && fake.masks[shared->parts[0].mask] != fake.masks[clean->parts[0].mask]);
    both.rebuild({kept});
    auto after = both.drawState();
    CHECK(after && after->parts.size() == 1);
    if (after && clean && after->parts.size() == 1) {
        CHECK(fake.masks[after->parts[0].mask] == fake.masks[clean->parts[0].mask]);
        CHECK(*after->parts[0].triangles == *clean->parts[0].triangles);
    }
    // Later shots go on from there: the gutters' coverage came along.
    both.hit(v, a, o);
    alone.hit(v, a, o);
    CHECK(fake.masks[both.drawState()->parts[0].mask] == fake.masks[alone.drawState()->parts[0].mask]);
    overrideMaskApi(nullptr);
}

// A small body on a carrier of two bones (hip, chest), in PMX axes (y up): a shirt whose vertices blend from the hip's
// bone to the chest's (every other column with spherical weights), a sash on a bone that takes the chest's turn over, a
// skirt on two bones the physics moves, and bare legs inside it.
struct Body {
    std::shared_ptr<Model> model = std::make_shared<Model>();
    std::vector<std::string> names;
    std::vector<int> dominant;
    ChunkIndex index;
    const btMatrix3x3 axes = basis();
    const float unit = 2.f;
    const btVector3 origin{100, 50, 20};
    enum { Hip, Chest, Skirt, Hem, Sash, Bones };

    Body() {
        auto& m = *model;
        const btVector3 at[Bones] = {{0, 0, 0}, {0, 6, 0}, {0, 0, 0}, {0, -4, 0}, {0, 3, 0}};
        const int parent[Bones] = {-1, Hip, Hip, Skirt, Hip};
        for (int b = 0; b < Bones; ++b) { Bone bone; bone.position = at[b]; bone.parent = parent[b]; m.bones.push_back(bone); m.order.push_back(unsigned(b)); }
        m.bones[Sash].inherit = Chest;
        m.bones[Sash].coefficient = 1;
        m.bones[Sash].inheritRotation = true;
        tube("shirt", 3, 0, 10, [](Vertex& v) {
            const float w = std::clamp((v.position.y() - 2) / 7, 0.f, 1.f);
            v.bones = {Chest, Hip, -1, -1}; v.weights = {w, 1 - w, 0, 0};
            if (int(v.uv[0] * 48 + .5f) % 2) { v.type = NANOEM_MODEL_VERTEX_TYPE_SDEF; v.c = v.r0 = v.r1 = btVector3(0, 6, 0); }
        });
        tube("sash", 3.4f, 4, 6, [](Vertex& v) { v.bones = {Sash, -1, -1, -1}; v.weights = {1, 0, 0, 0}; });
        tube("skirt", 4, -8, 0, [](Vertex& v) { v.bones = {v.position.y() > -4 ? Skirt : Hem, -1, -1, -1}; v.weights = {1, 0, 0, 0}; });
        tube("body", 1.5f, -10, 0, [](Vertex& v) { v.bones = {Hip, -1, -1, -1}; v.weights = {1, 0, 0, 0}; });
        std::vector<btVector3> rest;
        for (const auto& v : m.vertices) { rest.push_back(v.position); dominant.push_back(v.weights[0] >= v.weights[1] ? v.bones[0] : v.bones[1]); }
        index = ChunkIndex::build(rest, m.indices, dominant);
    }
    template <typename Weigh> void tube(const char* name, float radius, float low, float high, Weigh weigh) {
        auto& m = *model;
        constexpr int nx = 48, ny = 16;
        const unsigned base = unsigned(m.vertices.size());
        for (int j = 0; j <= ny; ++j) for (int i = 0; i <= nx; ++i) {
            const float s = float(i) / nx, t = float(j) / ny, a = 2 * Pi * s;
            Vertex v;
            v.position = {radius * std::cos(a), low + (high - low) * t, radius * std::sin(a)};
            v.uv = {s, t};
            weigh(v);
            m.vertices.push_back(v);
        }
        Material part;
        part.name = name; part.first = unsigned(m.indices.size());
        for (int j = 0; j < ny; ++j) for (int i = 0; i < nx; ++i) {
            const unsigned a = base + unsigned(j * (nx + 1) + i), b = a + 1, c = a + unsigned(nx + 1), d = c + 1;
            m.indices.insert(m.indices.end(), {a, b, d, a, d, c});
        }
        part.count = unsigned(m.indices.size()) - part.first;
        m.materials.push_back(part);
        names.push_back(name);
    }
    btVector3 world(const btVector3& p) const { return axes * p * unit + origin; }

    // The body with its carrier's bones there (world), the skirt's two bones turned from rest, and the shirt pushed out by
    // a morph.
    struct Stand {
        std::vector<btTransform> carrier, bones, skin;
        std::vector<DrawVertex> drawn;
        InstanceView view;
    };
    std::shared_ptr<Stand> stand(const btTransform& hip, const btTransform& chest, const btQuaternion& skirt, const btQuaternion& hem, float push = 0) const {
        auto out = std::make_shared<Stand>();
        const auto& m = *model;
        out->carrier = {hip, chest};
        auto drive = [axes = axes, unit = unit, origin = origin](std::span<const btTransform> carrier, std::vector<btTransform>& pose) {
            for (size_t k = 0; k < 2; ++k)
                pose[k] = btTransform(axes.transpose() * carrier[k].getBasis() * axes, axes.transpose() * (carrier[k].getOrigin() - origin) / unit);
        };
        const std::vector<int> control = {0, 1, -1, -1, -1};
        const std::vector<btTransform> manual(Bones, btTransform::getIdentity());
        std::vector<btTransform> source = manual;
        drive(out->carrier, source);
        PoseHooks hooks;
        hooks.physics = [&](size_t bone, btTransform& global, btTransform&, const btVector3& rest, const btTransform* parent) {
            if ((bone == Skirt || bone == Hem) && parent) global = *parent * btTransform(bone == Skirt ? skirt : hem, rest);
        };
        std::vector<btTransform> local, effective;
        evaluatePose(m, manual, {}, &control, &source, &hooks, local, out->bones, out->skin, effective, Hip);
        for (const auto& v : m.vertices) {
            btVector3 p = skinPosition(v, out->skin);
            if (push != 0 && v.bones[0] == Chest) p += out->skin[v.weights[0] > .5f ? Chest : Hip].getBasis() * btVector3(v.position.x(), 0, v.position.z()) * (push / 3);
            p = world(p);
            DrawVertex d;
            d.x = p.x(); d.y = p.y(); d.z = p.z(); d.u = v.uv[0]; d.v = v.uv[1];
            out->drawn.push_back(d);
        }
        auto& view = out->view;
        view.surface.vertices = out->drawn;
        view.surface.indices = m.indices;
        for (const auto& part : m.materials) view.surface.parts.push_back({part.first, part.count});
        view.surface.tearableParts = {1, 1, 1, 0};
        view.partNames = names;
        view.index = std::make_shared<const ChunkIndex>(index);
        view.bones = [skin = out->skin, axes = axes, unit = unit, origin = origin](int bone, float map[12]) {
            if (bone < 0 || size_t(bone) >= skin.size()) return false;
            const btMatrix3x3 r = axes * skin[size_t(bone)].getBasis() * unit;
            const btVector3 o = axes * skin[size_t(bone)].getOrigin() * unit + origin;
            for (int i = 0; i < 3; ++i) { map[i * 4] = r[i].x(); map[i * 4 + 1] = r[i].y(); map[i * 4 + 2] = r[i].z(); map[i * 4 + 3] = o[i]; }
            return true;
        };
        auto posing = std::make_shared<Posing>();
        posing->model = model;
        posing->carrier = out->carrier;
        posing->carrierParent = {-1, 0};
        posing->control = control;
        posing->swings = {0, 0, 1, 1, 0};
        posing->bones = out->bones;
        posing->manual = manual;
        posing->axes = axes; posing->origin = origin; posing->unit = unit;
        posing->root = Hip;
        posing->shifted = push != 0;
        posing->drive = drive;
        view.posing = posing;
        return out;
    }
    btTransform upright(int bone) const { return btTransform(btQuaternion::getIdentity(), world(model->bones[size_t(bone)].position)); }
};
// What a server keeps of a shot at a body: the carrier's bones beside its root, which way was up, the hit on one bone.
Earlier kept(const Body::Stand& s, int bone, const btVector3& point, const btVector3& direction, float back = 12) {
    Earlier e;
    e.bones = {btTransform::getIdentity(), s.carrier[0].inverseTimes(s.carrier[1])};
    e.known = {1, 1};
    e.up = s.carrier[0].getBasis().transpose() * btVector3(0, 0, 1);
    const btTransform inverse = s.carrier[size_t(bone)].inverse();
    e.bone = bone;
    e.position = inverse * point;
    e.direction = inverse.getBasis() * (direction / direction.length());
    e.back = back;
    return e;
}
// The same hit as phase 4 traced it: on that bone where it is now.
Ray onBone(const Body::Stand& s, const Earlier& e, float length) {
    const btTransform& at = s.carrier[size_t(e.bone)];
    const btVector3 d = at.getBasis() * e.direction;
    return {at * e.position - d * e.back, d, length};
}
// How alike two parts' holes are: texels cut in both over texels cut in either (1 for the same hole, -1 for no hole).
float alike(const InstanceDamage& a, const InstanceDamage& b, unsigned part) {
    const auto sa = a.drawState(), sb = b.drawState();
    const auto* pa = sa ? sa->find(part) : nullptr;
    const auto* pb = sb ? sb->find(part) : nullptr;
    if (!pa || !pb) return -1;
    const auto& x = fake.masks[pa->mask];
    const auto& y = fake.masks[pb->mask];
    size_t both = 0, either = 0;
    for (size_t i = 3; i < x.size() && i < y.size(); i += 4) { const bool cx = x[i] < 128, cy = y[i] < 128; both += cx && cy; either += cx || cy; }
    return either ? float(both) / float(either) : -1;
}

void testEarlierPose() {
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    const Body body;
    const btQuaternion still = btQuaternion::getIdentity();
    const btTransform hip = body.upright(Body::Hip), chest = body.upright(Body::Chest);
    // Standing, the skirt hanging as at rest.
    const auto standing = body.stand(hip, chest, still, still);
    // On its back elsewhere, bent at the waist and turned, the skirt fallen to one side.
    const btTransform lying(btQuaternion(btVector3(1, 0, 0), Pi / 2) * btQuaternion(btVector3(0, 0, 1), .7f), btVector3(400, -90, 6));
    const btTransform bent = lying * hip.inverseTimes(chest) * btTransform(btQuaternion(btVector3(0, 1, 0), .9f) * btQuaternion(btVector3(1, 0, 0), .5f));
    const btQuaternion fallen(btVector3(0, 0, 1), 1.1f), limp(btVector3(1, 0, 0), .6f);
    const auto down = body.stand(lying, bent, fallen, limp);

    Options o = roundHole(1.2f);
    o.length = 40;
    // The same with a ragged edge, which must lie on the cloth the way it did whichever way the body has turned.
    Options ragged = o;
    ragged.fray = .7f;
    ragged.seed = 99;
    // A shot at the body standing, painted there; what the server keeps of it, painted on the body as it lies.
    struct Case { const char* what; unsigned part; int bone; btVector3 point, direction; };
    const btVector3 front = body.axes * btVector3(1, 0, 0), side = body.axes * btVector3(.8f, 0, .6f);
    const Case cases[] = {
        {"shirt between the bones", 0, Body::Hip, body.world({3, 7, 0}), -front},
        {"shirt, struck on the chest", 0, Body::Chest, body.world({3, 8, 0}), -front},
        {"sash, whose bone takes the chest's turn", 1, Body::Hip, body.world({3.4f, 5, 0}), -front},
        {"skirt, hanging then and fallen now", 2, Body::Hip, body.world({3.2f, -5, 2.4f}), -side},
    };
    for (const auto& c : cases) {
        const Earlier e = kept(*standing, c.bone, c.point, c.direction);
        InstanceDamage live, later, before;
        const Json shot = live.hit(standing->view, {c.point - c.direction * 12, c.direction, o.length}, o);
        const Json posed = later.hit(down->view, onBone(*down, e, o.length), o, &e);
        CHECK(shot.contains("shot") && posed.contains("shot"));
        CHECK(posed.value("posed", false));
        const float same = alike(live, later, c.part);
        if (!(same > .98f)) std::printf("  %s: %.3f alike\n", c.what, same);
        CHECK(same > .98f);
        CHECK(posed.value("resting", 0u) == 2u);   // the skirt's two bones: it hung as at rest
        InstanceDamage torn, tornLater;
        torn.hit(standing->view, {c.point - c.direction * 12, c.direction, o.length}, ragged);
        tornLater.hit(down->view, onBone(*down, e, o.length), ragged, &e);
        const float rough = alike(torn, tornLater, c.part);
        if (!(rough > .98f)) std::printf("  %s, ragged: %.3f alike\n", c.what, rough);
        CHECK(rough > .98f);
        // Traced from the bone on the body as it lies, the hole is elsewhere or missing.
        before.hit(down->view, onBone(*down, e, o.length), o);
        CHECK(alike(live, before, c.part) < .9f);
        // Only the vertices of the chunks near the shot were posed, and every triangle searched finds the same hole.
        CHECK(posed.value("skinned", size_t(0)) > 0 && posed.value("skinned", size_t(0)) * 2 < body.model->vertices.size());
        Options full = o;
        full.exhaustive = true;
        InstanceDamage every;
        CHECK(every.hit(down->view, onBone(*down, e, o.length), full, &e).value("skinned", size_t(0)) == body.model->vertices.size());
        CHECK(fake.masks[every.drawState()->find(c.part)->mask] == fake.masks[later.drawState()->find(c.part)->mask]);
        // A wide hole too, whose rim lies in chunks its line does not pass.
        Options wide = roundHole(4), wideFull = wide;
        wide.length = wideFull.length = 40;
        wideFull.exhaustive = true;
        // The vertices' memory is used again: another pose in it first, so none is right by luck.
        { PosedTrace other; CHECK(other.pose(standing->view, e, o)); other.reach(other.ray, 1, true); }
        InstanceDamage culled, all;
        culled.hit(down->view, onBone(*down, e, wide.length), wide, &e);
        all.hit(down->view, onBone(*down, e, wide.length), wideFull, &e);
        CHECK(culled.drawState() && all.drawState() && culled.drawState()->parts.size() == all.drawState()->parts.size());
        for (const auto& part : all.drawState()->parts)
            CHECK(culled.drawState()->find(part.part) && fake.masks[culled.drawState()->find(part.part)->mask] == fake.masks[part.mask]);
    }

    // Every vertex, not only those near one shot: beside the root, the lying body posed again stands where the standing
    // one was drawn, the shirt's morph included.
    {
        const auto pushed = body.stand(hip, chest, still, still, .4f), pushedDown = body.stand(lying, bent, fallen, limp, .4f);
        const Earlier e = kept(*pushed, Body::Hip, body.world({3, 7, 0}), -front);
        PosedTrace t;
        CHECK(t.pose(pushedDown->view, e, o) && !t.told());
        t.reach(t.ray, 1, true);
        CHECK(t.skinned == body.model->vertices.size() && t.resting == 2);
        const btTransform toThen = pushed->carrier[0] * pushedDown->carrier[0].inverse();
        float worst = 0;
        for (size_t i = 0; i < t.stood().size(); ++i) {
            const auto& d = pushed->drawn[i];
            worst = std::max(worst, (toThen * btVector3(t.stood()[i].x, t.stood()[i].y, t.stood()[i].z) - btVector3(d.x, d.y, d.z)).length());
        }
        if (!(worst < .01f)) std::printf("  worst vertex %.4f units off\n", worst);
        CHECK(worst < .01f);
        const btVector3 start = toThen * t.ray.origin;
        CHECK((start - (body.world({3, 7, 0}) + front * 12)).length() < 1e-2f);
    }

    // The same pose now as then (a body that lay where it was shot): the skirt keeps the shape it has.
    {
        const btVector3 hipDown = body.axes * (down->skin[Body::Hem].getBasis() * btVector3(0, 0, 1));
        const btVector3 on = body.world(down->skin[Body::Hem] * btVector3(0, -6, 4));
        const Earlier e = kept(*down, Body::Hip, on, -hipDown);
        InstanceDamage live, later;
        live.hit(down->view, {on + hipDown * 12, -hipDown, o.length}, o);
        const Json r = later.hit(down->view, onBone(*down, e, o.length), o, &e);
        CHECK(r.value("posed", false) && r.value("resting", 9u) == 0);
        CHECK(alike(live, later, 2) > .98f);
        // Without which way was up, the shape it has now too.
        Earlier unsaid = e;
        unsaid.up = {0, 0, 0};
        InstanceDamage again;
        CHECK(again.hit(down->view, onBone(*down, e, o.length), o, &unsaid).value("resting", 9u) == 0);
        CHECK(alike(live, again, 2) > .98f);
    }

    // Upright then and all but upright now, the skirt swung aside both times: it keeps the shape it has, though the
    // body stood nearer to rest then by a degree or two.
    {
        const btQuaternion swung(btVector3(0, 0, 1), .5f);
        const btTransform tilted = hip * btTransform(btQuaternion(btVector3(0, 1, 0), .04f));
        const auto then = body.stand(hip, chest, swung, still), now = body.stand(tilted, tilted * hip.inverseTimes(chest), swung, still);
        const btVector3 on = body.world(then->skin[Body::Skirt] * btVector3(0, -3, 4)), out = body.axes * (then->skin[Body::Skirt].getBasis() * btVector3(0, 0, 1));
        const Earlier e = kept(*then, Body::Hip, on, -out);
        InstanceDamage live, later;
        live.hit(then->view, {on + out * 12, -out, o.length}, o);
        const Json r = later.hit(now->view, onBone(*now, e, o.length), o, &e);
        CHECK(r.value("posed", false) && r.value("resting", 9u) == 0);
        CHECK(alike(live, later, 2) > .98f);
    }

    // A skirt caught in a shape it has neither now nor at rest: the hole's own game says where its bones were, and the
    // others find it there, through the numbers a result carries it in.
    {
        const auto wild = body.stand(hip, chest, btQuaternion(btVector3(1, 0, 0), -.8f), btQuaternion(btVector3(0, 0, 1), .7f));
        for (int bone : {int(Body::Skirt), int(Body::Hem)}) {
            const btTransform& at = wild->skin[size_t(bone)];
            const btVector3 on = body.world(at * btVector3(0, bone == Body::Skirt ? -2.5f : -6, 4)), out = body.axes * (at.getBasis() * btVector3(0, 0, 1));
            Earlier e = kept(*wild, Body::Hip, on, -out);
            InstanceDamage live, guessed, later;
            const Json shot = live.hit(wild->view, {on + out * 12, -out, o.length}, ragged);
            CHECK(shot["cloth"].is_array() && shot["cloth"].size() >= 24 && shot["cloth"].size() % 8 == 0);
            guessed.hit(down->view, onBone(*down, e, o.length), ragged, &e);
            CHECK(alike(live, guessed, 2) < .9f);
            readCloth(Json::parse(shot["cloth"].dump()), e);
            CHECK(e.word && e.word->all && e.word->bones.size() >= 1 && std::abs(e.word->bones[0].first - bone) <= 1);
            CHECK(e.word->part == 2 && std::abs(e.word->depth * body.unit - shot["tearT"].get<float>()) < .01f && e.word->rule == ruleOf(ragged));
            const Json r = later.hit(down->view, onBone(*down, e, o.length), ragged, &e);
            CHECK(r.value("posed", false) && !r.contains("cloth"));
            const float same = alike(live, later, 2);
            if (!(same > .97f)) std::printf("  wild skirt, bone %d: %.3f alike\n", bone, same);
            CHECK(same > .97f);
            // The edge begins where the shot's own frame says.
            PosedTrace t, turned;
            CHECK(t.pose(down->view, e, o));
            Earlier other = e;
            other.word->shot = e.word->shot * btTransform(btQuaternion(btVector3(1, 0, 0), Pi / 2));
            CHECK(turned.pose(down->view, other, o));
            CHECK(std::abs(t.ray.side.length() - 1) < 1e-3f && std::abs(t.ray.side.dot(t.ray.direction)) < 1e-3f);
            CHECK(std::abs(t.ray.side.dot(turned.ray.side)) < 1e-3f && (t.ray.direction - turned.ray.direction).length() < 1e-3f);
            // A second shot into the same hole cuts nothing more, and still says what lies under it.
            const Json twice = live.hit(wild->view, {on + out * 12, -out, o.length}, ragged);
            CHECK(!twice.contains("shot") && twice["cloth"] == shot["cloth"]);
            // A list that had no room for some bones: those are where the guess has them, not out of the shot's way.
            Earlier full = e;
            full.word->all = false;
            full.word->bones.clear();
            InstanceDamage most;
            CHECK(most.hit(down->view, onBone(*down, full, o.length), ragged, &full).value("posed", false));
            Earlier shorter = full;
            shorter.word->all = true;
            PosedTrace all, some;
            CHECK(all.pose(down->view, full, ragged) && some.pose(down->view, shorter, ragged) && all.told() && some.told());
            all.reach(all.ray, 1, true);
            some.reach(some.ray, 1, true);
            CHECK(all.skinned == body.model->vertices.size() && some.skinned < all.skinned);
        }
        // A hole in the shirt has none of the skirt's bones under it, and nothing else hangs in its way.
        Earlier e = kept(*wild, Body::Hip, body.world({3, 7, 0}), -front);
        InstanceDamage live, later;
        const Json shot = live.hit(wild->view, {body.world({3, 7, 0}) + front * 12, -front, o.length}, o);
        readCloth(shot["cloth"], e);
        CHECK(e.word && e.word->bones.size() == 2);
        for (const auto& [bone, beside] : e.word->bones) CHECK(bone == Body::Hip || bone == Body::Chest);
        later.hit(down->view, onBone(*down, e, o.length), o, &e);
        CHECK(alike(live, later, 0) > .98f);
        // The server's pose a little off what that game drew (an animation a moment apart), its point too: the hole is
        // still the one it painted, and would not be by the server's word alone.
        Earlier off = e;
        off.bones[1] = e.bones[1] * btTransform(btQuaternion(btVector3(0, 1, 0), .12f), btVector3(.8f, 0, 0));
        off.position += btVector3(0, 0, .5f);
        InstanceDamage told, alone;
        told.hit(down->view, onBone(*down, off, o.length), o, &off);
        off.word.reset();
        alone.hit(down->view, onBone(*down, off, o.length), o, &off);
        if (!(alike(live, told, 0) > .98f)) std::printf("  told %.3f, alone %.3f\n", alike(live, told, 0), alike(live, alone, 0));
        CHECK(alike(live, told, 0) > .98f && alike(live, alone, 0) < .9f);
    }

    // The other way round, shot as it lies and painted again on the body standing: the edge goes with the shot it is told.
    {
        const btTransform& at = down->skin[Body::Chest];
        const btVector3 on = body.world(at * btVector3(3, 8, 0)), out = body.axes * (at.getBasis() * btVector3(1, 0, 0));
        Earlier e = kept(*down, Body::Chest, on, -out);
        InstanceDamage live, later;
        readCloth(live.hit(down->view, {on + out * 12, -out, o.length}, ragged)["cloth"], e);
        later.hit(standing->view, onBone(*standing, e, o.length), ragged, &e);
        const float same = alike(live, later, 0);
        if (!(same > .97f)) std::printf("  shot lying: %.3f alike\n", same);
        CHECK(same > .97f);
    }

    // The skirt swung aside, a bare leg hit: no hole then, and none later in a skirt that hangs before it.
    {
        const auto aside = body.stand(hip, chest, btQuaternion(btVector3(0, 0, 1), -1.7f), still);
        const btVector3 leg = body.world({1.5f, -7, 0});
        Earlier e = kept(*aside, Body::Hip, leg, -front);
        InstanceDamage live, guessed, later;
        const Json shot = live.hit(aside->view, {leg + front * 12, -front, o.length}, o);
        CHECK(shot.value("hit", false) && !shot.contains("shot") && shot["cloth"].size() == 16 && shot["cloth"][0] == ClothShot && shot["cloth"][8] == ClothCut);
        CHECK(guessed.hit(down->view, onBone(*down, e, o.length), o, &e).contains("shot"));
        readCloth(shot["cloth"], e);
        CHECK(!later.hit(down->view, onBone(*down, e, o.length), o, &e).contains("shot") && !later.drawState());
        // The word names no bone, for nothing was cut: no triangle has a place in that pose, and none is searched.
        PosedTrace t;
        CHECK(t.pose(down->view, e, o) && t.told() && t.met().hit && !t.met().tear);
        t.reach(t.ray, 1, true);
        for (size_t part = 0; part < t.surface.parts.size(); ++part) {
            size_t searched = 0;
            for (unsigned i = 0; i < t.surface.parts[part].second / 3; ++i) searched += t.surface.drawnTriangles[t.surface.parts[part].first / 3 + i] != 0;
            CHECK(searched == 0);
        }
    }

    // The pose gone, as an older hit's is: the word alone finds the hole on the body as it lies, whatever else has moved.
    {
        const auto wild = body.stand(hip, chest, btQuaternion(btVector3(1, 0, 0), -.8f), btQuaternion(btVector3(0, 0, 1), .7f));
        const btTransform& hem = wild->skin[Body::Hem];
        const btVector3 low = body.world(hem * btVector3(0, -6, 4)), beside = body.axes * (hem.getBasis() * btVector3(0, 0, -1));
        const Ray nowhere{{0, 0, 0}, {0, 0, 1}, o.length};
        for (const Case& c : {cases[0], cases[1], cases[2], cases[3], Case{"skirt, in a shape of its own", 2, Body::Hip, low, beside}}) {
            Earlier e = kept(*wild, c.bone, c.point, c.direction), alone, none;
            InstanceDamage live, later, wider, crossed;
            readCloth(live.hit(wild->view, {c.point - c.direction * 12, c.direction, o.length}, ragged)["cloth"], e);
            alone.word = e.word;
            const Json r = later.hit(down->view, nowhere, ragged, &alone);
            const float same = alike(live, later, c.part);
            if (!(same > .97f)) std::printf("  %s, by the word alone: %.3f alike\n", c.what, same);
            CHECK(r.value("posed", false) && r.contains("shot") && same > .97f);
            // A hole of this game's that reaches further goes as far as the bones it names, and no part of it is guessed.
            Options larger = ragged;
            larger.radius *= 1.5f;
            const Json w = wider.hit(down->view, nowhere, larger, &alone);
            PosedTrace t;
            CHECK(w.value("posed", false) && w.contains("shot") && t.pose(down->view, alone, larger) && t.told());
            t.reach(t.ray, 1, true);
            size_t strange = 0, searched = 0;
            for (size_t i = 0; i < t.surface.drawnTriangles.size(); ++i) if (t.surface.drawnTriangles[i]) {
                searched++;
                for (size_t k = 0; k < 3; ++k) {
                    const Vertex& v = body.model->vertices[body.model->indices[i * 3 + k]];
                    for (size_t j = 0; j < 4; ++j) if (v.weights[j] > .002f && std::none_of(alone.word->bones.begin(), alone.word->bones.end(), [&](const auto& b) { return b.first == v.bones[j]; })) strange++;
                }
            }
            CHECK(searched > 0 && strange == 0);
            // One by another rule is searched for among them.
            alone.word->rule ^= 1;
            const Json other = crossed.hit(down->view, nowhere, ragged, &alone);
            CHECK(other.value("posed", false) && alike(live, crossed, c.part) > .9f);
            // Neither a pose nor a bone to go by: the drawn pose stands in, as it does without a word.
            alone.word->bones.clear();
            CHECK(!t.pose(down->view, alone, ragged) && !t.pose(down->view, none, ragged));
            InstanceDamage drawn;
            CHECK(!drawn.hit(down->view, onBone(*down, e, o.length), ragged, &alone).value("posed", true));
        }
        // What cut nothing, or met nothing, still does neither.
        const auto aside = body.stand(hip, chest, btQuaternion(btVector3(0, 0, 1), -1.7f), still);
        for (const btVector3& at : {body.world({1.5f, -7, 0}), body.world({2.4f, -6, 3.2f})}) {
            Earlier e = kept(*aside, Body::Hip, at, -front), alone;
            InstanceDamage live, later;
            readCloth(live.hit(aside->view, {at + front * 12, -front, o.length}, o)["cloth"], alone);
            const Json r = later.hit(down->view, onBone(*down, e, o.length), o, &alone);
            CHECK(r.value("posed", false) && !r.contains("shot") && !later.drawState());
        }
    }

    // Bones that hold little of a vertex are named too, but for a weight too small to see: without the pose such a bone can be
    // anywhere by now, and what it holds goes to the others.
    for (const float weight : {.0095f, .0019f}) {
        Body thin;
        for (auto& v : thin.model->vertices) if (v.bones[0] == Body::Skirt || v.bones[0] == Body::Hem) { v.bones = {v.bones[0], Body::Chest, Body::Sash, -1}; v.weights = {1 - 2 * weight, weight, weight, 0}; }
        const auto then = thin.stand(hip, chest, btQuaternion(btVector3(1, 0, 0), -.8f), btQuaternion(btVector3(0, 0, 1), .7f));
        const auto now = thin.stand(lying, bent * btTransform(btQuaternion::getIdentity(), btVector3(0, 600, 0)), fallen, limp);
        const btTransform& at = then->skin[Body::Hem];
        const btVector3 on = thin.world(at * btVector3(0, -6, 4)), out = thin.axes * (at.getBasis() * btVector3(0, 0, 1));
        InstanceDamage live, later;
        Earlier alone;
        readCloth(live.hit(then->view, {on + out * 12, -out, o.length}, o)["cloth"], alone);
        CHECK(alone.word && alone.word->all && alone.word->bones.size() == (weight > .005f ? 3u : 1u));
        later.hit(now->view, {{0, 0, 0}, {0, 0, 1}, o.length}, o, &alone);
        const float same = alike(live, later, 2);
        if (!(same > .97f)) std::printf("  weights of %.4f: %.3f alike\n", weight, same);
        CHECK(same > .97f);
    }

    // The cloth's very edge: the numbers a word carries are rounded, and the line that met the rim passes it by a hair's
    // breadth when it is traced again. The depth the first trace found finds every hole there.
    {
        const auto wild = body.stand(hip, chest, btQuaternion(btVector3(1, 0, 0), -.8f), btQuaternion(btVector3(0, 0, 1), .7f));
        const btTransform& at = wild->skin[Body::Hem];
        int met = 0, back = 0, slipped = 0;
        for (int k = 0; k < 64; ++k) {
            const float a = 2 * Pi * (float(k) + .5f) / 64;
            const btVector3 radial(std::cos(a), 0, std::sin(a));
            const btVector3 on = body.world(at * (radial * 4 + btVector3(0, -7.9995f, 0))), out = body.axes * (at.getBasis() * radial);
            InstanceDamage live, later, searched;
            const Json shot = live.hit(wild->view, {on + out * 12, -out, o.length}, ragged);
            if (!(std::abs(shot.value("tearT", 0.f) - 12) < .1f)) continue;   // another fold lay before it
            met++;
            Earlier e = kept(*wild, Body::Hip, on, -out);
            readCloth(shot["cloth"], e);
            later.hit(down->view, onBone(*down, e, o.length), ragged, &e);
            back += alike(live, later, 2) > .97f;
            e.word->rule ^= 1;   // a word that does not answer: the cut is looked for
            searched.hit(down->view, onBone(*down, e, o.length), ragged, &e);
            slipped += alike(live, searched, 2) < .5f;
        }
        if (back != met || slipped < 5) std::printf("  the rim: %d shots, %d back, %d slipped when searched\n", met, back, slipped);
        CHECK(met > 40 && back == met && slipped >= 5);
    }

    // A hole of this game's that reaches further than the painting game's did: the bones that game named are where it had
    // them, and cloth on others, which it never spoke of, is in the hole's way again. One as large, or smaller, keeps to it.
    {
        const auto wild = body.stand(hip, chest, btQuaternion(btVector3(1, 0, 0), -.8f), btQuaternion(btVector3(0, 0, 1), .7f));
        const btTransform& at = wild->skin[Body::Hem];
        const btVector3 on = body.world(at * btVector3(0, -6.9f, 4)), out = body.axes * (at.getBasis() * btVector3(0, 0, 1));
        Earlier e = kept(*wild, Body::Hip, on, -out);
        InstanceDamage live;
        readCloth(live.hit(wild->view, {on + out * 12, -out, o.length}, o)["cloth"], e);
        CHECK(e.word && e.word->all && e.word->bones.size() == 1 && e.word->bones[0].first == Body::Hem);
        auto searched = [&](const Options& with) {
            PosedTrace t;
            CHECK(t.pose(down->view, e, with) && t.told());
            t.reach(t.ray, 1, true);
            if (t.surface.drawnTriangles.empty()) return true;
            for (unsigned i = 0; i < t.surface.parts[2].second / 3; ++i) if (!t.surface.drawnTriangles[t.surface.parts[2].first / 3 + i]) return false;
            return true;
        };
        Options smaller = o, larger = o, darker = o, deeper = o, layers = o;
        smaller.radius *= .5f; larger.radius *= 3; darker.fringe = 4; deeper.depth = 9;
        CHECK(!searched(o) && !searched(smaller) && searched(larger) && searched(darker) && searched(deeper));
        e.word->firstPartOnly = true;
        layers.firstPartOnly = true;
        CHECK(searched(o) && !searched(layers));
        // The skirt's upper half, on its other bone, takes part in the larger hole.
        e.word->firstPartOnly = false;
        InstanceDamage wide, narrow;
        const Json w = wide.hit(down->view, onBone(*down, e, o.length), larger, &e);
        CHECK(w.contains("shot") && narrow.hit(down->view, onBone(*down, e, o.length), o, &e).contains("shot"));
        CHECK(alike(live, narrow, 2) > .97f);
    }

    // A word by another rule of what tears: a player who lets every part tear finds the leg's hole, where the painting game
    // cut nothing, with every piece of cloth in its place; one who does not finds none where that game had cut the leg.
    {
        const auto aside = body.stand(hip, chest, btQuaternion(btVector3(0, 0, 1), -1.7f), still);
        const btVector3 leg = body.world({1.5f, -7, 0});
        Options every = o;
        every.tearable = Tearable::Every;
        InstanceView then = aside->view, now = down->view;
        then.surface.tearableParts = now.surface.tearableParts = {1, 1, 1, 1};
        Earlier e = kept(*aside, Body::Hip, leg, -front), other = e;
        InstanceDamage plain, all, plainLater, allLater, crossed, back;
        readCloth(plain.hit(aside->view, {leg + front * 12, -front, o.length}, o)["cloth"], e);
        readCloth(all.hit(then, {leg + front * 12, -front, o.length}, every)["cloth"], other);
        CHECK(e.word && other.word && e.word->part == -1 && other.word->part == 3 && e.word->rule != other.word->rule);
        CHECK(!plainLater.hit(down->view, onBone(*down, e, o.length), o, &e).contains("shot"));
        allLater.hit(now, onBone(*down, other, o.length), every, &other);
        CHECK(alike(all, allLater, 3) > .98f);
        PosedTrace t;
        CHECK(t.pose(now, e, every) && !t.told());
        t.reach(t.ray, 1, true);
        CHECK(t.skinned == body.model->vertices.size());
        // The skirt hangs as at rest there, before the leg: that game never said how it hung.
        CHECK(crossed.hit(now, onBone(*down, e, o.length), every, &e).contains("shot"));
        const Json none = back.hit(aside->view, onBone(*aside, other, o.length), o, &other);
        CHECK(none.value("hit", false) && none.value("posed", false) && !none.contains("shot"));
    }

    // A shot that met nothing as it happened makes no hole later, where the server's word alone would make one.
    {
        const auto aside = body.stand(hip, chest, btQuaternion(btVector3(0, 0, 1), -1.7f), still);
        const btVector3 air = body.world({2.4f, -6, 3.2f});
        Earlier e = kept(*aside, Body::Hip, air, -front);
        InstanceDamage live, guessed, later;
        const Json shot = live.hit(aside->view, {air + front * 12, -front, o.length}, o);
        CHECK(!shot.value("hit", true) && shot["cloth"].size() == 16);
        CHECK(guessed.hit(down->view, onBone(*down, e, o.length), o, &e).contains("shot"));
        readCloth(shot["cloth"], e);
        const Json r = later.hit(down->view, onBone(*down, e, o.length), o, &e);
        CHECK(!r.value("hit", true) && r.value("posed", false) && !later.drawState());
    }

    // A part that could not be painted, the runtime having no room for its mask: what moves it is not known to the word.
    {
        fake.failCreate = true;
        InstanceDamage d;
        Earlier e;
        const Json shot = d.hit(standing->view, {body.world({3, 7, 0}) + front * 12, -front, o.length}, o);
        fake.failCreate = false;
        readCloth(shot["cloth"], e);
        CHECK(shot.contains("error") && !shot.contains("shot") && e.word && e.word->part == 0 && !e.word->all && e.word->bones.empty());
    }

    // A bone under the hole whose place the numbers cannot hold: the word says that not every bone is in it.
    {
        InstanceView strange = standing->view;
        auto apart = std::make_shared<Posing>(*strange.posing);
        apart->bones[Body::Chest].getOrigin() += btVector3(200, 0, 0);
        strange.posing = apart;
        const Ray at{body.world({3, 7, 0}) + front * 12, -front, o.length};
        Earlier whole, partly;
        InstanceDamage a, b;
        readCloth(a.hit(standing->view, at, o)["cloth"], whole);
        readCloth(b.hit(strange, at, o)["cloth"], partly);
        CHECK(whole.word && whole.word->all && whole.word->bones.size() == 2);
        CHECK(partly.word && !partly.word->all && partly.word->bones.size() == 1 && partly.word->bones[0].first == Body::Hip);
    }

    // The rule's number: the same for the same choice however it is listed, another for another choice.
    {
        Options a, b;
        a.tearable = b.tearable = Tearable::Listed;
        a.parts = {3, 1, 300}; b.parts = {300, 3, 1, 1};
        std::set<int> rules = {ruleOf(Options{}), ruleOf(a)};
        CHECK(ruleOf(a) == ruleOf(b) && ruleOf(Options{}) == ruleOf(o));
        b.parts = {300, 3};
        rules.insert(ruleOf(b));
        b.tearable = Tearable::Every;
        rules.insert(ruleOf(b));
        b.through = 2;
        rules.insert(ruleOf(b));
        CHECK(rules.size() == 5 && *rules.begin() >= 0 && *rules.rbegin() <= 32767);
    }

    // What a server or a copy may pass on is read strictly.
    {
        auto refused = [](const char* text) { Earlier e; try { readCloth(Json::parse(text), e); return false; } catch (const std::exception&) { return true; } };
        const std::string shot = "65535,0,0,0,0,0,0,32767", cut = "65534,256,512,2,7,3,64,128", bone = "3,0,0,0,0,0,0,32767";
        auto with = [&](const std::string& rows) { return refused(("[" + rows + "]").c_str()); };
        CHECK(!refused("[]") && !refused("{}") && !with(shot + "," + cut) && !with(shot + "," + cut + "," + bone));
        CHECK(refused("{\"a\":1}") && refused("7") && with(shot) && with(bone) && with(shot + "," + bone) && with(cut + "," + shot) && with(shot + "," + cut + "," + shot) && with(shot + "," + cut + "," + cut));
        for (const char* bad : {"3,0,0,0,0,0,0", "-1,0,0,0,0,0,0,32767", "3,.5,0,0,0,0,0,32767", "3,0,0,0,0,0,0,0", "3,0,0,40000,0,0,0,32767", "3,0,0,0,0,0,0,\"x\""}) CHECK(with(shot + "," + cut + "," + bad));
        for (const char* bad : {"65534,-1,512,2,7,3,64,128", "65534,256,-1,2,7,3,64,128", "65534,256,512,-2,7,3,64,128", "65534,256,512,2,-1,3,64,128", "65534,256,512,2,7,-1,64,128", "65534,256,512,2,7,8,64,128",
                                "65534,256,512,2,7,2,64,128", "65534,256,512,2,7,3,-1,128", "65534,256,512,2,7,3,64,-1"}) CHECK(with(shot + "," + std::string(bad)));
        std::string many = shot + "," + cut;
        for (size_t i = 2; i < MaxClothPerHit; ++i) many += "," + bone;
        CHECK(!with(many) && with(many + "," + bone));
        Earlier e;
        readCloth(Json::parse("[" + shot + "," + cut + "," + bone + "]"), e);
        CHECK(e.word && e.word->first == 1 && e.word->depth == 2 && e.word->part == 2 && e.word->rule == 7 && e.word->met && e.word->all && !e.word->firstPartOnly && e.word->reach == .25f && e.word->behind == .5f);
        CHECK(e.word->bones.size() == 1 && e.word->bones[0].first == 3);
        readCloth(Json::parse("[" + shot + ",65534,0,0,-1,7,4,0,0]"), e);
        CHECK(e.word && e.word->part == -1 && !e.word->met && !e.word->all && e.word->firstPartOnly && e.word->bones.empty());
        readCloth(Json::array(), e);
        CHECK(!e.word);
    }

    // A shot that struck bare skin then paints nothing, though on the lying body its line meets cloth.
    {
        const btVector3 below = body.world({1.5f, -9, 0});
        const Earlier e = kept(*standing, Body::Hip, below, -front);
        const Ray cloth{body.world(down->skin[Body::Chest] * btVector3(9, 8, 0)), body.axes * (down->skin[Body::Chest].getBasis() * btVector3(-1, 0, 0)), 40};
        InstanceDamage plain, later;
        CHECK(plain.hit(down->view, cloth, o).contains("shot"));
        const Json r = later.hit(down->view, cloth, o, &e);
        CHECK(r.value("hit", false) && r.value("posed", false) && !r.contains("shot") && !later.drawState());
    }

    // A bone the server did not know: it stands beside its parent as it does now. A hit on it cannot be posed, nor one on
    // a view without a carrier: then the ray on the pose drawn now stands in.
    {
        Earlier e = kept(*standing, Body::Hip, body.world({3.2f, -5, 2.4f}), -side);
        e.known[1] = 0;
        PosedTrace t;
        CHECK(t.pose(down->view, e, o));
        t.reach(t.ray, 2, true);
        const size_t collar = 48 * 16 + 5;   // the shirt's top row, all on the chest
        const auto& d = down->drawn[collar];
        CHECK((btVector3(t.stood()[collar].x, t.stood()[collar].y, t.stood()[collar].z) - btVector3(d.x, d.y, d.z)).length() < 1e-2f);
        e.bone = 1;
        CHECK(!t.pose(down->view, e, o));
        InstanceDamage later;
        const Ray cloth{body.world(down->skin[Body::Chest] * btVector3(9, 8, 0)), body.axes * (down->skin[Body::Chest].getBasis() * btVector3(-1, 0, 0)), 40};
        const Json r = later.hit(down->view, cloth, o, &e);
        CHECK(r.contains("shot") && !r.value("posed", true));
        InstanceView bare = down->view;
        bare.posing = nullptr;
        e.known[1] = 1;
        CHECK(!later.hit(bare, cloth, o, &e).value("posed", true));
    }

    // Holes painted on either body come back in a rebuild as they were, whatever pose it has by then.
    {
        const Earlier e = kept(*standing, Body::Hip, body.world({3, 7, 0}), -front);
        InstanceDamage later;
        const uint64_t id = later.hit(down->view, onBone(*down, e, o.length), o, &e).value("shot", uint64_t(0));
        const auto painted = fake.masks[later.drawState()->find(0)->mask];
        later.hit(standing->view, {body.world({-9, 3, 0}), front, 40}, o);
        CHECK(fake.masks[later.drawState()->find(0)->mask] != painted);
        later.rebuild({id});
        CHECK(fake.masks[later.drawState()->find(0)->mask] == painted);
    }
    overrideMaskApi(nullptr);
}

// A character as the game has it: a carrier that moves, fabric on bones the physics swings, the drawn mesh of its instance.
// A hit is told by its carrier bone, as a server tells it; painted as it happens, then again from its word and the pose the
// server kept, the body somewhere else by then.
void testRealCharacter(const char* fixture) {
    fake = Fake{};
    overrideMaskApi(&fakeApi);
    const auto model = parse(readFile(fixture));
    World host;
    auto& p = host.get(host.create(model, {{"backend", "source"}, {"presentationDriven", true}, {"secondaryBackend", "cpu_mt_v2"}, {"secondaryCollision", 0}}));
    const auto& rig = *p.sourceRig;
    size_t fabric = 0;
    while (fabric < model->materials.size() && model->materials[fabric].name != "Fabric") fabric++;
    CHECK(fabric < model->materials.size());
    // Before its carrier has shown a pose the shot the game gives is all there is.
    Earlier none;
    none.bone = 0;
    const Ray given = ray({1, 2, 3}, {0, 1, 0}, 32);
    CHECK((drawnShot(p, none, given).origin - given.origin).length() == 0 && (drawnShot(p, none, given).direction - given.direction).length() == 0);
    int frame = 0;
    float size = 1;   // of the carrier's root, and so of all of it
    auto place = [&](int f) {
        const float t = float(f) / 60;
        return btTransform(btQuaternion(btVector3(0, 0, 1), 1.3f * std::sin(t * 2.1f)) * btQuaternion(btVector3(0, 1, 0), .8f * std::sin(t * 3.3f)), btVector3(400 + 60 * std::sin(t * 1.7f), -250, 80 + 15 * std::sin(t * 4)));
    };
    auto show = [&] {
        std::vector<btTransform> pose;
        for (const auto& bone : rig.bones) pose.push_back(place(frame) * bone.rest);
        ++frame;
        std::vector<btVector3> scales(rig.bones.size(), btVector3(1, 1, 1));
        scales[0] *= size;
        p.submitPresentationPose(pose, scales, frame / 60., uint64_t(frame));
        p.secondary->waitAsyncIdle();
        p.stepSource();
        p.ensureSnapshot();
    };
    for (int i = 0; i < 30; ++i) show();
    struct Told { Earlier hit; std::unique_ptr<InstanceDamage> live = std::make_unique<InstanceDamage>(); uint32_t seed = 0; };
    std::vector<Told> hits;
    Options o = roundHole(.8f);
    o.fray = .3f;
    o.length = 32;
    const auto& part = model->materials[fabric];
    int beside = 0;
    for (unsigned t = 0; t < part.count / 3; ++t) {
        for (int i = 0; i < 4; ++i) show();
        auto corner = [&](unsigned k) { const auto& v = p.snapshot->vertices[model->indices[part.first + t * 3 + k]]; return btVector3(v.x, v.y, v.z); };
        const btVector3 a = corner(0), b = corner(1), c = corner(2), on = a * .3f + b * .3f + c * .4f, across = (b - a).cross(c - a);
        if (across.length() < 1e-3f) continue;
        const btVector3 into = -across.normalized();
        // The server's word: its nearest bone, the hit beside it, the other bones, which way was up.
        Told told;
        Earlier& e = told.hit;
        const auto& carrier = p.presentationBones;
        e.bone = 0;
        for (size_t k = 1; k < carrier.size(); ++k) if ((carrier[k].getOrigin() - on).length2() < (carrier[size_t(e.bone)].getOrigin() - on).length2()) e.bone = int(k);
        for (const auto& bone : carrier) { e.bones.push_back(carrier[0].inverseTimes(bone)); e.known.push_back(1); }
        e.up = carrier[0].getBasis().transpose() * btVector3(0, 0, 1);
        e.position = carrier[size_t(e.bone)].inverse() * on;
        e.direction = carrier[size_t(e.bone)].getBasis().transpose() * into;
        o.seed = told.seed = 7 + t;
        // The game's own bones have gone on since the pose that is drawn: a shot from those lands beside the hole.
        const btTransform ahead = place(frame + 5) * place(frame - 1).inverse();
        const Ray late{ahead * (on - into * 12), ahead.getBasis() * into, o.length}, shot = drawnShot(p, e, late);
        CHECK((shot.origin - (on - into * 12)).length() < .02f && (shot.direction - into).length() < 1e-3f && shot.length == o.length);
        const Json r = told.live->hit(p, shot, o);
        CHECK(r.contains("shot") && r.contains("cloth") && std::abs(r.value("t", 0.f) - 12) < .02f);
        InstanceDamage aside;
        aside.hit(p, late, o);
        beside += !(alike(*told.live, aside, unsigned(fabric)) > .5f);
        readCloth(r["cloth"], e);
        CHECK(e.word && e.word->all && !e.word->bones.empty() && e.word->part == int(fabric));
        hits.push_back(std::move(told));
    }
    CHECK(hits.size() > 20 && beside > int(hits.size()) / 2);
    for (int i = 0; i < 45; ++i) show();
    float worst = 1;
    for (const auto& told : hits) {
        o.seed = told.seed;
        InstanceDamage later;
        const Json r = later.hit(p, drawnShot(p, told.hit, given), o, &told.hit);
        CHECK(r.value("posed", false) && r.contains("shot"));
        worst = std::min(worst, alike(*told.live, later, unsigned(fabric)));
        // And by the word alone.
        Earlier alone;
        alone.word = told.hit.word;
        InstanceDamage bare;
        CHECK(bare.hit(p, given, o, &alone).value("posed", false));
        worst = std::min(worst, alike(*told.live, bare, unsigned(fabric)));
    }
    if (!(worst > .95f)) std::printf("  a real character: %.3f alike at worst, %d of %zu shots beside their hole from the bones ahead\n", worst, beside, hits.size());
    CHECK(worst > .95f);
    // Drawn with a bone's scale: the boxes that sort out which triangles a shot can meet are scaled with them, for a shot at
    // the body as it stands and for one painted again.
    size = 2.5f;
    for (int i = 0; i < 40; ++i) show();
    CHECK(!p.bonePost.empty());
    // Each chunk's box holds what hangs on its bone alone, where it is drawn or stood.
    int held = 0, lost = 0;
    auto boxed = [&](PosedChunks& boxes, std::span<const DrawVertex> at, std::span<const uint8_t> drawn) {
        for (size_t c = 0; c < boxes.index.chunks.size(); ++c) {
            const auto& chunk = boxes.index.chunks[c];
            btVector3 lo, hi;
            if (!boxes.box(c, lo, hi)) continue;
            for (uint32_t i = 0; i < chunk.count * 3; ++i) {
                const uint32_t t = boxes.index.triangles[chunk.first + i / 3], n = model->indices[size_t(t) * 3 + i % 3];
                if (!drawn.empty() && !drawn[t]) continue;
                const Vertex& r = model->vertices[n];
                float own = 0;
                for (size_t j = 0; j < 4; ++j) own += r.bones[j] == chunk.bone ? r.weights[j] : 0;
                if (own < .999f) continue;
                const btVector3 q(at[n].x, at[n].y, at[n].z);
                held++;
                for (int axis = 0; axis < 3; ++axis) lost += q[axis] < lo[axis] - .01f || q[axis] > hi[axis] + .01f;
            }
        }
    };
    {
        const auto v = view(p, &o);
        PosedChunks boxes(*v.index, v.bones);
        boxed(boxes, v.surface.vertices, {});
        CHECK(held > 20 && lost == 0);
    }
    std::vector<Earlier> words;
    Options full = o;
    full.exhaustive = true;
    int same = 0, met = 0;
    for (unsigned t = 0; t < part.count / 3; ++t) {
        auto corner = [&](unsigned k) { const auto& v = p.snapshot->vertices[model->indices[part.first + t * 3 + k]]; return btVector3(v.x, v.y, v.z); };
        const btVector3 a = corner(0), b = corner(1), c = corner(2), on = (a + b + c) / 3, across = (b - a).cross(c - a);
        if (across.length() < 1e-3f) continue;
        InstanceDamage culled, all;
        const Ray shot{on + across.normalized() * 12, -across.normalized(), o.length};
        const Json r = culled.hit(p, shot, o);
        all.hit(p, shot, full);
        met += r.contains("shot");
        same += alike(culled, all, unsigned(fabric)) > .9999f;
        auto v = view(p, &o);
        v.posing = posing(p);
        Earlier alone;
        readCloth(r["cloth"], alone);
        PosedTrace trace;
        CHECK(trace.pose(v, alone, o));
        trace.reach(trace.ray, 1, false);
        const size_t some = trace.skinned;
        trace.reach(trace.ray, 1, true);
        CHECK(some > 0 && some <= trace.skinned);
        InstanceDamage again, whole;
        again.hit(p, given, o, &alone);
        whole.hit(p, given, full, &alone);
        CHECK(alike(culled, again, unsigned(fabric)) > .95f && alike(again, whole, unsigned(fabric)) > .9999f);
        words.push_back(alone);
    }
    CHECK(met > 20 && same == met);
    // And once she has moved on.
    for (int i = 0; i < 45; ++i) show();
    held = 0;
    for (const auto& word : words) {
        auto v = view(p, &o);
        v.posing = posing(p);
        PosedTrace trace;
        CHECK(trace.pose(v, word, o));
        trace.reach(trace.ray, 1, true);
        boxed(*trace.chunks, trace.stood(), trace.surface.drawnTriangles);
    }
    if (lost) std::printf("  a scaled character: %d of %d corners outside their boxes\n", lost, held);
    CHECK(held > 100 && lost == 0);
    overrideMaskApi(nullptr);
}

void testModelLetGo() {
    // The chunk index is made on a worker thread and kept beside the model, not the model by it: one nothing uses any more
    // goes, or no character shown while the holes are on would ever leave the memory.
    Body body;
    prepare(body.model);
    const std::weak_ptr<Model> gone = body.model;
    body.model.reset();
    for (int i = 0; i < 500 && !gone.expired(); ++i) std::this_thread::sleep_for(std::chrono::milliseconds(10));
    CHECK(gone.expired());
}

void testMovingBone() {
    // A cape skinned to bone 1, posed a quarter turn about z and 40 units along y from where it rests.
    auto pose = [](const btVector3& r) { return btVector3(-r.y(), r.x() + 40, r.z()); };
    Mesh m;
    m.posedGrid("cape", 40, 40, [](float s, float t) { return btVector3(10, -5 + 10 * s, -5 + 10 * t); }, [](float s, float t) { return UV{s, t}; }, pose, 1);
    Surface s = m.surface();
    ChunkIndex index = m.index();
    BoneMap posed = [](int bone, float m[12]) {
        if (bone != 1) return false;
        const float map[12] = {0, -1, 0, 0, 1, 0, 0, 40, 0, 0, 1, 0};
        std::memcpy(m, map, sizeof map);
        return true;
    };
    // The cape is drawn at y = 50 now: a shot there meets it through its posed chunks.
    const Ray atPose = ray({-1, 30, 2}, {0, 1, 0});
    HitResult h = firstHit(s, index, posed, atPose);
    CHECK(h.hit);
    CHECK((h.point - btVector3(-1, 50, 2)).length() < 1e-3f);
    CHECK(h.chunksTested > 0 && h.chunksTested * 4 < index.chunks.size());
    // Nothing is drawn where it rests.
    CHECK(!firstHit(s, index, posed, ray({0, 1, 2}, {1, 0, 0})).hit);
    // Boxes left at rest would miss it; every triangle tested finds it.
    CHECK(!firstHit(s, index, identity(), atPose).hit);
    CHECK(firstHit(s, index, identity(), atPose, true).hit);
    // And the hole lands where it was shot, in the cape's own texels.
    Masks masks{s};
    paint(s, index, posed, atPose, roundHole(), h, masks.fn());
    CHECK(masks.images.count(0) == 1);
    if (masks.images.count(0)) {
        // Rest (10, y, z) is drawn at (-y, 50, z): the point (-1, 50, 2) rests at y = 1, z = 2.
        CHECK(alphaAt(masks.images.at(0), (1 + 5) / 10.f, (2 + 5) / 10.f) == 0);
    }
}

void testSeamAndGutter() {
    // A shot at a sleeve's UV seam (angle 0, where u wraps from 1 to 0) cuts the texels on both sides of it.
    Mesh m;
    m.grid("Sleeve", 48, 12, [](float s, float t) { const float a = 2 * Pi * s; return btVector3(3 * std::cos(a), 3 * std::sin(a), -6 + 12 * t); },
           [](float s, float t) { return UV{s, t}; });
    Surface s = m.surface();
    ChunkIndex index = m.index();
    const Ray shot = ray({20, .2f, 0}, {-1, 0, 0});
    HitResult h = firstHit(s, index, identity(), shot);
    CHECK(h.hit);
    Masks masks{s};
    paint(s, index, identity(), shot, roundHole(), h, masks.fn());
    CHECK(masks.images.count(0) == 1);
    if (masks.images.count(0)) {
        const MaskImage& image = masks.images.at(0);
        CHECK(alphaAt(image, .5f / 512, .5f) == 0);
        CHECK(alphaAt(image, 1 - .5f / 512, .5f) == 0);
        CHECK(alphaAt(image, .99f, .5f) < 128);
        CHECK(alphaAt(image, .5f, .5f) == 255);
    }

    // An island that ends mid-texture: a hole across its edge also opens the gutter texel beside the edge, which
    // bilinear filtering reads there, and nothing further out.
    Mesh island;
    island.grid("skirt", 16, 16, [](float s, float t) { return btVector3(10, -8 + 16 * s, -8 + 16 * t); },
                [](float s, float t) { return UV{.2f + .4f * s, .2f + .4f * t}; });
    Surface is = island.surface();
    ChunkIndex ii = island.index();
    // The island's right edge, u = 0.6, is the cloth's y = 8: shoot it there.
    const Ray edgeShot = ray({0, 7.8f, 0}, {1, 0, 0});
    HitResult eh = firstHit(is, ii, identity(), edgeShot);
    CHECK(eh.hit);
    Masks im{is};
    paint(is, ii, identity(), edgeShot, roundHole(), eh, im.fn());
    CHECK(im.images.count(0) == 1);
    if (im.images.count(0)) {
        const MaskImage& image = im.images.at(0);
        // u = 0.6 is texel 307.2: the centres of texels up to 306 lie on the island, 307's is the gutter's.
        const size_t row = 204;              // v = 0.4, the cloth's z = 0
        auto alpha = [&](size_t x) { return image.pixels[(row * 512 + x) * 4 + 3]; };
        CHECK(image.covered[row * 512 + 306] == 1);
        CHECK(image.covered[row * 512 + 307] == 0);
        CHECK(alpha(306) == 0);
        CHECK(alpha(307) == 0);    // the gutter texel beside the edge
        CHECK(alpha(310) == 255);  // three texels out
    }
}

void testNames() {
    CHECK(tearableByDefault("Shirt", false));
    CHECK(tearableByDefault("Material12", false));
    CHECK(tearableByDefault("\xe6\x9c\x8d", false));                            // 服
    CHECK(tearableByDefault("\xe3\x82\xb9\xe3\x82\xab\xe3\x83\xbc\xe3\x83\x88", false));  // スカート
    CHECK(tearableByDefault("glasses", false));
    CHECK(tearableByDefault("hair ribbon", false));                              // an accessory on the hair
    CHECK(!tearableByDefault("skin", false));
    CHECK(!tearableByDefault("Face", false));
    CHECK(!tearableByDefault("eye_white", false));
    CHECK(!tearableByDefault("Hair_back", false));
    CHECK(!tearableByDefault("ShortHair", false) && !tearableByDefault("hair_short", false));
    CHECK(tearableByDefault("shorts", false) && tearableByDefault("Short_Pants", false));
    CHECK(!tearableByDefault("\xe9\xa1\x94", false));                            // 顔
    CHECK(!tearableByDefault("\xe9\xab\xaa", false));                            // 髪
    CHECK(!tearableByDefault("\xe8\x82\x8c", false));                            // 肌
    CHECK(!tearableByDefault("\xe7\x99\xbd\xe7\x9b\xae", false));                // 白目
    CHECK(!tearableByDefault("\xec\x96\xbc\xea\xb5\xb4", false));                // 얼굴
    CHECK(!tearableByDefault("arm skin", false));
    CHECK(!tearableByDefault("hand", false));
    CHECK(!tearableByDefault("\xe4\xbd\x93", false));                            // 体
    CHECK(tearableByDefault("\xe4\xbd\x93\xe6\x93\x8d\xe6\x9c\x8d", false));        // 体操服: clothing wins
    CHECK(tearableByDefault("armor", false));
    CHECK(tearableByDefault("necklace", false));
    // Names as imported characters have them: simplified Chinese faces, teeth and expressions stay whole; ornaments,
    // skirts, sleeves, socks, pants and head scarves tear.
    for (const char* body : {"\xe9\xa2\x9c", "\xe9\xa2\x9c""2", "\xe9\xbd\xbf", "\xe5\x8f\xa3\xe8\x88\x8c", "\xe7\x9d\xab\xe7\x9c\x89",
                             "\xe4\xbd\x93""1", "\xe5\x89\x8d\xe9\xab\xaa", "\xe9\xab\xae\xe5\xbd\xb1", "\xe5\xa4\xb4\xe5\x8f\x91",
                             "\xe8\xa1\xa8\xe6\x83\x85", "\xe7\x9a\xae\xe8\x82\xa4""1", "\xe8\x84\xb8", "\xe7\x9c\xbc\xe7\x99\xbd"})
        CHECK(!tearableByDefault(body, false));  // 颜 颜2 齿 口舌 睫眉 体1 前髪 髮影 头发 表情 皮肤1 脸 眼白
    for (const char* cloth : {"\xe5\xa4\xb4\xe9\xa5\xb0", "\xe8\xa2\x9c", "\xe8\xa3\xa4", "\xe8\xa3\x99\xe5\x86\x85""1", "\xe8\xa2\x96\xe5\xad\x90",
                              "\xe8\x84\x96\xe9\xa5\xb0", "\xe5\x8f\x91\xe9\xa5\xb0", "\xe5\xa4\xb4\xe5\xb7\xbe", "\xe8\xa1\xa3""2", "\xe9\x9e\x8b\xe5\xad\x90"})
        CHECK(tearableByDefault(cloth, false));  // 头饰 袜 裤 裙内1 袖子 脖饰 发饰 头巾 衣2 鞋子
    // With words of both, the last one names the part: nails, skin and faces of characters whose every part carries an
    // outfit's name stay whole; what is worn on a head, a hand or an ear tears.
    for (const char* whole : {"Cloth1-BodySkin", "Rin_Swimsuit_C_Face01_A__face", "Rin_Swimsuit_C_Pupil01_A__eye", "Rin_Swimsuit_C_Hair01_B__hair", "FingerNails", "Cloth_FingerNails",
                              "BodySkin(Shoes)", "ToeNails(NoShoes/Hide)", "Feet(Shoes)", "(Face)", "hair_fringe", "MI_Bangs", "IrisRing01", "Emotions2", "Shy", "Tears", "torso",
                              "\xe6\x8c\x87\xe7\x94\xb2", "\xe8\xb6\xbe\xe7\x94\xb2", "\xe6\x89\x8b\xe6\x8c\x87\xe7\x94\xb2", "\xe6\xb3\xb3\xe8\xa3\x85\xe9\xa2\x9c", "\xe9\x9d\xa2""2+", "\xe9\xa1\x8f", "\xe9\xbd\x92", "\xe8\xba\xab\xe9\xab\x94",
                              "\xe5\x90\x8e\xe8\x84\x91\xe5\x8b\xba", "\xe5\x88\x98\xe6\xb5\xb7", "\xe6\xb6\x99", "\xe8\x82\x8c\xef\xbc\x88\xe9\x9d\xb4\xef\xbc\x89", "\xe8\xa3\x99\xe5\xad\x90\xe8\x82\x8c", "\xe7\x9e\xb3\xe7\x8e\xaf"})
        CHECK(!tearableByDefault(whole, false));  // 指甲 趾甲 手指甲 泳装颜 面2+ 顏 齒 身體 后脑勺 刘海 涙 肌（靴） 裙子肌 瞳环
    for (const char* cloth : {"HairBand", "Hair_Clip", "FaceMask", "eyepatch", "Leg Ring", "ArmBand", "Body_Belt", "Body01_cloth", "hand armor", "Down_Hairpin", "NeckChain", "CatEars", "Weapon(Leg/Hide)", "Dress(Skin)",
                              "\xe6\x89\x8b\xe5\xa5\x97", "\xe8\x80\xb3\xe7\x8e\xaf", "\xe8\x85\xbf\xe7\x8e\xaf", "\xe6\x89\x8b\xe7\x94\xb2", "\xe5\x8f\x91\xe5\xb8\xa6", "\xe7\x9c\xbc\xe7\xbd\xa9", "\xe9\x9d\xa2\xe5\x85\xb7", "\xe8\xa2\x96\xe5\x8f\xa3",
                              "\xe6\x89\x8b\xe8\x87\x82\xe9\x87\x91\xe5\xb1\x9e", "\xe8\xa1\xa3\xe6\x9c\x8d\xe5\x8f\x91\xe5\x85\x89", "\xe5\x8f\x91\xe5\x85\x89", "\xe8\xa3\x99\xe9\x9d\xa2"})
        CHECK(tearableByDefault(cloth, false));  // 手套 耳环 腿环 手甲 发带 眼罩 面具 袖口 手臂金属 衣服发光 发光 裙面
    // A part named for the body that the hair and clothing physics moves is cloth; hair stays hair.
    CHECK(tearableByDefault("body2", true));
    CHECK(!tearableByDefault("hair", true));
    CHECK(!tearableByDefault("face", true));
    // A character's parts are asked once, with what moves them.
    Model m;
    m.bones.resize(1);
    for (const char* name : {"shirt", "face"}) { Material part; part.name = name; m.materials.push_back(part); }
    InstanceView v;
    v.clothing = {1, 0};
    v.surface.parts = {{0, 0}, {0, 0}};
    setTearable(v, Options{});
    CHECK(v.surface.tearableParts == std::vector<uint8_t>({1, 0}));
}
} // namespace

int main(int argc, char** argv) {
    try {
        if (argc < 2) throw std::runtime_error("usage: mmdhl_damage_tests <native-chain.pmx>");
        testPlane();
        testSleeve();
        testMirrored();
        testUnusedMaskReleased();
        testRefusedMask();
        testRevisionsNeverReturn();
        testModelLetGo();
        testRebuild();
        testStampsOverlap();
        testForgottenShots();
        testFineTexture();
        testRepeatedTexture();
    testRaggedEdge();
        testEarlierPose();
        testMovingBone();
        testSeamAndGutter();
        testNames();
        testRealCharacter(argv[1]);
    } catch (const std::exception& e) {
        std::printf("FAIL: exception %s\n", e.what());
        ++failures;
    }
    std::printf("%lld checks, %d failed\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
