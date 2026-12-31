// Packs DDS textures into a .usdz archive that the RTX runtime reads (ADR 0750, runtime patch 0265: rtx_usdz_archive.h).
//
//   texpack pack <list> <archive> [--jobs N]    each line of the list: <name in the archive> TAB <path of the DDS file>
//   texpack verify <archive> <list>             unpacks every texture as any zip program would and compares it with its file
//   texpack unpack <archive> <folder>           gives the DDS files back
//
// An archive is a zip file with members of method 93 (Zstandard), which other programs unpack too. A member's data is a run of
// Zstandard frames: the DDS header; frames of at most 4 MiB for each level of 64 KiB or more; one frame for all smaller levels.
// The directory entry has an extra field "NL" with the frames' sizes, the header, the smallest levels and the file's SHA-256, so
// the renderer makes a texture without reading its data and unpacks a level alone. The same files give the same bytes.
//
// Output: one line of JSON. Exit: 0 done; 1 something does not come back, or cannot be written; 2 wrong arguments or input.

#include <windows.h>

#include <bcrypt.h>
#include <zstd.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <stdexcept>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#pragma comment(lib, "bcrypt.lib")

namespace {
namespace fs = std::filesystem;
using Bytes = std::vector<std::uint8_t>;

constexpr int kLevel = 19;  // Level 22 makes these textures 0.01 % smaller.
constexpr std::size_t kMaxFrame = std::size_t{4} << 20;
constexpr std::size_t kSmallLevel = std::size_t{64} << 10;
constexpr std::size_t kSmallestLevels = 5;  // What the renderer uploads first of every texture (kMipLevelsToCache)
constexpr std::size_t kMaxTail = 4096;
constexpr std::uint16_t kZstandard = 93;
constexpr std::uint16_t kInfoId = 0x4C4E;  // "NL"
constexpr std::uint16_t kPadId = 0x1986;   // as USD's own writer pads

struct Error : std::runtime_error {
  using std::runtime_error::runtime_error;
};

// ---- small things ----
template <typename T>
void put(Bytes& out, T value) {
  for (std::size_t i = 0; i < sizeof(T); ++i) out.push_back(static_cast<std::uint8_t>(static_cast<std::uint64_t>(value) >> (8 * i)));
}
template <typename T>
T get(const std::uint8_t* p) {
  std::uint64_t value = 0;
  for (std::size_t i = 0; i < sizeof(T); ++i) value |= std::uint64_t{p[i]} << (8 * i);
  return static_cast<T>(value);
}

std::uint32_t crc32(const std::uint8_t* data, std::size_t size) {
  static const auto table = [] {
    std::array<std::array<std::uint32_t, 256>, 8> t{};
    for (std::uint32_t i = 0; i < 256; ++i) {
      std::uint32_t c = i;
      for (int k = 0; k < 8; ++k) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
      t[0][i] = c;
    }
    for (std::uint32_t i = 0; i < 256; ++i)
      for (std::size_t s = 1; s < 8; ++s) t[s][i] = (t[s - 1][i] >> 8) ^ t[0][t[s - 1][i] & 0xFF];
    return t;
  }();
  std::uint32_t c = ~0u;
  for (; size >= 8; data += 8, size -= 8) {
    const std::uint32_t a = c ^ get<std::uint32_t>(data), b = get<std::uint32_t>(data + 4);
    c = table[7][a & 0xFF] ^ table[6][(a >> 8) & 0xFF] ^ table[5][(a >> 16) & 0xFF] ^ table[4][a >> 24] ^
        table[3][b & 0xFF] ^ table[2][(b >> 8) & 0xFF] ^ table[1][(b >> 16) & 0xFF] ^ table[0][b >> 24];
  }
  for (; size; ++data, --size) c = table[0][(c ^ *data) & 0xFF] ^ (c >> 8);
  return ~c;
}

std::array<std::uint8_t, 32> sha256(const std::uint8_t* data, std::size_t size) {
  std::array<std::uint8_t, 32> digest{};
  BCRYPT_ALG_HANDLE algorithm{};
  BCRYPT_HASH_HANDLE hash{};
  bool ok = BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) >= 0 &&
            BCryptCreateHash(algorithm, &hash, nullptr, 0, nullptr, 0, 0) >= 0;
  for (std::size_t at = 0; ok && at < size;) {
    const auto part = static_cast<ULONG>((std::min)(size - at, std::size_t{1} << 30));
    ok = BCryptHashData(hash, const_cast<PUCHAR>(data + at), part, 0) >= 0;
    at += part;
  }
  ok = ok && BCryptFinishHash(hash, digest.data(), static_cast<ULONG>(digest.size()), 0) >= 0;
  if (hash) BCryptDestroyHash(hash);
  if (algorithm) BCryptCloseAlgorithmProvider(algorithm, 0);
  if (!ok) throw Error("Windows could not count a SHA-256");
  return digest;
}

