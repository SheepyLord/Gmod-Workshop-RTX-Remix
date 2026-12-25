#include "update_consent.h"
#include "nl/fs.h"
#include "nl_test.h"

#include <windows.h>

namespace au = nl::client::auto_update;

namespace {
std::string report(std::string_view token, std::string_view outcome, std::string_view caps, std::string_view loader,
                   std::string_view offer) {
  return "{\"schema\":1,\"session_token\":\"" + std::string(token) + "\",\"activation\":{\"outcome\":\"" +
         std::string(outcome) + "\"},\"capabilities\":" + std::string(caps) + ",\"loader_version\":\"" +
         std::string(loader) + "\",\"loader_update\":" + std::string(offer) + "}";
}
constexpr auto kCaps = "[\"signed-render-recipes\",\"self-update\"]";
constexpr auto kOffer = "{\"version\":\"1.1.0\",\"source\":\"package\"}";
}  // namespace

TEST_CASE("loader auto-update: the player's choices read back as written, and anything else is no consent") {
  for (const char* text : {"", "not json", "[1,2]", "null", "{}", "{\"schema\":2,\"automatic\":true}", "{\"schema\":1}",
                           "{\"schema\":1,\"automatic\":\"yes\"}", "{\"schema\":1,\"automatic\":true",
                           "{\"schema\":1,\"automatic\":true,\"declined\":7}"}) {
    const auto foreign = au::parse_choices(text);
    REQUIRE(!foreign.automatic);
    REQUIRE((foreign.source == au::Choices::Source::foreign));
    REQUIRE(foreign.declined.empty());
  }
  const auto on = au::parse_choices("{\"schema\":1,\"automatic\":true}");
  REQUIRE(on.automatic);
  REQUIRE((on.source == au::Choices::Source::known));
  const auto off = au::parse_choices("{\"schema\":1,\"automatic\":false,\"declined\":[\"1.1.0\",\"x\",\"1.1.0\",7,\"2.0.0\"]}");
  REQUIRE(!off.automatic);
  REQUIRE((off.source == au::Choices::Source::known));
  REQUIRE((off.declined == std::vector<std::string>{"1.1.0", "2.0.0"}));  // valid versions, once each
  REQUIRE(au::declined(off, "2.0.0"));
  REQUIRE(!au::declined(off, "1.0.5"));
  au::Choices many;
  for (int i = 0; i < 40; ++i) many.declined.push_back("1." + std::to_string(i) + ".0");
  const auto capped = au::parse_choices(au::encode_choices(many));
  REQUIRE(capped.declined.size() == au::kMaxDeclined);
  REQUIRE(capped.automatic);
  REQUIRE(au::parse_choices(au::encode_choices(off)).declined == off.declined);
}

TEST_CASE("loader auto-update: choices are kept beside the loader's own files, never without its folder") {
  const auto root = nl::test::scratch_dir("auto-update-choices");
  au::Choices off;
  off.automatic = false;
  off.declined = {"1.1.0"};
  REQUIRE(!au::save_choices(root, off));  // no native-loader folder: not a loader's game
  std::filesystem::create_directories(root / L"native-loader");
  REQUIRE(au::load_choices(root).automatic);  // nothing written yet: the defaults
  REQUIRE(au::save_choices(root, off));
  const auto back = au::load_choices(root);
  REQUIRE(!back.automatic);
  REQUIRE((back.declined == std::vector<std::string>{"1.1.0"}));
}

