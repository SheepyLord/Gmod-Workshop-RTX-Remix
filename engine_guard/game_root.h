#pragma once
// Both game layouts load this module from the same garrysmod/lua/bin folder (ADR 0309).
#include <string>
#include <string_view>

namespace nl::engine_guard {

// The root in an absolute <root>/garrysmod/lua/bin/<module>.dll path. A drive root keeps its separator.
// An empty result means that this path cannot name the deployed module.
std::wstring_view root_from_module_path(std::wstring_view path) noexcept;

// The installed module's garrysmod folder, empty when the root cannot be identified. No ancestor search.
const std::wstring& garrysmod_folder() noexcept;
inline constexpr char kNoGameRoot[] = "off: the module's game root could not be identified from garrysmod/lua/bin";

}  // namespace nl::engine_guard
