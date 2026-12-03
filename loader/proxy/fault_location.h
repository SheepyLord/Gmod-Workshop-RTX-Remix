#pragma once
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <windows.h>
#include <winevt.h>
#include <span>
#include <vector>

namespace nl::proxy::fault {
struct Process {
  std::uint32_t pid;
  std::filesystem::path image;
  std::uint64_t created, exited;  // FILETIME from the inherited handle
  std::optional<std::uint32_t> exception = {};  // known terminating Windows exception
};
struct Location {
  std::string module;
  std::uint64_t offset;
};
struct Event {
  std::uint64_t pid, created, reported, offset;
  std::filesystem::path image, module;
  std::optional<std::uint32_t> exception = {};
};
std::optional<Location> from_event(const Process& game, const Event& event);
std::optional<Location> from_event_values(const Process& game, std::span<const EVT_VARIANT> values);
std::optional<Location> from_dump(const Process& game, const std::filesystem::path& file);
struct Observation { Location where; std::uint32_t exception; };
struct Candidates {
  std::vector<Observation> found;
  bool incomplete = false;
};
struct Matches {
  unsigned count = 0;  // distinct locations, saturated at two
  bool incomplete = false;
  std::optional<Location> location;
  void add(std::optional<Location> candidate);
};
Matches resolve(const Process& game, const Candidates& dumps, const Candidates& events);
Candidates read_dumps(const Process& game, const std::filesystem::path& root, const std::string& archive,
                      std::string_view receipt_sha256);
Matches find(const Process& game, const std::filesystem::path& root, const std::string& archive,
             std::string_view receipt_sha256) noexcept;
}  // namespace nl::proxy::fault
