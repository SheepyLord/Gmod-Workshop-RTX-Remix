#include "wer_snapshots.h"
#include <werapi.h>

namespace nl::proxy::wer {
std::optional<Flags> snapshot_flags(std::optional<DWORD> current) noexcept {
  if (!current) return {};
  const DWORD crash = *current | WER_FAULT_REPORTING_DISABLE_SNAPSHOT_CRASH;
  return Flags{crash | WER_FAULT_REPORTING_DISABLE_SNAPSHOT_HANG, crash};
}

namespace {
// The process's flag word. A process that never set a flag has none, and Windows then answers "not found"
// (0x80070490; measured on 2026-12-02 in a fresh process and in the game, where this made every start skip the
// switch): that is an empty word, with nothing in it to keep. Any other failed read is a word nobody can see, and
// writing over it could drop a flag somebody set.
std::optional<DWORD> read(const Api& api) noexcept {
  DWORD flags{};
  const HRESULT result = api.get(GetCurrentProcess(), &flags);
  if (SUCCEEDED(result)) return flags;
  if (result == HRESULT_FROM_WIN32(ERROR_NOT_FOUND)) return DWORD{0};
  return {};
}
}  // namespace

const char* apply(Api api) noexcept {
  if (!api.get || !api.set) return "WER snapshots unchanged: process flag API unavailable";
  const auto before = read(api);
  const auto flags = snapshot_flags(before);
  if (!flags) return "WER snapshots unchanged: process flags unreadable";
  if (*before == flags->both) return "WER crash and hang snapshots already off";
  if (SUCCEEDED(api.set(flags->both))) return "WER crash and hang snapshots switched off";
  if (flags->crash_only == flags->both) return "WER snapshots unchanged: Windows refused the process flags";
  const auto again = read(api);
  if (!again) return "WER crash-only fallback skipped: process flags unreadable";
  const DWORD now = *again;
  const auto retry = snapshot_flags(now);
  if (now == retry->crash_only) return "WER crash snapshots already off; Windows refused the hang flag";
  if (SUCCEEDED(api.set(retry->crash_only)))
    return "WER crash snapshots switched off; Windows refused the hang flag";
  return "WER snapshots unchanged: Windows refused the process flags";
}

const char* disable_snapshots() noexcept {
  const auto kernel = GetModuleHandleW(L"kernel32.dll");
  if (!kernel) return apply({});
  return apply({reinterpret_cast<decltype(Api::get)>(GetProcAddress(kernel, "WerGetFlags")),
                reinterpret_cast<decltype(Api::set)>(GetProcAddress(kernel, "WerSetFlags"))});
}
}  // namespace nl::proxy::wer
