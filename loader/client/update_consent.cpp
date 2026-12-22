// ADR 0394: automatic loader updates. The loader's own review, consent and withdrawal (loader/proxy/update.cpp) are
// compiled here, without its start-up, helper and window parts (NL_UPDATE_CONSENT_ONLY), so the RTX client module records
// exactly the consent the loader's own window records on Install: the same checks of the update the RTX package
// delivered, the same staged files, the same saved helper (a copy of the loader that started this game) and the same
// journal. The loader then does the rest by itself, as after a click on Install.
#define NL_UPDATE_CONSENT_ONLY 1
#include "../proxy/update.cpp"

#include "update_consent.h"
#include "nl/capabilities.h"
#include "nl/memory.h"
#include "nl/status.h"
#include <algorithm>
#include <memory>
#include <mutex>

namespace nl::proxy {
// The context of the consent (consent_context): this module's own copy; the loader keeps its real one in its own DLL.
BootstrapState g_bootstrap;
}  // namespace nl::proxy
namespace nl::proxy::updater {
// GitHub's release is read only by the player's explicit check in the loader's own window (ADR 0323): an automatic
// consent reads only the update the RTX package delivered.
std::unique_ptr<update::Transport> source(const fs::Path&) { return nullptr; }
// As the loader's own build (update_source.cpp): a staged DLL marked as a test build is refused, except in a test build.
#ifdef NL_TEST_HOOKS
bool test_images() noexcept { return true; }
#else
bool test_images() noexcept { return false; }
#endif
}  // namespace nl::proxy::updater

namespace nl::client::auto_update {
namespace {
namespace u = nl::update;
std::mutex guard;
State current;
bool busy = false;

std::string text(const json::Value* value) { return value && value->is_string() ? value->as_string() : std::string{}; }

struct Job {
  std::filesystem::path root;
  std::wstring proxy;
  std::string offered;
  bool install = true;
  HMODULE self{};
};
void finish(State outcome) {
  std::lock_guard lock(guard);
  current = std::move(outcome);
  busy = false;
}
State run(const Job& job) {
  State outcome;
  outcome.version = job.offered;
  HMODULE bootstrap{};
  const auto path = job.root / L"bin" / L"win64" / job.proxy;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, path.c_str(), &bootstrap)) {
    outcome.work = "failed";
    outcome.message = "The loader's DLL is not loaded in this game.";
    return outcome;
  }
  namespace up = nl::proxy::updater;
  up::consent_context(job.root, job.proxy == L"wsock32.dll" ? nl::proxy::Proxy::wsock32 : nl::proxy::Proxy::winmm,
                      bootstrap);
  if (!job.install) {
    up::withdraw();
    outcome.work = "withdrawn";
    return outcome;
  }
  const auto reviewed = up::review(false);
  if (reviewed.pending) {
    // Already approved (an earlier start of this game, or the loader's own window): nothing to do but wait.
    outcome.work = "approved";
    outcome.version = journal_state(job.root).second;
    return outcome;
  }
  if (!reviewed.record || !reviewed.message.empty() || reviewed.again) {
    // Up to date, withdrawn by the project, rolled back on this computer before, or refused: the loader's own sentence.
    outcome.work = "failed";
    outcome.message = reviewed.message.empty() ? std::string(u::no_information) : reviewed.message;
    return outcome;
  }
  if (reviewed.record->version != job.offered) {
    // The reminder never names one version and installs another (M8): the next start announces what is there now.
    outcome.work = "failed";
    outcome.message = "The delivered update changed since this game started. It is offered again at the next start.";
    return outcome;
  }
  up::install(reviewed, false);
  outcome.work = "approved";
  return outcome;
}
DWORD WINAPI worker(void* pointer) noexcept {
  HMODULE self{};
  {
    std::unique_ptr<Job> job(static_cast<Job*>(pointer));
    self = job->self;
    State outcome;
    try {
      outcome = run(*job);
    } catch (const std::exception& e) {
      outcome.work = "failed";
      outcome.version = job->offered;
      outcome.message = e.what();
    } catch (...) {
      outcome.work = "failed";
      outcome.version = job->offered;
      outcome.message = "The loader update stopped after an unexpected failure.";
    }
    finish(std::move(outcome));
  }
  // The thread holds this module until it is done: the game may close its menu state meanwhile.
  FreeLibraryAndExitThread(self, 0);
}
bool start(std::unique_ptr<Job> job, std::string_view work) noexcept {
  {
    std::lock_guard lock(guard);
    if (busy) return false;
    busy = true;
    current = State{std::string(work), job->offered, {}};
  }
  if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, reinterpret_cast<LPCWSTR>(&worker), &job->self)) {
    if (const auto thread = CreateThread(nullptr, 0, worker, job.get(), 0, nullptr)) {
      job.release();
      CloseHandle(thread);
      return true;
    }
    FreeLibrary(job->self);
  }
  finish(State{"failed", job->offered, "Windows could not start the loader update's work."});
  return false;
}
}  // namespace