fs::path from_utf8(std::string_view text) {
  return fs::path(std::u8string(reinterpret_cast<const char8_t*>(text.data()), text.size()));
}
// The same file by a name that Windows takes at any length. A mod's textures have long names, and a worktree lies deep.
fs::path any_length(const fs::path& path) {
  const std::wstring full = fs::absolute(path).lexically_normal().make_preferred().native();
  return full.starts_with(L"\\\\") ? fs::path(full) : fs::path(L"\\\\?\\" + full);
}
std::string to_utf8(const fs::path& path) {
  const auto text = path.generic_u8string();
  return {reinterpret_cast<const char*>(text.data()), text.size()};
}
std::string json(std::string_view text) {
  std::string out = "\"";
  for (const char c : text) {
    if (c == '"' || c == '\\') out += '\\';
    if (static_cast<unsigned char>(c) < 32) {
      char escaped[8];
      std::snprintf(escaped, sizeof escaped, "\\u%04x", c);
      out += escaped;
    } else {
      out += c;
    }
  }
  return out + '"';
}

Bytes read_file(const fs::path& path) {
  std::ifstream file(path, std::ios::binary | std::ios::ate);
  const auto size = file ? static_cast<std::streamoff>(file.tellg()) : -1;
  if (size < 0) throw Error("cannot read " + to_utf8(path));
  Bytes bytes(static_cast<std::size_t>(size));
  file.seekg(0);
  if (size && !file.read(reinterpret_cast<char*>(bytes.data()), size)) throw Error("cannot read " + to_utf8(path));
  return bytes;
}

// ---- a DDS file ----
struct Layout {
  std::size_t header = 0;
  std::vector<std::size_t> levels;
};

// Bytes of a block and its side in pixels for a DXGI format, or {0, 0} for one that no Remix mod uses.
std::pair<std::size_t, std::size_t> block_of(std::uint32_t dxgi) {
  switch (dxgi) {
    case 70: case 71: case 72: case 79: case 80: case 81: return {8, 4};
    case 73: case 74: case 75: case 76: case 77: case 78: case 82: case 83: case 84: case 94: case 95: case 96: case 97:
    case 98: case 99: return {16, 4};
    case 2: return {16, 1};
    case 10: case 11: case 16: return {8, 1};
    case 24: case 26: case 28: case 29: case 34: case 35: case 41: case 87: case 88: case 91: case 93: return {4, 1};
    case 49: case 54: case 56: return {2, 1};
    case 61: case 65: return {1, 1};
    default: return {0, 0};
  }
}

