#include "system_facts.h"

#include "nl/activate.h"

#include <windows.h>
#include <intrin.h>

#include <array>
#include <cstddef>
#include <cstring>
#include <limits>

namespace nl::client {

unsigned cpuid_family(std::uint32_t eax) {
  const unsigned base = (eax >> 8) & 0xFu;
  return base == 0xFu ? base + ((eax >> 20) & 0xFFu) : base;
}

unsigned cpuid_model(std::uint32_t eax) {
  const unsigned base = (eax >> 4) & 0xFu;
  const unsigned family = (eax >> 8) & 0xFu;
  return family == 0x6u || family == 0xFu ? base + (((eax >> 16) & 0xFu) << 4) : base;
}

std::string brand_string(std::string_view bytes) {
  const auto end = bytes.find('\0');
  if (end != std::string_view::npos) bytes = bytes.substr(0, end);
  const auto first = bytes.find_first_not_of(' ');
  if (first == std::string_view::npos) return {};
  const auto last = bytes.find_last_not_of(' ');
  return std::string(bytes.substr(first, last - first + 1));
}

unsigned count_cores(const unsigned char* buffer, std::size_t size) {
  // Each record starts with its LOGICAL_PROCESSOR_RELATIONSHIP and its own size in bytes.
  constexpr std::size_t header = offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Processor);
  unsigned cores = 0;
  std::size_t offset = 0;
  while (buffer && size >= header && offset <= size - header) {
    LOGICAL_PROCESSOR_RELATIONSHIP relationship{};
    DWORD record = 0;
    std::memcpy(&relationship, buffer + offset, sizeof relationship);
    std::memcpy(&record, buffer + offset + offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Size), sizeof record);
    if (record < header || record > size - offset) break;  // a record that would loop or run past the buffer
    if (relationship == RelationProcessorCore) ++cores;
    offset += record;
  }
  return cores;
}

namespace {
WindowsFacts windows_version() {
  WindowsFacts out;
  using GetVersion = LONG(WINAPI*)(OSVERSIONINFOW*);
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  const auto get = ntdll ? reinterpret_cast<GetVersion>(GetProcAddress(ntdll, "RtlGetVersion")) : nullptr;
  OSVERSIONINFOW version{};
  version.dwOSVersionInfoSize = sizeof version;
  if (get && get(&version) == 0) out = {version.dwMajorVersion, version.dwMinorVersion, version.dwBuildNumber};
  return out;
}

ProcessorFacts processor() {
  ProcessorFacts out;
  std::array<int, 4> registers{};  // EAX, EBX, ECX, EDX
  __cpuid(registers.data(), 0);
  const auto highest = static_cast<unsigned>(registers[0]);
  std::array<char, 12> vendor{};
  std::memcpy(vendor.data(), &registers[1], 4);
  std::memcpy(vendor.data() + 4, &registers[3], 4);
  std::memcpy(vendor.data() + 8, &registers[2], 4);
  out.vendor = brand_string(std::string_view(vendor.data(), vendor.size()));
  if (highest >= 1) {
    __cpuid(registers.data(), 1);
    out.family = cpuid_family(static_cast<std::uint32_t>(registers[0]));
    out.model = cpuid_model(static_cast<std::uint32_t>(registers[0]));
  }
  __cpuid(registers.data(), static_cast<int>(0x80000000u));
  if (static_cast<unsigned>(registers[0]) >= 0x80000004u) {
    std::array<char, 48> brand{};
    for (unsigned i = 0; i < 3; ++i) {
      __cpuid(registers.data(), static_cast<int>(0x80000002u + i));
      std::memcpy(brand.data() + i * 16, registers.data(), 16);
    }
    out.name = brand_string(std::string_view(brand.data(), brand.size()));
  }
  out.threads = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
  DWORD length = 0;
  if (!GetLogicalProcessorInformationEx(RelationProcessorCore, nullptr, &length) &&
      GetLastError() == ERROR_INSUFFICIENT_BUFFER && length) {
    std::vector<unsigned char> buffer(length);
    if (GetLogicalProcessorInformationEx(RelationProcessorCore,
                                         reinterpret_cast<PSYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX>(buffer.data()), &length))
      out.cores = count_cores(buffer.data(), length);
  }
  return out;
}

MemoryFacts memory() {
  MemoryFacts out;
  ULONGLONG kilobytes = 0;
  if (GetPhysicallyInstalledSystemMemory(&kilobytes))
    out.installed = kilobytes > std::numeric_limits<std::uint64_t>::max() / 1024 ? std::numeric_limits<std::uint64_t>::max()
                                                                                  : kilobytes * 1024;
  out.usable = nl::activate::physical_memory();
  return out;
}
}  // namespace

SystemFacts system_facts() noexcept {
  SystemFacts facts;
  try { facts.windows = windows_version(); } catch (...) { }
  try { facts.processor = processor(); } catch (...) { }
  try { facts.memory = memory(); } catch (...) { }
  try {
    for (auto& adapter : nl::activate::graphics_adapters())
      facts.graphics.push_back({std::move(adapter.description), adapter.vendor, adapter.dedicated_video_memory});
  } catch (...) { }
  return facts;
}

}  // namespace nl::client
