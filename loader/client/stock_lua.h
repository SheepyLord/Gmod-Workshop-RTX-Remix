#pragma once
#include <cstddef>
#include <optional>
#include <string_view>

namespace nl::client::stock_lua {
enum class Build { none, poc_x64, field_main };

// Exact, package-pinned stock Lua bytes. A checked lua_shared.dll profile is required,
// but a remote server may send either known depot version to that client. A missing
// path or changed byte is not trusted to run outside the server view.
std::optional<std::string_view> expected_sha256(Build build, std::string_view path) noexcept;
bool matches(Build build, std::string_view path, std::string_view contents) noexcept;
std::size_t path_count() noexcept;
}
