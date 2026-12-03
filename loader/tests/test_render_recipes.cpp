#include "nl/render_recipes.h"
#include "nl/fs.h"
#include "nl/pinned_file.h"
#include <fstream>
#include <windows.h>
#include "nl_test.h"

namespace {
using nl::render_recipes::parse;
std::string patch(int index) {
  return "{\"name\":\"p" + std::to_string(index) + "\",\"find\":\"a1??\",\"offset\":1,\"replace\":\"bb\"}";
}
std::string group(std::string patches, std::string label = "classic", std::string module = "engine.dll") {
  return "{\"module\":\"" + module + "\",\"label\":\"" + label + "\",\"patches\":[" + patches + "]}";
}
std::string book(std::string sets, std::string sequence = "1") {
  return "{\"schema\":1,\"sequence\":" + sequence + ",\"sets\":[" + sets + "]}";
}
}

TEST_CASE("render recipes: different engine builds may share a module, names are unique across the file") {
  const auto text = book(group(patch(1)) + "," + group(patch(2), "dev"));
  const auto file = parse(text);
  REQUIRE(file.sets.size() == 2);
  CHECK(file.sequence == 1);
  CHECK(file.sets[1].label == "dev");
  CHECK(nl::render_recipes::contains(file, "engine.dll", {"other_name", "a1??", 1, "bb"}));
  CHECK(!nl::render_recipes::contains(file, "other.dll", {"p1", "a1??", 1, "bb"}));
  CHECK(!nl::render_recipes::contains(file, "engine.dll", {"p1", "a1??", 0, "bb"}));
  CHECK(!nl::render_recipes::contains(file, "engine.dll", {"p1", "a1??", 1, "cc"}));
  CHECK(!nl::render_recipes::contains(file, "engine.dll", {"p1", "b1??", 1, "bb"}));
  CHECK_THROWS_AS(parse(book(group(patch(1)) + "," + group(patch(1), "dev", "other.dll"))), std::runtime_error);
}

TEST_CASE("render recipes: file, set, name, pattern, replacement, sequence and label boundaries") {
  const auto text = book(group(patch(1)));
  CHECK(parse(std::string(nl::render_recipes::kMaxFile - text.size(), ' ') + text).sets.size() == 1);
  CHECK_THROWS_AS(parse(std::string(nl::render_recipes::kMaxFile + 1 - text.size(), ' ') + text), std::runtime_error);
  std::string sets;
  for (int i = 0; i < 64; ++i) { if (i) sets += ','; sets += group(patch(i), "test", "m" + std::to_string(i) + ".dll"); }
  CHECK(parse(book(sets)).sets.size() == 64);
  CHECK_THROWS_AS(parse(book(sets + "," + group(patch(65)))), std::runtime_error);
  std::string full;
  for (int m = 0; m < 32; ++m) {
    std::string batch;
    for (int i = 0; i < 32; ++i) { if (i) batch += ','; batch += patch(32*m+i); }
    if (m) full += ',';
    full += group(batch, "build", "m" + std::to_string(m) + ".dll");
  }
  CHECK(parse(book(full)).sets.size() == 32);
  CHECK_THROWS_AS(parse(book(full + "," + group(patch(1024)))), std::runtime_error);
  std::string module;
  for (int i = 0; i < 32; ++i) { if (i) module += ','; module += patch(i); }
  CHECK(parse(book(group(module))).sets[0].set.patches.size() == 32);
  CHECK_THROWS_AS(parse(book(group(module) + "," + group(patch(33)))), std::runtime_error);
  for (const auto* seq : {"0", "-1", "1.5", "\"1\"", "9223372036854775808"})
    CHECK_THROWS_AS(parse(book(group(patch(1)), seq)), std::runtime_error);
  CHECK(parse(book(group(patch(1), std::string(64, '~')))).sets.size() == 1);
  for (const auto& label : std::vector<std::string>{"", "\\n", "\\u007f", "\\u00e9", std::string(65, 'a')})
    CHECK_THROWS_AS(parse(book(group(patch(1), label))), std::runtime_error);
  for (const auto& bad : std::vector<std::string>{
    book(group("")), book(group(patch(1), "dev", "../engine.dll")), text + "x",
    "{\"schema\":1,\"sequence\":1,\"sets\":[],\"extra\":0}", "{\"schema\":1,\"sets\":[]}",
    book("{\"label\":\"dev\",\"module\":\"engine.dll\",\"patches\":[],\"extra\":true}"),
    book(group(R"({"name":"A","find":"aa","replace":"bb"})")),
    book(group(R"({"name":"a","find":"??","replace":"bb"})")),
    book(group(R"({"name":"a","find":"aa","replace":"01","offset":1})")),
    book(group(R"({"name":"a","find":"aa","replace":"??"})")),
    book(group(R"({"name":"a","find":"aa","replace":"aa","code":"x"})"))})
    CHECK_THROWS_AS(parse(bad), std::runtime_error);
}

