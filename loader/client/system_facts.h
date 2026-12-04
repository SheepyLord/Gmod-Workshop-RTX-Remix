#pragma once
// ADR 0335: what the companion's menu compares with RTX Remix's minimum specification
// (lua/nativeloader/menu/requirements.lua): the Windows build, the processor, the installed memory and the graphics
// adapters. The loader's start-up report has only the video and usable memory; menu Lua has none of the rest. Read
// only when the menu script asks; nothing here writes anything.
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace nl::client {

struct WindowsFacts {
  unsigned major = 0;  // RtlGetVersion: the real version, whatever the game's manifest says
  unsigned minor = 0;
  unsigned build = 0;  // 22000 and later is Windows 11
};

struct ProcessorFacts {
  std::string name;    // the brand string, as Windows' System page shows it (spaces trimmed), or empty
  std::string vendor;  // "GenuineIntel", "AuthenticAMD", ..., or empty
  unsigned family = 0; // CPUID's display family (base family, plus the extended family when the base is 15)
  unsigned model = 0;  // CPUID's display model (with the extended model for families 6 and 15 and later)
  unsigned cores = 0;  // physical cores, or 0 when Windows cannot tell
  unsigned threads = 0;// logical processors in every group
};

struct MemoryFacts {
  std::uint64_t installed = 0;  // bytes of installed memory (the firmware's tables), or 0 when Windows cannot tell
  std::uint64_t usable = 0;     // bytes Windows can use (what the loader's report calls ram_mib)
};

struct GraphicsFacts {
  std::string name;              // the adapter's description (UTF-8)
  unsigned vendor = 0;           // PCI vendor: 0x10DE NVIDIA, 0x1002 AMD, 0x8086 Intel
  std::uint64_t dedicated = 0;   // bytes of dedicated video memory, as DXGI reports it
};

struct SystemFacts {
  WindowsFacts windows;
  ProcessorFacts processor;
  MemoryFacts memory;
  std::vector<GraphicsFacts> graphics;  // hardware adapters, in DXGI's order; software adapters left out
};

// CPUID leaf 1's EAX, decoded as Intel and AMD document it.
unsigned cpuid_family(std::uint32_t eax);
unsigned cpuid_model(std::uint32_t eax);
// The 48 bytes of CPUID leaves 0x80000002-0x80000004: up to the first NUL, spaces at both ends trimmed.
std::string brand_string(std::string_view bytes);
// Physical cores in GetLogicalProcessorInformationEx(RelationProcessorCore)'s buffer: one record per core.
unsigned count_cores(const unsigned char* buffer, std::size_t size);

// This computer, read now. Never throws; a fact Windows cannot give stays empty or 0.
SystemFacts system_facts() noexcept;

}  // namespace nl::client
