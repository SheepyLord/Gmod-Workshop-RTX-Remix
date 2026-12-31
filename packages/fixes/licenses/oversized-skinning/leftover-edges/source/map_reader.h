// A reader of Source engine maps (VBSP versions 19 to 21) for the RTX fixes' NikNaks fallback (ADR 0388).
// Written from Valve's published BSP format (the Source SDK's public/bspfile.h and gamebspfile.h describe the
// same records); it shares no code with NikNaks. It reads the map through a callback, never a path, checks every
// count, offset and index against the bytes it has, and throws rtxmap::Error on anything it cannot trust. What a map's
// compiler leaves behind unused does not cost the map: `edges` and `surfedges` below (ADR 0512).
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace rtxmap {

struct Error : std::runtime_error {
    using std::runtime_error::runtime_error;
};

struct Vec3 {
    float x = 0, y = 0, z = 0;
};

// A view of bytes (the module is C++17: no std::span).
struct Bytes {
    const std::uint8_t* data = nullptr;
    std::size_t size = 0;
    Bytes() = default;
    Bytes(const std::uint8_t* d, std::size_t n) : data(d), size(n) {}
    Bytes(const std::vector<std::uint8_t>& v) : data(v.data()), size(v.size()) {}
    bool empty() const { return size == 0; }
};

// Fills `out` with the map file's bytes at `offset`, or throws.
using ReadAt = std::function<void(std::uint64_t offset, std::uint8_t* out, std::size_t length)>;
// Decodes one LZMA lump as Valve stores it ("LZMA", actual size, packed size, 5 property bytes, then the packed
// stream) into `out`, which has the actual size. Returns false when it cannot. May be empty: compressed lumps
// are then refused.
using Inflate = std::function<bool(Bytes lump, std::uint8_t* out, std::size_t outSize)>;

constexpr std::size_t kHeaderBytes = 1036;
constexpr std::size_t kMaxLoadedBytes = 256u * 1024 * 1024; // the lumps read and inflated, together

struct Plane {
    Vec3 normal;
    float dist = 0;
    int type = 0;
};
struct TexInfo {
    float textureVecs[2][4]{};
    float lightmapVecs[2][4]{};
    int flags = 0;
    int texdata = -1;
};
struct TexData {
    Vec3 reflectivity;
    int nameId = -1;
    int width = 0, height = 0, viewWidth = 0, viewHeight = 0;
};
struct Node {
    int planenum = 0;
    int children[2]{};
    std::int16_t mins[3]{}, maxs[3]{};
    unsigned firstface = 0, numfaces = 0;
    int area = 0;
};
struct Face {
    unsigned planenum = 0;
    unsigned side = 0, onNode = 0;
    int firstedge = 0, numedges = 0;
    int texinfo = -1, dispinfo = -1, surfaceFogVolumeID = -1;
    std::uint8_t styles[4]{};
    int lightofs = -1;
    float area = 0;
    int lightmapMins[2]{}, lightmapSize[2]{};
    int origFace = -1;
    unsigned numPrims = 0, firstPrimID = 0;
    std::uint32_t smoothingGroups = 0;
};
struct Leaf {
    int contents = 0;
    int cluster = -1;
    int area = 0;
    int flags = 0;
    std::int16_t mins[3]{}, maxs[3]{};
    unsigned firstleafface = 0, numleaffaces = 0;
    unsigned firstleafbrush = 0, numleafbrushes = 0;
    int leafWaterDataID = -1;
};
struct Model {
    Vec3 mins, maxs, origin;
    int headnode = 0, firstface = 0, numfaces = 0;
};
struct Brush {
    int firstside = 0, numsides = 0, contents = 0;
};
struct BrushSide {
    unsigned planenum = 0;
    int texinfo = -1, dispinfo = -1, bevel = 0;
};
struct DispInfo {
    Vec3 startPosition;
    int dispVertStart = 0, dispTriStart = 0, power = 0, minTess = 0;
    float smoothingAngle = 0;
    int contents = 0;
    unsigned mapFace = 0;
    int lightmapAlphaStart = 0, lightmapSamplePositionStart = 0;
    std::uint32_t allowedVerts[10]{};
};
struct DispVert {
    Vec3 vec;
    float dist = 0, alpha = 0;
};
struct WorldLight {
    Vec3 origin, intensity, normal;
    int cluster = -1, type = 0, style = 0;
    float stopdot = 0, stopdot2 = 0, exponent = 0, radius = 0;
    float constantAttn = 0, linearAttn = 0, quadraticAttn = 0;
    int flags = 0, texinfo = -1, owner = 0;
};
struct StaticProp {
    Vec3 origin, angles;
    unsigned propType = 0, firstLeaf = 0, leafCount = 0;
    unsigned solid = 0, flags = 0;
    int skin = 0;
    float fadeMinDist = 0, fadeMaxDist = 0;
    Vec3 lightingOrigin;
    float forcedFadeScale = 1;
    unsigned minDXLevel = 0, maxDXLevel = 0;
    unsigned minCPULevel = 0, maxCPULevel = 0, minGPULevel = 0, maxGPULevel = 0;
    std::uint8_t diffuseModulation[4]{255, 255, 255, 255};
    unsigned disableX360 = 0;
    std::uint32_t flagsEx = 0;
    float uniformScale = 1;
    unsigned lightmapResX = 0, lightmapResY = 0;
};
// Which lumps a reading takes: all the fallback needs, or only those that say where a place is (planes, nodes, leafs,
// areas and entities), or only the names of what the map is made of (texture names, entities, static prop models: ADR
// 0671, read on a worker thread while the map loads).
enum class Parts { All, Places, Names };
struct Entity {
    // Key/value pairs in file order; a key may repeat (outputs).
    std::vector<std::pair<std::string, std::string>> keys;
    // The value of the first pair with `key` (case-insensitive), or nullptr.
    const std::string* find(std::string_view key) const;
};

class Map {
public:
    // Reads the header and the lumps the fallback needs (the lumps it does not need are never read).
    static Map read(std::uint64_t fileSize, const ReadAt& readAt, const Inflate& inflate, Parts parts = Parts::All);

    int version = 0;
    int revision = 0;

    std::vector<Plane> planes;
    std::vector<TexData> texdata;
    std::vector<Vec3> vertexes;
    std::vector<Node> nodes;
    std::vector<TexInfo> texinfo;
    std::vector<Face> faces;
    std::vector<Leaf> leafs;
    // As stored, not checked: an edge may name a vertex, and a surfedge an edge, that the map does not have. Read a
    // face's through faceVertices().
    std::vector<std::array<unsigned, 2>> edges;
    std::vector<int> surfedges;
    std::vector<Model> models;
    std::vector<WorldLight> worldLights, worldLightsHDR;
    std::vector<unsigned> leafFaces, leafBrushes;
    std::vector<Brush> brushes;
    std::vector<BrushSide> brushSides;
    std::vector<DispInfo> dispInfos;
    std::vector<DispVert> dispVerts;
    std::vector<std::uint16_t> dispTris;
    std::vector<std::string> textureNames; // the texdata string table, in table order
    std::vector<Entity> entities;
    std::vector<int> areaPortals; // per area: the area portals that lead out of it (Parts::Places only)
    std::vector<std::string> staticPropModels;
    std::vector<unsigned> staticPropLeafs;
    std::vector<StaticProp> staticProps;
    int staticPropVersion = 0;
    int numClusters = 0;
    std::vector<std::array<std::uint32_t, 2>> visOffsets; // per cluster: PVS and PAS offsets into `visData`
    std::vector<std::uint8_t> visData;                    // the visibility lump as stored

    // The texture name of texinfo `index` (empty when it has none).
    std::string_view texinfoTexture(int index) const;
    // A face's corners in winding order, from its surfedges; none when one of them is no edge of the map or its edge
    // names no vertex.
    std::vector<Vec3> faceVertices(std::size_t face) const;
    // The leaf that holds `point`, walking down from `node` (0: the world's head node).
    int leafAt(const Vec3& point, int node = 0) const;
    // The contents at `point`: its leaf's contents, with those of every brush of that leaf that holds the point.
    int contentsAt(const Vec3& point) const;
    // Every leaf a box touches, walking down from `node`, each once, in tree order.
    std::vector<int> leafsInBox(const Vec3& mins, const Vec3& maxs, int node = 0) const;
    // The clusters `cluster` can see (the PVS, `pas` false) or hear (the PAS), one bit per cluster; empty when the
    // map has no visibility data or `cluster` is outside it.
    std::vector<std::uint8_t> visibleClusters(int cluster, bool pas = false) const;
    // A displacement's grid of positions, (2^power + 1)^2 in rows, and the triangles' indices into it.
    struct DispSurface {
        int side = 0;
        std::vector<Vec3> positions;
        std::vector<Vec3> normals; // per vertex: the mean of the normals of the triangles that share it
        std::vector<float> alphas;
        std::vector<std::array<unsigned, 3>> triangles;
    };
    DispSurface displacement(std::size_t dispinfo) const;
    // For each leaf, the faces of the displacements whose base face's box touches it. The map's leaf face lists
    // never hold displacement faces; this is how a leaf's displacements are found.
    std::vector<std::vector<unsigned>> displacementLeafs() const;
    // True when a leaf the box touches is solid outside any cluster: outside the map or inside its solid.
    bool boxOutside(const Vec3& mins, const Vec3& maxs) const;
    // The box of the world model's faces that are not sky, leaving out faces whose corners all lie in the box
    // [skipMins, skipMaxs] when `skip` is set (the 3D sky box): what vbsp writes as worldspawn's world_mins and
    // world_maxs. False when no face counts.
    bool worldFaceBounds(Vec3& mins, Vec3& maxs, bool skip, const Vec3& skipMins, const Vec3& skipMaxs) const;
};

// Parses the entity lump's text into entities. Throws on text it cannot parse.
std::vector<Entity> parseEntities(std::string_view text);

// A compiled model's boxes from its header (studiohdr_t): the hull and the view box, in model space.
struct ModelBoxes {
    Vec3 hullMin, hullMax, viewMin, viewMax;
};
ModelBoxes modelBoxes(Bytes mdl);

} // namespace rtxmap