TEST_CASE("render recipes: the indexed first sequence uses the shared byte grammar") {
  const auto file = parse(nl::fs::read_file(NL_PACKAGE_RECIPES, nl::render_recipes::kMaxFile));
  CHECK(file.sequence >= 1);
  std::size_t reviewed = 0, variants = 0;
  for (const auto& set : file.sets) {
    if (set.label == "x86-64") reviewed += set.set.patches.size();
    else variants += set.set.patches.size();
  }
  CHECK(reviewed == 7);
  if (file.sequence == 1) CHECK(variants == 7);
}

TEST_CASE("render recipes: contains, lacks, case aliases, unreadable and oversized conditions") {
  const auto root = nl::test::scratch_dir("signed_predicates");
  std::filesystem::create_directories(root / "bin");
  std::ofstream(root / "bin/api.dll", std::ios::binary) << "prefix-004-end";
  auto make = [](std::string conditions, int i = 0) {
    auto g = group(patch(i)); g.pop_back(); return g + ",\"when\":[" + conditions + "]}";
  };
  const std::string contains = R"({"file":"bin/api.dll","contains":"004"})";
  const std::string lacks = R"({"file":"BIN/API.DLL","lacks":"007"})";
  auto f = parse(book(make(contains + "," + lacks) + "," + make(R"({"file":"bin/missing","lacks":"004"})",1)));
  const auto reads = nl::PinnedFile::test_read_count();
  auto skipped = nl::render_recipes::evaluate(f, root);
  CHECK(nl::PinnedFile::test_read_count() == reads + 1);  // both case spellings used the same handle
  REQUIRE(skipped.size() == 1);
  CHECK(f.sets[0].applicable && !f.sets[1].applicable && skipped[0].condition.file == "bin/missing");
  std::ofstream(root / "bin/api.dll", std::ios::app) << "007";
  CHECK(nl::render_recipes::evaluate(f, root).size() == 2);
  std::filesystem::resize_file(root / "bin/api.dll", (64u << 20) + 1);
  CHECK(nl::render_recipes::evaluate(f, root)[0].reason.find("size limit") != std::string::npos);
  std::string eight = contains;
  for (int i = 1; i < 8; ++i) eight += "," + contains;
  CHECK(parse(book(make(eight))).sets[0].when.size() == 8);
  const auto text_condition = [](std::size_t n) {
    return std::string("{\"file\":\"bin/api.dll\",\"contains\":\"") + std::string(n, 'x') + "\"}";
  };
  CHECK(parse(book(make(text_condition(64)))).sets[0].when[0].text.size() == 64);
  CHECK_THROWS_AS(parse(book(make(text_condition(65)))), std::runtime_error);
  CHECK_THROWS_AS(parse(book(make(eight + "," + lacks))), std::runtime_error);
  for (const auto* bad : {R"({"file":"bin/../outside","lacks":"x"})",R"({"file":"garrysmod/x","contains":"x"})",
      R"({"file":"bin/con","contains":"x"})", R"({"file":"bin/x","contains":"","lacks":"x"})",
      R"({"file":"bin/x","lacks":"\n"})",R"({"file":"bin/x","contains":""})",R"({"file":"bin/x","extra":"x"})"})
    CHECK_THROWS_AS(parse(book(make(bad))), std::runtime_error);
  nl::fs::remove_tree(nl::fs::win32(), root);
}

namespace {
void junction(const std::filesystem::path& link, const std::filesystem::path& target) {
  const auto command = "cmd /c mklink /J \"" + link.string() + "\" \"" + target.string() + "\" >nul";
  REQUIRE(std::system(command.c_str()) == 0);
}
}  // namespace

