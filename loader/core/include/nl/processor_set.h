#pragma once
#include "nl/config.h"
#include <windows.h>
#include <cstdint>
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
  static Api system();
};
// Only the current process. No affinity mask, thread handles, saved topology or reapplication.
std::string configure(config::ProcessorSet setting, const Api& api);
}
