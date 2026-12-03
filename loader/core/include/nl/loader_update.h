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
std::string offer(const Record&, const History&, std::string_view now, std::string_view installed);
enum class Decision { proceed, cancel, defer };
Decision online(const std::optional<Record>&, const History&, const Consent&, std::string_view now);
enum class Phase { pending, swapping, trial, restoring, committed, rolled_back, cancelled };
struct Journal {
  Phase phase{Phase::pending};
  Consent consent;
  Known old;
  Pair symbols;
  std::string old_receipt, new_receipt, helper;  // digests; missing receipt is empty
  unsigned attempts{};
};
enum class Start { normal, retry_after_exit, plain, count, rollback };
Start start(const Journal&, const Pair& installed, bool off);
std::string encode(const Journal&);
Journal journal(std::string_view);
std::string encode(const History&);
History history(std::string_view);
}  // namespace nl::update
