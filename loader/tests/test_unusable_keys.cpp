// Dedicated alternate table. This target exists solely to test a damaged enrollment.
#include "nl/signatures.h"
#include "nl/fs.h"
#include "nl_test.h"
#include <initializer_list>
#include <utility>
#ifndef NL_TEST_HOOKS
#error Test fixture table
#endif
namespace nl::signatures {
std::span<const PublicKey> trusted_keys() noexcept {
  static constexpr PublicKey table[] = {
    {"broken", 3, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==", Kind::development},
    {"test-only", 3, "VPqLKi/wSgq/bqXL1ZG6HCkPCDUZrWS45hae6LlovyQlG7lFxo5Fh8w5vf/ve3MGgMZHx7pD9gVT0szRZPu8+A==", Kind::development},
    // The same point under another id: the test makes Windows refuse it with other statuses.
    {"refused", 3, "VPqLKi/wSgq/bqXL1ZG6HCkPCDUZrWS45hae6LlovyQlG7lFxo5Fh8w5vf/ve3MGgMZHx7pD9gVT0szRZPu8+A==", Kind::development}
  };
  return table;
}
}
TEST_CASE("enrollment: an unusable point fails the health check and a later co-signature still verifies") {
  namespace sig = nl::signatures;
  CHECK_THROWS_AS(sig::validate_trusted_keys(), std::runtime_error);
  const sig::FileDigest hash(sig::Purpose::render_recipes, "fixture");
  auto good = sig::sign(hash, nl::fs::read_file(NL_TEST_KEY_FILE, 8192));
  const auto envelope = sig::sidecar_with({{"broken", good.signature}}, good);
  std::vector<std::string> notes;
  CHECK(sig::verify(hash, envelope, &notes) == "test-only");
  CHECK(notes.size() == 1 && notes.front().find("broken") != std::string::npos);
}

TEST_CASE("enrollment: any refusal of a candidate by Windows skips it and the next signature is still tried") {
  namespace sig = nl::signatures;
  const sig::FileDigest hash(sig::Purpose::render_recipes, "fixture");
  auto good = sig::sign(hash, nl::fs::read_file(NL_TEST_KEY_FILE, 8192));
  const auto envelope = sig::sidecar_with({{"refused", good.signature}}, good);
  struct Reset { ~Reset() { nl::signatures::force_cng_status_for_test({}, 0, 0); } } reset;
  // Without a refusal the first candidate verifies (the same point signed the file).
  CHECK(sig::verify(hash, envelope) == "refused");
  // STATUS_NOT_SUPPORTED and STATUS_NO_MEMORY at the import, STATUS_INTERNAL_ERROR at the check.
  for (const auto& [import_status, check_status] : std::initializer_list<std::pair<long, long>>{
           {static_cast<long>(0xc00000bbu), 0}, {static_cast<long>(0xc0000017u), 0}, {0, static_cast<long>(0xc00000e5u)}}) {
    sig::force_cng_status_for_test("refused", import_status, check_status);
    std::vector<std::string> notes;
    CHECK(sig::verify(hash, envelope, &notes) == "test-only");
    REQUIRE(notes.size() == 1);
    CHECK(notes.front().find("unusable enrolled signing key refused") == 0);
    CHECK(notes.front().find("CNG 0xc") != std::string::npos);
  }
  // The only candidate refused: the verification fails, naming it.
  sig::force_cng_status_for_test("refused", static_cast<long>(0xc00000bbu), 0);
  const auto alone = sig::sidecar_with({}, {"refused", good.signature});
  std::string failure;
  try { sig::verify(hash, alone); } catch (const std::runtime_error& error) { failure = error.what(); }
  CHECK(failure.find("no valid co-signature") != std::string::npos);
}
