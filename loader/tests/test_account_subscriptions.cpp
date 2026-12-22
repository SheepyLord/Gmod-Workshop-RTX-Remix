#include "nl/account_subscriptions.h"
#include "nl/config.h"
#include "nl/discovery.h"
#include "nl/status.h"
#include "nl_test.h"
#include <windows.h>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <vector>

namespace {
using nl::account::State;
namespace fs = std::filesystem;

std::string list(std::string_view entries) {
  return "\"subscribedfiles\" { \"appid\" \"4000\" " + std::string(entries) + " }";
}

void touch(const fs::path& file, const std::string& text = "x") {
  fs::create_directories(file.parent_path());
  std::ofstream(file, std::ios::binary) << text;
}

bool junction(const fs::path& link, const fs::path& target) {
  const std::wstring command = L"cmd.exe /d /c mklink /J \"" + link.wstring() + L"\" \"" + target.wstring() + L"\" >nul";
  return _wsystem(command.c_str()) == 0;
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
  // What cannot be attributed to one item, or is not app 4000's list: the whole list is unknown.
  for (const std::string bad : {
           list("0 {publishedfileid 123 publishedfileid 456}"), list("0 {publishedfileid 12x}"),
           list("0 {time_subscribed 1}"), list("0 {publishedfileid {}}"),
           list("0 {publishedfileid 123 disabled_locally}"), list("0 {publishedfileid 123} dangling"),
           list("0 {publishedfileid 123}") + " \"incomplete", std::string("subscribedfiles {appid 4000"),
           std::string("subscribedfiles {appid 220}"), std::string("subscribedfiles {}"),
           list("") + list(""), list("") + std::string(nl::account::kMaxBytes, ' '), std::string(" \r\n")}) {
    const auto unknown = parse(bad);
    CHECK(!unknown.known && unknown.items.empty());
    CHECK(unknown.state("123") == State::unknown && unknown.state("789") == State::unknown);
  }
  // A list being written: transient, so it is read again; a wrong app is not.
  CHECK(parse(list("0 {publishedfileid 123}") + " \"incomplete").transient);
  CHECK(parse("").transient);
  CHECK(!parse("subscribedfiles {appid 220}").transient);
}

TEST_CASE("account subscriptions: what the reader does not need is ignored, and only an unclear item is unknown") {
  using nl::account::parse;
  // I5: a scalar a later Steam adds beside appid, a value beside the list, a block of another kind.
  const auto tolerant = parse("\"stamp\" \"1\" " + list(R"("time_last_updated" "17" "sync_cookie" "abc"
      "settings" { "sort" "1" } 0 { publishedfileid 123 "added_later" "x" "nested_later" { a b } })"));
  REQUIRE(tolerant.known);
  CHECK(tolerant.state("123") == State::enabled);
  CHECK(tolerant.state("456") == State::not_listed);
  // An unfamiliar switch or two entries that disagree make only that item unknown.
  const auto partial = parse(list(R"(0 {publishedfileid 123 disabled_locally 2} 1 {publishedfileid 456}
      2 {publishedfileid 456 disabled_locally 1} 3 {publishedfileid 789 disabled_locally 0 disabled_locally 1}
      4 {publishedfileid 321 disabled_locally 1})"));
  REQUIRE(partial.known);
  CHECK(partial.state("123") == State::unknown);
  CHECK(partial.state("456") == State::unknown);
  CHECK(partial.state("789") == State::unknown);
  CHECK(partial.state("321") == State::disabled);
  CHECK(partial.state("999") == State::not_listed);
}

TEST_CASE("account subscriptions: ordinary files only and confirmed absence only in an existing account") {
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
  CHECK(!nl::account::read(steam, 0).transient);  // Steam closed: no retry
  const HANDLE locked = CreateFileW(path.c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(locked != INVALID_HANDLE_VALUE);
  CHECK(read().state("123") == State::unknown);
  CHECK(read().transient);  // Steam holding the file while it writes it: read again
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
  nl::test::remove_scratch(steam);
}

TEST_CASE("account subscriptions: a userdata folder reached through a junction is read") {
  const auto steam = nl::test::scratch_dir("account_junction");
  const auto moved = steam / "moved-userdata";
  touch(moved / "7" / "ugc" / "4000_subscriptions.vdf", list("0 {publishedfileid 123 disabled_locally 1}"));
  fs::create_directories(steam / "steam");
  REQUIRE(junction(steam / "steam" / "userdata", moved));
  CHECK(nl::account::read(steam / "steam", 7).state("123") == State::disabled);
  fs::remove(steam / "steam" / "userdata");  // the junction only
  nl::test::remove_scratch(steam);
}

TEST_CASE("account subscriptions: a list that changed while it was read is read again, within a bound") {
  using nl::account::Subscriptions;
  const auto transient = [] {
    Subscriptions s;
    s.reason = "the subscriptions file changed during the read";
    s.transient = true;
    return s;
  };
  Subscriptions good;
  good.known = true;
  std::vector<std::uint32_t> waits;
  const auto wait = [&](std::uint32_t ms) { waits.push_back(ms); };
  int calls = 0;
  auto settled = nl::account::settle([&] { return ++calls < 3 ? transient() : good; }, wait);
  CHECK(settled.known);
  CHECK(calls == 3);
  CHECK((waits == std::vector<std::uint32_t>{20, 40}));
  calls = 0;
  waits.clear();
  settled = nl::account::settle([&] { ++calls; return transient(); }, wait);
  CHECK(!settled.known);
  CHECK(calls == 4);
  std::uint32_t total = 0;
  for (const auto ms : waits) total += ms;
  CHECK(total <= 150);
  calls = 0;
  settled = nl::account::settle([&] { ++calls; return Subscriptions{}; }, wait);  // not transient: one read
  CHECK(calls == 1);
}

TEST_CASE("account subscriptions: auto, required and off are the schema 1 config values; auto is the default") {
  using nl::config::parse;
  using nl::config::WorkshopAccount;
  CHECK(parse(R"({"schema":1})").workshop_account == WorkshopAccount::automatic);
  CHECK(parse(R"({"schema":1,"workshop":{"account":"auto"}})").workshop_account == WorkshopAccount::automatic);
  CHECK(parse(R"({"schema":1,"workshop":{"account":"required"}})").workshop_account == WorkshopAccount::required);
  CHECK(parse(R"({"schema":1,"workshop":{"account":"off"}})").workshop_account == WorkshopAccount::off);
  for (const auto text : {R"({"schema":1,"workshop":{"account":false}})", R"({"schema":1,"workshop":{"account":"strict"}})",
                          R"({"schema":1,"workshop":{"accounts":"off"}})", R"({"schema":1,"workshop":"off"})"}) {
    bool rejected = false;
    try { parse(text); } catch (const nl::config::Error&) { rejected = true; }
    CHECK(rejected);
  }
}

TEST_CASE("account subscriptions: the three settings and the four states in discovery") {
  using nl::config::WorkshopAccount;
  using nl::discovery::AccountPolicy;
  const auto dir = nl::test::scratch_dir("account_discovery");
  const auto steamapps = dir / "lib" / "steamapps";
  const auto game = steamapps / "common" / "game";
  const auto content = steamapps / "workshop" / "content" / "4000";
  touch(game / "bin" / "win64" / "gmod.exe");
  touch(content / "123" / "package.gma");
  touch(steamapps / "workshop" / "appworkshop_4000.acf",
        R"("AppWorkshop" { "WorkshopItemsInstalled" { "123" { "size" "1" } } "WorkshopItemDetails" { "123" { "subscribedby" "77" } } })");
  auto env = nl::discovery::environment_in_library(game);
  nl::config::Config config;
  config.workshop = {"123"};
  const auto one = [&](std::string_view vdf, WorkshopAccount mode, bool readable = true) {
    config.workshop_account = mode;
    env.account = readable ? nl::account::parse(vdf) : nl::account::Subscriptions{};
    env.checked_account = mode != WorkshopAccount::off;
    const auto candidates = nl::discovery::discover(config, env);
    REQUIRE(candidates.size() == 1);
    return candidates.front();
  };
  const auto usable = [](const nl::discovery::Candidate& c) {
    return c.problem.empty() && !c.location.empty() && !c.disabled_by_user && !c.unsubscribed && !c.account_withdrawal;
  };
  const auto off_list = list("0 {publishedfileid 123 disabled_locally 1}");
  // off: 0.16.0, whatever the account says.
  CHECK(usable(one(off_list, WorkshopAccount::off)));
  // auto and an unreadable list: 0.16.0 (I3), nothing withdrawn.
  CHECK(usable(one("", WorkshopAccount::automatic, false)));
  // required and an unreadable list: left as it is (a problem keeps the last good generation), no withdrawal.
  const auto held = one("", WorkshopAccount::required, false);
  CHECK(!held.problem.empty() && held.location.empty() && !held.disabled_by_user && !held.unsubscribed && !held.account_withdrawal);
  // Known lists: enabled deploys, disabled withdraws with a rollback copy.
  for (const auto mode : {WorkshopAccount::automatic, WorkshopAccount::required}) {
    CHECK(usable(one(list("0 {publishedfileid 123}"), mode)));
    const auto disabled = one(off_list, mode);
    CHECK(disabled.disabled_by_user && !disabled.unsubscribed && disabled.account_withdrawal);
    // I2: not listed, while Steam's shared record and the folder still hold the item: reversible.
    const auto absent = one(list(""), mode);
    CHECK(absent.disabled_by_user && !absent.unsubscribed && absent.account_withdrawal);
  }
  // An item only one unclear entry speaks of: auto uses 0.16.0's policy for it, required leaves it.
  const auto unclear = list("0 {publishedfileid 123 disabled_locally 2}");
  CHECK(usable(one(unclear, WorkshopAccount::automatic)));
  CHECK(nl::discovery::account_policy(config, env) == AccountPolicy::account);
  CHECK(nl::discovery::account_policy(config, env, "123") == AccountPolicy::shared);
  const auto unclear_required = one(unclear, WorkshopAccount::required);
  CHECK(!unclear_required.problem.empty() && !unclear_required.disabled_by_user && !unclear_required.unsubscribed);
  // Removal without a rollback copy stays with 0.16.0's rule: Steam lists the item nowhere and its folder is gone.
  fs::remove_all(content / "123");
  touch(steamapps / "workshop" / "appworkshop_4000.acf", R"("AppWorkshop" { "WorkshopItemsInstalled" { } "WorkshopItemDetails" { } })");
  env = nl::discovery::environment_in_library(game);
  CHECK(one(list(""), WorkshopAccount::automatic).unsubscribed);
  CHECK(one(off_list, WorkshopAccount::off).unsubscribed);
  nl::test::remove_scratch(dir);
}

TEST_CASE("account subscriptions: a Workshop folder that cannot be inspected does not stop the account's read") {
  // Since ADR 0314 discovery's folder checks throw when a folder cannot be inspected; read_account
  // asks whether the content folder is there before it reads the list, and must not end the start.
  const auto dir = nl::test::scratch_dir("account_uninspectable");
  const auto parent = dir / "workshop" / "content";
  const auto content = parent / "4000";
  fs::create_directories(content);
  const auto icacls = [](const fs::path& path, const std::wstring& args) {
    const std::wstring command = L"icacls.exe \"" + path.wstring() + L"\" " + args + L" >nul 2>nul";
    return _wsystem(command.c_str()) == 0;
  };
  const bool denied = icacls(content, L"/deny *S-1-1-0:(F)") && icacls(parent, L"/deny *S-1-1-0:(RD)");
  std::error_code probe;
  static_cast<void>(fs::status(content, probe));
  const bool uninspectable = denied && probe && probe != std::errc::no_such_file_or_directory &&
                             probe != std::errc::not_a_directory;
  if (uninspectable) {
    nl::config::Config config;
    config.subscribed_content = true;
    config.workshop_account = nl::config::WorkshopAccount::automatic;
    nl::discovery::Environment env;
    env.game_root = dir;
    env.workshop_content = content;
    bool threw = false;
    try {
      nl::discovery::read_account(config, env);
    } catch (const std::exception&) {
      threw = true;
    }
    CHECK(!threw);
    CHECK(env.checked_account);
  } else {
    std::printf("  (skipped: the folder could not be made uninspectable here)\n");
  }
  icacls(parent, L"/remove:d *S-1-1-0");
  icacls(content, L"/remove:d *S-1-1-0");
  std::error_code ignored;
  fs::remove_all(dir, ignored);
}

TEST_CASE("account subscriptions: the capability belongs to a start that used the account's list") {
  nl::status::Report report;
  const auto has = [&] {
    const auto text = nl::status::serialize(report);
    return text.find("\"account-subscriptions\"") != std::string::npos;
  };
  CHECK(!has());
  report.account_subscriptions = true;
  CHECK(has());
}
