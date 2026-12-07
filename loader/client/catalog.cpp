#include "catalog.h"
#include "nl/cmdline.h"
#include "nl/capabilities.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/status.h"
#include "nl/fs.h"
#include "nl/sha256.h"
#include "nl/paths.h"
#include <algorithm>
#include <set>
#include <stdexcept>

namespace nl::client {
namespace {
std::string lower(std::string value) {
  for (char& c : value) if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  return value;
}
bool same_path(const std::filesystem::path& a, const std::filesystem::path& b) {
  return lower(fs::utf8(std::filesystem::absolute(a).lexically_normal())) ==
         lower(fs::utf8(std::filesystem::absolute(b).lexically_normal()));
}
// A local or development package whose archive or folder the configuration lists.
bool listed_source(const std::filesystem::path& root, const config::Config& config, const journal::Package& package) {
  const auto location = fs::join(root, package.location);
  const auto& allowed = package.source == "local" ? config.local : config.dev_folders;
  return std::any_of(allowed.begin(), allowed.end(), [&](const auto& value) { return same_path(location, fs::join(root, value)); });
}
// The Workshop item a package came from: its absolute location is <...>/workshop/content/4000/<item>/<file>. Empty
// for any other location.
std::string workshop_item(const journal::Package& package) {
  if (package.source != "workshop" || !std::filesystem::path(package.location).is_absolute()) return {};
  const auto item = std::filesystem::path(package.location).parent_path();
  const auto content = item.parent_path().parent_path();
  if (lower(fs::utf8(content.filename())) != "content" ||
      lower(fs::utf8(content.parent_path().filename())) != "workshop" ||
      fs::utf8(item.parent_path().filename()) != "4000") return {};
  const auto id = fs::utf8(item.filename());
  if (id.empty() || id.find_first_not_of("0123456789") != std::string::npos) return {};
  return id;
}
constexpr std::string_view kAddons = "garrysmod/addons/";
// Automation that accepts arbitrary source and the optional RTX debug transport are not forced into a remote client
// realm. They remain normal local add-ons in single-player and on a listen host. The debug runner of ADR 0336 is
// the companion's own, behind its switch.
// The Model Hotloader and the Character Motion Importer stay out of it too (the user's request of 2026-12-06, ADR
// 0365): their client Lua needs their server side, and a server that runs them sends its own copy; leaving them out
// saves the join their load (the Hotloader's library, its Workshop scan, its natives).
bool excluded(std::string_view addon) {
  return addon == "rtx_agent" || addon == "rtx_debug" || addon == "mmd_hotloader" || addon == "mmd_vmd_npc";
}
// ADR 0336: another package's file may be larger than the RTX package's 2 MiB (the gm_construct remaster's sky data,
// read through file.Read, is 2.2 MB); the snapshot as a whole stays bounded.
constexpr std::size_t kOtherFileLimit = std::size_t{8} << 20;
constexpr std::size_t kSnapshotLimit = std::size_t{128} << 20;
// One other package's add-on Lua, each file checked against the generation. Throws on any failed check: the caller
// leaves that package out whole. `reserved` holds the RTX package's add-on folders, which no other package may use.
std::map<std::string, Script> collect_other(const std::filesystem::path& root, const journal::Generation& generation,
                                            const std::string& package, const std::set<std::string>& reserved,
                                            std::size_t& total) {
  std::map<std::string, Script> out;
  std::size_t bytes_total = total;
  for (const auto& file : generation.files) {
    if (file.package != package) continue;
    if (!paths::is_safe(file.path)) throw std::runtime_error("a file path is not safe: " + file.path);
    const std::string name = lower(file.path);
    if (!name.starts_with(kAddons) || !name.ends_with(".lua")) continue;
    const auto slash = name.find('/', kAddons.size());
    if (slash == std::string::npos || name.substr(slash, 5) != "/lua/") continue;
    const auto addon = name.substr(kAddons.size(), slash - kAddons.size());
    const auto path = name.substr(slash + 5);
    if (excluded(addon)) continue;
    if (reserved.contains(addon)) throw std::runtime_error("its add-on folder " + addon + " is the RTX package's");
    fs::refuse_links(root, file.path);
    const auto bytes = fs::read_file(fs::join(root, file.path), kOtherFileLimit);
    if (bytes.size() != file.size || sha256::of(bytes) != file.sha256 || bytes.find('\0') != std::string::npos)
      throw std::runtime_error("a script changed since the loader deployed it: " + file.path);
    bytes_total += bytes.size();
    if (bytes_total > kSnapshotLimit) throw std::runtime_error("its scripts would take the snapshot past its limit");
    if (!out.emplace(addon + "/" + path, Script{package, addon, path, bytes}).second)
      throw std::runtime_error("script names collide: " + addon + "/" + path);
  }
  total = bytes_total;
  return out;
}
}
bool allowed_runtime_source(const std::filesystem::path& root, const config::Config& config, const journal::Package& package) {
  if (package.id != kPackage) return false;
  if (package.source == "local" || package.source == "dev_folder") return listed_source(root, config, package);
  return workshop_item(package) == "3829070317" &&
    std::find(config.workshop.begin(), config.workshop.end(), "3829070317") != config.workshop.end();
}

bool allowed_content_source(const std::filesystem::path&, const config::Config&, const journal::Package& package) {
  if (package.id == kPackage || package.id.empty()) return false;
  // The user's answer of 2026-12-03: "Any subscribed item that is a rtx package". An RTX package is one whose add-on
  // folders the loader hides from sessions without RTX (requires_remix, ADR 0013). A Workshop package is in the
  // committed generation only because the loader took it from a subscribed item (ADR 0027, ADR 0111). Local and
  // development sources never qualify: anyone can point config.json at a folder of their own Lua.
  return package.requires_remix && !workshop_item(package).empty();
}

bool native_bootstrap_present(const journal::Generation& generation) {
  return std::any_of(generation.files.begin(), generation.files.end(), [](const auto& file) {
    return file.package == kPackage && file.path == kModule;
  });
}

bool signed_render_session(const std::filesystem::path& root) noexcept {
  try {
    fs::refuse_links(root, status::kPath);
    const auto report = json::parse(fs::read_file(fs::join(root, status::kPath), 1 << 20));
    const auto token = memory::process_token();
    const auto session = report.find("session");
    const auto receipt = session ? session->find("render_recipes") : nullptr;
    const auto key = receipt ? receipt->find("key") : nullptr;
    const auto sequence = receipt ? receipt->find("sequence") : nullptr;
    const auto activation = report.find("activation");
    const auto outcome = activation ? activation->find("outcome") : nullptr;
    const auto runtime = activation ? activation->find("runtime") : nullptr;
    const auto id = runtime ? runtime->find("id") : nullptr;
    const auto reported_token = report.find("session_token");
    const auto caps = report.find("capabilities");
    if (token.empty() || !reported_token || reported_token->as_string() != token || !id || id->as_string() != kPackage ||
        !outcome || outcome->as_string() != "active" || !key || key->as_string().empty() || !sequence || sequence->as_int() < 1 ||
        !caps) return false;
    const auto& names = caps->as_array();
    return std::any_of(names.begin(), names.end(), [](const auto& name) {
      return name.is_string() && name.as_string() == capabilities::signed_render_recipes;
    });
  } catch (...) { return false; }
}

bool secure_render_patch_set(std::string_view owner, const manifest::PatchSet& set) {
  if (owner != kPackage) return false;
  // Exact reviewed render-only patch recipes. A renamed owner, added patch or changed byte
  // recipe cannot inherit this exception; all other patch sets retain the insecure gate.
  std::string recipe;
  for (const auto& patch : set.patches) {
    recipe += set.module + "\n" + patch.name + "\n" + patch.find + "\n" + std::to_string(patch.offset) + "\n" + patch.replace + "\n";
  }
  const auto digest = sha256::of(recipe);
  return (set.module == "engine.dll" && digest == "0237f995c5d565c6014a8f35b83dea6e0383695dac78c1f05af0ec9695d1dc9f") ||
    (set.module == "shaderapidx9.dll" && digest == "0c768ff6e4f4df8b5886f7e4efe5ec3277faa2c70bf5df8d534da410f2f4c1bc") ||
    (set.module == "materialsystem.dll" && digest == "bfde5be5aaa9189459ba5c291501a00df2d82ed7f45d987999252c5e3238c20f") ||
    (set.module == "datacache.dll" && digest == "51fc7fdc90777a6eb265a5dbe0f282a9fb4087364da18ca099bd67b9a4510341");
}

std::string render_recipes_refusal(const activate::Plan& plan, std::wstring_view command_line) {
  if (!plan.activate || plan.allow_secure_rtx_render_patches || !plan.patch_sets_need_insecure) return {};
  const bool insecure = cmdline::has_arg(command_line, L"-insecure") ||
      std::any_of(plan.launch_args.begin(), plan.launch_args.end(), [](const std::string& arg) { return lower(arg) == "-insecure"; });
  if (insecure) return {};
  const bool recipes = std::any_of(plan.patch_sets.begin(), plan.patch_sets.end(), [](const auto& set) {
    return secure_render_patch_set(set.package, set.set);
  });
  if (!recipes) return {};
  return "RTX not started: patch_sets.allow_rtx_render_patches is false in native-loader/config.json and -insecure is "
         "absent, so the runtime's reviewed rendering patches would be skipped, and the renderer crashes without them; "
         "set it to true or launch with -insecure";
}

Catalog prepare(const std::filesystem::path& root, const config::Config& config,
                const journal::Generation& generation) {
  if (!config.from_file || !config.enabled || !config.remix_enabled) throw std::runtime_error("RTX client payload is disabled");
  const journal::Package* owner = nullptr;
  for (const auto& package : generation.packages) {
    if (package.id == kPackage) {
      if (owner) throw std::runtime_error("Duplicate RTX package identity");
      owner = &package;
    }
  }
  if (!owner || !owner->remix || !owner->requires_remix || !allowed_runtime_source(root, config, *owner))
    throw std::runtime_error("RTX client payload has no allowlisted runtime owner");
  if (!native_bootstrap_present(generation)) throw std::runtime_error("RTX client bootstrap was not deployed by its owner");
  Catalog out;
  out.identity = owner->manifest_sha256;
  out.runtime = owner->payload + "/" + owner->remix->entry;
  std::size_t total = 0;
  bool module_verified = false;
  // Every add-on folder of the RTX package, the ones left out of a remote realm included: no other package may use
  // one of them (ADR 0336).
  std::set<std::string> reserved;
  for (const auto& file : generation.files) {
    if (file.package != kPackage) continue;
    if (!paths::is_safe(file.path)) throw std::runtime_error("RTX client file path is not safe");
    const std::string name = lower(file.path);
    if (file.path == kModule) {
      fs::refuse_links(root, file.path);
      const auto bytes = fs::read_file(fs::join(root, file.path), std::size_t{8} << 20);
      if (bytes.size() != file.size || sha256::of(bytes) != file.sha256) throw std::runtime_error("RTX client bootstrap bytes changed");
      module_verified = true;
    }
    if (!name.starts_with(kAddons) || !name.ends_with(".lua")) continue;
    const auto slash = name.find('/', kAddons.size());
    if (slash == std::string::npos || name.substr(slash, 5) != "/lua/") continue;
    const auto addon = name.substr(kAddons.size(), slash - kAddons.size());
    const auto path = name.substr(slash + 5);
    reserved.insert(addon);
    if (excluded(addon)) continue;
    fs::refuse_links(root, file.path);
    const auto bytes = fs::read_file(fs::join(root, file.path), std::size_t{2} << 20);
    if (bytes.size() != file.size || sha256::of(bytes) != file.sha256 || bytes.find('\0') != std::string::npos)
      throw std::runtime_error("An owned RTX client script changed; snapshot refused");
    total += bytes.size();
    if (total > (std::size_t{64} << 20)) throw std::runtime_error("RTX client script snapshot exceeds its limit");
    if (!out.scripts.emplace(addon + "/" + path, Script{std::string(kPackage), addon, path, bytes}).second)
      throw std::runtime_error("RTX client script names collide");
  }
  if (!module_verified || out.scripts.empty()) throw std::runtime_error("RTX client payload is incomplete");
  // ADR 0336: then every other package of the committed generation from an allowed content source, in the journal's
  // order. A package that fails a check is left out whole; the RTX package keeps its payload.
  for (const auto& package : generation.packages) {
    if (package.id == kPackage) continue;
    const bool has_lua = std::any_of(generation.files.begin(), generation.files.end(), [&](const auto& file) {
      const auto name = lower(file.path);
      return file.package == package.id && name.starts_with(kAddons) && name.ends_with(".lua") &&
             name.find("/lua/", kAddons.size()) != std::string::npos;
    });
    if (!has_lua) continue;  // a pack of models, materials or Remix mods alone: nothing to run, nothing to report
    if (!allowed_content_source(root, config, package)) {
      out.skipped.push_back(package.id + ": not an RTX package from a subscribed Workshop item");
      continue;
    }
    try {
      std::size_t grown = total;
      auto scripts = collect_other(root, generation, package.id, reserved, grown);
      if (scripts.empty()) continue;
      for (const auto& [key, script] : scripts)
        if (out.scripts.contains(key)) throw std::runtime_error("script names collide: " + key);
      out.scripts.merge(scripts);
      total = grown;
      out.packages.push_back(package.id);
    } catch (const std::exception& error) {
      out.skipped.push_back(package.id + ": " + error.what());
    }
  }
  return out;
}
}
