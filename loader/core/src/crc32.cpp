#include "nl/crc32.h"

#include <bit>
#include <cstring>

namespace nl {

namespace {

// Slicing-by-eight for the reflected GMA polynomial. Each extra row
// advances the preceding one's remainder by one more zero byte.
struct Tables {
  std::uint32_t row[8][256]{};
  constexpr Tables() {
    for (std::uint32_t byte = 0; byte < 256; ++byte) {
      auto c = byte;
      for (int bit = 0; bit < 8; ++bit) c = (c & 1u) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
      row[0][byte] = c;
    }
    for (int i = 1; i < 8; ++i) {
      for (int byte = 0; byte < 256; ++byte) {
        const auto c = row[i - 1][byte];
        row[i][byte] = row[0][c & 0xffu] ^ (c >> 8);
      }
    }
  }
};
constexpr Tables table{};

}  // namespace

std::uint32_t crc32_update(std::uint32_t crc, const void* data, std::size_t size) noexcept {
  const auto* bytes = static_cast<const unsigned char*>(data);
  crc = ~crc;
  const auto& t = table.row;
  if constexpr (std::endian::native == std::endian::little) {
    while (size >= 8) {
      std::uint32_t low, high;
      std::memcpy(&low, bytes, 4);
      std::memcpy(&high, bytes + 4, 4);
      low ^= crc;
      crc = t[7][low & 255u] ^ t[6][(low >> 8) & 255u] ^ t[5][(low >> 16) & 255u] ^ t[4][low >> 24] ^
            t[3][high & 255u] ^ t[2][(high >> 8) & 255u] ^ t[1][(high >> 16) & 255u] ^ t[0][high >> 24];
      bytes += 8;
      size -= 8;
    }
  }
  for (std::size_t i = 0; i < size; ++i) crc = t[0][(crc ^ bytes[i]) & 255u] ^ (crc >> 8);
  return ~crc;
}

}  // namespace nl
