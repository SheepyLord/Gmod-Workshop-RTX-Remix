#include "nl/processor_set.h"
#include <algorithm>
#include <bit>
#include <cstddef>
#include <map>
#include <set>

namespace nl::processor_set {
namespace {
using Position = std::pair<WORD, BYTE>;
constexpr char invalid[] = "processor set: Windows scheduling (inconsistent processor topology)";
struct Group {
  std::set<Position> cores;
  std::vector<ULONG> ids;
  BYTE efficiency = 0;
  Position first{WORD{0xffff}, BYTE{0xff}};
  DWORD bytes = 0;
};
bool better(const Group& a, const Group& b) {
  const auto lhs = std::uint64_t(a.bytes) * b.cores.size();
  const auto rhs = std::uint64_t(b.bytes) * a.cores.size();
  if (lhs != rhs) return lhs > rhs;
  if (a.efficiency != b.efficiency) return a.efficiency > b.efficiency;
  if (a.cores.size() != b.cores.size()) return a.cores.size() > b.cores.size();
  return a.first < b.first;
}
constexpr ULONG limit = 8 * 1024 * 1024;
template<class Query>
bool records(Query query, std::vector<unsigned char>& buffer) {
  ULONG bytes = 0;
  if (query(nullptr, &bytes) || GetLastError() != ERROR_INSUFFICIENT_BUFFER || !bytes || bytes > limit) return false;
  buffer.resize(bytes);
  if (!query(buffer.data(), &bytes) || !bytes || bytes > buffer.size()) return false;
  buffer.resize(bytes);
  return true;
}
bool topology(const Api& api, std::vector<Cpu>& cpus, std::vector<Cache>& caches) {
  std::vector<unsigned char> data;
  if (!records([&](void* p, ULONG* n) { return api.cpus(static_cast<PSYSTEM_CPU_SET_INFORMATION>(p),
                   p ? *n : 0, n, GetCurrentProcess(), 0); }, data)) return false;
  for (size_t pos = 0; pos < data.size();) {
    if (data.size() - pos < sizeof(SYSTEM_CPU_SET_INFORMATION)) return false;
    const auto& row = *reinterpret_cast<const SYSTEM_CPU_SET_INFORMATION*>(data.data() + pos);
    if (row.Size < sizeof(row) || row.Size > data.size() - pos || row.Size % alignof(SYSTEM_CPU_SET_INFORMATION) ||
        row.Type != CpuSetInformation) return false;
    const auto& cpu = row.CpuSet;
    if (cpu.RealTime || (cpu.Allocated && !cpu.AllocatedToTargetProcess)) return false;
    cpus.push_back({cpu.Id, cpu.Group, cpu.LogicalProcessorIndex, cpu.CoreIndex, cpu.EfficiencyClass});
    pos += row.Size;
  }
  if (!records([&](void* p, ULONG* n) { return api.caches(RelationCache,
                    static_cast<PSYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX>(p), n); }, data)) return false;
  constexpr size_t header = offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Cache.GroupMasks);
  for (size_t pos = 0; pos < data.size();) {
    if (data.size() - pos < header) return false;
    const auto& row = *reinterpret_cast<const SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX*>(data.data() + pos);
    if (row.Relationship != RelationCache || row.Size < header || row.Size > data.size() - pos ||
        row.Size % alignof(GROUP_AFFINITY)) return false;
    const auto& c = row.Cache;
    // Older Windows describes one GroupMask and leaves today's GroupCount reserved (zero).
    const unsigned count = c.GroupCount ? c.GroupCount : 1;
    if (count > (row.Size - header) / sizeof(GROUP_AFFINITY)) return false;
    if (c.Type == CacheUnified || c.Type == CacheData) {
      Cache cache{c.Level, c.CacheSize, {}};
      for (unsigned i = 0; i < count; ++i) cache.masks.push_back({c.GroupMasks[i].Group, c.GroupMasks[i].Mask});
      caches.push_back(std::move(cache));
    } else if (c.Type != CacheInstruction && c.Type != CacheTrace) return false;
    pos += row.Size;
  }
  return true;
}
}

