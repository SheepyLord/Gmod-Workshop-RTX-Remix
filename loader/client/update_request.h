#pragma once
#include <filesystem>
namespace nl::client {
using ReviewUpdate = void(__stdcall*)();
// Only a current active RTX report advertising self-update can expose the running bootstrap's no-argument request.
ReviewUpdate update_request(const std::filesystem::path& root) noexcept;
}  // namespace nl::client
