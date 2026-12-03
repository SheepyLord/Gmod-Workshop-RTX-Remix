#pragma once
#include "nl/journal.h"
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

namespace nl::render_recipes {
inline constexpr std::string_view kPath = "recipes/render-recipes.json";
inline constexpr std::string_view kSignaturePath = "recipes/render-recipes.json.sig";
inline constexpr std::size_t kMaxFile = 256 * 1024;

inline constexpr std::size_t kMaxPerModule = 32;
struct Condition { std::string file, text; bool lacks = false; };
struct Inapplicable { std::string module, label; Condition condition; std::string reason; };
struct Set {
  manifest::PatchSet set;
  std::string label;
  std::vector<Condition> when;
  bool applicable = true;
};
struct File {
  std::int64_t sequence = 0;
  std::vector<Set> sets;
};
struct Receipt {
  std::int64_t sequence;
  std::string key;
};
struct Verified {
  File file;
  Receipt receipt;
  std::vector<Inapplicable> skipped;
  std::vector<std::string> notes;
};
File parse(std::string_view bytes);
// The caller selects the active allowlisted runtime owner and checks the user's render switch.
// Both files must match that owner's committed records. Returns only authenticated, fully parsed sets.
Verified load(const std::filesystem::path& root, const journal::Generation& generation, const journal::Package& owner);
bool unique_owner(const journal::Generation& generation, const journal::Package& owner, std::string_view dll);
std::vector<Inapplicable> evaluate(File& file, const std::filesystem::path& root);
std::string skipped_json(const std::vector<Inapplicable>& skipped);
bool contains(const File& file, std::string_view module, const manifest::Patch& patch);
std::string receipt_json(const std::optional<Receipt>& receipt);
}  // namespace nl::render_recipes
