#include "wer_snapshots.h"
#include <werapi.h>

namespace nl::proxy::wer {
std::optional<Flags> snapshot_flags(std::optional<DWORD> current) noexcept {
  if (!current) return {};
  const DWORD crash = *current | WER_FAULT_REPORTING_DISABLE_SNAPSHOT_CRASH;
  return Flags{crash | WER_FAULT_REPORTING_DISABLE_SNAPSHOT_HANG, crash};
}

const char* apply(Api api) noexcept {
  if (!api.get || !api.set) return "WER snapshots unchanged: process flag API unavailable";
  DWORD before{};
  const auto flags = snapshot_flags(SUCCEEDED(api.get(GetCurrentProcess(), &before)) ? std::optional(before) : std::nullopt);
  if (!flags) return "WER snapshots unchanged: process flags unreadable";
  if (before == flags->both) return "WER crash and hang snapshots already off";
  if (SUCCEEDED(api.set(flags->both))) return "WER crash and hang snapshots switched off";
  if (flags->crash_only == flags->both) return "WER snapshots unchanged: Windows refused the process flags";
  DWORD now{};
  if (FAILED(api.get(GetCurrentProcess(), &now))) return "WER crash-only fallback skipped: process flags unreadable";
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
