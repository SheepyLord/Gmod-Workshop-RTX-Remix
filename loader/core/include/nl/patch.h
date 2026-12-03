#pragma once
// In-memory byte patches for engine DLLs (M5, ADR 0010). A patch names a byte pattern (with
// wildcards) that must occur exactly once in the module's mapped image, and the bytes to write at an
// offset inside that match. The bootstrap applies them when a DLL is mapped, before its code runs,
// in place of the on-disk patches the classic RTX install writes into its copy of the game.

#include "nl/manifest.h"

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace nl::patch {

// Offsets of the first `limit` matches of `pattern` (-1 = any byte) in [data, data + size).
std::vector<std::size_t> find(const std::uint8_t* data, std::size_t size, const std::vector<int>& pattern,
                              std::size_t limit = 2);

// A readable range of a mapped module: one section.
struct Section {
  std::uint8_t* data = nullptr;
  std::size_t size = 0;
};

// The sections of a module mapped at `base` (a PE32+ image). Empty if the headers are not valid.
std::vector<Section> sections(void* base);

enum class Code : unsigned char { pending, applied, absent, ambiguous, unreadable, invalid, protection, changed,
                                  write_failed, restore_failed, flush_failed, mapped_before_activation,
                                  // A module named like a signed target, mapped under a path the watcher could not
                                  // match to bin/win64/<module>: not patched (ADR 0311).
                                  unrecognised_path };
struct Compiled {
  std::vector<int> pattern;
  std::vector<std::uint8_t> replacement;
  std::size_t offset{}, anchor{};
};
Compiled compile(const manifest::Patch& spec);
struct Attempt { Code code; std::uintptr_t address = 0; };
Attempt apply_compiled(void* image, std::size_t mapped_size, const Compiled& patch) noexcept;
const char* outcome(Code code, bool signed_recipe) noexcept;
const char* reason(Code code, bool signed_recipe) noexcept;
#ifdef NL_TEST_HOOKS
void fail_next_write_step(Code code) noexcept;
#endif

struct Result {
  std::string module;
  std::string name;
  std::string result;  // applied, skipped, or absent (signed recipes for other engine builds)
  std::string reason;  // why skipped
  std::uintptr_t address = 0;
};

// Applies `patch` to the module mapped at `base` if its pattern occurs exactly once across the
// module's sections; otherwise changes nothing and says why. The write makes the page writable for
// the moment it takes and flushes the instruction cache.
Result apply(void* base, std::string_view module, const manifest::Patch& patch, bool absent_ok = false);

}  // namespace nl::patch