// Where a texture's levels lie. A reason instead when the renderer would not read it from an archive or this is no plain chain of
// levels: such a file stays as it is.
std::string layout_of(const Bytes& dds, Layout& layout) {
  const auto word = [&](std::size_t at) { return get<std::uint32_t>(dds.data() + at); };
  if (dds.size() < 128 || std::memcmp(dds.data(), "DDS ", 4) || word(4) != 124) return "it is no DDS file";
  const std::string_view code(reinterpret_cast<const char*>(dds.data()) + 84, 4);
  const bool has_code = word(80) & 4;
  const bool is_long = has_code && (code == "DX10" || code == "GLI1");
  layout.header = is_long ? 148 : 128;
  if (dds.size() <= layout.header) return "it has no pixels";
  if ((word(8) & 0x800000) || word(24) > 1 || (word(112) & (0xFE00 | 0x200000)) ||
      (is_long && ((word(132) != 0 && word(132) != 3) || (word(136) & 4) || word(140) > 1)))
    return "it is a cube map, an array or a volume";
  std::pair<std::size_t, std::size_t> block{};
  if (is_long) {
    block = block_of(word(128));
  } else if (has_code) {
    static const std::map<std::string_view, std::size_t> codes = {{"DXT1", 8}, {"DXT2", 16}, {"DXT3", 16}, {"DXT4", 16}, {"DXT5", 16},
      {"ATI1", 8}, {"BC4U", 8}, {"BC4S", 8}, {"ATI2", 16}, {"BC5U", 16}, {"BC5S", 16}};
    if (const auto found = codes.find(code); found != codes.end()) block = {found->second, 4};
  } else if (word(88) % 8 == 0 && word(88) <= 32) {
    block = {word(88) / 8, 1};
  }
  if (!block.first) return "its format is not known here";
  const std::size_t height = word(12), width = word(16);
  const std::uint32_t count = (word(8) & 0x20000) || word(28) ? (std::max)(1u, word(28)) : 1u;
  if (!width || !height || width > 65536 || height > 65536 || count > 17) return "its size is not one of a texture";
  std::size_t at = layout.header;
  for (std::uint32_t level = 0; level < count; ++level) {
    const auto side = [&](std::size_t pixels) { return ((std::max)(std::size_t{1}, pixels >> level) + block.second - 1) / block.second; };
    layout.levels.push_back(side(width) * side(height) * block.first);
    at += layout.levels.back();
  }
  return at == dds.size() ? "" : "its levels are not all of the file";
}

struct Frame {
  std::size_t at;
  std::size_t size;
  Bytes packed{};
};

std::vector<Frame> frames_of(const Bytes& dds, const Layout& layout) {
  std::vector<Frame> frames{{0, layout.header}};
  std::size_t at = layout.header;
  for (const std::size_t level : layout.levels) {
    if (level < kSmallLevel) break;
    for (std::size_t part = 0; part < level; part += kMaxFrame) frames.push_back({at + part, (std::min)(kMaxFrame, level - part)});
    at += level;
  }
  if (at < dds.size()) frames.push_back({at, dds.size() - at});
  return frames;
}

// ---- packing ----
struct Texture {
  std::string name;
  fs::path path;
  std::once_flag loaded;
  Bytes dds;
  Layout layout;
  std::string left_out;
  std::array<std::uint8_t, 32> digest{};
  std::uint32_t crc = 0;
  std::vector<Frame> frames;
  std::size_t parts = 1;  // frames to compress: other threads ask for it after the frames are gone
  std::size_t size = 0;
};

std::vector<std::unique_ptr<Texture>> read_list(const fs::path& path) {
  const Bytes text = read_file(path);
  std::vector<std::unique_ptr<Texture>> textures;
  std::set<std::string> names;
  for (std::size_t at = 0; at < text.size();) {
    const auto end = static_cast<std::size_t>(std::find(text.begin() + static_cast<std::ptrdiff_t>(at), text.end(), '\n') - text.begin());
    std::string_view line(reinterpret_cast<const char*>(text.data()) + at, end - at);
    at = end + 1;
    if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
    if (line.empty()) continue;
    const auto tab = line.find('\t');
    if (tab == line.npos || !tab || tab > 0x7FFF) throw Error("a line of the list is not <name> TAB <file>: " + std::string(line));
    auto texture = std::make_unique<Texture>();
    texture->name = line.substr(0, tab);
    texture->path = any_length(from_utf8(line.substr(tab + 1)));
    std::string key = texture->name;
    for (char& c : key) {
      if (c < 32 || c > 126 || c == '\\' || c == ':') throw Error("a name in an archive is ASCII with '/': " + texture->name);
      if (c >= 'A' && c <= 'Z') c = static_cast<char>(c + 32);
    }
    if (key.front() == '/' || key.back() == '/' || !names.insert(key).second) throw Error("a name twice, or none: " + texture->name);
    textures.push_back(std::move(texture));
  }
  if (textures.empty() || textures.size() >= 0xFFFE) throw Error("the list has no textures, or more than an archive holds");
  return textures;
}

