#include "nl/render_recipes.h"
#include "nl/fs.h"
#include "nl/signatures.h"
#include "project_json.h"
#include <map>
#include <set>
#include "nl/pinned_file.h"

namespace nl::render_recipes {
namespace {
std::string owned_bytes(const std::filesystem::path& root, const journal::Generation& generation, const journal::Package& owner,
                        std::string_view name, std::size_t limit) {
  const auto path = owner.payload + "/" + std::string(name);
  if (owner.payload.empty() || !paths::is_safe(path)) throw std::runtime_error("invalid recipe payload folder");
  const auto folded = paths::fold(path);
  const journal::File* record = nullptr;
  for (const auto& item : generation.files) {
    if (item.path.size() != path.size() || paths::fold(item.path) != folded) continue;
    if (record || item.package != owner.id) throw std::runtime_error(std::string(name) + " has conflicting journal ownership");
    record = &item;
  }
  if (!record) throw std::runtime_error(std::string(name) + " is missing from the owner's journal");
  if (record->size > limit) throw std::runtime_error(std::string(name) + " exceeds its size limit");
  const auto bytes = PinnedFile(root, path).read(limit);
  if (bytes.size() != record->size || sha256::of(bytes) != record->sha256)
    throw std::runtime_error(std::string(name) + " differs from the journal (size or SHA-256)");
  return bytes;
}
}  // namespace

File parse(std::string_view bytes) {
  const auto root = json::parse(bytes, {.max_bytes = kMaxFile});
  project_json::fields(root, {"schema", "sequence", "sets"});
  if (project_json::need(root, "schema").as_int() != 1) throw std::runtime_error("unsupported render recipes schema");
  File file;
  file.sequence = project_json::need(root, "sequence").as_int();
  if (file.sequence <= 0) throw std::runtime_error("render recipes sequence must be positive");
  const auto& sets = project_json::need(root, "sets").as_array();
  if (sets.size() > 64) throw std::runtime_error("at most 64 render recipe sets");
  std::set<std::string> names;
  std::map<std::string, std::size_t> per_module;
  for (const auto& entry : sets) {
    project_json::fields(entry, {"module", "label", "patches", "when"});
    Set set;
    set.set.module = project_json::need(entry, "module").as_string();
    if (!manifest::valid_module_name(set.set.module)) throw std::runtime_error("invalid render recipe module name");
    set.label = project_json::need(entry, "label").as_string();
    if (set.label.empty() || set.label.size() > 64 ||
        !std::all_of(set.label.begin(), set.label.end(), [](char c) { return c >= 32 && c <= 126; }))
      throw std::runtime_error("render recipe label must be 1-64 printable ASCII characters");
    if (const auto* when = entry.find("when")) {
      const auto& list = when->as_array();
      if (list.size() > 8) throw std::runtime_error("at most eight conditions per set");
      for (const auto& value : list) {
        project_json::fields(value, {"file", "contains", "lacks"});
        Condition condition;
        condition.file = project_json::need(value, "file").as_string();
        if (!paths::is_safe(condition.file) || !paths::fold(condition.file).starts_with("bin/") ||
            std::any_of(condition.file.begin(), condition.file.end(), [](unsigned char c) { return c >= 128; }))
          throw std::runtime_error("condition file must be a safe ASCII path below bin/");
        condition.lacks = value.find("lacks") != nullptr;
        if (condition.lacks == (value.find("contains") != nullptr)) throw std::runtime_error("expected contains or lacks");
        condition.text = project_json::need(value, condition.lacks ? "lacks" : "contains").as_string();
        if (condition.text.empty() || condition.text.size() > 64 ||
            !std::all_of(condition.text.begin(), condition.text.end(), [](char c) { return c >= 32 && c <= 126; }))
          throw std::runtime_error("condition text must be 1-64 printable ASCII characters");
        set.when.push_back(std::move(condition));
      }
    }
    for (const auto& value : project_json::need(entry, "patches").as_array()) {
      if (++per_module[set.set.module] > kMaxPerModule) throw std::runtime_error("at most 32 signed patches per module");
      auto patch = manifest::parse_patch(value);
      if (!names.insert(patch.name).second) throw std::runtime_error("duplicate render recipe name: " + patch.name);
      if (names.size() > 1024) throw std::runtime_error("at most 1024 render recipes");
      set.set.patches.push_back(std::move(patch));
    }
    if (set.set.patches.empty()) throw std::runtime_error("empty render recipe patch set");
    file.sets.push_back(std::move(set));
  }
  return file;
}
bool unique_owner(const journal::Generation& generation, const journal::Package& owner, std::string_view dll) {
  if (!owner.remix || owner.payload.empty() || paths::fold(owner.payload + "/" + owner.remix->entry) != paths::fold(dll)) return false;
  if (std::count_if(generation.packages.begin(), generation.packages.end(), [&](const auto& p) { return p.id == owner.id; }) != 1) return false;
  const auto path = paths::fold(dll);
  bool found = false;
  for (const auto& f : generation.files) {
    if (f.path.size() != dll.size() || paths::fold(f.path) != path) continue;
    if (found || f.package != owner.id) return false;
    found = true;
  }
  return found;
}
std::vector<Inapplicable> evaluate(File& file, const std::filesystem::path& root) {
  struct Scan { std::map<std::string, bool> found; std::string error; };
  std::map<std::string, Scan> scans;
  for (const auto& group : file.sets)
    for (const auto& condition : group.when) scans[paths::fold(condition.file)].found.emplace(condition.text, false);
  for (auto& [path, scan] : scans) {
    try {
      const auto data = PinnedFile(root, path).read(64u << 20);
      for (auto& [text, found] : scan.found) found = data.find(text) != data.npos;
    } catch (const std::exception& e) { scan.error = e.what(); }
  }
  std::vector<Inapplicable> skipped;
  for (auto& group : file.sets) {
    group.applicable = true;
    for (const auto& condition : group.when) {
      const auto& scan = scans.at(paths::fold(condition.file));
      if (scan.error.empty() && scan.found.at(condition.text) != condition.lacks) continue;
      group.applicable = false;
      skipped.push_back({group.set.module, group.label, condition, scan.error.empty() ? "condition did not hold" : scan.error});
      break;
    }
  }
  return skipped;
}
std::string skipped_json(const std::vector<Inapplicable>& skipped) {
  std::string result = "[";
  for (const auto& row : skipped) {
    if (result.size() > 1) result += ',';
    result += "{\"module\":" + json::quote(row.module) + ",\"label\":" + json::quote(row.label) +
              ",\"condition\":{\"file\":" + json::quote(row.condition.file) + (row.condition.lacks ? ",\"lacks\":" : ",\"contains\":") +
              json::quote(row.condition.text) + "},\"reason\":" + json::quote(row.reason) + "}";
  }
  return result + "]";
}
Verified load(const std::filesystem::path& root, const journal::Generation& generation, const journal::Package& owner) {
  if (!owner.remix || !unique_owner(generation, owner, owner.payload + "/" + owner.remix->entry))
    throw std::runtime_error("ambiguous runtime ownership");
  const auto bytes = owned_bytes(root, generation, owner, kPath, kMaxFile);
  const auto sig = owned_bytes(root, generation, owner, kSignaturePath, signatures::kMaxSidecar);
  constexpr auto use = signatures::Purpose::render_recipes;
  std::vector<std::string> notes;
  const auto id = signatures::verify({use, bytes}, sig, &notes);
  auto file = parse(bytes);
  Receipt receipt{file.sequence, id};
  auto skipped = evaluate(file, root);
  return {std::move(file), std::move(receipt), std::move(skipped), std::move(notes)};
}
bool contains(const File& file, std::string_view module, const manifest::Patch& patch) {
  for (const auto& set : file.sets) {
    if (set.set.module != module) continue;
    for (const auto& other : set.set.patches)
      if (other.find == patch.find && other.offset == patch.offset && other.replace == patch.replace) return true;
  }
  return false;
}
std::string receipt_json(const std::optional<Receipt>& receipt) {
  return receipt ? "{\"sequence\":" + std::to_string(receipt->sequence) + ",\"key\":" + json::quote(receipt->key) + "}" : "null";
}
}  // namespace nl::render_recipes