TEST_CASE("render recipes: the game root and what lies above it may be junctions, links below it are refused") {
  const auto scratch = nl::test::scratch_dir("pinned_links");
  const auto real = scratch / "library/common/game";
  std::filesystem::create_directories(real / "bin/win64");
  std::ofstream(real / "bin/win64/file") << "bytes";
  junction(scratch / "moved", real);              // the game folder itself moved with a junction
  junction(scratch / "drive", scratch / "library");  // an ancestor of the root reached through a junction
  CHECK(nl::PinnedFile(real, "bin/win64/file").read(16) == "bytes");
  CHECK(nl::PinnedFile(scratch / "moved", "bin/win64/file").read(16) == "bytes");
  CHECK(nl::PinnedFile(scratch / "drive/common/game", "bin/win64/file").read(16) == "bytes");
  // A folder below the root, and the leaf, as junctions.
  std::filesystem::create_directories(real / "elsewhere/win64");
  std::ofstream(real / "elsewhere/win64/file") << "bytes";
  junction(real / "bin/linked", real / "elsewhere/win64");
  CHECK_THROWS_AS(nl::PinnedFile(scratch / "moved", "bin/linked/file"), std::runtime_error);
  junction(real / "bin/win64/leaf", real / "elsewhere");
  CHECK_THROWS_AS(nl::PinnedFile(scratch / "moved", "bin/win64/leaf"), std::runtime_error);
  // A file symbolic link as the leaf, where Windows lets this account make one (developer mode or elevation).
  if (CreateSymbolicLinkW((real / "bin/win64/symlink").c_str(), (real / "elsewhere/win64/file").c_str(),
                          SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE))
    CHECK_THROWS_AS(nl::PinnedFile(real, "bin/win64/symlink"), std::runtime_error);
  // Another process writing the leaf, and another holding a parent open for deletion, do not stop a read.
  {
    const HANDLE writer = CreateFileW((real / "bin/win64/file").c_str(), GENERIC_WRITE,
                                      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    REQUIRE(writer != INVALID_HANDLE_VALUE);
    const HANDLE deleter = CreateFileW((real / "bin").c_str(), DELETE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                       nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
    REQUIRE(deleter != INVALID_HANDLE_VALUE);
    CHECK(nl::PinnedFile(scratch / "moved", "bin/win64/file").read(16) == "bytes");
    CloseHandle(deleter);
    CloseHandle(writer);
  }
  for (const auto* link : {"moved", "drive"}) RemoveDirectoryW((scratch / link).c_str());
  RemoveDirectoryW((real / "bin/linked").c_str());
  RemoveDirectoryW((real / "bin/win64/leaf").c_str());
  nl::fs::remove_tree(nl::fs::win32(), scratch);
}

TEST_CASE("render recipes: a replaced parent cannot redirect a read and a foreign or duplicate owner is refused") {
  const auto root = nl::test::scratch_dir("pinned_recipe");
  std::filesystem::create_directories(root / "bin");
  std::ofstream(root / "bin/file") << "original";
  {
    // The handles share delete: the file renamed and replaced after the open does not redirect the read.
    // (Windows itself refuses to rename a folder that holds open handles.)
    nl::PinnedFile held(root, "bin/file");
    CHECK(MoveFileExW((root / "bin/file").c_str(), (root / "bin/moved").c_str(), 0));
    std::ofstream(root / "bin/file") << "replaced";
    CHECK(held.read(10) == "original");
  }
  CHECK(MoveFileExW((root / "bin").c_str(), (root / "old").c_str(), 0));
  // A static junction below the root is refused at the component open, even when the leaf is ordinary.
  junction(root / "bin", root / "old");
  CHECK_THROWS_AS(nl::PinnedFile(root, "bin/file"), std::runtime_error);
  nl::fs::remove_tree(nl::fs::win32(), root);
  nl::journal::Generation g;
  nl::journal::Package p; p.id="gmod-rtx-remix"; p.payload="payload"; p.remix.emplace(); p.remix->entry="d3d9.dll";
  g.packages.push_back(p);
  nl::journal::File file; file.path="payload/d3d9.dll"; file.package=p.id; g.files.push_back(file);
  CHECK(nl::render_recipes::unique_owner(g,p,file.path));
  g.packages.push_back(p);
  CHECK(!nl::render_recipes::unique_owner(g,p,file.path));
  g.packages.pop_back(); g.files[0].package="foreign";
  CHECK(!nl::render_recipes::unique_owner(g,p,file.path));
  g.files[0].package=p.id; g.files.push_back(file);
  CHECK(!nl::render_recipes::unique_owner(g,p,file.path));
}