void load(Texture& t) {
  t.dds = read_file(t.path);
  t.size = t.dds.size();
  t.left_out = layout_of(t.dds, t.layout);
  if (!t.left_out.empty()) return;
  t.digest = sha256(t.dds.data(), t.dds.size());
  t.crc = crc32(t.dds.data(), t.dds.size());
  t.frames = frames_of(t.dds, t.layout);
  t.parts = t.frames.size();
}

// Compresses frame after frame on several threads and hands the finished textures to `write` in their order.
template <typename Write>
void compress_all(std::vector<std::unique_ptr<Texture>>& textures, unsigned jobs, const Write& write) {
  // A texture that nobody has loaded yet has an unknown number of frames, so threads take textures, and frames of the ones begun.
  struct Begun {
    std::atomic<std::size_t> next{0};
    std::atomic<std::size_t> done{0};
    bool finished = false;
  };
  std::vector<Begun> begun(textures.size());
  std::mutex mutex;
  std::condition_variable changed;
  std::size_t next_texture = 0, open_from = 0, written = 0;
  std::string problem;
  const std::size_t ahead = std::size_t{4} * jobs;  // textures begun before the first of them is written

  const auto work_on = [&](std::size_t index, ZSTD_CCtx* context) {
    Texture& t = *textures[index];
    std::call_once(t.loaded, [&] { load(t); });
    const std::size_t count = t.parts;
    bool any = false;
    for (std::size_t f; (f = begun[index].next++) < count;) {
      any = true;
      if (t.left_out.empty()) {
        Frame& frame = t.frames[f];
        frame.packed.resize(ZSTD_compressBound(frame.size));
        const std::size_t size = ZSTD_compressCCtx(context, frame.packed.data(), frame.packed.size(), t.dds.data() + frame.at, frame.size, kLevel);
        if (ZSTD_isError(size)) throw Error(t.name + ": " + ZSTD_getErrorName(size));
        frame.packed.resize(size);
        frame.packed.shrink_to_fit();
      }
      if (++begun[index].done == count) {
        const std::lock_guard lock(mutex);
        begun[index].finished = true;
        changed.notify_all();
      }
    }
    return any;
  };

  std::vector<std::jthread> threads;
  for (unsigned job = 0; job < jobs; ++job) {
    threads.emplace_back([&] {
      const std::unique_ptr<ZSTD_CCtx, decltype(&ZSTD_freeCCtx)> context(ZSTD_createCCtx(), ZSTD_freeCCtx);
      try {
        for (;;) {
          std::size_t mine = SIZE_MAX, from = 0, to = 0;
          {
            std::unique_lock lock(mutex);
            changed.wait(lock, [&] { return !problem.empty() || next_texture == textures.size() || next_texture < written + ahead; });
            if (!problem.empty()) return;
            if (next_texture < textures.size()) mine = next_texture++;
            from = open_from;
            to = next_texture;
          }
          if (mine != SIZE_MAX) {
            work_on(mine, context.get());
            continue;
          }
          // Everything is begun: help with the large ones that are left.
          bool any = false;
          for (std::size_t i = from; i < to; ++i) any |= work_on(i, context.get());
          if (!any) return;
        }
      } catch (const std::exception& error) {
        const std::lock_guard lock(mutex);
        if (problem.empty()) problem = error.what();
        changed.notify_all();
      }
    });
  }
  for (std::size_t i = 0; i < textures.size(); ++i) {
    {
      std::unique_lock lock(mutex);
      changed.wait(lock, [&] { return !problem.empty() || begun[i].finished; });
      if (!problem.empty()) break;
    }
    try {
      write(*textures[i]);
    } catch (const std::exception& error) {
      const std::lock_guard lock(mutex);
      problem = error.what();
      changed.notify_all();
      break;
    }
    Texture& t = *textures[i];
    t.dds = Bytes();
    t.frames.clear();
    const std::lock_guard lock(mutex);
    written = i + 1;
    open_from = i + 1;
    changed.notify_all();
  }
  threads.clear();
  if (!problem.empty()) throw Error(problem);
}

