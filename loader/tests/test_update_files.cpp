#include "nl/update_files.h"
#include "nl/sha256.h"
#include "nl/signatures.h"
#include "nl_test.h"
#include <map>
#include <stdexcept>

namespace {
namespace u = nl::update;
using nl::sha256::of;
struct Interrupt {};
struct Memory : u::Store {
  std::map<std::string, std::string> files;
  int calls = 0, cut = -1;
  std::optional<std::string> read(std::string_view path, std::size_t cap) override {
    const auto it = files.find(std::string(path));
    if (it == files.end()) return {};
    if (it->second.size() > cap) throw std::runtime_error("oversize");
    return it->second;
  }
  std::string digest(std::string_view path, std::size_t cap) override {
    const auto f = read(path, cap);
    return f ? of(*f) : "";
  }
  void boundary() {
    if (++calls == cut) throw Interrupt{};
  }
  void write(std::string_view path, std::string_view bytes) override {
    boundary();
    files[std::string(path)] = bytes;
    boundary();
  }
  void place(std::string_view from, std::string_view to, const std::string& before, const std::string& after,
             std::size_t cap) override {
    if (digest(to, cap) != before || (!after.empty() && digest(from, cap) != after))
      throw std::runtime_error("changed");
    boundary();
    if (after.empty())
      files.erase(std::string(to));
    else
      files[std::string(to)] = files.at(std::string(from));
    boundary();
  }
};
struct Fixture {
  Memory s;
  u::Journal j;
  u::History h;
  explicit Fixture(bool single = false) {
    j.consent = {"0.18.0", 5, {of("new winmm"), of("new socket")}, "2026-12-02T00:00:00Z", of("signed record")};
    j.old = {single ? "0.16.0" : "0.17.0", {of("old winmm"), single ? "" : of("old socket")}};
    j.helper = j.old.hashes[0];
    j.symbols = {of("winmm symbols"), single ? "" : of("socket symbols")};
    j.old_receipt = single ? "" : of("old receipt");
    j.new_receipt = of("new receipt");
    const auto dir = u::stage(j.consent);
    s.files[dir + "winmm.dll"] = "new winmm";
    s.files[dir + "wsock32.dll"] = "new socket";
    s.files[dir + "bootstrap-install.json"] = "new receipt";
    s.files[u::installed(0)] = "old winmm";
    s.files[u::installed(0, true)] = "winmm symbols";
    if (!single) {
      s.files[u::installed(1)] = "old socket";
      s.files[u::installed(1, true)] = "socket symbols";
      s.files[std::string(u::receipt_path)] = "old receipt";
    }
    h.sequence = 5;
    h.digest = j.consent.digest;
    u::save(s, h);
    u::save(s, j);
    s.calls = 0;
  }
  void exact(bool old) {
    CHECK(u::installed_pair(s) == (old ? j.old.hashes : j.consent.hashes));
    CHECK(u::installed_pair(s, true) == (old ? j.symbols : u::Pair{}));
    CHECK(s.digest(u::receipt_path, u::record_cap) == (old ? j.old_receipt : j.new_receipt));
  }
};
}  // namespace
TEST_CASE("loader update: interruptions before and after every durable operation recover complete pairs") {
  for (bool single : {false, true}) {
    Fixture baseline(single);
    u::swap(baseline.s, baseline.j);
    const int swaps = baseline.s.calls;
    baseline.s.calls = 0;
    u::undo(baseline.s, baseline.j, baseline.h);
    const int undos = baseline.s.calls;
    for (int cut = 1; cut <= swaps; ++cut) {
      Fixture f(single);
      f.s.cut = cut;
      try {
        u::swap(f.s, f.j);
      } catch (Interrupt&) {
      }
      f.j = *u::load_journal(f.s);
      f.s.cut = -1;
      if (f.j.phase == u::Phase::swapping) {
        CHECK(u::start(f.j, u::installed_pair(f.s), false) == u::Start::plain);
        u::undo(f.s, f.j, f.h);
        f.exact(true);
      } else {
        if (f.j.phase == u::Phase::pending) {
          f.exact(true);
          u::swap(f.s, f.j);
        }
        f.exact(false);
      }
    }
    for (int cut = 1; cut <= undos; ++cut) {
      Fixture f(single);
      u::swap(f.s, f.j);
      f.s.calls = 0;
      f.s.cut = cut;
      try {
        u::undo(f.s, f.j, f.h);
      } catch (Interrupt&) {
      }
      f.s.cut = -1;
      f.j = *u::load_journal(f.s);
      f.h = u::load_history(f.s);
      if (f.j.phase != u::Phase::rolled_back) u::undo(f.s, f.j, f.h);
      f.exact(true);
      CHECK(u::load_history(f.s).failed.contains("0.18.0"));
    }
  }
}
TEST_CASE("loader update: trial attempts, off switches, external edits and originals") {
  Fixture f;
  u::swap(f.s, f.j);
  CHECK(u::start(f.j, f.j.consent.hashes, true) == u::Start::plain);
  CHECK(u::start(f.j, f.j.consent.hashes, false) == u::Start::count);
  ++f.j.attempts;
  CHECK(u::start(f.j, f.j.consent.hashes, false) == u::Start::count);
  ++f.j.attempts;
  CHECK(u::start(f.j, f.j.consent.hashes, false) == u::Start::rollback);
  f.j.phase = u::Phase::committed;
  CHECK(u::start(f.j, f.j.consent.hashes, false) == u::Start::normal);
  f.s.files[u::installed(0)] = "my edit";
  CHECK_THROWS_AS(u::undo(f.s, f.j, f.h), std::exception);
  CHECK(f.s.files[u::installed(0)] == "my edit");
  const auto orig = "{\"dll_sha256\":\"" + of("other mod") + "\",\"pdb_sha256\":null}";
  const auto receipt = u::parse_receipt(u::make_receipt(f.j.consent, orig));
  CHECK(receipt.installed.hashes == f.j.consent.hashes);
  CHECK(!receipt.original.empty());
}

