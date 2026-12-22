#include "nl/update_files.h"
#include "nl/sha256.h"
#include "nl/signatures.h"
#include "nl_test.h"
#include <windows.h>
#include <cstdlib>
#include <filesystem>
#include <fstream>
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
struct Busy {};  // a destination Windows refuses to replace: a game mapped it
struct Fixture {
  Memory s;
  u::Journal j;
  u::History h;
  Fixture() {
    j.consent = {"0.18.0", 5, {of("new winmm"), of("new socket")}, "2026-12-02T00:00:00Z", of("signed record")};
    j.old = {"0.17.0", {of("old winmm"), of("old socket")}};
    j.helper = j.old.hashes[0];
    j.symbols = {of("winmm symbols"), of("socket symbols")};
    j.old_receipt = of("old receipt");
    j.new_receipt = of("new receipt");
    const auto dir = u::stage(j.consent);
    s.files[dir + "winmm.dll"] = "new winmm";
    s.files[dir + "wsock32.dll"] = "new socket";
    s.files[dir + "bootstrap-install.json"] = "new receipt";
    s.files[u::installed(0)] = "old winmm";
    s.files[u::installed(0, true)] = "winmm symbols";
    s.files[u::installed(1)] = "old socket";
    s.files[u::installed(1, true)] = "socket symbols";
    s.files[std::string(u::receipt_path)] = "old receipt";
    h.sequence = 5;
    h.digest = j.consent.digest;
    u::save(s, h);
    u::save(s, j);
    u::back_up(s, j);  // before the game lock, in the helper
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
  Fixture baseline;
  u::swap(baseline.s, baseline.j);
  const int swaps = baseline.s.calls;
  baseline.s.calls = 0;
  u::undo(baseline.s, baseline.j, baseline.h);
  const int undos = baseline.s.calls;
  for (int cut = 1; cut <= swaps; ++cut) {
    Fixture f;
    f.s.cut = cut;
    try {
      u::swap(f.s, f.j);
    } catch (Interrupt&) {
    }
    f.j = *u::load_journal(f.s);
    f.s.cut = -1;
    if (f.j.phase == u::Phase::swapping) {
      const auto pair = u::installed_pair(f.s);
      const auto action = u::start(f.j, pair, false);
      // Only the mixed pair keeps a start from loader work; a complete pair starts normally.
      CHECK(action == (pair == f.j.old.hashes || pair == f.j.consent.hashes ? u::Start::recover_after_exit
                                                                            : u::Start::plain));
      u::undo(f.s, f.j, f.h);  // an interrupted swap never ran: back to pending, the consent stands
      CHECK(f.j.phase == u::Phase::pending);
      CHECK(f.j.tries == 1);
      CHECK(!u::load_history(f.s).failed.contains("0.18.0"));
      f.exact(true);
      u::back_up(f.s, f.j);
      u::swap(f.s, f.j);
      f.exact(false);
    } else {
      if (f.j.phase == u::Phase::pending) {
        f.exact(true);
        u::swap(f.s, f.j);
      }
      f.exact(false);
    }
  }
  for (int cut = 1; cut <= undos; ++cut) {
    Fixture f;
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
TEST_CASE("loader update: a swap refused before anything is replaced keeps the consent") {
  struct Refusing : Memory {
    std::string busy;
    void place(std::string_view from, std::string_view to, const std::string& before, const std::string& after,
               std::size_t cap) override {
      if (to == busy) throw std::runtime_error("Windows could not replace the update file. It may still be in use.");
      Memory::place(from, to, before, after, cap);
    }
  };
  for (const char* busy : {"bin/win64/winmm.dll", "bin/win64/wsock32.dll"}) {
    Fixture f;
    Refusing r;
    r.files = f.s.files;
    r.busy = busy;
    bool deferred = false;
    try {
      u::swap(r, f.j);
    } catch (const u::Deferred&) {
      deferred = true;
    } catch (const std::exception&) {
    }
    const auto j = *u::load_journal(r);
    if (std::string_view(busy) == "bin/win64/winmm.dll") {
      // The first rename failed: nothing was replaced, the journal waits again with one more try.
      CHECK(deferred);
      CHECK(j.phase == u::Phase::pending);
      CHECK(j.tries == 1);
      CHECK(u::installed_pair(r) == f.j.old.hashes);
    } else {
      // winmm was replaced first: the helper undoes it once the files are free, and the consent still stands.
      CHECK(!deferred);
      CHECK(j.phase == u::Phase::swapping);
      auto undone = j;
      r.busy.clear();
      u::undo(r, undone, f.h);
      CHECK(undone.phase == u::Phase::pending);
      CHECK(u::installed_pair(r) == f.j.old.hashes);
    }
  }
  Fixture f;
  for (unsigned i = 0; i < u::max_tries; ++i) u::back_to_pending(f.s, f.j);
  CHECK(f.j.phase == u::Phase::cancelled);  // bounded: an obstacle that does not go away ends the consent
  CHECK(u::load_journal(f.s)->tries == u::max_tries);
}
TEST_CASE("loader update: trial attempts, off switches, retirement, external edits and originals") {
  Fixture f;
  u::swap(f.s, f.j);
  const auto& next = f.j.consent.hashes;
  const auto& old = f.j.old.hashes;
  CHECK(u::start(f.j, next, true) == u::Start::normal);  // an off switch spends no attempt and does no harm
  CHECK(u::start(f.j, next, false) == u::Start::count);
  ++f.j.attempts;
  CHECK(u::start(f.j, next, false) == u::Start::count);
  ++f.j.attempts;
  CHECK(u::start(f.j, next, false) == u::Start::rollback);
  CHECK(u::start(f.j, old, false) == u::Start::retire);  // restored by hand
  CHECK(u::start(f.j, u::Pair{of("by hand"), of("by hand 2")}, false) == u::Start::retire);
  for (auto phase : {u::Phase::committed, u::Phase::rolled_back, u::Phase::cancelled}) {
    f.j.phase = phase;
    for (const auto& pair : {old, next, u::Pair{of("by hand"), of("by hand 2")}})
      CHECK(u::start(f.j, pair, false) == u::Start::retire);  // B1: a finished journal is never consulted again
  }
  f.j.phase = u::Phase::pending;
  CHECK(u::start(f.j, old, false) == u::Start::retry_after_exit);
  CHECK(u::start(f.j, u::Pair{of("by hand"), old[1]}, false) == u::Start::retire);
  f.j.phase = u::Phase::swapping;
  CHECK(u::start(f.j, u::Pair{next[0], old[1]}, false) == u::Start::plain);
  CHECK(u::start(f.j, u::Pair{next[0], old[1]}, true) == u::Start::plain);
  CHECK(u::start(f.j, u::Pair{of("by hand"), old[1]}, false) == u::Start::retire);
  f.j.phase = u::Phase::restoring;
  CHECK(u::start(f.j, next, false) == u::Start::plain);
  CHECK(u::start(f.j, old, false) == u::Start::recover_after_exit);
  // Retirement: journal.json goes, last-journal.json keeps it for the next consent and the repair command.
  f.j.phase = u::Phase::committed;
  u::save(f.s, f.j);
  u::retire(f.s, f.j);
  CHECK(!u::load_journal(f.s));
  CHECK(u::load_retired(f.s)->phase == u::Phase::committed);
  f.j.phase = u::Phase::trial;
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
      "}},\"known\":[{\"version\":\"0.17.0\",\"winmm\":\"" + of("old winmm") + "\",\"wsock32\":\"" +
      of("old socket") + "\"}],\"revoked\":[]}";
  const auto proof = sig::sidecar_with({}, sig::sign(sig::FileDigest(sig::Purpose::loader_update, raw),
                                                     nl::fs::read_file(NL_TEST_KEY_FILE, sig::kMaxSidecar)));
  const auto record = u::authenticate(raw, proof);
  for (int cut = 1;; ++cut) {
    Memory s;
    s.files[u::installed(0)] = "old winmm";
    s.files[u::installed(1)] = "old socket";
    s.files[u::installed(0, true)] = "symbols nobody vouched for";  // not in a receipt: never touched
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
    CHECK(s.read(u::installed(1), u::dll_cap) == "old socket");
    if (auto j = u::load_journal(s)) {
      CHECK(j->phase == u::Phase::pending);
      CHECK(j->consent.hashes == record.hashes());
      CHECK(j->symbols == u::Pair{});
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

TEST_CASE("loader update: a reader holding a file for a moment does not fail a durable write or placement") {
  // Any open handle, even one shared for deletion, refuses a replacing rename. A scanner, an indexer or a test
  // reading the journal must not make the helper's journal or receipt write fail in the middle of a swap.
  namespace fs = std::filesystem;
  const auto root = nl::test::scratch_dir("loader-update-sharing");
  u::WindowsStore store(root);
  const std::string journal(u::journal_path), staged = std::string(u::base) + "stage/winmm.dll";
  store.write(journal, "first");
  const auto hold = [&](std::string_view rel) {
    return CreateFileW((root / fs::path(std::string(rel))).c_str(), GENERIC_READ,
                       FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
  };
  const auto release_later = [](HANDLE h, DWORD ms) {
    struct Args {
      HANDLE h;
      DWORD ms;
    };
    return CreateThread(
        nullptr, 0,
        [](void* p) -> DWORD {
          const auto a = *static_cast<Args*>(p);
          delete static_cast<Args*>(p);
          Sleep(a.ms);
          CloseHandle(a.h);
          return 0;
        },
        new Args{h, ms}, 0, nullptr);
  };
  {
    const HANDLE reader = hold(journal);
    REQUIRE(reader != INVALID_HANDLE_VALUE);
    const HANDLE thread = release_later(reader, 300);
    REQUIRE(thread != nullptr);
    store.write(journal, "second");  // fails at once without the retry
    WaitForSingleObject(thread, INFINITE);
    CloseHandle(thread);
    CHECK(store.read(journal, 64) == "second");
  }
  {
    const HANDLE reader = hold(journal);
    REQUIRE(reader != INVALID_HANDLE_VALUE);
    CHECK_THROWS_AS(store.write(journal, "third"), std::exception);  // a file that stays open still fails, after the retries
    CloseHandle(reader);
    CHECK(store.read(journal, 64) == "second");
  }
  // A placement keeps checking the destination between tries.
  store.write(staged, "new dll");
  const std::string installed(u::installed(0));
  fs::create_directories(root / "bin/win64");
  {
    std::ofstream(root / "bin/win64/winmm.dll", std::ios::binary) << "old dll";
  }
  {
    const HANDLE reader = hold(installed);
    REQUIRE(reader != INVALID_HANDLE_VALUE);
    const HANDLE thread = release_later(reader, 300);
    REQUIRE(thread != nullptr);
    store.place(staged, installed, of("old dll"), of("new dll"), u::dll_cap);
    WaitForSingleObject(thread, INFINITE);
    CloseHandle(thread);
    CHECK(store.read(installed, u::dll_cap) == "new dll");
  }
  nl::test::remove_scratch(root);
}

TEST_CASE("loader update: a game reached through a junction updates; a link inside the update tree is refused") {
  // Players move Steam libraries with junctions: what lies above the game root is not the updater's business.
  namespace fs = std::filesystem;
  const auto scratch = nl::test::scratch_dir("loader-update-junction");
  const auto real = scratch / "real", linked = scratch / "linked", elsewhere = scratch / "elsewhere";
  fs::create_directories(real / "native-loader/updates");
  fs::create_directories(elsewhere);
  const auto junction = [](const fs::path& link, const fs::path& target) {
    const auto command = L"cmd /d /c mklink /J \"" + link.wstring() + L"\" \"" + target.wstring() + L"\" >nul";
    return _wsystem(command.c_str()) == 0;
  };
  REQUIRE(junction(linked, real));
  u::WindowsStore store(linked);
  store.write(std::string(u::journal_path), "through the junction");
  CHECK(nl::fs::read_file(real / "native-loader/updates/journal.json", 64) == "through the junction");
  REQUIRE(junction(real / "native-loader/updates/inner", elsewhere));
  CHECK_THROWS_AS(store.write(std::string(u::base) + "inner/x.json", "x"), std::exception);
  CHECK(!fs::exists(elsewhere / "x.json"));
  fs::remove(linked);
  fs::remove(real / "native-loader/updates/inner");
  nl::test::remove_scratch(scratch);
}

TEST_CASE("loader update: the journal records where the approved files came from") {
  Fixture f;
  CHECK(f.j.source == "github");  // the default
  f.j.source = std::string(u::package_source);
  u::save(f.s, f.j);
  CHECK(u::load_journal(f.s)->source == "package");
  auto text = u::encode(f.j);
  text.replace(text.find("\"package\""), 9, "\"network\"");
  CHECK_THROWS_AS(u::journal(text), std::exception);
  // Read across versions (M1): a journal without the key is GitHub's; a later loader's extra top-level key is passed
  // over; the nested consent stays closed.
  auto older = u::encode(f.j);
  older.replace(older.find(",\"source\":\"package\""), 19, "");
  CHECK(u::journal(older).source == "github");
  auto later = u::encode(f.j);
  later.insert(later.rfind('}'), ",\"later\":true");
  CHECK(u::journal(later).source == "package");
  auto consent = u::encode(f.j);
  consent.insert(consent.find("\"record\":"), "\"later\":true,");
  CHECK_THROWS_AS(u::journal(consent), std::exception);
}