// ---- the archive ----
constexpr std::string_view kLayerText =
    "#usda 1.0\n(\n    doc = \"The textures of this Remix mod, packed for the RTX runtime (ADR 0750 of the GMod native loader project). "
    "Any zip program that knows Zstandard unpacks them; a texture of the same name beside the mod's layers is used instead.\"\n)\n";

class Writer {
 public:
  explicit Writer(const fs::path& path) : file_(path, std::ios::binary | std::ios::trunc) {
    if (!file_) throw Error("cannot write " + to_utf8(path));
  }

  // A stored member whose data starts on 64 bytes, as USD wants it: the layer that comes first in a .usdz.
  void stored(const std::string& name, std::string_view text) {
    const auto* bytes = reinterpret_cast<const std::uint8_t*>(text.data());
    std::size_t pad = (64 - (at_ + 30 + name.size()) % 64) % 64;
    if (pad && pad < 4) pad += 64;
    Bytes extra;
    if (pad) {
      put<std::uint16_t>(extra, kPadId);
      put<std::uint16_t>(extra, static_cast<std::uint16_t>(pad - 4));
      extra.resize(pad);
    }
    const Member member{name, 0, crc32(bytes, text.size()), text.size(), text.size(), at_, {}};
    write(header(member, extra));
    write({bytes, bytes + text.size()});
    members_.push_back(member);
  }

  // Returns the member's bytes in the archive, or 0 when the texture has to stay a file.
  std::size_t packed(Texture& t) {
    std::size_t size = 0;
    for (const Frame& frame : t.frames) size += frame.packed.size();
    std::size_t tail = 0;
    const auto& levels = t.layout.levels;
    for (std::size_t i = levels.size(); i-- > 0 && levels.size() - i <= kSmallestLevels;) tail += levels[i];
    if (tail > kMaxTail) tail = 0;
    const std::size_t info_size = 48 + 8 * t.frames.size() + t.layout.header + tail;
    if (info_size > 0xFFFF - 4) return 0;

    Member member{t.name, kZstandard, t.crc, size, t.dds.size(), at_, {}};
    const Bytes head = header(member, {});
    Bytes& info = member.extra;
    put<std::uint16_t>(info, kInfoId);
    put<std::uint16_t>(info, static_cast<std::uint16_t>(info_size));
    info.push_back(1);  // version
    info.push_back(static_cast<std::uint8_t>(t.layout.header));
    put<std::uint16_t>(info, static_cast<std::uint16_t>(t.frames.size()));
    put<std::uint32_t>(info, static_cast<std::uint32_t>(tail));
    put<std::uint64_t>(info, at_ + head.size());
    info.insert(info.end(), t.digest.begin(), t.digest.end());
    for (const Frame& frame : t.frames) {
      put<std::uint32_t>(info, static_cast<std::uint32_t>(frame.packed.size()));
      put<std::uint32_t>(info, static_cast<std::uint32_t>(frame.size));
    }
    info.insert(info.end(), t.dds.begin(), t.dds.begin() + static_cast<std::ptrdiff_t>(t.layout.header));
    info.insert(info.end(), t.dds.end() - static_cast<std::ptrdiff_t>(tail), t.dds.end());
    write(head);
    for (const Frame& frame : t.frames) write(frame.packed);
    members_.push_back(std::move(member));
    return size;
  }

