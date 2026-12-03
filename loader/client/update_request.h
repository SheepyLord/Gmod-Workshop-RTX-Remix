#pragma once
#include <filesystem>
namespace nl::client {
using ReviewUpdate = void(__stdcall*)();
// Only a current active RTX report advertising self-update can expose the running bootstrap's no-argument request.
// `check` selects the player's explicit "Check for a loader update" (the package's offer and GitHub's release);
// otherwise "Review update", the offer the RTX package delivered, without the network (ADR 0323).
ReviewUpdate update_request(const std::filesystem::path& root, bool check = false) noexcept;
}  // namespace nl::client
