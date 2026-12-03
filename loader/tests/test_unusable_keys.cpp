// Dedicated alternate table. This target exists solely to test a damaged enrollment.
#include "nl/signatures.h"
#include "nl/fs.h"
#include "nl_test.h"
#ifndef NL_TEST_HOOKS
#error Test fixture table
#endif
namespace nl::signatures {
std::span<const PublicKey> trusted_keys() noexcept {
  static constexpr PublicKey table[] = {
    {"broken", 3, "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==", Kind::development},
    {"test-only", 3, "VPqLKi/wSgq/bqXL1ZG6HCkPCDUZrWS45hae6LlovyQlG7lFxo5Fh8w5vf/ve3MGgMZHx7pD9gVT0szRZPu8+A==", Kind::development}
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