  std::uint64_t finish() {
    const std::uint64_t directory = at_;
    for (const Member& m : members_) {
      Bytes entry;
      put<std::uint32_t>(entry, 0x02014B50u);
      put<std::uint16_t>(entry, version(m));
      common(entry, m);
      put<std::uint16_t>(entry, static_cast<std::uint16_t>(m.name.size()));
      put<std::uint16_t>(entry, static_cast<std::uint16_t>(m.extra.size()));
      for (int i = 0; i < 3; ++i) put<std::uint16_t>(entry, 0);  // comment, disk, attributes
      put<std::uint32_t>(entry, 0);
      put<std::uint32_t>(entry, static_cast<std::uint32_t>(m.at));
      entry.insert(entry.end(), m.name.begin(), m.name.end());
      entry.insert(entry.end(), m.extra.begin(), m.extra.end());
      write(entry);
    }
    if (at_ >= 0xFFFFFFFFu) throw Error("the archive would pass 4 GiB, which needs ZIP64");
    Bytes end;
    put<std::uint32_t>(end, 0x06054B50u);
    put<std::uint32_t>(end, 0);
    put<std::uint16_t>(end, static_cast<std::uint16_t>(members_.size()));
    put<std::uint16_t>(end, static_cast<std::uint16_t>(members_.size()));
    put<std::uint32_t>(end, static_cast<std::uint32_t>(at_ - directory));
    put<std::uint32_t>(end, static_cast<std::uint32_t>(directory));
    put<std::uint16_t>(end, 0);
    write(end);
    file_.close();
    if (!file_) throw Error("the archive could not be written to its end");
    return at_;
  }

 private:
  struct Member {
    std::string name;
    std::uint16_t method;
    std::uint32_t crc;
    std::uint64_t packed;
    std::uint64_t size;
    std::uint64_t at;
    Bytes extra;  // of the directory's entry
  };

  static std::uint16_t version(const Member& m) { return m.method == kZstandard ? 63 : 20; }

  static void common(Bytes& out, const Member& m) {
    put<std::uint16_t>(out, version(m));
    put<std::uint16_t>(out, 0);  // flags
    put<std::uint16_t>(out, m.method);
    put<std::uint16_t>(out, 0);  // 1980-01-01, the earliest date a zip records: the same files give the same bytes
    put<std::uint16_t>(out, 0x21);
    put<std::uint32_t>(out, m.crc);
    put<std::uint32_t>(out, static_cast<std::uint32_t>(m.packed));
    put<std::uint32_t>(out, static_cast<std::uint32_t>(m.size));
  }

  static Bytes header(const Member& m, const Bytes& extra) {
    if (m.size >= 0xFFFFFFFFu || m.packed >= 0xFFFFFFFFu || m.at >= 0xFFFFFFFFu) throw Error(m.name + ": larger than an archive without ZIP64 holds");
    Bytes out;
    put<std::uint32_t>(out, 0x04034B50u);
    common(out, m);
    put<std::uint16_t>(out, static_cast<std::uint16_t>(m.name.size()));
    put<std::uint16_t>(out, static_cast<std::uint16_t>(extra.size()));
    out.insert(out.end(), m.name.begin(), m.name.end());
    out.insert(out.end(), extra.begin(), extra.end());
    return out;
  }

  void write(const Bytes& bytes) {
    if (!bytes.empty() && !file_.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size())))
      throw Error("the archive cannot be written");
    at_ += bytes.size();
  }

  std::ofstream file_;
  std::uint64_t at_ = 0;
  std::vector<Member> members_;
};

// The members of an archive as any zip program finds them. What the renderer reads besides, the extra field, is checked by the
// gate's tests with the renderer's own reader.
struct Entry {
  std::string name;
  std::uint16_t method;
  std::uint32_t crc;
  std::size_t packed, size, data;
};

