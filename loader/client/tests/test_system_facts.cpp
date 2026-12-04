#include "system_facts.h"
#include "nl/fs.h"
#include "nl_test.h"

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

namespace {
std::string module_source() { return nl::fs::read_file(NL_CLIENT_MODULE_SOURCE, std::size_t{1} << 20); }
std::string body(const std::string& text, std::string_view signature) {
  const auto begin = text.find(signature);
  if (begin == std::string::npos) return {};
  const auto end = text.find("\n}", begin + signature.size());
  return text.substr(begin, end == std::string::npos ? std::string::npos : end - begin);
}
// A record of GetLogicalProcessorInformationEx's buffer: its relationship and its size; the rest stays zero.
void record(std::vector<unsigned char>& buffer, LOGICAL_PROCESSOR_RELATIONSHIP relationship, DWORD size) {
  const auto at = buffer.size();
  buffer.resize(at + (size < 8 ? 8 : size));
  std::memcpy(buffer.data() + at, &relationship, sizeof relationship);
  std::memcpy(buffer.data() + at + offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Size), &size, sizeof size);
}
}  // namespace

TEST_CASE("system facts: CPUID's family and model as Intel and AMD document them (ADR 0335)") {
  // AMD Ryzen 5 5600X (Zen 3): base family 15 + extended 10 = 25 (0x19), model 0x21.
  CHECK(nl::client::cpuid_family(0x00A20F10u) == 25);
  CHECK(nl::client::cpuid_model(0x00A20F10u) == 0x21);
  // AMD Ryzen 5 3600 (Zen 2): family 23 (0x17), model 0x71.
  CHECK(nl::client::cpuid_family(0x00870F10u) == 23);
  CHECK(nl::client::cpuid_model(0x00870F10u) == 0x71);
  // Intel Core i5-10600K (Comet Lake): family 6, model 0xA5 (the extended model counts for family 6).
  CHECK(nl::client::cpuid_family(0x000A0655u) == 6);
  CHECK(nl::client::cpuid_model(0x000A0655u) == 0xA5);
  // A family-5 Pentium: neither extension applies.
  CHECK(nl::client::cpuid_family(0x00F00543u) == 5);
  CHECK(nl::client::cpuid_model(0x00F00543u) == 4);
}

TEST_CASE("system facts: the brand string as Windows shows it") {
  const std::string padded = std::string("  Intel(R) Core(TM) i5-10600K CPU @ 4.10GHz") + std::string(5, '\0');
  CHECK(nl::client::brand_string(padded) == "Intel(R) Core(TM) i5-10600K CPU @ 4.10GHz");
  CHECK(nl::client::brand_string("AMD Ryzen 5 5600X 6-Core Processor             ") == "AMD Ryzen 5 5600X 6-Core Processor");
  CHECK(nl::client::brand_string(std::string_view("Name\0garbage after", 18)) == "Name");
  CHECK(nl::client::brand_string("      ").empty());
  CHECK(nl::client::brand_string(std::string(48, '\0')).empty());
}

TEST_CASE("system facts: physical cores are the processor-core records, and a bad record ends the count") {
  std::vector<unsigned char> buffer;
  record(buffer, RelationProcessorCore, 48);
  record(buffer, RelationCache, 56);
  record(buffer, RelationProcessorCore, 48);
  CHECK(nl::client::count_cores(buffer.data(), buffer.size()) == 2);
  CHECK(nl::client::count_cores(buffer.data(), 48 + 56) == 1);  // a buffer cut after the second record
  CHECK(nl::client::count_cores(buffer.data(), 0) == 0);
  CHECK(nl::client::count_cores(nullptr, 100) == 0);
  // A record that claims no size would never end the walk; one that claims more than is left runs past the buffer.
  std::vector<unsigned char> stuck;
  record(stuck, RelationProcessorCore, 48);
  record(stuck, RelationProcessorCore, 0);
  record(stuck, RelationProcessorCore, 48);
  CHECK(nl::client::count_cores(stuck.data(), stuck.size()) == 1);
  std::vector<unsigned char> past;
  record(past, RelationProcessorCore, 48);
  record(past, RelationProcessorCore, 48);
  const DWORD huge = 4096;
  std::memcpy(past.data() + 48 + offsetof(SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX, Size), &huge, sizeof huge);
  CHECK(nl::client::count_cores(past.data(), past.size()) == 1);
}

TEST_CASE("system facts: this computer, read now") {
  const auto facts = nl::client::system_facts();
  CHECK(facts.windows.major >= 10);
  CHECK(facts.windows.build > 0);
  CHECK(!facts.processor.name.empty());
  CHECK(!facts.processor.vendor.empty());
  CHECK(facts.processor.family > 0);
  CHECK(facts.processor.threads >= 1);
  CHECK(facts.processor.cores >= 1);
  CHECK(facts.processor.cores <= facts.processor.threads);
  CHECK(facts.memory.usable > 0);
  // The firmware's installed total is at least what Windows can use (a virtual machine may not report it).
  if (facts.memory.installed) CHECK(facts.memory.installed >= facts.memory.usable);
  for (const auto& adapter : facts.graphics) CHECK(adapter.vendor != 0);
}

TEST_CASE("client module: system answers in the menu realm only and is offered with the menu helpers (ADR 0335)") {
  const auto text = module_source();
  const auto api = body(text, "LUA_FUNCTION_STATIC(MenuSystem)");
  REQUIRE(!api.empty());
  CHECK(api.find("LUA != menu") != std::string::npos);
  CHECK(api.find("nl::client::system_facts()") != std::string::npos);
  // It takes nothing from Lua: no argument is read.
  CHECK(api.find("GetString(1") == std::string::npos);
  CHECK(api.find("IsType(1") == std::string::npos);
  const auto run = body(text, "unsigned run_menu_scripts(ILuaBase* lua)");
  REQUIRE(!run.empty());
  CHECK(run.find("PushCFunction(MenuSystem); lua->SetField(-2, \"system\")") != std::string::npos);
}
