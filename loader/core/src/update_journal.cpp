#include "update_json.h"

namespace nl::update {
using namespace detail;
namespace {
using json::quote;
constexpr std::array<std::string_view, 7> phases{"pending",   "swapping",    "trial",    "restoring",
                                                 "committed", "rolled_back", "cancelled"};
std::string pair_json(const Pair& p) { return "[" + nullable(p[0]) + "," + nullable(p[1]) + "]"; }
Pair read_pair(const V& a) {
  const auto& v = a.as_array();
  require(v.size() == 2, "The update journal must identify two DLL slots.");
  return {maybe_hash(v[0]), maybe_hash(v[1])};
}
std::string strings(const std::set<std::string>& items) {
  std::string s = "[";
  for (const auto& item : items) {
    if (s.size() > 1) s += ",";
    s += quote(item);
  }
  return s + "]";
}
std::string receipt_hash(const V& v) {
  if (v.is_null()) return {};
  auto s = v.as_string();
  for (char& c : s)
    if (c >= 'A' && c <= 'F') c += 32;
  require(valid_hash(s), "The bootstrap install receipt has an invalid digest.");
  return s;
}
std::string caps(std::string s) {
  for (char& c : s)
    if (c >= 'a' && c <= 'f') c -= 32;
  return s;
}
std::string original(const V& v, bool socket = false) {
  keys(v, socket ? std::initializer_list<std::string_view>{"dll_sha256", "pdb_sha256"}
                 : std::initializer_list<std::string_view>{"dll_sha256", "pdb_sha256", "wsock32"});
  std::string s = "{";
  if (v.find("dll_sha256") || v.find("pdb_sha256"))
    s += "\"dll_sha256\":" + nullable(caps(receipt_hash(field(v, "dll_sha256")))) +
         ",\"pdb_sha256\":" + nullable(caps(receipt_hash(field(v, "pdb_sha256"))));
  if (const auto* sock = v.find("wsock32")) {
    if (s.size() > 1) s += ",";
    s += "\"wsock32\":" + original(*sock, true);
  }
  return s + "}";
}
}  // namespace
Receipt parse_receipt(std::string_view bytes) {
  const auto v = document(bytes);
  keys(v, {"schema", "version", "dll_sha256", "pdb_sha256", "wsock32", "installed_utc", "original"});
  schema(v);
  Receipt r;
  if (const auto* timestamp = v.find("installed_utc")) {
    auto time = timestamp->as_string();
    if (time.size() == 28 && time[19] == '.' && time.back() == 'Z' &&
        std::all_of(time.begin() + 20, time.end() - 1, [](char c) { return c >= '0' && c <= '9'; }))
      time = time.substr(0, 19) + "Z";  // .NET DateTime.ToString("o")
    require(valid_time(time), "The installer receipt has an invalid installation time.");
  }
  r.installed.version = version(field(v, "version"));
  r.installed.hashes[0] = receipt_hash(field(v, "dll_sha256"));
  r.symbols[0] = receipt_hash(field(v, "pdb_sha256"));
  require(!r.installed.hashes[0].empty(), "The receipt does not identify winmm.dll.");
  if (const auto* sock = v.find("wsock32")) {
    keys(*sock, {"dll_sha256", "pdb_sha256"});
    r.installed.hashes[1] = receipt_hash(field(*sock, "dll_sha256"));
    r.symbols[1] = receipt_hash(field(*sock, "pdb_sha256"));
    require(!r.installed.hashes[1].empty(), "The receipt does not identify wsock32.dll.");
  } else
    require(r.installed.version == "0.16.0", "The receipt is missing its second DLL.");
  if (const auto* orig = v.find("original")) r.original = original(*orig);
  return r;
}
std::string make_receipt(const Consent& c, std::string_view originals) {
  std::string s = "{\"schema\":1,\"version\":" + quote(c.version) + ",\"dll_sha256\":" + quote(caps(c.hashes[0])) +
                  ",\"pdb_sha256\":null,\"wsock32\":{\"dll_sha256\":" + quote(caps(c.hashes[1])) +
                  ",\"pdb_sha256\":null},\"installed_utc\":" + quote(c.time);
  if (!originals.empty()) s += ",\"original\":" + original(document(originals));
  return s + "}\n";
}
std::string encode(const History& h) {
  return "{\"schema\":1,\"sequence\":" + std::to_string(h.sequence) + ",\"record\":" + nullable(h.digest) +
         ",\"failed\":" + strings(h.failed) + ",\"revoked\":" + strings(h.revoked) + "}\n";
}
History history(std::string_view bytes) {
  const auto v = document(bytes);
  schema(v);
  keys(v, {"schema", "sequence", "record", "failed", "revoked"});
  History h;
  h.sequence = positive(field(v, "sequence"));
  h.digest = hash(field(v, "record"));
  for (const auto& e : field(v, "failed").as_array()) h.failed.insert(version(e));
  for (const auto& e : field(v, "revoked").as_array()) h.revoked.insert(hash(e));
  return h;
}
std::string encode(const Journal& j) {
  const auto& c = j.consent;
  return "{\"schema\":1,\"phase\":" + quote(phases.at(static_cast<std::size_t>(j.phase))) +
         ",\"consent\":{\"version\":" + quote(c.version) + ",\"sequence\":" + std::to_string(c.sequence) +
         ",\"hashes\":" + pair_json(c.hashes) + ",\"time\":" + quote(c.time) + ",\"record\":" + quote(c.digest) +
         "},\"old_version\":" + quote(j.old.version) + ",\"old\":" + pair_json(j.old.hashes) +
         ",\"symbols\":" + pair_json(j.symbols) + ",\"old_receipt\":" + nullable(j.old_receipt) +
         ",\"new_receipt\":" + quote(j.new_receipt) + ",\"helper\":" + quote(j.helper) +
         ",\"attempts\":" + std::to_string(j.attempts) + ",\"tries\":" + std::to_string(j.tries) +
         ",\"source\":" + quote(j.source) + "}\n";
}
Journal journal(std::string_view bytes) {
  const auto v = document(bytes);
  schema(v);
  // The journal is read across loader versions (the helper is the old loader's copy; the new loader writes the trial
  // and the commit). Schema 1 therefore grows only by optional keys whose absence means the earlier behaviour, and a
  // reader passes over top-level keys it does not know (ADR 0321). The nested objects stay closed.
  Journal j;
  const auto phase = field(v, "phase").as_string();
  const auto it = std::find(phases.begin(), phases.end(), phase);
  require(it != phases.end(), "The update journal has an unknown phase.");
  j.phase = static_cast<Phase>(it - phases.begin());
  const auto& c = field(v, "consent");
  keys(c, {"version", "sequence", "hashes", "time", "record"});
  j.consent = {version(field(c, "version")), positive(field(c, "sequence")), read_pair(field(c, "hashes")),
               utc(field(c, "time")), hash(field(c, "record"))};
  require(!j.consent.hashes[0].empty() && !j.consent.hashes[1].empty(), "The consent must name both replacement DLLs.");
  j.old = {version(field(v, "old_version")), read_pair(field(v, "old"))};
  j.symbols = read_pair(field(v, "symbols"));
  require(!j.old.hashes[0].empty() && !j.old.hashes[1].empty(), "The journal has an invalid original pair.");
  j.old_receipt = maybe_hash(field(v, "old_receipt"));
  j.new_receipt = hash(field(v, "new_receipt"));
  j.helper = hash(field(v, "helper"));
  require(j.helper == j.old.hashes[0] || j.helper == j.old.hashes[1],
          "The helper is outside the recorded original pair.");
  const auto attempts = field(v, "attempts").as_int();
  require(attempts >= 0 && attempts <= 2, "The update journal has an invalid trial count.");
  j.attempts = static_cast<unsigned>(attempts);
  const auto tries = field(v, "tries").as_int();
  require(tries >= 0 && tries <= max_tries, "The update journal has an invalid retry count.");
  j.tries = static_cast<unsigned>(tries);
  if (const auto* source = v.find("source")) j.source = source->as_string();  // absent: GitHub (ADR 0317's only source)
  require(j.source == package_source || j.source == github_source, "The update journal has an unknown source.");
  return j;
}
}  // namespace nl::update
