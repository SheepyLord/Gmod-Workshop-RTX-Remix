// Test-only stand-in loaded under the exact isolated game root by writer_tests,
// as the loader's winmm.dll and as the renderer's d3d9.dll.
#include <Windows.h>
#include <cstdint>
#include <cstring>
#include <string_view>

namespace {
const char* data;
std::uint64_t length;
char stamp;
bool shortRead;
unsigned* probes;
unsigned* chunks;
} // namespace

extern "C" __declspec(dllexport) void WINAPI SetFixtureDds(
    const char* bytes, std::uint64_t size, char revision, bool truncate,
    unsigned* probeCount, unsigned* chunkCount) {
    data = bytes;
    length = size;
    stamp = revision;
    shortRead = truncate;
    probes = probeCount;
    chunks = chunkCount;
}

extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadDdsV1(
    const char* path, std::uint32_t len, std::uint64_t offset, void* out,
    std::uint32_t count, std::uint64_t* size, char* digest) {
    if (!data) return 0;
    if (!count) ++*probes;
    if (std::string_view(path, len) != "rtx-remix/mods/pack/maps/a.dds" ||
        offset > length || count > length - offset || count > 48 * 1024) return 0;
    if (!count) {
        if (offset || out || !size || !digest) return 0;
        *size = length;
        std::memset(digest, stamp, 64);
        digest[64] = 0;
        return 1;
    }
    if (!out) return 0;
    ++*chunks;
    std::memcpy(out, data + offset, count);
    return shortRead ? count - 1 : count;
}

// The renderer's reader of packed textures has the same form.
extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadPackedDdsV1(
    const char* path, std::uint32_t len, std::uint64_t offset, void* out,
    std::uint32_t count, std::uint64_t* size, char* digest) {
    return NativeLoaderReadDdsV1(path, len, offset, out, count, size, digest);
}
