#include "nl/render_recipes.h"
#include "nl/fs.h"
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
  for (int i = 0; i < 64; ++i) { if (i) sets += ','; sets += group(patch(i)); }
  CHECK(parse(book(sets)).sets.size() == 64);
  CHECK_THROWS_AS(parse(book(sets + "," + group(patch(65)))), std::runtime_error);
  std::string many;
  for (int i = 0; i < 1024; ++i) { if (i) many += ','; many += patch(i); }
  CHECK(parse(book(group(many))).sets[0].set.patches.size() == 1024);
  CHECK_THROWS_AS(parse(book(group(many + "," + patch(1024)))), std::runtime_error);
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
  if (file.sequence == 1) CHECK(variants == 4);
}
