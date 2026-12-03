#include "nl/render_recipes.h"
#include "nl/fs.h"
#include "nl/signatures.h"
#include "project_json.h"
#include <set>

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
  fs::refuse_links(root, path);
  const auto bytes = fs::read_file(fs::join(root, path), limit);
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
  for (const auto& entry : sets) {
    project_json::fields(entry, {"module", "label", "patches"});
    Set set;
    set.set.module = project_json::need(entry, "module").as_string();
    if (!manifest::valid_module_name(set.set.module)) throw std::runtime_error("invalid render recipe module name");
    set.label = project_json::need(entry, "label").as_string();
    if (set.label.empty() || set.label.size() > 64 ||
        !std::all_of(set.label.begin(), set.label.end(), [](char c) { return c >= 32 && c <= 126; }))
      throw std::runtime_error("render recipe label must be 1-64 printable ASCII characters");
    for (const auto& value : project_json::need(entry, "patches").as_array()) {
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
Verified load(const std::filesystem::path& root, const journal::Generation& generation, const journal::Package& owner) {
  const auto bytes = owned_bytes(root, generation, owner, kPath, kMaxFile);
  const auto sig = owned_bytes(root, generation, owner, kSignaturePath, signatures::kMaxSidecar);
  constexpr auto use = signatures::Purpose::render_recipes;
  const auto id = signatures::verify({use, bytes}, sig);
  auto file = parse(bytes);
  Receipt receipt{file.sequence, id};
  return {std::move(file), std::move(receipt)};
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