TEST_CASE("loader update: interrupting staging can publish only complete consent") {
  namespace sig = nl::signatures;
  const std::string stem = "gmod-native-loader-0.18.0";
  const auto asset = [](const std::string& name, std::string_view bytes) {
    return "{\"asset\":" + nl::json::quote(name) + ",\"size\":" + std::to_string(bytes.size()) + ",\"sha256\":\"" +
           of(bytes) + "\"}";
  };
  const auto raw =
      "{\"schema\":1,\"sequence\":5,\"issued\":\"2026-12-01T00:00:00Z\",\"expires\":\"2027-01-01T00:00:00Z\","
      "\"disabled\":false,\"release\":{\"version\":\"0.18.0\",\"url\":\"" +
      std::string(u::releases) + "/tag/v0.18.0\",\"zip\":" + asset(stem + "+abcd1234.zip", "zip") +
      ",\"files\":{\"bin/win64/winmm.dll\":" + asset(stem + "-winmm.dll", "new winmm") +
      ",\"bin/win64/wsock32.dll\":" + asset(stem + "-wsock32.dll", "new socket") +
      "}},\"known\":[{\"version\":\"0.16.0\",\"winmm\":\"" + of("old winmm") + "\"}],\"revoked\":[]}";
  const auto proof = sig::sidecar_with({}, sig::sign(sig::FileDigest(sig::Purpose::loader_update, raw),
                                                     nl::fs::read_file(NL_TEST_KEY_FILE, sig::kMaxSidecar)));
  const auto record = u::authenticate(raw, proof);
  for (int cut = 1;; ++cut) {
    Memory s;
    s.files[u::installed(0)] = "old winmm";
    u::History h;
    u::accept(h, record);
    u::save(s, h);
    s.calls = 0;
    s.cut = cut;
    bool finished = false;
    try {
      u::stage_file(s, record, 0, "new winmm");
      u::stage_file(s, record, 1, "new socket");
      u::prepare_consent(s, record, raw, proof, "2026-12-02T00:00:00Z", of("old winmm"));
      finished = true;
    } catch (Interrupt&) {
    }
    CHECK(s.read(u::installed(0), u::dll_cap) == "old winmm");
    CHECK(!s.read(u::installed(1), u::dll_cap));
    if (auto j = u::load_journal(s)) {
      CHECK(j->phase == u::Phase::pending);
      CHECK(j->consent.hashes == record.hashes());
      const auto dir = u::stage(j->consent);
      CHECK(s.read(dir + "loader-update.json", u::record_cap) == raw);
      CHECK(s.read(dir + "loader-update.json.sig", sig::kMaxSidecar) == proof);
      CHECK(s.digest(dir + "winmm.dll", u::dll_cap) == j->consent.hashes[0]);
      CHECK(s.digest(dir + "wsock32.dll", u::dll_cap) == j->consent.hashes[1]);
      CHECK(s.digest(dir + "bootstrap-install.json", u::record_cap) == j->new_receipt);
    }
    if (finished) break;
  }
}
