#include <windows.h>
#include <cstdint>

// The test copies this image to a temporary bin/win64 only. Its packet has a
// predictable pattern and a short first read, and accepts just one name and size.
extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadPackedV1(
    const char* name, std::uint32_t length, std::uint64_t size,
    std::uint64_t offset, void* output, std::uint32_t count) {
  if (!name || length != 64 || size != 0x80000080ull || offset > size || count > size - offset) return 0;
  for (std::uint32_t i = 0; i < length; ++i)
    if (name[i] != 'a') return 0;
  if (!count) return !output && !offset ? 1 : 0;
  if (!output || count > 48 * 1024) return 0;
  if (!offset && count > 1) count /= 2;
  for (std::uint32_t i = 0; i < count; ++i)
    static_cast<unsigned char*>(output)[i] = static_cast<unsigned char>(offset + i);
  return count;
}

extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadDdsV1(
    const char*, std::uint32_t, std::uint64_t offset, void* output, std::uint32_t count,
    std::uint64_t* size, char* digest) {
  constexpr std::uint64_t length = 49153;
  if (offset > length || count > length - offset) return 0;
  if (!count) {
    if (!size || !digest || output || offset) return 0;
    *size = length;
    for (int i = 0; i < 64; ++i) digest[i] = '1';
    digest[64] = 0;
    return 1;
  }
  if (!output) return 0;
  for (std::uint32_t i = 0; i < count; ++i)
    static_cast<unsigned char*>(output)[i] = static_cast<unsigned char>(offset + i);
  return count;
}