bool known_loader(std::string_view version) noexcept {
  return std::find(std::begin(kKnownLoaders), std::end(kKnownLoaders), version) != std::end(kKnownLoaders);
}

namespace {
Choices no_consent(Choices::Source source) noexcept {
  Choices choices;
  choices.automatic = false;
  choices.source = source;
  return choices;
}
}  // namespace

Choices parse_choices(std::string_view source) noexcept {
  Choices choices;
  try {
    const auto data = json::parse(source, {4096, 4, 64, 64});
    const auto* schema = data.is_object() ? data.find("schema") : nullptr;
    if (!schema || !schema->is_number() || schema->as_int() != 1) return no_consent(Choices::Source::foreign);
    const auto* automatic = data.find("automatic");
    const auto* list = data.find("declined");
    if (!automatic || !automatic->is_bool() || (list && !list->is_array())) return no_consent(Choices::Source::foreign);
    choices.automatic = automatic->as_bool();
    if (list)
      for (const auto& item : list->as_array())
        if (item.is_string() && u::valid_version(item.as_string()) && !declined(choices, item.as_string()) &&
            choices.declined.size() < kMaxDeclined)
          choices.declined.push_back(item.as_string());
  } catch (...) {
    return no_consent(Choices::Source::foreign);
  }
  return choices;
}
std::string encode_choices(const Choices& choices) {
  std::string out = "{\"schema\":1,\"automatic\":" + std::string(choices.automatic ? "true" : "false") + ",\"declined\":[";
  std::size_t written = 0;
  for (const auto& version : choices.declined) {
    if (!u::valid_version(version) || written == kMaxDeclined) continue;
    out += (written++ ? "," : "") + json::quote(version);
  }
  return out + "]}\n";
}
Choices load_choices(const std::filesystem::path& root) noexcept {
  try {
    if (!fs::stat(fs::join(root, kChoicesPath)).exists) return {};
    fs::refuse_links(root, kChoicesPath);
    return parse_choices(fs::read_file(fs::join(root, kChoicesPath), 4096));
  } catch (...) {
    return no_consent(Choices::Source::unreadable);
  }
}
bool save_choices(const std::filesystem::path& root, const Choices& choices) noexcept {
  try {
    if (!fs::stat(fs::join(root, "native-loader")).exists) return false;
    if (load_choices(root).source == Choices::Source::unreadable) return false;
    fs::refuse_links(root, kChoicesPath);
    fs::write_atomic(fs::win32(), fs::join(root, kChoicesPath), encode_choices(choices));
    return true;
  } catch (...) {
    return false;
  }
}
bool declined(const Choices& choices, std::string_view version) noexcept {
  return std::find(choices.declined.begin(), choices.declined.end(), version) != choices.declined.end();
}

