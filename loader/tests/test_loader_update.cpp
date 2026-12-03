#include "nl/loader_update.h"
#include "nl/fs.h"
#include "nl/signatures.h"
#include "nl/update_http.h"
#include <windows.h>
#include "nl_test.h"
#include <map>

namespace {
namespace u = nl::update;
using nl::json::quote;
const std::string a(64, 'a'), b(64, 'b'), c(64, 'c'), d(64, 'd'), e(64, 'e');
std::string asset(std::string name, const std::string& hash) {
  return "{\"asset\":" + quote(name) + ",\"size\":17,\"sha256\":" + quote(hash) + "}";
}
std::string record() {
  const std::string stem = "gmod-native-loader-0.18.0";
  return "{\"schema\":1,\"sequence\":3,\"issued\":\"2026-12-01T00:00:00Z\",\"expires\":\"2027-01-01T00:00:00Z\","
         "\"disabled\":false,\"release\":{\"version\":\"0.18.0\",\"url\":" +
         quote(std::string(u::releases) + "/tag/v0.18.0") + ",\"zip\":" + asset(stem + "+1234abcd.zip", a) +
         ",\"files\":{\"bin/win64/winmm.dll\":" + asset(stem + "-winmm.dll", c) +
         ",\"bin/win64/wsock32.dll\":" + asset(stem + "-wsock32.dll", d) +
         "}},\"revoked\":[],\"known\":[{\"version\":\"0.17.0-rc.1\",\"winmm\":" + quote(a) + ",\"wsock32\":" +
         quote(e) + "},{\"version\":\"0.17.0\",\"winmm\":" + quote(a) + ",\"wsock32\":" + quote(b) + "}]}";
}
std::string changed(std::string from, std::string to) {
  auto s = record();
  s.replace(s.find(from), from.size(), to);
  return s;
}
struct Source : u::Transport {
  std::map<std::string, u::Response> replies;
  u::Response get(const std::string& url, std::size_t) override { return replies.at(url); }
};
}  // namespace

TEST_CASE("loader update: exact signed record, closed schema and limits") {
  namespace sig = nl::signatures;
  const auto key = nl::fs::read_file(NL_TEST_KEY_FILE, sig::kMaxSidecar);
  const auto envelope = [&](std::string_view bytes, sig::Purpose use) {
    return sig::sidecar_with({}, sig::sign(sig::FileDigest(use, bytes), key));
  };
  const auto text = record(), good = envelope(text, sig::Purpose::loader_update);
  CHECK(u::authenticate(text, good).key == "test-only");
  CHECK_THROWS_AS(u::authenticate(text, ""), std::exception);
  CHECK_THROWS_AS(u::authenticate(text + " ", good), std::exception);
  CHECK_THROWS_AS(u::authenticate(text, envelope(text, sig::Purpose::render_recipes)), std::exception);
  CHECK_THROWS_AS(u::authenticate(text, std::string(8193, ' ')), std::exception);
  for (const auto& [from, to] :
       std::vector<std::pair<std::string, std::string>>{{"\"schema\":1", "\"schema\":2"},
                                                        {"\"sequence\":3", "\"sequence\":0"},
                                                        {"\"sequence\":3", "\"sequence\":3.5"},
                                                        {"\"disabled\":false", "\"disabled\":0"},
                                                        {"\"issued\":", "\"unused\":0,\"issued\":"},
                                                        {"2026-12-01T00:00:00Z", "2026-02-30T00:00:00Z"},
                                                        {"2027-01-01T00:00:00Z", "2026-12-01T00:00:00Z"},
                                                        {"2027-01-01T00:00:00Z", "2027-01-01T00:00:00+00:00"},
                                                        {"\"0.18.0\"", "\"0.18.0+x\""},
                                                        {"github.com", "github.com.evil"},
                                                        {"/tag/v0.18", "/download/v0.18"},
                                                        {"+1234abcd.zip", "/bad.zip"},
                                                        {"\"size\":17", "\"size\":0"},
                                                        {"-winmm.dll", "-wsock32.dll"},
                                                        {"bin/win64/wsock32.dll", "wsock32.dll"},
                                                        {c, std::string(64, 'A')},
                                                        {"\"revoked\":[]", "\"revoked\":[\"bad\"]"},
                                                        {"\"version\":\"0.17.0-rc.1\"", "\"version\":\"0.18.0\""},
                                                        {"\"size\":17", "\"size\":17,\"extra\":1"}})
    CHECK_THROWS_AS(u::parse_record(changed(from, to)), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("-winmm.dll\",\"size\":17", "-winmm.dll\",\"size\":16777217")),
                  std::exception);
  CHECK_THROWS_AS(u::parse_record(changed(".zip\",\"size\":17", ".zip\",\"size\":268435457")), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("\"revoked\":[]", "\"revoked\":[" + quote(a) + "," + quote(a) + "]")),
                  std::exception);
  // A known row of the RELEASED 0.16.0 (winmm.dll alone, no wsock32.dll) is refused: not the project's version.
  CHECK_THROWS_AS(
      u::parse_record(changed("\"known\":[", "\"known\":[{\"version\":\"0.16.0\",\"winmm\":" + quote(d) + "},")),
      std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("2026-12-01T00:00:00Z", "2026-12-01T24:00:00Z")), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("+1234abcd.zip", "+bad.zip")), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("\"sequence\":3", "\"sequence\":9223372036854775808")), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("\"schema\":1", "\"schema\":1,\"schema\":1")), std::exception);
  CHECK_THROWS_AS(u::parse_record(changed("\"winmm\":" + quote(a), "\"winmm\":" + quote("bad"))), std::exception);
  CHECK(!u::valid_version("1.0.0-" + std::string(123, 'x')));
  CHECK(!u::valid_time("1900-02-29T12:00:00Z"));
  CHECK(u::valid_time("2000-02-29T23:59:59Z"));
  CHECK_THROWS_AS(u::parse_record(text + std::string(65537 - text.size(), ' ')), std::exception);
  CHECK(u::parse_record(text + std::string(65536 - text.size(), ' ')).sequence == 3);
}

