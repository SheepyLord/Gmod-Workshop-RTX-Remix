#pragma once
#include <cstddef>
#include <cstdint>

namespace nl::proxy {
// One export of the system DLL a proxy stands in for: its first name (null for an ordinal-only
// export) and its ordinal. The generated exports.h of each proxy lists them (generate_exports.py).
struct ExportSpec { const char* name; std::uint16_t ordinal; };
}  // namespace nl::proxy
