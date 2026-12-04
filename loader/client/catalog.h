#pragma once
#include "nl/activate.h"
#include "nl/config.h"
#include "nl/journal.h"
#include <filesystem>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace nl::client {
inline constexpr std::string_view kPackage = "gmod-rtx-remix";
inline constexpr std::string_view kModule = "garrysmod/lua/bin/gmsv_nlrtxclient_win64.dll";
struct Script {
  std::string package;  // the journal's id of the package that deployed it: kPackage or another verified package
  std::string addon;
  std::string path;
  std::string text;
};
struct Catalog {
  std::string identity;
  std::string runtime;
  bool signed_render_recipes = false;  // diagnostic from this process's loader, never a Lua grant
  std::map<std::string, Script> scripts;
  std::vector<std::string> packages;  // ADR 0336: the other verified packages whose Lua is in `scripts`
  std::vector<std::string> skipped;   // ADR 0336: other packages left out, "<id>: <why>"
};
// The exact Lua files of the allowlisted RTX package enter the snapshot, and (ADR 0336) those of every other RTX
// package the committed generation holds from a subscribed Workshop item. Every byte is checked against the committed
// generation; no virtual filesystem or writable DATA code is used. The RTX package fails closed; another package that
// fails a check is left out whole, with why in `skipped`, and never costs the RTX package its payload.
Catalog prepare(const std::filesystem::path& root, const config::Config& config,
                const journal::Generation& generation);
bool native_bootstrap_present(const journal::Generation& generation);
// Exact distribution item or an explicitly allowlisted local/development source (ADR 0052).
bool allowed_runtime_source(const std::filesystem::path& root, const config::Config& config,
                            const journal::Package& package);
// ADR 0336: another package whose Lua may run in a multiplayer client realm: an RTX package (requires_remix) the
// loader deployed from a Workshop item (it deploys only subscribed items' content packages, ADR 0111). Local and
// development sources never qualify. The RTX package itself is never one (allowed_runtime_source decides it).
bool allowed_content_source(const std::filesystem::path& root, const config::Config& config,
                            const journal::Package& package);
// Reads this process's completed loader report. Older or unreadable reports give false.
bool signed_render_session(const std::filesystem::path& root) noexcept;
bool secure_render_patch_set(std::string_view owner, const manifest::PatchSet& set);
// Why an activating plan must fall back to vanilla, or empty. With patch_sets.allow_rtx_render_patches
// false and the general gate closed (require_insecure, no -insecure in `command_line` nor in the
// arguments the plan adds), the reviewed rendering recipes would be skipped: the renderer crashed
// without them (ADR 0052, ADR 0056).
std::string render_recipes_refusal(const activate::Plan& plan, std::wstring_view command_line);
}
