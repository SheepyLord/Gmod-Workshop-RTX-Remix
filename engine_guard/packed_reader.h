#pragma once

#include <windows.h>

#include <array>
#include <cstdint>
#include <filesystem>
#include <string_view>

namespace nl::engine_guard::packed_reader {

// A packet in a mounted Model Hotloader pack. Only the loaded bootstrap knows
// its archive, range and generation. Client and server use the same ABI.
using Reader = std::uint32_t(WINAPI*)(const char*, std::uint32_t, std::uint64_t, std::uint64_t, void*, std::uint32_t);
using Chunk = std::array<char, 48 * 1024>;
using DdsReader = std::uint32_t(WINAPI*)(const char*, std::uint32_t, std::uint64_t, void*, std::uint32_t,
                                        std::uint64_t*, char*);
struct DdsInfo {
  std::uint64_t size = 0;
  std::array<char, 65> digest{};
};

// Looks up an existing export by the full bootstrap path. Does not load a DLL.
Reader find(const std::filesystem::path& root) noexcept;
DdsReader find_dds(const std::filesystem::path& root) noexcept;

// Only client-side previews use this interface. The zero-count probe returns the
// verified member's length and SHA-256. Positive requests must be filled exactly.
std::uint32_t read_dds(DdsReader reader, std::string_view path, double offset, double count, Chunk& output, DdsInfo& info) noexcept;

// Numeric arguments arrive as Lua numbers. Return one for a successful probe
// (offset=count=0), the byte count for a read, or zero on any failure.
std::uint32_t read(Reader reader, std::string_view digest, double packed, double offset, double count, Chunk& output) noexcept;

}  // namespace nl::engine_guard::packed_reader
