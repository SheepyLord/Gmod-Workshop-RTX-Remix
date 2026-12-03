#include "nl/capabilities.h"
#include "nl/fs.h"
#include "nl/signatures.h"
#include "nl_test.h"
#include <algorithm>
#include <windows.h>

namespace {
namespace sig = nl::signatures;
constexpr auto recipes = sig::Purpose::render_recipes;
constexpr auto update = sig::Purpose::loader_update;
const std::string bytes("a\r\nb\0", 5);  // exact bytes, including the final NUL
std::string key() { return nl::fs::read_file(NL_TEST_KEY_FILE, sig::kMaxSidecar); }
}

TEST_CASE("signatures: the domain and exact file bytes bind a signature to one purpose") {
  CHECK(nl::sha256::to_hex(sig::FileDigest(recipes, bytes).hash) == nl::sha256::of("gmod-native-loader signed file v1\nrender-recipes\n" + bytes));
  const auto entry = sig::sign(sig::FileDigest(recipes, bytes), key());
  const auto envelope = sig::sidecar_with({}, entry);
  CHECK(sig::unbase64(entry.signature).size() == 64);
  const auto caps = nl::capabilities::available();
  CHECK(std::is_sorted(caps.begin(), caps.end()));
#ifdef NL_RELEASE_BUILD
  CHECK(!sig::trusts(recipes));
  CHECK(sig::trusts(update));
  CHECK(std::find(caps.begin(), caps.end(), nl::capabilities::signed_render_recipes) == caps.end());
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(recipes, bytes), envelope), std::runtime_error);
  const auto other = sig::sidecar_with({}, sig::sign(sig::FileDigest(update, bytes), key()));
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(update, bytes), other), std::runtime_error);
#else
  CHECK(std::find(caps.begin(), caps.end(), nl::capabilities::signed_render_recipes) != caps.end());
  CHECK(sig::verify(sig::FileDigest(recipes, bytes), envelope) == "test-only");
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(update, bytes), envelope), std::runtime_error);
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(recipes, "another file"), envelope), std::runtime_error);
  auto flipped = bytes;
  flipped.back() ^= 1;
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(recipes, flipped), envelope), std::runtime_error);
  auto raw = sig::unbase64(entry.signature);
  raw.front() ^= 1;
  const auto bad = sig::sidecar_with({}, {entry.key, sig::base64(raw)});
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(recipes, bytes), bad), std::runtime_error);
  const auto unknown = sig::sidecar_with({}, {"unknown", entry.signature});
  CHECK_THROWS_AS(sig::verify(sig::FileDigest(recipes, bytes), unknown), std::runtime_error);
  const auto mixed = sig::sidecar_with(sig::parse_sidecar(unknown), entry);
  CHECK(sig::verify(sig::FileDigest(recipes, bytes), mixed) == "test-only");
  CHECK(sig::parse_sidecar(sig::sidecar_with(sig::parse_sidecar(mixed), entry)).size() == 2);
#endif
}

TEST_CASE("signatures: strict envelopes, canonical base64 and size limits") {
  CHECK_THROWS_AS(sig::purpose("arbitrary"), std::runtime_error);
  const std::string entry = R"({"key":"test-only","algorithm":"ecdsa-p256-sha256","signature":")" +
                            sig::base64(std::string(64, '\0')) + "\"}";
  const std::string start = "{\"schema\":1,\"signatures\":[";
  std::string body = entry;
  for (int i = 1; i < 8; ++i) body += "," + entry;
  const auto eight = start + body + "]}";
  CHECK(sig::parse_sidecar(eight).size() == 8);
  CHECK_THROWS_AS(sig::parse_sidecar(start + body + "," + entry + "]}"), std::runtime_error);
  CHECK_THROWS_AS(sig::sidecar_with(sig::parse_sidecar(eight), {"ninth", "AA=="}), std::runtime_error);
  CHECK_THROWS_AS(sig::parse_sidecar(std::string(sig::kMaxSidecar + 1 - eight.size(), ' ') + eight), std::runtime_error);
  CHECK(sig::parse_sidecar(std::string(sig::kMaxSidecar - eight.size(), ' ') + eight).size() == 8);
  for (const auto& bad : std::vector<std::string>{
      "{}", start + "]}", start + entry + "],\"other\":0}", start + entry + "],\"schema\":1}",
      start + entry.substr(0, entry.size() - 1) + ",\"other\":true}]}",
      R"({"schema":1,"signatures":[{"key":"unknown","algorithm":"other","signature":"AA=="}]})",
      R"({"schema":2,"signatures":[]})", start + entry + ",{}]}", eight + "x"})
    CHECK_THROWS_AS(sig::parse_sidecar(bad), std::runtime_error);
  for (const auto* bad : {"YQ", "YR==", "==AA", "AA=A", "A===", "AAA!", "AA==AAAA", "AAA\n"})
    CHECK_THROWS_AS(sig::unbase64(bad), std::runtime_error);
  CHECK(sig::unbase64("YQ==") == "a");
  CHECK(sig::unbase64("YWI=") == "ab");
  CHECK(sig::unbase64("YWJj") == "abc");
}

