#pragma once
// ADR 0394: automatic loader updates. By default the RTX client module gives the consent the loader's own update window
// gives on Install, for the update the RTX package delivered (ADR 0323): it runs the loader's own review, consent and
// withdrawal (loader/proxy/update.cpp, compiled into update_consent.cpp) for the loader that started this game. What
// happens after the consent is the loader's own: its saved helper waits for the game to close, checks everything again
// with the loader's own keys and swaps the two DLLs; the new loader's two-start trial and the rollback are unchanged.
// The player can turn automatic installs off and decline a version; both choices live where only this module writes.
#include <filesystem>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace nl::client::auto_update {
// The loaders whose update code this module carries: what their own Install records is exactly what the module records.
// A change to the update code that changes a consent's files must end this list (tools/tests/test_update_consent.py
// keeps the code's digest and fails until it is looked at again).
inline constexpr std::string_view kKnownLoaders[] = {"1.0.4", "1.0.5", "1.1.0"};
bool known_loader(std::string_view version) noexcept;

// The player's choices: install delivered loader updates without asking (the default) and the versions declined.
inline constexpr std::string_view kChoicesPath = "native-loader/update-choices.json";
inline constexpr std::size_t kMaxDeclined = 16;
struct Choices {
  bool automatic = true;
  std::vector<std::string> declined;
  // What stands behind them. Without a file they are the defaults, and known. A file that is there and holds something
  // else than this module's own format (foreign), or that cannot be read, does not say what the player chose: it is no
  // consent (automatic is false then, and the menu's box offers Install; ADR 0454).
  enum class Source { known, foreign, unreadable } source = Source::known;
};
Choices parse_choices(std::string_view text) noexcept;  // anything but this module's own format: foreign
std::string encode_choices(const Choices& choices);
Choices load_choices(const std::filesystem::path& root) noexcept;  // the defaults only when there is no file
// Writes a choice the player made, over a foreign text too. False when nothing was written: no loader's folder, a file
// that is there and cannot be read, which stays as it is, or an error.
bool save_choices(const std::filesystem::path& root, const Choices& choices) noexcept;
bool declined(const Choices& choices, std::string_view version) noexcept;

// Whether this game's loader may be updated through this module, read from its own report (status.json): the loader's
// version, the DLL that runs it and the update its start found delivered with the RTX package. `why_not` says why this
// loader cannot be updated here at all (then nothing is done, a withdrawal neither); `no_offer` why there is nothing to
// install now (a start with an approval waiting reports no offer: the approval can still be withdrawn).
struct Eligibility {
  std::string loader, offered, why_not, no_offer;
  std::wstring proxy;  // "winmm.dll" or "wsock32.dll"
  bool can_install() const noexcept { return why_not.empty() && no_offer.empty(); }
};
Eligibility eligibility(const std::filesystem::path& root) noexcept;
// The same from a report's text and the facts of this process, for the tests.
Eligibility judge(std::string_view status_json, std::string_view process_token, std::wstring_view proxy_name) noexcept;

// The work runs on a thread of its own; the menu reads its state.
struct State {
  std::string work{"idle"};  // idle, installing, withdrawing, approved, withdrawn, failed
  std::string version, message;
};
bool start_install(const std::filesystem::path& root) noexcept;   // false: not eligible, or work already running
bool start_withdraw(const std::filesystem::path& root) noexcept;  // false: work already running
State state() noexcept;
// The update journal: its phase ("none", "pending", "swapping", "trial", "restoring") and the version it names.
std::pair<std::string, std::string> journal_state(const std::filesystem::path& root) noexcept;
}  // namespace nl::client::auto_update
