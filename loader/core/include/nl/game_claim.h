#pragma once
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>

namespace nl::game_claim {
struct Identity {
  std::uint32_t pid;
  std::uint64_t created;
  bool operator==(const Identity&) const = default;
};
struct Claim {
  Identity process;
  std::filesystem::path root;
};
enum class Image { unreadable, here, elsewhere };
enum class Decision { clear, same_root, unknown };

// Only a claim authenticated to the owning process belongs in this decision.
Decision decide(const std::filesystem::path& root, Identity process, bool exited, Image image,
                const std::optional<Claim>& claim);
// Called once, on the game's startup thread. The kernel closes both objects when the game exits.
void publish(const std::filesystem::path& root);
// No process handle required. An unverifiable or abandoned claim gives no evidence.
std::optional<Claim> read(Identity process);
// Empty when deployment may proceed. Otherwise the refusal identifies the process and the reason.
std::string blocker(const std::filesystem::path& root, std::uint32_t excluded_process);
}
