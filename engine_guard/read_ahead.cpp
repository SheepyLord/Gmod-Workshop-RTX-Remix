// What a renderer switch reads again from a packed map is unpacked ahead, by several threads. See read_ahead.h.
#include "read_ahead.h"

#include "image_memory.h"
#include "queue_check.h"

#include <algorithm>
#include <cctype>
#include <charconv>
#include <chrono>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <span>
#include <string>
#include <string_view>
#include <thread>
#include <tuple>
#include <vector>

namespace nl::engine_guard::read_ahead {
namespace {
using namespace std::chrono_literals;
using namespace std::string_view_literals;
using Clock = std::chrono::steady_clock;
using Data = std::shared_ptr<char[]>;
using image_memory::readable;

// CZipPackFile, the archive: read at a place that belongs to one of its files, and the name of a file.
using Read = int (*)(void* archive, int file, void* to, int room, int bytes, std::int64_t at);
using Name = bool (*)(void* archive, int file, char* to, int room);
constexpr std::size_t kRead = 7, kName = 8, kFunctions = 12;

// IBaseFileSystem, the same in the public, dev and x86-64 builds.
constexpr std::size_t kReadFile = 0, kOpen = 2, kClose = 3, kSize = 7, kLast = 7;

// A file in the archive's list. The method is the one of the ZIP format.
struct Packed {
  std::uint32_t start, size, packed, hash;
  std::uint16_t preload, unknown, method, unused;
  std::uint64_t name;
};
static_assert(sizeof(Packed) == 32);
constexpr std::uint16_t kLzma = 14;
bool same(const Packed& a, const Packed& b) noexcept { return !std::memcmp(&a, &b, sizeof(a)); }

// What may lie ready: a sixteenth of the free memory, within these.
constexpr std::size_t kLeast = std::size_t{64} << 20, kMost = std::size_t{192} << 20;
constexpr std::uint32_t kWorth = 64 << 10;  // a texture below this is not worth a thread
constexpr auto kPatience = 10s;

enum class Is : std::uint8_t { packed, in_work, ready, done };
struct File {
  int at = 0;  // its place in the archive
  Packed packed{};
  int kind = 0;
  Is is = Is::packed;
  std::string name;
  Data data;
};
// Files that the engine reads in one go: vertices, each sort of mesh files, light with and without HDR, and textures by
// the end of their names. The first question for one of a kind makes the whole kind worth reading.
struct Kind {
  std::string what;
  bool wanted = false;
};

struct State {
  // Found once.
  Read* place = nullptr;  // the archive's read function in its table
  Read read = nullptr;
  Name name = nullptr;
  std::uint32_t base = 0, list = 0;  // offsets in the archive: where its files begin, and its list of them
  void* system = nullptr;            // IBaseFileSystem

  std::size_t hold = 0, hold_for_test = 0;  // what may lie ready
  Clock::duration linger = 1500ms;          // the threads stay after the reload and the last question

