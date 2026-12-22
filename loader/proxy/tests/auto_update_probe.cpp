#ifdef NL_TEST_HOOKS
#include "update_consent.h"
#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>

// ADR 0394: the synthetic game stands in for the RTX client module's automatic consent. It runs the module's own consent
// code (loader/client/update_consent.cpp, built here with the test seams and the test key): the loader's review and
// consent, or its withdrawal, without the update window. The marker says how it ended: "approved: <version>",
// "withdrawn: ...", "failed: <version> <the loader's sentence>" or "NOT STARTED <why>".
int auto_update_probe(const wchar_t* marker, bool withdraw) {
  namespace au = nl::client::auto_update;
  const auto root = std::filesystem::current_path();
  std::string text;
  if (!(withdraw ? au::start_withdraw(root) : au::start_install(root))) {
    const auto e = au::eligibility(root);
    text = "NOT STARTED " + e.why_not + "|" + e.no_offer;
  } else {
    for (const auto end = GetTickCount64() + 90000; GetTickCount64() < end;) {
      const auto s = au::state();
      if (s.work == "approved" || s.work == "withdrawn" || s.work == "failed") {
        text = s.work + ": " + s.version + " " + s.message;
        break;
      }
      Sleep(30);
    }
    if (text.empty()) text = "PROBE TIMEOUT " + au::state().work;
  }
  // Written aside and renamed: the test reads the marker as soon as it exists, never half-written.
  const auto partial = std::filesystem::path(marker).concat(L".partial");
  std::ofstream(partial, std::ios::binary) << text;
  MoveFileExW(partial.c_str(), marker, MOVEFILE_REPLACE_EXISTING);
  // Until the test lets the game go; the count only ends a game whose test is gone.
  for (int i = 0; i < 6000 && GetFileAttributesW(L"native-loader/test-update-source/hold") != INVALID_FILE_ATTRIBUTES;
       ++i)
    Sleep(50);
  return 0;
}
#endif
