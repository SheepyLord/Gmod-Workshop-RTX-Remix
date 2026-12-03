#pragma once
// Steam's read-only, per-account list for app 4000. Results contain no account identifier or path.
#include <array>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <string_view>

namespace nl::account {

// An item of a known list can itself be unknown: an entry whose switch this code does not understand,
// or two entries for one item that disagree. Only that item is then unknown (ADR 0313).
enum class State { enabled, disabled, not_listed, unknown };
const char* name(State state);
const char* explanation(State state);

struct Subscriptions {
  bool known = false;
  std::string reason = "the signed-in account's subscriptions have not been read";
  std::map<std::string, State, std::less<>> items;
  // Unknown for a reason that may pass within moments: the list changed or was incomplete while it
  // was read, it was locked, or the signed-in account changed. settle() reads such a list again.
  bool transient = false;
  State state(std::string_view id) const;
};

inline constexpr std::size_t kMaxBytes = 4u << 20;
// The waits between the reads of a list that changed while it was read: at most four reads and
// 140 ms of waiting in a start, and only when a read fails for a transient reason.
inline constexpr std::array<std::uint32_t, 3> kRetryWaitsMs{20, 40, 80};

Subscriptions parse(std::string_view vdf);
Subscriptions read(const std::filesystem::path& steam, std::uint32_t account);
// Calls `attempt` again after each of kRetryWaitsMs (through `wait`) while its result is unknown for a
// transient reason; returns the first known result or the last unknown one.
Subscriptions settle(const std::function<Subscriptions()>& attempt, const std::function<void(std::uint32_t)>& wait);
std::optional<std::filesystem::path> steam_folder();
Subscriptions signed_in();

}  // namespace nl::account