std::vector<Entry> entries_of(const Bytes& zip) {
  const auto bad = [] { return Error("this is not an archive of texpack"); };
  if (zip.size() < 22 || get<std::uint32_t>(&zip[zip.size() - 22]) != 0x06054B50u) throw bad();
  const std::uint8_t* end = &zip[zip.size() - 22];
  std::size_t at = get<std::uint32_t>(end + 16);
  std::vector<Entry> entries;
  for (std::uint32_t i = get<std::uint16_t>(end + 10); i; --i) {
    if (at + 46 > zip.size() || get<std::uint32_t>(&zip[at]) != 0x02014B50u) throw bad();
    const std::uint8_t* p = &zip[at];
    const std::size_t name = get<std::uint16_t>(p + 28), local = get<std::uint32_t>(p + 42);
    Entry entry{{}, get<std::uint16_t>(p + 10), get<std::uint32_t>(p + 16), get<std::uint32_t>(p + 20), get<std::uint32_t>(p + 24), 0};
    at += 46 + name + get<std::uint16_t>(p + 30) + get<std::uint16_t>(p + 32);
    if (at > zip.size() || local + 30 > zip.size() || get<std::uint32_t>(&zip[local]) != 0x04034B50u) throw bad();
    entry.name.assign(reinterpret_cast<const char*>(p) + 46, name);
    entry.data = local + 30 + get<std::uint16_t>(&zip[local + 26]) + get<std::uint16_t>(&zip[local + 28]);
    if (entry.data > zip.size() || entry.packed > zip.size() - entry.data) throw bad();
    entries.push_back(std::move(entry));
  }
  return entries;
}

Bytes unpacked(const Bytes& zip, const Entry& entry) {
  Bytes out(entry.size);
  const std::uint8_t* data = zip.data() + entry.data;
  if (entry.method == 0 && entry.packed == entry.size) {
    std::copy(data, data + entry.size, out.begin());
  } else if (entry.method != kZstandard || ZSTD_decompress(out.data(), out.size(), data, entry.packed) != out.size()) {
    throw Error(entry.name + " cannot be unpacked");
  }
  if (crc32(out.data(), out.size()) != entry.crc) throw Error(entry.name + " is damaged");
  return out;
}

template <typename Job>
void for_each(std::size_t count, unsigned jobs, const Job& job) {
  std::atomic<std::size_t> next{0};
  std::mutex mutex;
  std::string problem;
  std::vector<std::jthread> threads;
  for (unsigned i = 0; i < jobs; ++i)
    threads.emplace_back([&] {
      for (std::size_t n; (n = next++) < count;) {
        try {
          job(n);
        } catch (const std::exception& error) {
          const std::lock_guard lock(mutex);
          if (problem.empty()) problem = error.what();
          next = count;
        }
      }
    });
  threads.clear();
  if (!problem.empty()) throw Error(problem);
}

// ---- commands ----
struct Verified {
  std::size_t textures = 0, bytes = 0;
};

Verified verify(const fs::path& archive, const std::vector<std::unique_ptr<Texture>>& textures, unsigned jobs) {
  const Bytes zip = read_file(archive);
  std::map<std::string, Entry> entries;
  for (Entry& entry : entries_of(zip))
    if (entry.method == kZstandard) entries.emplace(entry.name, std::move(entry));
  std::vector<const Texture*> wanted;
  for (const auto& t : textures)
    if (t->left_out.empty()) wanted.push_back(t.get());
  if (wanted.size() != entries.size()) throw Error("the archive does not have the textures of the list");
  std::atomic<std::size_t> bytes{0};
  for_each(wanted.size(), jobs, [&](std::size_t i) {
    const auto entry = entries.find(wanted[i]->name);
    if (entry == entries.end()) throw Error(wanted[i]->name + " is not in the archive");
    if (unpacked(zip, entry->second) != read_file(wanted[i]->path)) throw Error(wanted[i]->name + " does not come back as it was");
    bytes += entry->second.size;
  });
  return {wanted.size(), bytes};
}

