#pragma once
#include "nl/json.h"
#include <array>
#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace nl::update {
using Pair = std::array<std::string, 2>;  // winmm, wsock32. Empty means absent.
inline constexpr std::string_view releases = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases";
inline constexpr std::string_view record_url =
    "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest/download/loader-update.json";
inline constexpr std::size_t record_cap = 64 * 1024, dll_cap = 16 * 1024 * 1024;
inline constexpr std::array<std::string_view, 2> names{"winmm", "wsock32"};
// What the review shows for a missing or expired record: no information, never an error.
inline constexpr std::string_view no_information = "No update information is available yet.";
// A version whose startup trial failed is not offered by itself again; the player may choose it deliberately.
inline constexpr std::string_view rolled_back_before = "This version was rolled back after its startup trial.";
// A consent whose helper ends this many runs without installing is cancelled with the last reason.
inline constexpr unsigned max_tries = 6;
struct Asset {
  std::string name;
  std::size_t size{};
  std::string hash;
};
struct Known {
  std::string version;
  Pair hashes;
};
struct Record {
  std::int64_t sequence{};
  std::string issued, expires, version, url, digest, key;
  bool disabled{};
  Asset zip;
  std::array<Asset, 2> files;
  std::set<std::string> revoked;
  std::vector<Known> known;
  Pair hashes() const { return {files[0].hash, files[1].hash}; }
};
struct History {
  std::int64_t sequence{};
  std::string digest;
  std::set<std::string> failed, revoked;
};
struct Consent {
  std::string version;
  std::int64_t sequence{};
  Pair hashes;
  std::string time, digest;
};
struct Receipt {
  Known installed;
  std::string original;
  Pair symbols;
};
struct Response {
  unsigned status;
  std::string location, body;
};
struct Transport {
  virtual ~Transport() = default;
  virtual Response get(const std::string& url, std::size_t cap) = 0;  // one GET, never follows a redirect
};
bool valid_version(std::string_view value);
bool valid_hash(std::string_view value);
bool valid_time(std::string_view utc);
bool redirect_allowed(std::string_view url);
std::string asset_url(const Record& record, const Asset& asset);
std::optional<std::string> download(Transport&, const std::string& initial, std::size_t cap);
void check_bytes(const Asset&, std::string_view bytes);
Record parse_record(std::string_view bytes);
Record authenticate(std::string_view bytes, std::string_view sidecar);
Receipt parse_receipt(std::string_view bytes);
std::string make_receipt(const Consent&, std::string_view original);
std::string installed_version(const Pair&, const std::optional<Receipt>&, const Record&);
void check_sequence(const Record&, const History&);
void accept(History&, const Record&);
// Empty when the record may be installed over `installed`. `deliberate` is the player's explicit choice of a
// version that was rolled back before (rolled_back_before); nothing else is waived.
std::string offer(const Record&, const History&, std::string_view now, std::string_view installed,
                  bool deliberate = false);
enum class Decision { proceed, cancel, defer };
Decision online(const std::optional<Record>&, const History&, const Consent&, std::string_view now);
// ADR 0323: the records the RTX package delivers and GitHub serves pass the same checks. When both offer an update,
// the newer release wins and the package wins a tie.
inline constexpr std::string_view package_source = "package", github_source = "github";
bool github_preferred(const Record& package, const Record& github);
enum class Phase { pending, swapping, trial, restoring, committed, rolled_back, cancelled };
struct Journal {
  Phase phase{Phase::pending};
  Consent consent;
  Known old;
  Pair symbols;
  std::string old_receipt, new_receipt, helper;  // digests; missing receipt is empty
  unsigned attempts{};  // counted startup trials of the new pair
  unsigned tries{};     // helper runs that ended without installing (pending); max_tries cancels
  std::string source{"github"};  // where the approved files came from: "package" (the RTX package) or "github"
};
// What a game start does with a journal it finds. Only `plain` and `rollback` make the start do no loader work.
enum class Start {
  normal,              // nothing to do for this start
  retire,              // terminal journal, or a pair that is neither side of it: archive it and start normally
  retry_after_exit,    // pending consent, old pair: start normally, the saved helper waits for the exit
  recover_after_exit,  // an interrupted swap or restore left one complete pair: start normally, helper finishes
  plain,               // a swap or restore is under way and the pair on disk is mixed: no loader work
  count,               // trial of the new pair: count the attempt before any other work
  rollback,            // two counted attempts never acknowledged: no loader work, the old helper restores
};
Start start(const Journal&, const Pair& installed, bool off);
std::string encode(const Journal&);
Journal journal(std::string_view);
std::string encode(const History&);
History history(std::string_view);
}  // namespace nl::update
