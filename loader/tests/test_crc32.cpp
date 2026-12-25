#include "nl/crc32.h"
#include "nl_test.h"
#include <vector>

TEST_CASE("crc32: standard check values") {
  CHECK(nl::crc32("123456789", 9) == 0xCBF43926u);
  CHECK(nl::crc32("", 0) == 0u);
  const char text[] = "The quick brown fox jumps over the lazy dog";
  CHECK(nl::crc32(text, sizeof(text) - 1) == 0x414FA339u);
}

TEST_CASE("crc32: incremental updates equal one pass") {
  const char text[] = "The quick brown fox jumps over the lazy dog";
  const auto whole = nl::crc32(text, sizeof(text) - 1);
  CHECK(nl::crc32_update(nl::crc32(text, 10), text + 10, sizeof(text) - 11) == whole);
}

TEST_CASE("crc32: all offsets and tails agree with the bitwise rule and zlib at a GMA buffer boundary") {
  std::vector<unsigned char> data(65571);
  for (std::size_t i = 0; i < data.size(); ++i) data[i] = static_cast<unsigned char>(i * 37 + (i >> 8));
  CHECK(nl::crc32(data.data(), data.size()) == 0x2c8da86cu);  // Python zlib.crc32
  for (std::size_t offset = 0; offset < 16; ++offset) {
    const auto* p = data.data() + offset;
    std::uint32_t reference = ~0xA3217856u;
    for (std::size_t n = 0; n < 276; ++n) {
      CHECK(nl::crc32_update(0xA3217856u, p, n) == ~reference);
      reference ^= p[n];
      for (int bit = 0; bit < 8; ++bit)
        reference = (reference & 1u) ? 0xEDB88320u ^ (reference >> 1) : reference >> 1;
    }
  }
  for (std::size_t split = 65520; split < 65560; ++split) {
    const auto partial = nl::crc32(data.data(), split);
    CHECK(nl::crc32_update(partial, data.data() + split, data.size() - split) == 0x2c8da86cu);
  }
}