int pack_command(const fs::path& list, const fs::path& archive, unsigned jobs) {
  auto textures = read_list(list);
  const fs::path partial = archive.native() + L".partial";
  std::string left;
  std::size_t raw = 0, packed = 0, count = 0;
  std::uint64_t size = 0;
  try {
    {
      Writer writer(partial);
      writer.stored(to_utf8(archive.stem()) + ".usda", kLayerText);
      compress_all(textures, jobs, [&](Texture& t) {
        const std::size_t bytes = t.left_out.empty() ? writer.packed(t) : 0;
        if (!bytes) {
          if (t.left_out.empty()) t.left_out = "it has too many levels";
          left += (left.empty() ? "{" : ", {") + ("\"name\": " + json(t.name)) + ", \"why\": " + json(t.left_out) + "}";
          return;
        }
        ++count;
        raw += t.dds.size();
        packed += bytes;
      });
      size = writer.finish();
    }
    // From the file, member by member: what is not equal to its source never gets the archive's name.
    verify(partial, textures, jobs);
    fs::rename(partial, archive);
  } catch (...) {
    std::error_code ignored;
    fs::remove(partial, ignored);
    throw;
  }
  std::cout << "{\"textures\": " << count << ", \"bytes\": " << raw << ", \"packed\": " << packed << ", \"archive\": " << size
            << ", \"left_out\": [" << left << "]}\n";
  return 0;
}

int verify_command(const fs::path& archive, const fs::path& list, unsigned jobs) {
  auto textures = read_list(list);
  for_each(textures.size(), jobs, [&](std::size_t i) {
    load(*textures[i]);
    textures[i]->dds = Bytes();
  });
  const Verified done = verify(archive, textures, jobs);
  std::cout << "{\"textures\": " << done.textures << ", \"bytes\": " << done.bytes << ", \"equal\": true}\n";
  return 0;
}

int unpack_command(const fs::path& archive, const fs::path& folder, unsigned jobs) {
  const Bytes zip = read_file(archive);
  const auto entries = entries_of(zip);
  std::atomic<std::size_t> bytes{0};
  for (const Entry& entry : entries) {
    const fs::path inside = from_utf8(entry.name);
    if (entry.name.empty() || inside.has_root_path() || entry.name.find("..") != entry.name.npos || entry.name.find(':') != entry.name.npos)
      throw Error("a name that leads out of the folder: " + entry.name);
    fs::create_directories((folder / fs::path(inside).make_preferred()).parent_path());
  }
  for_each(entries.size(), jobs, [&](std::size_t i) {
    const Bytes data = unpacked(zip, entries[i]);
    std::ofstream file(folder / from_utf8(entries[i].name).make_preferred(), std::ios::binary | std::ios::trunc);
    if (!file.write(reinterpret_cast<const char*>(data.data()), static_cast<std::streamsize>(data.size())) || !file.flush())
      throw Error("cannot write " + entries[i].name);
    bytes += data.size();
  });
  std::cout << "{\"files\": " << entries.size() << ", \"bytes\": " << bytes << "}\n";
  return 0;
}
}  // namespace

int wmain(int count, wchar_t** words) {
  std::vector<std::wstring> args(words + 1, words + count);
  unsigned jobs = (std::max)(1u, std::thread::hardware_concurrency() / 2);
  if (args.size() == 5 && args[3] == L"--jobs") {
    jobs = static_cast<unsigned>((std::clamp)(_wtoi(args[4].c_str()), 1, 64));
    args.resize(3);
  }
  try {
    if (args.size() == 3) {
      const fs::path first = any_length(args[1]), second = any_length(args[2]);
      if (args[0] == L"pack") return pack_command(first, second, jobs);
      if (args[0] == L"verify") return verify_command(first, second, jobs);
      if (args[0] == L"unpack") return unpack_command(first, second, jobs);
    }
    std::cerr << "texpack pack <list> <archive> | verify <archive> <list> | unpack <archive> <folder>  [--jobs N]\n";
    return 2;
  } catch (const std::exception& error) {
    std::cerr << "texpack: " << error.what() << "\n";
    return 1;
  }
}