TEST_CASE("loader update: installed ownership, freshness and consent bind the exact pair") {
  auto r = u::parse_record(record());
  const u::Pair old{a, b}, lone{a, ""}, target{c, d};
  CHECK(u::installed_version(old, {}, r) == "0.17.0");
  CHECK(u::installed_version(target, {}, r) == r.version);
  CHECK(u::installed_version(u::Pair{a, e}, {}, r) == "0.17.0-rc.1");
  // 0.16.0 cannot update itself: its one winmm.dll is never an installed pair a record names (manual way only).
  CHECK_THROWS_AS(u::installed_version(lone, {}, r), std::exception);
  const auto receipt = u::parse_receipt("{\"schema\":1,\"version\":\"0.17.0\",\"dll_sha256\":" + quote(a) +
                                        ",\"pdb_sha256\":null,\"wsock32\":{\"dll_sha256\":" + quote(b) +
                                        ",\"pdb_sha256\":null},\"installed_utc\":\"2026-11-01T00:00:00Z\"}");
  CHECK(u::installed_version(old, receipt, r) == "0.17.0");
  for (const u::Pair& unknown : {u::Pair{a, c}, u::Pair{c, b}, u::Pair{"", ""}, u::Pair{"", b}}) {
    CHECK_THROWS_AS(u::installed_version(unknown, receipt, r), std::exception);
    CHECK_THROWS_AS(u::installed_version(unknown, {}, r), std::exception);
  }
  CHECK_THROWS_AS(u::installed_version(lone, receipt, r), std::exception);
  constexpr auto now = "2026-12-02T00:00:00Z";
  u::History h;
  CHECK(u::offer(r, h, now, "0.17.0").empty());
  CHECK(!u::offer(r, h, now, "0.18.0").empty());
  CHECK(u::offer(r, h, "2027-01-01T00:00:00Z", "0.17.0") == u::no_information);  // expired: no information
  CHECK(u::offer(r, h, "2026-11-30T23:59:59Z", "0.17.0") == u::no_information);
  u::Consent consent{r.version, 3, target, now, r.digest};
  CHECK(u::online(r, h, consent, now) == u::Decision::proceed);
  CHECK(u::online({}, h, consent, now) == u::Decision::defer);
  r.sequence++;
  CHECK(u::online(r, h, consent, now) == u::Decision::proceed);
  r.disabled = true;
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);
  r.disabled = false;
  r.revoked.insert(c);
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);
  r.revoked.clear();
  r.files[1].hash = b;
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);
  r = u::parse_record(record());
  h.sequence = 4;
  CHECK(!u::offer(r, h, now, "0.17.0").empty());
  h.sequence = r.sequence;
  h.digest = a;
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);  // equivocation cancels (M6)
  h.sequence = r.sequence + 1;
  h.digest = d;
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);  // older than one accepted
  h.sequence = 0;
  h.digest.clear();
  r.version = "0.18.1";
  ++r.sequence;
  CHECK(u::online(r, h, consent, now) == u::Decision::cancel);
  h.sequence = 0;
  h.failed.insert(r.version);
  CHECK(u::offer(r, h, now, "0.17.0") == u::rolled_back_before);  // not offered by itself again (M2)
  CHECK(u::offer(r, h, now, "0.17.0", true).empty());              // the player may choose it deliberately
  r.disabled = true;
  CHECK(!u::offer(r, h, now, "0.17.0", true).empty());  // nothing else is waived
}

