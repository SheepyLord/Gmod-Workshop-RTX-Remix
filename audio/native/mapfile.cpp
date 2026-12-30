#include "mapfile.h"

#include "LzmaDec.h"

#include <algorithm>
#include <array>
#include <bit>
#include <cstdlib>
#include <cstring>

namespace nl::audio {
namespace {

using View = std::span<const std::uint8_t>;
constexpr std::size_t kHeader = 1036, kMostHeld = 256u << 20, kMostLump = 128u << 20;
constexpr unsigned kPlanes = 1, kTexData = 2, kVertices = 3, kNodes = 5, kTexInfo = 6, kFaces = 7, kLeaves = 10, kEdges = 12, kSurfEdges = 13, kModels = 14,
                   kLeafBrushes = 17, kBrushes = 18, kSides = 19, kDisplacements = 26, kDispVertices = 33, kGame = 35, kNameData = 43, kNameTable = 44,
                   kDispTriangles = 48;
constexpr std::array<unsigned, 18> kWhole{kPlanes, kTexData, kVertices, kNodes, kTexInfo, kFaces, kLeaves, kEdges, kSurfEdges, kModels, kLeafBrushes,
                                          kBrushes, kSides, kDisplacements, kDispVertices, kNameData, kNameTable, kDispTriangles};
constexpr std::size_t kGameStart = 4096;                      // its directory lies in here
constexpr std::uint32_t kProps = 0x73707270, kLzma = 0x414d5a4c;
constexpr unsigned kSolid = 0x1, kWindow = 0x2, kMoveable = 0x4000, kLiquid = 0x30;
constexpr unsigned kSkyFlags = 0x4 | 0x2, kUnseen = 0x80 | 0x100 | 0x200 | 0x40;

void need(bool ok, const char* text) {
  if (!ok) throw MapError(text);
}
View part(View b, std::size_t at, std::size_t n) {
  need(at <= b.size() && n <= b.size() - at, "map range outside its lump");
  return b.subspan(at, n);
}
std::uint32_t u32(View b, std::size_t at) {
  std::uint32_t v;
  std::memcpy(&v, part(b, at, 4).data(), 4);
  return v;
}
std::int32_t i32(View b, std::size_t at) { return static_cast<std::int32_t>(u32(b, at)); }
unsigned u16(View b, std::size_t at) {
  std::uint16_t v;
  std::memcpy(&v, part(b, at, 2).data(), 2);
  return v;
}
float f32(View b, std::size_t at) { return std::bit_cast<float>(u32(b, at)); }
V3 vec(View b, std::size_t at) { return {f32(b, at), f32(b, at + 4), f32(b, at + 8)}; }
bool sound(V3 p) { return p.finite() && std::abs(p.x) < 131072 && std::abs(p.y) < 131072 && std::abs(p.z) < 131072; }

void* take(ISzAllocPtr, std::size_t n) { return std::malloc(n); }
void give(ISzAllocPtr, void* p) { std::free(p); }

// Valve's small header (the mark, both sizes, five bytes of properties), then a raw LZMA stream.
std::vector<std::uint8_t> expand(View b, std::size_t expected) {
  need(b.size() >= 17 && u32(b, 0) == kLzma, "map lump packed in an unknown way");
  const std::size_t size = u32(b, 4), packed = u32(b, 8);
  need(size > 0 && size <= kMostLump && (!expected || expected == size) && packed <= b.size() - 17, "map lump sizes");
  std::vector<std::uint8_t> out(size);
  const ISzAlloc memory{take, give};
  SizeT to = size, from = packed;
  ELzmaStatus status = LZMA_STATUS_NOT_SPECIFIED;
  const auto result = LzmaDecode(out.data(), &to, b.data() + 17, &from, b.data() + 12, 5, LZMA_FINISH_END, &status, &memory);
  need(result == SZ_OK && to == size, "map lump damaged");
  return out;
}

struct GameLump {
  std::size_t offset, length;
  unsigned version;
  bool packed;
};
std::vector<GameLump> prop_lumps(View directory) {
  std::vector<GameLump> out;
  if (directory.size() < 4) return out;
  const auto count = u32(directory, 0);
  need(count <= 128, "map game lumps");
  for (std::size_t i = 0; i < count; ++i) {
    const auto at = 4 + i * 16;
    if (u32(directory, at) == kProps) out.push_back({u32(directory, at + 8), u32(directory, at + 12), u16(directory, at + 6), (u16(directory, at + 4) & 1) != 0});
  }
  return out;
}

bool tool(std::string_view texture) { return texture.starts_with("tools/"); }

}  // namespace

MapFile::MapFile(std::size_t size) : size_(size) { need(size >= kHeader && size <= 0xffffffffu, "map file size"); }

std::vector<MapFile::Range> MapFile::needs() {
  std::vector<Range> out;
  const auto ask = [&](std::size_t offset, std::size_t length) {
    if (!length) return;
    need(offset <= size_ && length <= size_ - offset, "map lump outside the file");
    held_ += length;
    need(held_ <= kMostHeld, "map geometry over 256 MiB");
    out.push_back({offset, length});
  };
  if (phase_ == 0) {
    phase_ = 1;
    ask(0, kHeader);
    return out;
  }
  if (phase_ == 1) {
    phase_ = 2;
    const auto head = gather(0, kHeader);
    need(u32(head, 0) == 0x50534256, "not a compiled map");
    const auto version = u32(head, 4);
    need(version >= 19 && version <= 21, "map version");
    // (Left 4 Dead 2 writes the version of a lump before its place)
    const bool turned = version == 21 && u32(head, 8) < kHeader && u32(head, 12) >= kHeader;
    for (std::size_t i = 0; i < 64; ++i) {
      const auto at = 8 + i * 16;
      lumps_[i] = {u32(head, at + (turned ? 4 : 0)), u32(head, at + (turned ? 8 : 4)), u32(head, at + 12), u32(head, at + (turned ? 0 : 8))};
    }
    for (const unsigned i : kWhole) ask(lumps_[i].offset, lumps_[i].length);
    ask(lumps_[kGame].offset, lumps_[kGame].expanded ? lumps_[kGame].length : std::min(lumps_[kGame].length, kGameStart));
  } else if (phase_ == 2) {
    phase_ = 3;
    const Lump& game = lumps_[kGame];
    if (!game.length) return out;
    const auto directory = game.expanded ? expand(gather(game.offset, game.length), game.expanded) : gather(game.offset, std::min(game.length, kGameStart));
    for (const GameLump& g : prop_lumps(directory)) {
      std::size_t length = g.length;
      if (g.packed) {
        // (the length is the unpacked one with some tools: the packed one is in the first bytes, which lie before the next lump)
        need(g.offset <= size_, "map lump outside the file");
        length = std::min(length + 17, size_ - g.offset);
      }
      ask(g.offset, length);
    }
  }
  std::ranges::sort(out, {}, &Range::offset);
  return out;
}

void MapFile::feed(std::size_t offset, std::span<const std::uint8_t> bytes) { pieces_[offset].assign(bytes.begin(), bytes.end()); }

MapFile::Bytes MapFile::gather(std::size_t offset, std::size_t length) const {
  Bytes out;
  out.reserve(length);
  // Pieces may be smaller than what was asked for, and two questions may overlap.
  while (out.size() < length) {
    const auto at = offset + out.size();
    auto it = pieces_.upper_bound(at);
    need(it != pieces_.begin(), "a part of the map was not read");
    --it;
    // (the piece that begins nearest before this place, or an earlier and longer one)
    while (it->first + it->second.size() <= at) {
      need(it != pieces_.begin(), "a part of the map was not read");
      --it;
    }
    const auto skip = at - it->first;
    const auto n = std::min(length - out.size(), it->second.size() - skip);
    out.insert(out.end(), it->second.begin() + static_cast<std::ptrdiff_t>(skip), it->second.begin() + static_cast<std::ptrdiff_t>(skip + n));
  }
  return out;
}
MapFile::Bytes MapFile::lump(unsigned index) const {
  const Lump& l = lumps_[index];
  if (!l.length) return {};
  auto bytes = gather(l.offset, l.length);
  return l.expanded ? expand(bytes, l.expanded) : bytes;
}

MapGeometry MapFile::read(const std::stop_token& stop) const {
  const auto alive = [&] { need(!stop.stop_requested(), "stopped"); };
  MapGeometry out;
  const auto planes = lump(kPlanes), texdata = lump(kTexData), texinfo = lump(kTexInfo), names = lump(kNameData), table = lump(kNameTable);
  const auto brushes = lump(kBrushes), sides = lump(kSides), nodes = lump(kNodes), leaves = lump(kLeaves), refs = lump(kLeafBrushes), models = lump(kModels);
  alive();

  const std::size_t textures = texdata.size() / 32;
  need(textures <= 65536, "map textures");
  for (std::size_t i = 0; i < textures; ++i) {
    const auto id = u32(texdata, i * 32 + 12);
    std::string name;
    if (id < table.size() / 4) {
      const std::size_t at = u32(table, std::size_t(id) * 4);
      if (at < names.size()) {
        const auto* const text = reinterpret_cast<const char*>(names.data()) + at;
        name.assign(text, strnlen(text, std::min<std::size_t>(names.size() - at, 256)));
        std::ranges::transform(name, name.begin(), [](char c) { return c == '\\' ? '/' : c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; });
      }
    }
    out.textures.push_back(std::move(name));
  }
  struct Look {
    int texture = -1;
    bool sky = false;
  };
  const auto look = [&](int info) -> Look {
    if (info < 0 || std::size_t(info) >= texinfo.size() / 72) return {};
    const auto flags = u32(texinfo, std::size_t(info) * 72 + 64);
    const auto data = i32(texinfo, std::size_t(info) * 72 + 68);
    if (data < 0 || std::size_t(data) >= out.textures.size()) return {};
    const auto& name = out.textures[std::size_t(data)];
    if ((flags & kSkyFlags) || name.starts_with("tools/toolsskybox")) return {data, true};
    if ((flags & kUnseen) || tool(name)) return {};
    return {data, false};
  };

  const std::size_t plane_count = planes.size() / 20, side_count = sides.size() / 8, brush_count = brushes.size() / 12, node_count = nodes.size() / 32;
  const std::size_t leaf_size = lumps_[kLeaves].version == 0 ? 56 : 32, leaf_count = leaves.size() / leaf_size, ref_count = refs.size() / 2;
  const std::size_t model_count = models.size() / 48;
  need(model_count > 0, "map without a world");

  // ---- brushes, by the model whose leaves name them
  std::vector<std::uint8_t> used(brush_count);
  std::size_t visits = 0;
  out.models.resize(std::min<std::size_t>(model_count, 4096));
  for (std::size_t m = 0; m < out.models.size(); ++m) {
    if (m % 64 == 0) alive();
    std::vector<int> stack{i32(models, m * 48 + 36)};
    std::vector<unsigned> mine;
    std::size_t steps = 0;
    while (!stack.empty()) {
      const int node = stack.back();
      stack.pop_back();
      need(++steps <= node_count * 2 + leaf_count + 2, "map tree");
      if (node >= 0) {
        need(std::size_t(node) < node_count, "map tree");
        stack.push_back(i32(nodes, std::size_t(node) * 32 + 4));
        stack.push_back(i32(nodes, std::size_t(node) * 32 + 8));
        continue;
      }
      const auto leaf = static_cast<std::size_t>(-std::int64_t(node) - 1);
      need(leaf < leaf_count, "map leaf");
      const std::size_t first = u16(leaves, leaf * leaf_size + 24), count = u16(leaves, leaf * leaf_size + 26);
      visits += count;
      need(first + count <= ref_count && visits <= 8u << 20, "map leaf brushes");
      for (std::size_t i = 0; i < count; ++i) {
        const auto brush = u16(refs, (first + i) * 2);
        if (brush < brush_count && used[brush] != 1) used[brush] = 1, mine.push_back(brush);
      }
    }
    for (const unsigned b : mine) {
      used[b] = 2;  // (a brush belongs to one model; the mark only keeps this walk from taking it twice)
      const auto contents = u32(brushes, std::size_t(b) * 12 + 8);
      const bool water = (contents & kLiquid) && !(contents & (kSolid | kWindow | kMoveable));
      // Clips, grates (sound goes through them), ladders and triggers are none of ours.
      if (!water && !(contents & (kSolid | kWindow | kMoveable))) continue;
      const std::size_t first = u32(brushes, std::size_t(b) * 12), count = u32(brushes, std::size_t(b) * 12 + 4);
      if (first > side_count || count > side_count - first || count < 4 || count > 128) {
        ++out.skipped;
        continue;
      }
      MapBrush brush{static_cast<std::uint32_t>(out.sides.size()), 0, water};
      bool good = true, unseen = true, invisible = false;
      for (std::size_t s = 0; s < count && good; ++s) {
        const auto at = (first + s) * 8;
        const std::size_t plane = u16(sides, at);
        good = plane < plane_count;
        if (!good) break;
        MapSide side;
        side.n = vec(planes, plane * 20);
        side.d = f32(planes, plane * 20 + 12);
        const float length = side.n.length();
        good = length > .99f && length < 1.01f && std::isfinite(side.d) && std::abs(side.d) < 262144;
        const auto info = static_cast<std::int16_t>(u16(sides, at + 2));
        const Look l = look(info);
        side.texture = l.texture;
        side.sky = l.sky;
        unseen = unseen && l.texture < 0;
        if (l.texture < 0 && info >= 0 && std::size_t(info) < texinfo.size() / 72) {
          const auto data = i32(texinfo, std::size_t(info) * 72 + 68);
          if (data >= 0 && std::size_t(data) < out.textures.size()) {
            const auto& name = out.textures[std::size_t(data)];
            invisible = invisible || name.starts_with("tools/toolsinvisible") || name.starts_with("tools/toolsclip") || name.starts_with("tools/toolsplayerclip") ||
                        name.starts_with("tools/toolstrigger") || name.starts_with("tools/toolsblock");
          }
        }
        out.sides.push_back(side);
      }
      if (!good || (unseen && invisible)) {
        // An invisible wall stops players, not sound.
        if (!good) ++out.skipped;
        out.sides.resize(brush.first);
        continue;
      }
      brush.count = static_cast<std::uint32_t>(out.sides.size()) - brush.first;
      out.models[m].push_back(brush);
    }
  }
  alive();

  // ---- terrain: at most 128 triangles a patch, however fine it is
  const auto infos = lump(kDisplacements), points = lump(kDispVertices), faces = lump(kFaces), edges = lump(kEdges), turns = lump(kSurfEdges),
             corners = lump(kVertices), tags = lump(kDispTriangles);
  const std::size_t face_count = faces.size() / 56;
  for (std::size_t i = 0; i < infos.size() / 176; ++i) {
    if (i % 64 == 0) alive();
    const auto at = i * 176;
    if (!(u32(infos, at + 32) & (kSolid | kWindow | kMoveable))) continue;
    const std::size_t face = u16(infos, at + 36), power = u32(infos, at + 20), start = u32(infos, at + 12), tag = u32(infos, at + 16);
    if (power < 2 || power > 4 || face >= face_count || u16(faces, face * 56 + 8) != 4) {
      ++out.skipped;
      continue;
    }
    const std::size_t side = (std::size_t(1) << power) + 1, first = u32(faces, face * 56 + 4);
    if (start + side * side > points.size() / 20 || first + 4 > turns.size() / 4) {
      ++out.skipped;
      continue;
    }
    std::array<V3, 4> quad;
    bool good = true;
    for (std::size_t q = 0; q < 4 && good; ++q) {
      const auto e = i32(turns, (first + q) * 4);
      const auto edge = static_cast<std::size_t>(e < 0 ? -std::int64_t(e) : e);
      good = edge < edges.size() / 4;
      if (!good) break;
      const std::size_t v = u16(edges, edge * 4 + (e < 0 ? 2 : 0));
      good = v < corners.size() / 12;
      if (good) quad[q] = vec(corners, v * 12), good = sound(quad[q]);
    }
    if (!good) {
      ++out.skipped;
      continue;
    }
    const V3 origin = vec(infos, at);
    std::size_t near = 0;
    for (std::size_t q = 1; q < 4; ++q)
      if ((quad[q] - origin).length() < (quad[near] - origin).length()) near = q;
    std::vector<V3> grid(side * side);
    for (std::size_t y = 0; y < side; ++y)
      for (std::size_t x = 0; x < side; ++x) {
        const float u = float(x) / float(side - 1), v = float(y) / float(side - 1);
        const V3 base = quad[near] * ((1 - u) * (1 - v)) + quad[(near + 3) % 4] * (u * (1 - v)) + quad[(near + 2) % 4] * (u * v) + quad[(near + 1) % 4] * ((1 - u) * v);
        const auto p = (start + y * side + x) * 20;
        grid[y * side + x] = base + vec(points, p) * f32(points, p + 12);
        good = good && sound(grid[y * side + x]);
      }
    if (!good) {
      ++out.skipped;
      continue;
    }
    const int texture = look(static_cast<std::int16_t>(u16(faces, face * 56 + 10))).texture;
    const std::size_t step = power == 4 ? 2 : 1;
    for (std::size_t y = 0; y + step < side; y += step)
      for (std::size_t x = 0; x + step < side; x += step) {
        // A hole cut into the terrain is one in the coarse picture too if all of it is cut out.
        bool hole = tag + (side - 1) * (side - 1) * 2 <= tags.size() / 2;
        for (std::size_t v = y; v < y + step && hole; ++v)
          for (std::size_t u = x; u < x + step && hole; ++u) {
            const auto t = (tag + (v * (side - 1) + u) * 2) * 2;
            hole = (u16(tags, t) & (1u << 5)) && (u16(tags, t + 2) & (1u << 5));
          }
        if (hole) continue;
        const V3 a = grid[y * side + x], b = grid[y * side + x + step], c = grid[(y + step) * side + x], d = grid[(y + step) * side + x + step];
        if (((x + y) / step) & 1) {
          out.triangles.push_back({a, c, b, texture});
          out.triangles.push_back({b, c, d, texture});
        } else {
          out.triangles.push_back({a, c, d, texture});
          out.triangles.push_back({a, d, b, texture});
        }
      }
    need(out.triangles.size() <= 1000000, "map terrain");
  }
  alive();

  // ---- props that stand in the map
  const Lump& game = lumps_[kGame];
  if (game.length) {
    const auto directory = game.expanded ? expand(gather(game.offset, game.length), game.expanded) : gather(game.offset, std::min(game.length, kGameStart));
    for (const GameLump& g : prop_lumps(directory)) {
      Bytes data;
      if (g.packed) {
        const auto length = std::min(g.length + 17, size_ - g.offset);
        data = expand(gather(g.offset, length), 0);
      } else data = gather(g.offset, g.length);
      const std::size_t kinds = u32(data, 0);
      need(kinds <= 8192, "map prop models");
      const auto base = static_cast<int>(out.prop_models.size());
      for (std::size_t k = 0; k < kinds; ++k) {
        const auto* const text = reinterpret_cast<const char*>(part(data, 4 + k * 128, 128).data());
        std::string name(text, strnlen(text, 128));
        std::ranges::transform(name, name.begin(), [](char c) { return c == '\\' ? '/' : c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; });
        if (!name.starts_with("models/") || !name.ends_with(".mdl") || name.find("..") != name.npos || name.find(':') != name.npos) name.clear();
        out.prop_models.push_back(std::move(name));
      }
      std::size_t at = 4 + kinds * 128;
      at += 4 + std::size_t(u32(data, at)) * 2;
      const std::size_t count = u32(data, at);
      at += 4;
      need(count <= 65536 && at <= data.size(), "map props");
      if (!count) continue;
      const std::size_t stride = (data.size() - at) / count;
      need(stride >= 56 && stride <= 128, "map prop records");
      for (std::size_t p = 0; p < count; ++p) {
        const auto r = at + p * stride;
        MapProp prop{base + static_cast<int>(u16(data, r + 24)), vec(data, r), vec(data, r + 12), 1};
        const auto solid = part(data, r + 30, 1)[0];
        if (g.version == 11 && stride >= 80) prop.scale = f32(data, r + 76);
        if (!solid) continue;
        if (std::size_t(prop.model) >= out.prop_models.size() || out.prop_models[std::size_t(prop.model)].empty() || !sound(prop.origin) || !prop.angles.finite() ||
            !(prop.scale > 0 && prop.scale <= 64)) {
          ++out.skipped;
          continue;
        }
        out.props.push_back(prop);
      }
    }
  }
  return out;
}

}  // namespace nl::audio