  std::mutex lock;
  std::condition_variable changed;
  bool running = false, over = false, stop = false;
  DWORD owner = 0;
  void* archive = nullptr;
  // Models and the props' light in the order in which the engine asks. Then textures, whose order nobody knows.
  std::vector<File> files;
  std::size_t lights = 0, textures = 0;  // where these begin
  std::vector<int> index;                // for each file of the archive its place in `files`, or -1
  std::vector<Kind> kinds;
  std::size_t first[2]{}, held = 0;  // which model and which light can still be asked for: two threads ask
  bool models_begun = false;
  unsigned round = 0;  // a new one with each list of files
  unsigned threads = 0;
  int part = -1;  // the last other file that was read in pieces
  Data part_data;
  Clock::time_point last;
  Clock::duration waited{};
  Counts counts;
};
State& g = *new State;  // never destroyed: threads can be at work when the game ends

// Set on the threads that read ahead: whose file the file system read for them.
struct Own {
  void* archive = nullptr;
  int file = -1;
};
thread_local Own* t_own = nullptr;

template <class Fn>
Fn slot(void* object, std::size_t index) noexcept {
  return reinterpret_cast<Fn>((*static_cast<void***>(object))[index]);
}
std::int64_t base_of(void* archive) noexcept {
  std::int64_t value = 0;
  std::memcpy(&value, static_cast<const char*>(archive) + g.base, sizeof(value));
  return value;
}
std::span<const Packed> list_of(void* archive) noexcept {
  const Packed* first = nullptr;
  int count = 0;
  std::memcpy(&first, static_cast<const char*>(archive) + g.list, sizeof(first));
  std::memcpy(&count, static_cast<const char*>(archive) + g.list + 16, sizeof(count));
  return {first, first && count > 0 ? static_cast<std::size_t>(count) : 0};
}

int kind_of(std::string_view what) {
  const auto found = std::ranges::find(g.kinds, what, &Kind::what);
  if (found != g.kinds.end()) return static_cast<int>(found - g.kinds.begin());
  // The engine reads the vertices of every model, and the mesh files for DirectX 9 in both renderers.
  g.kinds.push_back({std::string(what), what == "vvd"sv || what == "dx90.vtx"sv});
  return static_cast<int>(g.kinds.size()) - 1;
}

// Everything in the archive that the reload can ask for, in the order in which it does. The model cache goes through its
// dictionary, which is sorted by the models' names, and reads the vertices before the mesh. Props come from the last to
// the first. A reload also reads the textures that only this renderer uses. Which these are their names tell: when the
// engine asks for one that ends with "_normal", it soon asks for others.
void plan(void* archive, std::span<const Packed> all) {
  struct Found {
    int part, rank;
    std::string order, name;
    int at, kind;
  };
  std::vector<Found> found;
  g.archive = archive;
  g.index.assign(all.size(), -1);
  char text[1024];
  for (std::size_t i = 0; i < all.size(); ++i) {
    if (all[i].method != kLzma || !g.name(archive, static_cast<int>(i), text, sizeof(text))) continue;
    text[sizeof(text) - 1] = 0;
    std::string name = text, low = name;
    for (char& c : low) c = c == '\\' ? '/' : static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    const auto folder = low.rfind('/');
    const std::string_view file = std::string_view(low).substr(folder == low.npos ? 0 : folder + 1);
    const auto dot = file.rfind('.');
    if (dot == file.npos) continue;
    std::string_view ending = file.substr(dot + 1);
    const int at = static_cast<int>(i);
    if (ending == "vvd"sv || ending == "vtx"sv) {
      const bool mesh = ending == "vtx"sv;
      // "dx90.vtx", "sw.vtx" and others, or just "vtx".
      const auto sort = mesh && dot ? file.rfind('.', dot - 1) : file.npos;
      if (sort != file.npos) ending = file.substr(sort + 1);
      found.push_back({0, mesh, low.substr(0, low.size() - ending.size()) + "mdl", std::move(name), at, kind_of(ending)});
    } else if (ending == "vhv"sv && file.starts_with("sp_"sv)) {
      const auto kind = file.starts_with("sp_hdr_"sv) ? "sp_hdr_"sv : "sp_"sv;
      int prop = -1;
      std::from_chars(file.data() + kind.size(), file.data() + dot, prop);
      if (prop >= 0) found.push_back({1, -prop, std::string(kind), std::move(name), at, kind_of(kind)});
    } else if (const auto end = file.rfind('_'); ending == "vtf"sv && end != file.npos && all[i].size >= kWorth) {
      found.push_back({2, 0, {}, std::move(name), at, kind_of(file.substr(end))});
    }
  }
  std::ranges::stable_sort(found, [](const Found& a, const Found& b) {
    return std::tie(a.part, a.order, a.rank) < std::tie(b.part, b.order, b.rank);
  });
  const auto count = [&](int part) { return static_cast<std::size_t>(std::ranges::count(found, part, &Found::part)); };
  g.first[0] = 0;
  g.first[1] = g.lights = count(0);
  g.textures = g.lights + count(1);
  g.models_begun = false;
  g.files.reserve(found.size());
  for (auto& item : found) {
    g.index[item.at] = static_cast<int>(g.files.size());
    g.files.push_back({item.at, all[item.at], item.kind, Is::packed, std::move(item.name), nullptr});
  }
  // An archive can bring the mesh files for several sorts of devices. With one there is no question which.
  const auto mesh = [](const Kind& kind) { return kind.what.ends_with("vtx"sv); };
  if (std::ranges::count_if(g.kinds, mesh) == 1) std::ranges::find_if(g.kinds, mesh)->wanted = true;
}

// A copy of one whole file, read as the engine reads it. Nothing when the file system took it from another place: a loose
// file or an add-on can carry the same name.
Data unpack(const std::string& name, std::uint32_t size, void* archive, int at) noexcept {
  Data data;
  Own own;
  try {
    data = std::make_shared_for_overwrite<char[]>(size);
  } catch (...) {
    return nullptr;
  }
  auto* const system = g.system;
  const auto open = slot<void* (*)(void*, const char*, const char*, const char*)>(system, kOpen);
  const auto size_of = slot<unsigned (*)(void*, void*)>(system, kSize);
  const auto read_file = slot<int (*)(void*, void*, int, void*)>(system, kReadFile);
  const auto close = slot<void (*)(void*, void*)>(system, kClose);
  const int all = static_cast<int>(size);
  t_own = &own;
  if (void* const file = open(system, name.c_str(), "rb", "GAME")) {
    const bool good = size_of(system, file) == size && read_file(system, data.get(), all, file) == all &&
                      own.archive == archive && own.file == at;
    close(system, file);
    if (!good) data = nullptr;
  } else {
    data = nullptr;
  }
  t_own = nullptr;
  return data;
}

bool replace(Read from, Read to) noexcept {
  DWORD old = 0, ignored = 0;
  if (!VirtualProtect(g.place, sizeof(Read), PAGE_READWRITE, &old)) return false;
  const auto found = InterlockedCompareExchangePointer(reinterpret_cast<void**>(g.place), reinterpret_cast<void*>(to),
                                                       reinterpret_cast<void*>(from));
  VirtualProtect(g.place, sizeof(Read), old, &ignored);
  return found == reinterpret_cast<void*>(from);
}
int read(void* archive, int file, void* to, int room, int bytes, std::int64_t at);

// Everything below holds the lock.
void finish() noexcept {
  replace(&read, g.read);
  g.running = false;
  g.archive = nullptr;
  g.files = {};
  g.index = {};
  g.kinds = {};
  g.part = -1;
  g.part_data = nullptr;
  g.lights = g.textures = g.first[0] = g.first[1] = g.held = 0;
  ++g.round;
  g.changed.notify_all();
}

void let_go(File& file) noexcept {
  if (file.is == Is::ready) {
    file.data = nullptr;
    g.held -= file.packed.size;
  }
  file.is = Is::done;  // one in work goes as soon as its thread is through
}

// The next file worth a thread. Nothing while enough lies ready, but for one file that is larger than all that may. As
// long as the engine still makes materials the models leave half of the room to the textures.
File* next() noexcept {
  const auto find = [](std::size_t from, std::size_t to, std::size_t room) -> File* {
    for (std::size_t i = from; i < to; ++i) {
      File& file = g.files[i];
      if (file.is != Is::packed || !g.kinds[file.kind].wanted) continue;
      return g.held && g.held + file.packed.size > room ? nullptr : &file;
    }
    return nullptr;
  };
  if (File* const file = find(g.textures, g.files.size(), g.hold)) return file;
  if (File* const file = find(g.first[0], g.lights, g.models_begun ? g.hold : g.hold / 2)) return file;
  return find(g.first[1], g.textures, g.hold);
}

void work() noexcept {
  std::unique_lock lock(g.lock);
  while (!g.stop && !(g.over && Clock::now() - g.last > g.linger)) {
    File* const file = next();
    if (!file) {
      g.changed.wait_for(lock, 50ms);
      continue;
    }
    file->is = Is::in_work;
    g.held += file->packed.size;
    void* const archive = g.archive;
    lock.unlock();
    Data data = unpack(file->name, file->packed.size, archive, file->at);
    lock.lock();
    if (file->is == Is::in_work && data) {
      file->data = std::move(data);
      file->is = Is::ready;
    } else {
      file->is = Is::done;
      g.held -= file->packed.size;
    }
    g.changed.notify_all();
  }
  if (!--g.threads) finish();
}

void start_threads() {
  // The engine waits for them, and the render thread rests, so half of the processors are free.
  const unsigned count = std::clamp(std::thread::hardware_concurrency() / 2, 2u, 12u);
  for (unsigned i = 0; i < count; ++i) {
    ++g.threads;
    try {
      std::thread(work).detach();
    } catch (...) {
      --g.threads;
      return;
    }
  }
}

// One of the files that were foreseen. The engine is past what lies before it, but for its neighbour.
Data take(std::unique_lock<std::mutex>& lock, int index, bool last_piece) {
  File& file = g.files[index];
  g.kinds[file.kind].wanted = true;
  const auto place = static_cast<std::size_t>(index);
  if (place < g.textures) {
    for (auto& first = g.first[place >= g.lights]; first + 1 < place; ++first) let_go(g.files[first]);
    if (place < g.lights && !g.models_begun) {
      g.models_begun = true;  // the materials are made
      for (std::size_t i = g.textures; i < g.files.size(); ++i) let_go(g.files[i]);
    }
  }
  if (file.is == Is::in_work) {
    const auto asked = Clock::now();
    const auto round = g.round;
    g.changed.wait_for(lock, kPatience, [&] { return g.round != round || file.is != Is::in_work; });
    if (g.round != round) return nullptr;  // the next switch has begun, and this list is gone
    g.waited += Clock::now() - asked;
  }
  Data data = file.is == Is::ready ? file.data : nullptr;
  if (data) ++g.counts.ahead;
  if (!data || last_piece) let_go(file);
  g.changed.notify_all();
  return data;
}

// A file that nobody unpacked ahead and that the engine reads in pieces: a texture's head, then the rest.
Data piece(std::unique_lock<std::mutex>& lock, void* archive, int at, const Packed& file, bool last_piece) {
  if (g.part != at) {
    g.part = -1;
    g.part_data = nullptr;
    lock.unlock();
    auto data = std::make_shared_for_overwrite<char[]>(file.size);
    const int size = static_cast<int>(file.size);
    const bool good = g.read(archive, at, data.get(), size, size, base_of(archive) + file.start) == size;
    lock.lock();
    if (!good) return nullptr;
    ++g.counts.asked;
    g.part = at;
    g.part_data = std::move(data);
  }
  Data data = g.part_data;
  if (last_piece) {
    g.part = -1;
    g.part_data = nullptr;
  }
  return data;
}

bool serve(void* archive, int at, void* to, int room, int bytes, std::int64_t place, int& got) {
  const auto all = list_of(archive);
  if (!to || bytes <= 0 || at < 0 || static_cast<std::size_t>(at) >= all.size() || all[at].method != kLzma) return false;
  const Packed file = all[at];
  const std::int64_t from = place - base_of(archive) - file.start;
  got = room < 0 ? bytes : (std::min)(bytes, room);
  if (from < 0 || !file.size || file.size > INT32_MAX || got > static_cast<std::int64_t>(file.size) - from) return false;
  const bool last_piece = from + got == file.size, whole = last_piece && !from;

  std::unique_lock lock(g.lock);
  const bool here = GetCurrentThreadId() == g.owner;
  if (!g.running) return false;
  if (!g.archive && !g.over) {
    plan(archive, all);
    start_threads();
  }
  if (g.archive != archive || static_cast<std::size_t>(at) >= g.index.size()) return false;
  const int index = g.index[at];
  // The next map's archive can lie where the last one's did, before the threads are through with that.
  if (index >= 0 && !same(g.files[index].packed, file)) return false;
  // After the reload only the light is still to come. Others read textures and materials for as long as they like.
  if (index >= 0 && static_cast<std::size_t>(index) < g.textures) g.last = Clock::now();
  Data data = index < 0 ? nullptr : take(lock, index, last_piece);
  if (!data && !whole && here && !g.over && file.size >= kWorth) data = piece(lock, archive, at, file, last_piece);
  else if (!data) ++g.counts.asked;
  if (!data) return false;
  lock.unlock();
  std::memcpy(to, data.get() + from, static_cast<std::size_t>(got));
  return true;
}

int read(void* archive, int file, void* to, int room, int bytes, std::int64_t at) {
  int got = 0;
  if (Own* const own = t_own) {
    *own = {archive, file};
  } else {
    try {
      if (serve(archive, file, to, room, bytes, at, got)) return got;
    } catch (...) {
      // Out of memory. The engine's own way needs less.
    }
  }
  return g.read(archive, file, to, room, bytes, at);
}

// mov rax, [archive + list]; mov rcx, file; shl rcx, 5; cmp word ptr [rcx + rax + 14h], 14; jne; movups xmm1, [rcx + rax];
// movq rbx, xmm1; mov rcx, rbx; shr rcx, 20h: the start and the size of a file that is packed with LZMA.
constexpr int any = -1;
constexpr int kEntry[] = {0x48, 0x8b, 0x86, any,  any,  0x00, 0x00, 0x49, 0x8b, 0xce, 0x48, 0xc1, 0xe1, 0x05, 0x66,
                          0x83, 0x7c, 0x01, 0x14, 0x0e, 0x0f, 0x85, any,  any,  0x00, 0x00, 0x0f, 0x10, 0x0c, 0x01,
                          0x66, 0x48, 0x0f, 0x7e, 0xcb, 0x48, 0x8b, 0xcb, 0x48, 0xc1, 0xe9, 0x20};
constexpr std::size_t kListAt = 3;
// sub rbp, [rcx + base]; cmp qword ptr [rcx + preload], 0
constexpr int kBase[] = {0x48, 0x2b, 0x69, any, 0x48, 0x83, 0xb9, any, any, 0x00, 0x00, 0x00};
constexpr std::size_t kBaseAt = 3, kBaseWithin = 0x80;

// The one place in `bytes` bytes of code where the pattern is.
template <std::size_t N>
const std::uint8_t* only(const std::uint8_t* code, std::size_t bytes, const int (&pattern)[N]) noexcept {
  const std::uint8_t* found = nullptr;
  for (std::size_t i = 0; i + N <= bytes; ++i) {
    std::size_t k = 0;
    while (k < N && (pattern[k] == any || code[i + k] == pattern[k])) ++k;
    if (k < N) continue;
    if (found) return nullptr;
    found = code + i;
  }
  return found;
}
}  // namespace

Places places(std::span<const std::uint8_t> code) noexcept {
  const auto* const entry = only(code.data(), code.size(), kEntry);
  const auto* const base = only(code.data(), (std::min)(code.size(), kBaseWithin), kBase);
  Places found;
  if (entry && base) {
    std::memcpy(&found.list, entry + kListAt, sizeof(found.list));
    found.base = base[kBaseAt];
  }
  return found;
}

const char* prepare(HMODULE module) noexcept {
  const std::lock_guard lock(g.lock);
  g.place = nullptr;
  const auto* const image = reinterpret_cast<const std::uint8_t*>(module);
  if (!module || !readable(image, sizeof(IMAGE_DOS_HEADER), module)) return "no file system";
  const auto* table = queue_check::find_vtable(image, reinterpret_cast<std::uintptr_t>(image), ".?AVCZipPackFile@@");
  if (!table || !readable(table, kFunctions * sizeof(*table), module)) return "no archive of a map";
  for (std::size_t i = 0; i < kFunctions; ++i)
    if (!readable(reinterpret_cast<const void*>(table[i]), 1, module, true)) return "an unknown archive";
  const auto* const code = reinterpret_cast<const std::uint8_t*>(table[kRead]);
  if (!readable(code, kCode, module, true)) return "an unknown archive";
  const Places found = places({code, kCode});
  if (!found.list) return "another way to read an archive";
  const auto create = reinterpret_cast<void* (*)(const char*, int*)>(GetProcAddress(module, "CreateInterface"));
  void* const system = create ? create("VBaseFileSystem011", nullptr) : nullptr;
  if (!readable(system, sizeof(void*)) || !readable(*static_cast<void**>(system), (kLast + 1) * sizeof(void*), module))
    return "no way to open files";
  for (const auto i : {kReadFile, kOpen, kClose, kSize})
    if (!readable(slot<const void*>(system, i), 1, module, true)) return "an unknown file system";
  g.list = found.list;
  g.base = found.base;
  g.read = reinterpret_cast<Read>(table[kRead]);
  g.name = reinterpret_cast<Name>(table[kName]);
  g.system = system;
  g.place = reinterpret_cast<Read*>(const_cast<std::uintptr_t*>(table + kRead));
  return nullptr;
}

During::During() noexcept {
  std::unique_lock lock(g.lock);
  if (!g.place) return;
  // The light of the last switch can still be on its way.
  g.stop = true;
  g.changed.notify_all();
  g.changed.wait(lock, [] { return !g.threads; });
  if (g.running) finish();
  g.stop = g.over = false;
  g.owner = GetCurrentThreadId();
  g.last = Clock::now();
  g.counts = {};
  g.waited = {};
  MEMORYSTATUSEX memory{sizeof(memory)};
  const std::size_t room = GlobalMemoryStatusEx(&memory) ? static_cast<std::size_t>(memory.ullAvailPhys / 16) : 0;
  g.hold = g.hold_for_test ? g.hold_for_test : std::clamp(room, kLeast, kMost);
  g.running = replace(g.read, &read);
}

During::~During() {
  const std::lock_guard lock(g.lock);
  if (!g.running) return;
  g.over = true;
  g.last = Clock::now();
  g.part = -1;
  g.part_data = nullptr;
  if (!g.threads) finish();
}

Counts counts() noexcept {
  const std::lock_guard lock(g.lock);
  Counts counts = g.counts;
  counts.waited = static_cast<unsigned>(std::chrono::duration_cast<std::chrono::milliseconds>(g.waited).count());
  return counts;
}
bool idle() noexcept {
  const std::lock_guard lock(g.lock);
  return !g.running;
}
void limits_for_test(std::size_t hold, unsigned linger) noexcept {
  const std::lock_guard lock(g.lock);
  g.hold_for_test = hold;
  g.linger = std::chrono::milliseconds(linger);
}

}  // namespace nl::engine_guard::read_ahead
