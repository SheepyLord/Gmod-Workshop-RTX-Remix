#pragma once
// What the stand-in filesystem_stdio.dll (fake_file_system.cpp) shares with the tests that load it.
#include <cstdint>

namespace fake_files {

using Archive = void* (*)();                                             // nl_archive: the one archive
using Clear = void (*)();                                                // nl_clear: no files, no numbers
using Add = int (*)(const char* name, unsigned size, int method);        // nl_add: one more file, and its place
using Of = int (*)(int file);                                            // nl_unpacked, nl_elsewhere, nl_broken
using Size = unsigned (*)(int file);                                      // nl_size
using Number = int (*)();                                                // nl_at_once; nl_here: by the thread that asks
using Pause = void (*)(unsigned milliseconds);                           // nl_pause: each unpacking takes this long
using Layout = void (*)(unsigned base, unsigned list);                   // nl_layout: another build's offsets
using Code = unsigned char* (*)();                                       // nl_code: the read function's code, writable
using Table = void** (*)();                                              // nl_table: the archive's functions, writable
using Create = void* (*)(const char* name, int* code);                   // CreateInterface

// The archive's own read, number 7 of its functions.
using Read = int (*)(void* archive, int file, void* to, int room, int bytes, std::int64_t at);
constexpr int kLzma = 14, kStored = 0;
constexpr std::int64_t kBegin = 4096;  // where the archive's files begin

inline unsigned char byte_of(int file, unsigned at) {
  return static_cast<unsigned char>(file * 131 + at * 7 + (at >> 8));
}

}  // namespace fake_files