TEST_CASE("signatures: SHA-256, ECDSA and current-user protection use the Windows system directory") {
  const auto pair = sig::generate("ephemeral", false);
  CHECK(!sig::sign(sig::FileDigest(recipes, bytes), pair.private_json).signature.empty());
  wchar_t system[32768]{};
  const auto size = GetSystemDirectoryW(system, 32768);
  REQUIRE(size && size < 32768);
  for (const auto* name : {L"bcrypt.dll", L"crypt32.dll"}) {
    const auto expected = std::filesystem::path(system) / name;
    const auto module = GetModuleHandleW(expected.c_str());
    REQUIRE(module != nullptr);
    wchar_t loaded[32768]{};
    const auto length = GetModuleFileNameW(module, loaded, 32768);
    REQUIRE(length && length < 32768);
    CHECK(CompareStringOrdinal(loaded, -1, expected.c_str(), -1, TRUE) == CSTR_EQUAL);
  }
}

TEST_CASE("signatures: all enrolled points import and the release key validates its purpose") {
  sig::validate_trusted_keys();
  const auto sidecar = R"({"schema":1,"signatures":[{"key":"test-update-only","algorithm":"ecdsa-p256-sha256","signature":"h0aPiiUuPPMTjwfYMzM+1vTxH8af82g3kqpOFL2tNQOad4XTwRNUmHwFYZFT3SxvvD/0/Fb/7dGNbAdoN7AEHg=="}]})";
  CHECK(sig::verify({update, "release policy fixture"}, sidecar) == "test-update-only");
  CHECK_THROWS_AS(sig::verify({recipes, "release policy fixture"}, sidecar), std::runtime_error);
}

namespace {
template<class T> struct InspectFree {
  using value_type = T;
  inline static unsigned frees = 0;
  T* allocate(std::size_t n) { return std::allocator<T>{}.allocate(n); }
  void deallocate(T* p, std::size_t n) noexcept {
    const auto* erased = reinterpret_cast<const unsigned char*>(p);
    for (std::size_t i = 0; i < n * sizeof(T); ++i) CHECK(erased[i] == 0);
    ++frees;
    std::allocator<T>{}.deallocate(p,n);
  }
};
}
TEST_CASE("signing secrets: narrow and wide allocations are erased on growth and exception") {
  try {
    sig::SecretBuffer<char, InspectFree<char>> decoded;
    sig::SecretBuffer<wchar_t, InspectFree<wchar_t>> environment;
    for (int i = 0; i < 160; ++i) { decoded.push_back('X'); environment.push_back(L'Y'); }
    throw std::runtime_error("fixture");
  } catch (const std::runtime_error&) {}
  CHECK(InspectFree<char>::frees > 1);
  CHECK(InspectFree<wchar_t>::frees > 1);
}

#ifdef NL_RELEASE_BUILD
#include "nl/loader_update.h"
TEST_CASE("signatures: a release build refuses an update record signed only by a development key (ADR 0321)") {
  // The same refusal whether the record came from GitHub or was delivered with the RTX package: nothing is offered
  // and the reason is one plain line for the log.
  const std::string a(64, 'a'), b(64, 'b'), stem = "gmod-native-loader-0.18.0";
  const auto asset = [](const std::string& name, const std::string& hash) {
    return "{\"asset\":\"" + name + "\",\"size\":17,\"sha256\":\"" + hash + "\"}";
  };
  const std::string record =
      "{\"schema\":1,\"sequence\":3,\"issued\":\"2026-12-01T00:00:00Z\",\"expires\":\"2027-01-01T00:00:00Z\","
      "\"disabled\":false,\"release\":{\"version\":\"0.18.0\",\"url\":\"" + std::string(nl::update::releases) +
      "/tag/v0.18.0\",\"zip\":" + asset(stem + "+1234abcd.zip", a) + ",\"files\":{\"bin/win64/winmm.dll\":" +
      asset(stem + "-winmm.dll", a) + ",\"bin/win64/wsock32.dll\":" + asset(stem + "-wsock32.dll", b) +
      "}},\"revoked\":[],\"known\":[]}";
  CHECK(nl::update::parse_record(record).sequence == 3);  // a valid record: only its signature is refused
  const auto development = sig::sidecar_with({}, sig::sign(sig::FileDigest(update, record), key()));
  bool refused = false;
  try {
    (void)nl::update::authenticate(record, development);
  } catch (const std::exception& e) {
    refused = true;
    const std::string why = e.what();
    CHECK(!why.empty());
    CHECK(why.find('\n') == std::string::npos);
  }
  CHECK(refused);
}
#endif
