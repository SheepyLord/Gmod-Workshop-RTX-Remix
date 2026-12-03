#include "nl/processor_set.h"
#include "nl_test.h"
#include <cstddef>
#include <cstring>

namespace {
using namespace nl::processor_set;
struct Fixture {
  std::vector<Cpu> cpus;
  std::vector<Cache> caches;
  void add(WORD group, BYTE first, BYTE cores, BYTE threads, DWORD mib, BYTE efficiency = 0) {
    std::uint64_t mask = 0;
    for (unsigned i = 0; i < static_cast<unsigned>(cores) * threads; ++i) {
      const auto index = static_cast<BYTE>(first + i);
      cpus.push_back({static_cast<ULONG>(cpus.size() + 300), group, index,
                      static_cast<BYTE>(first + i / threads), efficiency});
      mask |= 1ull << index;
    }
    caches.push_back({3, mib << 20, {{group, mask}}});
  }
  Choice result() const { return choose(cpus, caches); }
};
}

TEST_CASE("processor set: last-level cache, cache per core, efficiency, size and stable tie") {
  Fixture f;
  f.add(0, 0, 4, 2, 16);
  CHECK(f.result().ids.empty());
  f.add(0, 8, 4, 2, 16);
  const auto equal = f.result();
  REQUIRE(equal.ids.size() == 8);
  CHECK(equal.ids.front() == 300 && equal.note.find("8 of 16") != equal.note.npos);
  std::swap(f.caches[0], f.caches[1]);
  CHECK(f.result().ids == equal.ids);
  f.caches[0].bytes *= 3;
  REQUIRE(f.result().ids.size() == 8);
  CHECK(f.result().ids.front() == 308);
  f.caches[0].bytes /= 3;
  for (auto& cpu : f.cpus) if (cpu.core == 8) cpu.efficiency = 1;
  REQUIRE(f.result().ids.size() == 8);
  CHECK(f.result().ids.front() == 308);  // highest efficiency class present in a mixed cache
  for (auto& cpu : f.cpus) if (cpu.index >= 8) cpu.efficiency = 1;
  CHECK(f.result().ids.front() == 308);
  f.add(0, 16, 6, 1, 24, 1);  // same bytes/core and class, six physical cores without SMT
  REQUIRE(f.result().ids.size() == 6);
  CHECK(f.result().ids.front() == 316);
  f.caches.push_back({2, 1u << 20, {{0, 3}}});  // a private lower cache does not compete
  CHECK(f.result().ids.size() == 6);
}

TEST_CASE("processor set: processor groups and invalid topology") {
  Fixture f;
  f.add(0, 0, 32, 2, 64);
  f.add(1, 0, 4, 2, 16);
  const auto chosen = f.result();
  REQUIRE(chosen.ids.size() == 8);
  CHECK(chosen.ids.front() == 364 && chosen.note.find("8 of 72") != chosen.note.npos);
  f.caches[0].masks.push_back(f.caches[1].masks[0]);
  CHECK(f.result().ids.empty());  // overlapping last caches
  f.caches.pop_back();
  CHECK(f.result().ids.empty());  // a single cache crosses groups
  Fixture g;
  g.add(0, 0, 4, 1, 8);
  g.add(0, 4, 3, 2, 48);
  CHECK(g.result().ids.empty());  // the best group has only three physical cores
  g.cpus.back().id = g.cpus.front().id;
  CHECK(g.result().ids.empty());
  g.cpus.clear();
  CHECK(g.result().ids.empty());
  CHECK(choose({}, {}).ids.empty());
}

TEST_CASE("processor set: absent Windows APIs and off leave the process untouched") {
  using nl::config::ProcessorSet;
  CHECK(configure(ProcessorSet::off, {}).find("off") != std::string::npos);
  CHECK(configure(ProcessorSet::one_cache, {}).find("APIs unavailable") != std::string::npos);
}

namespace {
bool truncate_cache;
ULONG existing_defaults;
std::vector<ULONG> applied;
BOOL WINAPI fake_cpus(PSYSTEM_CPU_SET_INFORMATION out, ULONG capacity, PULONG used, HANDLE process, ULONG flags) {
  CHECK(process == GetCurrentProcess() && flags == 0);
  *used = 8 * sizeof(*out);
  if (capacity < *used) { SetLastError(ERROR_INSUFFICIENT_BUFFER); return FALSE; }
  for (BYTE i = 0; i < 8; ++i) {
    auto& row = out[i];
    row = {};
    row.Size = sizeof(row);
    row.Type = CpuSetInformation;
    row.CpuSet.Id = 101 + i;
    row.CpuSet.Group = i / 4;
    row.CpuSet.CoreIndex = row.CpuSet.LogicalProcessorIndex = i % 4;
  }
  return TRUE;
}
BOOL WINAPI fake_caches(LOGICAL_PROCESSOR_RELATIONSHIP kind, PSYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX out, PDWORD used) {
  CHECK(kind == RelationCache);
  constexpr DWORD size = offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Cache.GroupMasks) + sizeof(GROUP_AFFINITY);
  if (!out) { *used = 2 * size; SetLastError(ERROR_INSUFFICIENT_BUFFER); return FALSE; }
  for (WORD i = 0; i < 2; ++i) {
    auto p = reinterpret_cast<PSYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX>(reinterpret_cast<unsigned char*>(out) + i * size);
    std::memset(p, 0, size);
    p->Size = truncate_cache ? size - 1 : size;
    p->Relationship = RelationCache;
    p->Cache.Level = 3;
    p->Cache.Type = CacheUnified;
    p->Cache.CacheSize = (i + 1u) << 22;
    p->Cache.GroupCount = i;  // the old single-mask form and today's explicit count
    p->Cache.GroupMask.Group = i;
    p->Cache.GroupMask.Mask = 15;
  }
  return TRUE;
}
BOOL WINAPI fake_defaults(HANDLE, PULONG, ULONG, PULONG used) { *used = existing_defaults; return !*used; }
BOOL WINAPI fake_apply(HANDLE process, const ULONG* ids, ULONG count) {
  CHECK(process == GetCurrentProcess());
  applied.assign(ids, ids + count);
  return TRUE;
}
}
TEST_CASE("processor set: checked Windows records select IDs once and preserve a user's preference") {
  const Api api{fake_caches, fake_cpus, fake_defaults, fake_apply};
  using nl::config::ProcessorSet;
  truncate_cache = false;
  existing_defaults = 0;
  applied.clear();
  const auto note = configure(ProcessorSet::one_cache, api);
  CHECK(note.find("4 of 8") != note.npos);
  CHECK(applied == std::vector<ULONG>({105, 106, 107, 108}));
  applied.clear();
  existing_defaults = 2;
  CHECK(configure(ProcessorSet::one_cache, api).find("existing") != note.npos);
  CHECK(applied.empty());
  existing_defaults = 0;
  truncate_cache = true;
  CHECK(configure(ProcessorSet::one_cache, api).find("topology") != note.npos);
  CHECK(applied.empty());
}