TEST_CASE("loader update: transport refuses redirects outside release hosts and bounds response bodies") {
  Source source;
  const std::string url(u::record_url), asset_url = "https://release-assets.githubusercontent.com/x?q=abc";
  source.replies[url] = {302, asset_url, {}};
  source.replies[asset_url] = {200, {}, "hello"};
  CHECK(u::download(source, url, 5) == "hello");
  CHECK_THROWS_AS(u::download(source, url, 4), std::exception);
  for (const auto* redirect :
       {"http://github.com/x", "https://github.com:9443/x", "https://evil/github.com", "https://github.com@evil/x",
        "https://github.com.evil/x", "https://github.com\\@evil/x", "//evil/x"}) {
    source.replies[url].location = redirect;
    CHECK_THROWS_AS(u::download(source, url, 5), std::exception);
  }
  source.replies[url] = {404, {}, {}};
  CHECK(!u::download(source, url, 5));
  CHECK_THROWS_AS(u::download(source, url + ".sig", 5), std::exception);
  CHECK_THROWS_AS(u::download(source, "https://github.com/another/release", 5), std::exception);
  source.replies[url] = {302, url, {}};
  CHECK_THROWS_AS(u::download(source, url, 5), std::exception);
  source.replies[url] = {302, "/redirected", {}};
  source.replies["https://github.com/redirected"] = {200, {}, "x"};
  CHECK(u::download(source, url, 1) == "x");
  CHECK_THROWS_AS(u::check_bytes({"x", 4, nl::sha256::of("data")}, "dat"), std::exception);
}

TEST_CASE("loader update: the released 0.16.0 is offered nothing but the manual way") {
  // Its single winmm.dll has no updater, and no record may list a release without both DLLs.
  CHECK_THROWS_AS(u::parse_record(changed(",\"wsock32\":" + quote(e), "")), std::exception);
  const auto r = u::parse_record(record());
  const auto receipt016 = u::parse_receipt("{\"schema\":1,\"version\":\"0.16.0\",\"dll_sha256\":" + quote(d) +
                                           ",\"pdb_sha256\":null}");
  CHECK_THROWS_AS(u::installed_version(u::Pair{d, ""}, receipt016, r), std::exception);
  CHECK_THROWS_AS(u::installed_version(u::Pair{d, ""}, {}, r), std::exception);
}

TEST_CASE("loader update: the capability is decided without loading WinHTTP") {
  // M3: every start may ask (acknowledge, the capability registry); only a click binds WinHTTP.
  const bool loaded_before = GetModuleHandleW(L"winhttp.dll") != nullptr;
  (void)nl::update::available();
  if (!loaded_before) CHECK(GetModuleHandleW(L"winhttp.dll") == nullptr);
}

TEST_CASE("loader update: the package's offer and GitHub's, the newer wins and the package a tie") {
  // ADR 0323: both records pass the same checks; this decides between two that may both be installed.
  auto package = u::parse_record(record()), github = package;
  CHECK(!u::github_preferred(package, github));  // the same release: the package
  github.version = "0.18.1";
  CHECK(u::github_preferred(package, github));
  package.version = "0.19.0";
  CHECK(!u::github_preferred(package, github));
  github.version = "0.19.0-rc.1";
  CHECK(!u::github_preferred(package, github));  // a prerelease of the same version is older
}
