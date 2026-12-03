#pragma once
#include "nl/config.h"
#include <windows.h>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace nl::processor_set {
struct Cpu {
  ULONG id;
  WORD group;
  BYTE index, core, efficiency;
};
struct Mask { WORD group; std::uint64_t bits; };
struct Cache { BYTE level; DWORD bytes; std::vector<Mask> masks; };
struct Choice {
  std::vector<ULONG> ids;
  std::string note;
};
Choice choose(const std::vector<Cpu>& cpus, const std::vector<Cache>& caches);

struct Api {
  decltype(&GetLogicalProcessorInformationEx) caches{};
  decltype(&GetSystemCpuSetInformation) cpus{};
  decltype(&GetProcessDefaultCpuSets) defaults{};
  decltype(&SetProcessDefaultCpuSets) apply{};
  decltype(&GetProcessGroupAffinity) groups{};
  // Windows' build number, 0 when unknown. Before build 20348 (Windows 11, Server 2022) a process runs in one
  // processor group, and CPU sets of another group cannot take effect.
  DWORD build = 0;
  static Api system();
};
// The group a choice lies in when a Windows that keeps a process in one processor group would never schedule the game
// there; empty when the request can take effect (one group, a choice in the process's group, or Windows 11).
std::optional<WORD> unreachable_group(const std::vector<Cpu>& cpus, const std::vector<ULONG>& ids, DWORD build,
                                      const std::vector<WORD>& process_groups);
// Only the current process. No affinity mask, thread handles, saved topology or reapplication.
std::string configure(config::ProcessorSet setting, const Api& api);
}
