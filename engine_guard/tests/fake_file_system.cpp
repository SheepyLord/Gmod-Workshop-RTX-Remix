// A stand-in filesystem_stdio.dll: an archive with the class, the table and the telling bytes of code of the game's, which
// unpacks a whole file for every read as the game's does, and the file system's own functions over it.
#include "fake_file_system.h"

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <deque>
#include <string>
#include <vector>

#define EXPORT extern "C" __declspec(dllexport)

namespace {
struct Packed {
  std::uint32_t start, size, packed, hash;
  std::uint16_t preload, unknown, method, unused;
  std::uint64_t name;
};
struct File {
  std::string name;
  std::atomic<int> unpacked{0};
  bool elsewhere = false, broken = false;
};
std::vector<Packed> g_list;
std::deque<File> g_files;
std::atomic<int> g_now{0}, g_most{0};
unsigned g_pause = 0;
thread_local int t_unpacked = 0;

std::string plain(const char* name) {
  std::string text(name);
  for (char& c : text) c = c == '\\' ? '/' : static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return text;
}
}  // namespace

// Its name and its twelve functions are what the guard looks for, so it is no part of a namespace.
class CZipPackFile {
 public:
  virtual int f0() { return 0; }
  virtual int f1() { return 1; }
  virtual int f2() { return 2; }
  virtual int f3() { return 3; }
  virtual int f4() { return 4; }
  virtual int f5() { return 5; }
  virtual int f6() { return 6; }
  virtual int read() { return 7; }  // nl_code takes this place
  virtual bool name(int file, char* to, int room) {
    if (file < 0 || static_cast<std::size_t>(file) >= g_files.size()) return false;
    const auto& name = g_files[static_cast<std::size_t>(file)].name;
    return !strncpy_s(to, static_cast<std::size_t>(room), name.c_str(), _TRUNCATE);
  }
  virtual int f9() { return 9; }
  virtual int f10() { return 10; }
  virtual int f11() { return 11; }
  unsigned char fields[0x140]{};
};

namespace {
CZipPackFile g_archive;
unsigned g_base = 0x28, g_place = 0xa0;

template <class T>
void put(unsigned offset, T value) {
  std::memcpy(reinterpret_cast<char*>(&g_archive) + offset, &value, sizeof(value));
}
void tell() {
  put(g_base, fake_files::kBegin);
  put(g_place, g_list.data());
  put(g_place + 16, static_cast<int>(g_list.size()));
}

int read_archive(void*, int file, void* to, int room, int bytes, std::int64_t at) {
  const Packed& entry = g_list[static_cast<std::size_t>(file)];
  File& of = g_files[static_cast<std::size_t>(file)];
  const auto from = static_cast<unsigned>(at - fake_files::kBegin - entry.start);
  const int wanted = room < 0 ? bytes : (std::min)(bytes, room);
  if (entry.method == fake_files::kLzma) {
    for (int now = ++g_now, most = g_most; now > most && !g_most.compare_exchange_weak(most, now);) {}
    ++of.unpacked;
    ++t_unpacked;
    std::vector<unsigned char> all(entry.size);
    for (unsigned i = 0; i < entry.size; ++i) all[i] = fake_files::byte_of(file, i);
    if (g_pause) Sleep(g_pause);
    --g_now;
    if (of.broken) return 3;
    std::memcpy(to, all.data() + from, static_cast<std::size_t>(wanted));
  } else {
    auto* const out = static_cast<unsigned char*>(to);
    for (int i = 0; i < wanted; ++i) out[i] = fake_files::byte_of(file, from + static_cast<unsigned>(i));
  }
  return wanted;
}

struct Handle {
  int file;
  unsigned at;
};
class FileSystem {
 public:
  virtual int Read(void* to, int bytes, void* handle) {
    auto* const h = static_cast<Handle*>(handle);
    const Packed& entry = g_list[static_cast<std::size_t>(h->file)];
    bytes = (std::min)(bytes, static_cast<int>(entry.size - h->at));
    int got = bytes;
    if (g_files[static_cast<std::size_t>(h->file)].elsewhere) {
      std::memset(to, 0xee, static_cast<std::size_t>(bytes));  // a loose file of the same name
    } else {
      const auto read = reinterpret_cast<fake_files::Read>((*reinterpret_cast<void***>(&g_archive))[7]);
      got = read(&g_archive, h->file, to, bytes, bytes, fake_files::kBegin + entry.start + h->at);
    }
    h->at += static_cast<unsigned>(got);
    return got;
  }
  virtual int Write(const void*, int, void*) { return 0; }
  virtual void* Open(const char* name, const char*, const char* path) {
    if (std::strcmp(path, "GAME")) return nullptr;
    const auto wanted = plain(name);
    for (std::size_t i = 0; i < g_files.size(); ++i)
      if (plain(g_files[i].name.c_str()) == wanted) return new Handle{static_cast<int>(i), 0};
    return nullptr;
  }
  virtual void Close(void* handle) { delete static_cast<Handle*>(handle); }
  virtual void Seek(void* handle, int at, int) { static_cast<Handle*>(handle)->at = static_cast<unsigned>(at); }
  virtual unsigned Tell(void* handle) { return static_cast<Handle*>(handle)->at; }
  virtual unsigned SizeOfName(const char*, const char*) { return 0; }
  virtual unsigned Size(void* handle) {
    return g_list[static_cast<std::size_t>(static_cast<Handle*>(handle)->file)].size;
  }
} g_system;
}  // namespace

