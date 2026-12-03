#include "nl/account_subscriptions.h"
#include "nl/config.h"
#include "nl_test.h"
#include <windows.h>
#include <filesystem>
#include <fstream>

namespace {
using nl::account::State;
std::string list(std::string_view entries) {
  return "\"subscribedfiles\" { \"appid\" \"4000\" " + std::string(entries) + " }";
}
}  // namespace

TEST_CASE("account subscriptions: every item depends on one complete consistent list for app 4000") {
  using nl::account::parse;
  CHECK(parse(list("")).state("123") == State::not_listed);
  const auto known = parse(list(R"(0 {publishedfileid 123} 1 {publishedfileid 456 disabled_locally 1}
                                   2 {publishedfileid 123 disabled_locally 0})"));
  CHECK(known.state("123") == State::enabled);
  CHECK(known.state("456") == State::disabled);
  CHECK(known.state("789") == State::not_listed);
  for (const std::string bad : {
           list("0 {publishedfileid 123} 1 {publishedfileid 123 disabled_locally 1}"),
           list("0 {publishedfileid 123 disabled_locally 0 disabled_locally 1}"),
           list("0 {publishedfileid 123 publishedfileid 456}"), list("0 {publishedfileid 12x}"),
           list("0 {publishedfileid 123 disabled_locally yes}"), list("0 {time_subscribed 1}"),
           list("0 {publishedfileid 123 disabled_locally}"), list("0 {publishedfileid 123} dangling"),
           list("0 {publishedfileid 123}") + " \"incomplete", std::string("subscribedfiles {appid 4000"),
           std::string("subscribedfiles {appid 220}"), std::string("subscribedfiles {}"),
           list("") + list(""), list("") + std::string(nl::account::kMaxBytes, ' ')}) {
    const auto unknown = parse(bad);
    CHECK(!unknown.known && unknown.items.empty());
    CHECK(unknown.state("123") == State::unknown && unknown.state("789") == State::unknown);
  }
}

TEST_CASE("account subscriptions: ordinary files only and confirmed absence only in an existing account") {
  namespace fs = std::filesystem;
  const auto steam = nl::test::scratch_dir("account_files");
  const auto folder = steam / "userdata" / "7";
  const auto path = folder / "ugc" / "4000_subscriptions.vdf";
  const auto read = [&] { return nl::account::read(steam, 7); };
  CHECK(read().state("123") == State::unknown);
  fs::create_directories(folder);
  CHECK(read().state("123") == State::not_listed);
  fs::create_directories(path.parent_path());
  CHECK(read().state("123") == State::not_listed);
  std::ofstream(path) << list("0 {publishedfileid 123}");
  CHECK(read().state("123") == State::enabled);
  CHECK(nl::account::read(steam, 0).state("123") == State::unknown);
  const HANDLE locked = CreateFileW(path.c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(locked != INVALID_HANDLE_VALUE);
  CHECK(read().state("123") == State::unknown);
  CloseHandle(locked);
  fs::resize_file(path, nl::account::kMaxBytes + 1);
  CHECK(read().state("123") == State::unknown);
  fs::remove(path);
  std::ofstream(steam / "target") << list("0 {publishedfileid 123}");
  if (CreateSymbolicLinkW(path.c_str(), (steam / "target").c_str(), SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE)) {
    CHECK(read().state("123") == State::unknown);
    fs::remove(path);
  }
  fs::create_directory(path);
  CHECK(read().state("123") == State::unknown);
  fs::remove_all(steam);
}

TEST_CASE("account subscriptions: only required and off are schema 1 config values") {
  using nl::config::parse;
  CHECK(parse(R"({"schema":1})").workshop_account_required);
  CHECK(parse(R"({"schema":1,"workshop":{"account":"required"}})").workshop_account_required);
  CHECK(!parse(R"({"schema":1,"workshop":{"account":"off"}})").workshop_account_required);
  for (const auto text : {R"({"schema":1,"workshop":{"account":false}})", R"({"schema":1,"workshop":{"account":"auto"}})",
                          R"({"schema":1,"workshop":{"accounts":"off"}})", R"({"schema":1,"workshop":"off"})"}) {
    bool rejected = false;
    try { parse(text); } catch (const nl::config::Error&) { rejected = true; }
    CHECK(rejected);
  }
}