TEST_CASE("loader auto-update: a choices file that does not say what the player chose is no consent") {
  using Source = au::Choices::Source;
  const auto root = nl::test::scratch_dir("auto-update-unreadable");
  std::filesystem::create_directories(root / L"native-loader");
  const auto file = root / L"native-loader" / L"update-choices.json";
  REQUIRE(au::load_choices(root).automatic);  // no file: the default
  au::Choices on;
  // Read, and not this module's format (half written, or a later one's): nothing installs by itself. The player's next
  // choice takes its place, or the box could never keep one again.
  for (const std::string& text : {std::string("{\"schema\":1,\"autom"), std::string("{\"schema\":2,\"automatic\":true}"),
                                  std::string()}) {
    nl::fs::write_atomic(nl::fs::win32(), file, text);
    auto loaded = au::load_choices(root);
    REQUIRE(!loaded.automatic);
    REQUIRE((loaded.source == Source::foreign));
    REQUIRE(nl::fs::read_file(file, 8192) == text);  // reading changes nothing
    loaded.declined.push_back("1.1.0");
    REQUIRE(au::save_choices(root, loaded));
    const auto back = au::load_choices(root);
    REQUIRE((back.source == Source::known));
    REQUIRE(!back.automatic);
    REQUIRE((back.declined == std::vector<std::string>{"1.1.0"}));
  }
  // There, and not readable: no consent either, and it stays as it is whatever the player chooses. Too large to be ours,
  // held by another program, a folder of that name.
  const std::string large = "{\"schema\":1,\"automatic\":true}" + std::string(5000, ' ');
  nl::fs::write_atomic(nl::fs::win32(), file, large);
  REQUIRE(!au::load_choices(root).automatic);
  REQUIRE((au::load_choices(root).source == Source::unreadable));
  REQUIRE(!au::save_choices(root, on));
  REQUIRE(nl::fs::read_file(file, 8192) == large);
  std::filesystem::remove(file);
  REQUIRE(au::save_choices(root, on));
  const HANDLE held = CreateFileW(file.c_str(), GENERIC_READ, 0, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  REQUIRE(held != INVALID_HANDLE_VALUE);
  REQUIRE(!au::load_choices(root).automatic);
  REQUIRE(!au::save_choices(root, on));
  CloseHandle(held);
  REQUIRE(au::load_choices(root).automatic);  // readable again: what the player had chosen
  std::filesystem::remove(file);
  std::filesystem::create_directory(file);
  REQUIRE(!au::load_choices(root).automatic);
  REQUIRE(!au::save_choices(root, on));
}

TEST_CASE("loader auto-update: only this start's active, self-updating loader of a known version takes part") {
  const auto e = au::judge(report("T", "active", kCaps, "1.0.5", kOffer), "T", L"winmm.dll");
  REQUIRE(e.why_not.empty());
  REQUIRE(e.can_install());
  REQUIRE(e.loader == "1.0.5");
  REQUIRE(e.offered == "1.1.0");
  REQUIRE(e.proxy == L"winmm.dll");
  REQUIRE(au::judge(report("T", "active", kCaps, "1.0.4", kOffer), "T", L"wsock32.dll").can_install());
  REQUIRE(au::judge(report("T", "active", kCaps, "1.1.0", kOffer), "T", L"winmm.dll").can_install());
  // Another start's report, RTX not started, no self-update, a loader whose update code the module does not carry, an
  // unknown DLL name, an unreadable report: nothing at all, not even a withdrawal.
  REQUIRE(!au::judge(report("OTHER", "active", kCaps, "1.0.5", kOffer), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.0.5", kOffer), "", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "disabled", kCaps, "1.0.5", kOffer), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", "[\"processor-set\"]", "1.0.5", kOffer), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "0.16.0", kOffer), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.2.0", kOffer), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.0.5", kOffer), "T", L"dsound.dll").why_not.empty());
  REQUIRE(!au::judge("{", "T", L"winmm.dll").why_not.empty());
}

TEST_CASE("loader auto-update: without the start's offer there is nothing to install, but an approval can be withdrawn") {
  // An update in flight: the start reports no offer (package_offer), and the waiting approval stays withdrawable.
  const auto none = au::judge(report("T", "active", kCaps, "1.0.5", "null"), "T", L"winmm.dll");
  REQUIRE(none.why_not.empty());
  REQUIRE(!none.no_offer.empty());
  REQUIRE(!none.can_install());
  REQUIRE(none.proxy == L"winmm.dll");
  // Only the update the RTX package delivered is installed by itself: GitHub's is the player's own check.
  const auto github = au::judge(report("T", "active", kCaps, "1.0.5", "{\"version\":\"1.1.0\",\"source\":\"github\"}"),
                                "T", L"winmm.dll");
  REQUIRE(!github.can_install());
  REQUIRE(github.offered.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.0.5", "{\"version\":\"1.x\",\"source\":\"package\"}"), "T",
                     L"winmm.dll").can_install());
}

TEST_CASE("loader auto-update: only reviewed versions can use the current approval format") {
  REQUIRE(au::known_loader("1.0.4"));
  REQUIRE(au::known_loader("1.0.5"));
  REQUIRE(au::known_loader("1.1.0"));
  REQUIRE(au::known_loader("1.1.1"));
  REQUIRE(!au::known_loader("0.16.0"));
  REQUIRE(!au::known_loader("1.1.2"));
  REQUIRE(!au::known_loader(""));
  constexpr auto next = R"({"version":"1.1.2","source":"package"})";
  REQUIRE(au::judge(report("T", "active", kCaps, "1.1.1", next), "T", L"winmm.dll").can_install());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.1.2", next), "T", L"winmm.dll").why_not.empty());
  REQUIRE(!au::judge(report("T", "active", kCaps, "1.1.1", "null"), "T", L"winmm.dll").can_install());
}