#pragma section(".nlcode", execute, read)
// jmp [read_archive]; at 4bh: sub rbp, [rcx + base]; cmp qword ptr [rcx + 0e0h], 0; at 280h: the look at a file's entry.
__declspec(allocate(".nlcode")) alignas(4096) unsigned char g_code[4096] = {0xff, 0x25, 0, 0, 0, 0};

// The compiler takes what lies in such a section for constant.
void write(std::size_t at, const void* from, std::size_t size) {
  for (std::size_t i = 0; i < size; ++i) const_cast<volatile unsigned char*>(g_code)[at + i] = static_cast<const unsigned char*>(from)[i];
}

EXPORT unsigned char* nl_code() { return g_code; }
EXPORT void** nl_table() { return *reinterpret_cast<void***>(&g_archive); }
EXPORT void* nl_archive() { return &g_archive; }
EXPORT void nl_layout(unsigned base, unsigned list) {
  std::memset(g_archive.fields, 0, sizeof(g_archive.fields));
  g_base = base;
  g_place = list;
  const unsigned char first[] = {0x48, 0x2b, 0x69, static_cast<unsigned char>(base),
                                 0x48, 0x83, 0xb9, 0xe0, 0, 0, 0, 0};
  const unsigned char entry[] = {0x48, 0x8b, 0x86, static_cast<unsigned char>(list), 0, 0, 0, 0x49, 0x8b, 0xce,
                                 0x48, 0xc1, 0xe1, 0x05, 0x66, 0x83, 0x7c, 0x01, 0x14, 0x0e, 0x0f, 0x85, 0x43, 0x01, 0, 0,
                                 0x0f, 0x10, 0x0c, 0x01, 0x66, 0x48, 0x0f, 0x7e, 0xcb, 0x48, 0x8b, 0xcb, 0x48, 0xc1, 0xe9, 0x20};
  write(0x4b, first, sizeof(first));
  write(0x280, entry, sizeof(entry));
  tell();
}
EXPORT void nl_clear() {
  g_list.clear();
  g_files.clear();
  g_most = 0;
  g_pause = 0;
  tell();
}
EXPORT int nl_add(const char* name, unsigned size, int method) {
  const auto start = g_list.empty() ? 30 : g_list.back().start + g_list.back().size + 40;
  const auto place = static_cast<int>(g_list.size());
  std::uint32_t hash = 2166136261u;
  for (const char* c = name; *c; ++c) hash = (hash ^ static_cast<unsigned char>(*c)) * 16777619u;
  g_list.push_back({start, size, size / 4, hash, 0xffff, 0, static_cast<std::uint16_t>(method), 0, 0});
  g_files.emplace_back().name = name;
  tell();
  return place;
}
EXPORT int nl_unpacked(int file) { return g_files[static_cast<std::size_t>(file)].unpacked; }
EXPORT unsigned nl_size(int file) { return g_list[static_cast<std::size_t>(file)].size; }
EXPORT int nl_elsewhere(int file) { return g_files[static_cast<std::size_t>(file)].elsewhere = true; }
EXPORT int nl_broken(int file) { return g_files[static_cast<std::size_t>(file)].broken = true; }
EXPORT int nl_at_once() { return g_most; }
EXPORT int nl_here() { return t_unpacked; }
EXPORT void nl_pause(unsigned milliseconds) { g_pause = milliseconds; }
EXPORT void* CreateInterface(const char* name, int*) {
  return std::strcmp(name, "VBaseFileSystem011") ? nullptr : &g_system;
}

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, void*) {
  if (reason != DLL_PROCESS_ATTACH) return TRUE;
  DWORD old = 0;
  void** const table = nl_table();
  if (!VirtualProtect(g_code, sizeof(g_code), PAGE_EXECUTE_READWRITE, &old) ||
      !VirtualProtect(table, 12 * sizeof(void*), PAGE_READWRITE, &old))
    return FALSE;
  const auto to = &read_archive;
  write(6, &to, sizeof(to));
  table[7] = g_code;
  nl_layout(0x28, 0xa0);
  return TRUE;
}
