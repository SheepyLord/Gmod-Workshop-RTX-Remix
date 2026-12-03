#include "update_json.h"
#include "nl/manifest.h"
#include "nl/signatures.h"
#include <chrono>

namespace nl::update {
using namespace detail;
namespace {
bool hex(char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); }
bool newer(std::string_view a, std::string_view b) {
  const auto left = manifest::parse_version(a), right = manifest::parse_version(b);
  return left && right && manifest::compare(*left, *right) > 0;
}
Asset asset(const V& v, std::int64_t limit) {
  keys(v, {"asset", "size", "sha256"});
  const auto size = positive(field(v, "size"));
  require(size <= limit, "The release asset exceeds the size limit.");
  return {field(v, "asset").as_string(), static_cast<std::size_t>(size), hash(field(v, "sha256"))};
}
bool revoked(const Record& r, const History& h) {
  for (const auto& file : r.files)
    if (r.revoked.contains(file.hash) || h.revoked.contains(file.hash)) return true;
  return false;
}
bool initial_allowed(std::string_view url) {
  if (url == record_url || url == std::string(record_url) + ".sig") return true;
  const std::string prefix = std::string(releases) + "/download/v";
  if (!url.starts_with(prefix)) return false;
  url.remove_prefix(prefix.size());
  const auto slash = url.find('/');
  if (slash == url.npos || !valid_version(url.substr(0, slash))) return false;
  const auto stem = "gmod-native-loader-" + std::string(url.substr(0, slash)) + "-";
  return url.substr(slash + 1) == stem + "winmm.dll" || url.substr(slash + 1) == stem + "wsock32.dll";
}
}  // namespace
bool valid_hash(std::string_view s) { return s.size() == 64 && std::all_of(s.begin(), s.end(), hex); }
bool valid_version(std::string_view s) {
  const auto v = s.size() <= 128 ? manifest::parse_version(s) : std::nullopt;
  return v && v->build.empty();
}
bool valid_time(std::string_view s) {
  if (s.size() != 20 || s[4] != '-' || s[7] != '-' || s[10] != 'T' || s[13] != ':' || s[16] != ':' || s[19] != 'Z')
    return false;
  auto num = [&](unsigned p, unsigned n) {
    unsigned v = 0;
    for (unsigned i = p; i < p + n; ++i) {
      if (s[i] < '0' || s[i] > '9') return 99999u;
      v = v * 10 + static_cast<unsigned>(s[i] - '0');
    }
    return v;
  };
  const auto y = num(0, 4), m = num(5, 2), d = num(8, 2);
  if (y < 1 || y > 9999 || m < 1 || m > 12 || d < 1 || d > 31) return false;
  return (std::chrono::year(static_cast<int>(y)) / m / d).ok() && num(11, 2) < 24 && num(14, 2) < 60 && num(17, 2) < 60;
}
bool redirect_allowed(std::string_view url) {
  if (url.size() > 8192 || !url.starts_with("https://")) return false;
  for (unsigned char c : url)
    if (c <= 32 || c >= 127 || c == '\\' || c == '#') return false;
  url.remove_prefix(8);
  const auto slash = url.find('/');
  if (slash == url.npos) return false;
  const auto host = url.substr(0, slash);
  // github.com resolves latest to the release. GitHub serves its release bytes on these two exact CDN hosts.
  return host == "github.com" || host == "release-assets.githubusercontent.com" ||
         host == "objects.githubusercontent.com";
}
std::string asset_url(const Record& r, const Asset& a) {
  return std::string(releases) + "/download/v" + r.version + "/" + a.name;
}
std::optional<std::string> download(Transport& source, const std::string& initial, std::size_t cap) {
  require(initial_allowed(initial), "The update request is outside the project releases.");
  std::string url = initial;
  for (unsigned hop = 0; hop <= 5; ++hop) {
    const auto response = source.get(url, cap);
    if (response.status == 404 && initial == record_url) return {};
    if (response.status == 200) {
      require(response.body.size() <= cap, "The download exceeds its size limit.");
      return response.body;
    }
    require(response.status == 301 || response.status == 302 || response.status == 303 || response.status == 307 ||
                response.status == 308,
            "The release source did not return the requested file.");
    auto next = response.location;
    if (next.starts_with('/') && !next.starts_with("//")) next = url.substr(0, url.find('/', 8)) + next;
    require(redirect_allowed(next), "The download redirected outside the approved GitHub hosts.");
    url = std::move(next);
  }
  throw std::runtime_error("The download redirected too many times.");
}
void check_bytes(const Asset& a, std::string_view bytes) {
  require(bytes.size() == a.size, "The downloaded file has the wrong length.");
  require(sha256::of(bytes) == a.hash, "The downloaded file has the wrong SHA-256 digest.");
}
Record parse_record(std::string_view bytes) {
  const auto top = document(bytes);
  keys(top, {"schema", "sequence", "issued", "expires", "disabled", "release", "revoked", "known"});
  schema(top);
  Record r;
  r.sequence = positive(field(top, "sequence"));
  r.issued = utc(field(top, "issued"));
  r.expires = utc(field(top, "expires"));
  require(r.issued < r.expires, "The record expires before it takes effect.");
  r.disabled = field(top, "disabled").as_bool();
  const auto& rel = field(top, "release");
  keys(rel, {"version", "url", "zip", "files"});
  r.version = version(field(rel, "version"));
  r.url = field(rel, "url").as_string();
  require(r.url == std::string(releases) + "/tag/v" + r.version,
          "The release page is outside the project or names another version.");
  const auto stem = "gmod-native-loader-" + r.version;
  r.zip = asset(field(rel, "zip"), 256LL * 1024 * 1024);
  const auto& zip = r.zip.name;
  require(zip.starts_with(stem + "+") && zip.ends_with(".zip"), "The manual bundle has an unexpected name.");
  const auto commit = std::string_view(zip).substr(stem.size() + 1, zip.size() - stem.size() - 5);
  require(commit.size() >= 7 && commit.size() <= 40 && std::all_of(commit.begin(), commit.end(), hex),
          "The bundle revision is invalid.");
  const auto& files = field(rel, "files");
  keys(files, {"bin/win64/winmm.dll", "bin/win64/wsock32.dll"});
  for (std::size_t i = 0; i < 2; ++i) {
    const auto dll = std::string(names[i]) + ".dll";
    r.files[i] = asset(field(files, "bin/win64/" + dll), dll_cap);
    require(r.files[i].name == stem + "-" + dll, "A bootstrap asset has an unexpected name.");
  }
  require(r.files[0].hash != r.files[1].hash, "The two DLLs have the same digest.");
  for (const auto& entry : field(top, "revoked").as_array())
    require(r.revoked.insert(hash(entry)).second, "A revoked digest is listed twice.");
  std::set<std::string> versions;
  std::set<Pair> pairs;
  for (const auto& item : field(top, "known").as_array()) {
    // Every release that can update itself has both DLLs; 0.16.0 and earlier never appear here.
    keys(item, {"version", "winmm", "wsock32"});
    Known k{version(field(item, "version")), {hash(field(item, "winmm")), hash(field(item, "wsock32"))}};
    require(newer(r.version, k.version) && versions.insert(k.version).second && pairs.insert(k.hashes).second,
            "The release history contains a duplicate or a version that is not earlier.");
    r.known.push_back(std::move(k));
  }
  r.digest = sha256::of(bytes);
  return r;
}
Record authenticate(std::string_view bytes, std::string_view sidecar) {
  require(bytes.size() <= record_cap && sidecar.size() <= signatures::kMaxSidecar,
          "The signed update information is too large.");
  auto key = signatures::verify(signatures::FileDigest(signatures::Purpose::loader_update, bytes), sidecar);
  auto r = parse_record(bytes);
  r.key = std::move(key);
  return r;
}
std::string installed_version(const Pair& files, const std::optional<Receipt>& receipt, const Record& r) {
  // Every loader that can update itself has both DLLs; 0.16.0's single winmm.dll is updated by hand.
  require(!files[0].empty() && !files[1].empty(),
          "The installed loader cannot update itself. Install the new release by hand.");
  if (receipt) {
    require(receipt->installed.hashes == files, "The installed DLLs differ from the install receipt.");
    return receipt->installed.version;
  }
  if (files == r.hashes()) return r.version;  // a current manual bundle needs no update or receipt
  for (const auto& k : r.known)
    if (k.hashes == files) return k.version;
  throw std::runtime_error("The installed DLLs do not match a known loader release.");
}
void check_sequence(const Record& r, const History& h) {
  require(r.sequence > h.sequence || (r.sequence == h.sequence && r.digest == h.digest),
          "The update record is older than one already accepted or reuses its sequence.");
}
void accept(History& h, const Record& r) {
  check_sequence(r, h);
  h.sequence = r.sequence;
  h.digest = r.digest;
  h.revoked.insert(r.revoked.begin(), r.revoked.end());
}
std::string offer(const Record& r, const History& h, std::string_view now, std::string_view installed,
                  bool deliberate) {
  try {
    check_sequence(r, h);
  } catch (const std::exception& e) {
    return e.what();
  }
  if (!valid_time(now) || now < r.issued || now >= r.expires) return std::string(no_information);
  if (r.disabled) return "Loader updates have been disabled by the project.";
  if (revoked(r, h)) return "The project has revoked a DLL in this release.";
  if (h.failed.contains(r.version) && !deliberate) return std::string(rolled_back_before);
  if (!newer(r.version, installed)) return "The installed loader is already up to date.";
  return {};
}
Decision online(const std::optional<Record>& r, const History& h, const Consent& c, std::string_view now) {
  if (!r) return Decision::defer;
  // An older record, or another record with a sequence already seen, is evidence of a signing problem.
  if (!(r->sequence > h.sequence || (r->sequence == h.sequence && r->digest == h.digest)) ||
      r->sequence < c.sequence || (r->sequence == c.sequence && r->digest != c.digest))
    return Decision::cancel;
  if (!valid_time(now) || now < r->issued || now >= r->expires) return Decision::defer;
  if (r->disabled || revoked(*r, h) || r->version != c.version || r->hashes() != c.hashes ||
      h.failed.contains(c.version))
    return Decision::cancel;
  return Decision::proceed;
}
bool github_preferred(const Record& package, const Record& github) { return newer(github.version, package.version); }
Start start(const Journal& j, const Pair& installed, bool off) {
  const auto& old = j.old.hashes;
  const auto& next = j.consent.hashes;
  // Each slot holds the old or the new file of this update; anything else was put there by someone else.
  const bool ours = (installed[0] == old[0] || installed[0] == next[0]) &&
                    (installed[1] == old[1] || installed[1] == next[1]);
  switch (j.phase) {
    case Phase::pending:
      return installed == old ? Start::retry_after_exit : Start::retire;
    case Phase::swapping:
      if (!ours) return Start::retire;
      return installed == old || installed == next ? Start::recover_after_exit : Start::plain;
    case Phase::restoring:
      if (!ours) return Start::retire;
      return installed == old ? Start::recover_after_exit : Start::plain;
    case Phase::trial:
      if (installed != next) return Start::retire;
      if (j.attempts >= 2) return Start::rollback;
      return off ? Start::normal : Start::count;  // a start with an off switch spends no attempt
    case Phase::committed:
    case Phase::rolled_back:
    case Phase::cancelled:
      return Start::retire;
  }
  return Start::normal;
}
}  // namespace nl::update
