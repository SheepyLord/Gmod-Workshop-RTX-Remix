// nlctl: the loader core on the command line, so packages and installs can be examined and
// deployed without starting Garry's Mod.
//
// Exit codes: 0 ok, 1 a check found problems (or a deployment was refused or failed, leaving the
// install as it was), 2 bad usage or unreadable/malformed input, 3 bug.

#include "catalog.h"
#include "key_io.h"
#include "nl/activate.h"
#include "nl/core.h"
#include "nl/deploy.h"
#include "nl/enhancements.h"
#include "nl/fs.h"
#include "nl/gma.h"
#include "nl/journal.h"
#include "nl/json.h"
#include "nl/lzma.h"
#include "nl/config.h"
#include "nl/discovery.h"
#include "nl/evidence.h"
#include "nl/manifest.h"
#include "nl/package.h"
#include "nl/planner.h"
#include "nl/reshade.h"
#include "nl/startup.h"
#include "nl/signatures.h"
#include "nl/render_recipes.h"
#include <fstream>

#include <windows.h>

#include <algorithm>
#include <cstdio>
#include <cwctype>
#include <filesystem>
#include <optional>
#include <string>
#include <system_error>
#include <vector>

namespace {

namespace fs = std::filesystem;

enum ExitCode : int { kOk = 0, kCheckFailed = 1, kBadInput = 2, kInternal = 3 };

std::string utf8(const fs::path& path) {
  const std::u8string text = path.u8string();
  return std::string(text.begin(), text.end());
}

void print(const std::string& text) {
  std::fwrite(text.data(), 1, text.size(), stdout);
}

const char* container_name(nl::gma::Container kind) {
  switch (kind) {
    case nl::gma::Container::gmad: return "gmad";
    case nl::gma::Container::lzma: return "lzma";
    case nl::gma::Container::unknown: break;
  }
  return "unknown";
}

// Size of the GMAD stream: the file size for plain archives, the declared decompressed size for
// LZMA-wrapped ones (nullopt when the stream does not declare it).
std::optional<std::uint64_t> stream_size(std::uint64_t disk_size, const nl::gma::Source& source) {
  if (const auto* lzma = dynamic_cast<const nl::lzma::Source*>(&source)) {
    if (!lzma->header().size_known()) return std::nullopt;
    return lzma->header().uncompressed_size;
  }
  return disk_size;
}

// How the stream's size relates to the index: the 4-byte CRC trailer is optional (legacy items).
enum class Fit { unknown, truncated, partial_trailer, no_trailer, complete, trailing };

Fit classify(const std::optional<std::uint64_t>& size, const nl::gma::Index& index) {
  if (!size) return Fit::unknown;
  if (*size < index.data_end) return Fit::truncated;
  if (*size == index.data_end) return Fit::no_trailer;
  if (*size < index.data_end + 4) return Fit::partial_trailer;
  return *size == index.data_end + 4 ? Fit::complete : Fit::trailing;
}

const char* complete_json(Fit fit) {
  switch (fit) {
    case Fit::unknown: return "null";
    case Fit::truncated:
    case Fit::partial_trailer: return "false";
    default: return "true";
  }
}

const char* trailer_json(Fit fit) {
  switch (fit) {
    case Fit::unknown: return "null";
    case Fit::complete:
    case Fit::trailing: return "true";
    default: return "false";
  }
}

struct Opened {
  std::uint64_t file_size = 0;
  std::unique_ptr<nl::gma::Source> source;
  nl::gma::Container kind = nl::gma::Container::unknown;
  nl::gma::Index index;
  std::optional<std::uint64_t> stream_size;
};

Opened open_and_index(const fs::path& file) {
  Opened o;
  const nl::gma::FileSource archive(file);
  o.file_size = archive.size();
  o.source = nl::gma::open_archive(archive, &o.kind);
  o.index = nl::gma::read_index(*o.source);
  o.stream_size = stream_size(o.file_size, *o.source);
  return o;
}

std::string index_json(const fs::path& file, const Opened& o) {
  const auto& index = o.index;
  std::string out = "{\n  \"file\": " + nl::json::quote(utf8(file));
  out += ",\n  \"container\": \"" + std::string(container_name(o.kind)) + "\"";
  out += ",\n  \"file_size\": " + std::to_string(o.file_size);
  out += ",\n  \"stream_size\": " + (o.stream_size ? std::to_string(*o.stream_size) : std::string("null"));
  out += ",\n  \"version\": " + std::to_string(index.version);
  out += ",\n  \"steamid\": " + std::to_string(index.steamid);
  out += ",\n  \"timestamp\": " + std::to_string(index.timestamp);
  out += ",\n  \"required_content\": [";
  for (std::size_t i = 0; i < index.required_content.size(); ++i) {
    out += (i ? ", " : "") + nl::json::quote(index.required_content[i]);
  }
  out += "],\n  \"title\": " + nl::json::quote(index.title);
  out += ",\n  \"description\": " + nl::json::quote(index.description);
  out += ",\n  \"author\": " + nl::json::quote(index.author);
  out += ",\n  \"addon_version\": " + std::to_string(index.addon_version);
  out += ",\n  \"data_offset\": " + std::to_string(index.data_offset);
  out += ",\n  \"data_end\": " + std::to_string(index.data_end);
  const Fit fit = classify(o.stream_size, index);
  out += ",\n  \"complete\": " + std::string(complete_json(fit));
  out += ",\n  \"crc_trailer\": " + std::string(trailer_json(fit));
  out += ",\n  \"entries\": [";
  for (std::size_t i = 0; i < index.entries.size(); ++i) {
    const auto& e = index.entries[i];
    out += (i ? ",\n    " : "\n    ");
    out += "{\"number\": " + std::to_string(e.number) + ", \"path\": " + nl::json::quote(e.path) +
           ", \"size\": " + std::to_string(e.size) + ", \"crc32\": " + std::to_string(e.crc32) +
           ", \"offset\": " + std::to_string(e.offset) + "}";
  }
  out += index.entries.empty() ? "]\n}\n" : "\n  ]\n}\n";
  return out;
}

int cmd_inspect(const fs::path& file, bool json) {
  const Opened o = open_and_index(file);
  if (json) {
    print(index_json(file, o));
    return kOk;
  }
  const std::string complete = complete_json(classify(o.stream_size, o.index));
  print("file         " + utf8(file) + "\ncontainer    " + container_name(o.kind) + "\nversion      " +
        std::to_string(o.index.version) + "\ntitle        " + o.index.title + "\nauthor       " + o.index.author +
        "\nfiles        " + std::to_string(o.index.entries.size()) + " (content " +
        std::to_string(o.index.data_offset) + ".." + std::to_string(o.index.data_end) + ", complete: " +
        (complete == "true" ? "yes" : complete == "false" ? "NO" : "unknown") + ")\n");
  for (const auto& e : o.index.entries) {
    char line[64];
    std::snprintf(line, sizeof(line), "  %6u  %12llu  %08x  ", e.number, static_cast<unsigned long long>(e.size), e.crc32);
    print(line + e.path + "\n");
  }
  return kOk;
}

int cmd_verify(const fs::path& file, bool json) {
  nl::gma::Container kind{};
  const auto source = nl::gma::open_archive(file, &kind);
  const auto report = nl::gma::verify(*source);
  if (json) {
    std::string out = "{\n  \"file\": " + nl::json::quote(utf8(file));
    out += ",\n  \"container\": \"" + std::string(container_name(kind)) + "\"";
    out += ",\n  \"ok\": " + std::string(report.ok() ? "true" : "false");
    out += ",\n  \"entries\": " + std::to_string(report.index.entries.size());
    out += ",\n  \"bad_entries\": [";
    for (std::size_t i = 0; i < report.bad_entries.size(); ++i) {
      out += (i ? ", " : "") + nl::json::quote(report.index.entries[report.bad_entries[i]].path);
    }
    if (const auto* lzma = dynamic_cast<const nl::lzma::Source*>(source.get())) {
      out += "],\n  \"lzma_gmod_footer\": " + std::string(lzma->gmod_footer() ? "true" : "false");
      out += ",\n  \"crc_trailer\": ";
    } else {
      out += "],\n  \"crc_trailer\": ";
    }
    out += report.crc_trailer ? "true" : "false";
    out += ",\n  \"addon_crc_stored\": " + std::to_string(report.addon_crc_stored);
    out += ",\n  \"addon_crc_actual\": " + std::to_string(report.addon_crc_actual);
    out += ",\n  \"trailing_bytes\": " + std::to_string(report.trailing_bytes) + "\n}\n";
    print(out);
  } else {
    for (const std::size_t i : report.bad_entries) print("CRC mismatch: " + report.index.entries[i].path + "\n");
    if (report.addon_crc_stored && report.addon_crc_stored != report.addon_crc_actual) print("archive CRC mismatch\n");
    if (report.trailing_bytes) print("trailing data: " + std::to_string(report.trailing_bytes) + " bytes\n");
    print(std::string(report.ok() ? "OK" : "FAILED") + ": " + container_name(kind) + ", " +
          std::to_string(report.index.entries.size()) + " files\n");
  }
  return report.ok() ? kOk : kCheckFailed;
}

// Read-only parse of every .gma / .bin below `folder`: header and file index only. LZMA-wrapped
// archives are decoded just far enough to read the index. A folder it cannot open, or an entry whose
// attributes cannot be read, is a failure too: an inventory that skipped them silently would pass
// while missing archives (R19, proxy F-07).
int cmd_scan(const fs::path& folder, bool json) {
  struct Failure {
    std::string file;
    std::string error;
  };
  std::size_t total = 0, parsed = 0, lzma = 0, without_crc_trailer = 0, with_trailing_data = 0, entries = 0;
  std::vector<Failure> failures;
  std::error_code ec;
  if (nl::fs::stat(folder).link) throw nl::package::Error("scan folder is a link or reparse point");
  const fs::path extended(nl::fs::long_path(folder));
  fs::recursive_directory_iterator it(extended, fs::directory_options::none, ec), end;
  if (ec) throw fs::filesystem_error("cannot scan folder", folder, ec);
  for (; it != end && !ec; it.increment(ec)) {
    const auto display_path = [&] { return utf8(folder / it->path().lexically_relative(extended)); };
    // A folder the walk would enter but cannot list is reported and left out, so the walk goes on.
    // Links and junctions are not entered (the walk does not follow them), so they are not probed.
    nl::fs::Stat own;
    try {
      own = nl::fs::stat(it->path());
      if (!own.exists) throw nl::package::Error("entry disappeared");
    } catch (const std::exception& error) {
      failures.push_back({display_path(), "not scanned: " + std::string(error.what())});
      it.disable_recursion_pending();
      continue;
    }
    if (own.link) {
      it.disable_recursion_pending();
      continue;
    }
    if (own.directory) {
      std::error_code open;
      fs::directory_iterator probe(it->path(), open);
      if (open) {
        failures.push_back({display_path(), "folder not scanned: " + open.message()});
        it.disable_recursion_pending();
      }
      continue;
    }
    std::wstring extension = it->path().extension().wstring();
    std::transform(extension.begin(), extension.end(), extension.begin(),
                   [](wchar_t c) { return static_cast<wchar_t>(std::towlower(c)); });
    // Workshop items are <name>.gma (plain) or, for older uploads, <hash>_legacy.bin (LZMA-wrapped).
    if (extension != L".gma" && extension != L".bin") continue;
    ++total;
    try {
      const Opened o = open_and_index(it->path());
      const Fit fit = classify(o.stream_size, o.index);
      if (fit == Fit::truncated || fit == Fit::partial_trailer) {
        failures.push_back({display_path(), fit == Fit::truncated
                                                  ? "truncated: the stream ends inside the declared contents"
                                                  : "truncated: the stream ends inside the CRC trailer"});
        continue;
      }
      if (fit == Fit::no_trailer) ++without_crc_trailer;
      if (fit == Fit::trailing) ++with_trailing_data;
      ++parsed;
      if (o.kind == nl::gma::Container::lzma) ++lzma;
      entries += o.index.entries.size();
    } catch (const std::exception& e) {
      failures.push_back({display_path(), e.what()});
    }
  }
  if (ec) failures.push_back({utf8(folder), "directory walk stopped: " + ec.message()});
  if (json) {
    std::string out = "{\n  \"folder\": " + nl::json::quote(utf8(folder));
    out += ",\n  \"total\": " + std::to_string(total) + ",\n  \"parsed\": " + std::to_string(parsed);
    out += ",\n  \"lzma\": " + std::to_string(lzma);
    out += ",\n  \"without_crc_trailer\": " + std::to_string(without_crc_trailer);
    out += ",\n  \"with_trailing_data\": " + std::to_string(with_trailing_data);
    out += ",\n  \"entries\": " + std::to_string(entries) + ",\n  \"failures\": [";
    for (std::size_t i = 0; i < failures.size(); ++i) {
      out += (i ? ",\n    " : "\n    ");
      out += "{\"file\": " + nl::json::quote(failures[i].file) + ", \"error\": " + nl::json::quote(failures[i].error) + "}";
    }
    out += failures.empty() ? "]\n}\n" : "\n  ]\n}\n";
    print(out);
  } else {
    for (const auto& f : failures) print("FAILED " + f.file + ": " + f.error + "\n");
    print(std::to_string(total) + " archives: " + std::to_string(parsed) + " parsed (" + std::to_string(lzma) +
          " LZMA-wrapped, " + std::to_string(entries) + " files), " + std::to_string(without_crc_trailer) +
          " without CRC trailer, " + std::to_string(with_trailing_data) + " with trailing data, " +
          std::to_string(failures.size()) + " failed\n");
  }
  return failures.empty() ? kOk : kCheckFailed;
}

std::string string_array_json(const std::vector<std::string>& items) {
  std::string out = "[";
  for (std::size_t i = 0; i < items.size(); ++i) out += (i ? ", " : "") + nl::json::quote(items[i]);
  return out + "]";
}

std::string manifest_json(const nl::package::Package& package) {
  const auto& m = package.manifest;
  std::uint64_t bytes = 0;
  for (const auto& [path, info] : m.files) bytes += info.size;
  std::vector<std::string> kinds;
  for (const auto kind : m.kinds) kinds.emplace_back(nl::manifest::kind_name(kind));
  std::string out = "{\n  \"location\": " + nl::json::quote(utf8(package.contents->location()));
  out += ",\n  \"layout\": " + nl::json::quote(nl::package::layout_name(package.layout));
  out += ",\n  \"id\": " + nl::json::quote(m.id) + ",\n  \"name\": " + nl::json::quote(m.name);
  out += ",\n  \"version\": " + nl::json::quote(m.version.text);
  out += ",\n  \"kinds\": " + string_array_json(kinds);
  out += ",\n  \"requires_loader\": " + (m.requires_loader ? nl::json::quote(">=" + m.requires_loader->text) : "null");
  out += ",\n  \"files\": " + std::to_string(m.files.size()) + ",\n  \"file_bytes\": " + std::to_string(bytes);
  if (m.remix) {
    const auto& r = *m.remix;
    out += ",\n  \"remix\": {\"entry\": " + nl::json::quote(r.entry) + ", \"rtx_conf_layers\": " +
           string_array_json(r.rtx_conf_layers) + ", \"dxvk_conf_layers\": " + string_array_json(r.dxvk_conf_layers) +
           ", \"env\": {";
    for (std::size_t i = 0; i < r.env.size(); ++i) {
      out += (i ? ", " : "") + nl::json::quote(r.env[i].first) + ": " + nl::json::quote(r.env[i].second);
    }
    out += "}, \"launch_args\": " + string_array_json(r.launch_args) + ", \"prefer_system_vulkan_loader\": " +
           (r.prefer_system_vulkan_loader ? "true" : "false") + "}";
  } else {
    out += ",\n  \"remix\": null";
  }
  out += ",\n  \"root_files\": [";
  for (std::size_t i = 0; i < m.root_files.size(); ++i) {
    const auto& rf = m.root_files[i];
    out += (i ? ", " : "") + std::string("{\"path\": ") + nl::json::quote(rf.path) + ", \"policy\": \"" +
           nl::manifest::policy_name(rf.policy) + "\", \"area\": \"" + nl::paths::area_name(rf.area) + "\"}";
  }
  return out + "]\n}\n";
}

// Loads a package (.gma or development folder) and validates its manifest against its files.
int cmd_manifest(const fs::path& location, bool json) {
  try {
    auto contents = nl::fs::stat(location).directory ? nl::package::open_folder(location) : nl::package::open_archive(location);
    const auto package = nl::package::load(std::move(contents));
    if (json) {
      print(manifest_json(package));
    } else {
      const auto& m = package.manifest;
      std::string kinds;
      for (const auto kind : m.kinds) kinds += (kinds.empty() ? "" : ", ") + std::string(nl::manifest::kind_name(kind));
      print("package      " + m.id + " " + m.version.text + " (" + m.name + ")\nkinds        " + kinds + "\nfiles        " +
            std::to_string(m.files.size()) + "\n");
      // ADR 0391: layout 2 keeps the package where vanilla Garry's Mod mounts it.
      if (package.layout == nl::package::Layout::data_static)
        print("layout       2, under " + std::string(nl::manifest::kDataStaticPrefix) + m.id + "/\n");
      if (m.remix) print("remix entry  native/payload/" + m.remix->entry + "\n");
      for (const auto& rf : m.root_files) print("root file    " + rf.path + " (" + nl::manifest::policy_name(rf.policy) + ")\n");
      print("OK: valid native package\n");
    }
    return kOk;
  } catch (const nl::package::Error& e) {
    std::fprintf(stderr, "%s\n", e.what());
    return kCheckFailed;
  } catch (const nl::manifest::Error& e) {
    std::fprintf(stderr, "%s\n", e.what());
    return kCheckFailed;
  }
}

// Discovery's view of the install, as start-up builds it: the library, and the Workshop items the
// journal's current generation deployed from (ADR 0027).
nl::discovery::Environment environment(const fs::path& game_root, const std::optional<fs::path>& steam_dir,
                                       const nl::config::Config& config) {
  // As start-up: Steam's library list (or --steam-dir) for an allowlisted Workshop item, otherwise
  // only the library the game sits in.
  auto env = !config.workshop.empty() || steam_dir ? nl::discovery::environment_for(game_root, steam_dir)
                                                   : nl::discovery::environment_in_library(game_root);
  std::optional<nl::journal::Journal> journal;
  try {
    journal = nl::journal::load(game_root);
    env.deployed_workshop = nl::startup::deployed_workshop_items(journal);
  } catch (const nl::journal::Error&) {
    // An invalid journal: plan still shows what discovery finds, and apply refuses on its own.
  }
  const auto rollback_items = journal ? nl::startup::workshop_items(journal->previous) : std::set<std::string>{};
  nl::discovery::read_account(config, env, rollback_items);  // --steam-dir locates archives only
  return env;
}

// What the bootstrap would do at start-up, read-only: config, discovery, package loading, plan.
int cmd_plan(const fs::path& game_root, const std::optional<fs::path>& steam_dir, bool json) {
  const nl::config::Config config = nl::config::load(game_root);
  const auto env = environment(game_root, steam_dir, config);
  const auto plan = nl::planner::make_plan(nl::planner::consider(nl::discovery::discover(config, env)), config,
                                           *nl::manifest::parse_version(nl::version()));
  const auto* runtime = plan.runtime();
  using nl::discovery::AccountPolicy;
  const auto policy = nl::discovery::account_policy(config, env);
  const bool off = config.workshop_account == nl::config::WorkshopAccount::off;
  const std::string account_state = off ? "off" : !env.checked_account ? "not checked" :
                                    policy == AccountPolicy::account ? "known" : policy == AccountPolicy::withheld ? "unknown" : "not used";
  const std::string account_reason = off ? "using the shared Workshop record" :
                                     policy == AccountPolicy::shared && env.checked_account
                                         ? env.account.reason + "; using the shared Workshop record, as loader 0.16.0 does"
                                         : env.account.reason;
  const auto item_state = [&](const std::string& id) -> std::string {
    switch (nl::discovery::account_policy(config, env, id)) {
      case AccountPolicy::account: return nl::account::name(env.account.state(id));
      case AccountPolicy::withheld: return "unknown";
      default: return "unchecked";
    }
  };
  if (json) {
    std::string out = "{\n  \"game_root\": " + nl::json::quote(utf8(game_root));
    out += ",\n  \"config\": {\"from_file\": " + std::string(config.from_file ? "true" : "false") +
           ", \"enabled\": " + (config.enabled ? "true" : "false") + ", \"remix_enabled\": " +
           (config.remix_enabled ? "true" : "false") + ", \"allowlisted\": " +
           std::to_string(config.workshop.size() + config.local.size() + config.dev_folders.size()) +
           ", \"subscribed_content\": " + (config.subscribed_content ? "true" : "false") + "}";
    out += ",\n  \"workshop_content\": " + (env.workshop_content ? nl::json::quote(utf8(*env.workshop_content)) : "null");
    out += ",\n  \"disabled_workshop\": " + std::to_string(env.disabled_workshop.size());
    out += ",\n  \"workshop_account\": {\"state\":" + nl::json::quote(account_state) +
           ",\"reason\":" + nl::json::quote(account_reason) + "}";
    out += ",\n  \"runtime\": " + (runtime ? nl::json::quote(runtime->item.package->manifest.id) : "null");
    out += ",\n  \"decisions\": [";
    for (std::size_t i = 0; i < plan.decisions.size(); ++i) {
      const auto& d = plan.decisions[i];
      const auto& c = d.item.candidate;
      out += (i ? ",\n    " : "\n    ");
      if (c.source == nl::discovery::Source::workshop) {
        out += "{\"account_state\":" + nl::json::quote(item_state(c.label)) + ", ";
      } else out += "{";
      out += "\"source\": \"" + std::string(nl::discovery::source_name(c.source)) + "\", \"label\": " +
             nl::json::quote(c.label) + ", \"location\": " + (c.location.empty() ? "null" : nl::json::quote(utf8(c.location))) +
             ", \"content_only\": " + (c.content_only ? "true" : "false") +
             ", \"active\": " + (d.active ? "true" : "false") + ", \"activate_runtime\": " +
             (d.activate_runtime ? "true" : "false") + ", \"reason\": " + nl::json::quote(d.reason) +
             ", \"time_updated\": " + (c.time_updated ? std::to_string(*c.time_updated) : "null") + ", \"package\": ";
      if (d.item.package) {
        const auto& m = d.item.package->manifest;
        std::vector<std::string> kinds;
        for (const auto kind : m.kinds) kinds.emplace_back(nl::manifest::kind_name(kind));
        out += "{\"id\": " + nl::json::quote(m.id) + ", \"version\": " + nl::json::quote(m.version.text) +
               ", \"kinds\": " + string_array_json(kinds) + "}}";
      } else {
        out += "null}";
      }
    }
    out += plan.decisions.empty() ? "]\n}\n" : "\n  ]\n}\n";
    print(out);
    return kOk;
  }
  print("Workshop subscriptions: " + account_state + " (" + account_reason + ")\n");
  print("game root    " + utf8(game_root) + "\nconfig       " +
        (config.from_file ? std::string("native-loader/config.json") : std::string("none (defaults: nothing allowlisted)")) +
        (config.enabled ? "" : ", loader DISABLED") + "\nworkshop     " +
        (env.workshop_content ? utf8(*env.workshop_content) : std::string("not found")) + "\n");
  for (const auto& d : plan.decisions) {
    const auto& c = d.item.candidate;
    std::string line = (d.active ? "ACTIVE  " : "skipped ") + std::string(nl::discovery::source_name(c.source)) + " " + c.label +
                       (c.content_only ? " (subscribed, content only)" : "");
    if (c.source == nl::discovery::Source::workshop && !off) line += " [" + item_state(c.label) + "]";
    if (d.item.package) line += " -> " + d.item.package->manifest.id + " " + d.item.package->manifest.version.text;
    if (d.activate_runtime) line += " [runtime will be loaded]";
    if (!d.reason.empty()) line += ": " + d.reason;
    print(line + "\n");
  }
  const auto subscribed = std::count_if(plan.decisions.begin(), plan.decisions.end(),
                                        [](const auto& d) { return d.item.candidate.content_only; });
  print(std::to_string(plan.decisions.size() - subscribed) + " allowlisted source(s), " + std::to_string(subscribed) +
        " content package(s) from subscriptions; runtime: " +
        (runtime ? runtime->item.package->manifest.id : std::string("none")) + "\n");
  return kOk;
}

// Read-only: what the bootstrap's start-up step would activate from the deployed generation. The
// command line is taken as empty, so the launch arguments shown are the whole set the package adds,
// with the window this display gets (ADR 0018).
int cmd_activation(const fs::path& game_root, bool json) {
  const nl::config::Config config = nl::config::load(game_root);
  const auto journal = nl::journal::load(game_root);
  if (!journal || !journal->current) {
    if (json) print("{\n  \"activate\": false,\n  \"reason\": \"nothing deployed\",\n  \"notes\": " + string_array_json(config.notes) + "\n}\n");
    else {
      print("nothing deployed (no current generation)\n");
      for (const auto& note : config.notes) print("note        " + note + "\n");
    }
    return kOk;
  }
  nl::activate::Plan plan;
  plan.notes = config.notes;
  if (!config.from_file) plan.reason = "native-loader/config.json is absent";
  else if (journal->pending) plan.reason = "journal has a pending transaction; activation is unsafe until recovery";
  else if (const auto why = nl::startup::workshop_refusal(game_root, config, *journal->current)) plan.reason = *why;
  else plan = nl::activate::plan(*journal->current, config, nl::activate::environment_value, L"", nl::activate::primary_display,
                                 nl::activate::graphics_adapters, nl::gpu_diagnostics::probe(game_root),
                                 nl::activate::physical_memory);
  // As start-up decides it (ADR 0056), for the empty command line this preview assumes.
  if (auto refusal = nl::client::render_recipes_refusal(plan, L""); !refusal.empty()) {
    plan.activate = false;
    plan.reason = std::move(refusal);
  }
  // ReShade (ADR 0028), as the bootstrap decides it for an RTX session.
  nl::reshade::Plan shade;
  if (plan.activate) {
    try {
      // Preview the installed game layout. The bootstrap uses the actual process path.
      const auto exe = nl::fs::stat(game_root / "gmod_win64.exe");
      const auto folder = exe.exists && !exe.directory ? nl::reshade::GameFolder::root : nl::reshade::GameFolder::win64;
      shade = nl::reshade::plan(*journal->current, config, nl::reshade::probe(game_root, *journal->current, folder));
    } catch (const std::exception& error) {
      shade.reason = std::string("ReShade not checked: ") + error.what();
    }
  }
  if (json) {
    std::string out = "{\n  \"activate\": " + std::string(plan.activate ? "true" : "false");
    out += ",\n  \"reason\": " + nl::json::quote(plan.reason);
    out += ",\n  \"runtime_dll\": " + (plan.runtime_dll.empty() ? std::string("null") : nl::json::quote(plan.runtime_dll));
    out += ",\n  \"runtime_dir\": " + (plan.runtime_dir.empty() ? std::string("null") : nl::json::quote(plan.runtime_dir));
    out += ",\n  \"preload\": " + string_array_json(plan.preload);
    out += ",\n  \"prefer_system_vulkan\": " + std::string(plan.prefer_system_vulkan ? "true" : "false");
    out += ",\n  \"gpu_vendors\": [";
    for (std::size_t i = 0; i < plan.gpu_vendors.size(); ++i) out += (i ? ", " : "") + std::to_string(plan.gpu_vendors[i]);
    out += "],\n  \"non_nvidia\": " + std::string(plan.non_nvidia ? "true" : "false");
    out += ",\n  \"performance_tier\": " + nl::performance::serialize(plan.performance_tier);
    out += ",\n  \"memory\": " + (plan.memory.reason.empty() ? std::string("null") : nl::memory_profile::serialize(plan.memory));
    out += ",\n  \"notes\": " + string_array_json(plan.notes);
    out += ",\n  \"env\": [";
    for (std::size_t i = 0; i < plan.env.size(); ++i) {
      out += (i ? ",\n    " : "\n    ") + std::string("{\"name\": ") + nl::json::quote(plan.env[i].first) +
             ", \"value\": " + nl::json::quote(plan.env[i].second) + "}";
    }
    out += plan.env.empty() ? "]" : "\n  ]";
    out += ",\n  \"layer_copies\": [";
    for (std::size_t i = 0; i < plan.layer_copies.size(); ++i) {
      out += (i ? ", " : "") + std::string("{\"copy\": ") + nl::json::quote(plan.layer_copies[i].copy) +
             ", \"source\": " + nl::json::quote(plan.layer_copies[i].source) + "}";
    }
    out += "]";
    out += ",\n  \"launch_args\": " + string_array_json(plan.launch_args);
    out += ",\n  \"reshade\": {\"enable\": " + std::string(shade.enable ? "true" : "false") + ", \"reason\": " +
           nl::json::quote(shade.reason) + ", \"package\": " + nl::json::quote(shade.package) + ", \"layer\": " +
           nl::json::quote(shade.layer_name) + ", \"layer_manifest\": " + nl::json::quote(shade.layer_manifest) +
           ", \"settings\": " + nl::json::quote(shade.enable ? nl::reshade::settings_name(shade.settings) : "") + "}\n}\n";
    print(out);
    return kOk;
  }
  if (!plan.activate) {
    print("would not load the runtime: " + plan.reason + "\n");
    for (const auto& note : plan.notes) print("note        " + note + "\n");
    return kOk;
  }
  print("would load  " + plan.runtime_dll + "\n");
  print("dll search  + " + plan.runtime_dir + "\n");
  std::string preload;
  for (const auto& file : plan.preload) preload += (preload.empty() ? "" : " ") + file.substr(file.find_last_of('/') + 1);
  print("preload     " + (preload.empty() ? std::string("(none)") : preload) + "\n");
  print(std::string("vulkan      ") + (plan.prefer_system_vulkan ? "preload System32 vulkan-1.dll first" : "runtime's own") + "\n");
  std::string vendors;
  for (const unsigned vendor : plan.gpu_vendors) {
    char hex[8];
    std::snprintf(hex, sizeof(hex), "%04X", vendor);
    vendors += (vendors.empty() ? "" : " ") + std::string(hex);
  }
  print("gpus        " + (vendors.empty() ? std::string("(not read)") : vendors) +
        (plan.non_nvidia ? ": no NVIDIA GPU, Remix chooses its preset (" + std::string(nl::activate::kNonNvidiaLayer) + ")" : "") + "\n");
  for (const auto& [name, value] : plan.env) print("env         " + name + "=" + value + "\n");
  print("performance " + std::string(nl::performance::name(plan.performance_tier.tier)) + " (" + plan.performance_tier.source +
        "): " + nl::performance::reason(plan.performance_tier) + "\n");
  if (!plan.performance_tier.adapter.empty())
    print("tier adapter " + plan.performance_tier.adapter + " (" + std::to_string(plan.performance_tier.dedicated_vram_mib) + " MiB)\n");
  if (!plan.performance_tier.layer.empty()) print("tier layer  " + plan.performance_tier.layer + "\n");
  if (!plan.memory.reason.empty()) {
    const auto& m = plan.memory;
    print("memory      " + std::string(nl::memory_profile::name(m.profile)) + " (" + m.source + "): " + m.reason + "\n");
    print("memory use  " + std::to_string(m.warm_characters) + " characters ready (" + std::to_string(m.warm_mib) +
          " MiB), game textures " + std::to_string(m.managed_texture_budget_mib) + " MiB on the GPU, CPU copies " +
          (m.release_host_copies ? "released" : "kept") + (m.layer.empty() ? "" : "; layer " + m.layer) + "\n");
  }
  for (const auto& note : plan.notes) print("note        " + note + "\n");
  for (const auto& layer : plan.layer_copies) print("layer copy  " + layer.copy + " <- " + layer.source + "\n");
  std::string args;
  for (const auto& a : plan.launch_args) args += (args.empty() ? "" : " ") + a;
  print("launch args " + (args.empty() ? std::string("(none to add)") : args) + "\n");
  if (shade.enable) {
    print("reshade     " + shade.layer_name + " from " + shade.layer_dir + ", settings: " + nl::reshade::settings_name(shade.settings) +
          " (native-loader/reshade)\n");
  } else {
    print("reshade     off: " + shade.reason + "\n");
  }
  return kOk;
}

std::string report_json(const nl::deploy::Report& r) {
  std::string out = "{\n  \"action\": " + nl::json::quote(r.action) + ",\n  \"outcome\": " + nl::json::quote(r.outcome);
  out += ",\n  \"generation\": " + std::to_string(r.generation) + ",\n  \"recovered\": " + (r.recovered ? "true" : "false");
  out += ",\n  \"operations\": " + std::to_string(r.operations) + ",\n  \"verified_bytes\": " + std::to_string(r.verified_bytes) +
         ",\n  \"unpacked_bytes\": " + std::to_string(r.unpacked_bytes) + ",\n  \"packages\": " + string_array_json(r.packages);
  out += ",\n  \"enhancements\": " + nl::enhancements::summary(r.mounts);
  out += ",\n  \"skipped\": [";
  for (std::size_t i = 0; i < r.skipped.size(); ++i) {
    out += (i ? ",\n    " : "\n    ") + std::string("{\"package\": ") + nl::json::quote(r.skipped[i].package) +
           ", \"reason\": " + nl::json::quote(r.skipped[i].reason) + "}";
  }
  out += r.skipped.empty() ? "]" : "\n  ]";
  out += ",\n  \"changes\": [";
  for (std::size_t i = 0; i < r.changes.size(); ++i) {
    out += (i ? ",\n    " : "\n    ") + std::string("{\"action\": ") + nl::json::quote(r.changes[i].action) +
           ", \"path\": " + nl::json::quote(r.changes[i].path) + "}";
  }
  out += r.changes.empty() ? "]" : "\n  ]";
  out += ",\n  \"notes\": " + string_array_json(r.notes);
  out += ",\n  \"error\": " + (r.error.empty() ? std::string("null") : nl::json::quote(r.error)) + "\n}\n";
  return out;
}

int print_report(const nl::deploy::Report& r, bool json) {
  if (json) {
    print(report_json(r));
  } else {
    std::string head = r.action + ": " + r.outcome;
    if (r.generation) head += ", generation " + std::to_string(r.generation);
    head += " (" + std::to_string(r.operations) + " file-system change" + (r.operations == 1 ? "" : "s") + ")";
    if (r.recovered) head += "; an interrupted deployment was undone first";
    print(head + "\n");
    for (const auto& p : r.packages) print("  package  " + p + "\n");
    for (const auto& s : r.skipped) print("  skipped  " + s.package + ": " + s.reason + "\n");
    std::size_t deleted = 0;
    for (const auto& c : r.changes) {
      if (c.action == "delete") {
        ++deleted;
        continue;
      }
      std::string label = c.action;
      label.resize(std::max<std::size_t>(label.size(), 8), ' ');
      print("  " + label + " " + c.path + "\n");
    }
    if (deleted) print("  delete   " + std::to_string(deleted) + " file(s) no longer needed\n");
    for (const auto& n : r.notes) print("  note     " + n + "\n");
    if (!r.error.empty()) std::fprintf(stderr, "error: %s\n", r.error.c_str());
  }
  return r.ok() ? kOk : kCheckFailed;
}

// Deploys what `plan` shows: the same config, discovery and package loading, then nl::deploy.
int cmd_apply(const fs::path& game_root, const std::optional<fs::path>& steam_dir, bool json, bool dry_run,
              const std::optional<fs::path>& legacy_source) {
  const nl::config::Config config = nl::config::load(game_root);
  const auto env = environment(game_root, steam_dir, config);
  nl::deploy::Options options;
  options.dry_run = dry_run;
  options.legacy_source = legacy_source;
  return print_report(nl::deploy::apply(game_root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                                        *nl::manifest::parse_version(nl::version()), options),
                      json);
}

int cmd_rollback(const fs::path& game_root, bool json, bool dry_run) {
  nl::deploy::Options options;
  options.dry_run = dry_run;
  // The account check (ADR 0313) needs a readable config that lets the account's list take part, and a
  // readable journal whose rollback target holds Workshop packages. Otherwise, and always with
  // workshop.account "off", this is 0.16.0's rollback: the deployer reports an invalid journal itself.
  const auto config = [&]() -> std::optional<nl::config::Config> {
    try {
      nl::fs::refuse_links(game_root, nl::config::kConfigPath);
      auto loaded = nl::config::load(game_root);
      if (loaded.workshop_account == nl::config::WorkshopAccount::off) return std::nullopt;
      return loaded;
    } catch (const std::exception&) {
      return std::nullopt;
    }
  }();
  if (!config) return print_report(nl::deploy::rollback(game_root, options), json);
  const auto refusal = [&]() -> std::optional<std::string> {
    std::optional<nl::journal::Journal> journal;
    try {
      nl::fs::refuse_links(game_root, nl::journal::kPath);
      journal = nl::journal::load(game_root);
    } catch (const std::exception&) {
      return std::nullopt;  // the deployer refuses an invalid journal with its own report
    }
    if (!journal || !journal->previous) return std::nullopt;
    const auto& previous = *journal->previous;
    if (std::none_of(previous.packages.begin(), previous.packages.end(),
                     [](const auto& p) { return p.source == "workshop"; })) return std::nullopt;
    return nl::startup::workshop_refusal(game_root, *config, previous, true);
  };
  if (const auto why = refusal()) {
    nl::deploy::Report refused;
    refused.action = "rollback";
    refused.outcome = "refused";
    refused.error = *why;
    return print_report(refused, json);
  }
  // Discovery precedes the deployer lock. Another command can replace the rollback target in
  // between. Check the journal again under that lock, before the very first filesystem change.
  bool checked = false;
  std::optional<std::string> denied;
  nl::fs::Counting writes(nl::fs::win32(), [&](std::uint64_t, std::string_view) {
    if (!checked) {
      denied = refusal();
      checked = true;
    }
    if (denied) throw std::runtime_error(*denied);
  });
  options.filesystem = &writes;
  auto report = nl::deploy::rollback(game_root, options);
  if (denied) {
    report.outcome = "refused";
    report.error = *denied;
  }
  return print_report(report, json);
}

int cmd_uninstall(const fs::path& game_root, bool json, bool dry_run) {
  nl::deploy::Options options;
  options.dry_run = dry_run;
  return print_report(nl::deploy::uninstall(game_root, options), json);
}

// Read-only: the journal, and whether the current generation's files are still as placed.
int cmd_status(const fs::path& game_root, bool json, bool verify) {
  const auto s = nl::deploy::status(game_root, verify);
  // Startup's previous-session summary is independent of the deployment journal, including when
  // there are no packages. Invalid/missing reports never make a read-only status command fail.
  std::string previous_json = "null", previous_text;
  std::vector<std::string> subscription_notes;
  try {
    constexpr std::string_view path = "garrysmod/data/native-loader/status.json";
    nl::fs::refuse_links(game_root, path);
    const auto startup = nl::json::parse(nl::fs::read_file(nl::fs::join(game_root, path), 1u << 20));
    if (const auto deployment = startup.find("deployment"); deployment && deployment->is_object()) {
      if (const auto notes = deployment->find("notes"); notes && notes->is_array()) {
        for (const auto& note : notes->as_array()) {
          if (note.is_string() && (note.as_string().starts_with(nl::startup::kAccountNote) ||
                                   note.as_string().starts_with(nl::startup::kItemNote))) subscription_notes.push_back(note.as_string());
        }
      }
    }
    if (const auto previous = startup.find("previous_session"); previous && previous->is_object()) {
      nl::evidence::PreviousSession p;
      if (const auto reason = previous->find("reason"); reason && reason->is_string()) p.reason = reason->as_string();
      if (const auto time = previous->find("time_utc"); time && time->is_string()) p.time_utc = time->as_string();
      if (const auto folder = previous->find("folder"); folder && folder->is_string()) p.folder = folder->as_string();
      previous_json = nl::evidence::serialize(p);
      previous_text = "previous session " + p.reason + (p.time_utc.empty() ? "" : " at " + p.time_utc) +
                      (p.folder.empty() ? "" : "; evidence: " + p.folder) + "\n";
    }
  } catch (...) { }
  const bool pending = s.journal && s.journal->pending;
  const bool ok = s.drift.empty() && !pending;
  if (json) {
    std::string out = "{\n  \"game_root\": " + nl::json::quote(utf8(game_root)) + ",\n  \"ok\": " + (ok ? "true" : "false");
    out += ",\n  \"previous_session\": " + previous_json;
    out += ",\n  \"workshop_subscriptions\": " + string_array_json(subscription_notes);
    out += ",\n  \"drift\": [";
    for (std::size_t i = 0; i < s.drift.size(); ++i) {
      out += (i ? ", " : "") + std::string("{\"path\": ") + nl::json::quote(s.drift[i].path) + ", \"problem\": \"" +
             s.drift[i].problem + "\"}";
    }
    std::string journal = s.journal ? nl::journal::serialize(*s.journal) : std::string("null");
    if (!journal.empty() && journal.back() == '\n') journal.pop_back();
    out += "],\n  \"journal\": " + journal + "\n}\n";
    print(out);
    return ok ? kOk : kCheckFailed;
  }
  if (!previous_text.empty()) print(previous_text);
  for (const auto& note : subscription_notes) print(note + "\n");
  if (!s.journal) {
    print("nothing deployed (no native-loader/state.json)\n");
    return kOk;
  }
  const auto& j = *s.journal;
  if (j.current) {
    print("generation " + std::to_string(j.current->number) + ": " + std::to_string(j.current->packages.size()) +
          " package(s), " + std::to_string(j.current->files.size()) + " file(s)\n");
    for (const auto& p : j.current->packages) {
      print("  package  " + p.id + " " + p.version + (p.remix ? " (runtime)" : "") +
            (p.payload.empty() ? std::string() : "  payload " + p.payload) + "\n");
    }
  } else {
    print("no current generation\n");
  }
  if (j.previous) print("previous generation " + std::to_string(j.previous->number) + " is kept for rollback\n");
  if (j.hold) print("held after a rollback: apply leaves it until the planned packages differ from the ones it rolled back from\n");
  if (pending) print("PENDING: an interrupted deployment; the next apply, rollback or uninstall undoes it\n");
  for (const auto& d : s.drift) print("  " + d.problem + "  " + d.path + "\n");
  print(ok ? std::string("OK\n") : std::to_string(s.drift.size()) + " file(s) not as placed\n");
  return ok ? kOk : kCheckFailed;
}

int usage();

int check_recipe_input() {
  const auto input = GetStdHandle(STD_INPUT_HANDLE);
  const auto read_exact = [input](void* destination, DWORD size) {
    auto* p = static_cast<char*>(destination);
    while (size) {
      DWORD got{};
      if (!ReadFile(input, p, size, &got, nullptr) || !got) throw std::runtime_error("incomplete recipe input");
      p += got;
      size -= got;
    }
  };
  try {
    DWORD sizes[2]{};
    read_exact(sizes, sizeof(sizes));
    if (sizes[0] > nl::render_recipes::kMaxFile || (sizes[1] != MAXDWORD && sizes[1] > nl::signatures::kMaxSidecar))
      return kCheckFailed;
    std::string data(sizes[0], '\0');
    read_exact(data.data(), sizes[0]);
    nl::render_recipes::parse(data);
    if (sizes[1] != MAXDWORD) {
      std::string sig(sizes[1], '\0');
      read_exact(sig.data(), sizes[1]);
      nl::signatures::verify({nl::signatures::Purpose::render_recipes, data}, sig);
    }
    char extra{};
    DWORD got{};
    if (ReadFile(input, &extra, 1, &got, nullptr) ? got != 0 : GetLastError() != ERROR_BROKEN_PIPE) return kCheckFailed;
    return kOk;
  } catch (const std::exception&) {
    std::fputs("invalid public recipe document or signature\n", stderr);
    return kCheckFailed;
  }
}

using Arguments = std::vector<std::wstring_view>;
std::optional<std::wstring_view> take_option(Arguments& args, std::wstring_view name) {
  const auto i = std::find(args.begin(), args.end(), name);
  if (i == args.end()) return std::nullopt;
  if (i + 1 == args.end() || (i + 1)->starts_with(L"--")) throw std::runtime_error("missing option value");
  auto value = *(i + 1);
  args.erase(i, i + 2);
  return value;
}
nl::signatures::FileDigest project_digest(nl::signatures::Purpose purpose, const fs::path& path) {
  std::ifstream source(fs::path(nl::fs::long_path(path)), std::ios::binary);
  if (!source) throw std::runtime_error("cannot open file to hash");
  return {purpose, source};
}
void write_sidecar(const fs::path& path, std::string_view data) {
  // Stage with CREATE_NEW. A failure preserves any prior key/sidecar and never removes someone else's temporary.
  const fs::path temp(path.wstring() + L".tmp-" + std::to_wstring(GetCurrentProcessId()));
  auto& disk = nl::fs::win32();
  auto writer = disk.create_file(temp);
  try {
    writer->write(data.data(), data.size());
    writer->close();
    disk.move(temp, path, true);
  } catch (...) {
    writer.reset();
    disk.remove_file(temp);
    throw;
  }
}
int cmd_keygen(Arguments args) {
  const auto id = take_option(args, L"--id");
  const auto out = take_option(args, L"--out");
  const bool plain = args == Arguments{L"--unprotected"};
  if (!id || !out || (!args.empty() && !plain)) return usage();
  const auto identifier = utf8(*id);
  auto pair = nl::signatures::generate(identifier, plain);
  nl::key_io::create_private(*out, pair.private_json);
  print("{\"id\":" + nl::json::quote(identifier) + ",\"algorithm\":\"ecdsa-p256-sha256\",\"point\":" +
        nl::json::quote(pair.public_point) + "}\nNL_KEY(" + nl::json::quote(identifier) + ", both, " +
        nl::json::quote(pair.public_point) + ", development)\n");
  return kOk;
}
nl::signatures::Secret environment_key(std::wstring_view name) {
  // The environment holds base64 of the entire UTF-8 unprotected key file. Never log its value.
  if (name.empty() || name.find(L'=') != name.npos) throw std::runtime_error("invalid key environment variable name");
  const DWORD needed = GetEnvironmentVariableW(name.data(), nullptr, 0);
  if (!needed || needed > (nl::signatures::kMaxSidecar + 2) / 3 * 4 + 1) throw std::runtime_error("key environment variable missing or too large");
  nl::signatures::SecretBuffer<wchar_t> text(needed);
  if (GetEnvironmentVariableW(name.data(), text.data(), needed) != needed - 1) throw std::runtime_error("key environment variable changed");
  nl::signatures::Secret encoded;
  encoded.reserve(needed - 1);
  for (std::size_t i = 0; i + 1 < text.size(); ++i) {
    if (text.data()[i] > 127) throw std::runtime_error("key environment variable must be base64");
    encoded.push_back(static_cast<char>(text.data()[i]));
  }
  return nl::signatures::decode_secret(encoded);
}
int cmd_signature(Arguments args, bool signing) {
  const auto purpose = take_option(args, L"--purpose");
  const auto keyfile = take_option(args, L"--key");
  const auto keyenv = take_option(args, L"--key-env");
  if (!purpose || args.size() != 1 || args.front().starts_with(L"--") ||
      (signing ? keyfile.has_value() == keyenv.has_value() : (keyfile || keyenv))) return usage();
  const auto use = nl::signatures::purpose(utf8(*purpose));

  const fs::path sidecar(std::wstring(args[0]) + L".sig");
  if (!signing) {
    std::vector<std::string> notes;
    const auto key = nl::signatures::verify(project_digest(use, args[0]), nl::fs::read_file(sidecar, nl::signatures::kMaxSidecar), &notes);
    for (const auto& note : notes) print(note + "\n");
    print("Verified by " + key + "\n");
    return kOk;
  }
  const auto lock = nl::key_io::lock_sidecar(sidecar);
  const auto input = nl::key_io::hold_input(args[0]);
  const auto hash = nl::signatures::FileDigest::from_handle(use, input.value);
  auto secret = keyenv ? environment_key(*keyenv) : nl::key_io::read_private(keyfile->data());
  const auto signature = nl::signatures::sign(hash, secret, keyenv.has_value());
  std::vector<nl::signatures::Signature> entries;
  if (nl::fs::stat(sidecar).exists) entries = nl::signatures::parse_sidecar(nl::fs::read_file(sidecar, nl::signatures::kMaxSidecar));
  write_sidecar(sidecar, nl::signatures::sidecar_with(std::move(entries), signature));
  print("Signed by " + signature.key + "\n");
  return kOk;
}
int project_command(const Arguments& args) {
  try {
    Arguments options(args.begin() + 1, args.end());
    if (args[0] == L"keygen") return cmd_keygen(std::move(options));
    return cmd_signature(std::move(options), args[0] == L"sign");
  } catch (const nl::key_io::Error& e) {
    std::fprintf(stderr, "error: %s failed (Windows error %lu)\n", e.operation, e.code);
    return kCheckFailed;
  } catch (const nl::fs::Error& e) {
    std::fprintf(stderr, "error: project file operation failed (Windows error %lu)\n", e.code());
    return kCheckFailed;
  } catch (const std::exception&) {
    std::fputs("error: project signing operation failed\n", stderr);
    return kCheckFailed;
  }
}

int usage() {
  std::fputs(
      "usage: nlctl <command> [--json]\n"
      "  check-recipes        validate a framed recipe snapshot on stdin\n"
      "  check-keys           import every compiled trust point through Windows CNG\n"
      "  keygen --id <id> --out <private key file> [--unprotected]\n"
      "  sign --purpose <purpose> (--key <private key file> | --key-env <NAME>) <file>\n"
      "  verify --purpose <purpose> <file>  verify the project's detached signature\n"
      "  inspect <file.gma>   header and file index (LZMA-wrapped: decoded only that far)\n"
      "  verify  <file.gma>   check every file CRC, the archive CRC and trailing data\n"
      "  scan    <folder>     read-only parse of every .gma / .bin archive below the folder\n"
      "  manifest <file.gma|folder>  validate a native package and summarise its manifest\n"
      "  plan    <game root> [--steam-dir <dir>]  what the loader would deploy (read-only)\n"
      "  apply   <game root> [--steam-dir <dir>] [--legacy-source <vanilla root>] [--dry-run]  deploy the plan\n"
      "  activation <game root>  what start-up would load, set and add from the deployed runtime (read-only)\n"
      "  status  <game root> [--verify]  the journal; are the deployed files as placed (read-only)\n"
      "  rollback <game root> [--dry-run]  return to the previous generation\n"
      "  uninstall <game root> [--dry-run]  remove everything the loader placed\n"
      "  version              loader version\n",
      stderr);
  return kBadInput;
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  SetConsoleOutputCP(CP_UTF8);
  try {
    if (argc == 2 && std::wstring_view(argv[1]) == L"check-keys") {
      nl::signatures::validate_trusted_keys();
      return kOk;
    }
    if (argc == 2 && std::wstring_view(argv[1]) == L"check-recipes") return check_recipe_input();
    const Arguments view(argv + 1, argv + argc);
    if (!view.empty() && (view[0] == L"keygen" || view[0] == L"sign" ||
        (view[0] == L"verify" && std::find(view.begin(), view.end(), L"--purpose") != view.end())))
      return project_command(view);
    std::vector<std::wstring> args(argv + 1, argv + argc);
    const auto flag = [&args](const wchar_t* name) {
      const auto it = std::find(args.begin(), args.end(), name);
      if (it == args.end()) return false;
      args.erase(it);
      return true;
    };
    const bool json = flag(L"--json");
    const bool dry_run = flag(L"--dry-run");
    const bool verify_hashes = flag(L"--verify");
    std::optional<fs::path> legacy_source;
    if (const auto it = std::find(args.begin(), args.end(), L"--legacy-source"); it != args.end()) {
      if (it + 1 == args.end()) return usage();
      legacy_source = fs::path(*(it + 1));
      args.erase(it, it + 2);
      if (args.empty() || args[0] != L"apply") return usage();
    }
    std::optional<fs::path> steam_dir;
    if (const auto it = std::find(args.begin(), args.end(), L"--steam-dir"); it != args.end()) {
      if (it + 1 == args.end()) return usage();
      steam_dir = fs::path(*(it + 1));
      args.erase(it, it + 2);
    }
    if (args.size() == 1 && args[0] == L"version") {
      print(std::string(nl::version()) + "\n");
      return kOk;
    }
    if (args.size() == 2 && args[0] == L"inspect") return cmd_inspect(args[1], json);
    if (args.size() == 2 && args[0] == L"verify") return cmd_verify(args[1], json);
    if (args.size() == 2 && args[0] == L"scan") return cmd_scan(args[1], json);
    if (args.size() == 2 && args[0] == L"manifest") return cmd_manifest(args[1], json);
    if (args.size() == 2 && args[0] == L"plan") return cmd_plan(args[1], steam_dir, json);
    if (args.size() == 2 && args[0] == L"activation") return cmd_activation(args[1], json);
    if (args.size() == 2 && args[0] == L"apply") return cmd_apply(args[1], steam_dir, json, dry_run, legacy_source);
    if (args.size() == 2 && args[0] == L"status") return cmd_status(args[1], json, verify_hashes);
    if (args.size() == 2 && args[0] == L"rollback") return cmd_rollback(args[1], json, dry_run);
    if (args.size() == 2 && args[0] == L"uninstall") return cmd_uninstall(args[1], json, dry_run);
    return usage();
  } catch (const nl::journal::Error& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return kBadInput;
  } catch (const nl::fs::Error& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return kBadInput;
  } catch (const nl::gma::FormatError& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return kBadInput;
  } catch (const nl::config::Error& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return kBadInput;
  } catch (const fs::filesystem_error& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return kBadInput;
  } catch (const std::exception& e) {
    std::fprintf(stderr, "internal error: %s\n", e.what());
    return kInternal;
  }
}