Eligibility judge(std::string_view status_json, std::string_view process_token, std::wstring_view proxy) noexcept {
  Eligibility e;
  try {
    const auto report = json::parse(status_json);
    if (process_token.empty() || text(report.find("session_token")) != process_token) {
      e.why_not = "the loader's report belongs to another start";
      return e;
    }
    const auto* activation = report.find("activation");
    if (text(activation ? activation->find("outcome") : nullptr) != "active") {
      e.why_not = "the loader did not start RTX in this game";
      return e;
    }
    const auto* caps = report.find("capabilities");
    const bool updates =
        caps && caps->is_array() &&
        std::any_of(caps->as_array().begin(), caps->as_array().end(),
                    [](const json::Value& n) { return n.is_string() && n.as_string() == capabilities::self_update; });
    if (!updates) {
      e.why_not = "this loader cannot update itself";
      return e;
    }
    e.loader = text(report.find("loader_version"));
    if (!known_loader(e.loader)) {
      e.why_not = "this module does not carry loader " + (e.loader.empty() ? std::string("?") : e.loader) +
                  "'s update code";
      return e;
    }
    if (proxy != L"winmm.dll" && proxy != L"wsock32.dll") {
      e.why_not = "the loader did not name the DLL it runs from";
      return e;
    }
    e.proxy = std::wstring(proxy);
    // The start's own verdict on the delivered record (package_offer): it names a newer release only when one may be
    // installed and no update is in flight.
    const auto* offer = report.find("loader_update");
    if (!offer || !offer->is_object()) {
      e.no_offer = "the RTX package delivers no newer loader";
      return e;
    }
    e.offered = text(offer->find("version"));
    if (text(offer->find("source")) != u::package_source || !u::valid_version(e.offered)) {
      e.offered.clear();
      e.no_offer = "the offered update is not the one the RTX package delivered";
    }
  } catch (...) {
    e.why_not = "the loader's report could not be read";
  }
  return e;
}
Eligibility eligibility(const std::filesystem::path& root) noexcept {
  try {
    fs::refuse_links(root, status::kPath);
    const auto report = fs::read_file(fs::join(root, status::kPath), 1 << 20);
    wchar_t proxy[16]{};
    const auto size = GetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", proxy, 16);
    auto e = judge(report, memory::process_token(), size && size < 16 ? std::wstring_view(proxy, size) : L"");
    if (!e.why_not.empty()) return e;
    // The loader's own DLL in this game, loaded from its place and offering its update review (the participant).
    HMODULE module{};
    const auto path = root / L"bin" / L"win64" / e.proxy;
    FARPROC review{};
    HMODULE owner{};
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, path.c_str(), &module) ||
        !(review = GetProcAddress(module, "NativeLoaderReviewUpdate")) ||
        !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(review), &owner) ||
        owner != module)
      e.why_not = "the loader's DLL is not the one running in this game";
    return e;
  } catch (...) {
    Eligibility e;
    e.why_not = "the loader's report could not be read";
    return e;
  }
}

bool start_install(const std::filesystem::path& root) noexcept {
  try {
    const auto e = eligibility(root);
    if (!e.can_install()) return false;
    auto job = std::make_unique<Job>();
    job->root = root;
    job->proxy = e.proxy;
    job->offered = e.offered;
    job->install = true;
    return start(std::move(job), "installing");
  } catch (...) {
    return false;
  }
}
bool start_withdraw(const std::filesystem::path& root) noexcept {
  try {
    const auto e = eligibility(root);
    if (!e.why_not.empty()) return false;  // only this game's own loader, as for an install
    auto job = std::make_unique<Job>();
    job->root = root;
    job->proxy = e.proxy;
    job->offered = journal_state(root).second;
    job->install = false;
    return start(std::move(job), "withdrawing");
  } catch (...) {
    return false;
  }
}
State state() noexcept {
  try {
    std::lock_guard lock(guard);
    return current;
  } catch (...) {
    return {};
  }
}
std::pair<std::string, std::string> journal_state(const std::filesystem::path& root) noexcept {
  try {
    u::WindowsStore disk(root);
    const auto j = u::load_journal(disk);
    if (!j) return {"none", {}};
    static constexpr const char* names[] = {"pending",   "swapping",    "trial",    "restoring",
                                            "committed", "rolled_back", "cancelled"};
    const auto index = static_cast<std::size_t>(j->phase);
    return {index < std::size(names) ? names[index] : "unknown", j->consent.version};
  } catch (...) {
    return {"unreadable", {}};
  }
}
}  // namespace nl::client::auto_update