Choice choose(const std::vector<Cpu>& cpus, const std::vector<Cache>& caches) {
  if (cpus.empty() || cpus.size() > 65536 || caches.empty()) return {{}, invalid};
  std::map<Position, size_t> positions;
  std::set<ULONG> ids;
  for (size_t i = 0; i < cpus.size(); ++i) {
    const auto& cpu = cpus[i];
    if (cpu.index >= 64 || !positions.emplace(Position{cpu.group, cpu.index}, i).second || !ids.insert(cpu.id).second)
      return {{}, invalid};
  }
  struct Last { BYTE level = 0; size_t cache = 0; bool overlap = false; };
  std::vector<Last> last(cpus.size());
  for (size_t i = 0; i < caches.size(); ++i) {
    const auto& cache = caches[i];
    if (!cache.level || !cache.bytes || cache.masks.empty()) return {{}, invalid};
    for (auto [group, bits] : cache.masks) {
      if (!bits) return {{}, invalid};
      while (bits) {
        const auto found = positions.find({group, static_cast<BYTE>(std::countr_zero(bits))});
        if (found == positions.end()) return {{}, invalid};
        auto& entry = last[found->second];
        if (entry.level == cache.level) entry.overlap = true;
        if (entry.level < cache.level) entry = {cache.level, i, false};
        bits &= bits - 1;
      }
    }
  }
  std::map<size_t, Group> groups;
  std::map<Position, std::pair<size_t, BYTE>> siblings;
  for (size_t i = 0; i < cpus.size(); ++i) {
    const auto& cpu = cpus[i];
    const auto& entry = last[i];
    if (!entry.level || entry.overlap) return {{}, invalid};
    const Position core{cpu.group, cpu.core};
    const auto identity = std::pair{entry.cache, cpu.efficiency};
    if (siblings.emplace(core, identity).first->second != identity) return {{}, invalid};
    auto& group = groups[entry.cache];
    group.cores.insert(core);
    group.bytes = caches[entry.cache].bytes;
    group.efficiency = std::max(group.efficiency, cpu.efficiency);
    group.first = std::min(group.first, Position{cpu.group, cpu.index});
    group.ids.push_back(cpu.id);
  }
  if (groups.size() < 2) return {{}, "processor set: Windows scheduling (one last-level cache)"};
  const Group* best = nullptr;
  for (const auto& [index, group] : groups) {
    size_t members = 0;
    for (const auto& mask : caches[index].masks) members += std::popcount(mask.bits);
    if (members != group.ids.size()) return {{}, invalid};
    if (!best || better(group, *best)) best = &group;
  }
  if (best->cores.size() < 4) return {{}, "processor set: Windows scheduling (chosen cache has fewer than four cores)"};
  auto selected = best->ids;
  std::sort(selected.begin(), selected.end());
  return {selected, "processor set: one-cache, asked Windows to prefer " + std::to_string(selected.size()) + " of " +
          std::to_string(cpus.size()) + " logical processors (" + std::to_string(best->cores.size()) +
          " cores); Windows may not follow it"};
}

std::optional<WORD> unreachable_group(const std::vector<Cpu>& cpus, const std::vector<ULONG>& ids, DWORD build,
                                      const std::vector<WORD>& process_groups) {
  std::set<WORD> all, chosen;
  for (const auto& cpu : cpus) {
    all.insert(cpu.group);
    if (std::find(ids.begin(), ids.end(), cpu.id) != ids.end()) chosen.insert(cpu.group);
  }
  if (all.size() < 2 || chosen.empty()) return {};
  // Windows 11 and Server 2022 let a process's threads run in every group. An unknown build counts as older.
  if (build >= 20348) return {};
  // Older Windows: the game's threads stay in the process's one group. A choice elsewhere would be ignored.
  if (process_groups.size() == 1 && chosen.size() == 1 && *chosen.begin() == process_groups.front()) return {};
  return *chosen.begin();
}

namespace {
// RtlGetVersion reports the real build whatever the executable's manifest says (GetVersionEx does not).
DWORD windows_build() {
  using Query = LONG (WINAPI*)(OSVERSIONINFOW*);
  const auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion"));
  OSVERSIONINFOW info{};
  info.dwOSVersionInfoSize = sizeof(info);
  return query && query(&info) == 0 ? info.dwBuildNumber : 0;
}
}
Api Api::system() {
  const auto kernel = GetModuleHandleW(L"kernel32.dll");
  return {reinterpret_cast<decltype(caches)>(GetProcAddress(kernel, "GetLogicalProcessorInformationEx")),
          reinterpret_cast<decltype(cpus)>(GetProcAddress(kernel, "GetSystemCpuSetInformation")),
          reinterpret_cast<decltype(defaults)>(GetProcAddress(kernel, "GetProcessDefaultCpuSets")),
          reinterpret_cast<decltype(apply)>(GetProcAddress(kernel, "SetProcessDefaultCpuSets")),
          reinterpret_cast<decltype(groups)>(GetProcAddress(kernel, "GetProcessGroupAffinity")),
          windows_build()};
}
std::string configure(config::ProcessorSet setting, const Api& api) {
  if (setting == config::ProcessorSet::off) return "processor set: off (Windows scheduling)";
  if (!api.caches || !api.cpus || !api.defaults || !api.apply)
    return "processor set: Windows scheduling (CPU set APIs unavailable)";
  ULONG existing = 0;
  const BOOL checked = api.defaults(GetCurrentProcess(), nullptr, 0, &existing);
  if (existing) return "processor set: existing process CPU sets kept";
  if (!checked) return "processor set: Windows scheduling (could not read process CPU sets)";
  std::vector<Cpu> cpus;
  std::vector<Cache> caches;
  if (!topology(api, cpus, caches)) return "processor set: Windows scheduling (topology unavailable or changed)";
  const auto choice = choose(cpus, caches);
  if (choice.ids.empty()) return choice.note;
  // M-2: no request where it cannot take effect.
  std::vector<WORD> process_groups;
  if (api.groups) {
    USHORT count = 4;
    std::vector<USHORT> groups(count);
    if (api.groups(GetCurrentProcess(), &count, groups.data())) process_groups.assign(groups.begin(), groups.begin() + count);
  }
  if (const auto group = unreachable_group(cpus, choice.ids, api.build, process_groups))
    return "processor set: Windows scheduling (the chosen cache is in processor group " + std::to_string(*group) +
           ", where this Windows does not run the game's threads)";
  if (!api.apply(GetCurrentProcess(), choice.ids.data(), static_cast<ULONG>(choice.ids.size())))
    return "processor set: Windows scheduling (Windows declined the requested CPU sets)";
  return choice.note;
}
}
